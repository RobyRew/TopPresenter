//
//  SongListPanel.swift
//  TopPresenter
//
//  The song library: search, filters, list and grid.
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SongListPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PinStore.self) private var pinStore
    @Environment(SearchIndex.self) private var index
    @Environment(SongPriorityStore.self) private var priority
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]
    @State private var collectionToDelete: SongCollection?

    /// Lives on LibraryManager so detail-panel chips can set it to search.
    private var query: String { libraryManager.songLibraryQuery }
    private var queryBinding: Binding<String> {
        Binding(get: { libraryManager.songLibraryQuery }, set: { libraryManager.songLibraryQuery = $0 })
    }
    @AppStorage("songsViewMode") private var viewMode = LibraryViewMode.list

    @State private var sortKey: SongSortKey = .title
    @State private var languageFilter = ""        // "" = all
    /// nil = all. On the library manager: the window's title names it.
    private var collectionFilter: UUID? {
        get { libraryManager.songCollectionFilter }
        nonmutating set { libraryManager.songCollectionFilter = newValue }
    }
    @State private var onlyWithMedia = false
    @State private var onlyVerified = false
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
        let trait: SongTrait?
        let generation: Int
        let pinned: Set<UUID>
        let priority: SongPriorityRules
    }

    private var inputs: ListInputs {
        ListInputs(query: query, sortKey: sortKey, language: languageFilter,
                   collection: collectionFilter, onlyWithMedia: onlyWithMedia,
                   onlyVerified: onlyVerified, trait: libraryManager.songTrait, generation: index.songsGeneration,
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
        let trait: SongTrait?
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
            onlyVerified: onlyVerified, trait: libraryManager.songTrait, pinned: pinStore.pinnedSongIDs,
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
                              onlyWithMedia: input.onlyWithMedia, onlyVerified: input.onlyVerified, trait: input.trait,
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
            } else if viewMode == .grid {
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
            perform: { SongActions.delete($0, context: modelContext) }
        )
        // Always asked, with the count: every song in it goes too.
        .confirmDestructive(
            String(localized: "Șterge colecția?", comment: "Alert title"),
            item: $collectionToDelete, isAlwaysAsked: true,
            message: {
                String(localized: "„\($0.name)” și cele \(index.collectionCounts[$0.id] ?? 0) cântece ale ei dispar definitiv. Mută-le întâi în altă colecție dacă vrei să le păstrezi.",
                       comment: "Delete collection message")
            },
            perform: {
                if collectionFilter == $0.id { collectionFilter = nil }
                libraryTasks.deleteSongCollections([$0])
            }
        )
    }

    private var toolbar: some View {
        LibraryHeader(query: queryBinding,
                      placeholder: String(localized: "Caută cântece…", comment: "Search"),
                      viewMode: $viewMode,
                      count: String(localized: "\(matchCount) cântece", comment: "Count")) {
            if let trait = libraryManager.songTrait {
                LibraryChip(label: trait.label, icon: "xmark", isActive: true) { libraryManager.songTrait = nil }
                    .help(String(localized: "Renunță la filtru", comment: "Tooltip"))
            }
            SongCollectionsMenu(collections: collections, shown: Binding(get: { collectionFilter }, set: { collectionFilter = $0 })) {
                collectionToDelete = $0
            }
            LibraryFilterMenu(label: sortKey.label, icon: "arrow.up.arrow.down") {
                Picker(String(localized: "Ordonează după", comment: "Sort menu"), selection: $sortKey) {
                    ForEach(SongSortKey.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
                }
                .pickerStyle(.inline)
            }
            LibraryFilterMenu(label: String(localized: "Filtre", comment: "Filter menu"), icon: "line.3.horizontal.decrease",
                              isActive: onlyVerified || onlyWithMedia || !languageFilter.isEmpty) {
                if !availableLanguages.isEmpty {
                    Picker(String(localized: "Limbă", comment: "Language"), selection: $languageFilter) {
                        Text(String(localized: "Toate", comment: "All")).tag("")
                        ForEach(availableLanguages, id: \.self) { Text($0.uppercased()).tag($0) }
                    }
                }
                Toggle(String(localized: "Doar cu media", comment: "Filter"), isOn: $onlyWithMedia)
                Toggle(String(localized: "Doar verificate", comment: "Filter — verified only"), isOn: $onlyVerified)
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
                if let song = modelContext.model(Song.self, id: song) { libraryManager.selectSong(song) }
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
                    AnyView(SongRow(entry: entry).contextMenu { SongMenu(entry: entry) { songToDelete = $0 } })
                }
            })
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
            libraryManager.songTrait = nil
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
        SongTile(entry: entry, isSelected: libraryManager.selectedSong?.id == entry.id)
            .onTapGesture {
                locallySelected = entry.id
                if let song = modelContext.model(Song.self, id: entry.id) { libraryManager.selectSong(song) }
            }
            .contextMenu { SongMenu(entry: entry) { songToDelete = $0 } }
    }
}
