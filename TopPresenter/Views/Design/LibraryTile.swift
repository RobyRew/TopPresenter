//
//  LibraryTile.swift
//  TopPresenter
//
//  A tile of a grid: the same card, selection and clicks for sessions, slides,
//  songs and media.
//

import SwiftUI

extension View {
    func libraryTile(isSelected: Bool) -> some View { modifier(LibraryTile(isSelected: isSelected)) }

    /// A click selects at once, a double click opens. Two stacked
    /// `onTapGesture`s hold the first click back until the time for a second
    /// one has passed, so selecting felt dead.
    func clicks(select: @escaping () -> Void, open: @escaping () -> Void) -> some View {
        gesture(TapGesture(count: 2).onEnded(open)).simultaneousGesture(TapGesture().onEnded(select))
    }
}

private struct LibraryTile: ViewModifier {
    let isSelected: Bool
    @State private var isHovered = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        content
            .background(isSelected ? AnyShapeStyle(appHighlight.opacity(0.16)) : AnyShapeStyle(.quaternary.opacity(isHovered ? 0.7 : 0.4)), in: shape)
            .clipShape(shape)
            .overlay { shape.strokeBorder(isSelected ? appHighlight : .clear, lineWidth: 2) }
            .contentShape(shape)
            .onHover { isHovered = $0 }
            .motion(Motion.quick, value: isHovered)
            .motion(Motion.quick, value: isSelected)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The grid of a library. Not for the songs: with tens of thousands of cells
/// that one is a table (`VirtualList`).
struct LibraryGrid<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    @ViewBuilder let tile: (Item) -> Tile

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 220), spacing: 10)], spacing: 10) {
                ForEach(items) { tile($0) }
            }
            .padding(12)
        }
    }
}
