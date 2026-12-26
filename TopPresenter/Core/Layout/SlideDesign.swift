//
//  SlideDesign.swift
//  TopPresenter
//
//  A slide that brings a look of its own: made from a slide of a PowerPoint
//  file, with its texts, pictures and background where they were there.
//  Whatever draws a slide takes it before the look of the service; a screen
//  that wears a look of its own keeps that.
//

import SwiftUI
import UniformTypeIdentifiers

/// What a slide brings besides its words.
struct SlideExtras: Equatable {
    var design: SlideDesign?
    var notes = ""
}

final class SlideDesign: Equatable {
    /// Of the presenter of words, with its text settings and its background.
    let layout: PresentationManager.LayoutProfile
    private let data: Data
    private let deck: UUID?

    /// nil when it cannot be read. The pictures are in the folder of the
    /// presentation; `data` has only their names.
    init?(_ data: Data, deck: UUID?) {
        guard var layout = try? JSONDecoder().decode(PresentationManager.LayoutProfile.self, from: data) else { return nil }
        if layout.background.useImage { layout.background.imageBookmark = SlideMedia.bookmark(of: layout.background.imageName, in: deck) }
        for place in layout.mediaBoxes.indices { layout.mediaBoxes[place].bookmarkData = SlideMedia.bookmark(of: layout.mediaBoxes[place].fileName, in: deck) }
        self.layout = layout
        self.data = data
        self.deck = deck
    }

    /// As it is stored: what a file is found by on this Mac is left out.
    static func data(of layout: PresentationManager.LayoutProfile) -> Data? {
        var layout = layout
        layout.background.imageBookmark = nil
        for place in layout.mediaBoxes.indices { layout.mediaBoxes[place].bookmarkData = nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(layout)
    }

    static func == (a: SlideDesign, b: SlideDesign) -> Bool { a === b || (a.data == b.data && a.deck == b.deck) }

    /// The files it is drawn with.
    static func files(of data: Data) -> Set<String> {
        guard let layout = try? JSONDecoder().decode(PresentationManager.LayoutProfile.self, from: data) else { return [] }
        return Set((layout.mediaBoxes.map(\.fileName) + [layout.background.imageName]).filter { !$0.isEmpty })
    }

    // MARK: - Of a slide

    private static var known: [UUID: SlideDesign] = [:]

    static func of(_ slide: PresentationSlide) -> SlideDesign? {
        guard let data = slide.designData else { return nil }
        if let known = known[slide.id], known.data == data, known.deck == slide.deckID { return known }
        guard let design = SlideDesign(data, deck: slide.deckID) else { return nil }
        if known.count > 400 { known.removeAll() }
        known[slide.id] = design
        return design
    }

    // MARK: - As a look

    /// It comes and goes with the effects of the service.
    fileprivate func layout(among look: PresentationManager.ThemePayload) -> PresentationManager.LayoutProfile {
        let service = look.profiles["text"] ?? .defaultProfile(for: "text")
        var own = layout
        (own.transitionInRaw, own.transitionChangeRaw, own.transitionOutRaw) = (service.transitionInRaw, service.transitionChangeRaw, service.transitionOutRaw)
        own.transitionDurationOverride = service.transitionDurationOverride
        (own.transitionInDuration, own.transitionChangeDuration, own.transitionOutDuration) = (service.transitionInDuration, service.transitionChangeDuration, service.transitionOutDuration)
        return own
    }

    /// For a card: with a small copy of the background, and nothing until that
    /// was made.
    fileprivate var small: PresentationManager.HeldLook {
        var payload = PresentationManager.ThemePayload(), media: [String: PresentationManager.BackgroundMedia] = [:]
        payload.profiles["text"] = layout
        if layout.background.useImage, let bookmark = layout.background.imageBookmark, let url = SlideMedia.file(layout.background.imageName, in: deck) {
            let type = PresentationManager.mediaType(forExtension: url.pathExtension)
            media["text"] = .init(bookmark: bookmark, url: url, mediaType: type, image: type == "image" ? PagePictures.shared.picture(ofFile: url) : nil)
        }
        return .init(payload: payload, media: media, chords: [:])
    }
}

extension PresentationManager.LayoutProfile {
    /// Out of a file from elsewhere: a number that is no size of anything ends
    /// the app when the slide is measured. Far outside what the editor offers,
    /// because a PowerPoint file may be; what stands for "as everywhere" stays.
    func limited() -> Self {
        func limit(_ value: inout Double, _ range: ClosedRange<Double>) { value = min(max(value, range.lowerBound), range.upperBound) }
        func limit(_ style: inout PresentationManager.BoxTextStyle) {
            limit(&style.fontSize, 0...2000)
            limit(&style.lineSpacing, -1...100)
            limit(&style.padding, -1...2000)
            limit(&style.shadowRadius, -1...500)
            if var tracking = style.tracking { limit(&tracking, -200...200); style.tracking = tracking }
        }
        func limited(_ frame: PresentationManager.TextBoxFrame) -> PresentationManager.TextBoxFrame {
            var frame = frame
            limit(&frame.x, -5...5)
            limit(&frame.y, -5...5)
            limit(&frame.width, 0...5)
            limit(&frame.height, 0...5)
            return frame
        }
        var layout = self
        layout.frames = frames.mapValues(limited)
        for key in layout.styles.keys { limit(&layout.styles[key]!) }
        for place in layout.customTextBoxes.indices {
            layout.customTextBoxes[place].frame = limited(customTextBoxes[place].frame)
            limit(&layout.customTextBoxes[place].style)
        }
        for place in layout.mediaBoxes.indices {
            layout.mediaBoxes[place].frame = limited(mediaBoxes[place].frame)
            limit(&layout.mediaBoxes[place].cornerRadius, 0...2000)
            limit(&layout.mediaBoxes[place].edgeFeather, 0...2000)
        }
        layout.text = text?.limited()
        return layout
    }
}

extension PresentationManager.CommonText {
    func limited() -> Self {
        func limited(_ value: Double, _ range: ClosedRange<Double>) -> Double { min(max(value, range.lowerBound), range.upperBound) }
        var text = self
        text.fontSize = limited(fontSize, 1...2000)
        text.lineSpacing = limited(lineSpacing, 0...100)
        text.padding = limited(padding, 0...2000)
        text.shadowRadius = limited(shadowRadius, 0...500)
        text.letterTracking = limited(letterTracking, -200...200)
        return text
    }
}

extension PresentationSlide {
    /// Of a presentation made from a PowerPoint file, when it is shown as it was
    /// there.
    @MainActor var extras: SlideExtras { .init(design: wearsDesign ? SlideDesign.of(self) : nil, notes: notes) }

