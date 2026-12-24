//
//  MainControlView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import os
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The sheets of a main window. One `.sheet(item:)`: what a sheet shows
/// travels with the request, and every request is a new sheet.
struct MainSheet: Identifiable {
    enum Content { case importFiles([URL], Set<ImportKind>), exportBible, themeEditor, shortcuts }
    let id = UUID()
    let content: Content

    static func importing(urls: [URL], kinds: Set<ImportKind>) -> MainSheet { MainSheet(content: .importFiles(urls, kinds)) }
    static var exportBible: MainSheet { MainSheet(content: .exportBible) }
    static var themeEditor: MainSheet { MainSheet(content: .themeEditor) }
    static var shortcuts: MainSheet { MainSheet(content: .shortcuts) }
}

/// The live song follows the settings its slides are cut by. With 2 lines on the
/// output and 4 to a slide from then on, → went to the fifth line.
private struct LiveSongSplit: ViewModifier {
    @Environment(PresentationManager.self) private var pm
    @Environment(\.modelContext) private var context
    private let settings = SongSlideSettings()

    func body(content: Content) -> some View {
        content.onChange(of: [String(settings.maxLines), String(settings.bilingual), settings.bracket, settings.count]) { _, _ in
            guard let id = pm.liveSongID, let song = context.currentSong(id) else { return }
            pm.refreshLiveSong(song, isCutAnew: true)
        }
    }
}

/// The main window: sidebar, the module it shows, and the panel that drives the
/// output.
struct MainControlView: View {
    @Environment(AppState.self) private var appState
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(\.modelContext) private var modelContext
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(SearchIndex.self) private var searchIndex
    @Environment(\.openWindow) private var openWindow
    @Query(sort: \SongCollection.name) private var songCollections: [SongCollection]

    @State private var sheet: MainSheet?
    @State private var showsQuickSearch = false
    @State private var isDropTarget = false
    /// Per window: one tab hiding its sidebar leaves the others alone.
    @State private var columns = NavigationSplitViewVisibility.all

    private var module: AppState.SidebarItem { appState.selectedSidebarItem }

    var body: some View {
        ZStack {
            // The task strip is BELOW the split view. As a safe-area inset it
            // lay over its columns, which do not take an outer inset.
            VStack(spacing: 0) {
                splitContent
                LibraryTaskBar().motion(Motion.standard, value: libraryTasks.progress.isRunning)
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTarget) { providers in
                handleDrop(providers: providers)
                return true
            }
            .overlay { if isDropTarget { DropTargetOverlay().transition(.opacity) } }
            .motion(Motion.quick, value: isDropTarget)
            .sheet(item: $sheet, onDismiss: syncEditedProfile) { sheetContent($0) }
            .modifier(MainCommandHandlers(sheet: $sheet, showsQuickSearch: $showsQuickSearch))
            .environment(\.isQuickSearchOpen, showsQuickSearch)

            // The palette animates itself, and whoever opens it wraps that in
            // `showHideAnimation`. An `.animation(value:)` here also moved
            // every layout change of the module switch it causes.
            if showsQuickSearch { QuickSearchPalette(isPresented: $showsQuickSearch) }
        }
        // What Finder handed over before there was a window to take it.
        .task { OpenFileRouter.windowIsReady() }
        // The profile that the panel, the preview's Edit Mode and the theme
        // editor work on is app-wide, and each window has its own module: it
        // follows this window's module, and the window that becomes key takes
        // it back.
        .onChange(of: module, initial: true) { syncEditedProfile() }
        .onKeyWindowNotification(NSWindow.didBecomeKeyNotification) { note in
            // Only when focus MOVES here from another main window. Coming back
            // from an alert, a file panel or ⌘Tab leaves the profile alone: the
            // presenter chips of the gallery choose one on purpose.
            guard let window = note.object as? NSWindow, window.sheetParent == nil, window.parent == nil else { return }
            let id = ObjectIdentifier(window)
            guard Self.lastProfileWindow != id else { return }
            let isFirst = Self.lastProfileWindow == nil
            Self.lastProfileWindow = id
            if !isFirst { syncEditedProfile() }
        }
        // ⌘K searches the verses of the translation this window shows.
        .onChange(of: libraryManager.selectedBibleModule?.id, initial: true) { _, id in
            if let id { searchIndex.indexVerses(moduleID: id) }
        }
        .onAppear {
            libraryManager.openRememberedTranslation(in: modelContext)
            startOutput()
        }
        .modifier(ScreenChangeAlert())
        .modifier(LiveSongSplit())
    }

