//
//  MainToolbar.swift
//  TopPresenter
//
//  The bar of the main window: the sidebar, the search, and what can be put
//  there besides. What a page makes and brings in is on that page, beside its
//  list; what changes the output is in the column of the output.
//

import SwiftUI

struct MainToolbar: CustomizableToolbarContent {
    let showsSidebar: Bool
    let toggleSidebar: () -> Void
    let search: () -> Void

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
    }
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
