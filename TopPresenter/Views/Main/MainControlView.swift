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
    enum Content { case importFiles([URL], Set<ImportKind>), exportBible, shortcuts }
    let id = UUID()
    let content: Content

    static func importing(urls: [URL], kinds: Set<ImportKind>) -> MainSheet { MainSheet(content: .importFiles(urls, kinds)) }
    static var exportBible: MainSheet { MainSheet(content: .exportBible) }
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
            pm.refreshLiveSong(song)
        }
    }
}

/// The main window: the sidebar, a page, and the column of the output, which is
/// the same on every page.
struct MainControlView: View {
    @Environment(AppState.self) private var appState
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var modelContext
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(SearchIndex.self) private var searchIndex
    @Environment(\.openWindow) private var openWindow

    @State private var sheet: MainSheet?
    @State private var showsQuickSearch = false
    @State private var isDropTarget = false
    /// Per window: one tab hiding its sidebar leaves the others alone.
    @State private var wantsSidebar = true
    /// Over the page, where there is no room beside it.
    @State private var showsFloatingSidebar = false
    @State private var size = CGSize(width: 1440, height: 900)
    @AppStorage("outputColumnWidth") private var outputWidth = Double(Column.output)
    @AppStorage(LiveSide.key) private var chatWidth = LiveSide.usual
    @State private var showsOutput = RightSide.wasOpen(RightSide.outputKey)
    /// What is chosen on the page of the stream, for the chat beside it too.
    @State private var live = LiveDesk()
    /// Without the sidebar.
    @State private var inside: CGFloat = 1240

    private var page: AppState.SidebarItem { appState.selectedSidebarItem }
    private var isWide: Bool { size.width >= Column.sidebarFloatsUnder }

