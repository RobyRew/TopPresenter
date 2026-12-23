//
//  MainControlView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import os

/// The main control window - split into sidebar, content area, and preview panel.
struct MainControlView: View {
    @Environment(AppState.self) private var appState
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(SearchIndex.self) private var searchIndex
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openWindow) private var openWindow

    @State private var showExportSheet = false
    @State private var showKeyboardShortcuts = false
    @State private var showQuickSearch = false
    @State private var showBatchExport = false
    @State private var showLayoutEditor = false

    /// One import request, presented with `.sheet(item:)`.
    ///
    /// This was three pieces of state — a Bool plus the URLs plus the kinds —
    /// set in that order and then presented, which has two failure modes that
    /// both show up as "the second time I imported, it was wrong":
    ///
    /// 1. `.sheet(isPresented:)` builds its content from the values as they
    ///    stood when presentation began, so a request that set the URLs in the
    ///    same run loop as the flag could be built from the PREVIOUS one's.
    /// 2. `@State` inside the sheet is keyed on view identity, and re-presenting
    ///    the same view does not reliably reset it — so the plan from the last
    ///    import could still be sitting there.
    ///
    /// A fresh `id` per request fixes both: the payload travels WITH the
    /// trigger, and `.id(request.id)` guarantees the sheet is a new view with
    /// new state every single time.
    @State private var importRequest: ImportRequest?

    struct ImportRequest: Identifiable {
        let id = UUID()
        var urls: [URL] = []
        var kinds: Set<ImportKind> = []
    }
    @State private var isDragTargeted = false
    /// Drives our own sidebar toggle. Per window, so one tab hiding its sidebar
    /// leaves the others alone.
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    /// Automatic tab title: the section type plus the active selection, e.g.
    /// "Bible - (EDC100) Ediția Dumitru Cornilescu Centenară",
    /// "Songs - Înaintea Ta venim", "Media - Image · banner.jpg".
    private var autoTabTitle: String {
        let section = appState.selectedSidebarItem.localizedName
        func titled(_ detail: String?) -> String {
            guard let detail, !detail.isEmpty else { return section }
            return "\(section) - \(detail)"
        }

        switch appState.selectedSidebarItem {
        case .bible:
            guard let m = libraryManager.selectedBibleModule else { return section }
            let abbr = m.abbreviation.trimmingCharacters(in: .whitespaces)
            let name = m.name.trimmingCharacters(in: .whitespaces)
            let lang = m.language.trimmingCharacters(in: .whitespaces).uppercased()
            let versionBase = !abbr.isEmpty ? abbr : name
            // Bible - (RO) EDC100 - <Book Ch:Vv>  (lang prefix + reference when selected)
            let version = lang.isEmpty ? versionBase : "(\(lang)) \(versionBase)"
            let ref = BibleBookLocalization
                .localizedReference(libraryManager.selectedPassage?.reference ?? "")
                .trimmingCharacters(in: .whitespaces)
            let detail = ref.isEmpty ? version : "\(version) - \(ref)"
            return titled(detail)
        case .songs:
            if let song = libraryManager.selectedSong { return titled(song.title) }
            return titled(songCollections.first { $0.id == libraryManager.songCollectionFilter }?.name)
        case .media:
            guard let item = libraryManager.selectedMediaItem else { return section }
            return titled("\(mediaTypeLabel(item.mediaType)) · \(item.name)")
        case .schedule:
            guard let s = libraryManager.selectedSchedule else { return section }
            return titled(Self.scheduleTabDetail(name: s.name, date: s.date))
        default:
            return section
        }
    }

    /// "Sesiune Duminică – duminică, 6 iul. 2026" — the schedule tab detail.
    /// Pure + static so it's unit-testable.
    static func scheduleTabDetail(name: String, date: Date) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).year())
        return trimmed.isEmpty ? day : "\(trimmed) – \(day)"
    }

    /// Friendly, localized label for a media item's type.
    private func mediaTypeLabel(_ type: String) -> String {
        switch type {
        case "image": return String(localized: "Image", comment: "Media type")
        case "audio": return String(localized: "Audio", comment: "Media type")
        case "video": return String(localized: "Video", comment: "Media type")
        default: return type.capitalized
        }
    }

    var body: some View {
        @Bindable var state = appState

        ZStack {
            mainContent
                .alert(
                    appState.alertTitle,
                    isPresented: $state.showAlert
                ) {
                    Button(String(localized: "OK", comment: "Alert button")) { }
                } message: {
                    Text(appState.alertMessage)
                }
                .sheet(isPresented: $showExportSheet) {
                    BibleExportSheet()
                }
                .sheet(isPresented: $showKeyboardShortcuts) {
                    KeyboardShortcutsSheet()
                }
                .sheet(item: $importRequest) { request in
                    UniversalImportSheet(initialURLs: request.urls,
                                         preselectedKinds: request.kinds)
                        .id(request.id)
                }
                .sheet(isPresented: $showBatchExport) {
                    BatchExportSheet()
                }
                .sheet(isPresented: $showLayoutEditor, onDismiss: syncEditedProfile) {
                    LayoutEditorSheet()
                }
                .onKeyWindowNotification(.openLayoutEditor) { _ in
                    showLayoutEditor = true
                }
                // ⌘N from any module: go to Schedule, then let its own
                // listener open the sheet. Outside Schedule nothing listened.
                .onKeyWindowNotification(.newSchedule) { _ in
                    guard appState.selectedSidebarItem != .schedule else { return }
                    appState.selectedSidebarItem = .schedule
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        NotificationCenter.default.post(name: .newSchedule, object: nil)
                    }
                }
                // ⌘, — Settings lives in-app; only the key tab navigates.
                .onKeyWindowNotification(.openSettings) { _ in
                    appState.selectedSidebarItem = .settings
                }
                .modifier(MenuCommandHandler(
                    appState: appState,
                    presentationManager: presentationManager,
                    showExportSheet: $showExportSheet,
                    showKeyboardShortcuts: $showKeyboardShortcuts,
                    openWindow: openWindow
                ))
                .modifier(QuickSearchCommandHandler(showQuickSearch: $showQuickSearch,
                                                    opensForFocusSearch: appState.selectedSidebarItem == .bible))
                .environment(\.isQuickSearchOpen, showQuickSearch)
                .modifier(BatchExportCommandHandler(showBatchExport: $showBatchExport))
                // Every import entry point — the menu items, each library's
                // Import button, a window drop — arrives here. There is one
                // sheet and one set of rules behind it.
                .task {
                    // Anything Finder handed us before this point is delivered
                    // now, once there is something to deliver it to.
                    OpenFileRouter.windowIsReady()
                }
                .onKeyWindowNotification(.importFiles) { notification in
                    importRequest = ImportRequest(
                        urls: notification.userInfo?["urls"] as? [URL] ?? [],
                        kinds: Set((notification.userInfo?["kinds"] as? [String] ?? [])
                            .compactMap(ImportKind.init(rawValue:)))
                    )
                }
                // Drag & Drop support
                .onDrop(of: [.fileURL], isTargeted: $isDragTargeted) { providers in
                    handleDrop(providers: providers)
                    return true
                }
                .overlay {
                    if isDragTargeted {
                        dragTargetOverlay
                    }
                }

            // Quick Search overlay (⌘K + the toolbar search capsule). The
            // palette owns its own layered transitions (dim FADES, panel
            // SCALES) and every toggle site wraps the flip in
            // `withAnimation(QuickSearchPalette.showHideAnimation)`. NEVER
            // re-add `.animation(value: showQuickSearch)` on this container —
            // it animated every coincident layout change (e.g. the module
            // switch when Enter opens a result) with the palette's spring.
            if showQuickSearch {
                QuickSearchPalette(isPresented: $showQuickSearch)
            }
        }
        // The module you're in decides which layout profile the right bar,
        // preview Edit Mode and Editor de Teme operate on.
        .onChange(of: appState.selectedSidebarItem, initial: true) {
            syncEditedProfile()
        }
        // The profile is app-wide, and each window has its own module: the
        // window that becomes key takes it back. Opening a tab while in Songs
        // set it to the new tab's Bible, and the Songs window's right bar then
        // edited the Bible profile.
        .onKeyWindowNotification(NSWindow.didBecomeKeyNotification) { note in
            // Only when focus MOVES to this window from another main window.
            // Regaining key after an alert, a file panel or ⌘Tab must leave the
            // profile alone: the presenter chips in the panel gallery choose
            // one on purpose.
            guard let window = note.object as? NSWindow, window.sheetParent == nil,
                  window.parent == nil else { return }
            let id = ObjectIdentifier(window)
            guard Self.lastProfileWindow != id else { return }
            let first = Self.lastProfileWindow == nil
            Self.lastProfileWindow = id
            if !first { syncEditedProfile() }
        }
        // Keep the ⌘K verse full-text index pointed at the ACTIVE translation.
        .onChange(of: libraryManager.selectedBibleModule?.id, initial: true) { _, id in
            if let id { searchIndex.indexVerses(moduleID: id) }
        }
        .onAppear {
            // Auto-open the presentation output window on app launch — but only if one
            // doesn't already exist (state restoration may have re-created it), and
            // close any duplicates so we never end up with two overlapping outputs.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                presentationManager.dedupePresentationWindows()
                if !presentationManager.hasPresentationWindow {
                    openWindow(id: WindowIdentifiers.presentation, value: "main")
                }
                presentationManager.isPresentationWindowOpen = true
                // After the system mounts the window, drop any restored duplicate.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    presentationManager.dedupePresentationWindows()
                    // …and get the screen back if the output landed on top of the
                    // operator's own UI.
                    //
                    // `clearOutput()` already hides the window in exactly this
                    // situation, but a launch is not a clear, so nothing ran that
                    // rule and the window stayed up. On a single display that is
                    // an always-on-top window covering the whole app — and with a
                    // theme whose background is opaque and set to stay on hide
                    // (the shipped Default is both), it is an opaque black sheet
                    // over everything, from launch, with no hint that ⌘⎋ is the
                    // way out.
                    //
                    // The window is only ORDERED OUT, never closed: Show brings it
                    // straight back with no staging frame.
                    if presentationManager.isOutputOnOperatorScreen,
                       !presentationManager.liveContent.isLive {
                        presentationManager.hidePresentationWindow()
                    }
                }
            }
            // Start monitoring screen connect/disconnect
            presentationManager.startScreenMonitoring()
            // Flush debounced layout writes before the app can quit or deactivate.
            presentationManager.startPersistenceGuards()
        }
        // Screen change prompt — the output is already parked (hidden) when this
        // shows for a disconnect, so nothing is projected until the operator picks.
        .alert(
            presentationManager.pendingScreenChange == .connected
                ? String(localized: "Ecran Nou Detectat", comment: "Alert title")
                : String(localized: "Ecran Deconectat", comment: "Alert title"),
            isPresented: Binding(
                get: { presentationManager.showScreenDisconnectedAlert },
                set: { presentationManager.showScreenDisconnectedAlert = $0 }
            )
        ) {
            if presentationManager.pendingScreenChange == .connected {
                screenConnectedButtons
            } else {
                screenDisconnectedButtons
            }
        } message: {
            Text(
                presentationManager.pendingScreenChange == .connected
                    ? String(localized: "S-a conectat un ecran nou. Muți prezentarea pe el?", comment: "Alert message")
                    : String(localized: "Ecranul de prezentare a fost deconectat. Ieșirea este ascunsă până alegi. Ce dorești să faci?", comment: "Alert message")
            )
        }
    }

    @ViewBuilder
    private var screenConnectedButtons: some View {
        Button(String(localized: "Mută prezentarea acolo", comment: "Alert button")) {
            presentationManager.movePresentationToPendingScreen()
        }
        .keyboardShortcut(.defaultAction)

        Button(String(localized: "Lasă cum e", comment: "Alert button"), role: .cancel) {
            presentationManager.pendingConnectedScreenIndex = nil
        }
    }

    @ViewBuilder
    private var screenDisconnectedButtons: some View {
        Button(String(localized: "Mută pe alt ecran", comment: "Alert button")) {
            presentationManager.moveToNextAvailableScreen()
            presentationManager.showPresentationWindow()
        }
        .keyboardShortcut(.defaultAction)

        Button(String(localized: "Ecran Negru", comment: "Alert button")) {
            presentationManager.isBlackScreen = true
            // Onto another projector when there is one. With only the
            // operator's display left there is nothing to black out, and a
            // full-screen black window would bury the app itself.
            if NSScreen.screens.count > 1 {
                presentationManager.moveToNextAvailableScreen()
                presentationManager.showPresentationWindow()
            }
        }

        Button(String(localized: "Lasă ascuns", comment: "Alert button"), role: .cancel) {
            // Output stays parked — the operator keeps their screen.
        }

        Button(String(localized: "Oprește prezentarea", comment: "Alert button"), role: .destructive) {
            presentationManager.clearOutput()
            presentationManager.isPresentationWindowOpen = false
        }
    }

    /// The split view with the task strip BELOW it. As a bottom safe-area
    /// inset the strip lay over the split view's columns, which do not take an
    /// outer inset: "32 imported" sat on top of Account in the sidebar and
    /// dimmed the Theme Editor button until it was dismissed.
    private var mainContent: some View {
        VStack(spacing: 0) {
            splitContent
            LibraryTaskBar()
                .animation(.easeInOut(duration: 0.2), value: libraryTasks.progress.isRunning)
        }
    }

    private var splitContent: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView()
                // Applied to the SIDEBAR COLUMN's content, which is where the
                // automatic toggle is generated. On the split view itself it did
                // nothing, so both buttons showed: SwiftUI's in the sidebar's own
                // title area and ours in the main bar.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            HSplitView {
                // Main content area
                ContentAreaView()
                    .frame(minWidth: 500)
                    .overlay(alignment: .bottom) { NoticesView() }

                // Preview & controls panel — hidden for full-width sections (History, Account).
                if appState.selectedSidebarItem != .history && appState.selectedSidebarItem != .account {
                    PreviewPanelView()
                        .frame(minWidth: 330, maxWidth: 440)
                }
            }
        }
        .navigationTitle(autoTabTitle)
        // SwiftUI's own sidebar button is removed on the sidebar column above and
        // replaced by ours below.
        //
        // A CUSTOMIZABLE toolbar persists every item it contains, including the
        // automatic ones. So the saved configuration carried
        // `com.apple.SwiftUI.navigationSplitView.toggleSidebar`, and opening a
        // new tab inserted it once from that saved list and once automatically:
        //
        //   NSInternalInconsistencyException: NSToolbar … already contains an
        //   item with the identifier …toggleSidebar. Duplicate items … not allowed
        //
        // which aborted before the tab could appear — customization and tabs were
        // mutually exclusive. Owning the item outright means exactly one source
        // for it, and it lets us pin it in place (see `sidebarToolbarItem`).
        //
        // CUSTOMIZABLE toolbar with a SEPARATE saved layout per module — the id
        // keys the persisted customization, so Bible and Songs (etc.) each keep
        // their own arrangement. Right-click → „Customize Toolbar…" to edit.
        //
        // `v2` deliberately abandons the pre-existing saved configurations: they
        // still name the duplicated identifier, and a stale entry would keep
        // reproducing the crash on machines that already have one.
        .toolbar(id: "tp-toolbar-v2-\(appState.selectedSidebarItem.rawValue)") {
            sidebarToolbarItem
            moduleToolbarItems
            searchToolbarItem
            presentationToolbarItems
        }
        .toolbarRole(.editor)
        .background(ToolbarDisplayModeConfigurator(
            toolbarID: appState.selectedSidebarItem.rawValue
        ))
    }

    /// Show/hide the sidebar. Always present, never customizable away.
    ///
    /// `.customizationBehavior(.disabled)` keeps it out of the customization
    /// sheet entirely, so it cannot be dragged off the bar and lost — the way
    /// back to the sidebar must not itself be hideable.
    private var sidebarToolbarItem: some CustomizableToolbarContent {
        ToolbarItem(id: "sidebar.toggle", placement: .navigation) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
                }
            } label: {
                Label(String(localized: "Bară laterală", comment: "Toolbar button — show/hide the sidebar"),
                      systemImage: "sidebar.leading")
            }
            .help(columnVisibility == .detailOnly
                  ? String(localized: "Arată bara laterală", comment: "Tooltip")
                  : String(localized: "Ascunde bara laterală", comment: "Tooltip"))
        }
        .customizationBehavior(.disabled)
    }

    // MARK: - Drag & Drop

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

    private var dragTargetOverlay: some View {
        ZStack {
            appAccent.opacity(0.08)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down.on.square.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(appAccent)
                Text(String(localized: "Drop files to import", comment: "Drag overlay"))
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(String(localized: "Bible, Songs, PowerPoint, Images, Audio, Video", comment: "Drag overlay subtitle"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(40)
            .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 0)
                .strokeBorder(appAccent, style: StrokeStyle(lineWidth: 3, dash: [8, 4]))
                .padding(4)
        )
        .allowsHitTesting(false)
    }

    /// The main window that last took the edited profile (see didBecomeKey).
    private static var lastProfileWindow: ObjectIdentifier?

    /// The profile the right bar, preview Edit Mode and Editor de Teme operate
    /// on follows the module this window shows.
    private func syncEditedProfile() {
        if let key = appState.selectedSidebarItem.layoutProfileKey {
            presentationManager.activeProfileKey = key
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
            importRequest = ImportRequest(urls: urls)
        }
    }

    // MARK: - Module Toolbar Items (customizable — each module has its own id'd set)

    @ToolbarContentBuilder
    private var moduleToolbarItems: some CustomizableToolbarContent {
        if appState.selectedSidebarItem == .bible {
            ToolbarItem(id: "bible.picker", placement: .navigation) {
                bibleModulePicker
            }
            .customizationBehavior(.disabled)

            ToolbarItem(id: "bible.viewMode") {
                bibleViewModeToggle
            }

            ToolbarItem(id: "bible.import") {
                Button {
                    NotificationCenter.default.post(name: .importFiles, object: nil,
                                                    userInfo: ["kinds": [ImportKind.bible.rawValue]])
                } label: {
                    Label(String(localized: "Import", comment: "Toolbar button"), systemImage: "square.and.arrow.down")
                }
                .help(String(localized: "Import Bible Module", comment: "Toolbar tooltip"))
            }

            ToolbarItem(id: "bible.delete") {
                if libraryManager.selectedBibleModule != nil {
                    Button {
                        NotificationCenter.default.post(name: .deleteBibleModule, object: nil)
                    } label: {
                        Label(String(localized: "Delete", comment: "Toolbar button"), systemImage: "trash")
                    }
                    .help(String(localized: "Delete Selected Module", comment: "Toolbar tooltip"))
                }
            }
            .defaultCustomization(.hidden)
        }

        if appState.selectedSidebarItem == .songs {
            ToolbarItem(id: "songs.picker", placement: .navigation) {
                songCollectionPicker
            }
            .customizationBehavior(.disabled)

            ToolbarItem(id: "songs.import") {
                Button {
                    NotificationCenter.default.post(name: .importFiles, object: nil,
                                                    userInfo: ["kinds": [ImportKind.song.rawValue]])
                } label: {
                    Label(String(localized: "Import", comment: "Toolbar button"), systemImage: "square.and.arrow.down")
                }
                .help(String(localized: "Import Songs", comment: "Toolbar tooltip"))
            }

            ToolbarItem(id: "songs.delete") {
                if libraryManager.songCollectionFilter != nil {
                    Button {
                        NotificationCenter.default.post(name: .deleteSongCollection, object: nil)
                    } label: {
                        Label(String(localized: "Delete", comment: "Toolbar button"), systemImage: "trash")
                    }
                    .help(String(localized: "Delete Selected Collection", comment: "Toolbar tooltip"))
                }
            }
            .defaultCustomization(.hidden)
        }

        if appState.selectedSidebarItem == .media {
            // The kind filter + search live in MediaView's own header —
            // one filter UI (same @AppStorage key), no toolbar duplicate.
            ToolbarItem(id: "media.add") {
                Button {
                    NotificationCenter.default.post(name: .importMedia, object: nil)
                } label: {
                    Label(String(localized: "Add Media", comment: "Toolbar button"), systemImage: "plus")
                }
                .help(String(localized: "Import media files", comment: "Toolbar tooltip"))
            }
        }

        if appState.selectedSidebarItem == .schedule {
            ToolbarItem(id: "schedule.new", placement: .navigation) {
                Button {
                    NotificationCenter.default.post(name: .newSchedule, object: nil)
                } label: {
                    Label(String(localized: "New Schedule", comment: "Toolbar button"), systemImage: "plus.rectangle")
                }
                .help(String(localized: "Create new schedule", comment: "Toolbar tooltip"))
            }

            ToolbarItem(id: "schedule.add") {
                Button {
                    NotificationCenter.default.post(name: .addScheduleItem, object: nil)
                } label: {
                    Label(String(localized: "Add Item", comment: "Toolbar button"), systemImage: "plus")
                }
                .help(String(localized: "Add item to schedule", comment: "Toolbar tooltip"))
                // It opens the composer of the selected session; with none
                // selected it did nothing.
                .disabled(libraryManager.selectedSchedule == nil)
            }
        }

        if appState.selectedSidebarItem == .customSlides {
            ToolbarItem(id: "slides.new", placement: .navigation) {
                Button {
                    NotificationCenter.default.post(name: .addSlide, object: nil)
                } label: {
                    Label(String(localized: "New Slide", comment: "Toolbar button"), systemImage: "plus.rectangle")
                }
                .help(String(localized: "Create new slide", comment: "Toolbar tooltip"))
            }
        }
    }

    // MARK: - Search Toolbar Item (the ⌘K trigger — same palette, same logic)

    @ToolbarContentBuilder
    private var searchToolbarItem: some CustomizableToolbarContent {
        ToolbarItem(id: "search") {
            Button {
                withAnimation(QuickSearchPalette.showHideAnimation) { showQuickSearch = true }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Caută…", comment: "Toolbar search button"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text(verbatim: "⌘K")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.quaternary.opacity(0.7), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 190)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Căutare globală — cântece, versete, media, sesiuni (⌘K)", comment: "Toolbar tooltip"))
        }
    }

    // MARK: - Presentation Toolbar Items (shared by every module toolbar)

    @ToolbarContentBuilder
    private var presentationToolbarItems: some CustomizableToolbarContent {
        ToolbarItem(id: "output.screen", placement: .primaryAction) {
            screenSelectorMenu
        }

        ToolbarItem(id: "output.black", placement: .primaryAction) {
            Button {
                presentationManager.toggleBlack()
            } label: {
                Label(
                    String(localized: "Black Screen", comment: "Toolbar button"),
                    systemImage: presentationManager.isBlackScreen ? "rectangle.fill" : "rectangle"
                )
            }
            .help(String(localized: "Toggle Black Screen", comment: "Toolbar tooltip"))
        }

        ToolbarItem(id: "output.freeze", placement: .primaryAction) {
            Button {
                presentationManager.toggleFreeze()
            } label: {
                Label(
                    presentationManager.isFrozen
                        ? String(localized: "Unfreeze", comment: "Toolbar button")
                        : String(localized: "Freeze", comment: "Toolbar button"),
                    systemImage: presentationManager.isFrozen ? "lock.fill" : "lock.open"
                )
            }
            .help(String(localized: "Îngheață ieșirea — modifici liber fără să se vadă pe ecran", comment: "Toolbar tooltip"))
        }

        ToolbarItem(id: "output.clear", placement: .primaryAction) {
            Button {
                presentationManager.clearOutput()
            } label: {
                Label(
                    String(localized: "Clear", comment: "Toolbar button"),
                    systemImage: "xmark.rectangle"
                )
            }
            .help(String(localized: "Clear Output", comment: "Toolbar tooltip"))
        }

        ToolbarItem(id: "output.editMode", placement: .primaryAction) {
            Button {
                presentationManager.isEditMode.toggle()
            } label: {
                Label(
                    String(localized: "Edit Mode", comment: "Toolbar button"),
                    systemImage: presentationManager.isEditMode
                        ? "rectangle.dashed.badge.record"
                        : "rectangle.dashed"
                )
            }
            // No keyboard shortcut: ⇧⌘E belongs to Batch Export (File menu wins anyway)
            .help(String(localized: "Toggle Edit Mode — shows layout bounds", comment: "Toolbar tooltip"))
        }

        ToolbarItem(id: "output.themeEditor", placement: .primaryAction) {
            Button {
                showLayoutEditor = true
            } label: {
                Label(
                    String(localized: "Editor de Teme", comment: "Toolbar button"),
                    systemImage: "paintbrush.pointed.fill"
                )
            }
            .help(String(localized: "Deschide Editorul de Teme — casete, text, fundal, ieșire", comment: "Toolbar tooltip"))
        }
    }

    // MARK: - Bible Toolbar View Helpers

    @Query(sort: \BibleModule.name) private var modules: [BibleModule]
    @Query(sort: \SongCollection.name) private var songCollections: [SongCollection]
    @AppStorage("bibleViewMode") private var bibleViewMode: String = "list"

    @State private var showModulePopover = false

    /// Friendly language name for a module language code (shared source of truth).
    private func languageName(_ code: String) -> String { BibleLanguageNames.name(for: code) }

    /// Modules grouped by language (Romanian + English first, then alphabetical).
    private var moduleLanguageGroups: [(code: String, name: String, modules: [BibleModule])] {
        let grouped = Dictionary(grouping: modules) { $0.language }
        let rank: (String) -> Int = { $0 == "ro" ? 0 : ($0 == "en" ? 1 : 2) }
        return grouped.keys
            .sorted { (rank($0), languageName($0)) < (rank($1), languageName($1)) }
            .map { code in
                (code, languageName(code), grouped[code]!.sorted { $0.name < $1.name })
            }
    }

    /// Canon/scope badge for a module: NT / OT / Full / Orthodox (+ partial).
    private func moduleScope(_ m: BibleModule) -> (label: String, color: Color) {
        let nums = m.books.map { $0.bookNumber }
        let hasOT = nums.contains { $0 <= 39 }, hasNT = nums.contains { $0 >= 40 && $0 <= 66 }, hasDC = nums.contains { $0 > 66 }
        let base: (String, Color)
        if hasDC { base = (String(localized: "Orthodox", comment: "Canon badge"), .purple) }
        else if hasOT && hasNT { base = (String(localized: "Full", comment: "Canon badge"), .green) }
        else if hasNT { base = (String(localized: "NT", comment: "Canon badge"), .blue) }
        else if hasOT { base = (String(localized: "OT", comment: "Canon badge"), .orange) }
        else { base = ("—", .secondary) }
        return m.incomplete ? (base.0 + " ·", base.1) : base
    }

    @ViewBuilder
    private func scopeBadge(_ m: BibleModule) -> some View {
        let s = moduleScope(m)
        Text(s.label)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(s.color.opacity(0.15), in: Capsule())
            .foregroundStyle(s.color)
    }

    @ViewBuilder
    private var bibleModulePicker: some View {
        Button {
            showModulePopover.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "books.vertical")
                Text(libraryManager.selectedBibleModule.map { $0.abbreviation.isEmpty ? $0.name : $0.abbreviation }
                     ?? String(localized: "Select Module", comment: "Picker placeholder"))
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .frame(minWidth: 120)
        }
        .popover(isPresented: $showModulePopover, arrowEdge: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(moduleLanguageGroups, id: \.code) { group in
                        Section {
                            ForEach(group.modules) { module in
                                Button {
                                    libraryManager.selectModule(module)
                                    showModulePopover = false
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: libraryManager.selectedBibleModule?.id == module.id ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(libraryManager.selectedBibleModule?.id == module.id ? appHighlight : Color.secondary.opacity(0.4))
                                            .font(.caption)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(module.abbreviation.isEmpty ? module.name : module.abbreviation)
                                                .font(.callout.weight(.medium))
                                            if !module.name.isEmpty, module.name != module.abbreviation {
                                                Text(module.name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                        }
                                        Spacer(minLength: 10)
                                        scopeBadge(module)
                                    }
                                    .contentShape(Rectangle())
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                }
                                .buttonStyle(.plain)
                            }
                        } header: {
                            Text(group.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10).padding(.vertical, 4)
                                .background(.regularMaterial)
                        }
                    }
                }
            }
            .frame(width: 300, height: min(460, CGFloat(modules.count) * 38 + 120))
        }
    }

    @ViewBuilder
    private var bibleViewModeToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                bibleViewMode = bibleViewMode == "list" ? "grid" : "list"
            }
        } label: {
            Label(
                bibleViewMode == "grid"
                    ? String(localized: "List View", comment: "Toolbar button")
                    : String(localized: "Grid View", comment: "Toolbar button"),
                systemImage: bibleViewMode == "grid" ? "list.bullet" : "square.grid.2x2"
            )
        }
        .help(bibleViewMode == "grid"
            ? String(localized: "Switch to list view", comment: "Toolbar tooltip")
            : String(localized: "Switch to grid view", comment: "Toolbar tooltip")
        )
    }

    // MARK: - Songs Toolbar Helpers

    @ViewBuilder
    private var songCollectionPicker: some View {
        Picker(
            String(localized: "Collection", comment: "Toolbar picker label"),
            // The filter the song list itself uses (nil = all). This picker set
            // the selected collection instead: the list did not change, the
            // selected song was cleared and "All Collections" did nothing.
            selection: Binding(
                get: { libraryManager.songCollectionFilter },
                set: { libraryManager.songCollectionFilter = $0 }
            )
        ) {
            Text(String(localized: "All Collections", comment: "Picker option"))
                .tag(nil as UUID?)
            ForEach(songCollections) { coll in
                Text(coll.name).tag(coll.id as UUID?)
            }
        }
        .frame(minWidth: 140, maxWidth: 280)
    }

    // MARK: - Screen Selector

    private var screenSelectorMenu: some View {
        Menu {
            ForEach(Array(presentationManager.availableScreens.enumerated()), id: \.offset) { index, screen in
                Button {
                    presentationManager.positionOnScreen(screen)
                } label: {
                    let screenName = screen.localizedName
                    if index == presentationManager.presentationScreenIndex {
                        Label(screenName, systemImage: "checkmark")
                    } else {
                        Text(screenName)
                    }
                }
            }

            Divider()

            Button {
                presentationManager.refreshScreens()
            } label: {
                Label(
                    String(localized: "Refresh Screens", comment: "Menu item"),
                    systemImage: "arrow.clockwise"
                )
            }
        } label: {
            Label(
                String(localized: "Screens", comment: "Toolbar button"),
                systemImage: "rectangle.on.rectangle"
            )
        }
    }
}

