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
                case .poll(let card): PollBoard(card: card, canvas: canvas).opacity(isUnseen ? 0 : 1).transition(.opacity)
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

/// A question to the viewers and how they have answered, at the foot of the
/// picture.
struct PollBoard: View {
    let card: Layer.PollCard
    let canvas: BoxCanvas

    var body: some View {
        let scale = canvas.fontScale, isTall = canvas.size.height > canvas.size.width, most = card.options.map(\.votes).max() ?? 0
        VStack(alignment: .leading, spacing: 14 * scale) {
            Text(card.question).font(.onSlide(36, scale: scale, weight: .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(card.options.enumerated()), id: \.offset) { index, option in
                let shape = RoundedRectangle(cornerRadius: 10 * scale, style: .continuous), isFirst = option.votes == most && most > 0
                HStack(spacing: 14 * scale) {
                    if card.isByNumber { Text(verbatim: "\(index + 1)").fontWeight(.bold).monospacedDigit() }
                    Text(option.text).lineLimit(1)
                    Spacer(minLength: 12 * scale)
                    Text(card.share(option), format: .percent.precision(.fractionLength(0))).fontWeight(.bold).monospacedDigit()
                }
                .font(.onSlide(30, scale: scale, weight: isFirst ? .semibold : .medium))
                .padding(.horizontal, 20 * scale).frame(height: 56 * scale)
                .background(alignment: .leading) {
                    GeometryReader { place in Rectangle().fill(.white.opacity(isFirst ? 0.34 : 0.2)).frame(width: place.size.width * card.share(option)) }
                        .animation(.smooth(duration: 0.6), value: option.votes)
                }
                .background(.white.opacity(0.1), in: shape).clipShape(shape)
            }
            Text(card.isOpen && card.isByNumber ? String(localized: "Write the number into the chat", comment: "On the picture of a stream, under a question to the viewers")
                 : String(localized: "Votes: \(card.total)", comment: "How many have answered a question"))
                .font(.onSlide(24, scale: scale)).opacity(0.8)
        }
        .foregroundStyle(.white)
        .padding(32 * scale)
        .background(.black.opacity(0.72), in: .rect(cornerRadius: 24 * scale, style: .continuous))
        .frame(width: canvas.size.width * (isTall ? 0.9 : 0.42))
        .padding(.leading, canvas.size.width * 0.05)
        // Over the row of comments that phones lay over an upright picture.
        .padding(.bottom, canvas.size.height * (isTall ? 0.24 : 0.07))
        .frame(width: canvas.size.width, height: canvas.size.height, alignment: .bottomLeading)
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
                Text(card.author).font(.onSlide(28, scale: scale, weight: .bold)).lineLimit(1)
                Text(card.source).font(.onSlide(24, scale: scale)).opacity(0.75).lineLimit(1).fixedSize()
            }
            Text(card.text).font(.onSlide(40, scale: scale, weight: .medium)).lineLimit(5).fixedSize(horizontal: false, vertical: true)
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
