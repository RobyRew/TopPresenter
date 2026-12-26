//
//  HistoryStore.swift
//  TopPresenter
//
//  Advanced presentation history — a record of everything shown to the audience
//  (song verses/slides + Bible verses), aggregatable to songs and to bible
//  verse/chapter/book/translation. Also keeps the ⌘K search log (SearchEvent).
//
//  Stored in its OWN SwiftData container (a separate `History.store` file), kept
//  completely apart from the song/bible library: it is never part of the
//  `TopPresenter Bible`/`TopPresenter Song` JSON import/export, it survives
//  library re-imports/deletions (events key on STABLE identifiers, not UUIDs),
//  and it has its own export (see HistoryExportService).
//

import Foundation
import SwiftData

// MARK: - The single history entity

/// One "shown live" event. Denormalized + keyed on stable identifiers so a
/// re-imported song (new UUID, same CCLI/title) still attributes to the same row.
@Model
final class PresentationEvent {
    /// The song panel asks for one song's rows. Only a new store gets this one:
    /// see `HistoryStore.addIndex(to:)`.
    #Index<PresentationEvent>([\.songKey])

    @Attribute(.unique) var id: UUID
    var timestamp: Date
    var sessionID: UUID
    var dwellSeconds: Double
    var contentType: String        // "song" | "bible" | "custom"

    // Song fields (empty for non-song)
    var songKey: String            // stable: "ccli:<n>" or "title:<norm>|<source>"
    var songTitle: String
    var versionName: String
    var verseLabel: String
    var slideIndex: Int

    // Bible fields (zero/empty for non-bible)
    var translation: String        // module abbreviation, e.g. "EDC100"
    var translationName: String
    var bookNumber: Int
    var bookName: String
    var chapter: Int
    var verseStart: Int
    var verseEnd: Int
    var reference: String

    init(
        timestamp: Date, sessionID: UUID, dwellSeconds: Double, contentType: String,
        songKey: String = "", songTitle: String = "", versionName: String = "",
        verseLabel: String = "", slideIndex: Int = 0,
        translation: String = "", translationName: String = "", bookNumber: Int = 0,
        bookName: String = "", chapter: Int = 0, verseStart: Int = 0, verseEnd: Int = 0,
        reference: String = ""
    ) {
        self.id = UUID()
        self.timestamp = timestamp
        self.sessionID = sessionID
        self.dwellSeconds = dwellSeconds
        self.contentType = contentType
        self.songKey = songKey
        self.songTitle = songTitle
        self.versionName = versionName
        self.verseLabel = verseLabel
        self.slideIndex = slideIndex
        self.translation = translation
        self.translationName = translationName
        self.bookNumber = bookNumber
        self.bookName = bookName
        self.chapter = chapter
        self.verseStart = verseStart
        self.verseEnd = verseEnd
        self.reference = reference
    }
}

/// One ⌘K palette search — recorded when the operator COMMITS a result
/// (Enter/⌘Enter/click) or abandons a non-empty query on dismiss. Never
/// per-keystroke.
@Model
final class SearchEvent {
    @Attribute(.unique) var id: UUID
    var timestamp: Date
    var query: String
    /// What the search led to: "song" | "verse" | "reference" | "media" |
    /// "session" | "abandoned" (closed without opening anything).
    var resultKind: String
    var resultTitle: String
    /// Sidebar module the palette was opened from (AppState.SidebarItem rawValue).
    var module: String

    init(timestamp: Date = .now, query: String, resultKind: String,
         resultTitle: String, module: String) {
        self.id = UUID()
        self.timestamp = timestamp
        self.query = query
        self.resultKind = resultKind
        self.resultTitle = resultTitle
        self.module = module
    }
}

// MARK: - Non-persisted aggregates (for the History viewer + export)