// MARK: - Menu Command Handler (broken out to help the type checker)
private struct MenuCommandHandler: ViewModifier {
    let appState: AppState
    let presentationManager: PresentationManager
    @Binding var showExportSheet: Bool
    @Binding var showKeyboardShortcuts: Bool
    let openWindow: OpenWindowAction

    func body(content: Content) -> some View {
        content
            // The menu items no longer poke a per-tab flag: they open the one
            // sheet, preselecting that library's kinds so the other files in a
            // folder are still SHOWN but not silently included.
            .onKeyWindowNotification(.importBible) { _ in
                NotificationCenter.default.post(name: .importFiles, object: nil,
                                                userInfo: ["kinds": [ImportKind.bible.rawValue]])
            }
            .onKeyWindowNotification(.importSongs) { _ in
                NotificationCenter.default.post(name: .importFiles, object: nil,
                                                userInfo: ["kinds": [ImportKind.song.rawValue]])
            }
            .onKeyWindowNotification(.exportBible) { _ in
                showExportSheet = true
            }
            // Black/freeze/clear/font-size commands are handled ONCE app-wide by
            // PresentationCommandRouter — never per window/tab.
            .onKeyWindowNotification(.startPresentation) { _ in
                openWindow(id: WindowIdentifiers.presentation, value: "main")
                presentationManager.isPresentationWindowOpen = true
            }
            .modifier(NavigationCommandHandler(
                appState: appState,
                showKeyboardShortcuts: $showKeyboardShortcuts
            ))
    }
}

