//
//  TopPresenterApp.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import SwiftData
import CoreSpotlight
import Combine

@main
struct TopPresenterApp: App {
    /// Finder opens arrive through the app delegate. It buffers them until a
    /// window is listening — on a cold launch the open event beats the first
    /// window body, and posting then would drop the file in silence.
    @NSApplicationDelegateAdaptor(OpenFileRouter.self) private var openFileRouter
    @State private var presentationManager: PresentationManager
    @State private var audioPlayerManager: AudioPlayerManager
    @State private var videoPlayerService: VideoPlayerService
    /// Separate, isolated store for presentation history (its own DB file).
    @State private var historyStore: HistoryStore
    /// Session-only song pins („Fixează sus") — app-global, clears on quit.
    @State private var pinStore = PinStore()
    @State private var songPriority = SongPriorityStore.shared
    /// THE session runner — one live output ⇒ one running session, app-global.
    @State private var sessionRunner: SessionRunner
    /// What comes next: one output, one next.
    @State private var cues: Cues
    /// Files that are open and not in the library.
    @State private var opened: OpenedFiles
    /// Cameras, sound and the stream.
    @State private var studio: StreamStudio
    /// Search/browse backbone: off-main-built projections + token index for the
    /// whole library (30-60k songs stay instant). App-global.
    @State private var searchIndex = SearchIndex()
    /// Owns long library jobs so they outlive the sheet that started them —
    /// an import no longer holds a modal open while it runs.
    @State private var libraryTasks: LibraryTaskRunner
    /// Sparkle-backed auto-updater (launch + scheduled checks, quiet prompts).
    @StateObject private var updateController = UpdateController()
    /// Handles output-wide menu commands (black/freeze/clear/font) exactly once —
    /// they act on the shared PresentationManager, not per window/tab.
    private let commandRouter: PresentationCommandRouter
    @AppStorage(MenuBarPanel.key) private var showsMenuBarItem = true

    init() {
        // Enumerating the installed font families costs ~268 ms on first call.
        // Pay it in the background now so no UI ever blocks on it.
        FontFamilies.warm()
        DeleteConfirmationSetting.dropValuesFromBuildsThatIgnoredIt()
        let video = VideoPlayerService()
        let history = HistoryStore()
        let pm = PresentationManager()
        pm.videoService = video
        pm.history.store = history
        SongSlideCache.showsChords = { [weak pm] in pm?.look(in: "song").showsChords ?? false }
        let audio = AudioPlayerManager()
        let runner = SessionRunner()
        runner.pm = pm
        runner.video = video
        runner.audio = audio
        _audioPlayerManager = State(initialValue: audio)
        _videoPlayerService = State(initialValue: video)
        _historyStore = State(initialValue: history)
        _presentationManager = State(initialValue: pm)
        _sessionRunner = State(initialValue: runner)
        let cues = Cues(pm: pm, runner: runner, video: video, audio: audio, context: Self.container.mainContext)
        cues.startWatching()
        let studio = StreamStudio(pm: pm, video: video, audio: audio)
        pm.screens.windows = ScreenWindows { id, pointer in
            guard let pointer else {
                let view = NSHostingView(rootView: ScreenView(id: id).environment(pm).environment(video).environment(cues))
                (view.safeAreaRegions, view.sizingOptions) = ([], [])
                return view
            }
            // The picture fills the window, and the window keeps the size the
            // operator gave it.
            let view = PictureHost(rootView: PictureInWindow(id: id, pointer: pointer).environment(pm).environment(video).environment(cues).environment(studio))
            (view.safeAreaRegions, view.sizingOptions) = ([], [])
            return view
        } closed: { [weak pm] id in pm?.screens.windowWasClosed(id) }
        _cues = State(initialValue: cues)
        OpenedFile.removeOldStores()
        // Not beside a library that had to be begun anew: the old one can be
        // asked back, and wants its pictures then.
        if Self.storeOutcome.result.isClean { SlideDecks.removeUnusedMedia(in: Self.container.mainContext) } else { SlideMedia.forgetWhatToLookAt() }
        _opened = State(initialValue: OpenedFiles(cues: cues, library: Self.container))
        _studio = State(initialValue: studio)
        commandRouter = PresentationCommandRouter(pm: pm, cues: cues)
        // Before anything can change it: the language this process actually
        // launched under is what decides whether a restart is still owed.
        AppLanguage.captureLaunchState()
        SavedSidebar.dropNarrow()
        let tasks = LibraryTaskRunner(container: Self.container)
        tasks.history = history
        _libraryTasks = State(initialValue: tasks)
    }