nonisolated struct SongHistorySummary: Identifiable, Hashable {
    var id: String { songKey }
    let songKey: String
    let title: String
    let timesPresented: Int        // distinct sessions
    let verseShows: Int            // total verse/slide events
    let firstPresented: Date
    let lastPresented: Date
}

/// One time the output was used: a service, a rehearsal.
nonisolated struct HistoryOccasion: Identifiable, Hashable, Sendable {
    struct Item: Identifiable, Hashable, Sendable {
        var id: String { key }
        /// Of the song, or the chapter.
        let key: String
        /// "Luke 2" without its verses: they are counted together.
        let title: String
        let detail: String
        let kind: Kind
        let time: Date
        var slides = 1
        var verses: ClosedRange<Int>

        /// `text`: a slide of one's own.
        enum Kind { case song, verses, text }
    }
    let id: UUID
    let start: Date
    let end: Date
    let items: [Item]
}

/// One verse/slide tally inside a song's drill-down.
nonisolated struct VerseTally: Identifiable, Hashable {
    var id: String { label }
    let label: String
    let count: Int
    let lastShown: Date
}

nonisolated struct BibleHistorySummary: Identifiable, Hashable {
    /// Keyed like the grouping, end verse included: 3:16 and 3:16-18 are two
    /// rows, and with one id between them the table showed one twice.
    var id: String {
        translation + "|" + String(bookNumber) + "|" + String(chapter) + "|" + String(verseStart)
            + "-" + String(verseEnd)
    }
    let translation: String
    let translationName: String
    let bookNumber: Int
    let bookName: String
    let chapter: Int
    let verseStart: Int
    let verseEnd: Int
    let reference: String
    let timesPresented: Int        // distinct sessions
    let shows: Int
    let firstPresented: Date
    let lastPresented: Date
}

/// One ⌘K query's aggregate (grouped by folded text) — the History ▸ Căutări tab.
nonisolated struct SearchHistorySummary: Identifiable, Hashable {
    var id: String { key }
    /// Folded (lowercased, diacritic-insensitive) grouping key.
    let key: String
    /// Most recent raw spelling of the query.
    let query: String
    let count: Int
    let lastUsed: Date
    let lastResultKind: String
    let lastResultTitle: String
}

// MARK: - The store

@Observable
final class HistoryStore {
    let container: ModelContainer
    /// How the history store opened — `.opened` unless it had to be recovered.
    private(set) var recovery: StoreRecovery.Result = .opened
    /// Its own, used on the main thread.
    let context: ModelContext

    init(inMemory: Bool = false) {
        let schema = Schema([PresentationEvent.self, SearchEvent.self])
        let config = ModelConfiguration("History", schema: schema, isStoredInMemoryOnly: inMemory)
        // History is worth far less than the library, but it used to take the
        // whole app down with it — a corrupt history file meant TopPresenter
        // would not start at all. See `StoreRecovery`.
        let outcome = StoreRecovery.open(schema: schema, configuration: config,
                                         label: "history")
        container = outcome.container
        recovery = outcome.result
        context = ModelContext(container)
        if !inMemory, recovery == .opened { Self.addIndex(to: config.url) }
    }

    /// An index is not a change of the schema to SwiftData, and a store of
    /// before it was declared never got it. By the name SwiftData gives it.
    nonisolated static func addIndex(to store: URL) {
        try? SQLiteDatabase(url: store, readOnly: false).execute(
            "create index if not exists Z_PresentationEvent_SwiftDataIndexOnBinarysongKey on ZPRESENTATIONEVENT (ZSONGKEY collate binary asc)")
    }

    // MARK: Recording

    /// Moves with every event, for the views that show what is in the log.
    private(set) var revision = 0

    func record(_ event: PresentationEvent) {
        if event.timestamp < renamedUntil, let new = renamed[event.songKey] { event.songKey = new }
        context.insert(event)
        context.saveOrReport()
        // One event changes one song's numbers. Forgetting all of them had the
        // whole log read and grouped again after every slide shown.
        if event.contentType == "song" {
            sessionsBySong?[event.songKey, default: []].insert(event.sessionID)
            summaries[event.songKey] = nil
        }
        revision += 1
    }

