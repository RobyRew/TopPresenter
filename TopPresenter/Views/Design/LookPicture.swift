//
//  LookPicture.swift
//  TopPresenter
//
//  A look, drawn small: the example of the look editor as it would be on the
//  screen. "Aa" on the background showed three of the looks as the same black
//  rectangle.
//

import SwiftUI

struct LookPicture: View {
    let key: String
    /// nil: what the Room wears now, with every change made to it.
    var theme: PresentationManager.Theme?
    var corner: CGFloat = 4
    @Environment(PresentationManager.self) private var pm
    /// With its background, read apart from the drawing.
    @State private var held: PresentationManager.HeldLook?

    /// The cards stay when another presenter is chosen, and drew the boxes of
    /// none until the look itself was changed.
    private struct Wanted: Equatable {
        let key: String, theme: PresentationManager.Theme?
    }

    var body: some View {
        ZStack {
            Color.black
            if theme == nil || held != nil {
                SlidePicture(key: key, slide: EditorSample.slide(for: key, pm: pm, next: nil, picture: nil), look: SlideLook(pm: pm, key: key, held: theme == nil ? nil : held))
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: corner, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Palette.hairline) }
        .task(id: Wanted(key: key, theme: theme)) {
            let new: PresentationManager.HeldLook? = if let theme { await look(theme) } else { nil }
            // It may have been another look while the picture was read.
            if !Task.isCancelled { held = new }
        }
        .accessibilityHidden(true)
    }

    /// With a small picture of its background, a still one also of a film. Its
    /// file was opened here, at full size and one after the other for each card
    /// of the strip, and the window stood still until all of them were.
    private func look(_ theme: PresentationManager.Theme) async -> PresentationManager.HeldLook? {
        guard let layout = theme.payload.standalone(key) else { return nil }
        var payload = theme.payload
        payload.profiles = [key: layout]
        var media: [String: PresentationManager.BackgroundMedia] = [:]
        if layout.background.useImage, let bookmark = layout.background.imageBookmark, let file = PresentationManager.resolveBookmark(bookmark) {
            let picture = await MediaThumbnailer.thumbnail(for: file, mediaType: PresentationManager.mediaType(forExtension: file.pathExtension))
            media[key] = .init(bookmark: bookmark, url: file, mediaType: "image", image: picture)
        }
        return PresentationManager.HeldLook(payload: payload, media: media, chords: pm.chordSettings, showsInterlinear: pm.showsInterlinear)
    }
}
