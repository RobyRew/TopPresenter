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
    @Environment(OpenedFiles.self) private var opened
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content
            .onKeyWindowNotification(.importFiles) { note in
                sheet = .importing(urls: note.userInfo?["urls"] as? [URL] ?? [],
                                   kinds: Set((note.userInfo?["kinds"] as? [String] ?? []).compactMap(ImportKind.init)))
            }
            .onKeyWindowNotification(.openFiles) { note in
                if let files = note.userInfo?["urls"] as? [URL] { return open(files) }
                Task { if let files = await OpenPanel.files() { open(files) } }
            }
            .onKeyWindowNotification(.exportBible) { _ in sheet = .exportBible }
            .onKeyWindowNotification(.showKeyboardShortcuts) { _ in sheet = .shortcuts }
            .modifier(Navigation(showsQuickSearch: $showsQuickSearch))
            // The window of the output is there from the start; this makes it
            // again. Where it is, `PresentationCommandRouter` brings it back.
            .onReceive(NotificationCenter.default.publisher(for: .startPresentation)) { _ in
                if !pm.window.exists { openWindow(id: WindowIdentifiers.presentation, value: "main") }
            }
    }

    /// What cannot be shown from its file is offered for import.
    private func open(_ files: [URL]) {
        Task {
            let (open, rest) = await OpenedFiles.sort(files)
            if !open.isEmpty {
                appState.selectedSidebarItem = .opened
                Task { await opened.open(open) }
            }
            if !rest.isEmpty { sheet = .importing(urls: rest, kinds: []) }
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
                .onKeyWindowNotification(.focusSearch) { note in
                    guard let request = note.object as? SearchRequest, !showsQuickSearch else { return }
                    // When the fields of the page have heard it.
                    Task { if !request.isTaken { open() } }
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
