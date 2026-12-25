//
//  PresentationOutputView.swift
//  TopPresenter
//
//  The output: what the projector shows. Its window has no colour of its own:
//  with nothing on it, and a theme without background, what is on that display
//  can be seen.
//

import AVKit
import SwiftUI

struct PresentationOutputView: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let live = pm.liveContent
        OutputPicture(look: pm.outputLook, slide: live.isLive ? live.slide : nil, layers: pm.layers.layers(on: Layers.room), isBlack: pm.isBlackScreen, isStaged: pm.hasStagedShow,
                      isShownFromBlack: pm.isShownFromBlack, player: pm.videoService?.player)
            .ignoresSafeArea()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(OutputWindowReader { pm.outputWindowOpened($0) })
    }
}

/// A slide in front of people, in the Room or on another screen.
struct OutputPicture: View {
    let look: SlideLook
    /// nil: nothing but the background.
    let slide: PresentationManager.SlideValues?
    /// Over it, and there without one too.
    var layers: [Layer] = []
    let isBlack: Bool
    /// The window is about to be seen.
    var isStaged = false
    var isShownFromBlack = false
    var player: AVPlayer?

    var body: some View {
        // Black, or the window is about to be seen: all of it stays where it is
        // and cannot be seen. Taken down, a video behind the text began again
        // with every black.
        let isUnseen = isBlack || isStaged, slide = look.withNext(slide)
        ZStack {
            // Under a slide that comes out of black this one goes once the slide
            // is there, or the display behind the output shines through both. Not
            // a transition: that one goes as it was when the black came.
            Color.black.opacity(isBlack ? 1 : 0)
                .animation(isShownFromBlack && !isBlack ? .easeOut(duration: 0.2).delay(look.duration(of: .appear)) : nil, value: isBlack)
            if slide != nil || look.backgroundStays {
                SlideBackground(background: look.background(behind: slide)).opacity(isUnseen ? 0 : 1).transition(.opacity)
            }
            GeometryReader { geometry in
                let canvas = BoxCanvas(size: geometry.size, screen: geometry.size)
                ZStack(alignment: .topLeading) {
                    LayerStack(layers: layers.filter(\.isBehind), key: look.key, slide: slide, canvas: canvas, surface: .output, isUnseen: isUnseen)
                    ForEach(look.tokens, id: \.self) { token in
                        LayoutBox(look: look, token: token, slide: slide, canvas: canvas,
                                  surface: .output, player: player, isUnseen: isUnseen)
                    }
                    LayerStack(layers: layers.filter { !$0.isBehind }, key: look.key, slide: slide, canvas: canvas, surface: .output, isUnseen: isUnseen)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
            }
            // At once, over what is still on its way out: a box with a delay of
            // its own stayed on the black for as long.
            if isBlack { Color.black.transition(.identity) }
        }
    }
}

/// Hands over the window it is in, before it is seen.
private struct OutputWindowReader: NSViewRepresentable {
    let opened: (NSWindow) -> Void

    func makeNSView(context: Context) -> Probe { Probe(opened: opened) }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        private let opened: (NSWindow) -> Void

        init(opened: @escaping (NSWindow) -> Void) {
            self.opened = opened
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        /// SwiftUI orders the window to the front after this, on whatever
        /// display it likes: it is not seen until it is where it belongs.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.alphaValue = 0
            DispatchQueue.main.async { [opened] in
                opened(window)
                window.alphaValue = 1
            }
        }
    }
}

/// A video without controls: those are in the panel.
struct OutputVideoView: NSViewRepresentable {
    let player: AVPlayer
    var fills = false

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.allowsPictureInPicturePlayback = false
        // Control Center and the keys for music stopped the film of the hall, and
        // the app did not hear of it.
        view.updatesNowPlayingInfoCenter = false
        // Every paused frame went to the system's text recognition.
        view.allowsVideoFrameAnalysis = false
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
        view.videoGravity = fills ? .resizeAspectFill : .resizeAspect
    }
}
