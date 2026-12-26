//
//  StreamPainter.swift
//  TopPresenter
//
//  Takes a screen apart for the stream: what does not move is drawn once by
//  SwiftUI, as it is in the hall, and what moves is handed on as the camera or
//  the video that it is. A slide of words drawn anew thirty times a second
//  would leave the Mac no time for the rest.
//

import AVFoundation
import SwiftUI

@MainActor
final class StreamPainter {
    let shape: StreamShape
    private let pm: PresentationManager
    private let engine: StreamEngine
    private let format: PictureFormat
    private var isRunning = false
    private var turn = 0
    private var ticking: Task<Void, Never>?

    /// Everything a drawn part depends on. The same again: it is not drawn
    /// again, and stays where it is while other parts fade.
    private struct Words: Equatable {
        var key: String
        var tokens: [String]
        var look: PresentationManager.ThemePayload
        var slide: PresentationManager.SlideValues?
        var showsInterlinear = true
        var chords: [String: PresentationManager.ChordSetting] = [:]
        /// Of a clock: the second or the minute.
        var tick: Date?
    }
    private var drawn: [String: (words: Words, id: String, image: CIImage?)] = [:]
    private var background: (value: PresentationManager.ActiveBackground, pieces: [PicturePiece])?
    /// The files of media boxes, open.
    private var files: [Data: PicturePiece.Content] = [:]
    private var live: (player: AVPlayer, item: AVPlayerItem?, picture: VideoPicture)?
    private var gif: (image: NSImage, picture: GIFPicture?)?
    private var photo: (image: NSImage, content: PicturePiece.Content?)?
    private var chat: (content: Layer.Content, layer: Layer.ID, id: String, image: CIImage)?
    private var masks: [Mask: CIImage] = [:]
    private struct Mask: Hashable { var size: CGSize; var corner: Double; var feather: Double }
    private var current: PresentationManager.HeldLook?
    /// What was there last: a slide comes with the length its look has, and
    /// anything else goes quickly.
    private var last: (slide: PresentationManager.SlideValues?, isBlack: Bool)?
    /// What was used while painting; the rest is let go.
    private var used: (words: Set<String>, files: Set<Data>) = ([], [])

    init(_ shape: StreamShape, _ format: PictureFormat, _ pm: PresentationManager, _ engine: StreamEngine) {
        (self.shape, self.format, self.pm, self.engine) = (shape, format, pm, engine)
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        follow()
    }

    func stop() {
        isRunning = false
        ticking?.cancel()
        (drawn, files, background, live, gif, photo, chat) = ([:], [:], nil, nil, nil, nil, nil)
    }

    /// Paints, and paints again when something it asked for has changed.
    private func follow() {
        guard isRunning else { return }
        turn += 1
        let picture = withObservationTracking { paint() } onChange: { [weak self, turn] in
            // A clock paints without a change, and leaves its watch behind.
            Task { @MainActor in if self?.turn == turn { self?.follow() } }
        }
        engine.show(picture.pieces, as: shape, over: picture.length)
        ticking?.cancel()
        guard let tick = picture.tick else { return }
        // On the full second or minute.
        let next = (Date.now.timeIntervalSinceReferenceDate / tick).rounded(.down) * tick + tick
        ticking = Task { [weak self] in
            try? await Task.sleep(for: .seconds(next - Date.now.timeIntervalSinceReferenceDate + 0.005))
            if !Task.isCancelled { self?.follow() }
        }
    }

    // MARK: - The parts of a picture

    struct Picture {
        var pieces: [PicturePiece] = []
        var length = 0.0
        /// It has a clock: how often it is drawn again.
        var tick: TimeInterval?
    }

