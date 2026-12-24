//
//  PresentationPreviewCard.swift
//  TopPresenter
//
//  The output as it is, or as it will be, at the size of the panel.
//

import AVFoundation
import SwiftUI

struct PresentationPreviewCard: View {
    @Environment(PresentationManager.self) private var pm

    /// The presenter the next slide goes out in.
    let key: String
    /// What Show would put on the output; nil: nothing is chosen.
    let next: PresentationManager.SlideValues?
    /// Without it always the next slide, whatever is on the output, and nothing
    /// written over it: the Media module looks at its file here.
    var followsOutput = true
    /// Boxes can be moved on it. Not in Sessions, whose items are of several
    /// presenters: with the edit mode left on in another module, what is live
    /// was not shown there.
    var placesBoxes = true
    /// Plays the video of the next slide here. Never the player of the output:
    /// only one surface can draw it.
    var player: AVPlayer?

    var body: some View {
        // With the output frozen this shows what is being prepared, and while
        // boxes are placed the presenter they belong to: the button for that lit
        // up and nothing came when another one was live.
        let isPlacing = followsOutput && placesBoxes && pm.isEditMode && self.key == pm.activeProfileKey
        let isLive = followsOutput && pm.liveContent.isLive && !(pm.isFrozen && next != nil)
            && !(isPlacing && PresentationManager.contentKey(for: pm.liveContent.contentType) != pm.activeProfileKey)
        let isNext = !isLive && next != nil
        // What is live, in its own layout, whichever panel this is.
        let key = isLive ? PresentationManager.contentKey(for: pm.liveContent.contentType) : key
        let look = isLive && pm.themePreview == nil ? pm.outputLook : pm.previewLook(in: key)
        // With nothing chosen, fixed texts and clocks can still be placed.
        let slide = isLive ? pm.liveContent.slide : next ?? (isPlacing ? PresentationManager.SlideValues() : nil)
        let display = pm.displays.target
        Color.clear
            .aspectRatio(display.aspectRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let canvas = BoxCanvas(size: geometry.size, screen: display.frame.size)
                    ZStack(alignment: .topLeading) {
                        // In place of whatever is on that display.
                        Color.black
                        SlideBackground(background: look.background, plays: false)
                        // The output going black or frozen is written over this,
                        // which goes on showing the slide.
                        ForEach(look.tokens, id: \.self) { token in
                            LayoutBox(look: look, token: token, slide: slide, canvas: canvas, surface: .preview,
                                      player: isLive ? nil : player, opacity: isNext && followsOutput ? 0.6 : 1)
                        }
                        if followsOutput {
                            if isPlacing, key == pm.activeProfileKey { TextBoxEditOverlay(canvasSize: geometry.size, showsHiddenBoxes: false) }
                            badges(isNext: isNext, isTransparent: look.background.isTransparent, display)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Corner.small))
            .overlay {
                RoundedRectangle(cornerRadius: Corner.small)
                    .strokeBorder(isNext && followsOutput ? AnyShapeStyle(.blue.opacity(0.5)) : AnyShapeStyle(.separator))
            }
    }

    private func badges(isNext: Bool, isTransparent: Bool, _ display: OutputDisplay) -> some View {
        VStack {
            HStack(spacing: 4) {
                Spacer()
                if pm.isPutAway { Badge(String(localized: "ASCUNS", comment: "Preview badge — the output window is hidden while something is live"), tint: .gray, isSolid: true) }
                if pm.isBlackScreen { Badge(String(localized: "NEGRU", comment: "Preview badge — output is black"), tint: .red, isSolid: true) }
                if pm.isFrozen { Badge(String(localized: "ÎNGHEȚAT", comment: "Preview badge — output frozen"), tint: .orange, isSolid: true) }
                if isNext { Badge(String(localized: "PREVIEW", comment: "Preview card badge"), tint: .blue, isSolid: true) }
            }
            Spacer()
            HStack(spacing: 4) {
                if isTransparent, !pm.isBlackScreen {
                    Badge(String(localized: "Transparent", comment: "Preview badge"), systemImage: "checkerboard.rectangle", tint: .black.opacity(0.55), isSolid: true)
                }
                Spacer()
                Badge("\(Int(display.resolution.width))×\(Int(display.resolution.height)) · \(display.aspectRatioLabel)", tint: .black.opacity(0.55), isSolid: true)
            }
        }
        .padding(6)
    }
}
