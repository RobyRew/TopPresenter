//
//  SongsView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Main Songs view: scalable library browser (left) + version-aware detail with a rendered
/// slide filmstrip (right).
struct SongsView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(AppState.self) private var appState

    @Query(sort: \SongCollection.name) private var collections: [SongCollection]

    /// Import is one sheet, hosted once in MainControlView.
    private func openImport() {
        NotificationCenter.default.post(name: .importFiles, object: nil,
                                        userInfo: ["kinds": [ImportKind.song.rawValue]])
    }
    @State private var showDeleteConfirmation = false
    @State private var collectionToDelete: SongCollection?

    /// Create an empty song and open the editor on it (see `SongFactory`).
    private func createSong() {
        let song = SongFactory.create(context: modelContext)
        Notification.Name.postSongChange([song.id])
        libraryManager.selectSong(song)
        libraryManager.songEditIsNew = true
        libraryManager.songToEdit = song
    }

    var body: some View {
        VStack(spacing: 0) {
            if collections.isEmpty {
                emptyStateView
            } else {
                ResizableSplit(storageKey: "split_songs", minLeading: 260, maxFraction: 0.5) {
                    SongListPanel()
                } trailing: {
                    SongDetailPanel()
                }
            }
        }
        .sheet(item: Binding(
            get: { libraryManager.songToEdit },
            set: { libraryManager.songToEdit = $0 }
        )) { song in
            SongEditorSheet(song: song)
        }

        .alert(
            String(localized: "Delete Collection", comment: "Alert title"),
            isPresented: $showDeleteConfirmation
        ) {
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) { }
            Button(String(localized: "Delete", comment: "Alert button"), role: .destructive) {
                if let collection = collectionToDelete {
                    deleteCollection(collection)
                }
            }
        } message: {
            Text(String(localized: "Are you sure you want to delete \"\(collectionToDelete?.name ?? "")\"? This cannot be undone.", comment: "Alert message"))
        }
        // The collection the list is filtered to. This read
        // selectedSongCollection, which the browser no longer sets.
        .onKeyWindowNotification(.deleteSongCollection) { _ in
            guard let id = libraryManager.songCollectionFilter else { return }
            var d = FetchDescriptor<SongCollection>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            guard let collection = (try? modelContext.fetch(d))?.first else { return }
            collectionToDelete = collection
            showDeleteConfirmation = true
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note.list")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)

            Text(String(localized: "No Song Collections", comment: "Empty state title"))
                .font(.title2)

            Text(String(localized: "Import songs to get started.\nSupported: .tpsong, OpenSong, OpenLyrics, ChordPro, PowerPoint, plain text.", comment: "Empty state message"))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            HStack(spacing: 10) {
                Button {
                    openImport()
                } label: {
                    Label(
                        String(localized: "Import Songs", comment: "Button"),
                        systemImage: "square.and.arrow.down"
                    )
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                // Importing was the ONLY way in. A first song written by hand
                // had to be typed into a file outside the app and imported.
                Button {
                    createSong()
                } label: {
                    Label(
                        String(localized: "Cântec nou", comment: "Button — create a song"),
                        systemImage: "plus"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    /// Through the library task runner, off the main thread, like the
    /// collection menu's delete. This cascaded on the main context: every
    /// song, version, section and verse of the collection faulted in and saved
    /// in one transaction, which froze the window for minutes on a scraped
    /// collection of thousands of songs.
    private func deleteCollection(_ collection: SongCollection) {
        if libraryTasks.isBusy {
            appState.showError(
                String(localized: "Collection not deleted", comment: "Alert title"),
                message: String(localized: "Another library task is still running. Try again when it finishes.",
                                comment: "Alert message"))
            return
        }
        if libraryManager.songCollectionFilter == collection.id { libraryManager.songCollectionFilter = nil }
        libraryTasks.deleteSongCollections([collection], clearing: libraryManager)
    }
}

// MARK: - Sort

/// `nonisolated`: the search index builds every ordering OFF the main actor and
/// keys them by this enum, so its Hashable conformance cannot be MainActor-bound.
nonisolated enum SongSortKey: String, CaseIterable, Identifiable, Sendable {
    case title, author, songbook, language, recent
    var id: String { rawValue }
    var label: String {
        switch self {
        case .title: return String(localized: "A-Z", comment: "Sort")
        case .author: return String(localized: "Artist", comment: "Sort")
        case .songbook: return String(localized: "Carte", comment: "Sort — by songbook")
        case .language: return String(localized: "Limbă", comment: "Sort — by language")
        case .recent: return String(localized: "Recente", comment: "Sort")
        }
    }
    var systemImage: String {
        switch self {
        case .title: return "textformat.abc"
        case .author: return "music.mic"
        case .songbook: return "book.closed"
        case .language: return "globe"
        case .recent: return "clock"
        }
    }
}

// MARK: - Song Library Browser (search, list/grid, filters — scales to thousands)

/// A row built when it is SHOWN, not when the list works out its rows.
///
/// A `List` asks its `ForEach` for every element's identity on each change,
/// and to answer it runs the row closure for every element. Two things made
/// that cost minutes at 27 000 songs: an explicit `.id(…)` on the row (the
/// identity then lives in the row's VALUE, so every row was built), and a row
/// closure that reads observable state (each element then registers an
/// observer). Measured on 27 702 songs: selecting one took 142 s, switching
/// module 130 s. The closure handed to `ForEach` now only wraps the row; the
/// row itself is built here, for the rows on screen.
struct DeferredRow<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}

struct SongListPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(AppState.self) private var appState
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(PinStore.self) private var pinStore
    @Environment(SearchIndex.self) private var index
    @Environment(SongPriorityStore.self) private var priority
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]
    /// Set from the collection menu; the alert below is the only way it is acted on.
    @State private var collectionToDelete: SongCollection?

    /// Lives on LibraryManager so detail-panel chips can set it to search.
    private var query: String { libraryManager.songLibraryQuery }
    private var queryBinding: Binding<String> {
        Binding(get: { libraryManager.songLibraryQuery }, set: { libraryManager.songLibraryQuery = $0 })
    }
    @AppStorage("songsViewMode") private var viewModeRaw: String = LibraryViewMode.list.rawValue

    private var viewMode: Binding<LibraryViewMode> {
        Binding(get: { LibraryViewMode(rawValue: viewModeRaw) ?? .list },
                set: { viewModeRaw = $0.rawValue })
    }
    private var isGrid: Bool { viewMode.wrappedValue == .grid }

    private var hasExtraFilters: Bool {
        onlyVerified || onlyWithMedia || !languageFilter.isEmpty
    }

    private var activeCollectionName: String {
        guard let id = collectionFilter,
              let col = collections.first(where: { $0.id == id })
        else { return String(localized: "Toate", comment: "All collections") }
        return col.name
    }
    @State private var sortKey: SongSortKey = .title
    @State private var languageFilter = ""        // "" = all
    /// nil = all. On the library manager, so the toolbar's collection picker
    /// and this list filter by the same value.
    private var collectionFilter: UUID? {
        get { libraryManager.songCollectionFilter }
        nonmutating set { libraryManager.songCollectionFilter = newValue }
    }
    @State private var onlyWithMedia = false
    @State private var onlyVerified = false
    /// Grid cell under the pointer — reveals its pin toggle on hover.
    @State private var hoveredSongID: UUID?
    /// Set by the context menu; raises the delete confirmation.
    @State private var songToDelete: Song?

    private var availableLanguages: [String] { index.availableLanguages }

    // MARK: Rendered rows — computed ONCE per input change, never in `body`
    //
    // `filtered` and `grouped` used to be computed properties. `body` read
    // `filtered.isEmpty`, the toolbar read `filtered.count`, and the list read
    // `grouped`, which read `filtered` again — three full passes over every song
    // in the library plus a grouping pass, on EVERY render. Selecting a song
    // re-rendered this panel, so at 40k songs picking one paid for four sweeps
    // of the whole library before anything appeared.
    //
    // Now the sweep runs in `.task(id:)`, keyed on the things it actually
    // depends on, and `body` renders stored results.

    /// One rendered section: an A-Z initial / book / language, or the pin group.
    nonisolated struct SongGroup: Identifiable, Equatable, Sendable {
        let key: String
        let songs: [SongIndexEntry]
        var id: String { key }
    }

    /// Everything the sweep depends on. When this is unchanged the previous
    /// result is still correct, whatever else re-rendered.
    private struct ListInputs: Equatable {
        let query: String
        let sortKey: SongSortKey
        let language: String
        let collection: UUID?
        let onlyWithMedia: Bool
        let onlyVerified: Bool
        let generation: Int
        let pinned: Set<UUID>
        let priority: SongPriorityRules
    }

    private var inputs: ListInputs {
        ListInputs(query: query, sortKey: sortKey, language: languageFilter,
                   collection: collectionFilter, onlyWithMedia: onlyWithMedia,
                   onlyVerified: onlyVerified, generation: index.songsGeneration,
                   pinned: pinStore.pinnedSongIDs, priority: priority.rules)
    }

    @State private var groups: [SongGroup] = []
    @State private var matchCount = 0
    /// The sweep has produced a result at least once. Without this the panel
    /// renders its empty state on the very first frame — before `.task` has run —
    /// so a full library flashes „Niciun cântec" every time the tab opens.
    @State private var didSweep = false
    /// The last song selected by clicking a row HERE. Selections that match it
    /// must not scroll the list: centring the row the operator just clicked
    /// yanks the list under the pointer.
    @State private var locallySelected: UUID?
    /// A song to scroll to once the list holds it: the rows are rebuilt by a
    /// debounced sweep, so a reveal asked for before that (tab just opened,
    /// search just cleared) scrolled to a row that was not there yet.
    @State private var pendingReveal: UUID?
    /// Bumped each time the sweep publishes rows.
    @State private var sweepSerial = 0

    /// What decides WHICH songs are listed and in what order. A change here
    /// is a new list: it is shown from the top.
    private struct ListShape: Equatable {
        /// What the query searches for. The raw text is not it: a trailing
        /// space is the same search.
        let tokens: [String]
        let sortKey: SongSortKey
        let language: String
        let collection: UUID?
        let onlyWithMedia: Bool
        let onlyVerified: Bool
        let priority: SongPriorityRules
    }
    @State private var shownShape: ListShape?

    /// The list as the table shows it: group headings and songs in one run.
    nonisolated enum ListRow: Sendable {
        case header(String)
        case song(SongIndexEntry)
    }
    /// Names a row of the list or the grid for `VirtualList`.
    nonisolated enum RowID: Hashable, Sendable {
        case header(String)
        case song(UUID)
        /// A row of grid cells, by its place: group key and row number.
        case cells(String)
    }
    @State private var listRows: [ListRow] = []
    /// Where each song is in `listRows`.
    @State private var rowOfSong: [UUID: Int] = [:]
    /// Bumped to show the list from the top.
    @State private var topSerial = 0
    /// Bumped to bring the selected song into view.
    @State private var revealSerial = 0

    /// The sweep's input, captured on the main actor. Every field is a value,
    /// so taking it is O(1) — the arrays are copy-on-write.
    private func sweepInput() -> SongSweepInput {
        let searching = !searchTokens(query).isEmpty
        return SongSweepInput(
            songs: index.songs, tokens: index.songTokens,
            // Always: "verificat" alone is a FILTER, stripped inside the sweep,
            // which then browses — over an empty order it returned no songs.
            order: index.sortedOrder(for: sortKey),
            presentCounts: index.presentCounts, priority: priority.rules,
            ranks: searching ? index.rankTable(for: priority.rules) : [],
            query: query, sortKey: sortKey, language: languageFilter,
            collection: collectionFilter, onlyWithMedia: onlyWithMedia,
            onlyVerified: onlyVerified, pinned: pinStore.pinnedSongIDs,
            noSongbookLabel: String(localized: "Fără carte", comment: "No songbook"))
    }

    /// Run the sweep OFF the main actor and publish it, unless the inputs moved
    /// on while it ran. Typing waits for the keystrokes to settle first.
    private func rebuildRows(debounce: Bool) async {
        if debounce {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
        }
        let input = sweepInput()
        let cancellation = SweepCancellation()
        let built = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { () -> (SongSweep.Result, [ListRow], [UUID: Int])? in
                guard let result = SongSweep.run(input, isCancelled: { cancellation.isCancelled }) else { return nil }
                // Headings and songs as one run of rows, and where each song
                // is in it — built here, off the main actor.
                var rows: [ListRow] = []
                rows.reserveCapacity(result.count + result.groups.count)
                var place: [UUID: Int] = [:]
                place.reserveCapacity(result.count)
                for (position, group) in result.groups.enumerated() {
                    if let heading = Self.heading(of: group, at: position, in: result.groups) {
                        rows.append(.header(heading))
                    }
                    for song in group.songs {
                        place[song.id] = rows.count
                        rows.append(.song(song))
                    }
                }
                return (result, rows, place)
            }.value
        } onCancel: {
            cancellation.cancel()
        }
        guard !Task.isCancelled, let (result, rows, place) = built else { return }
        let shape = ListShape(tokens: searchTokens(input.query), sortKey: input.sortKey,
                              language: input.language, collection: input.collection,
                              onlyWithMedia: input.onlyWithMedia, onlyVerified: input.onlyVerified,
                              priority: input.priority)
        if shape != shownShape {
            topSerial &+= 1
            // After a filter or a sort the selected song is brought back
            // when it is still listed; a new SEARCH shows its first results.
            if shape.tokens == shownShape?.tokens,
               let selected = libraryManager.selectedSong?.id, place[selected] != nil {
                pendingReveal = selected
            }
        }
        shownShape = shape
        listRows = rows
        rowOfSong = place
        matchCount = result.count
        groups = result.groups
        sweepSerial &+= 1
        didSweep = true
    }

    /// The query the last sweep ran with — a change to ONLY the query is typing.
    @State private var sweptQuery: String?

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if index.songs.isEmpty && index.isBuilding {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(String(localized: "Se indexează biblioteca…", comment: "Index building"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if didSweep && groups.isEmpty {
                ContentUnavailableView(
                    String(localized: "Niciun cântec", comment: "Empty"),
                    systemImage: "magnifyingglass",
                    description: Text(String(localized: "Ajustează căutarea sau filtrele.", comment: "Empty"))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if isGrid {
                gridView
            } else {
                listView
            }
        }
        // The ONE place the library sweep runs. `.task(id:)` fires on appear and
        // whenever `inputs` differs — never because something unrelated
        // re-rendered the panel.
        .task(id: inputs) {
            let typing = didSweep && sweptQuery != nil && sweptQuery != inputs.query
            sweptQuery = inputs.query
            await rebuildRows(debounce: typing)
        }
        .onChange(of: revealTarget, initial: true) { _, id in reveal(id) }
        .onChange(of: libraryManager.songRevealSerial) { reveal(revealTarget, asked: true) }
        .onChange(of: sweepSerial) { revealPending() }
        .confirmDestructive(
            String(localized: "Delete Song", comment: "Alert title"),
            item: $songToDelete,
            name: { $0.title },
            perform: { deleteSong($0) }
        )
        // Its own alert rather than `confirmDestructive`: the generic message
        // says only "this cannot be undone", and deleting a collection CASCADES
        // to every song in it. That has to be said out loud, with the count.
        .alert(String(localized: "Șterge colecția?", comment: "Alert title"),
               isPresented: Binding(get: { collectionToDelete != nil },
                                    set: { if !$0 { collectionToDelete = nil } }),
               presenting: collectionToDelete) { col in
            Button(String(localized: "Șterge", comment: "Alert button"), role: .destructive) {
                collectionToDelete = nil
                // The runner takes one job at a time and used to drop this one
                // without a word while an import or export ran.
                guard !warnIfBusy(String(localized: "Collection not deleted", comment: "Alert title")) else { return }
                if collectionFilter == col.id { collectionFilter = nil }
                libraryTasks.deleteSongCollections([col], clearing: libraryManager)
            }
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) {
                collectionToDelete = nil
            }
        } message: { col in
            Text(String(localized: "„\(col.name)” și cele \(index.collectionCounts[col.id] ?? 0) cântece ale ei dispar definitiv. Mută-le întâi în altă colecție dacă vrei să le păstrezi.",
                        comment: "Delete collection message"))
        }
    }

    /// Create an empty song and open it in the editor.
    ///
    /// Until this existed the library could only be filled by importing a file:
    /// `Song(...)` was called from `ImportService` and nowhere else.
    private func createSong() {
        let song = SongFactory.create(in: collections.first { $0.id == collectionFilter },
                                      context: modelContext)
        Notification.Name.postSongChange([song.id])
        libraryManager.selectSong(song)
        libraryManager.songEditVersionID = nil
        libraryManager.songEditSectionKey = nil
        libraryManager.songEditIsNew = true
        libraryManager.songToEdit = song
    }

    /// Fetch the real @Model for an entry ON DEMAND (selection, menu actions).
    private func withSong(_ id: UUID, _ action: (Song) -> Void) {
        var d = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        if let song = (try? modelContext.fetch(d))?.first { action(song) }
    }

    private var toolbar: some View {
        LibraryHeader(
            query: queryBinding,
            placeholder: String(localized: "Caută cântece…", comment: "Search"),
            viewMode: viewMode,
            count: String(localized: "\(matchCount) cântece", comment: "Count")
        ) {
            LibraryHeaderButton(systemImage: "plus",
                                help: String(localized: "Cântec nou", comment: "Tooltip — create a song"),
                                prominent: true) {
                createSong()
            }
            // The filter menu is an ACTION, not a filter chip: it opens a sheet
            // of switches rather than toggling one thing.
            Menu {
                if !availableLanguages.isEmpty {
                    Picker(String(localized: "Limbă", comment: "Language"), selection: $languageFilter) {
                        Text(String(localized: "Toate", comment: "All")).tag("")
                        ForEach(availableLanguages, id: \.self) { Text($0.uppercased()).tag($0) }
                    }
                }
                Toggle(String(localized: "Doar cu media", comment: "Filter"), isOn: $onlyWithMedia)
                Toggle(String(localized: "Doar verificate", comment: "Filter — verified only"), isOn: $onlyVerified)
            } label: {
                Image(systemName: hasExtraFilters
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .background(
                        hasExtraFilters ? AnyShapeStyle(appHighlight) : AnyShapeStyle(.quaternary.opacity(0.5)),
                        in: Circle()
                    )
                    .foregroundStyle(hasExtraFilters ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(String(localized: "Filtre suplimentare", comment: "Tooltip"))
        } filters: {
            // The collection selector was a stock `Picker` — the only unstyled
            // AppKit control in a row of custom chips, which is exactly why it
            // looked pasted in. Same chip as its neighbours, with a caret to say
            // it opens rather than toggles.
            Menu {
                Button(String(localized: "Toate", comment: "All collections")) { collectionFilter = nil }
                Button(String(localized: "Exportă toate cântecele…", comment: "Menu — export every song")) {
                    exportSongs(nil)
                }
                .disabled(index.songs.isEmpty)
                Divider()
                // Each collection is a submenu: pick it to filter, or act on it.
                // Managing collections had no home at all — the delete command
                // in the menu bar read `selectedSongCollection`, which this
                // browser never sets, so it always deleted nothing.
                ForEach(collections) { col in
                    Menu(col.name) {
                        Button(String(localized: "Arată doar această colecție", comment: "Menu")) {
                            collectionFilter = col.id
                        }
                        Button(String(localized: "Exportă colecția…", comment: "Menu — export one collection")) {
                            exportSongs([col])
                        }
                        .disabled((index.collectionCounts[col.id] ?? 0) == 0)
                        Divider()
                        Menu(String(localized: "Mută toate cântecele în", comment: "Menu")) {
                            ForEach(collections.filter { $0.id != col.id }) { target in
                                Button(target.name) {
                                    guard !warnIfBusy(String(localized: "Songs not moved", comment: "Alert title")) else { return }
                                    libraryTasks.moveSongs(from: col, to: target)
                                }
                            }
                        }
                        .disabled(collections.count < 2 || (index.collectionCounts[col.id] ?? 0) == 0)
                        Divider()
                        Button(role: .destructive) {
                            collectionToDelete = col
                        } label: {
                            Label(String(localized: "Șterge colecția…", comment: "Menu"), systemImage: "trash")
                        }
                    }
                }
            } label: {
                LibraryChipLabel(label: activeCollectionName,
                                 icon: "books.vertical",
                                 isActive: collectionFilter != nil,
                                 showsChevron: true)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()

            ForEach(SongSortKey.allCases) { key in
                LibraryChip(label: key.label,
                            icon: key.systemImage,
                            isActive: sortKey == key) { sortKey = key }
            }
        }
    }

    /// Sentinel group key for the session pins — see `SongSweep.pinnedGroupKey`.
    static let pinnedGroupKey = SongSweep.pinnedGroupKey
    /// Heading key of the songs that are in no named group, used only when
    /// the pinned group stands before them.
    nonisolated static let restGroupKey = "\u{0}rest"

    /// The heading row a group gets, nil for none. A search or the Recent
    /// sort puts every song in ONE group without a key; with pins above it,
    /// that group needs a heading of its own, or the floating "Fixate"
    /// heading (and its clear-pins button) stays over every result.
    nonisolated static func heading(of group: SongGroup, at position: Int, in groups: [SongGroup]) -> String? {
        if !group.key.isEmpty { return group.key }
        return position > 0 && groups[position - 1].key == SongSweep.pinnedGroupKey ? restGroupKey : nil
    }

    /// A very subtle group heading.
    private func subtleHeader(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Group heading, with the pinned ("Fixate") group getting a pin icon and a
    /// clear-all-pins button; every other key renders the plain subtle header.
    @ViewBuilder
    private func groupHeader(_ key: String) -> some View {
        if key == Self.pinnedGroupKey {
            HStack(spacing: 4) {
                Image(systemName: "pin.fill")
                    .font(.caption2)
                    .foregroundStyle(appAccent)
                Text(String(localized: "Fixate", comment: "Pinned songs group heading"))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    pinStore.clearPins()
                } label: {
                    Image(systemName: "xmark.circle")
                        .font(.caption2)
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.tertiary)
                .help(String(localized: "Șterge toate fixările", comment: "Tooltip — clear session pins"))
            }
        } else if key == Self.restGroupKey {
            subtleHeader(String(localized: "Toate", comment: "All collections"))
        } else {
            subtleHeader(key)
        }
    }

    /// The list: a table that builds the rows in view (`VirtualList` says
    /// why it is not a SwiftUI `List`).
    private var listView: some View {
        let rows = listRows
        let place = rowOfSong
        return VirtualList<RowID>(
            count: rows.count,
            serial: sweepSerial,
            id: { row in
                switch rows[row] {
                case .header(let key): .header(key)
                case .song(let entry): .song(entry.id)
                }
            },
            isHeader: { row in
                if case .header = rows[row] { true } else { false }
            },
            indexOf: { id in
                if case .song(let song) = id { place[song] } else { nil }
            },
            rowHeight: 44,
            selection: libraryManager.selectedSong.map { .song($0.id) },
            onSelect: { id in
                guard case .song(let song) = id else { return }
                locallySelected = song
                withSong(song) { libraryManager.selectSong($0) }
            },
            topSerial: topSerial,
            reveal: { libraryManager.selectedSong.map { .song($0.id) } },
            revealSerial: revealSerial,
            content: { row, _ in
                switch rows[row] {
                case .header(let key):
                    AnyView(groupHeader(key)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading))
                case .song(let entry):
                    AnyView(songRow(entry))
                }
            })
    }

    private func songRow(_ entry: SongIndexEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title).font(.body).lineLimit(1)
            HStack(spacing: 6) {
                if !entry.author.isEmpty {
                    Text(entry.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                songBadges(entry)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 8).opacity(0.5) }
        .contentShape(Rectangle())
        .contextMenu { songMenu(entry) }
    }

    /// One row of the grid: a heading, or the songs of one group that sit
    /// side by side. A row of cells is named by its PLACE in the group, not
    /// by a song in it: one pin moves every later song back a cell.
    nonisolated enum GridRow: Sendable {
        case header(String)
        case cells(key: String, songs: ArraySlice<SongIndexEntry>)
    }

    /// The grid's rows for one sweep and one column count, kept so that a
    /// redraw does not cut the library into rows again.
    private final class GridRows {
        var serial = -1
        var columns = 0
        var rows: [GridRow] = []
        var place: [String: Int] = [:]
    }
    @State private var gridCache = GridRows()

    private static func gridRowKey(group: String, index: Int) -> String { "\(group)#\(index)" }

    private func gridRows(columns: Int) -> GridRows {
        let cache = gridCache
        guard cache.serial != sweepSerial || cache.columns != columns else { return cache }
        var rows: [GridRow] = []
        var place: [String: Int] = [:]
        for (position, group) in groups.enumerated() {
            if let heading = Self.heading(of: group, at: position, in: groups) { rows.append(.header(heading)) }
            for start in stride(from: 0, to: group.songs.count, by: columns) {
                let key = Self.gridRowKey(group: group.key, index: start / columns)
                place[key] = rows.count
                rows.append(.cells(key: key, songs: group.songs[start..<min(start + columns, group.songs.count)]))
            }
        }
        cache.serial = sweepSerial
        cache.columns = columns
        cache.rows = rows
        cache.place = place
        return cache
    }

    /// The key of the grid row that holds a song; nil when no row does.
    private func gridRowKey(of song: UUID, columns: Int) -> String? {
        for group in groups {
            if let index = group.songs.firstIndex(where: { $0.id == song }) {
                return Self.gridRowKey(group: group.key, index: index / columns)
            }
        }
        return nil
    }

    /// The cells a width holds, the way the adaptive grid counted them:
    /// 164 pt cells, 10 pt apart, 8 pt of padding each side.
    private static func gridColumns(for width: CGFloat) -> Int {
        max(1, Int((width - 16 + 10) / 174))
    }

    /// The grid is the same table as the list, with rows of cells. As a
    /// `LazyVGrid` it built every cell before the one it scrolled to: with
    /// 27 702 songs and the selected one near the end, showing the grid took
    /// 40 s and picking a cell 70 s.
    private var gridView: some View {
        GeometryReader { geometry in
            let columns = Self.gridColumns(for: geometry.size.width)
            let grid = gridRows(columns: columns)
            let rows = grid.rows
            let place = grid.place
            VirtualList<RowID>(
                count: rows.count,
                // Another width is another set of rows.
                serial: sweepSerial &* 64 &+ columns,
                id: { row in
                    switch rows[row] {
                    case .header(let key): .header(key)
                    case .cells(let key, _): .cells(key)
                    }
                },
                isHeader: { row in
                    if case .header = rows[row] { true } else { false }
                },
                indexOf: { id in
                    if case .cells(let key) = id { place[key] } else { nil }
                },
                rowHeight: 142,
                topSerial: topSerial,
                reveal: {
                    libraryManager.selectedSong
                        .flatMap { gridRowKey(of: $0.id, columns: columns) }
                        .map { .cells($0) }
                },
                // A new width opens at the top: the selected song is brought back.
                revealSerial: revealSerial &* 64 &+ columns,
                content: { row, _ in
                    switch rows[row] {
                    case .header(let key):
                        AnyView(groupHeader(key)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading))
                    case .cells(_, let songs):
                        AnyView(gridRow(songs, columns: columns))
                    }
                })
        }
    }

    private func gridRow(_ songs: ArraySlice<SongIndexEntry>, columns: Int) -> some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(songs) { song in gridCell(song).frame(maxWidth: .infinity) }
            // A short last row keeps the cell width of the rows above it.
            ForEach(0..<max(0, columns - songs.count), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The song the list should bring into view: whatever is selected.
    ///
    /// ⌘K already switched to the Songs tab and selected the result, but the
    /// list never moved — at 40k rows the selected song was thousands of rows
    /// out of sight, so opening a search hit looked like nothing had happened.
    private var revealTarget: UUID? { libraryManager.selectedSong?.id }

    /// `asked`: an opener outside the list (`LibraryManager.openSong`) asked
    /// for it, so it scrolls even to a row that was last selected by a click
    /// here and has since been scrolled away from.
    private func reveal(_ id: UUID?, asked: Bool = false) {
        guard let id else { return }
        // Selected by clicking a row in THIS list — it is already on screen.
        guard asked || id != locallySelected else { return }
        locallySelected = nil   // the selection moved on; a later return to that row reveals again
        // The rows are not there yet (the panel just appeared): the sweep's
        // publish reveals. Without this the branch below ran on an empty list
        // and cleared a search that was still typed in.
        guard didSweep else { pendingReveal = id; return }
        // A song the current filter hides cannot be scrolled to. Clearing the
        // browser's own query is the only way to show it, and is what the
        // operator asked for by opening it — but only when it is actually
        // missing, so an unrelated search survives.
        if rowOfSong[id] == nil {
            pendingReveal = id
            if !query.isEmpty { libraryManager.songLibraryQuery = "" }
            return
        }
        revealSerial &+= 1
    }

    private func revealPending() {
        guard let id = pendingReveal else { return }
        // The selection moved on while the song was still hidden by a filter:
        // the list used to jump to it later, away from the song now selected.
        guard id == libraryManager.selectedSong?.id else { pendingReveal = nil; return }
        guard rowOfSong[id] != nil else { return }
        pendingReveal = nil
        revealSerial &+= 1
    }

    private func gridCell(_ entry: SongIndexEntry) -> some View {
        Button {
            locallySelected = entry.id
            withSong(entry.id) { libraryManager.selectSong($0) }
        } label: {
            VStack(spacing: 0) {
                SongThemeSlideView(text: entry.firstLine.isEmpty ? entry.title : entry.firstLine, fontSize: 8)
                    .frame(height: 62)
                    .clipped()
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title).font(.callout.weight(.medium)).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !entry.author.isEmpty {
                        Text(entry.author).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    HStack { songBadges(entry); Spacer() }
                }
                .padding(8)
            }
            .frame(height: 132, alignment: .top)
            .background(
                libraryManager.selectedSong?.id == entry.id
                    ? appAccent.opacity(0.18)
                    : Color.secondary.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(libraryManager.selectedSong?.id == entry.id ? appHighlight : Color.clear, lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            // Pin toggle: always visible when pinned, revealed on hover otherwise.
            if pinStore.isPinned(entry.id) || hoveredSongID == entry.id {
                Button { pinStore.togglePin(entry.id) } label: {
                    Image(systemName: pinStore.isPinned(entry.id) ? "pin.fill" : "pin")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(pinStore.isPinned(entry.id) ? appAccent : .secondary)
                        .padding(4)
                        .background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .padding(4)
                .help(pinStore.isPinned(entry.id)
                        ? String(localized: "Anulează fixarea", comment: "Tooltip — unpin song")
                        : String(localized: "Fixează sus", comment: "Tooltip — pin song to top"))
            }
        }
        .onHover { inside in
            if inside { hoveredSongID = entry.id }
            else if hoveredSongID == entry.id { hoveredSongID = nil }
        }
        .contextMenu { songMenu(entry) }
    }

    @ViewBuilder
    private func songMenu(_ entry: SongIndexEntry) -> some View {
        Button { pinStore.togglePin(entry.id) } label: {
            Label(pinStore.isPinned(entry.id)
                    ? String(localized: "Anulează fixarea", comment: "Menu — unpin song")
                    : String(localized: "Fixează sus", comment: "Menu — pin song to top for this session"),
                  systemImage: pinStore.isPinned(entry.id) ? "pin.slash" : "pin")
        }
        Divider()
        Button { withSong(entry.id) { projectFirstSlide($0) } } label: {
            Label(String(localized: "Proiectează", comment: "Menu"), systemImage: "play.fill")
        }
        AddToSessionMenu(draft: { fetchSong(entry.id).map { .song($0, version: nil) } })
        Button { withSong(entry.id) { libraryManager.selectSong($0) } } label: {
            Label(String(localized: "Deschide", comment: "Menu"), systemImage: "eye")
        }
        Button {
            withSong(entry.id) { song in
                libraryManager.selectSong(song)
                libraryManager.songEditVersionID = nil
                libraryManager.songEditSectionKey = nil
                libraryManager.songToEdit = song
            }
        } label: {
            Label(String(localized: "Editează…", comment: "Menu"), systemImage: "pencil")
        }
        Button {
            withSong(entry.id) { song in
                song.verified.toggle()
                song.modifiedDate = .now
                try? modelContext.save()
                Notification.Name.postSongChange([song.id])
            }
        } label: {
            Label(entry.verified ? String(localized: "Scoate verificarea", comment: "Menu")
                                 : String(localized: "Marchează verificat", comment: "Menu"),
                  systemImage: entry.verified ? "checkmark.seal.fill" : "checkmark.seal")
        }
        Divider()
        Menu {
            ForEach(collections.filter { $0.id != entry.collectionID }) { target in
                Button(target.name) {
                    withSong(entry.id) { song in
                        song.collection = target
                        try? modelContext.save()
                        Notification.Name.postSongChange([song.id])
                    }
                }
            }
        } label: {
            Label(String(localized: "Mută în colecția", comment: "Menu"), systemImage: "folder")
        }
        .disabled(collections.count < 2)
        Button { withSong(entry.id) { exportSong($0) } } label: {
            Label(String(localized: "Exportă JSON…", comment: "Menu"), systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(role: .destructive) { withSong(entry.id) { songToDelete = $0 } } label: {
            Label(String(localized: "Șterge cântecul", comment: "Menu"), systemImage: "trash")
        }
    }

    /// Optional-returning fetch for closures that need a Song value.
    private func fetchSong(_ id: UUID) -> Song? {
        var d = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return (try? modelContext.fetch(d))?.first
    }

    /// True (after telling the operator) when the library task runner is busy.
    private func warnIfBusy(_ title: String) -> Bool {
        guard libraryTasks.isBusy else { return false }
        appState.showError(title, message: String(
            localized: "Another library task is still running. Try again when it finishes.",
            comment: "Alert message"))
        return true
    }

    private func projectFirstSlide(_ song: Song) {
        libraryManager.selectSong(song)
        let version = song.activeVersion
        // The shared builder, like every other path: this one built its own
        // slides with the bilingual line forced off.
        let slides = SongSlideCache.slides(for: song, version: version)
        guard let first = slides.first else { return }
        libraryManager.selectSongSlide(text: first.text, label: first.label, index: 0, count: first.total)
        presentationManager.showSongVerse(
            text: first.text, title: song.title, verseLabel: first.label,
            slideIndex: 0, slideCount: first.total, song: song, version: version,
            sectionType: first.type, lines: first.lines
        )
    }

    /// Export some collections (nil = every song) to a folder, as `.tpsong`
    /// files — off the main thread, in the library task strip.
    private func exportSongs(_ collections: [SongCollection]?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = String(localized: "Choose a folder for the exported songs", comment: "Panel message")
        panel.prompt = String(localized: "Export Here", comment: "Panel button")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        if !libraryTasks.exportSongs(collections: collections, to: folder) {
            appState.showError(
                String(localized: "Export not started", comment: "Alert title"),
                message: String(localized: "Another library task is still running. Try again when it finishes.",
                                comment: "Alert message"))
        }
    }

    private func exportSong(_ song: Song) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: TopPresenterFormat.song.fileExtension) ?? .json]
        panel.nameFieldStringValue = ExportNaming.filename(song.title, format: .song)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ExportService.exportSongToTopPresenterJSON(song).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            // A full disk or a read-only volume used to leave no file and no word.
            appState.showError(String(localized: "Export Failed", comment: "Alert title"),
                               message: error.localizedDescription)
        }
    }

    private func deleteSong(_ song: Song) {
        if libraryManager.selectedSong?.id == song.id {
            libraryManager.selectedSong = nil
            libraryManager.selectedSongVersion = nil
            libraryManager.songSlideText = ""
        }
        let id = song.id
        modelContext.delete(song)
        try? modelContext.save()
        // Named: the index drops this one entry instead of re-walking the
        // whole library for a single delete.
        Notification.Name.postSongChange([id])
    }

    @ViewBuilder
    private func songBadges(_ entry: SongIndexEntry) -> some View {
        HStack(spacing: 4) {
            if pinStore.isPinned(entry.id) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10)).foregroundStyle(appAccent)
                    .help(String(localized: "Fixat pentru această sesiune", comment: "Pinned badge"))
            }
            if entry.verified {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 10)).foregroundStyle(.green)
                    .help(String(localized: "Verificat", comment: "Verified badge"))
            }
            if entry.versionCount > 1 { badge("\(entry.versionCount)×", color: .purple) }
            if !entry.language.isEmpty { badge(entry.language.uppercased(), color: .blue) }
            if !entry.songNumber.isEmpty { badge("#\(entry.songNumber)", color: .gray) }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(color.opacity(0.2), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Song Detail (version picker + rendered slide filmstrip)

struct SongDetailPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(HistoryStore.self) private var historyStore
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @AppStorage("song_maxLinesPerSlide") private var maxLines: Int = 6
    @AppStorage("song_bilingual") private var bilingual: Bool = false

    private static let histFmt: DateFormatter = {
        let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .none; return f
    }()

    var body: some View {
        if let song = libraryManager.selectedSong {
            let version = libraryManager.selectedSongVersion ?? song.activeVersion
            VStack(spacing: 0) {
                header(song: song, version: version)
                Divider()
                SongSlideFilmstrip(song: song, version: version)
            }
        } else {
            placeholder(icon: "music.note", text: String(localized: "Selectează un cântec", comment: "Placeholder"))
        }
    }

    @ViewBuilder
    private func header(song: Song, version: SongVersion?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                // Left column: Title · Book (middle) · Artist (max half width).
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(song.title).font(.title3.bold()).lineLimit(2)
                        if song.verified {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                                .help(String(localized: "Verificat", comment: "Verified"))
                        }
                    }
                    if let sb = song.songbook {
                        searchText(sb.name + (song.songbookNumber.isEmpty ? "" : " #\(song.songbookNumber)"),
                                   query: sb.name, font: .caption)
                    }
                    if !song.author.isEmpty {
                        searchText(song.author, query: song.author, font: .subheadline)
                            .lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: 280, alignment: .leading)   // artist ≈ half the panel
                    }
                }
                Spacer(minLength: 8)
                // Right column: presentation history on top, key/chords, then Edit (lower).
                VStack(alignment: .trailing, spacing: 6) {
                    if let h = songHistory(song) {
                        Button { appState.selectedSidebarItem = .history } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "clock.arrow.circlepath").font(.caption2)
                                Text(String(localized: "Prezentat \(h.timesPresented)×", comment: "History chip"))
                                Text("·").foregroundStyle(.secondary)
                                Text(Self.histFmt.string(from: h.lastPresented))
                            }
                            .font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                            .background(appAccent.opacity(0.14), in: Capsule())
                            .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Deschide istoricul prezentărilor", comment: "History tooltip"))
                    }
                    if songHasChords(song) {
                        SongChordControl(song: song, version: version)
                    } else if let key = version?.key, !key.isEmpty {
                        infoChip(String(localized: "Ton: \(key)", comment: "Key"))
                    }
                    Button {
                        // No selectSong here: the song IS the selected one, and
                        // selecting it again put the pane back on the original
                        // version, so an edit to „Versiunea 2" looked unapplied.
                        libraryManager.songEditVersionID = version?.id
                        libraryManager.songEditSectionKey = nil
                        libraryManager.songToEdit = song
                    } label: {
                        Label(String(localized: "Editează", comment: "Edit button"), systemImage: "pencil")
                            .frame(minWidth: 100)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .help(String(localized: "Editează cântecul", comment: "Edit tooltip"))
                }
            }
            if song.sortedVersions.count > 1 {
                HStack(spacing: 6) {
                    Picker("", selection: Binding(
                        get: { (libraryManager.selectedSongVersion ?? song.activeVersion)?.id },
                        set: { id in
                            if let id, let v = song.versions.first(where: { $0.id == id }) {
                                libraryManager.selectSongVersion(v)
                            }
                        }
                    )) {
                        ForEach(song.sortedVersions) { v in
                            Text(verbatim: (song.originalVersionID == v.id.uuidString ? "★ " : "")
                                 + (v.name.isEmpty ? String(localized: "Versiune", comment: "Version") : v.name))
                                .tag(Optional(v.id))
                        }
                    }
                    .labelsHidden().fixedSize()

                    // Mark the shown version as ORIGINAL — the default that gets
                    // presented, searched first and exported as "original": true.
                    let shown = libraryManager.selectedSongVersion ?? song.activeVersion
                    let isOriginal = shown.map { song.originalVersionID == $0.id.uuidString } ?? false
                    Button {
                        guard let shown else { return }
                        song.originalVersionID = shown.id.uuidString
                        ImportService.applyOriginalVersionChange(for: song, modelContext: modelContext)
                    } label: {
                        Image(systemName: isOriginal ? "star.fill" : "star")
                            .foregroundStyle(isOriginal ? .yellow : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(isOriginal)
                    .help(isOriginal
                          ? String(localized: "Versiunea originală (implicită)", comment: "Tooltip")
                          : String(localized: "Marchează ca original — devine versiunea implicită", comment: "Tooltip"))
                }
            }

            // Quick song facts — most chips search for more songs with that value.
            infoRow(song: song, version: version)
        }
        .padding(.horizontal).padding(.vertical, 8)
    }

    /// A compact row of song facts shown above the slides. Tag-like chips are
    /// clickable and refine the library search; source file + web link are special.
    @ViewBuilder
    private func infoRow(song: Song, version: SongVersion?) -> some View {
        let tempo = (version?.tempo.isEmpty == false ? version?.tempo : nil) ?? (song.tempo.isEmpty ? nil : song.tempo)
        let lang = (version?.language.isEmpty == false ? version?.language : nil) ?? (song.language.isEmpty ? nil : song.language)
        let sectionCount = version?.sections.count ?? 0
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if !song.sourceFile.isEmpty {
                    Label(song.sourceFile, systemImage: "doc.text")
                        .font(.caption).labelStyle(.titleAndIcon)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.quaternary, in: Capsule()).lineLimit(1)
                        .help(String(localized: "Fișierul importat", comment: "Import file tooltip"))
                } else if let col = song.collection?.name, !col.isEmpty {
                    searchChip(col, query: col, systemImage: "tray.and.arrow.down")
                }
                if let url = song.webURL {
                    Link(destination: url) {
                        Label(String(localized: "Pe web", comment: "Web link chip"), systemImage: "link")
                            .font(.caption).labelStyle(.titleAndIcon)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(appAccent.opacity(0.14), in: Capsule())
                    }
                    .help(url.absoluteString)
                }
                if !song.ccliNumber.isEmpty { infoChip("CCLI \(song.ccliNumber)") }
                if let tempo { infoChip("\(tempo) BPM") }
                if let lang { searchChip(lang.uppercased(), query: lang) }
                if !song.style.isEmpty { searchChip(song.style, query: song.style) }
                if sectionCount > 0 { infoChip(String(localized: "\(sectionCount) secțiuni", comment: "Section count")) }
                ForEach(song.themes.prefix(5), id: \.self) { searchChip($0, query: $0) }
                if !song.editLog.isEmpty {
                    infoChip(String(localized: "Modificat \(Self.histFmt.string(from: song.modifiedDate))", comment: "Modified date"))
                }
            }
        }
    }

    /// A chip that, when clicked, sets the library search to `query` (find similar).
    private func searchChip(_ text: String, query: String, systemImage: String? = nil) -> some View {
        Button { libraryManager.songLibraryQuery = query } label: {
            Group {
                if let systemImage {
                    Label(text, systemImage: systemImage).labelStyle(.titleAndIcon)
                } else {
                    Text(text)
                }
            }
            .font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
            .background(.quaternary, in: Capsule()).lineLimit(1)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Caută cântece cu „\(query)”", comment: "Search-by-chip tooltip"))
    }

    /// Plain text that doubles as a search chip (used for author/book in the title block).
    private func searchText(_ text: String, query: String, font: Font) -> some View {
        Button { libraryManager.songLibraryQuery = query } label: {
            Text(text).font(font).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Caută „\(query)”", comment: "Search tooltip"))
    }

    /// This song's presentation-history summary (nil if never presented).
    private func songHistory(_ song: Song) -> SongHistorySummary? {
        let key = HistoryStore.songKey(ccli: song.ccliNumber, title: song.title,
                                       source: song.collection?.sourceFormat ?? "")
        return historyStore.summary(forSongKey: key)
    }

    private func infoChip(_ text: String) -> some View {
        Text(text).font(.caption)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
            .lineLimit(1)
    }

    @ViewBuilder
    private func placeholder(icon: String = "music.note", text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 44)).foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Song Slides (auto-split + filmstrip)

struct SongSlide: Identifiable, Hashable {
    /// Derived from the slide's PLACE in the song, not freshly minted.
    ///
    /// This was `let id = UUID()`, so every call to `buildSongSlides` produced
    /// slides that `ForEach` read as entirely new rows — and the filmstrip built
    /// its slides in a computed property, i.e. on every render. The visible
    /// effect was every thumbnail being torn down and re-rendered whenever
    /// anything on the screen changed. A section may appear more than once in an
    /// arrangement, so the position is part of the identity, not just the key.
    var id: String { "\(sectionKey)#\(index)" }
    let sectionKey: String
    let label: String
    let type: String
    let text: String
    /// Rich lyric lines (text + chords) for this slide, chunked in lockstep with
    /// `text`. Drives the chord casetă; empty for fallback songs without chords.
    var lines: [SongLine] = []
    let index: Int
    let total: Int
}

/// Split pre-rendered sections into slides, auto-splitting any section that overflows
/// `maxLines`. The plain `lines` (display strings) and `richLines` (text + chords) are
/// chunked together so slide N's text and chords always correspond.
private func splitToSlides(_ sections: [(key: String, label: String, type: String, lines: [String], richLines: [SongLine])], maxLines: Int) -> [SongSlide] {
    var raw: [(key: String, label: String, type: String, text: String, rich: [SongLine])] = []
    for s in sections {
        // Keep the two arrays the same length so they chunk identically.
        let rich = s.richLines.count == s.lines.count ? s.richLines : []
        if maxLines > 0 && s.lines.count > maxLines {
            var start = 0
            while start < s.lines.count {
                let end = min(start + maxLines, s.lines.count)
                let chunk = Array(s.lines[start..<end])
                let richChunk = rich.isEmpty ? [] : Array(rich[start..<end])
                raw.append((s.key, s.label, s.type, chunk.joined(separator: "\n"), richChunk))
                start += maxLines
            }
        } else {
            raw.append((s.key, s.label, s.type, s.lines.joined(separator: "\n"), rich))
        }
    }
    let total = max(raw.count, 1)
    return raw.enumerated().map { idx, r in
        SongSlide(sectionKey: r.key, label: r.label, type: r.type, text: r.text, lines: r.rich, index: idx, total: total)
    }
}

/// Expand a version into projectable slides: arrangement order → sections → auto-split by `maxLines`.
/// When `bilingual`, each line is paired with its `language` translation (if present).
func buildSongSlides(version: SongVersion, maxLines: Int, bilingual: Bool, language: String?,
                     bracket: String = "none", countStyle: String = "none") -> [SongSlide] {
    // The version's own override wins over the global defaults.
    let (b, c) = resolveRepeat(versionStyle: version.repeatStyle, globalBracket: bracket, globalCount: countStyle)
    let arranged = version.arrangedSections
    // Section labels are written by whoever made the file, in that file's
    // language, so a Romanian service could project "Chorus". These are derived
    // from the section KIND in the app's language instead, and verses say where
    // they are in the song („2/4").
    let displayLabels = songSectionLabelsInAppLanguage
        ? SongSectionLabeling.labels(forTypes: arranged.map(\.type), keys: arranged.map(\.sectionKey),
                                     storedLabels: arranged.map(\.label))
        : arranged.map(\.label)
    let sections = zip(arranged, displayLabels).map { section, displayLabel -> (key: String, label: String, type: String, lines: [String], richLines: [SongLine]) in
        let source = section.lines
        var rendered = source.map { line -> String in
            if bilingual, let language, let t = line.translations[language], !t.isEmpty {
                return line.text + "\n" + t
            }
            return line.text
        }
        rendered = applyRepeatMarker(rendered, count: section.repeatCount, bracket: b, countStyle: c)
        // Rich lines carry the SAME repeat markers (positions shifted so chords stay
        // aligned). Counts match `rendered`, so the two chunk identically in splitToSlides.
        let rich = applyRepeatMarkerRich(source, count: section.repeatCount, bracket: b, countStyle: c)
        return (section.sectionKey, displayLabel, section.type, rendered, rich)
    }
    return splitToSlides(sections, maxLines: maxLines)
}

/// The bilingual pairing language for a version — the first translation any of
/// its lines carries. nil when bilingual is off or nothing is translated.
@MainActor
func songBilingualLanguage(bilingual: Bool, version: SongVersion?) -> String? {
    guard bilingual, let version else { return nil }
    for sec in version.sections {
        for line in sec.lines {
            if let lang = line.translations.keys.sorted().first { return lang }
        }
    }
    return nil
}

/// THE slides for a song, under the operator's current settings — built once.
///
/// There were two notions of "a slide" and they disagreed. `buildSongSlides`
/// splits a section at `song_maxLinesPerSlide`, and the filmstrip, ⌘K, the
/// schedule and the session runner all went through it. The presenter panel did
/// not: it stepped `Song.sortedVerses`, which is one row per whole SECTION,
/// never split. So with the setting at 6 lines a twelve-line verse was two
/// slides in the library and one twelve-line slide on the projector — the
/// setting silently did nothing exactly where it mattered.
///
/// Memoised because the panel reads it from `body`; a hit is a dictionary
/// lookup, and the stamp covers every input that can change the result.
@MainActor
enum SongSlideCache {
    private struct Stamp: Equatable {
        let song: UUID
        let version: UUID?
        /// A hash of everything the slides are built from. The stamp used to
        /// lean on `song.modifiedDate`, which moves only when the change log
        /// notices a change — reordering sections, changing a section's type
        /// or repeat count, or editing the arrangement left the filmstrip, the
        /// preview and the projector on the old slides.
        let content: Int
        let labelsInAppLanguage: Bool
        let maxLines: Int
        let bilingual: Bool
        let bracket: String
        let countStyle: String
    }

    private static var cache: [UUID: (stamp: Stamp, slides: [SongSlide])] = [:]
    /// Songs kept. A service touches a handful.
    private static let cap = 16

    static var maxLines: Int { UserDefaults.standard.object(forKey: "song_maxLinesPerSlide") as? Int ?? 6 }
    static var bilingual: Bool { UserDefaults.standard.bool(forKey: "song_bilingual") }
    static var repeatBracket: String { UserDefaults.standard.string(forKey: "song_repeatBracket") ?? "none" }
    static var repeatCount: String { UserDefaults.standard.string(forKey: "song_repeatCount") ?? "times" }

    static func slides(for song: Song, version: SongVersion?) -> [SongSlide] {
        let stamp = Stamp(song: song.id, version: version?.id,
                          content: contentHash(song: song, version: version),
                          labelsInAppLanguage: songSectionLabelsInAppLanguage,
                          maxLines: maxLines, bilingual: bilingual,
                          bracket: repeatBracket, countStyle: repeatCount)
        if let hit = cache[song.id], hit.stamp == stamp { return hit.slides }
        let built = buildSongSlides(
            song: song, version: version, maxLines: stamp.maxLines,
            bilingual: stamp.bilingual,
            language: songBilingualLanguage(bilingual: stamp.bilingual, version: version),
            bracket: stamp.bracket, countStyle: stamp.countStyle)
        if cache.count >= cap { cache.removeAll() }
        cache[song.id] = (stamp, built)
        return built
    }

    private static func contentHash(song: Song, version: SongVersion?) -> Int {
        var h = Hasher()
        if let version, !version.sections.isEmpty {
            h.combine(version.arrangementJSON)
            h.combine(version.repeatStyle)
            h.combine(version.language)
            for s in version.sortedSections {
                h.combine(s.id)
                h.combine(s.order)
                h.combine(s.sectionKey)
                h.combine(s.type)
                h.combine(s.label)
                h.combine(s.repeatCount)
                h.combine(s.linesJSON)
            }
        } else {
            for v in song.sortedVerses {
                h.combine(v.order)
                h.combine(v.verseType)
                h.combine(v.label)
                h.combine(v.text)
            }
        }
        return h.finalize()
    }
}

/// Whether section labels are shown in the APP's language rather than as the
/// source file wrote them (Settings ▸ Cântece).
///
/// Read straight from `UserDefaults` because the slide builders are free
/// functions called from services and session playback as well as from views,
/// where there is no `@AppStorage` to read.
@MainActor var songSectionLabelsInAppLanguage: Bool {
    UserDefaults.standard.object(forKey: "song_sectionLabelsInAppLanguage") as? Bool ?? true
}

/// Build slides for a song. Uses the rich version when present; otherwise falls back to the
/// flattened `SongVerse` cache (songs imported before the version model existed).
func buildSongSlides(song: Song, version: SongVersion?, maxLines: Int, bilingual: Bool, language: String?,
                     bracket: String = "none", countStyle: String = "none") -> [SongSlide] {
    if let version, !version.sections.isEmpty {
        return buildSongSlides(version: version, maxLines: maxLines, bilingual: bilingual, language: language, bracket: bracket, countStyle: countStyle)
    }
    let verses = song.sortedVerses
    let displayLabels = songSectionLabelsInAppLanguage
        ? SongSectionLabeling.labels(forTypes: verses.map(\.verseType))
        : verses.map(\.label)
    let sections = zip(verses, displayLabels).map { v, displayLabel -> (key: String, label: String, type: String, lines: [String], richLines: [SongLine]) in
        (v.label, displayLabel, v.verseType, v.text.components(separatedBy: "\n"), [])
    }
    return splitToSlides(sections, maxLines: maxLines)
}

/// Best-effort rich (chorded) lines for a slide that only carries plain text:
/// each text line is matched against the version's section lines to recover its
/// chords. Used by the live/schedule paths that work off the flattened verse cache.
/// Returns `[]` when the version has no chords at all (the chord casetá stays empty).
func richLines(forSlideText text: String, in version: SongVersion?) -> [SongLine] {
    guard let version else { return [] }
    let byText = SongChordIndex.map(for: version)
    guard !byText.isEmpty else { return [] }
    return text.components(separatedBy: "\n").map { raw in
        SongLine(text: raw, chords: byText[raw.trimmingCharacters(in: .whitespaces)] ?? [])
    }
}

/// Lyric line → its chords, for one version, built once.
///
/// `richLines` used to build this map inline: every section of the version
/// faulted, and every section's `linesJSON` decoded. `SongsPreviewPanel`
/// calls it from a computed property its `body` reads, so the whole song was
/// re-decoded on every render of the right-hand panel — including renders
/// caused by something else entirely.
///
/// Keyed by version id and stamped with the song's `modifiedDate`, so an edit
/// invalidates it and nothing else has to remember to.
@MainActor
enum SongChordIndex {
    private static var cache: [UUID: (stamp: Date, map: [String: [SongChord]])] = [:]
    /// Versions kept. Small: a service touches a handful of songs.
    private static let cap = 32

    static func map(for version: SongVersion) -> [String: [SongChord]] {
        let stamp = version.song?.modifiedDate ?? .distantPast
        if let hit = cache[version.id], hit.stamp == stamp { return hit.map }
        var byText: [String: [SongChord]] = [:]
        for sec in version.sections {
            for line in sec.lines where !line.chords.isEmpty {
                byText[line.text.trimmingCharacters(in: .whitespaces)] = line.chords
            }
        }
        if cache.count >= cap { cache.removeAll() }
        cache[version.id] = (stamp, byText)
        return byText
    }
}

struct SongSlideFilmstrip: View {
    let song: Song
    let version: SongVersion?

    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(\.modelContext) private var modelContext
    @State private var slideToDelete: SongSlide?

    /// THE slides, from the shared memoised builder — the same ones the
    /// presenter panel steps and the projector shows. Built once per
    /// song/version/setting change, not per render: `buildSongSlides` decodes
    /// `linesJSON` for every section, and this is read from `body`.
    private var slides: [SongSlide] { SongSlideCache.slides(for: song, version: version) }

    var body: some View {
        content
    }

    @ViewBuilder
    private var content: some View {
        if slides.isEmpty {
            ContentUnavailableView(
                String(localized: "Niciun slide", comment: "Empty"),
                systemImage: "rectangle.on.rectangle.slash",
                description: Text(String(localized: "Acest cântec nu are versuri.", comment: "Empty"))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    ForEach(slides) { slide in
                        SongSlideThumbnail(
                            slide: slide,
                            isSelected: libraryManager.songSlideLabel == slide.label
                                && libraryManager.songSlideText == slide.text,
                            onShow: { project(slide) },
                            onPreview: { select(slide) },
                            onEdit: {
                                libraryManager.songEditVersionID = version?.id
                                libraryManager.songEditSectionKey = slide.sectionKey
                                libraryManager.songToEdit = song
                            },
                            onDelete: { slideToDelete = slide }
                        )
                        // Double-tap projects; single-tap selects (updates the sidebar's rendered preview).
                        // Stacked `.onTapGesture(count:)` makes AppKit wait out the
                        // double-click interval before delivering the single tap,
                        // so selecting a slide felt dead (AGENTS.md).
                        .gesture(TapGesture(count: 2).onEnded { project(slide) })
                        .simultaneousGesture(TapGesture().onEnded { select(slide) })
                        .contextMenu {
                            Button {
                                project(slide)
                            } label: {
                                Label(String(localized: "Proiectează", comment: "Menu"), systemImage: "play.fill")
                            }
                            Button {
                                select(slide)
                            } label: {
                                Label(String(localized: "Previzualizează", comment: "Menu"), systemImage: "eye")
                            }
                            Divider()
                            Button {
                                libraryManager.songEditVersionID = version?.id
                                libraryManager.songEditSectionKey = slide.sectionKey
                                libraryManager.songToEdit = song
                            } label: {
                                Label(String(localized: "Editează cântecul…", comment: "Menu"), systemImage: "pencil")
                            }
                            Divider()
                            Button(role: .destructive) {
                                slideToDelete = slide
                            } label: {
                                Label(String(localized: "Șterge", comment: "Menu"), systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(12)
            }
            .confirmationDialog(
                String(localized: "Ștergi această secțiune?", comment: "Delete slide confirm"),
                isPresented: Binding(get: { slideToDelete != nil }, set: { if !$0 { slideToDelete = nil } }),
                presenting: slideToDelete
            ) { slide in
                Button(String(localized: "Șterge «\(slide.label)»", comment: "Delete confirm button"), role: .destructive) {
                    deleteSection(for: slide)
                }
                .keyboardShortcut(.defaultAction)
                Button(String(localized: "Anulează", comment: "Cancel"), role: .cancel) { slideToDelete = nil }
            } message: { slide in
                Text(String(localized: "Slide-ul face parte din secțiunea «\(slide.label)», care va fi ștearsă din cântec.", comment: "Delete slide message"))
            }
        }
    }

    /// Delete the SECTION a slide belongs to (a slide is an auto-split piece of a
    /// section, so there's nothing smaller to remove). Rebuilds the verse cache.
    private func deleteSection(for slide: SongSlide) {
        defer { slideToDelete = nil }
        guard let version, let section = version.sections.first(where: { $0.sectionKey == slide.sectionKey }) else { return }
        let key = section.sectionKey
        version.sections.removeAll { $0.id == section.id }
        modelContext.delete(section)
        for (i, s) in version.sortedSections.enumerated() { s.order = i }
        if !version.sections.contains(where: { $0.sectionKey == key }) {
            version.arrangement = SongArrangementEditing.removing(key, from: version.arrangement)
        }
        // REBUILD the flattened cache. This used to delete every SongVerse and
        // stop there, so the song lost its cached lyrics — and its search text
        // and the index never heard about the delete.
        song.rebuildFlattenedCache(in: modelContext)
        song.modifiedDate = .now
        if libraryManager.songSlideText == slide.text { libraryManager.selectSongSlide(text: "", label: "", index: 0, count: 0) }
        try? modelContext.save()
        Notification.Name.postSongChange([song.id])
        presentationManager.refreshLiveSong(song)
    }

    private func select(_ slide: SongSlide) {
        libraryManager.selectSongSlide(text: slide.text, label: slide.label, index: slide.index, count: slide.total)
    }

    private func project(_ slide: SongSlide) {
        select(slide)
        presentationManager.showSongVerse(
            text: slide.text, title: song.title, verseLabel: slide.label,
            slideIndex: slide.index, slideCount: slide.total,
            song: song, version: version, sectionType: slide.type, lines: slide.lines
        )
    }
}

struct SongSlideThumbnail: View {
    let slide: SongSlide
    let isSelected: Bool
    var onShow: () -> Void = {}
    var onPreview: () -> Void = {}
    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                SongThemeSlideView(text: slide.text.isEmpty ? slide.label : slide.text, fontSize: 9)
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                // Quick actions: show on screen + preview + edit + delete
                HStack(spacing: 6) {
                    Button(action: onShow) { Image(systemName: "play.fill") }
                        .help(String(localized: "Arată pe ecran", comment: "Tooltip"))
                    Button(action: onPreview) {
                        Text(String(localized: "PREVIEW", comment: "Preview card badge")).font(.system(size: 8, weight: .heavy))
                    }
                    .help(String(localized: "Previzualizează", comment: "Tooltip"))
                    Button(action: onEdit) { Image(systemName: "pencil") }
                        .help(String(localized: "Editează", comment: "Tooltip"))
                    Button(action: onDelete) { Image(systemName: "trash") }
                        .help(String(localized: "Șterge slide-ul", comment: "Tooltip"))
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .padding(5)
                .background(.black.opacity(0.45), in: Capsule())
                .padding(5)
            }

            HStack(spacing: 4) {
                // The section KIND, in the editor's own colour. The label alone
                // was all this showed, and a label is free text — so changing a
                // section's type to Refren left the filmstrip reading
                // "Strofa 2", which is what "the change isn't reflected" meant.
                if !slide.type.isEmpty {
                    Circle()
                        .fill(songTypeColor(slide.type))
                        .frame(width: 6, height: 6)
                        .help(songTypeLabel(slide.type))
                }
                Text(slide.label).font(.caption2.weight(.medium)).lineLimit(1)
                Spacer()
                Text("\(slide.index + 1)/\(slide.total)")
                    .font(.system(size: 9)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4).padding(.vertical, 3)
        }
        .background(
            isSelected ? appHighlight.opacity(0.18) : Color.secondary.opacity(0.06),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? appHighlight : .clear, lineWidth: 2)
        )
        .contentShape(Rectangle())
    }
}

// MARK: - Song Editor (visual editing of all stored content)

/// A theme-rendered slide: the song profile's background (image > color > global) with the
/// theme text color — so previews/thumbnails look like the real output, not a plain box.
struct SongThemeSlideView: View {
    let text: String
    var fontSize: CGFloat = 13
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let bg = pm.backgroundConfig(for: "song")
        ZStack {
            if bg.enabled, bg.useImage, let img = pm.contentBackgroundImages["song"] {
                Image(nsImage: img).resizable().scaledToFill()
            } else if bg.enabled, bg.showColor {
                (Color(hex: bg.colorHex) ?? .black)
            } else {
                pm.backgroundColor
            }
            Text(text)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(Color(hex: pm.textColorHex) ?? .white)
                .multilineTextAlignment(.center)
                .lineLimit(8)
                .padding(8)
                .shadow(color: .black.opacity(0.45), radius: 1, y: 0.5)
        }
        .clipped()
    }
}

// ChordPro round-trip so the editor can show/edit inline [G] chords without losing them.
func songLinesToChordPro(_ lines: [SongLine]) -> String {
    lines.map { line in
        let chords = line.chords.sorted { $0.pos < $1.pos }
        var out = ""
        var ci = 0
        for (i, ch) in line.text.enumerated() {
            while ci < chords.count && chords[ci].pos <= i { out += "[\(chords[ci].sym)]"; ci += 1 }
            out.append(ch)
        }
        while ci < chords.count { out += "[\(chords[ci].sym)]"; ci += 1 }
        return out
    }.joined(separator: "\n")
}

func songChordProToLines(_ text: String) -> [SongLine] {
    text.components(separatedBy: "\n").map { raw in
        var t = ""
        var chords: [SongChord] = []
        var i = raw.startIndex
        while i < raw.endIndex {
            if raw[i] == "[", let close = raw[i...].firstIndex(of: "]") {
                let sym = String(raw[raw.index(after: i)..<close])
                if !sym.isEmpty { chords.append(SongChord(sym: sym, pos: t.count)) }
                i = raw.index(after: close)
                continue
            }
            t.append(raw[i])
            i = raw.index(after: i)
        }
        return SongLine(text: t, chords: chords)
    }
}

/// Apply the theme's repeat-marker style to a repeated section's lines (count > 1).
/// Opening/closing bracket glyphs for a repeat-bracket style ("" when none).
func repeatBracketGlyphs(_ bracket: String) -> (open: String, close: String) {
    switch bracket {
    case "slash": return ("/: ", " :/")
    case "bar":   return ("‖: ", " :‖")
    case "pipe":  return ("|: ", " :|")
    default:      return ("", "")
    }
}

/// The inline repeat-count suffix for a count style ("" when none/≤1).
func repeatCountSuffix(_ countStyle: String, count: Int) -> String {
    guard count > 1 else { return "" }
    switch countStyle {
    case "times":  return " (×\(count))"
    case "bister": return " " + (count == 2 ? "bis" : (count == 3 ? "ter" : "×\(count)"))
    default:       return ""
    }
}

/// Decorate display lines with a repeat BRACKET (wraps first/last line) and/or a
/// repeat COUNT (appended inline to the last line) — the two combine, e.g.
/// "‖: … :‖ (×2)". Line count is unchanged, so text + rich chunk identically.
func applyRepeatMarker(_ lines: [String], count: Int, bracket: String, countStyle: String) -> [String] {
    guard count > 1, !lines.isEmpty else { return lines }
    let (open, close) = repeatBracketGlyphs(bracket)
    let suffix = repeatCountSuffix(countStyle, count: count)
    guard !open.isEmpty || !suffix.isEmpty else { return lines }
    var out = lines
    out[0] = open + out[0]
    out[out.count - 1] = out[out.count - 1] + close + suffix
    return out
}

/// Repeat markers on rich (chorded) lines — mirrors `applyRepeatMarker`, shifting
/// the first line's chord positions by the opening bracket so chords stay aligned.
func applyRepeatMarkerRich(_ lines: [SongLine], count: Int, bracket: String, countStyle: String) -> [SongLine] {
    guard count > 1, !lines.isEmpty else { return lines }
    let (open, close) = repeatBracketGlyphs(bracket)
    let suffix = repeatCountSuffix(countStyle, count: count)
    guard !open.isEmpty || !suffix.isEmpty else { return lines }
    var out = lines
    let first = out[0]
    out[0] = SongLine(text: open + first.text,
                      chords: first.chords.map { SongChord(sym: $0.sym, pos: $0.pos + open.count) },
                      translations: first.translations)
    let li = out.count - 1
    let last = out[li]
    out[li] = SongLine(text: last.text + close + suffix, chords: last.chords, translations: last.translations)
    return out
}

/// Resolve the effective repeat bracket + count for a version, honoring its single
/// legacy `repeatStyle` override: slash/bar/pipe overrides the bracket; times/bister
/// overrides the count; "none" disables both; "" inherits the globals.
func resolveRepeat(versionStyle: String, globalBracket: String, globalCount: String) -> (bracket: String, count: String) {
    switch versionStyle {
    case "slash", "bar", "pipe": return (versionStyle, globalCount)
    case "times", "bister":      return (globalBracket, versionStyle)
    case "none":                 return ("none", "none")
    default:                     return (globalBracket, globalCount)
    }
}

/// Song editors pause autosave on the shared main context while open, so
/// Cancel can undo exactly. Counted: with an editor open in two windows, the
/// second one to close restored the "off" it had captured from the first, and
/// autosave stayed off for the rest of the session.
@MainActor enum EditorAutosavePause {
    private static var depth = 0
    private static var saved = true

    static func begin(_ context: ModelContext) {
        if depth == 0 { saved = context.autosaveEnabled }
        depth += 1
        context.autosaveEnabled = false
    }

    static func end(_ context: ModelContext) {
        depth = max(depth - 1, 0)
        if depth == 0 { context.autosaveEnabled = saved }
    }
}

/// The songbook of a version: a button that opens a searchable list.
///
/// This was a menu `Picker` over every songbook in the library. A menu is
/// built whole — one item per book — and rebuilt on each layout pass of the
/// sheet. A library made from scraped albums holds a book per album: with
/// 27 702 songs loaded, opening the editor took 47 s, clicking into a verse
/// 13 s and saving 23 s, all of it inside `AppKitMenuCore`. The list here is
/// built when the popover opens and only for the rows in view.
struct SongbookChooser: View {
    @Binding var selection: String
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 4) {
                Text(selection.isEmpty ? String(localized: "Fără carte", comment: "Option") : selection)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .frame(minWidth: 90, maxWidth: 150, alignment: .leading)
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            SongbookList(selection: $selection, isOpen: $isOpen)
        }
    }
}