    /// songKey → the services it was shown in.
    @ObservationIgnored private var sessionsBySong: [String: Set<UUID>]?
    /// What the song panel shows, read on every render of it.
    @ObservationIgnored private var summaries: [String: SongHistorySummary?] = [:]

    /// How many services each song was shown in. Read from the log once, off
    /// the main thread, and kept up to date by `record`.
    func songPresentCounts() async -> [String: Int] {
        if sessionsBySong == nil {
            let before = revision
            let container = container
            let read = await Task.detached(priority: .userInitiated) {
                let context = ModelContext(container)
                var out: [String: Set<UUID>] = [:]
                var events = FetchDescriptor<PresentationEvent>(predicate: #Predicate { $0.contentType == "song" })
                events.propertiesToFetch = [\.songKey, \.sessionID]
                for event in (try? context.fetch(events)) ?? [] { out[event.songKey, default: []].insert(event.sessionID) }
                return out
            }.value
            // Something was shown while the log was being read: again.
            guard before == revision else { return await songPresentCounts() }
            sessionsBySong = read
        }
        return (sessionsBySong ?? [:]).mapValues(\.count)
    }

    // MARK: Stable keys

    /// Stable song identity: CCLI if present, else normalized title + source.
    /// nonisolated: pure string logic — the SearchIndexBuilder actor stamps it
    /// on every SongIndexEntry off-main.
    nonisolated static func songKey(ccli: String, title: String, source: String) -> String {
        let c = ccli.trimmingCharacters(in: .whitespacesAndNewlines)
        if !c.isEmpty { return "ccli:" + c }
        let t = title.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "title:" + t + "|" + source.lowercased()
    }

    /// What was renamed since the app was started: a slide that was on the screen
    /// meanwhile is written down when it is left, by the key it had when it came.
    @ObservationIgnored private var renamed: [String: String] = [:]
    @ObservationIgnored private var renamedUntil = Date.distantFuture

    /// A song that is shown from now on has its new key, and one with the old key
    /// is another song: "þ" and "-" are the same sign in it.
    func renamingIsOver() { renamedUntil = .now }

    /// The titles of these songs were corrected, and their keys are other ones.
    func rename(_ keys: [String: String]) {
        renamed = renamed.mapValues { keys[$0] ?? $0 }.merging(keys) { $1 }
        renamedUntil = .distantFuture
        for (old, new) in keys {
            for event in (try? context.fetch(FetchDescriptor<PresentationEvent>(predicate: #Predicate { $0.songKey == old }))) ?? [] { event.songKey = new }
        }
        guard context.hasChanges else { return }
        context.saveOrReport()
        (sessionsBySong, summaries) = (nil, [:])
        revision += 1
    }

    // MARK: Queries

    /// On the main thread: for one song's numbers and for the counts.
    /// A view that counts with it is drawn again when something is written.
    var reader: HistoryReader {
        _ = revision
        return HistoryReader(context: context)
    }

    /// Off it: a year of services is tens of thousands of rows, and the History
    /// screen groups all of them.
    func read<T: Sendable>(_ body: @escaping @Sendable (HistoryReader) throws -> T) async throws -> T {
        let container = container
        return try await Task.detached(priority: .userInitiated) { try body(HistoryReader(context: ModelContext(container))) }.value
    }

    /// One song's summary (nil if never presented) — for the song detail panel.
    func summary(forSongKey key: String) -> SongHistorySummary? {
        _ = revision
        if let known = summaries[key] { return known }
        let summary = reader.songSummary(of: key)
        summaries[key] = .some(summary)
        return summary
    }

    // MARK: ⌘K search history

    func recordSearch(query: String, resultKind: String, resultTitle: String, module: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        context.insert(SearchEvent(query: q, resultKind: resultKind,
                                   resultTitle: resultTitle, module: module))
        context.saveOrReport()
        revision += 1
    }

    /// Advanced settings: wipe EVERYTHING — presentations AND searches.
    @discardableResult
    func clearAll() -> Bool {
        defer {
            (sessionsBySong, summaries) = (nil, [:])
            revision += 1
        }
        do {
            try context.delete(model: PresentationEvent.self)
            try context.delete(model: SearchEvent.self)
            try context.save()
            return true
        } catch {
            context.rollback()
            AppNotices.shared.failed(String(localized: "The history could not be deleted", comment: "Delete failure title"),
                                     error.localizedDescription)
            return false
        }
    }
}

// MARK: - Reading the log

/// What the log says, on whichever thread its context belongs to.
nonisolated struct HistoryReader {
    let context: ModelContext

    /// Newest first.
    func events(_ which: Predicate<PresentationEvent>? = nil) -> [PresentationEvent] {
        (try? context.fetch(FetchDescriptor(predicate: which, sortBy: [SortDescriptor(\.timestamp, order: .reverse)]))) ?? []
    }

    private func songEvents(_ key: String) -> [PresentationEvent] {
        events(#Predicate { $0.contentType == "song" && $0.songKey == key })
    }

    func totalEvents() -> Int { (try? context.fetchCount(FetchDescriptor<PresentationEvent>())) ?? 0 }
    func totalSearches() -> Int { (try? context.fetchCount(FetchDescriptor<SearchEvent>())) ?? 0 }

    // MARK: Songs

    /// Songs presented, one summary per stable song key.
    func songSummaries(since start: Date = .distantPast) -> [SongHistorySummary] {
        Dictionary(grouping: events(#Predicate { $0.contentType == "song" && $0.timestamp >= start }), by: \.songKey)
            .compactMap { Self.summary(of: $1, key: $0) }
            .sorted { $0.lastPresented > $1.lastPresented }
    }

    func songSummary(of key: String) -> SongHistorySummary? { Self.summary(of: songEvents(key), key: key) }

    /// `events`: one song's, newest first.
    private static func summary(of events: [PresentationEvent], key: String) -> SongHistorySummary? {
        guard let newest = events.first, let oldest = events.last else { return nil }
        return SongHistorySummary(
            songKey: key, title: events.first { !$0.songTitle.isEmpty }?.songTitle ?? key,
            timesPresented: Set(events.map(\.sessionID)).count, verseShows: events.count,
            firstPresented: oldest.timestamp, lastPresented: newest.timestamp)
    }

    /// The services one song was shown in, newest first, and which of its
    /// slides how often.
    func detail(ofSongKey key: String) -> SongHistoryDetail {
        let events = songEvents(key)
        return SongHistoryDetail(
            services: Dictionary(grouping: events, by: \.sessionID)
                .map { SongHistoryDetail.Service(id: $0, date: $1.last?.timestamp ?? .now, slides: $1.count) }
                .sorted { $0.date > $1.date },
            slides: Dictionary(grouping: events) {
                $0.verseLabel.isEmpty ? String(localized: "Slide \($0.slideIndex + 1)", comment: "A slide without a name, by its number") : $0.verseLabel
            }
            .map { VerseTally(label: $0, count: $1.count, lastShown: $1.first?.timestamp ?? .now) }
            .sorted { ($1.count, $0.label) < ($0.count, $1.label) })
    }

    // MARK: Bible

    /// Passages presented, one summary per translation and span of verses.
    func bibleSummaries(since start: Date = .distantPast) -> [BibleHistorySummary] {
        Dictionary(grouping: events(#Predicate { $0.contentType == "bible" && $0.timestamp >= start })) {
            "\($0.translation)|\($0.bookNumber)|\($0.chapter)|\($0.verseStart)|\($0.verseEnd)"
        }
        .values.map { events in
            let newest = events[0]
            return BibleHistorySummary(
                translation: newest.translation, translationName: newest.translationName, bookNumber: newest.bookNumber,
                bookName: newest.bookName, chapter: newest.chapter, verseStart: newest.verseStart, verseEnd: newest.verseEnd,
                reference: newest.reference, timesPresented: Set(events.map(\.sessionID)).count, shows: events.count,
                firstPresented: events[events.count - 1].timestamp, lastPresented: newest.timestamp)
        }
        .sorted { $0.lastPresented > $1.lastPresented }
    }

    // MARK: By day

    /// Longer than a sermon without a verse on the screen: another occasion.
    static let betweenOccasions: TimeInterval = 3600

    /// What was shown each time the output was used, newest first. By the time
    /// that passed: a session of the recorder is one song or one chapter, for
    /// counting how often it was used.
    func occasions(since start: Date = .distantPast) -> [HistoryOccasion] {
        let shown = events(#Predicate { $0.timestamp >= start && ($0.contentType == "song" || $0.contentType == "bible" || $0.contentType == "custom") })
        var occasions: [[PresentationEvent]] = []
        // Read newest first.
        for event in shown.reversed() {
            if let last = occasions.last?.last, event.timestamp.timeIntervalSince(last.timestamp + last.dwellSeconds) <= Self.betweenOccasions {
                occasions[occasions.count - 1].append(event)
            } else {
                occasions.append([event])
            }
        }
        return occasions.reversed().map { events in
            var items: [HistoryOccasion.Item] = []
            for event in events {
                let kind: HistoryOccasion.Item.Kind = event.contentType == "song" ? .song : event.contentType == "bible" ? .verses : .text
                let key = switch kind {
                case .song: event.songKey
                case .verses: "\(event.translation)|\(event.bookNumber)|\(event.chapter)"
                case .text: "text|" + event.songTitle
                }
                // Back to a song after a verse of the sermon is the same song.
                if let known = items.firstIndex(where: { $0.key == key }) {
                    items[known].slides += 1
                    if kind == .verses { items[known].verses = min(items[known].verses.lowerBound, event.verseStart)...max(items[known].verses.upperBound, event.verseStart, event.verseEnd) }
                } else {
                    items.append(.init(key: key, title: kind == .verses ? "\(event.bookName) \(event.chapter)" : event.songTitle, detail: kind == .verses ? event.translation : "", kind: kind,
                                       time: event.timestamp, verses: event.verseStart...max(event.verseStart, event.verseEnd)))
                }
            }
            return HistoryOccasion(id: events[0].id, start: events[0].timestamp, end: events[events.count - 1].timestamp, items: items)
        }
    }

    // MARK: ⌘K

    /// Searches grouped by folded query, newest first. The "last result" is the
    /// most recent COMMITTED event of the group (abandoned-only groups show
    /// empty kind/title).
    func searchSummaries() -> [SearchHistorySummary] {
        let events = (try? context.fetch(FetchDescriptor<SearchEvent>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)]))) ?? []
        return Dictionary(grouping: events) { $0.query.lowercased().folding(options: .diacriticInsensitive, locale: nil) }
            .map { key, events in
                let committed = events.first { $0.resultKind != "abandoned" }
                return SearchHistorySummary(
                    key: key, query: events[0].query, count: events.count, lastUsed: events[0].timestamp,
                    lastResultKind: committed?.resultKind ?? "", lastResultTitle: committed?.resultTitle ?? "")
            }
            .sorted { $0.lastUsed > $1.lastUsed }
    }
}

nonisolated struct SongHistoryDetail: Sendable, Equatable {
    struct Service: Identifiable, Hashable, Sendable {
        let id: UUID
        let date: Date
        let slides: Int
    }
    var services: [Service] = []
    var slides: [VerseTally] = []
}
