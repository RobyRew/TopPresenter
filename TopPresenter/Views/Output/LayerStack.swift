//
//  LayerStack.swift
//  TopPresenter
//
//  The layers that are on for a screen, over its slide. They are there without
//  a slide too, and black covers them.
//

import SwiftUI

struct LayerStack: View {
    let layers: [Layer]
    /// Of the presenter that is live: a layer can show a reference.
    let key: String
    let slide: PresentationManager.SlideValues?
    let canvas: BoxCanvas
    let surface: SlideSurface
    var isUnseen = false
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(layers) { layer in
                switch layer.content {
                case .camera(let box): CameraPicture(box: box, canvas: canvas, surface: surface, isUnseen: isUnseen).transition(.opacity)
                case .message(let card): MessageCard(card: card, canvas: canvas).opacity(isUnseen ? 0 : 1).transition(.opacity)
                case .text, .media:
                    LayoutBox(look: layer.look(pm, key: key), token: layer.token, slide: slide ?? PresentationManager.SlideValues(), canvas: canvas,
                              surface: surface, isUnseen: isUnseen)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: canvas.size.width, height: canvas.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// A message out of the chat: who wrote it, where, and what. YouTube asks that
/// the place it comes from is always there.
struct MessageCard: View {
    let card: Layer.ChatCard
    let canvas: BoxCanvas

    var body: some View {
        let scale = canvas.fontScale, isTall = canvas.size.height > canvas.size.width
        VStack(alignment: .leading, spacing: 8 * scale) {
            HStack(spacing: 12 * scale) {
                Text(card.author).font(.system(size: 28 * scale, weight: .bold)).lineLimit(1)
                Text(card.source).font(.system(size: 24 * scale)).opacity(0.75).lineLimit(1).fixedSize()
            }
            Text(card.text).font(.system(size: 40 * scale, weight: .medium)).lineLimit(5).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 32 * scale)
        .padding(.vertical, 24 * scale)
        .background(.black.opacity(0.72), in: .rect(cornerRadius: 24 * scale, style: .continuous))
        .frame(maxWidth: canvas.size.width * (isTall ? 0.9 : 0.5), alignment: .leading)
        .padding(.leading, canvas.size.width * 0.05)
        // Under the row of names that phones lay over an upright picture.
        .padding(.top, canvas.size.height * (isTall ? 0.14 : 0.07))
        .frame(width: canvas.size.width, height: canvas.size.height, alignment: .topLeading)
    }
}