    var sharedModelContainer: ModelContainer { Self.container }

    /// Static so `init()` can build the task runner from it. A stored property
    /// with a default cannot be read while `self` is still being initialized.
    static let container: ModelContainer = { storeOutcome.container }()

    /// How the library opened. Read by `MainWindowRoot` so a recovery is SHOWN
    /// rather than discovered later by an operator wondering where everything
    /// went. See `StoreRecovery` for why this cannot be a `fatalError`.
    static let storeOutcome: StoreRecovery.Outcome = {
        let schema = Schema(versionedSchema: SchemaV2.self)
        // No staged migration plan: the SchemaV1→V2 change is purely additive
        // (new song entities + new Song attributes). SwiftData's automatic lightweight
        // inference handles adding entities/relationships, which the staged
        // `.lightweight`/`.custom` APIs reject at stage construction.
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        let outcome = StoreRecovery.open(schema: schema, configuration: modelConfiguration,
                                         label: "library")
        if outcome.result == .opened { SlideDecks.addIndexes(to: modelConfiguration.url) }
        return outcome
    }()

    var body: some Scene {
        // Main control window(s). Each window/tab gets its OWN navigation and
        // library state (own sidebar selection, own Bible module, own verse
        // selection) — the presentation OUTPUT stays app-global, so whichever
        // tab presses Show owns the projector.
        WindowGroup(id: WindowIdentifiers.main) {
            MainWindowRoot()
                .environment(presentationManager)
                .environment(audioPlayerManager)
                .environment(videoPlayerService)
                .environment(historyStore)
                .environment(pinStore)
                .environment(songPriority)
                .environment(sessionRunner)
                .environment(cues)
                .environment(opened)
                .environment(studio)
                .environment(searchIndex)
                .environment(libraryTasks)
                .environmentObject(updateController)
                .frame(minWidth: 1100, minHeight: 700)
                // For what `OpenFileRouter` does not take before SwiftUI sees it:
                // to a window that is open, not to a new one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .task {
                    searchIndex.configure(container: sharedModelContainer, history: historyStore)
                    // Session TEXT items resolve {{…}} tokens through the index.
                    sessionRunner.searchIndex = searchIndex
                }
                .task { await libraryTasks.tidyUpLater() }
        }
        .modelContainer(sharedModelContainer)
        .defaultSize(width: 1400, height: 900)
        .commands {
            FileCommands()
            ViewCommands()
            PresentationCommands(pm: presentationManager)
            UpdaterCommands(updater: updateController)
            HelpCommands()
        }

        // Presentation output window
        WindowGroup(id: WindowIdentifiers.presentation, for: String.self) { _ in
            PresentationOutputView()
                .environment(presentationManager)
                .environment(videoPlayerService)
        }
        .modelContainer(sharedModelContainer)
        // Never the scene SwiftUI opens for a file handed to the app.
        .handlesExternalEvents(matching: [])
        .windowStyle(.plain)
        .windowResizability(.contentSize)
        .defaultSize(width: 1920, height: 1080)
        // Don't let macOS restore a stale output window on relaunch — the app
        // re-opens it itself, and a restored duplicate caused overlapping outputs.
        .restorationBehavior(.disabled)

