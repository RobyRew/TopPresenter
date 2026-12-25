//
//  MainToolbar.swift
//  TopPresenter
//
//  The bar of the main window: the sidebar, the search, the right side, and what
//  can be put there besides. What a page makes and brings in is on that page, beside its
//  list; what changes the output is in the column of the output.
//

import SwiftUI

struct MainToolbar: CustomizableToolbarContent {
    let showsSidebar: Bool
    let toggleSidebar: () -> Void
    let search: () -> Void
    let rightSide: RightSide

    var body: some CustomizableToolbarContent {
        // Never customizable away: it is the way back to the sidebar.
        ToolbarItem(id: "sidebar.toggle", placement: .navigation) {
            Button(String(localized: "Bară laterală", comment: "Toolbar button — show/hide the sidebar"), systemImage: "sidebar.leading", action: toggleSidebar)
                .help(showsSidebar ? String(localized: "Ascunde bara laterală", comment: "Tooltip") : String(localized: "Arată bara laterală", comment: "Tooltip"))
        }
        .customizationBehavior(.disabled)

        ToolbarItem(id: "search", placement: .principal) {
            Button(action: search) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    // No `Spacer`: SwiftUI takes an item with one inside for a
                    // flexible space of the toolbar, and the button is not made.
                    Text(String(localized: "Song, verse, picture…", comment: "Toolbar search button"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: "⌘K").font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                }
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
                .padding(.horizontal, 12)
                .frame(width: 320, height: 28)
                .background(.primary.opacity(0.07), in: .capsule)
                .overlay { Capsule().strokeBorder(Palette.hairline) }
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Căutare globală — cântece, versete, media, sesiuni (⌘K)", comment: "Toolbar tooltip"))
        }

        ToolbarItem(id: "output.black", placement: .primaryAction) { BlackToggle() }.defaultCustomization(.hidden)
        ToolbarItem(id: "output.freeze", placement: .primaryAction) { FreezeToggle() }.defaultCustomization(.hidden)
        ToolbarItem(id: "output.clear", placement: .primaryAction) { HideTextToggle() }.defaultCustomization(.hidden)
        ToolbarItem(id: "output.themeEditor", placement: .primaryAction) {
            EditLookButton()
        }
        .defaultCustomization(.hidden)

        // The last one, over what it opens. Never customizable away either.
        ToolbarItem(id: "rightside.toggle", placement: .primaryAction) { RightSideButton(side: rightSide) }.customizationBehavior(.disabled)
    }
}

/// The right side of a window: the output, on the page of the stream the chat.
struct RightSide {
    static let outputKey = "showsOutputColumn"
    static let chatKey = "showsLiveChat"

    /// As it was left. Each window has its own from then on: with one setting for
    /// all, the chat closed here was gone on the second display too.
    static func wasOpen(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static func binding(_ isOpen: Binding<Bool>, _ key: String) -> Binding<Bool> {
        Binding(get: { isOpen.wrappedValue }, set: { new in
            UserDefaults.standard.set(new, forKey: key)
            withAnimation(Motion.standard) { isOpen.wrappedValue = new }
        })
    }

    let isChat: Bool
    let isOpen: Binding<Bool>
}

struct RightSideButton: View {
    let side: RightSide
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let isOpen = side.isOpen.wrappedValue
        Button { side.isOpen.wrappedValue.toggle() } label: {
            Label {
                Text(side.isChat ? String(localized: "Chat", comment: "Tab, heading — messages of the viewers of a stream") : String(localized: "Output", comment: "Toolbar button — the column at the right with what people see"))
            } icon: {
                Image(systemName: "sidebar.trailing")
                    // Somebody wrote, and nobody sees it.
                    .overlay(alignment: .topTrailing) { if side.isChat, !isOpen, studio.chat.unread > 0 { Circle().fill(appAccent).frame(width: 7, height: 7).offset(x: 3, y: -3) } }
            }
        }
        .help(side.isChat ? (isOpen ? String(localized: "Hide the chat (⌃⌘I)", comment: "Tooltip") : String(localized: "Show the chat (⌃⌘I)", comment: "Tooltip"))
                          : (isOpen ? String(localized: "The output at the foot of the page (⌃⌘I)", comment: "Tooltip — in place of its column") : String(localized: "The output in a column (⌃⌘I)", comment: "Tooltip — in place of the bar at the foot of the page")))
    }
}

extension FocusedValues {
    /// Of the window in front, for the menu.
    @Entry var rightSide: Binding<Bool>?
}

private struct BlackToggle: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Toggle(String(localized: "Black", comment: "Control button"), systemImage: pm.isBlackScreen ? "moon.fill" : "moon",
               isOn: Binding(get: { pm.isBlackScreen }, set: { _ in pm.toggleBlack() }))
            .help(String(localized: "Black picture; the slide stays under it (B)", comment: "Tooltip"))
    }
}

private struct FreezeToggle: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Toggle(String(localized: "Freeze", comment: "Control button"), systemImage: "snowflake", isOn: Binding(get: { pm.isFrozen }, set: { _ in pm.toggleFreeze() }))
            .help(String(localized: "Îngheață ieșirea — modifici liber fără să se vadă pe ecran", comment: "Toolbar tooltip"))
    }
}

private struct HideTextToggle: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues

    var body: some View {
        Toggle(String(localized: "Hide text", comment: "Button — the words leave the output, the background stays"), systemImage: "eye.slash",
               isOn: Binding(get: { pm.hidden != nil && !pm.liveContent.isLive }, set: { _ in cues.toggleHidden() }))
            .disabled(pm.hidden == nil && !pm.isShowing)
    }
}
