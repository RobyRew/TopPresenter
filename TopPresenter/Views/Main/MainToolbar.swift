//
//  MainToolbar.swift
//  TopPresenter
//
//  The toolbar of the main window. Every module has the same things in the same
//  places: the sidebar button, what the module works on, "+", search, screens.
//  What the panel beside the content already offers (black, freeze, clear, the
//  theme editor) is left out of the bar and can be added with Customize.
//

import SwiftUI

struct MainToolbar: CustomizableToolbarContent {
    let module: AppState.SidebarItem
    @Binding var columns: NavigationSplitViewVisibility
    let search: () -> Void
    let openThemeEditor: () -> Void

    @AppStorage("bibleViewMode") private var bibleViewMode = LibraryViewMode.list

    var body: some CustomizableToolbarContent {
        // Never customizable away: it is the way back to the sidebar.
        ToolbarItem(id: "sidebar.toggle", placement: .navigation) {
            Button(String(localized: "Bară laterală", comment: "Toolbar button — show/hide the sidebar"), systemImage: "sidebar.leading") {
                withAnimation(Motion.standard) { columns = columns == .detailOnly ? .all : .detailOnly }
            }
            .help(columns == .detailOnly
                  ? String(localized: "Arată bara laterală", comment: "Tooltip")
                  : String(localized: "Ascunde bara laterală", comment: "Tooltip"))
        }
        .customizationBehavior(.disabled)

        if module == .bible {
            ToolbarItem(id: "bible.picker", placement: .navigation) { BibleModulePicker() }
                .customizationBehavior(.disabled)
            ToolbarItem(id: "bible.viewMode") { LibraryViewModeToggle(mode: $bibleViewMode) }
        }

        if AppState.SidebarItem.contentItems.contains(module) || module == .history {
            ToolbarItem(id: "library.add", placement: .navigation) { AddMenu(module: module) }
        }

        ToolbarItem(id: "search") {
            Button(action: search) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                    Text(String(localized: "Caută…", comment: "Toolbar search button"))
                    Spacer(minLength: 24)
                    Text(verbatim: "⌘K").foregroundStyle(.tertiary)
                }
                .foregroundStyle(.secondary)
                .frame(width: 170)
            }
            .buttonStyle(.bordered)
            .help(String(localized: "Căutare globală — cântece, versete, media, sesiuni (⌘K)", comment: "Toolbar tooltip"))
        }

        ToolbarItem(id: "output.screen", placement: .primaryAction) { ScreensMenu() }
        ToolbarItem(id: "output.black", placement: .primaryAction) { BlackToggle() }
            .defaultCustomization(module.hasPanel ? .hidden : .visible)
        ToolbarItem(id: "output.freeze", placement: .primaryAction) { FreezeToggle() }
            .defaultCustomization(module.hasPanel ? .hidden : .visible)
        ToolbarItem(id: "output.clear", placement: .primaryAction) { ClearButton() }
            .defaultCustomization(module.hasPanel ? .hidden : .visible)
        ToolbarItem(id: "output.themeEditor", placement: .primaryAction) {
            Button(String(localized: "Editor de Teme", comment: "Toolbar button"), systemImage: "paintbrush.pointed", action: openThemeEditor)
                .help(String(localized: "Deschide Editorul de Teme — casete, text, fundal, ieșire", comment: "Toolbar tooltip"))
        }
        .defaultCustomization(.hidden)
    }
}

/// What a module can make, bring in and send out, in one menu: a click does
/// the first, the arrow lists them all.
struct AddMenu: View {
    let module: AppState.SidebarItem
    @Environment(LibraryManager.self) private var library

    var body: some View {
        switch module {
        case .bible:
            menu(String(localized: "Import Bible", comment: "Button"), "square.and.arrow.down", { Notification.Name.postImport(.bible) }) {
                importButton(.bible, String(localized: "Import Bible...", comment: "Menu item"))
                Divider()
                Button(String(localized: "Export Bibles…", comment: "Menu item"), systemImage: "square.and.arrow.up") {
                    NotificationCenter.default.post(name: .exportBible, object: nil)
                }
            }
        case .songs:
            menu(String(localized: "Cântec nou", comment: "Button — create a song"), "plus", LibraryAction.newSong.post) {
                button(String(localized: "Cântec nou", comment: "Button — create a song"), "plus", .newSong)
                importButton(.song, String(localized: "Import Songs...", comment: "Menu item"))
                Divider()
                button(String(localized: "Exportă toate cântecele…", comment: "Menu — export every song"), "square.and.arrow.up", .exportSongs)
            }
        case .media:
            Button(String(localized: "Add Media", comment: "Toolbar button"), systemImage: "plus") { Notification.Name.postImport(.media) }
                .help(String(localized: "Import media files", comment: "Toolbar tooltip"))
        case .schedule:
            menu(String(localized: "New Schedule", comment: "Toolbar button"), "plus", LibraryAction.newSession.post) {
                button(String(localized: "New Schedule", comment: "Toolbar button"), "plus", .newSession)
                button(String(localized: "Add Item", comment: "Toolbar button"), "text.badge.plus", .addToSession)
                    .disabled(library.selectedSchedule == nil)
                Divider()
                importButton(.session, String(localized: "Importă sesiuni…", comment: "Menu item"))
            }
        case .customSlides:
            menu(String(localized: "New Slide", comment: "Toolbar button"), "plus", LibraryAction.newSlide.post) {
                button(String(localized: "New Slide", comment: "Toolbar button"), "plus", .newSlide)
                Divider()
                importButton(.slides, String(localized: "Importă slide-uri…", comment: "Menu item"))
                button(String(localized: "Exportă slide-urile…", comment: "Menu item"), "square.and.arrow.up", .exportSlides)
            }
        case .history:
            button(String(localized: "Export", comment: "Button"), "square.and.arrow.up", .exportHistory)
        case .settings:
            EmptyView()
        }
    }

    private func menu(_ title: String, _ symbol: String, _ first: @escaping () -> Void, @ViewBuilder items: () -> some View) -> some View {
        Menu { items() } label: { Label(title, systemImage: symbol) } primaryAction: { first() }
            .help(title)
    }

    private func button(_ title: String, _ symbol: String, _ action: LibraryAction) -> some View {
        Button(title, systemImage: symbol, action: action.post)
    }

    private func importButton(_ kind: ImportKind, _ title: String) -> some View {
        Button(title, systemImage: "square.and.arrow.down") { Notification.Name.postImport(kind) }
    }
}

struct ScreensMenu: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        @Bindable var pm = pm
        Menu(String(localized: "Screens", comment: "Toolbar button"), systemImage: "rectangle.on.rectangle") {
            Picker(String(localized: "Screens", comment: "Toolbar button"), selection: $pm.chosenDisplay) { DisplayChoices() }
                .pickerStyle(.inline)
                .labelsHidden()
        }
        .help(String(localized: "Ecranul pe care se proiectează", comment: "Tooltip"))
    }
}