    /// From the back to the front, in the order of `OutputPicture`.
    func paint(now: Date = .now) -> Picture {
        used = ([], [])
        defer {
            drawn = drawn.filter { used.words.contains($0.key) }
            files = files.filter { used.files.contains($0.key) }
        }
        guard let screen = pm.screens.stream(shape), let shown = pm.screens.shown(on: screen) else { return Picture() }
        var look = shown.look
        if look.held == nil { look.held = currentLook() }
        let layers = pm.layers.layers(on: screen.id), size = pm.screens.size(of: screen)
        // As the look shows it, and as each layer does: another part of the song
        // was corrected, or the number went on as a layer, and the same words
        // faded into themselves.
        let whole = look.withNext(shown.slide), slide = whole?.asSeen(tellsPlace: look.tellsPlace)
        let isNew = last?.slide != slide, wasEmpty = last?.slide == nil
        defer { last = (slide, shown.isBlack) }
        var picture = Picture()
        picture.length = last == nil ? 0 : shown.isBlack != last?.isBlack ? 0.2 : isNew ? look.duration(of: wasEmpty ? .appear : .change) : 0.3
        // It stays on the air, and black is what it shows.
        guard !shown.isBlack else { return picture }

        if slide != nil || look.backgroundStays { picture.pieces += behind(look.background(behind: slide), size) }
        picture.pieces += layers.filter(\.isBehind).flatMap { pieces(of: $0, whole?.asSeen(tellsPlace: $0.tellsPlace), look.key, size, now, &picture.tick) }
        picture.pieces += pieces(of: look, look.tokens, slide, shown.player, size, now, name: "slide", &picture.tick)
        picture.pieces += layers.filter { !$0.isBehind }.flatMap { pieces(of: $0, whole?.asSeen(tellsPlace: $0.tellsPlace), look.key, size, now, &picture.tick) }
        return picture
    }

    /// Before anything was shown.
    private func currentLook() -> PresentationManager.HeldLook {
        let payload = pm.currentLook
        if let current, current.payload == payload { return current }
        let new = pm.held(payload)
        current = new
        return new
    }

    private func pieces(of layer: Layer, _ slide: PresentationManager.SlideValues?, _ key: String, _ size: CGSize, _ now: Date, _ tick: inout TimeInterval?) -> [PicturePiece] {
        if case .camera(let box) = layer.content {
            return [PicturePiece(id: "camera \(layer.id)", content: .moving(pm.devices.feed(box.device)), frame: box.frame.unit, fills: box.fills,
                                 isMirrored: box.isMirrored, opacity: box.opacity, mask: mask(box.frame, size, corner: box.cornerRadius, feather: 0))]
        }
        switch layer.content {
        case .message(let card): return board(layer, size) { MessageCard(card: card, canvas: $0) }
        case .poll(let card): return board(layer, size) { PollBoard(card: card, canvas: $0) }
        default: break
        }
        return pieces(of: layer.look(pm, key: key), [layer.token], slide ?? PresentationManager.SlideValues(), nil, size, now, name: "layer \(layer.id)", &tick)
    }

    private func board(_ layer: Layer, _ size: CGSize, @ViewBuilder _ view: (BoxCanvas) -> some View) -> [PicturePiece] {
        if layer.content != chat?.content {
            // Another number of votes is the same board, and does not fade.
            let id = chat?.layer == layer.id ? chat?.id ?? "" : "board \(UUID())"
            chat = draw(size) { view(BoxCanvas(size: size, screen: size)) }.map { (layer.content, layer.id, id, $0) }
        }
        return chat.map { [PicturePiece(id: $0.id, content: .still($0.image))] } ?? []
    }