    /// Of the look it brings; nothing without one.
    @MainActor func changeDesign(_ change: (inout PresentationManager.LayoutProfile) -> Void) {
        guard var layout = SlideDesign.of(self)?.layout else { return }
        change(&layout)
        designData = SlideDesign.data(of: layout) ?? designData
    }
}

extension PresentationManager.SlideValues {
    /// Words of one's own.
    init(_ words: FilledSlides.Words, _ extras: SlideExtras) {
        self.init(mainText: words.content, reference: words.title, subtitle: words.subtitle, notes: extras.notes, design: extras.design)
    }
}

extension PresentationManager {
    /// What a slide is shown with now.
    func currentLook(for slide: SlideValues) -> ThemePayload {
        var look = currentLook
        if let design = slide.design { look.take(design.layout(among: look), for: "text") }
        return look
    }

    /// Of a card: the theme the pointer rests on changes nothing about a slide
    /// that brings its own.
    func previewLook(in key: String, of slide: SlideValues?) -> SlideLook {
        guard let design = slide?.design else { return previewLook(in: key) }
        return SlideLook(pm: self, key: "text", held: design.small)
    }
}

// MARK: - Their pictures

/// The pictures of slides that bring a look, by what is in them: a background
/// that forty slides share is there once. Each presentation has its folder.
enum SlideMedia {
    /// Under test the library of whoever sits at this Mac is left alone. The copy
    /// that is driven (docs/UI-DRIVER.md) has a library of its own: in a folder of
    /// one start, its presentations had lost their pictures at the next.
    nonisolated static let root: URL = {
        let isTest = (NSClassFromString("XCTestCase") != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)
            && Bundle.main.bundleIdentifier?.hasSuffix(".smoke") != true
        return (isTest ? FileManager.default.temporaryDirectory.appending(path: "slides-\(ProcessInfo.processInfo.processIdentifier)") : .applicationSupportDirectory).appending(path: "SlideMedia", directoryHint: .isDirectory)
    }()

    nonisolated static func folder(of deck: UUID?) -> URL { root.appending(path: deck?.uuidString ?? "own", directoryHint: .isDirectory) }

