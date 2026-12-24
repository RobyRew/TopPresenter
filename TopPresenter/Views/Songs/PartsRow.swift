//
//  PartsRow.swift
//  TopPresenter
//
//  Above the slides of a song: a chip for each of its parts, with the key that
//  makes it the next slide.
//

import SwiftUI

struct PartsRow: View {
    let slides: [SongSlide]
    /// The slide on the screen, else the next one: a part that is sung again
    /// is taken where it comes after it.
    let place: Int?
    let next: Int?
    let live: Int?
    let choose: (Int) -> Void
    let show: (Int) -> Void
    @Environment(\.stageInset) private var inset

    var body: some View {
        let parts = slides.parts
        ViewThatFits(in: .horizontal) {
            row(parts, isShort: false)
            row(parts, isShort: true)
            scrolled(parts)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 44)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }

    private func part(at slide: Int?) -> String? { slide.flatMap { slides.indices.contains($0) ? slides[$0].sectionKey : nil } }

    private func row(_ parts: [SongPart], isShort: Bool) -> some View {
        let nextPart = part(at: next), livePart = part(at: live)
        // Of several choruses the letter takes the one that is sung next.
        let taken = Set(Set(parts.map(\.key)).compactMap { key in key.isEmpty ? nil : part(at: slides.next(forKey: key, after: place)) })
        return HStack(spacing: 6) {
            ForEach(parts) { part in
                let slide = slides.next(after: place) { $0.sectionKey == part.id }
                PartChip(part: part, isShort: isShort, isNext: part.id == nextPart, isLive: part.id == livePart, isKeyed: taken.contains(part.id))
                    .onTapGesture(count: 2) { if let slide { show(slide) } }
                    .simultaneousGesture(TapGesture().onEnded { if let slide { choose(slide) } })
                    .accessibilityAction { if let slide { choose(slide) } }
                    .id(part.id)
            }
        }
        .padding(.horizontal, inset)
    }

    /// Too many for the width even with short names: the next one is kept in
    /// view, and a faded edge says that there are more.
    private func scrolled(_ parts: [SongPart]) -> some View {
        let fade = inset
        return ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) { row(parts, isShort: true) }
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: fade)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: fade)
                    }
                }
                .onChange(of: part(at: next), initial: true) { _, part in
                    if let part { withAnimation(Motion.quick) { scroll.scrollTo(part, anchor: .center) } }
                }
        }
    }
}

private struct PartChip: View {
    let part: SongPart
    let isShort: Bool
    let isNext: Bool
    let isLive: Bool
    /// Its key takes this one now.
    let isKeyed: Bool
    @State private var isHovered = false
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Corner.control, style: .continuous)
        HStack(spacing: isShort ? 5 : 7) {
            Capsule().fill(part.kind.color).frame(width: 4, height: 14)
            Text(isShort ? part.short : part.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            if !isShort, !part.key.isEmpty {
                Text(part.key).font(.system(size: 11, weight: .medium)).foregroundStyle(isKeyed ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            }
        }
        .padding(.leading, 7).padding(.trailing, 9)
        .frame(height: 28)
        .background(isHovered ? Palette.raisedHover : Palette.raised, in: shape)
        .overlay { shape.strokeBorder(isLive ? pm.liveColor : isNext ? appAccent : Palette.hairline, lineWidth: isLive || isNext ? 2 : 1) }
        // On the screen and sung again: both.
        .overlay { if isLive, isNext { shape.inset(by: 3).strokeBorder(appAccent, lineWidth: 1.5) } }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(part.name)
        .accessibilityAddTraits(isNext ? [.isButton, .isSelected] : .isButton)
    }

    private var help: String {
        let how = isKeyed ? String(localized: "Click or press \(part.key): next. Double-click: show now.", comment: "Tooltip — a part of a song")
                          : String(localized: "Click: next. Double-click: show now.", comment: "Tooltip — a part of a song")
        return isShort ? "\(part.name)\n\(how)" : how
    }
}
