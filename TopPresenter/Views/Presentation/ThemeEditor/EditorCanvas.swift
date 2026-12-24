//
//  EditorCanvas.swift
//  TopPresenter
//
//  The screen in the theme editor: what the projector would show, and the
//  frames of the boxes over it.
//

import SwiftUI

/// An effect to play on the canvas. Another `run` plays it again.
struct TransitionDemo: Equatable {
    var raw = "fade"
    var run = 0
}

struct EditorCanvas: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var library
    @Binding var selection: BoxIdentity?
    let demo: TransitionDemo
    @FocusState private var isFocused: Bool

    var body: some View {
        let display = pm.displays.target, look = pm.look()
        let slide = EditorSample.slide(for: look.key, pm: pm, library: library)
        Color.black
            .aspectRatio(display.aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let canvas = BoxCanvas(size: geometry.size, screen: display.frame.size)
                    ZStack(alignment: .topLeading) {
                        SlideBackground(background: look.background)
                        // The new identity takes the content off and puts it
                        // back, which is what plays the effect.
                        ZStack(alignment: .topLeading) {
                            ForEach(look.tokens, id: \.self) { LayoutBox(look: look, token: $0, slide: slide, canvas: canvas, surface: .editor) }
                        }
                        .id(demo.run)
                        .transition(PresentationManager.transition(in: demo.raw, out: demo.raw))
                        .allowsHitTesting(false)
                        TextBoxEditOverlay(canvasSize: geometry.size, showsHiddenBoxes: true, selection: Binding(
                            get: { selection }, set: { selection = $0; isFocused = true }))
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Corner.card))
            .overlay { RoundedRectangle(cornerRadius: Corner.card).strokeBorder(.separator) }
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat], action: nudge)
            .onKeyPress(.escape) {
                // With nothing selected Esc is the sheet's.
                guard selection != nil else { return .ignored }
                selection = nil
                return .handled
            }
            .onDeleteCommand { if let selection { pm.remove(selection, selection: $selection) } }
    }

    /// By a hundredth of the screen; five with ⇧.
    private func nudge(_ press: KeyPress) -> KeyPress.Result {
        guard let selection else { return .ignored }
        let step = press.modifiers.contains(.shift) ? 0.05 : 0.01
        var frame = pm.boxFrame(for: selection)
        switch press.key {
        case .leftArrow: frame.x -= step
        case .rightArrow: frame.x += step
        case .upArrow: frame.y -= step
        default: frame.y += step
        }
        pm.setBoxFrame(frame, for: selection)
        return .handled
    }
}