        WindowGroup(id: WindowIdentifiers.songEditor, for: SongEditRequest.self) { $request in
            if let request {
                SongEditorWindow(request: request)
                    .environment(presentationManager)
                    .environment(videoPlayerService)
                    .environment(searchIndex)
                    .windowGrounds()
            }
        }
        .modelContainer(sharedModelContainer)
        .handlesExternalEvents(matching: [])
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1180, height: 780)
        // What was typed in it is not kept over a restart.
        .restorationBehavior(.disabled)
        .commandsRemoved()

        // The look editor for one slide.
        WindowGroup(id: WindowIdentifiers.slideLook, for: UUID.self) { $slide in
            if let slide {
                SlideLookWindow(slide: slide)
                    .environment(presentationManager)
                    .environment(audioPlayerManager)
                    .environment(videoPlayerService)
                    .environment(searchIndex)
                    .environment(libraryTasks)
                    .environment(cues)
                    .windowGrounds()
            }
        }
        .modelContainer(sharedModelContainer)
        .handlesExternalEvents(matching: [])
        .defaultSize(width: 1280, height: 800)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        // The look editor, one: looks belong to the app, not to a window.
        Window(String(localized: "Look", comment: "Heading — how slides look, for all of them"), id: WindowIdentifiers.lookEditor) {
            LookEditor()
                .environment(presentationManager)
                .environment(audioPlayerManager)
                .environment(videoPlayerService)
                .environment(searchIndex)
                .environment(libraryTasks)
                .environment(cues)
                .windowGrounds()
        }
        .modelContainer(sharedModelContainer)
        .handlesExternalEvents(matching: [])
        .defaultSize(width: 1280, height: 800)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        // The control room of the stream, for a second display. One: there is one
        // stream.
        Window(AppState.SidebarItem.stream.localizedName, id: WindowIdentifiers.live) {
            LiveWindow()
                .modifier(OutputKeys(isSearching: false))
                .environment(presentationManager)
                .environment(audioPlayerManager)
                .environment(videoPlayerService)
                .environment(cues)
                .environment(studio)
                .frame(minWidth: 720, minHeight: 520)
                .windowGrounds()
        }
        .modelContainer(sharedModelContainer)
        .handlesExternalEvents(matching: [])
        .defaultSize(width: 1440, height: 860)
        .restorationBehavior(.disabled)
        .commandsRemoved()

        MenuBarExtra(isInserted: $showsMenuBarItem) {
            MenuBarPanel()
                .environment(presentationManager)
                .environment(videoPlayerService)
                .environment(searchIndex)
                .environment(cues)
        } label: { MenuBarSign().environment(presentationManager) }
        .menuBarExtraStyle(.window)
        .modelContainer(sharedModelContainer)

        Settings {
            SettingsWindow()
                .environment(presentationManager)
                .environment(historyStore)
                .environment(songPriority)
                .environment(searchIndex)
                .environment(libraryTasks)
                .environment(cues)
                .environmentObject(updateController)
                .windowGrounds()
        }
        .modelContainer(sharedModelContainer)
    }
}

