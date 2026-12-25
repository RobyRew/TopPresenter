//
//  ScreenView.swift
//  TopPresenter
//
//  What is in the window of a screen besides the Room, and the video of the
//  Room once more in it.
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
