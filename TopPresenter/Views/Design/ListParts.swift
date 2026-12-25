//
//  ListParts.swift
//  TopPresenter
//
//  What stands over and beside a list: the field that filters it, the button
//  that adds to it, the edge that makes it wider.
//

import AppKit
import SwiftUI

/// A list and a stage, with an edge between them that can be dragged. As wide
/// on every page: nothing jumps between them.
struct ListAndStage<Rows: View, Middle: View>: View {
    /// The list alone, as wide as the page.
    var isListOnly = false
    @ViewBuilder let list: () -> Rows
    @ViewBuilder let stage: () -> Middle
    @AppStorage("listColumnWidth") private var width = Double(Column.list)

    var body: some View {
        HStack(spacing: 0) {
            list().frame(width: isListOnly ? nil : min(max(width, 200), 420)).frame(maxWidth: isListOnly ? .infinity : nil)
            if !isListOnly {
                PaneDivider(value: { width }) { start, moved in width = min(max(start + moved, 200), 420) }
                stage().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Palette.stage)
    }
}

/// The edge between two panes, wide enough to be caught.
struct PaneDivider: View {
    let value: () -> Double
    let onDrag: (_ start: Double, _ moved: Double) -> Void
    @State private var start: Double?
    @State private var isPointed = false

    var body: some View {
        Rectangle()
            .fill(isPointed || start != nil ? appAccent : Palette.hairline)
            .frame(width: 1)
            .overlay {
                Color.clear.frame(width: 9).contentShape(.rect)
                    .onHover { inside in
                        // In a drag the pointer leaves the strip; the cursor stays.
                        guard start == nil, inside != isPointed else { return }
                        isPointed = inside
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    // GLOBAL: the strip moves while it is dragged, and measured
                    // against itself the distance fed back into the drag and it
                    // shook.
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let from = start ?? value()
                            start = from
                            onDrag(from, drag.translation.width)
                        }
                        .onEnded { _ in start = nil })
            }
            .zIndex(1)
            .onDisappear { if isPointed { NSCursor.pop() } }
    }
}

/// The filter of a list. Escape empties it; ⌘L goes there.
struct FilterField: View {
    @Binding var text: String
    let prompt: String
    var systemImage = "magnifyingglass"
    /// One field of a window answers ⌘L.
    var answersFocusCommand = true
    /// Return; without it nothing happens.
    var submit: (() -> Void)?
    /// Set to true, it takes the keyboard once and sets it back.
    var takesKeyboard: Binding<Bool> = .constant(false)

    @FocusState private var isFocused: Bool
    @Environment(\.isQuickSearchOpen) private var isQuickSearchOpen

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Corner.control, style: .continuous)
        HStack(spacing: 6) {
            Image(systemName: systemImage).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)
                // Handled without anything to do too: let go, it pressed the
                // default button of the sheet, and all that was ticked was imported.
                .onKeyPress(keys: [.return, .enter]) { _ in submit?(); return .handled }
                // Escape clears rather than only unfocusing: with a filter
                // applied, an empty-looking list is otherwise a puzzle.
                .onExitCommand { if text.isEmpty { isFocused = false } else { text = "" } }
            if !text.isEmpty {
                Button(String(localized: "Golește căutarea", comment: "Tooltip"), systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(.primary.opacity(0.06), in: shape)
        .overlay { shape.strokeBorder(isFocused ? appAccent : Palette.hairline, lineWidth: isFocused ? 2 : 1) }
        .motion(Motion.quick, value: isFocused)
        .contentShape(shape)
        .onTapGesture { isFocused = true }
        .background(ClickElsewhere(isAwaited: isFocused) { isFocused = false })
        .onChange(of: takesKeyboard.wrappedValue, initial: true) { _, wanted in
            guard wanted else { return }
            takesKeyboard.wrappedValue = false
            // In the next turn: a field that is only being made does not take it.
            Task { isFocused = true }
        }
        // Not while ⌘K is open: it took the keyboard into this field, behind
        // the palette, which stayed on screen.
        .onKeyWindowNotification(.focusSearch) { note in
            guard answersFocusCommand, !isQuickSearchOpen else { return }
            (note.object as? SearchRequest)?.isTaken = true
            isFocused = true
        }
    }
}

extension KeyEquivalent {
    /// The other Return, on the keypad.
    static let enter = KeyEquivalent("\u{3}")
}

/// ⌘L. Untaken, there is no field on the page: the search over everything opens.
@MainActor
final class SearchRequest { var isTaken = false }

/// Slides and buttons do not take the keyboard from a field on macOS: something
/// was typed, a verse clicked, and Space wrote a space instead of showing it.
private struct ClickElsewhere: NSViewRepresentable {
    let isAwaited: Bool
    let action: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) {
        view.action = action
        view.watch(isAwaited)
    }

    final class Watcher: NSView {
        var action: (() -> Void)?
        private var monitor: Any?

        func watch(_ isAwaited: Bool) {
            guard isAwaited != (monitor != nil) else { return }
            guard isAwaited else { return stop() }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                if let self, event.window === window, !bounds.contains(convert(event.locationInWindow, from: nil)) { action?() }
                return event
            }
        }

        private func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        isolated deinit { stop() }
    }
}

extension EnvironmentValues {
    /// True under a main window whose ⌘K palette is showing.
    @Entry var isQuickSearchOpen = false
}

/// Beside the field of a list: what can be made there and brought in.
struct AddButton<Items: View>: View {
    let title: String
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu(content: items) { Image(systemName: "plus").font(.system(size: 13, weight: .medium)) }
            .menuStyle(.button)
            .buttonStyle(TileButtonStyle(height: 30, size: 13))
            .menuIndicator(.hidden)
            .frame(width: 30, height: 30)
            .help(title)
            .accessibilityLabel(title)
    }
}

/// Rows under each other or cards beside each other, where a page has both.
struct ListOrGrid<Items: View>: View {
    /// "list" or "grid".
    @Binding var mode: String
    /// What else there is to say about how they are shown.
    @ViewBuilder let items: () -> Items

    var body: some View {
        let title = String(localized: "Listă sau grilă", comment: "View mode picker")
        Menu {
            Picker(title, selection: $mode) {
                Label(String(localized: "Listă", comment: "View mode"), systemImage: "list.bullet").tag("list")
                Label(String(localized: "Grilă", comment: "View mode"), systemImage: "square.grid.2x2").tag("grid")
            }
            .pickerStyle(.inline).labelsHidden()
            items()
        } label: { Image(systemName: mode == "grid" ? "square.grid.2x2" : "list.bullet").font(.system(size: 13, weight: .medium)) }
            .menuStyle(.button)
            .buttonStyle(TileButtonStyle(height: 30, size: 13))
            .menuIndicator(.hidden)
            .frame(width: 30, height: 30)
            .help(title)
            .accessibilityLabel(title)
    }
}

extension ListOrGrid where Items == EmptyView {
    init(mode: Binding<String>) { self.init(mode: mode) { EmptyView() } }
}

/// One of a few kinds a list or a grid can be of.
struct FilterChip: View {
    let title: String
    var systemImage: String?
    var count: Int?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage { Image(systemName: systemImage).imageScale(.small) }
                Text(title)
                if let count { Text(verbatim: "\(count)").monospacedDigit().foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.secondary)) }
            }
        }
        .buttonStyle(QuietButtonStyle(isOn: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The dots at the end of a header or a row.
struct MoreMenu<Items: View>: View {
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu(content: items) { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
    }
}
