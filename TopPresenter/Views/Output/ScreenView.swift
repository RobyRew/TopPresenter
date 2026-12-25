//
//  ScreenView.swift
//  TopPresenter
//
//  What is in the window of a screen besides the Room, or of a single picture,
//  and the video of the Room once more in it.
//

import AVKit
import SwiftUI

struct ScreenView: View {
    let id: OutputScreen.ID
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        ZStack {
            Color.black
            if let screen = pm.screens[id], let shown = pm.screens.shown(on: screen) {
                OutputPicture(look: shown.look, slide: shown.slide, layers: pm.layers.layers(on: id), isBlack: shown.isBlack, player: shown.player)
                    .environment(\.mirrorsVideo, pm.screens.isLinked(id))
            }
        }
        .ignoresSafeArea()
    }
}

/// The Room, a screen or what is streamed, in a window of its own. Its buttons
/// are there while the pointer is over it.
struct PictureInWindow: View {
    let id: UUID
    let pointer: PicturePointer
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let shape = pm.screens[id]?.stream
        ZStack {
            if let shape, let engine = studio.engine, studio.formats[shape] != nil {
                Color.black
                EnginePicture(engine: engine, shape: shape)
            } else if id == Layers.room {
                room
            } else {
                ScreenView(id: id)
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { if pointer.isOver { bar(shape).transition(.opacity) } }
        .contextMenu { PictureWindowMenu(id: id) }
        .motion(Motion.quick, value: pointer.isOver)
    }

    private var room: some View {
        let live = pm.liveContent
        return ZStack {
            Color.black
            OutputPicture(look: pm.outputLook, slide: live.isLive ? live.slide : nil, layers: pm.layers.layers(on: Layers.room), isBlack: pm.isBlackScreen, player: pm.videoService?.player)
                .environment(\.mirrorsVideo, true)
        }
    }

    /// At the height of the close button that macOS draws.
    private func bar(_ shape: StreamShape?) -> some View {
        let isOnTop = pm.screens.staysOnTop(id)
        return HStack(spacing: 6) {
            if let shape, pm.isOnAir(shape) { Circle().fill(Palette.live).frame(width: 7, height: 7).accessibilityLabel(String(localized: "On air", comment: "State of the stream")) }
            Text(pm.screens.name(of: id)).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Button(String(localized: "Stay on top", comment: "Button, menu — a small window over other programs"), systemImage: isOnTop ? "pin.fill" : "pin") { pm.screens.setStaysOnTop(id, !isOnTop) }
                .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 12, weight: .medium)).frame(width: 24, height: 24).contentShape(.rect)
                .help(isOnTop ? String(localized: "Stays over other windows. Click: like any other window.", comment: "Tooltip — the pin of a small window") : String(localized: "Stay over other windows", comment: "Tooltip — the pin of a small window"))
                .accessibilityAddTraits(isOnTop ? .isSelected : [])
        }
        .foregroundStyle(.white)
        .padding(.leading, 30).padding(.trailing, 4)
        .frame(height: 28)
        .background { LinearGradient(colors: [.black.opacity(0.6), .black.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 44).frame(height: 28, alignment: .top).allowsHitTesting(false) }
    }
}

struct PictureWindowMenu: View {
    let id: UUID
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Toggle(String(localized: "Stay on top", comment: "Button, menu — a small window over other programs"), isOn: Binding(get: { pm.screens.staysOnTop(id) }, set: { pm.screens.setStaysOnTop(id, $0) }))
        Divider()
        PictureWindowToggles()
    }
}

/// Which pictures have a window of their own, in a menu.
struct PictureWindowToggles: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        ForEach(pm.screens.picturesToChoose, id: \.self) { id in
            Toggle(pm.screens.name(of: id), isOn: Binding(get: { pm.screens.isInWindow(id) }, set: { pm.screens.setInWindow(id, $0) }))
        }
    }
}

/// Beside a picture: into a window of its own, and out of it.
struct PictureWindowButton: View {
    let id: UUID
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let isOpen = pm.screens.isInWindow(id)
        Button(String(localized: "In a window of its own", comment: "Tooltip, menu — a picture, small over other programs"), systemImage: isOpen ? "pip.exit" : "pip.enter") { pm.screens.setInWindow(id, !isOpen) }
            .labelStyle(.iconOnly).buttonStyle(.quiet(isOn: isOpen))
            .help(isOpen ? String(localized: "Close its window", comment: "Tooltip — of a picture") : String(localized: "In a window of its own", comment: "Tooltip, menu — a picture, small over other programs"))
            .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}

extension EnvironmentValues {
    /// Only one surface can draw a player: on the others its pictures are drawn
    /// one by one.
    @Entry var mirrorsVideo = false
}

/// The pictures of a player that another view draws.
struct MirroredVideo: NSViewRepresentable {
    let player: AVPlayer
    var fills = false

    func makeNSView(context: Context) -> MirrorView {
        let view = MirrorView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: MirrorView, context: Context) {
        view.player = player
        view.layer?.contentsGravity = fills ? .resizeAspectFill : .resizeAspect
    }

    static func dismantleNSView(_ view: MirrorView, coordinator: ()) { view.stop() }
}

final class MirrorView: NSView {
    var player: AVPlayer?
    private var link: CADisplayLink?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(draw(at:)))
        link?.add(to: .main, forMode: .common)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func draw(at link: CADisplayLink) {
        guard let player, let picture = VideoPictures.shared.picture(of: player) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = picture
        CATransaction.commit()
    }
}

/// The picture a video is at, read once for all who draw it: whoever asks first
/// takes it, and there was nothing new for the others.
@MainActor
final class VideoPictures {
    static let shared = VideoPictures()
    /// One for each: a film in the Room and another in the foyer took the place
    /// of each other with every picture, and neither was seen.
    private var sources: [VideoPicture] = []

    func picture(of player: AVPlayer) -> IOSurface? {
        guard let item = player.currentItem else { return nil }
        var source = sources.first { $0.item === item }
        if source == nil, let new = VideoPicture(player) {
            // Those of films that are gone keep their last picture.
            sources.removeAll { $0.item == nil }
            sources.append(new)
            source = new
        }
        return source?.buffer().flatMap { CVPixelBufferGetIOSurface($0)?.takeUnretainedValue() }
    }
}