    /// Boxes of words that lie one over the other are one picture; between them
    /// can be one that moves, or a clock, which is drawn every second.
    private func pieces(of look: SlideLook, _ tokens: [String], _ slide: PresentationManager.SlideValues?, _ player: AVPlayer?, _ size: CGSize, _ now: Date,
                        name: String, _ tick: inout TimeInterval?) -> [PicturePiece] {
        var out: [PicturePiece] = [], waiting: [String] = []
        func flush() {
            guard !waiting.isEmpty, let slide else { return waiting = [] }
            if let piece = words(waiting, look, slide, size, name: "\(name) \(waiting[0])", at: nil) { out.append(piece) }
            waiting = []
        }
        for token in tokens {
            if case .media(let id) = boxIdentity(fromToken: token) {
                guard let box = look.mediaBox(id), box.isVisible, slide?.matches(scope: box.displayOnRaw) != false,
                      box.isShown(with: slide == nil ? nil : look.key), let piece = media(box, look, slide, player, size, name) else { continue }
                flush()
                out.append(piece)
            } else if let own = self.tick(of: token, look) {
                flush()
                tick = min(tick ?? own, own)
                let at = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / own).rounded(.down) * own)
                if let slide, let piece = words([token], look, slide, size, name: "\(name) \(token)", at: at) { out.append(piece) }
            } else {
                waiting.append(token)
            }
        }
        flush()
        return out
    }

    private func tick(of token: String, _ look: SlideLook) -> TimeInterval? {
        switch boxIdentity(fromToken: token) {
        case .section(let section): look.isVisible(section) ? PresentationManager.clockTick(source: look.source(of: section), format: look.sourceFormat(of: section)) : nil
        case .custom(let id): look.customBox(id).flatMap { $0.isVisible ? PresentationManager.clockTick(source: $0.sourceRaw, format: $0.sourceFormatRaw) : nil }
        default: nil
        }
    }

    private func words(_ tokens: [String], _ look: SlideLook, _ slide: PresentationManager.SlideValues, _ size: CGSize, name: String, at tick: Date?) -> PicturePiece? {
        guard let held = look.held else { return nil }
        used.words.insert(name)
        let new = Words(key: look.key, tokens: tokens, look: held.payload, slide: slide, showsInterlinear: held.showsInterlinear, chords: held.chords, tick: tick)
        if let old = drawn[name], old.words == new { return old.image.map { PicturePiece(id: old.id, content: .still($0)) } }
        let canvas = BoxCanvas(size: size, screen: size)
        let image = draw(size) {
            ZStack(alignment: .topLeading) {
                ForEach(tokens, id: \.self) { LayoutBox(look: look, token: $0, slide: slide, canvas: canvas, surface: .preview) }
            }
        }
        // The next second of a clock takes the place of the last one, without a
        // fade.
        let isOnlyLater = tick != nil && drawn[name].map { ($0.words.look, $0.words.slide) == (new.look, new.slide) } == true
        let id = isOnlyLater ? drawn[name]?.id ?? name : "\(name) \(UUID())"
        drawn[name] = (new, id, image)
        return image.map { PicturePiece(id: id, content: .still($0)) }
    }

    // MARK: - Behind the words

    private func behind(_ value: PresentationManager.ActiveBackground, _ size: CGSize) -> [PicturePiece] {
        if let background, background.value == value { return background.pieces }
        let id = "background \(UUID())"
        var pieces: [PicturePiece] = []
        if value.showColor, let image = draw(size, { BackgroundColors(colors: value.colors) }) { pieces.append(PicturePiece(id: id, content: .still(image))) }
        if value.useMedia, let file = value.mediaURL, let content = content(file, value.mediaType, value.image) {
            pieces.append(PicturePiece(id: id + " file", content: content, opacity: value.opacity))
        }
        background = (value, pieces)
        return pieces
    }

    // MARK: - Pictures and videos

    private func media(_ box: PresentationManager.MediaBox, _ look: SlideLook, _ slide: PresentationManager.SlideValues?, _ player: AVPlayer?, _ size: CGSize, _ name: String) -> PicturePiece? {
        let content: PicturePiece.Content?, id: String
        if box.isLive {
            guard let slide else { return nil }
            id = "\(name) \(box.id) \(slide.mediaURL?.path ?? "") \(slide.slideIndex) \(slide.shownAt?.timeIntervalSinceReferenceDate ?? 0)"
            content = ofSlide(slide, player)
        } else {
            guard let bookmark = box.bookmarkData else { return nil }
            used.files.insert(bookmark)
            id = "\(name) \(box.id)"
            if files[bookmark] == nil, let file = box.resolvedURL() {
                files[bookmark] = self.content(file, box.mediaTypeRaw, box.mediaTypeRaw == "video" ? nil : NSImage(contentsOf: file))
            }
            content = files[bookmark]
        }
        guard let content else { return nil }
        let framing = box.isLive ? look.framing(of: slide?.mediaURL) : .init()
        return PicturePiece(id: id, content: content, frame: box.frame.unit, fills: box.contentModeRaw == "fill", opacity: box.opacity, zoom: framing.zoom,
                            pan: CGSize(width: framing.panX, height: framing.panY), mask: mask(box.frame, size, corner: box.cornerRadius, feather: box.edgeFeather))
    }

    private func ofSlide(_ slide: PresentationManager.SlideValues, _ player: AVPlayer?) -> PicturePiece.Content? {
        if slide.mediaKind == MediaKind.video.rawValue, let player {
            if live?.player !== player || live?.item !== player.currentItem { live = VideoPicture(player).map { (player, player.currentItem, $0) } }
            return live.map { .moving($0.picture) }
        }
        guard let image = slide.mediaImage else { return nil }
        if slide.mediaURL?.pathExtension.lowercased() == "gif" {
            if gif?.image !== image { gif = (image, GIFPicture(image)) }
            if let picture = gif?.picture { return .moving(picture) }
        }
        // Every change of a layer and every second of a clock copied it anew.
        if photo?.image !== image { photo = (image, Self.still(image)) }
        return photo?.content
    }

    private func content(_ file: URL, _ kind: String, _ image: NSImage?) -> PicturePiece.Content? {
        if kind == "video" { return .moving(LoopingVideo(file)) }
        guard let image = image ?? NSImage(contentsOf: file) else { return nil }
        if kind == "gif", let picture = GIFPicture(image) { return .moving(picture) }
        return Self.still(image)
    }

    /// As many points as the file has: AppKit gives a photo of 300 dpi a quarter
    /// of its size.
    private static func still(_ image: NSImage) -> PicturePiece.Content? {
        let pixels = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        var rect = CGRect(origin: .zero, size: pixels.map { $0.pixelsWide > 0 ? CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) : image.size } ?? image.size)
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil).flatMap { CIImage.copied($0) }.map { .still($0) }
    }

    /// Round corners and soft edges, as `MediaBoxContent` has them.
    private func mask(_ frame: PresentationManager.TextBoxFrame, _ size: CGSize, corner: Double, feather: Double) -> CIImage? {
        guard corner > 0 || feather > 0 else { return nil }
        let own = frame.rect(in: size).size, scale = BoxCanvas(size: size, screen: size).fontScale, key = Mask(size: own, corner: corner * scale, feather: feather * scale)
        if let known = masks[key] { return known }
        let image = draw(own) { RoundedRectangle(cornerRadius: key.corner).fill(.white).padding(key.feather).blur(radius: key.feather * 0.7) }
        if masks.count > 20 { masks = [:] }
        masks[key] = image
        return image
    }

    // MARK: - Drawing

    private func draw(_ size: CGSize, @ViewBuilder _ content: () -> some View) -> CIImage? {
        // Asked to draw nothing, as the words of a photo are, the renderer gives
        // the picture it drew before: the background lay over the slide. The
        // colour is less than one step of 255, and makes it begin anew.
        let renderer = ImageRenderer(content: content().frame(width: size.width, height: size.height).background(Color.white.opacity(0.001)).environment(pm))
        renderer.scale = CGFloat(format.width) / pm.screens.size(of: shape).width
        return renderer.cgImage.flatMap { CIImage.copied($0) }
    }
}

extension PresentationManager.TextBoxFrame {
    /// Parts of the picture, from the top left.
    var unit: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
