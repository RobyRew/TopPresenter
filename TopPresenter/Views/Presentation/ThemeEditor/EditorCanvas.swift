//
//  EditorCanvas.swift
//  TopPresenter
//
//  The screen in the theme editor: what the projector would show, and the
//  frames of the boxes over it.
//

import SwiftData
import SwiftUI

/// An effect to play on the canvas. Another `run` plays it again.
struct TransitionDemo: Equatable {
    var raw = "fade"
    var run = 0
}

struct EditorCanvas: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @Query(newestPicture) private var pictures: [MediaItem]
    @Binding var selection: BoxIdentity?
    let demo: TransitionDemo
    /// The slide whose look is edited; nil: one of the presenter, or an example.
    var own: PresentationManager.SlideValues?
    @FocusState private var isFocused: Bool

    private static var newestPicture: FetchDescriptor<MediaItem> {
        var newest = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.mediaType == "image" }, sortBy: [SortDescriptor(\.importDate, order: .reverse)])
        newest.fetchLimit = 1
        return newest
    }

    var body: some View {
        let display = pm.displays.picture, look = pm.look()
        let slide = own ?? EditorSample.slide(for: look.key, pm: pm, next: cues.nextCue, picture: pictures.first)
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
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Corner.small))
            .overlay { RoundedRectangle(cornerRadius: Corner.small).strokeBorder(Palette.hairline) }
            // Not cut off at the edge of the slide: a box can reach to it.
            .overlay { GeometryReader { TextBoxEditOverlay(canvasSize: $0.size, selection: $selection) } }
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            // Chosen in the list as well: the arrow keys move it.
            .onChange(of: selection) { if selection != nil { isFocused = true } }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow], phases: [.down, .repeat], action: nudge)
            .onKeyPress(.escape) {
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
