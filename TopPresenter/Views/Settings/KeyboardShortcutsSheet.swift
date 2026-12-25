//
//  KeyboardShortcutsSheet.swift
//  TopPresenter
//
//  Every key there is. A row that is also in a menu has the menu's name: what
//  is read here is what is looked for there.
//

import SwiftUI

struct KeyboardShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct Group: Identifiable {
        let title: String
        let keys: [Key]
        var id: String { title }
        init(_ title: String, _ keys: [Key]) { (self.title, self.keys) = (title, keys) }
    }

    private struct Key: Identifiable {
        let keys: [String]
        let does: String
        var id: String { does }
        init(_ keys: String, _ does: String) { (self.keys, self.does) = (keys.split(separator: " ").map(String.init), does) }
    }

    // Typed and apart: one literal of all of them took the compiler minutes.
    private let show: Group = {
        let keys: [Key] = [
            Key("space → ⏎", String(localized: "Show the next slide", comment: "Shortcut")),
            Key("←", String(localized: "Back to the slide before", comment: "Shortcut")),
            Key("B", String(localized: "Black", comment: "Control button")),
            Key("H", String(localized: "Hide text", comment: "Button — the words leave the output, the background stays")),
            Key("F", String(localized: "Freeze", comment: "Control button")),
            Key("⇧ ⌘ P", String(localized: "Put on the screen", comment: "Menu item — opens the output window")),
            Key("⌘ esc", String(localized: "Take off the screen", comment: "Room menu — hides the output window")),
        ]
        return Group(String(localized: "On the screen", comment: "Shortcut section"), keys)
    }()

    private let choose: Group = {
        let keys: [Key] = [
            Key("1 … 9", String(localized: "A verse of the song", comment: "Shortcut — a part of a song becomes the next slide")),
            Key("C", String(localized: "The chorus", comment: "Shortcut — a part of a song becomes the next slide")),
            Key("P", String(localized: "The pre-chorus", comment: "Shortcut — a part of a song becomes the next slide")),
            Key("G", String(localized: "The bridge", comment: "Shortcut — a part of a song becomes the next slide")),
            Key("⌘ →", String(localized: "Skip to the next item, or return to it", comment: "Shortcut")),
            Key("↑ ↓", String(localized: "The row above or below", comment: "Shortcut")),
            Key("⇧ ↑ ↓", String(localized: "Extinde selecția versetelor", comment: "Shortcut")),
            Key("⌥ ← →", String(localized: "The chapter before or after", comment: "Shortcut")),
            Key("⌥ ↑ ↓", String(localized: "The book before or after", comment: "Shortcut")),
        ]
        return Group(String(localized: "Make it next", comment: "Menu — the first slide of an item"), keys)
    }()

    private let find: Group = {
        let keys: [Key] = [
            Key("⌘ K", String(localized: "Quick Search", comment: "Menu item")),
            Key("⌘ ⏎", String(localized: "Show now", comment: "Menu")),
            Key("⌥ ⏎", String(localized: "Add to the service", comment: "Button")),
            Key("⌘ O", String(localized: "Deschide", comment: "Palette key hint")),
            Key("⌘ L", String(localized: "Focus Search", comment: "Menu item")),
        ]
        return Group(String(localized: "Search", comment: "Shortcut section"), keys)
    }()

    private let go: Group = {
        var keys: [Key] = AppState.SidebarItem.numbered.enumerated().map { place, page in Key("⌘ \(place + 1)", page.localizedName) }
        keys.append(Key("⌘ Y", String(localized: "Presentation History", comment: "Menu item")))
        keys.append(Key("⌘ ,", String(localized: "Settings", comment: "Shortcut")))
        keys.append(Key("⌃ ⌘ I", String(localized: "Show or hide the right side", comment: "Shortcut — the column of the output")))
        keys.append(Key("⌃ ⌘ C", String(localized: "Chat of the stream", comment: "Menu item — shows it beside the page Live, or hides it")))
        keys.append(Key("⌘ T", String(localized: "Filă Nouă", comment: "Menu item — new tab")))
        return Group(String(localized: "Go to", comment: "Shortcut section"), keys)
    }()

    private let size: Group = {
        let keys: [Key] = [
            Key("⌘ + −", String(localized: "Larger or smaller slides", comment: "Shortcut")),
            Key("⌘ 0", String(localized: "Usual size", comment: "Menu item — of the slides on a page")),
            Key("⌥ ⌘ + −", String(localized: "Larger or smaller letters on the screen", comment: "Shortcut")),
            Key("⌥ ⌘ 0", String(localized: "Reset Font Size", comment: "Menu item")),
        ]
        return Group(String(localized: "Size", comment: "Shortcut section"), keys)
    }()

    private let files: Group = {
        let keys: [Key] = [
            Key("⌘ N", String(localized: "New service…", comment: "Menu")),
            Key("⇧ ⌘ O", String(localized: "Open a file…", comment: "Menu item — looked at and shown without being imported")),
            Key("⌘ I", String(localized: "Import Bible...", comment: "Menu item")),
            Key("⇧ ⌘ I", String(localized: "Import Songs...", comment: "Menu item")),
            Key("⌘ E", String(localized: "Export Bibles…", comment: "Menu item")),
            Key("⇧ ⌘ E", String(localized: "Exportă toate cântecele…", comment: "Menu — export every song")),
            Key("⇧ ⌘ K", String(localized: "Keyboard Shortcuts", comment: "Menu item")),
        ]
        return Group(String(localized: "Files", comment: "Shortcut section"), keys)
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(String(localized: "Keyboard Shortcuts", comment: "Menu item")).font(.system(size: 17, weight: .bold))
                Spacer()
                Button(String(localized: "Done", comment: "Button")) { dismiss() }.buttonStyle(.primary).keyboardShortcut(.defaultAction).alsoEscape { dismiss() }
            }
            .padding(.horizontal, 24).frame(height: 60)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            ScrollView {
                HStack(alignment: .top, spacing: 36) {
                    VStack(alignment: .leading, spacing: 22) { block(show); block(choose); block(find) }
                    VStack(alignment: .leading, spacing: 22) { block(go); block(size); block(files) }
                }
                .padding(24)
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            Text(String(localized: "Click a slide: it comes next. Double-click: it is shown now. Files dropped on the window are imported.", comment: "Shortcuts — what the mouse does"))
                .font(.system(size: 12)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 12)
        }
        .frame(width: 760, height: 600)
        .background(Palette.panel)
    }

    private func block(_ group: Group) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(group.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary).padding(.bottom, 4)
            ForEach(group.keys) { key in
                HStack(spacing: 4) {
                    Text(key.does).font(.system(size: 13))
                    Spacer(minLength: 12)
                    ForEach(Array(key.keys.enumerated()), id: \.offset) { KeyCap($0.element) }
                }
                .frame(minHeight: 28)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
