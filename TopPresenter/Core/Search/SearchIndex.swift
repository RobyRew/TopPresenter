//
//  SearchIndex.swift
//  TopPresenter
//
//  The search index as the views see it: the current entries of every kind,
//  replaced whole when the library changes. The work happens in `SongCatalog`
//  (songs, on disk) and `SearchIndexBuilder` (everything else).
//

import Foundation
import Observation
import OSLog
import SwiftData

// MARK: - MainActor façade (what views read)

// Spelled out although the target's default isolation already says it: a
// release build with testability enabled rejected the `isolated deinit` below
// ("containing class is not isolated to an actor") when the tests imported
// the module.
@MainActor
@Observable
final class SearchIndex {
    private(set) var songs: [SongIndexEntry] = []
    private(set) var songTokens: any TokenLookup = TokenIndex.empty
    private(set) var availableLanguages: [String] = []
    /// Collection id → song count, from the projection — no relationship faults.
    private(set) var collectionCounts: [UUID: Int] = [:]
    private(set) var media: [MediaIndexEntry] = []
    private(set) var sessions: [SessionIndexEntry] = []
    private(set) var books: [BookIndexEntry] = []
    private(set) var verses: [VerseIndexEntry] = []
    private(set) var verseTokens: TokenIndex = .empty
    private(set) var activeVerseModuleID: UUID?
    /// The module `verses`, `books` and `verseTokens` belong to. It lags
    /// `activeVerseModuleID` while a switch decodes or walks the new module, and
    /// readers check it: the palette used to serve the previous translation's
    /// verses labelled with the new one.
    private(set) var publishedVerseModuleID: UUID?
    private(set) var isBuilding = false
    /// The part of the library whose lyrics are in the index, while a first
    /// build or a large import is being read; nil otherwise.
    private(set) var songProgress: Double?
    private(set) var isIndexingVerses = false
    /// songKey → distinct presentation sessions — palette popularity ranking.
    private(set) var presentCounts: [String: Int] = [:]
    /// Bumps on every publish of anything — the ⌘K palette's invalidation key.
    private(set) var generation = 0
    /// Bumps only when the SONG side changes (entries, tokens, orderings,
    /// popularity). Song-sized caches key on this, not on `generation`: the
    /// two used to be one counter, so every Bible switch threw away the song
    /// ranks and the Songs list re-swept 40 000 entries on its next render.
    private(set) var songsGeneration = 0

    /// Published together with `songs`, never separately — see `SongIndexState`.
    @ObservationIgnored private var songOrders: [SongSortKey: [Int32]] = [:]
    @ObservationIgnored private var builder: SearchIndexBuilder?
    /// The song index on disk; nil for a library in memory.
    @ObservationIgnored private var catalog: SongCatalog?
    /// Kept so the verse walk can be handed a context of its own, off any actor.
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private weak var historyStore: HistoryStore?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var pending = PendingIndexChanges()
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    /// The ONE task that applies pending changes. While it runs, new changes
    /// queue in `pending` and the same loop picks them up — two rebuilds can
    /// never overlap, so an older payload can never be published over a newer one.
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var verseTask: Task<Void, Never>?
    /// A module asked for before `configure`; see `indexVerses`.
    @ObservationIgnored private var verseModuleWantedBeforeConfigure: UUID?
    /// The detached verse walk itself. Held so it can be cancelled: cancelling
    /// `verseTask` alone never reached it.
    @ObservationIgnored private var verseWork: Task<VerseBuildOutcome, Never>?
    @ObservationIgnored private var spotlightTask: Task<Void, Never>?
    /// In-memory LRU of built verse indexes (newest first).
    @ObservationIgnored private var versePayloadLRU: [VerseIndexCache] = []
    /// Five translations: going back to one that had dropped out cost 1.4–2 s
    /// of disk decode on a large library; each payload is ~15 MB.
    private static let versePayloadLRUCap = 5
    @ObservationIgnored private var rankCache: (generation: Int, rules: SongPriorityRules, table: [Int32])?

    // MARK: Lifecycle

