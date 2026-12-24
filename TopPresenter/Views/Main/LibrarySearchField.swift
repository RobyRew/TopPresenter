//
//  LibrarySearchField.swift
//  TopPresenter
//

import SwiftUI

/// THE search field for a library list — Media, Songs, Schedule, Custom Slides.
///
/// Each module had grown its own: a capsule in Media, a corner-radius-8
/// `.quaternary` box in Songs, a corner-radius-7 `.quaternary.opacity(0.5)` box
/// in the Schedule composer, and nothing at all in Custom Slides. Same control,
/// four shapes, four paddings — the kind of drift nobody decides on, and it made
/// the modules look like separate apps stitched together.
///
/// One component instead, so a change to the search affordance lands everywhere
/// at once and a new module cannot invent a fifth variant.
struct LibrarySearchField: View {
    @Binding var text: String
    var placeholder: String
    /// Swapped for a book glyph where the field takes a Bible reference rather
    /// than a search term — the Schedule composer does this.
    var icon: String = "magnifyingglass"
    /// Whether ⌘L (View ▸ Focus Search) lands here. One field per module: with
    /// the Schedule composer open two fields answered at once, and which of
    /// them got the keyboard was down to chance.
    var answersFocusCommand = true
    /// Set to true, it takes the keyboard once and sets it back.
    var takesKeyboard: Binding<Bool> = .constant(false)

    @FocusState private var isFocused: Bool
    @Environment(\.isQuickSearchOpen) private var isQuickSearchOpen

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.callout)
                .focused($isFocused)
                // Escape clears rather than only unfocusing: with a filter
                // applied, an empty-looking list is otherwise a puzzle.
                .onExitCommand { if text.isEmpty { isFocused = false } else { text = "" } }

            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.caption)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tertiary)
                .help(String(localized: "Golește căutarea", comment: "Tooltip"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.5), in: Capsule())
        .overlay {
            // The focus ring is drawn here, on the capsule, because the plain
            // text field inside has none of its own — without it there is no way
            // to tell the field has the keyboard.
            Capsule().strokeBorder(isFocused ? appHighlight.opacity(0.85) : .clear, lineWidth: 1.5)
        }
        .motion(Motion.quick, value: isFocused)
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
        .onChange(of: takesKeyboard.wrappedValue, initial: true) { _, wanted in
            guard wanted else { return }
            takesKeyboard.wrappedValue = false
            // In the next turn: a field that is only being made does not take it.
            Task { isFocused = true }
        }
        // ⌘L (View ▸ Focus Search). The command was posted and nothing listened.
        // Not while ⌘K is open: it took the keyboard into this field, behind
        // the palette, which stayed on screen.
        .onKeyWindowNotification(.focusSearch) { _ in
            if answersFocusCommand, !isQuickSearchOpen { isFocused = true }
        }
    }
}

extension EnvironmentValues {
    /// True under a main window whose ⌘K palette is showing.
    @Entry var isQuickSearchOpen = false
}