private struct NavigationCommandHandler: ViewModifier {
    let appState: AppState
    @Binding var showKeyboardShortcuts: Bool

    func body(content: Content) -> some View {
        content
            .onKeyWindowNotification(.navigateToBible) { _ in
                appState.selectedSidebarItem = .bible
            }
            .onKeyWindowNotification(.navigateToSongs) { _ in
                appState.selectedSidebarItem = .songs
            }
            .onKeyWindowNotification(.navigateToMedia) { _ in
                appState.selectedSidebarItem = .media
            }
            .onKeyWindowNotification(.navigateToSchedule) { _ in
                appState.selectedSidebarItem = .schedule
            }
            .onKeyWindowNotification(.navigateToCustomSlides) { _ in
                appState.selectedSidebarItem = .customSlides
            }
            .onKeyWindowNotification(.navigateToHistory) { _ in
                appState.selectedSidebarItem = .history
            }
            .onKeyWindowNotification(.showKeyboardShortcuts) { _ in
                showKeyboardShortcuts = true
            }
    }
}

private struct QuickSearchCommandHandler: ViewModifier {
    @Binding var showQuickSearch: Bool
    /// The module has no search field of its own (Bible): ⌘L opens the
    /// palette, which is where a reference is typed. It did nothing there.
    var opensForFocusSearch = false

    func body(content: Content) -> some View {
        content
            .onKeyWindowNotification(.quickSearch) { _ in
                withAnimation(QuickSearchPalette.showHideAnimation) { showQuickSearch = true }
            }
            .onKeyWindowNotification(.focusSearch) { _ in
                guard opensForFocusSearch, !showQuickSearch else { return }
                withAnimation(QuickSearchPalette.showHideAnimation) { showQuickSearch = true }
            }
    }
}

private struct BatchExportCommandHandler: ViewModifier {
    @Binding var showBatchExport: Bool

    func body(content: Content) -> some View {
        content
            .onKeyWindowNotification(.batchExport) { _ in
                showBatchExport = true
            }
    }
}