/// Root of one main window/tab: owns the PER-WINDOW state (navigation +
/// library selections), so different tabs can sit in different modules with
/// different Bible sources at the same time.
struct MainWindowRoot: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(SessionRunner.self) private var sessionRunner
    @Environment(Cues.self) private var cues
    @State private var appState = AppState()
    @State private var libraryManager = LibraryManager()

    /// Shown once, when the library had to be recovered on launch: by the first
    /// window, and not by every other one that is opened later.
    @State private var recoveryToShow: StoreRecovery.Result?
    private static var recoveryWasShown = false

    var body: some View {
        MainControlView()
            .environment(appState)
            .environment(libraryManager)
            // A recovery has to be SEEN. An operator who opens TopPresenter to
            // an empty library and no explanation has every reason to think the
            // app lost their work — the whole point of quarantining rather than
            // deleting is that they can be told where it went.
            .task {
                let result = TopPresenterApp.storeOutcome.result
                guard !result.isClean, !Self.recoveryWasShown else { return }
                Self.recoveryWasShown = true
                recoveryToShow = result
            }
            .alert(recoveryToShow?.title ?? "",
                   isPresented: Binding(get: { recoveryToShow != nil },
                                        set: { if !$0 { recoveryToShow = nil } }),
                   presenting: recoveryToShow) { result in
                if let folder = result.recoveredFolder {
                    Button(String(localized: "Arată fișierele", comment: "Store recovery button")) {
                        NSWorkspace.shared.activateFileViewerSelecting([folder])
                        recoveryToShow = nil
                    }
                }
                Button(String(localized: "OK", comment: "Alert button"), role: .cancel) {
                    recoveryToShow = nil
                }
            } message: { result in
                Text(result.message)
            }
            .windowGrounds()
            // A Bible replaced or deleted by a background job, or a song deleted
            // from another window, left this window's selection pointing at a
            // row that no longer exists — and the next read of it faulted a
            // deleted object. Checked whenever the library changes. Posts can
            // come from an import's thread, so this hops to the main queue.
            .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)
                .receive(on: DispatchQueue.main)) { _ in
                validateSelection()
            }
            // Not hopped to the main queue: it is posted there, and the old
            // edition is deleted as soon as this returns.
            .onReceive(NotificationCenter.default.publisher(for: .bibleWillBeReplaced)) { note in
                moveSelection(from: note.userInfo?["old"] as? PersistentIdentifier, to: note.userInfo?["id"] as? UUID)
            }
            .onReceive(NotificationCenter.default.publisher(for: .songsWillBeReplaced)) { note in
                if let songs = note.userInfo?["songs"] as? Set<UUID> { libraryManager.songsWillBeReplaced(songs) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .songsWereReplaced)) { note in
                libraryManager.songsWereReplaced(in: modelContext)
                let songs = note.userInfo?["songs"] as? Set<UUID> ?? []
                presentationManager.songsWereReplaced(songs)
                sessionRunner.songsWereReplaced(songs)
                cues.songsWereReplaced(songs)
            }
            .onReceive(NotificationCenter.default.publisher(for: .libraryWillDelete)) { note in
                if let rows = note.userInfo?["rows"] as? DoomedRows { letGo(of: rows) }
            }
            // System Spotlight result clicked → jump straight to the item.
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                guard let raw = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                      let (kind, id) = SpotlightIndexer.parse(identifier: raw) else { return }
                openFromSpotlight(kind: kind, id: id)
            }
    }

    /// This window reads an edition that is being replaced: the same passage in
    /// the new one.
    private func moveSelection(from old: PersistentIdentifier?, to id: UUID?) {
        guard let old, let id else { return }
        BibleNavigator.shared.invalidate()
        guard libraryManager.selectedBibleModule?.persistentModelID == old else { return }
        var descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let module = try? modelContext.fetch(descriptor).first { libraryManager.selectModule(module) } else { libraryManager.clearBibleSelection() }
    }

    private func letGo(of rows: DoomedRows) {
        let song = libraryManager.selectedSong
        switch rows {
        case .bibles(let ids):
            if let open = libraryManager.selectedBibleModule, ids.contains(open.id) { libraryManager.clearBibleSelection() }
            BibleNavigator.shared.invalidate()
        case .songs(let ids):
            if let song, ids.contains(song.id) { libraryManager.clearSongSelection() }
        case .collections(let ids):
            if let shown = song?.collection?.id, ids.contains(shown) { libraryManager.clearSongSelection() }
        case .allSongs:
            libraryManager.clearSongSelection()
        }
    }

    /// Drop selections whose rows are gone. One indexed count each.
    private func validateSelection() {
        if let module = libraryManager.selectedBibleModule {
            let id = module.id
            let d = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
            if (try? modelContext.fetchCount(d)) == 0 { libraryManager.clearBibleSelection() }
        }
        libraryManager.rereadSelectedSong()
        // The list went on showing the songs of a collection that is gone:
        // none, under the name "All Collections".
        if let id = libraryManager.songCollectionFilter {
            let d = FetchDescriptor<SongCollection>(predicate: #Predicate { $0.id == id })
            if (try? modelContext.fetchCount(d)) == 0 { libraryManager.songCollectionFilter = nil }
        }
        if let schedule = libraryManager.selectedSchedule {
            let id = schedule.id
            let d = FetchDescriptor<ServiceSchedule>(predicate: #Predicate { $0.id == id })
            if (try? modelContext.fetchCount(d)) == 0 { libraryManager.selectedSchedule = nil }
        }
    }

    private func openFromSpotlight(kind: String, id: UUID) {
        switch kind {
        case "song":
            var d = FetchDescriptor<Song>(predicate: Song.predicate(forID: id))
            d.fetchLimit = 1
            guard let song = (try? modelContext.fetch(d))?.first else { return }
            appState.selectedSidebarItem = .songs
            libraryManager.openSong(song)
        case "session":
            var d = FetchDescriptor<ServiceSchedule>(predicate: ServiceSchedule.predicate(forID: id))
            d.fetchLimit = 1
            guard let schedule = (try? modelContext.fetch(d))?.first else { return }
            appState.selectedSidebarItem = .schedule
            libraryManager.selectedSchedule = schedule
        default:
            break
        }
    }
}