    private var splitContent: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView()
                // On the SIDEBAR COLUMN's content, where the automatic button
                // is made. On the split view itself this did nothing.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            ContentAreaView()
                .frame(minWidth: 500)
                .overlay(alignment: .bottom) { NoticesView() }
                .inspector(isPresented: .constant(module.hasPanel)) {
                    PreviewPanelView(module: module)
                        .inspectorColumnWidth(min: 330, ideal: 360, max: 460)
                }
        }
        .navigationTitle(WindowTitle.title(of: module, in: libraryManager, collections: songCollections))
        // The saved layout of a customizable toolbar lists every item in it,
        // the automatic ones too: SwiftUI's own sidebar button came back once
        // from that list and once on its own, and opening a tab aborted with
        // "NSToolbar already contains an item with the identifier
        // …toggleSidebar". So the button is ours, and the bar's id names its
        // version: a layout saved for other items is left behind.
        .toolbar(id: "tp-toolbar-v3-\(module.rawValue)") {
            MainToolbar(module: module, columns: $columns,
                        search: { withAnimation(QuickSearchPalette.showHideAnimation) { showsQuickSearch = true } },
                        openThemeEditor: { sheet = .themeEditor })
        }
        .toolbarRole(.editor)
        .background(ToolbarDisplayModeConfigurator(toolbarID: "v3-\(module.rawValue)"))
    }

    @ViewBuilder private func sheetContent(_ request: MainSheet) -> some View {
        switch request.content {
        case .importFiles(let urls, let kinds): UniversalImportSheet(initialURLs: urls, preselectedKinds: kinds).id(request.id)
        case .exportBible: BibleExportSheet()
        case .themeEditor: LayoutEditorSheet()
        case .shortcuts: KeyboardShortcutsSheet()
        }
    }

    /// The main window that last took the edited profile.
    private static var lastProfileWindow: ObjectIdentifier?

    private func syncEditedProfile() {
        if let key = module.layoutProfileKey { presentationManager.activeProfileKey = key }
    }

    /// The window of the output is there from the start, so that the first slide
    /// does not wait for it. macOS may have opened that of the last time.
    private func startOutput() {
        presentationManager.startWatching()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if !presentationManager.window.exists { openWindow(id: WindowIdentifiers.presentation, value: "main") }
        }
    }

    /// New toolbars start showing icons AND labels.
    ///
    /// The toolbar id is per-module (see above), so every module owns a separate
    /// persisted configuration — and each one started at AppKit's icon-only
    /// default. Choosing "Icon and Text" once fixed Bible and left Songs, Media,
    /// Schedule and Slides untouched, which reads as the setting not sticking.
    ///
    /// A DEFAULT, not a lock: it seeds each toolbar once and records that, so a
    /// deliberate change afterwards is never overwritten.
    private struct ToolbarDisplayModeConfigurator: NSViewRepresentable {
        let toolbarID: String

        func makeNSView(context: Context) -> NSView { NSView(frame: .zero) }

        func updateNSView(_ nsView: NSView, context: Context) {
            let id = toolbarID
            let key = "tp_toolbarDisplayModeSeeded_\(id)"
            // Once seeded there is nothing to do. This runs on every render of
            // the window root — every selection — and used to queue a block
            // each time regardless.
            guard !UserDefaults.standard.bool(forKey: key) else { return }
            // The NSToolbar is attached after SwiftUI lays this out, so reaching
            // for it synchronously finds nothing.
            DispatchQueue.main.async {
                guard let toolbar = nsView.window?.toolbar else { return }
                guard !UserDefaults.standard.bool(forKey: key) else { return }
                UserDefaults.standard.set(true, forKey: key)
                toolbar.displayMode = .iconAndLabel
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) {
        // Provider callbacks arrive on arbitrary threads — collect behind a lock.
        let collected = OSAllocatedUnfairLock(initialState: [URL]())
        let group = DispatchGroup()

        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                defer { group.leave() }
                if let data = data as? Data,
                   let urlString = String(data: data, encoding: .utf8),
                   let url = URL(string: urlString) {
                    collected.withLock { $0.append(url) }
                }
            }
        }

        group.notify(queue: .main) {
            let urls = collected.withLock { $0 }
            guard !urls.isEmpty else { return }
            // A drop opens the same sheet as everything else. It used to take a
            // shortcut: media auto-imported with an alert, Bibles and songs
            // went to a different sheet, and unknown files raised a third
            // dialog — three outcomes from one gesture, none of which showed
            // what was about to happen.
            //
            // Straight into THIS window's sheet: the broadcast was heard only
            // by the key window, and a drag from Finder leaves Finder key, so
            // the drop was accepted and then nothing opened.
            sheet = .importing(urls: urls, kinds: [])
        }
    }
}

private struct DropTargetOverlay: View {
    var body: some View {
        ZStack {
            appAccent.opacity(0.08)
            RoundedRectangle(cornerRadius: Corner.floating).strokeBorder(appAccent, style: StrokeStyle(lineWidth: 3, dash: [8, 4])).padding(6)
            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square").font(.system(size: 44)).foregroundStyle(appAccent)
                Text(String(localized: "Drop files to import", comment: "Drag overlay")).font(.title3.weight(.semibold))
                Text(String(localized: "Bible, Songs, PowerPoint, Images, Audio, Video", comment: "Drag overlay subtitle"))
                    .font(.callout).foregroundStyle(.secondary)
            }
            .padding(36)
            .floatingSurface(in: RoundedRectangle(cornerRadius: Corner.floating))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