    var body: some View {
        // The task strip is BELOW the split view. As a safe-area inset it lay
        // over its columns, which do not take an outer inset.
        VStack(spacing: 0) {
            splitContent
            LibraryTaskBar().motion(Motion.standard, value: libraryTasks.progress.isRunning)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onChange(of: isWide) { showsFloatingSidebar = false }
        .onDrop(of: [.fileURL], isTargeted: $isDropTarget) { providers in
            handleDrop(providers: providers)
            return true
        }
        .overlay { if isDropTarget { DropTargetOverlay().transition(.opacity) } }
        .motion(Motion.quick, value: isDropTarget)
        .sheet(item: $sheet) { sheetContent($0) }
        .modifier(MainCommandHandlers(sheet: $sheet, showsQuickSearch: $showsQuickSearch))
        .modifier(OutputKeys(isSearching: showsQuickSearch))
        .environment(\.isQuickSearchOpen, showsQuickSearch)
        // What Finder handed over before there was a window to take it.
        .task { OpenFileRouter.windowIsReady() }
        // ⌘K searches the verses of the translation this window shows.
        .onChange(of: library.selectedBibleModule?.id, initial: true) { _, id in
            if let id { searchIndex.indexVerses(moduleID: id) }
        }
        .onAppear {
            library.openRememberedTranslation(in: modelContext)
            startOutput()
        }
        // Pages ask for it; it has a window of its own.
        .onChange(of: library.songEditor) { _, request in
            guard let request else { return }
            library.songEditor = nil
            openWindow(id: WindowIdentifiers.songEditor, value: request)
            // Its window may be open already, at another part.
            NotificationCenter.default.post(name: .songEditAsked, object: nil, userInfo: ["request": request])
        }
        // Here, not on the page of the songs: a service may be open by then.
        .onReceive(NotificationCenter.default.publisher(for: .songWasMade)) { made in
            if let song = made.userInfo?["song"] as? UUID, let request = made.userInfo?["request"] as? UUID { library.songWasMade(song, for: request, in: modelContext) }
        }
        .modifier(ScreenChangeAlert())
        .modifier(LiveSongSplit())
    }

    /// As wide as it was made, while the page beside it has room.
    private var output: CGFloat { size.width < Column.narrowUnder ? Column.outputNarrow : min(max(outputWidth, Column.outputNarrow), size.width * 0.36) }

    private var room: RightSide.Room {
        RightSide.Room(inside: inside, output: output, chat: chatWidth, hasOutput: showsOutput, hasChat: page == .stream && live.showsChat)
    }

    private var splitContent: some View {
        NavigationSplitView(columnVisibility: columns) {
            SidebarView()
                // On the SIDEBAR COLUMN's content, where the automatic button
                // is made. On the split view itself this did nothing.
                .toolbar(removing: .sidebarToggle)
                // Last: under another modifier the split view does not see it,
                // and the column is 140 wide.
                .navigationSplitViewColumnWidth(min: SavedSidebar.narrowest, ideal: Column.sidebar, max: 320)
        } detail: {
            let room = room
            HStack(spacing: 0) {
                ZStack {
                    PageView(page: page)
                    // The palette animates itself, and whoever opens it wraps
                    // that in `showHideAnimation`. An `.animation(value:)` here
                    // also moved every layout change of the page it opens.
                    if showsQuickSearch { QuickSearchPalette(isPresented: $showsQuickSearch) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { NoticesView() }
                // Outside the page: ⌘K and the notices end above it.
                .safeAreaInset(edge: .bottom, spacing: 0) { if room.output == 0 { OutputBar(page: page).transition(.move(edge: .bottom)) } }
                // Before the output, which stays where it is on every page.
                if room.chat > 0 { LiveSide(width: room.chat).transition(.move(edge: .trailing)) }
                if room.output > 0 {
                    HStack(spacing: 0) {
                        PaneDivider(value: { room.output }) { start, moved in outputWidth = min(max(start - moved, Column.outputNarrow), Column.outputWidest) }
                        OutputColumn(page: page, width: room.output, isLow: size.height < 750)
                    }
                    .transition(.move(edge: .trailing))
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { inside = $0 }
            .environment(live)
            .background { LookFollowsPage(page: page) }
            .environment(\.stageInset, size.width < Column.narrowUnder ? 16 : 24)
            .overlay(alignment: .leading) { floatingSidebar }
            // On the content, not on the split view: there the search, 320 wide, went
            // into the part of the bar above the sidebar, where it does not fit.
            // The saved layout of a customizable toolbar lists every item in it,
            // the automatic ones too: SwiftUI's own sidebar button came back once
            // from that list and once on its own, and opening a tab aborted with
            // "NSToolbar already contains an item with the identifier
            // …toggleSidebar". So the button is ours, and the bar's id names its
            // version: a layout saved for other items is left behind.
            .toolbar(id: "tp-toolbar-v6") {
                MainToolbar(showsSidebar: isWide ? wantsSidebar : showsFloatingSidebar, toggleSidebar: toggleSidebar,
                            search: { withAnimation(QuickSearchPalette.showHideAnimation) { showsQuickSearch.toggle() } },
                            rightSide: rightSide, chat: page == .stream ? live : nil)
            }
            .focusedSceneValue(\.rightSide, rightSide)
            .onKeyWindowNotification(.toggleRightSide) { _ in rightSide.wrappedValue.toggle() }
            // From another page it is the way to it.
            .onKeyWindowNotification(.toggleChat) { note in
                // Pressed without a window: this one was opened for it.
                live.turnChat(page != .stream || note.userInfo?["again"] != nil || !live.showsChat)
                if page != .stream { appState.selectedSidebarItem = .stream }
            }
            .toolbarRole(.editor)
        }
        .modifier(PageTitle(page: page))
    }

    // MARK: - The sidebar

    /// As it is seen: with the chat in a narrow window the column has no room, and
    /// whoever asks for it there gets it in place of the chat.
    private var rightSide: Binding<Bool> {
        Binding(get: { room.output > 0 }, set: { new in
            RightSide.binding($showsOutput, RightSide.outputKey).wrappedValue = new
            if new, room.output == 0 { live.turnChat(false) }
        })
    }

    private var columns: Binding<NavigationSplitViewVisibility> {
        Binding(get: { isWide && wantsSidebar ? .all : .detailOnly }, set: { if isWide { wantsSidebar = $0 != .detailOnly } })
    }

    private func toggleSidebar() {
        withAnimation(Motion.standard) { if isWide { wantsSidebar.toggle() } else { showsFloatingSidebar.toggle() } }
    }

    @ViewBuilder private var floatingSidebar: some View {
        if showsFloatingSidebar, !isWide {
            ZStack(alignment: .leading) {
                Color.black.opacity(0.25).contentShape(.rect).onTapGesture { toggleSidebar() }.accessibilityHidden(true)
                SidebarView { if showsFloatingSidebar { toggleSidebar() } }
                    .frame(width: 220)
                    .frame(maxHeight: .infinity)
                    .background(.regularMaterial)
                    .overlay(alignment: .trailing) { Rectangle().fill(Palette.hairline).frame(width: 1) }
                    .shadow(color: .black.opacity(0.3), radius: 18, x: 4)
                    .transition(.move(edge: .leading))
            }
            .transition(.opacity)
        }
    }

    // MARK: - Sheets, the output, files

    @ViewBuilder private func sheetContent(_ request: MainSheet) -> some View {
        switch request.content {
        case .importFiles(let urls, let kinds): UniversalImportSheet(initialURLs: urls, preselectedKinds: kinds).id(request.id)
        case .exportBible: BibleExportSheet()
        case .shortcuts: KeyboardShortcutsSheet()
        }
    }

    /// The window of the output is there from the start, so that the first slide
    /// does not wait for it. macOS may have opened that of the last time.
    private func startOutput() {
        pm.startWatching()
        pm.screens.arrange()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if !pm.window.exists { openWindow(id: WindowIdentifiers.presentation, value: "main") }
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
                if let data = data as? Data, let urlString = String(data: data, encoding: .utf8), let url = URL(string: urlString) {
                    collected.withLock { $0.append(url) }
                }
            }
        }

        group.notify(queue: .main) {
            let urls = collected.withLock { $0 }
            // Straight into THIS window's sheet: the broadcast was heard only
            // by the key window, and a drag from Finder leaves Finder key, so
            // the drop was accepted and then nothing opened.
            if !urls.isEmpty { sheet = .importing(urls: urls, kinds: []) }
        }
    }
}

/// The page of a row of the sidebar.
private struct PageView: View {
    let page: AppState.SidebarItem

    var body: some View {
        switch page {
        case .bible: BibleView()
        case .songs: SongsView()
        case .media: MediaView()
        case .schedule: ScheduleView()
        case .customSlides: PresentationsView()
        case .history: HistoryView()
        case .screens: ScreensPage()
        case .stream: LivePage()
        case .cameras: CamerasPage()
        case .sound: SoundPage()
        case .opened: OpenedPage()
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
                Text(String(localized: "Drop files to import", comment: "Drag overlay")).font(.system(size: 17, weight: .bold))
                Text(String(localized: "Bible, Songs, PowerPoint, Images, Audio, Video", comment: "Drag overlay subtitle"))
                    .font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
            .padding(36)
            .floatingSurface(in: RoundedRectangle(cornerRadius: Corner.floating))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