    /// A name out of a file that came from elsewhere leads nowhere else.
    nonisolated static func file(_ name: String, in deck: UUID?) -> URL? {
        guard ThemePackage.isPlainName(name) else { return nil }
        let url = folder(of: deck).appending(path: name, directoryHint: .notDirectory)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// A picture or a film that is put on a slide: it is copied, and its name
    /// there is given back.
    @concurrent static func bring(_ file: URL, into deck: UUID?) async throws -> String {
        let opened = file.startAccessingSecurityScopedResource()
        defer { if opened { file.stopAccessingSecurityScopedResource() } }
        let folder = folder(of: deck), name = name(of: try Data(contentsOf: file, options: .mappedIfSafe), type: file.pathExtension.lowercased())
        let place = folder.appending(path: name, directoryHint: .notDirectory)
        if !FileManager.default.fileExists(atPath: place.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Under its name only when it is whole: a film cut short by a crash
            // was taken for the film from then on.
            let part = folder.appending(path: ".new-" + UUID().uuidString, directoryHint: .notDirectory)
            defer { try? FileManager.default.removeItem(at: part) }
            try FileManager.default.copyItem(at: file, to: part)
            do { try FileManager.default.moveItem(at: part, to: place) } catch {
                // Another copy of the same was there first.
                guard FileManager.default.fileExists(atPath: place.path) else { throw error }
            }
        }
        return name
    }

    /// Its name there.
    nonisolated static func store(_ data: Data, type: String, in folder: URL) throws -> String {
        let name = name(of: data, type: type), place = folder.appending(path: name, directoryHint: .notDirectory)
        if !FileManager.default.fileExists(atPath: place.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: place, options: .atomic)
        }
        return name
    }

    /// Out of a file from elsewhere: only pictures and films, and only under the
    /// name that their content gives them.
    nonisolated static func store(_ files: [String: Data], in deck: UUID?) throws {
        for (name, data) in files {
            // The same that can be chosen for a slide.
            let type = (name as NSString).pathExtension.lowercased(), kind = UTType(filenameExtension: type)
            if let kind, kind.conforms(to: .image) || kind.conforms(to: .movie), name == self.name(of: data, type: type) { _ = try store(data, type: type, in: folder(of: deck)) }
        }
    }

    nonisolated private static func name(of data: Data, type: String) -> String { ContentFingerprint.digest(of: data).prefix(24) + "." + type }

    private static var bookmarks: [URL: Data] = [:]

    /// The same for the same file, so that a background two slides share is
    /// known to be one.
    static func bookmark(of name: String, in deck: UUID?) -> Data? {
        guard let url = file(name, in: deck) else { return nil }
        if let known = bookmarks[url] { return known }
        bookmarks[url] = PresentationManager.makeBookmark(for: url)
        return bookmarks[url]
    }

    /// The pictures of a file that takes the place of another one.
    nonisolated static func move(from deck: UUID, to other: UUID) throws {
        let files = FileManager.default, from = folder(of: deck), to = folder(of: other)
        guard let names = try? files.contentsOfDirectory(atPath: from.path) else { return }
        try files.createDirectory(at: to, withIntermediateDirectories: true)
        for name in names where !files.fileExists(atPath: to.appending(path: name).path) { try files.moveItem(at: from.appending(path: name), to: to.appending(path: name)) }
    }

    // MARK: What is on no slide any more

    private nonisolated static var marks: URL { root.appending(path: "to look at", directoryHint: .isDirectory) }

    /// A slide lost a picture or was deleted: the files of its presentation are
    /// looked through at the next start.
    nonisolated static func lookLater(at deck: UUID?) {
        try? FileManager.default.createDirectory(at: marks, withIntermediateDirectories: true)
        try? Data().write(to: marks.appending(path: folder(of: deck).lastPathComponent))
    }

    static var toLookAt: [UUID?] {
        ((try? FileManager.default.contentsOfDirectory(atPath: marks.path)) ?? []).compactMap { name -> UUID?? in
            if name == folder(of: nil).lastPathComponent { return .some(nil) }
            return UUID(uuidString: name).map(Optional.some)
        }
    }

    /// The library that starts now is not the one these were noted in.
    static func forgetWhatToLookAt() { try? FileManager.default.removeItem(at: marks) }

    /// Everything else of that presentation goes.
    static func keep(_ used: Set<String>, in deck: UUID?) {
        let folder = folder(of: deck), files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        if used.isEmpty { remove(deck) } else { for file in files where !used.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) } }
        try? FileManager.default.removeItem(at: marks.appending(path: folder.lastPathComponent))
    }

    /// One that never got into the library, or whose pictures are elsewhere now.
    static func remove(_ deck: UUID?) {
        bookmarks = bookmarks.filter { !$0.key.path.hasPrefix(folder(of: deck).path + "/") }
        try? FileManager.default.removeItem(at: folder(of: deck))
    }
}
