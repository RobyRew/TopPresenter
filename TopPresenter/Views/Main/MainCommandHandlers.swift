//
//  MainCommandHandlers.swift
//  TopPresenter
//
//  The menu commands the front window answers. Black, freeze, clear and the font
//  size belong to the output, not to a window: `PresentationCommandRouter`.
//

import SwiftUI

struct MainCommandHandlers: ViewModifier {
    @Binding var sheet: MainSheet?
    @Binding var showsQuickSearch: Bool

    @Environment(AppState.self) private var appState
    @Environment(PresentationManager.self) private var pm
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .onKeyWindowNotification(.importFiles) { note in
                sheet = .importing(urls: note.userInfo?["urls"] as? [URL] ?? [],
                                   kinds: Set((note.userInfo?["kinds"] as? [String] ?? []).compactMap(ImportKind.init)))
            }
            .onKeyWindowNotification(.exportBible) { _ in sheet = .exportBible }
            .onKeyWindowNotification(.openLayoutEditor) { _ in sheet = .themeEditor }
            .onKeyWindowNotification(.showKeyboardShortcuts) { _ in sheet = .shortcuts }
            .modifier(Navigation(showsQuickSearch: $showsQuickSearch))
            .onKeyWindowNotification(.startPresentation) { _ in
                openWindow(id: WindowIdentifiers.presentation, value: "main")
            }
    }

    private struct Navigation: ViewModifier {
        @Binding var showsQuickSearch: Bool
        @Environment(AppState.self) private var appState

        func body(content: Content) -> some View {
            content
                .onKeyWindowNotification(.openModule) { note in
                    if let module = (note.userInfo?["module"] as? String).flatMap(AppState.SidebarItem.init) { appState.selectedSidebarItem = module }
                }
                .onKeyWindowNotification(.libraryAction) { note in
                    guard let action = LibraryAction.from(note) else { return }
                    // It takes the keyboard to a field or a sheet behind it.
                    if showsQuickSearch { withAnimation(QuickSearchPalette.showHideAnimation) { showsQuickSearch = false } }
                    appState.pendingAction = action
                    appState.selectedSidebarItem = action.module
                }
                .onKeyWindowNotification(.quickSearch) { _ in open() }
                // The Bible module has no search field of its own: a reference
                // is typed in the palette.
                .onKeyWindowNotification(.focusSearch) { _ in
                    if appState.selectedSidebarItem == .bible, !showsQuickSearch { open() }
                }
        }

        private func open() { withAnimation(QuickSearchPalette.showHideAnimation) { showsQuickSearch = true } }
    }
}

extension View {
    /// Carries out the actions asked of this module, including the one that
    /// brought the window here.
    func onLibraryAction(of module: AppState.SidebarItem, _ perform: @escaping (LibraryAction) -> Void) -> some View {
        modifier(LibraryActionReceiver(module: module, perform: perform))
    }
}

private struct LibraryActionReceiver: ViewModifier {
    let module: AppState.SidebarItem
    let perform: (LibraryAction) -> Void
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        content.onChange(of: appState.pendingAction, initial: true) { _, action in
            guard let action, action.module == module else { return }
            appState.pendingAction = nil
            perform(action)
        }
    }
}