/// The popover's content. The books are read HERE, so the editor pays for
/// them when the list is opened and not on every redraw.
private struct SongbookList: View {
    @Binding var selection: String
    @Binding var isOpen: Bool
    @Environment(\.modelContext) private var modelContext
    @State private var names: [String] = []
    @State private var filter = ""

    private var shown: [String] {
        let needle = searchFold(filter.trimmingCharacters(in: .whitespaces))
        return needle.isEmpty ? names : names.filter { searchFold($0).contains(needle) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField(String(localized: "Caută…", comment: "Search field"), text: $filter)
                .textFieldStyle(.roundedBorder)
                .padding(8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    row("", label: String(localized: "Fără carte", comment: "Option"))
                    ForEach(shown, id: \.self) { name in DeferredRow { row(name, label: name) } }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(width: 320, height: 360)
        .task {
            // Names only, distinct, in name order.
            var d = FetchDescriptor<Songbook>(sortBy: [SortDescriptor(\.name)])
            d.propertiesToFetch = [\.name]
            var seen = Set<String>()
            var found = ((try? modelContext.fetch(d)) ?? []).compactMap { book in
                let name = book.name
                return !name.isEmpty && seen.insert(name).inserted ? name : nil
            }
            // A version can carry a book name the table has no row for (the
            // importers write the name on every version and a row only for
            // the original one). Without its own row it could not be picked
            // again once another book had been chosen.
            if !selection.isEmpty,
               !found.contains(where: { $0.caseInsensitiveCompare(selection) == .orderedSame }) {
                found.insert(selection, at: 0)
            }
            names = found
        }
    }

    private func row(_ name: String, label: String) -> some View {
        Button {
            selection = name
            isOpen = false
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(name == selection ? 1 : 0)
                Text(label).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SongEditorSheet: View {
    @Environment(PresentationManager.self) private var presentationManager
    @Bindable var song: Song
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryManager.self) private var libraryManager
    @State private var selectedVersionID: UUID?
    @State private var focusedSectionID: UUID?
    @State private var newBookName = ""
    /// GOAT snapshot captured when the editor opens — used to revert on Cancel and to
    /// diff for the change log on Gata.
    @State private var openSnapshot: String = ""
    @State private var showChangeLog = false
    /// Captured on appear from `LibraryManager.songEditIsNew`. Cancel DELETES a
    /// song that only exists because the editor was opened — reverting it to its
    /// empty snapshot would leave an untitled row in the library instead.
    @State private var isNew = false
    /// `song.title` when the editor opened — tells a canonical-title edit apart
    /// from an edit of the original version's display title.
    @State private var openTitle = ""
    /// The original version's display title when the sheet opened.
    @State private var openDisplayTitle = ""
    /// Something else saved the main context while this sheet was open, so a
    /// plain rollback would no longer land on the opening state.
    @State private var savedElsewhere = false
    @State private var isSavingHere = false
    /// Shown instead of closing when „Gata" could not save.
    @State private var saveError: String?
    /// „Gata" saved or „Renunță" reverted. A sheet closed any other way (its
    /// song deleted elsewhere) must not leave half-made edits for autosave.
    @State private var finished = false
    @AppStorage("song_repeatBracket") private var globalRepeatBracket = "none"
    @AppStorage("song_repeatCount") private var globalRepeatCount = "times"

    private var currentVersion: SongVersion? {
        if let id = selectedVersionID, let v = song.versions.first(where: { $0.id == id }) { return v }
        return song.activeVersion
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            versionTabBar
            Divider()
            HSplitView {
                metadataPane
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 400)
                versionPane
                    .frame(minWidth: 440)
            }
        }
        .frame(minWidth: 900, idealWidth: 1020, minHeight: 660, idealHeight: 800)
        .onAppear {
            isNew = libraryManager.songEditIsNew
            libraryManager.songEditIsNew = false
            // Edits go straight into the live model. With autosave paused for
            // the life of the sheet, „Renunță" is an exact rollback to what was
            // stored when it opened: nothing half-typed reaches the store, and
            // nothing has to be torn down and rebuilt to undo it. Saving first
            // makes that baseline the current state of everything else.
            try? modelContext.save()
            EditorAutosavePause.begin(modelContext)
            openTitle = song.title
            ensureVersion()
            openDisplayTitle = song.activeVersion?.displayTitle ?? ""
            if openSnapshot.isEmpty { openSnapshot = (try? ExportService.exportSongToTopPresenterJSON(song)) ?? "" }
        }
        .onDisappear {
            if !finished, modelContext.hasChanges { undoEdits() }
            EditorAutosavePause.end(modelContext)
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { note in
            guard !isSavingHere, (note.object as? ModelContext) === modelContext else { return }
            savedElsewhere = true
        }
        .alert(String(localized: "Cântecul nu a putut fi salvat", comment: "Alert title"),
               isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
            Button(String(localized: "OK", comment: "Alert button"), role: .cancel) { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    /// The ★ original — `song.activeVersion`, which honours `originalVersionID`.
    /// The editor used `sortedVersions.first` while the rest of the app used
    /// the ★ version, so metadata edits went to one version and the lyrics came
    /// from another, and the real original could be deleted from its own tab.
    private var isOriginalVersion: Bool {
        currentVersion?.id == song.activeVersion?.id
    }

    // MARK: Version tabs (top)
    private var versionTabBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(song.sortedVersions.enumerated()), id: \.element.id) { idx, v in
                        let selected = currentVersion?.id == v.id
                        let isOriginal = v.id == song.activeVersion?.id
                        let title = isOriginal
                            ? String(localized: "Original", comment: "Version")
                            : (v.name.isEmpty ? "Versiunea \(idx + 1)" : v.name)
                        Button {
                            selectedVersionID = v.id
                            focusedSectionID = nil
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isOriginal ? "star.fill" : "doc.on.doc").font(.system(size: 9))
                                Text(title).font(.caption.weight(.medium)).lineLimit(1)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(selected ? appHighlight : Color.secondary.opacity(0.15), in: Capsule())
                            .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !isOriginal {
                                Button(role: .destructive) { deleteVersion(v) } label: {
                                    Label(String(localized: "Șterge versiunea", comment: "Menu"), systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            Button { addVersion() } label: {
                Label(String(localized: "Versiune", comment: "Button"), systemImage: "plus").font(.caption)
            }
            .buttonStyle(.bordered)
            .help(String(localized: "Adaugă o versiune (copie a originalului)", comment: "Tooltip"))
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.title2)
                .foregroundStyle(appAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Editor cântec", comment: "Editor title")).font(.headline)
                Text(song.title.isEmpty ? String(localized: "Fără titlu", comment: "Placeholder") : song.title)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if !song.editLog.isEmpty {
                Button { showChangeLog = true } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Istoric modificări", comment: "Tooltip"))
                .popover(isPresented: $showChangeLog, arrowEdge: .bottom) {
                    changeLogView.frame(width: 320, height: 260)
                }
            }
            Button {
                song.verified.toggle()
                song.modifiedDate = .now
            } label: {
                Label(song.verified ? String(localized: "Verificat", comment: "Verified button")
                                    : String(localized: "Verifică", comment: "Verify button"),
                      systemImage: song.verified ? "checkmark.seal.fill" : "checkmark.seal")
            }
            .buttonStyle(.bordered)
            .tint(song.verified ? .green : .secondary)
            .help(String(localized: "Marchează cântecul ca verificat", comment: "Verify tooltip"))

            Button(String(localized: "Renunță", comment: "Cancel button")) { revert(); dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(String(localized: "Gata", comment: "Button")) { if save() { dismiss() } }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    /// The song's coarse change log, newest first.
    private var changeLogView: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "Istoric modificări", comment: "Change log title"))
                .font(.headline).padding(12)
            Divider()
            if song.editLog.isEmpty {
                Text(String(localized: "Nicio modificare înregistrată.", comment: "Empty change log"))
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(song.editLog.sorted { $0.date > $1.date }, id: \.self) { entry in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.summary).font(.callout)
                        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: Metadata pane (left) — per-version metadata + shared song identity
    private var metadataPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                versionMetadataGroup
                songIdentityGroup
            }
            .padding(16)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder private var versionMetadataGroup: some View {
        if let v = currentVersion {
            let editable = isOriginalVersion || v.overridesMetadata
            let src = editable ? v : (song.activeVersion ?? v)   // inherited values shown read-only
            VStack(alignment: .leading, spacing: 8) {
                if !isOriginalVersion {
                    // The name the version picker shows. Nothing could edit
                    // it, so a version stayed „Versiunea 3" for good.
                    TextField(String(localized: "Version name", comment: "Field"),
                              text: Binding(get: { v.name }, set: { v.name = $0 }))
                        .textFieldStyle(.roundedBorder).controlSize(.small)
                    Toggle(isOn: Binding(
                        get: { v.overridesMetadata },
                        set: { on in
                            if on && !v.overridesMetadata { seedOverrides(into: v) }   // pre-fill from original
                            v.overridesMetadata = on
                        }
                    )) {
                        Text(String(localized: "Date proprii pentru versiune", comment: "Toggle")).font(.caption.bold())
                    }
                    .toggleStyle(.switch).controlSize(.small)
                    if !v.overridesMetadata {
                        Text(String(localized: "Moștenește datele din „Original”. Activează pentru a edita.", comment: "Hint"))
                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                    }
                }
                editorGroup(String(localized: "Date versiune", comment: "Group"), icon: "rectangle.stack") {
                    versionField(String(localized: "Titlu afișat", comment: "Field"), src: src, keyPath: \.displayTitle, editable: editable)
                    versionField(String(localized: "Autor", comment: "Field"), src: src, keyPath: \.author, editable: editable)
                    HStack {
                        versionField(String(localized: "Versuri de", comment: "Field"), src: src, keyPath: \.authorWords, editable: editable)
                        versionField(String(localized: "Muzica de", comment: "Field"), src: src, keyPath: \.authorMusic, editable: editable)
                    }
                    versionField(String(localized: "Traducere de", comment: "Field"), src: src, keyPath: \.authorTranslation, editable: editable)
                    HStack {
                        versionField(String(localized: "Limbă", comment: "Field"), src: src, keyPath: \.language, editable: editable, width: 64)
                        versionField(String(localized: "Ton", comment: "Field"), src: src, keyPath: \.key, editable: editable, width: 64)
                        versionField(String(localized: "Tempo", comment: "Field"), src: src, keyPath: \.tempo, editable: editable, width: 64)
                    }
                    versionSongbookField(src: src, editable: editable)
                    HStack {
                        versionField(String(localized: "Stil", comment: "Field"), src: src, keyPath: \.style, editable: editable)
                        versionField(String(localized: "Nr. carte", comment: "Field"), src: src, keyPath: \.songbookNumber, editable: editable, width: 80)
                    }
                    HStack {
                        versionField(String(localized: "Copyright", comment: "Field"), src: src, keyPath: \.copyright, editable: editable)
                        versionField(String(localized: "CCLI", comment: "Field"), src: src, keyPath: \.ccliNumber, editable: editable, width: 90)
                    }
                    versionListField(String(localized: "Teme", comment: "Field"), get: { src.themes }, set: { src.themes = $0 }, editable: editable)
                    if editable {
                        HStack {
                            Stepper("Capo \(src.capo)", value: Binding(get: { src.capo }, set: { src.capo = $0 }), in: 0...11)
                                .font(.caption).fixedSize()
                            Spacer()
                            versionRepeatPicker(src)
                        }
                    } else {
                        HStack {
                            Text("Capo \(src.capo)").font(.callout)
                            Spacer()
                            Text(String(localized: "Repetare: \(repeatStyleLabel(src.repeatStyle))", comment: "Info"))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    versionNotesField(src: src, editable: editable)
                }
            }
        }
    }

    @ViewBuilder private var songIdentityGroup: some View {
        editorGroup(String(localized: "Identitate cântec", comment: "Group"), icon: "music.note") {
            field(String(localized: "Titlu canonic (pentru bibliotecă)", comment: "Field"), text: $song.title)
            field(String(localized: "Alte titluri (toate versiunile)", comment: "Field"),
                  text: listBinding(get: { song.titles }, set: { song.titles = $0 }),
                  hint: String(localized: "separate prin virgulă", comment: "Hint"))
            Text(String(localized: "Restul câmpurilor se editează per versiune, mai sus.", comment: "Hint"))
                .font(.system(size: 10)).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private func versionSongbookField(src: SongVersion, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "Carte de cântări", comment: "Field")).font(.caption2).foregroundStyle(.secondary)
            if editable {
                HStack(spacing: 6) {
                    SongbookChooser(selection: Binding(get: { src.songbookName }, set: { src.songbookName = $0 }))
                    TextField(String(localized: "Carte nouă…", comment: "Field"), text: $newBookName)
                        .textFieldStyle(.roundedBorder)
                    Button(String(localized: "Adaugă", comment: "Button")) { addBook(to: src) }
                        .disabled(newBookName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } else {
                Text(src.songbookName.isEmpty ? "—" : src.songbookName)
                    .font(.callout).foregroundStyle(src.songbookName.isEmpty ? .tertiary : .primary)
            }
        }
    }

    /// The book with this name, whatever its letter case. Read when a book is
    /// added or the song is saved, never while drawing: a `@Query` over every
    /// songbook was re-read on each redraw of the sheet.
    private func songbook(named name: String) -> Songbook? {
        // The exact name first: one row, instead of every book on each save.
        var exact = FetchDescriptor<Songbook>(predicate: #Predicate { $0.name == name })
        exact.fetchLimit = 1
        if let hit = (try? modelContext.fetch(exact))?.first { return hit }
        let books = (try? modelContext.fetch(FetchDescriptor<Songbook>())) ?? []
        return books.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    private func addBook(to src: SongVersion) {
        let name = newBookName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if songbook(named: name) == nil {
            modelContext.insert(Songbook(name: name))   // add to the shared list of books
        }
        src.songbookName = name
        newBookName = ""
    }

    @ViewBuilder
    private func versionListField(_ label: String, get: @escaping () -> [String], set: @escaping ([String]) -> Void, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            if editable {
                TextField(String(localized: "separate prin virgulă", comment: "Hint"),
                          text: Binding(get: { get().joined(separator: ", ") },
                                        set: { set($0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }) }))
                    .textFieldStyle(.roundedBorder)
            } else {
                let joined = get().joined(separator: ", ")
                Text(joined.isEmpty ? "—" : joined)
                    .font(.callout).foregroundStyle(joined.isEmpty ? .tertiary : .primary)
            }
        }
    }

    @ViewBuilder
    private func versionNotesField(src: SongVersion, editable: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "Note", comment: "Field")).font(.caption2).foregroundStyle(.secondary)
            if editable {
                TextEditor(text: Binding(get: { src.notes }, set: { src.notes = $0 }))
                    .font(.body).frame(minHeight: 44)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            } else {
                Text(src.notes.isEmpty ? "—" : src.notes)
                    .font(.callout).foregroundStyle(src.notes.isEmpty ? .tertiary : .primary)
            }
        }
    }

    /// Seed a version's override fields from the original (so toggling "own data" starts from
    /// the inherited values rather than blanks).
    private func seedOverrides(into v: SongVersion) {
        guard let orig = song.activeVersion, orig.id != v.id else { return }
        if v.displayTitle.isEmpty { v.displayTitle = orig.displayTitle.isEmpty ? song.title : orig.displayTitle }
        if v.author.isEmpty { v.author = orig.author.isEmpty ? song.author : orig.author }
        if v.language.isEmpty { v.language = orig.language }
        if v.key.isEmpty { v.key = orig.key }
        if v.tempo.isEmpty { v.tempo = orig.tempo }
        if v.copyright.isEmpty { v.copyright = orig.copyright }
        if v.ccliNumber.isEmpty { v.ccliNumber = orig.ccliNumber }
        if v.capo == 0 { v.capo = orig.capo }
        if v.repeatStyle.isEmpty { v.repeatStyle = orig.repeatStyle }
        if v.authorWords.isEmpty { v.authorWords = orig.authorWords }
        if v.authorMusic.isEmpty { v.authorMusic = orig.authorMusic }
        if v.authorTranslation.isEmpty { v.authorTranslation = orig.authorTranslation }
        if v.style.isEmpty { v.style = orig.style }
        if v.songbookNumber.isEmpty { v.songbookNumber = orig.songbookNumber }
        if v.songbookName.isEmpty { v.songbookName = orig.songbookName }
        if v.themes.isEmpty { v.themes = orig.themes }
        if v.notes.isEmpty { v.notes = orig.notes }
    }

    /// Existing/imported songs store metadata on the Song. Copy it onto the original version
    /// (where empty) so the per-version editor and inheritance have a real source.
    private func hydrateOriginalFromSong() {
        guard let orig = song.activeVersion else { return }
        if orig.displayTitle.isEmpty { orig.displayTitle = song.title }
        if orig.author.isEmpty { orig.author = song.author }
        if orig.authorWords.isEmpty { orig.authorWords = song.authorWords }
        if orig.authorMusic.isEmpty { orig.authorMusic = song.authorMusic }
        if orig.authorTranslation.isEmpty { orig.authorTranslation = song.authorTranslation }
        if orig.language.isEmpty { orig.language = song.language }
        if orig.key.isEmpty { orig.key = song.key }
        if orig.tempo.isEmpty { orig.tempo = song.tempo }
        if orig.copyright.isEmpty { orig.copyright = song.copyright }
        if orig.ccliNumber.isEmpty { orig.ccliNumber = song.ccliNumber }
        if orig.style.isEmpty { orig.style = song.style }
        if orig.songbookNumber.isEmpty { orig.songbookNumber = song.songbookNumber }
        if orig.songbookName.isEmpty { orig.songbookName = song.songbook?.name ?? "" }
        if orig.themes.isEmpty { orig.themes = song.themes }
        if orig.notes.isEmpty { orig.notes = song.notes }
    }

    /// Mirror the original version's metadata back onto the Song so the library browser
    /// and search stay accurate.
    private func mirrorOriginalToSong() {
        guard let orig = song.activeVersion else { return }
        // The original's display title is hydrated FROM the canonical title on
        // open, so copying it back unconditionally put the old title back over
        // whatever was typed into „Titlu canonic". The field that changed wins:
        // an edited canonical title carries a display title that was only ever
        // its copy along with it; otherwise a display-title edit names the song.
        //
        // A display title that was DIFFERENT from the canonical one at open
        // („… (Live)") is its own field: it used to be copied over the library
        // title on any save that had not touched the canonical field.
        if song.title != openTitle {
            if orig.displayTitle == openTitle { orig.displayTitle = song.title }
        } else if orig.displayTitle != openDisplayTitle, openDisplayTitle == openTitle,
                  !orig.displayTitle.isEmpty {
            song.title = orig.displayTitle
        }
        song.author = orig.author
        song.authorWords = orig.authorWords
        song.authorMusic = orig.authorMusic
        song.authorTranslation = orig.authorTranslation
        song.language = orig.language
        song.key = orig.key
        song.tempo = orig.tempo
        song.copyright = orig.copyright
        song.ccliNumber = orig.ccliNumber
        song.style = orig.style
        song.songbookNumber = orig.songbookNumber
        if !orig.songbookName.isEmpty {
            song.songbook = songbook(named: orig.songbookName)
                ?? { let b = Songbook(name: orig.songbookName); modelContext.insert(b); return b }()
        } else {
            // „Fără carte" has to be able to REMOVE a songbook. It was ignored,
            // so the song kept its old book however often it was cleared.
            song.songbook = nil
        }
        song.themes = orig.themes
        song.notes = orig.notes
    }

    @ViewBuilder
    private func versionField(_ label: String, src: SongVersion, keyPath: ReferenceWritableKeyPath<SongVersion, String>, editable: Bool, width: CGFloat? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            if editable {
                TextField("", text: Binding(get: { src[keyPath: keyPath] }, set: { src[keyPath: keyPath] = $0 }))
                    .textFieldStyle(.roundedBorder).frame(width: width)
            } else {
                Text(src[keyPath: keyPath].isEmpty ? "—" : src[keyPath: keyPath])
                    .font(.callout)
                    .foregroundStyle(src[keyPath: keyPath].isEmpty ? .tertiary : .primary)
                    .frame(width: width, alignment: .leading)
            }
        }
    }

    private func repeatStyleLabel(_ style: String) -> String {
        switch style {
        case "slash": return "/: :/"
        case "bar": return "‖: :‖"
        case "pipe": return "|: :|"
        case "times": return "(×N)"
        case "bister": return "bis/ter"
        case "none": return String(localized: "Fără", comment: "Repeat style")
        default: return String(localized: "Implicit", comment: "Repeat style")
        }
    }

    // MARK: Version pane (right)
    private var versionPane: some View {
        VStack(spacing: 0) {
            if let version = currentVersion, let section = focusedSection(in: version) {
                let (b, c) = resolveRepeat(versionStyle: version.repeatStyle, globalBracket: globalRepeatBracket, globalCount: globalRepeatCount)
                let previewLines = applyRepeatMarker(section.lines.map { $0.text }, count: section.repeatCount, bracket: b, countStyle: c)
                let previewText = previewLines.joined(separator: "\n")
                SongThemeSlideView(text: previewText.isEmpty ? section.label : previewText, fontSize: 16)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .padding(12)
                Divider()
            }

            if let version = currentVersion {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(version.sortedSections) { section in
                            SectionEditorCard(
                                section: section,
                                isFocused: focusedSectionID == section.id,
                                onFocus: { focusedSectionID = section.id },
                                onMoveUp: { move(section, by: -1, in: version) },
                                onMoveDown: { move(section, by: 1, in: version) },
                                onDelete: { deleteSection(section, in: version) },
                                onDuplicate: { duplicateSection(section, in: version) },
                                onDrop: { draggedID in reorder(draggedID: draggedID, before: section, in: version) }
                            )
                        }
                        addSectionMenu(version)
                    }
                    .padding(12)
                }
            } else {
                ContentUnavailableView(String(localized: "Nicio versiune", comment: "Empty"), systemImage: "music.note")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func addSectionMenu(_ version: SongVersion) -> some View {
        Menu {
            ForEach(songSectionTypes, id: \.self) { type in
                Button(songTypeLabel(type)) { addSection(type, to: version) }
            }
        } label: {
            Label(String(localized: "Adaugă strofă", comment: "Button"), systemImage: "plus.rectangle.on.rectangle")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(appAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        }
        .menuStyle(.borderlessButton)
    }

    // MARK: small builders
    @ViewBuilder
    private func editorGroup<C: View>(_ title: String, icon: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.bold()).foregroundStyle(.secondary)
            content()
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
    }

    private func field(_ label: String, text: Binding<String>, hint: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            TextField(hint, text: text).textFieldStyle(.roundedBorder)
        }
    }

    private func versionRepeatPicker(_ version: SongVersion) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(String(localized: "Repetare", comment: "Field")).font(.system(size: 9)).foregroundStyle(.secondary)
            Picker("", selection: Binding(get: { version.repeatStyle }, set: { version.repeatStyle = $0 })) {
                Text(String(localized: "Implicit", comment: "Option")).tag("")
                Text(String(localized: "Fără", comment: "Option")).tag("none")
                Text("/: :/").tag("slash")
                Text("‖: :‖").tag("bar")
                Text("|: :|").tag("pipe")
                Text("(×N)").tag("times")
                Text("bis/ter").tag("bister")
            }
            .labelsHidden().controlSize(.small).fixedSize()
        }
    }

    private func focusedSection(in version: SongVersion) -> SongSection? {
        if let id = focusedSectionID, let s = version.sections.first(where: { $0.id == id }) { return s }
        return version.sortedSections.first
    }

    private func addSection(_ type: String, to version: SongVersion) {
        let n = version.sections.count
        let key = SongArrangementEditing.uniqueKey("\(type.prefix(1))\(n + 1)",
                                                   taken: Set(version.sections.map(\.sectionKey)))
        let s = SongSection(sectionKey: key, type: type,
                            label: "\(songTypeLabel(type)) \(n + 1)", order: n, lines: [SongLine(text: "")])
        s.version = version
        // A version with an arrangement plays THAT, not its sections in order,
        // so a section missing from it never reached a slide.
        version.arrangement = SongArrangementEditing.appending(key, to: version.arrangement)
        focusedSectionID = s.id
    }

    /// Delete a strofă: remove it from the version's relationship (so the card
    /// list refreshes immediately), renumber the remaining sections (no order
    /// gaps), and delete the model. Committed at „Gata"; „Renunță" still reverts
    /// via the GOAT snapshot.
    private func deleteSection(_ section: SongSection, in version: SongVersion) {
        if focusedSectionID == section.id { focusedSectionID = nil }
        let key = section.sectionKey
        version.sections.removeAll { $0.id == section.id }
        modelContext.delete(section)
        for (i, s) in version.sortedSections.enumerated() { s.order = i }
        // Another section still answering to the same key keeps its plays.
        if !version.sections.contains(where: { $0.sectionKey == key }) {
            version.arrangement = SongArrangementEditing.removing(key, from: version.arrangement)
        }
    }

    private func duplicateSection(_ section: SongSection, in version: SongVersion) {
        // Make room right after the original, then insert the copy there.
        for s in version.sortedSections where s.order > section.order {
            s.order += 1
        }
        let key = SongArrangementEditing.uniqueKey("\(section.sectionKey)2",
                                                   taken: Set(version.sections.map(\.sectionKey)))
        let copy = SongSection(
            sectionKey: key, type: section.type, label: section.label,
            order: section.order + 1, repeatCount: section.repeatCount, lines: section.lines
        )
        copy.version = version
        version.arrangement = SongArrangementEditing.inserting(key, after: section.sectionKey,
                                                               in: version.arrangement)
        focusedSectionID = copy.id
    }

    private func move(_ section: SongSection, by delta: Int, in version: SongVersion) {
        let sorted = version.sortedSections
        guard let i = sorted.firstIndex(where: { $0.id == section.id }) else { return }
        let j = i + delta
        guard j >= 0, j < sorted.count else { return }
        let before = sorted.map(\.sectionKey)
        let tmp = sorted[i].order
        sorted[i].order = sorted[j].order
        sorted[j].order = tmp
        version.arrangement = SongArrangementEditing.reordered(
            version.arrangement, from: before, to: version.sortedSections.map(\.sectionKey))
    }

    /// Drag-reorder: move the dragged section to sit just before `target`, then renumber.
    private func reorder(draggedID: String, before target: SongSection, in version: SongVersion) {
        guard let dragged = version.sections.first(where: { $0.id.uuidString == draggedID }),
              dragged.id != target.id else { return }
        var ordered = version.sortedSections
        let before = ordered.map(\.sectionKey)
        ordered.removeAll { $0.id == dragged.id }
        guard let ti = ordered.firstIndex(where: { $0.id == target.id }) else { return }
        ordered.insert(dragged, at: ti)
        for (i, s) in ordered.enumerated() { s.order = i }
        version.arrangement = SongArrangementEditing.reordered(
            version.arrangement, from: before, to: ordered.map(\.sectionKey))
    }

    private func listBinding(get: @escaping () -> [String], set: @escaping ([String]) -> Void) -> Binding<String> {
        Binding(
            get: { get().joined(separator: ", ") },
            set: { set($0.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }) }
        )
    }

    /// Older songs (imported before versions existed) get a version synthesized from the
    /// flattened cache the first time they're edited — an on-demand backfill.
    private func ensureVersion() {
        if song.versions.isEmpty {
            let v = SongVersion(name: "Original", order: 0)
            v.song = song
            for (i, verse) in song.sortedVerses.enumerated() {
                let s = SongSection(
                    sectionKey: verse.label.isEmpty ? "s\(i)" : verse.label,
                    type: verse.verseType, label: verse.label, order: i,
                    lines: verse.text.components(separatedBy: "\n").map { SongLine(text: $0) }
                )
                s.version = v
            }
            modelContext.insert(v)
            selectedVersionID = v.id
        } else {
            // Open the version the slide came from (if any), else the original/active one.
            selectedVersionID = libraryManager.songEditVersionID ?? song.activeVersion?.id
        }
        hydrateOriginalFromSong()
        libraryManager.songEditVersionID = nil
        // Focus the section the user clicked "edit" on (from a slide), else the first.
        if let key = libraryManager.songEditSectionKey,
           let match = currentVersion?.sections.first(where: { $0.sectionKey == key }) {
            focusedSectionID = match.id
            libraryManager.songEditSectionKey = nil
        } else {
            focusedSectionID = currentVersion?.sortedSections.first?.id
        }
    }

    /// New versions start as a copy of the current one (key/tempo/arrangement + all sections).
    private func addVersion() {
        // A name no other version has: after deleting „Versiunea 2" the next
        // one was a second „Versiunea 3".
        let taken = Set(song.versions.map(\.name))
        var number = song.versions.count + 1
        while taken.contains("Versiunea \(number)") { number += 1 }
        let v = SongVersion(name: "Versiunea \(number)", order: (song.versions.map(\.order).max() ?? -1) + 1)
        v.song = song
        if let source = song.activeVersion {
            v.key = source.key
            v.capo = source.capo
            v.tempo = source.tempo
            v.timeSignature = source.timeSignature
            v.language = source.language
            v.arrangement = source.arrangement
            for sec in source.sortedSections {
                let copy = SongSection(sectionKey: sec.sectionKey, type: sec.type, label: sec.label, order: sec.order, lines: sec.lines)
                copy.repeatCount = sec.repeatCount      // a chorus marked ×2 stays ×2 in the copy
                copy.version = v
            }
        } else {
            let s = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: [SongLine(text: "")])
            s.version = v
        }
        modelContext.insert(v)
        selectedVersionID = v.id
        focusedSectionID = v.sortedSections.first?.id
    }

    private func deleteVersion(_ v: SongVersion) {
        // Never the original — the tab hides the command, and this holds the line.
        guard v.id != song.activeVersion?.id else { return }
        let fallback = song.activeVersion?.id ?? song.sortedVersions.first { $0.id != v.id }?.id
        // Out of the relationship FIRST: a deleted model stays in `song.versions`
        // until the save, and the save flattens from what is in there.
        song.versions.removeAll { $0.id == v.id }
        if song.originalVersionID == v.id.uuidString { song.originalVersionID = "" }
        if libraryManager.selectedSongVersion?.id == v.id {
            libraryManager.selectedSongVersion = song.activeVersion
        }
        modelContext.delete(v)
        for (i, version) in song.sortedVersions.enumerated() { version.order = i }
        selectedVersionID = fallback
    }

    /// „Gata": mirror the original's metadata, rebuild the flattened cache,
    /// log the change, and SAVE — reporting a failure instead of closing as if
    /// it had worked. Returns whether the song is stored.
    @discardableResult
    private func save() -> Bool {
        mirrorOriginalToSong()
        song.rebuildFlattenedCache(in: modelContext)
        // `recordEditLog` moves `openSnapshot` to the edited song. When the
        // save then fails the sheet stays open, and Renunță restores from
        // that snapshot: it wrote the edits it was meant to discard. The
        // baseline goes back to what it was until the save has gone through.
        let baseline = openSnapshot
        recordEditLog()
        isSavingHere = true
        defer { isSavingHere = false }
        do {
            try modelContext.save()
        } catch {
            openSnapshot = baseline
            saveError = error.localizedDescription
            return false
        }
        finished = true
        resyncSelection(keeping: libraryManager.selectedSongVersion?.id)
        // The browser renders SearchIndex projections, so an edit that never
        // announces itself shows the pre-edit title until something else
        // happens to rebuild the index. Named, so ONE entry is re-projected
        // rather than the whole library.
        Notification.Name.postSongChange([song.id])
        presentationManager.refreshLiveSong(song)
        return true
    }

    /// Diff the open snapshot against the current song and append summaries to
    /// the change log (edit-log only — no restore).
    ///
    /// `modifiedDate` moves on ANY stored difference, not only on the ones the
    /// summary has words for: reordering sections, a section's type or repeat
    /// count, capo or the arrangement used to leave it untouched, and the
    /// "Recente" sort and everything keyed on the date never saw the edit.
    private func recordEditLog() {
        let current = (try? ExportService.exportSongToTopPresenterJSON(song)) ?? ""
        guard current != openSnapshot else { return }
        let now = Date.now
        if let old = TopPresenterSongImporter.result(fromJSON: openSnapshot),
           let new = TopPresenterSongImporter.result(fromJSON: current) {
            let summaries = ImportService.summarizeChanges(old: old, new: new)
            if !summaries.isEmpty {
                var log = song.editLog
                log.append(contentsOf: summaries.map { SongEditEntry(date: now, summary: $0) })
                song.editLog = log
            }
        }
        song.modifiedDate = now
        // Re-baseline so a second Gata without edits doesn't double-log.
        openSnapshot = (try? ExportService.exportSongToTopPresenterJSON(song)) ?? openSnapshot
    }

    /// „Renunță": put the song back exactly as it was stored when the sheet
    /// opened.
    ///
    /// Autosave is paused while the sheet is open, so that is a rollback of the
    /// main context — every edit, every added or deleted version and section,
    /// gone, with every identity intact. The old way rebuilt the song from a
    /// snapshot: every version and section deleted and re-created, ids reused
    /// on unsaved replacements, and the selection left pointing at deleted
    /// objects. That path remains only for when something else saved the
    /// context mid-edit, which a rollback can no longer undo.
    private func revert() {
        finished = true
        if isNew {
            discardNewSong()
            return
        }
        let selectedVersion = libraryManager.selectedSongVersion?.id
        undoEdits()
        resyncSelection(keeping: selectedVersion)
        Notification.Name.postSongChange([song.id])
    }

    /// Back to the song as it was when the sheet opened. A rollback is exact,
    /// but it is a rollback of the SHARED main context: it is used only while
    /// every unsaved change there is this song's, or it would also discard
    /// what another window has not saved yet (custom-slide text typed with
    /// autosave paused). Otherwise the song is rebuilt from the snapshot taken
    /// at open, and saved with the rest.
    private func undoEdits() {
        if !savedElsewhere, onlyThisSongIsUnsaved {
            modelContext.rollback()
        } else if let result = TopPresenterSongImporter.result(fromJSON: openSnapshot) {
            ImportService.applyResult(result, to: song, modelContext: modelContext,
                                      preservesTimestamps: true, preservingVersionIDs: true)
            try? modelContext.save()
        }
    }

    private var onlyThisSongIsUnsaved: Bool {
        let pending = modelContext.insertedModelsArray + modelContext.changedModelsArray
            + modelContext.deletedModelsArray
        let id = song.id
        return pending.allSatisfy { model in
            switch model {
            case let s as Song: return s.id == id
            // Detached before deletion by the editor, so no parent = this song's.
            case let v as SongVersion: return v.song == nil || v.song?.id == id
            case let s as SongSection: return s.version == nil || s.version?.song == nil || s.version?.song?.id == id
            case let v as SongVerse: return v.song == nil || v.song?.id == id
            // Touched through the song's own relationships (a new songbook, a
            // collection's inverse array).
            case is Songbook, is SongCollection: return true
            default: return false
            }
        }
    }

    /// Point the library's selection back at live objects of this song: the
    /// version it had (by id), else the original; the preview text re-derives.
    private func resyncSelection(keeping versionID: UUID?) {
        guard libraryManager.selectedSong?.id == song.id else { return }
        libraryManager.selectedSongVersion = song.versions.first { $0.id == versionID } ?? song.activeVersion
        libraryManager.songSlideText = ""
    }

    /// Throw away a song that was created to be edited and never kept.
    ///
    /// The selection is dropped BEFORE the delete: `LibraryManager` would
    /// otherwise be holding a reference to a row that no longer exists.
    private func discardNewSong() {
        let id = song.id
        libraryManager.selectedSong = nil
        libraryManager.selectedSongVersion = nil
        libraryManager.songToEdit = nil
        modelContext.delete(song)
        try? modelContext.save()
        Notification.Name.postSongChange([id])
    }
}

struct SectionEditorCard: View {
    @Bindable var section: SongSection
    var isFocused: Bool
    var onFocus: () -> Void
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void
    var onDelete: () -> Void
    var onDuplicate: () -> Void = {}
    var onDrop: (String) -> Void = { _ in }

    @State private var chordsOverride: Bool? = nil
    @FocusState private var editorFocused: Bool
    private var sectionHasChords: Bool { section.lines.contains { !$0.chords.isEmpty } }
    private var showChords: Bool { chordsOverride ?? sectionHasChords }

    private var lyricsBinding: Binding<String> {
        if showChords {
            return Binding(
                get: { songLinesToChordPro(section.lines) },
                set: { section.lines = SongLineEditing.merging(songChordProToLines($0), into: section.lines,
                                                               keepChords: false) }
            )
        }
        return Binding(
            get: { section.plainText },
            // With the chords hidden they are not in the text, so they are
            // carried over along with the translations.
            set: {
                section.lines = SongLineEditing.merging(
                    $0.components(separatedBy: "\n").map { SongLine(text: $0) },
                    into: section.lines, keepChords: true)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                // Drag handle (reorder)
                Image(systemName: "line.3.horizontal")
                    .font(.caption).foregroundStyle(.tertiary)
                    .draggable(section.id.uuidString)
                    .help(String(localized: "Trage pentru reordonare", comment: "Tooltip"))

                // Colored type badge + picker
                Menu {
                    ForEach(songSectionTypes, id: \.self) { type in
                        Button(songTypeLabel(type)) { section.type = type }
                    }
                } label: {
                    Text(songTypeLabel(section.type))
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(songTypeColor(section.type).opacity(0.2), in: Capsule())
                        .foregroundStyle(songTypeColor(section.type))
                }
                .menuStyle(.borderlessButton).fixedSize()

                TextField(String(localized: "Etichetă", comment: "Field"), text: $section.label)
                    .textFieldStyle(.plain).font(.callout.weight(.medium))

                Spacer()

                Stepper("×\(section.repeatCount)", value: $section.repeatCount, in: 1...8)
                    .controlSize(.mini).fixedSize()
                    .help(String(localized: "De câte ori se cântă", comment: "Tooltip"))

                Button { chordsOverride = !showChords } label: {
                    Image(systemName: "music.note")
                        .foregroundStyle(showChords ? appAccent : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(String(localized: "Acorduri inline [G]", comment: "Tooltip"))

                Button(action: onMoveUp) { Image(systemName: "chevron.up") }.buttonStyle(.borderless)
                Button(action: onMoveDown) { Image(systemName: "chevron.down") }.buttonStyle(.borderless)
                Button(action: onDuplicate) { Image(systemName: "plus.square.on.square") }
                    .buttonStyle(.borderless)
                    .help(String(localized: "Duplică strofa", comment: "Tooltip"))
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }.buttonStyle(.borderless)
            }

            TextEditor(text: lyricsBinding)
                .font(showChords ? .system(.body, design: .monospaced) : .body)
                .frame(minHeight: 76)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                // Editing/clicking into a section drives the editor preview to it.
                .focused($editorFocused)
                .onChange(of: editorFocused) { _, focused in if focused { onFocus() } }

            if showChords {
                Text(String(localized: "Scrie acordurile între paranteze: [G]Mare ești [D]Tu", comment: "Hint"))
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .background(
            isFocused ? songTypeColor(section.type).opacity(0.08) : Color.secondary.opacity(0.05),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isFocused ? songTypeColor(section.type) : .clear, lineWidth: 1.5)
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(songTypeColor(section.type))
                .frame(width: 3)
                .padding(.vertical, 10)
        }
        .contentShape(Rectangle())
        .onTapGesture { onFocus() }
        .dropDestination(for: String.self) { items, _ in
            if let id = items.first { onDrop(id) }
            return true
        }
    }
}