    /// Idempotent — call once from the app root.
    func configure(container: ModelContainer, history: HistoryStore? = nil) {
        guard builder == nil else { return }
        builder = SearchIndexBuilder(modelContainer: container)
        catalog = SongCatalog(container: container)
        self.container = container
        historyStore = history
        if let wanted = verseModuleWantedBeforeConfigure {
            verseModuleWantedBeforeConfigure = nil
            indexVerses(moduleID: wanted)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .libraryDidChange, object: nil, queue: .main
        ) { [weak self] note in
            let kinds = note.userInfo?[Notification.Name.changedKindsKey] as? [String]
            let ids = note.userInfo?[Notification.Name.changedSongIDsKey] as? [UUID]
            MainActor.assumeIsolated {
                // A named song edit is small: catch up quickly so the row the
                // operator just changed does not show its old title for a second.
                let named = ids.map { !$0.isEmpty } ?? false
                self?.scheduleRebuild(after: named ? .milliseconds(150) : .seconds(1),
                                      changed: kinds.map(Set.init), songIDs: ids.map(Set.init))
            }
        }
        scheduleRebuild(after: .zero)
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// Above this many named songs a full rebuild is cheaper than N single
    /// fetches — and a batch that size is an import, not an edit.
    private static let incrementalCap = 64

    /// Record a change and (re)start the debounce. `changed` nil = everything.
    func scheduleRebuild(after delay: Duration = .seconds(1), changed: Set<String>? = nil,
                         songIDs: Set<UUID>? = nil) {
        pending.record(kinds: changed, songIDs: songIDs)
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
            }
            self?.startLoop()
        }
    }

    /// Rebuild everything now and return when the index has caught up.
    func rebuildNow() async {
        pending.record(kinds: nil, songIDs: nil)
        debounceTask?.cancel()
        startLoop()
        await loopTask?.value
    }

    /// Apply whatever is pending NOW and return when it is applied — without
    /// widening it to a full rebuild the way `rebuildNow` does. For tests.
    func flushPendingChanges() async {
        debounceTask?.cancel()
        startLoop()
        await loopTask?.value
    }

    private func startLoop() {
        guard loopTask == nil else { return }   // the running loop takes what was just recorded
        loopTask = Task { [weak self] in await self?.runLoop() }
    }

    private func runLoop() async {
        while !pending.isEmpty {
            let batch = pending
            pending = PendingIndexChanges()
            await apply(batch)
        }
        // No suspension between the emptiness check and this line, so a change
        // recorded in between cannot be stranded without a loop to run it.
        loopTask = nil
    }

    private func apply(_ batch: PendingIndexChanges) async {
        guard let builder else { return }
        isBuilding = true
        defer { isBuilding = false }
        let rules = SongPriorityStore.shared.rules

        var spotlightSongs: SpotlightSongs = .nothing
        if batch.touchesSongs {
            spotlightSongs = await applySongs(batch.songIDs, rules: rules, builder: builder)
        }
        if batch.touchesMedia || batch.touchesSessions {
            let extra = await builder.buildMediaAndSessions()
            media = extra.media
            sessions = extra.sessions
            generation += 1
        }
        // On every apply, not only a song one: presenting a song posts nothing,
        // so with this limited to song changes the counts (and the ranking by
        // popularity) stayed those of the last song edit or of launch through
        // a whole service. It returns at once when nothing changed.
        await refreshPresentCounts()
        if batch.touchesBibles {
            revalidateVerseCaches()
        }
        // Spotlight mirrors the projections, and only what changed: it keeps
        // its items between launches, so the library is pushed whole once.
        switch spotlightSongs {
        case .nothing: break
        case .some(let changed, let removed): pushSpotlightSongChanges(changed, removed: removed)
        case .all: pushSpotlight(songs: songs, sessions: nil)
        }
        if batch.touchesSessions { pushSpotlight(songs: nil, sessions: sessions) }
    }

    private enum SpotlightSongs {
        case nothing, all
        case some([SongIndexEntry], removed: [UUID])
    }

    private func applySongs(_ named: Set<UUID>?, rules: SongPriorityRules,
                            builder: SearchIndexBuilder) async -> SpotlightSongs {
        if let catalog {
            do {
                // Launch: the list as it was when the app was last open.
                if songs.isEmpty, let known = try await catalog.load() {
                    await publish(known, rules: rules)
                }
                defer { songProgress = nil }
                let update = try await catalog.sync(
                    progress: { part in Task { @MainActor [weak self] in self?.songProgress = part } },
                    titles: { state in await self.publish(state, rules: rules) })
                guard let update else { return .nothing }
                await publish(update.state, rules: rules)
                guard let changed = update.changed else { return .all }
                return .some(update.state.entries.filter { changed.contains($0.id) }, removed: update.removed)
            } catch {
                // The catalogue cannot be used (its folder is not writable, the
                // store's tables are not the known ones): read the library
                // through the model objects, as for one in memory.
                Self.log.error("song catalogue unavailable: \(String(describing: error), privacy: .public)")
                self.catalog = nil
            }
        }
        if let ids = named, !ids.isEmpty, ids.count <= Self.incrementalCap, !songs.isEmpty {
            let fresh = await builder.buildSongs(ids: ids)
            // Captured AFTER the await, from what is published now. Only this
            // loop publishes songs, so nothing can change it before the result
            // comes back.
            let current = SongIndexState(entries: songs, tokens: songTokens, orders: songOrders,
                                         languages: availableLanguages, collectionCounts: collectionCounts)
            let next = await Task.detached(priority: .userInitiated) { current.applying(fresh: fresh, requested: ids) }.value
            await publish(next, rules: rules)
            return .some(Array(fresh.values), removed: ids.filter { fresh[$0] == nil })
        }
        await publish(await builder.buildSongState(), rules: rules)
        return .all
    }

    private static let log = Logger(subsystem: "com.robyrew.TopPresenter", category: "search")

    /// Everything the song side shows, with the priority of every song worked
    /// out off the main thread, changed in ONE synchronous step.
    private func publish(_ state: SongIndexState, rules: SongPriorityRules) async {
        let ranks = await Task.detached(priority: .userInitiated) {
            state.entries.map { SongPriorityRules.pack(rules.rank($0)) }
        }.value
        songs = state.entries
        songTokens = state.tokens
        songOrders = state.orders
        availableLanguages = state.languages
        collectionCounts = state.collectionCounts
        songsGeneration += 1
        generation += 1
        rankCache = (songsGeneration, rules, ranks)
    }

    private func refreshPresentCounts() async {
        guard let historyStore else { return }
        let counts = await historyStore.songPresentCounts()
        guard counts != presentCounts else { return }
        presentCounts = counts
        songsGeneration += 1
        generation += 1
        // Ranks do not depend on popularity; carry the table across.
        if let c = rankCache { rankCache = (songsGeneration, c.rules, c.table) }
    }

    private func pushSpotlight(songs: [SongIndexEntry]?, sessions: [SessionIndexEntry]?) {
        let previous = spotlightTask
        // Cancelled only by a push that replaces BOTH domains, which leaves
        // nothing the cancelled one would have added. A sessions-only push
        // (a song added to the running order) used to cancel a full song push
        // between batches: the song domain had been emptied first, so
        // Spotlight kept only the batches sent before the cancel until the
        // next launch.
        if songs != nil, sessions != nil { previous?.cancel() }
        // Each push waits for the one before it: two interleaved pushes could
        // delete the domain under each other and leave deleted songs behind.
        spotlightTask = Task.detached(priority: .utility) {
            await previous?.value
            guard !Task.isCancelled else { return }
            await SpotlightIndexer.reindex(songs: songs, sessions: sessions)
        }
    }

    /// The songs one incremental apply rebuilt or removed. The push in flight
    /// is NOT cancelled: a full push stopped between batches leaves the domain
    /// half-filled, so this small one queues behind it.
    private func pushSpotlightSongChanges(_ changed: [SongIndexEntry], removed: [UUID]) {
        guard !changed.isEmpty || !removed.isEmpty else { return }
        let previous = spotlightTask
        spotlightTask = Task.detached(priority: .utility) {
            await previous?.value
            guard !Task.isCancelled else { return }
            await SpotlightIndexer.update(songs: changed, removing: removed)
        }
    }

    /// The books of a translation, while the index holds that one.
    func books(of module: UUID) -> [BookIndexEntry] { module == publishedVerseModuleID ? books : [] }

    /// O(1) capture for the palette's detached query.
    /// `verseModule`: the translation the caller shows. When the published
    /// verses belong to another module (a switch still decoding), the snapshot
    /// carries none, rather than another translation's text.
    func snapshot(verseModule wanted: UUID?, language: String = "") -> PaletteSnapshot {
        let rules = SongPriorityStore.shared.rules
        let current = wanted != nil && wanted == publishedVerseModuleID
        return PaletteSnapshot(songs: songs, songTokens: songTokens,
                               verses: current ? verses : [], verseTokens: current ? verseTokens : .empty,
                               media: media, sessions: sessions, books: current ? books : [], language: language,
                               presentCounts: presentCounts,
                               priority: rules, ranks: rankTable(for: rules))
    }

    /// Every song's priority rank under `rules`, packed, parallel to `songs`.
    /// Built off-main with each publish for the current rules, and by
    /// `prepareRanks` after the operator changed the rules.
    func rankTable(for rules: SongPriorityRules) -> [Int32] {
        if let c = rankCache, c.generation == songsGeneration, c.table.count == songs.count,
           c.rules.ranksLike(rules) { return c.table }
        let table = songs.map { SongPriorityRules.pack(rules.rank($0)) }
        rankCache = (songsGeneration, rules, table)
        return table
    }

    /// Before `rankTable` is asked: it would work out 53,700 ranks where it
    /// stands, on the main thread.
    func prepareRanks() async {
        let rules = SongPriorityStore.shared.rules, songs = songs, generation = songsGeneration
        if let c = rankCache, c.generation == generation, c.table.count == songs.count, c.rules.ranksLike(rules) { return }
        let table = await Task.detached(priority: .userInitiated) { songs.map { SongPriorityRules.pack(rules.rank($0)) } }.value
        if generation == songsGeneration { rankCache = (generation, rules, table) }
    }

    /// The library browser's ordering for a sort key. Built with the index,
    /// off the main actor, and published together with `songs`.
    func sortedOrder(for key: SongSortKey) -> [Int32] {
        if let order = songOrders[key], order.count == songs.count { return order }
        let order = SongOrdering.order(for: key, songs: songs)
        songOrders[key] = order
        return order
    }

    // MARK: Verses

    /// What a verse walk produced.
    nonisolated enum VerseBuildOutcome: Sendable {
        case built(VerseIndexCache)
        /// The module no longer exists.
        case missing
        case cancelled
    }

    /// Point the verse index at a translation: in-memory LRU (instant) → disk
    /// cache whose stamp still matches the module → ONE walk, saved to disk.
    ///
    /// At most one walk runs at a time: a newer request cancels the older walk,
    /// which stops at its next book. A walk that finishes is saved even when the
    /// operator has moved on, so it is never paid for twice.
    func indexVerses(moduleID: UUID, force: Bool = false) {
        // Asked before `configure` handed over the store: the window's first
        // render does that. It used to mark the module active and then return
        // for want of a container, and every later request for the same
        // module was skipped as "already active" — the open Bible had no
        // verses in ⌘K (no reference, no text match) until another Bible was
        // selected. The request is kept and made when the store arrives.
        guard container != nil else {
            verseModuleWantedBeforeConfigure = moduleID
            return
        }
        // "Already active" only while it is published or on its way: a walk
        // that was cancelled leaves the module active with nothing to show.
        let settled = publishedVerseModuleID == moduleID || isIndexingVerses
        guard force || moduleID != activeVerseModuleID || !settled else { return }
        activeVerseModuleID = moduleID
        verseTask?.cancel()
        verseWork?.cancel()

        if force {
            versePayloadLRU.removeAll { $0.moduleID == moduleID }
            VerseIndexCache.delete(moduleID: moduleID)
        }
        if let hit = versePayloadLRU.first(where: { $0.moduleID == moduleID }) {
            publishVerses(hit)
            return
        }
        guard let container else { return }

        isIndexingVerses = true
        let work = Task.detached(priority: .userInitiated) { () -> VerseBuildOutcome in
            let context = ModelContext(container)
            context.autosaveEnabled = false
            guard let stamp = VerseIndexCache.stamp(moduleID: moduleID, in: context) else { return .missing }
            if let cached = VerseIndexCache.load(moduleID: moduleID, stamp: stamp) { return .built(cached) }
            // Columns first; the relationship walk only for stores the bridge
            // cannot open (in-memory).
            let columns = try? SearchIndexBuilder.buildVersesFromColumns(
                moduleID: moduleID, container: container, isCancelled: { Task.isCancelled })
            guard let payload = columns ?? SearchIndexBuilder.buildVerses(
                moduleID: moduleID, in: context, isCancelled: { Task.isCancelled }) else {
                return Task.isCancelled ? .cancelled : .missing
            }
            let cache = VerseIndexCache(moduleID: moduleID, stamp: stamp, books: payload.books,
                                        verses: payload.verses, tokens: payload.tokens)
            cache.save()
            return .built(cache)
        }
        verseWork = work
        verseTask = Task { [weak self] in
            let outcome = await work.value
            guard let self, !Task.isCancelled, self.activeVerseModuleID == moduleID else { return }
            switch outcome {
            case .built(let cache): self.publishVerses(cache)
            case .missing: self.clearPublishedVerses()
            case .cancelled: self.isIndexingVerses = false
            }
        }
    }

    private func publishVerses(_ cache: VerseIndexCache) {
        books = cache.books
        verses = cache.verses
        verseTokens = cache.tokens
        publishedVerseModuleID = cache.moduleID
        isIndexingVerses = false
        generation += 1
        versePayloadLRU.removeAll { $0.moduleID == cache.moduleID }
        versePayloadLRU.insert(cache, at: 0)
        if versePayloadLRU.count > Self.versePayloadLRUCap {
            versePayloadLRU.removeLast(versePayloadLRU.count - Self.versePayloadLRUCap)
        }
    }

    private func clearPublishedVerses() {
        verseTask?.cancel()
        verseWork?.cancel()
        activeVerseModuleID = nil
        publishedVerseModuleID = nil
        books = []
        verses = []
        verseTokens = .empty
        isIndexingVerses = false
        generation += 1
    }

    /// A Bible module was deleted: drop its caches; clear the published index
    /// if it was the active one (a re-import gets a NEW module UUID).
    func moduleDeleted(_ moduleID: UUID) {
        versePayloadLRU.removeAll { $0.moduleID == moduleID }
        VerseIndexCache.delete(moduleID: moduleID)
        if activeVerseModuleID == moduleID { clearPublishedVerses() }
    }

    /// After any Bible change: drop cached indexes whose module changed (merge,
    /// replace) or vanished, and rebuild the active one if it is among them.
    ///
    /// Merging new verses into a module kept its id, so the old verse index —
    /// in memory and on disk — kept being served and the new verses were never
    /// searchable. The disk cache is also stamp-checked on load; this covers
    /// the in-memory copies.
    private func revalidateVerseCaches() {
        guard let container, !versePayloadLRU.isEmpty else { return }
        let cached = versePayloadLRU.map { ($0.moduleID, $0.stamp) }
        Task { [weak self] in
            let stale = await Task.detached(priority: .utility) { () -> Set<UUID> in
                let context = ModelContext(container)
                return Set(cached.compactMap { id, stamp in
                    VerseIndexCache.stamp(moduleID: id, in: context) == stamp ? nil : id
                })
            }.value
            guard let self, !stale.isEmpty else { return }
            self.versePayloadLRU.removeAll { stale.contains($0.moduleID) }
            if let active = self.activeVerseModuleID, stale.contains(active) {
                self.indexVerses(moduleID: active, force: true)
            }
        }
    }

    /// Advanced settings ▸ „Reindexează tot": wipe every cache (memory + disk
    /// + Spotlight via rebuild) and rebuild from the store.
    func reindexEverything(activeModuleID: UUID?) async {
        versePayloadLRU.removeAll()
        VerseIndexCache.deleteAll()
        await catalog?.reset()
        await rebuildNow()
        if let activeModuleID { indexVerses(moduleID: activeModuleID, force: true) }
    }

    // MARK: Queries (fast, MainActor, no SwiftData)

    /// Songs for the live data of a slide: those whose title begins with it, then
    /// those that have it in their title, then those found by their words, each by
    /// title. `limit: 0`: all of them.
    func searchSongs(_ query: String, limit: Int = 0) async -> [SongIndexEntry] {
        let toks = searchTokens(query)
        guard !toks.isEmpty else { return limit > 0 ? Array(songs.prefix(limit)) : songs }
        return await Self.find(toks, among: songs, songTokens, limit: limit)
    }

    /// One letter finds most of 50,000 songs. They were sorted whole, all of them
    /// and on the main thread, for the seven that are shown.
    @concurrent private nonisolated static func find(_ toks: [String], among songs: [SongIndexEntry], _ tokens: any TokenLookup, limit: Int) async -> [SongIndexEntry] {
        guard let hits = tokens.match(queryTokens: toks) else { return [] }
        let folded = toks.joined(separator: " ")
        var ranks: [[(title: String, index: Int)]] = [[], [], []]
        for hit in hits {
            let song = songs[Int(hit)], title = song.foldedTitle
            ranks[title.hasPrefix(folded) ? 0 : toks.allSatisfy(title.contains) ? 1 : 2].append((song.title, Int(hit)))
        }
        var found: [Int] = []
        for rank in ranks where limit == 0 || found.count < limit { found += rank.sorted { ($0.title, $0.index) < ($1.title, $1.index) }.map(\.index) }
        return (limit > 0 ? Array(found.prefix(limit)) : found).map { songs[$0] }
    }

    func searchMedia(_ query: String, limit: Int = 6) -> [MediaIndexEntry] {
        let folded = searchFold(query)
        guard !folded.isEmpty else { return [] }
        return Array(media.filter { $0.folded.contains(folded) }.prefix(limit))
    }

}
