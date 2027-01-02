//
//  SongCatalog.swift
//  TopPresenter
//
//  What the app needs to know about every song without opening it: the line
//  in the list, the words to search, and the marks that tell a duplicate.
//  Kept in a small SQLite file beside the library, and only ever derived from
//  it: delete the file and it is made again.
//
//  WHY A FILE
//  ----------
//  The song index lived in memory. At every launch, and after every import of
//  even one song, all lyrics were read from the store (49 MB at 53 714 songs),
//  folded, and cut into words again: 11 s of every core on a warm machine. The
//  catalogue is read in a fraction of a second, and a change costs what the
//  changed songs cost.
//
//  HOW IT STAYS TRUE
//  -----------------
//  Core Data counts every write to a row in the row itself (`Z_OPT`).
//  `sync` compares that number for every song with the one it saw last, and
//  reads again only the songs whose number moved. It does not depend on being
//  told: an import, an edit, a crash in the middle of either, or a library
//  restored from a copy all show as different numbers. A song's row in the
//  catalogue and its number are written in one transaction, so a build that is
//  interrupted continues where it stopped.
//
//  The store is read with SQL here, not through Core Data: reading one column
//  of every song takes milliseconds this way and seconds as objects. Reading
//  only — nothing in this file writes to the library.
//

import Foundation
import SwiftData
import Synchronization

actor SongCatalog {

    /// The numbers of the songs that a sync found new, changed or gone.
    struct Update: Sendable {
        var state: SongIndexState
        /// nil: too many to name.
        var changed: Set<UUID>?
        var removed: [UUID] = []
    }

    private static let schemaVersion = 4
    private static let batchSize = 1_000

    private let storeURL: URL
    private let fileURL: URL
    private var database: SQLiteDatabase?
    /// The library, read only; opened anew for every job, so a store that was
    /// replaced meanwhile is not read through the old file.
    private var library: SQLiteDatabase?
    private var entries: [Int64: SongIndexEntry] = [:]
    private var published: SongIndexState?
    /// Each song's `Z_OPT`, and the state of the names, in `published`.
    private var seen: [Int64: Int64] = [:]
    private var seenNames = ""

    /// nil for a library that has no file to read (a test's store in memory).
    init?(container: ModelContainer) {
        guard container.configurations.count == 1, let configuration = container.configurations.first,
              !configuration.isStoredInMemoryOnly else { return nil }
        storeURL = configuration.url
        fileURL = Self.fileURL(forStoreAt: configuration.url)
    }

    static func fileURL(forStoreAt store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: "TopPresenter/Catalog", directoryHint: .isDirectory)
            .appending(path: store.deletingPathExtension().lastPathComponent + ".sqlite")
    }

    // MARK: Opening

    private func openStore() throws -> SQLiteDatabase {
        let store = try SQLiteDatabase(url: storeURL, readOnly: true)
        // The names Core Data gives its tables. If they ever change, this
        // throws and the caller builds the index through the model objects.
        let needed: Set<String> = ["Z_PK", "Z_OPT", "ZID", "ZTITLE", "ZAUTHOR", "ZLANGUAGE", "ZSONGNUMBER", "ZMEDIAJSON",
                                   "ZVERIFIED", "ZMODIFIEDDATE", "ZSEARCHTEXT", "ZCCLINUMBER", "ZEXTENSIONSJSON",
                                   "ZSONGBOOK", "ZCOLLECTION"]
        guard try store.columns(of: "ZSONG").isSuperset(of: needed) else {
            throw SQLiteDatabase.Failure(code: 0, message: "unexpected song table")
        }
        return store
    }

    private func openCatalog(for store: SQLiteDatabase) throws -> SQLiteDatabase {
        if let database { return database }
        var library = ""
        try store.each("select Z_UUID from Z_METADATA limit 1") { library = $0.string(0) }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        func open() throws -> SQLiteDatabase? {
            let catalog = try SQLiteDatabase(url: fileURL, readOnly: false)
            try catalog.execute("pragma journal_mode = wal; pragma synchronous = normal")
            try catalog.execute("create table if not exists meta (key text primary key, value)")
            var meta: [String: String] = [:]
            try catalog.each("select key, value from meta") { meta[$0.string(0)] = $0.string(1) }
            if meta.isEmpty {
                try Self.create(in: catalog)
                let put = try catalog.prepare("insert into meta values (?, ?)")
                try put.run([.text("version"), .text(String(Self.schemaVersion))])
                try put.run([.text("library"), .text(library)])
            } else if meta["version"] != String(Self.schemaVersion) || meta["library"] != library {
                return nil                              // another library's, or an older layout
            }
            return catalog
        }
        if let catalog = try? open() {
            database = catalog
            return catalog
        }
        Self.deleteFile(at: fileURL)
        guard let catalog = try open() else { throw SQLiteDatabase.Failure(code: 0, message: "catalogue") }
        database = catalog
        return catalog
    }

    private static func create(in catalog: SQLiteDatabase) throws {
        try catalog.execute("""
        create table song (
            pk integer primary key, opt integer not null, id blob not null, title text not null, author text not null,
            language text not null, number text not null, songbook integer, collection integer, versions integer not null,
            media integer not null, verified integer not null, modified real not null, first_line text not null,
            ccli text not null, song_key text not null, web_host text not null, folded_title text not null,
            title_key text not null, themes text not null, style text not null);
        create index song_id on song (id);
        create index song_title on song (title_key);
        create index song_ccli on song (ccli) where ccli <> '';
        create table lyric (digest integer not null, song integer not null, primary key (digest, song)) without rowid;
        create index lyric_song on lyric (song);
        create virtual table song_text using fts5
            (body, content = '', contentless_delete = 1, detail = none, prefix = '1 2 3', tokenize = 'ascii');
        create virtual table song_term using fts5vocab (song_text, row);
        create table ordering (key text primary key, songs blob not null);
        """)
    }

    static func deleteFile(at url: URL) {
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
    }

    /// Forget everything; the next `sync` reads the library from the start.
    func reset() {
        database = nil
        library = nil
        entries = [:]
        published = nil
        seen = [:]
        seenNames = ""
        Self.deleteFile(at: fileURL)
    }

    // MARK: Loading

    /// The songs as the catalogue has them, nil when it has none yet.
    func load() throws -> SongIndexState? {
        let store = try openStore()
        let catalog = try openCatalog(for: store)
        try readEntries(from: catalog, store: store)
        guard !entries.isEmpty else { return nil }
        seen = try Self.numbers(in: catalog, "select pk, opt from song")
        try catalog.each("select value from meta where key = 'names'") { seenNames = $0.string(0) }
        var orders: [SongSortKey: [Int64]] = [:]
        try catalog.each("select key, songs from ordering") { row in
            guard let key = SongSortKey(rawValue: row.string(0)) else { return }
            orders[key] = row.data(1).withUnsafeBytes { raw in
                (0..<raw.count / 8).map { raw.loadUnaligned(fromByteOffset: $0 * 8, as: Int64.self) }
            }
        }
        return try publish(orders: orders)
    }

    private func readEntries(from catalog: SQLiteDatabase, store: SQLiteDatabase, only songs: [Int64]? = nil) throws {
        // Names are joined here, not stored per song: renaming a songbook
        // changes its own row and none of its songs'.
        var books: [Int64: String] = [:]
        try store.each("select Z_PK, ZNAME from ZSONGBOOK") { books[$0.int(0)] = $0.string(1) }
        var collections: [Int64: (id: UUID?, name: String, source: String)] = [:]
        try store.each("select Z_PK, ZID, ZNAME, ZSOURCEFORMAT from ZSONGCOLLECTION") {
            collections[$0.int(0)] = ($0.uuid(1), $0.string(2), $0.string(3))
        }
        // The same few lists over and over: each is read and held once.
        var themes: [String: [String]] = [:]
        func themeNames(_ json: String) -> [String] {
            if let known = themes[json] { return known }
            let names = tpDecodeJSON(json, as: [String].self, fallback: [])
            themes[json] = names
            return names
        }
        func read(_ row: SQLiteDatabase.Statement) {
            guard let id = row.uuid(1) else { return }
            let collection = row.isNull(7) ? nil : collections[row.int(7)]
            entries[row.int(0)] = SongIndexEntry(
                id: id, title: row.string(2), author: row.string(3), language: row.string(4), songNumber: row.string(5),
                songbookName: row.isNull(6) ? "" : books[row.int(6)] ?? "",
                collectionID: collection?.id, collectionName: collection?.name ?? "",
                versionCount: Int(row.int(8)), hasMedia: row.int(9) != 0, verified: row.int(10) != 0,
                modifiedDate: Date(timeIntervalSinceReferenceDate: row.double(11)), firstLine: row.string(12), blob: "",
                songKey: row.string(13).hasPrefix("title:") ? row.string(13) + "|" + (collection?.source ?? "").lowercased() : row.string(13),
                sourceFormat: collection?.source ?? "", webHost: row.string(14), foldedTitle: row.string(15),
                themes: themeNames(row.string(16)), style: row.string(17))
        }
        let columns = """
        select pk, id, title, author, language, number, songbook, collection, versions, media, verified, modified,
               first_line, song_key, web_host, folded_title, themes, style from song
        """
        if let songs {
            let one = try catalog.prepare(columns + " where pk = ?")
            for song in songs {
                try one.bind([.int(song)])
                if try one.step() { read(one) }
                one.reset()
            }
        } else {
            entries = [:]
            try catalog.each(columns) { read($0) }
        }
    }

    private func publish(orders known: [SongSortKey: [Int64]], changed: Set<Int64>? = nil) throws -> SongIndexState {
        let keys = entries.keys.sorted()
        let songs = keys.map { entries[$0]! }
        var position: [Int64: Int32] = [:]
        position.reserveCapacity(keys.count)
        for (index, key) in keys.enumerated() { position[key] = Int32(index) }

        var orders: [SongSortKey: [Int32]] = [:]
        if let changed, changed.count > 64 {
            orders = SongOrdering.allOrders(for: songs)
        } else {
            // Kept orders name songs by key, so a song that came or went does
            // not shift the others.
            var kept: [SongSortKey: [Int32]] = [:]
            for (key, order) in known { kept[key] = order.compactMap { position[$0] } }
            let placed = (changed ?? []).compactMap { position[$0] }
            let complete = SongSortKey.allCases.allSatisfy { key in
                kept[key].map { Set($0).union(placed).count == songs.count } ?? false
            }
            orders = complete ? SongOrdering.updating(kept, songs: songs, changed: placed.sorted())
                              : SongOrdering.allOrders(for: songs)
        }
        let state = SongIndexState(entries: songs, tokens: SongTextIndex(fileURL: fileURL, position: position),
                                   orders: orders, languages: SongIndexState.languages(in: songs),
                                   collectionCounts: SongIndexState.collectionCounts(in: songs))
        published = state
        return state
    }

    private func save(orders: [SongSortKey: [Int32]], keys: [Int64], names: String, in catalog: SQLiteDatabase) throws {
        try catalog.transaction {
            let put = try catalog.prepare("insert or replace into ordering values (?, ?)")
            for (key, order) in orders {
                let songs = order.map { keys[Int($0)] }
                try put.run([.text(key.rawValue), .blob(songs.withUnsafeBytes { Data($0) })])
            }
            try catalog.prepare("insert or replace into meta values ('names', ?)").run([.text(names)])
        }
    }

    // MARK: Following the library

    /// Brings the catalogue's FILE up to date with the store, and nothing
    /// else: what an import needs between two batches to find its own songs.
    func follow() async throws {
        let store = try openStore()
        library = store
        _ = try openCatalog(for: store)
        _ = try await update(progress: { _ in })
    }

    /// Writes the rows of every song that is new, changed or gone. Returns the
    /// number each song has now.
    private func update(progress: @Sendable (Double) -> Void) async throws -> [Int64: Int64] {
        guard let catalog = database, let store = library else { return [:] }
        let now = try Self.numbers(in: store, "select Z_PK, Z_OPT from ZSONG")
        let before = try Self.numbers(in: catalog, "select pk, opt from song")
        let stale = now.filter { before[$0.key] != $0.value }.keys.sorted()
        let gone = before.keys.filter { now[$0] == nil }
        if !gone.isEmpty {
            try catalog.transaction {
                let statements = try ["song where pk", "lyric where song", "song_text where rowid"].map {
                    try catalog.prepare("delete from \($0) = ?")
                }
                for song in gone { for statement in statements { try statement.run([.int(song)]) } }
            }
        }
        for start in stride(from: 0, to: stale.count, by: Self.batchSize) {
            let batch = Array(stale[start..<min(start + Self.batchSize, stale.count)])
            try catalog.transaction { try write(songs: batch, withLyrics: true) }
            if stale.count > Self.batchSize { progress(Double(start + batch.count) / Double(stale.count)) }
            await Task.yield()
            try Task.checkCancellation()
        }
        return now
    }

    private static func numbers(in database: SQLiteDatabase, _ sql: String) throws -> [Int64: Int64] {
        var out: [Int64: Int64] = [:]
        try database.each(sql) { out[$0.int(0)] = $0.int(1) }
        return out
    }

    /// Brings the catalogue up to date with the store and says what is new
    /// since the state this actor published last; nil when nothing is.
    /// `progress` runs while many songs are being read, with the part done.
    /// `titles` is called once, on the first build, as soon as the list can be
    /// shown and before the words of the lyrics are in.
    func sync(progress: @Sendable (Double) -> Void = { _ in },
              titles: @Sendable (SongIndexState) async -> Void = { _ in }) async throws -> Update? {
        let store = try openStore()
        library = store
        let catalog = try openCatalog(for: store)
        var known = 0
        try catalog.each("select count(*) from song") { known = Int($0.int(0)) }
        var total = 0
        try store.each("select count(*) from ZSONG") { total = Int($0.int(0)) }
        if known == 0, total > Self.batchSize {
            // The first build: everything a list shows, then the lyrics.
            try catalog.transaction { try write(songs: nil, withLyrics: false) }
            try readEntries(from: catalog, store: store)
            await titles(try publish(orders: [:]))
        }

        let now = try await update(progress: progress)
        // Compared with what was PUBLISHED, not with the file: an import keeps
        // the file up to date on its own while it runs.
        let changed = now.filter { seen[$0.key] != $0.value }.keys.sorted()
        let gone = seen.keys.filter { now[$0] == nil }
        // Renaming a collection or a songbook touches no song row.
        let names = try nameStamp(of: store)
        let renamed = names != seenNames
        guard published == nil || !changed.isEmpty || !gone.isEmpty || renamed else { return nil }

        let removed = gone.compactMap { entries[$0]?.id }
        let keysBefore = entries.keys.sorted()
        if published == nil || renamed || changed.count > Self.batchSize {
            try readEntries(from: catalog, store: store)
        } else {
            for song in gone { entries[song] = nil }
            try readEntries(from: catalog, store: store, only: changed)
        }
        var kept: [SongSortKey: [Int64]] = [:]
        // A new name can change where a song sorts, whatever the song's row says.
        if let published, !renamed, published.entries.count == keysBefore.count {
            for (key, order) in published.orders { kept[key] = order.map { keysBefore[Int($0)] } }
        }
        let state = try publish(orders: kept, changed: Set(changed))
        try save(orders: state.orders, keys: entries.keys.sorted(), names: names, in: catalog)
        (seen, seenNames) = (now, names)
        let nameable = changed.count <= 2_000 && !renamed
        return Update(state: state, changed: nameable ? Set(changed.compactMap { entries[$0]?.id }) : nil, removed: removed)
    }

    private func nameStamp(of store: SQLiteDatabase) throws -> String {
        var stamp = ""
        for table in ["ZSONGBOOK", "ZSONGCOLLECTION"] {
            try store.each("select count(*), total(Z_OPT), max(Z_PK) from \(table)") {
                stamp += "\($0.int(0)).\(Int64($0.double(1))).\($0.int(2));"
            }
        }
        return stamp
    }

    /// One song on its way from the store to the catalogue.
    private struct Row: Sendable {
        var pk: Int64, opt: Int64
        var id: Data
        var title: String, author: String, language: String, number: String
        var songbook: Int64?, collection: Int64?
        var media: Bool, verified: Bool, modified: Double
        var ccli: String, extensions: String, themes: String, style: String, text: String
        var versions = 0
        var firstLine = ""
        var lyrics: [String] = []
        // Worked out off the row.
        var foldedTitle = "", titleKey = "", songKey = "", webHost = ""
        var words = ""
        var digests: [Int64] = []

        mutating func derive(withLyrics: Bool) {
            foldedTitle = searchFold(title)
            titleKey = SongText.key(title)
            // The part after "|" is the collection's; it is added on reading.
            songKey = HistoryStore.songKey(ccli: ccli, title: title, source: "")
            if songKey.hasSuffix("|") { songKey.removeLast() }
            webHost = Song.webURL(inExtensionsJSON: extensions)?.host() ?? ""
            guard withLyrics else { return }
            words = TokenIndex.tokens(in: searchFold(text.isEmpty ? title : text)).joined(separator: " ")
            digests = Array(Set(lyrics.compactMap(SongText.digest)))
        }
    }

    /// Reads songs (nil: all) from the store and writes their rows. Without
    /// lyrics the row says so by its number: the next sync finds it stale.
    private func write(songs: [Int64]?, withLyrics: Bool) throws {
        guard let catalog = database, let store = library else { return }
        let list = songs.map { "in (" + $0.map(String.init).joined(separator: ",") + ")" } ?? ">= 0"
        var rows: [Row] = []
        var place: [Int64: Int] = [:]
        try store.each("""
        select Z_PK, Z_OPT, ZID, ZTITLE, ZAUTHOR, ZLANGUAGE, ZSONGNUMBER, ZSONGBOOK, ZCOLLECTION, ZMEDIAJSON, ZVERIFIED,
               ZMODIFIEDDATE, ZCCLINUMBER, ZEXTENSIONSJSON, ZTHEMESJSON, ZSTYLE\(withLyrics ? ", ZSEARCHTEXT" : "") from ZSONG where Z_PK \(list)
        """) { r in
            place[r.int(0)] = rows.count
            let media = r.string(9)
            rows.append(Row(pk: r.int(0), opt: withLyrics ? r.int(1) : -1, id: r.data(2), title: r.string(3),
                            author: r.string(4), language: r.string(5), number: r.string(6),
                            songbook: r.isNull(7) ? nil : r.int(7), collection: r.isNull(8) ? nil : r.int(8),
                            media: media != "[]" && !media.isEmpty, verified: r.int(10) != 0, modified: r.double(11),
                            ccli: SongText.ccli(r.string(12)), extensions: r.string(13),
                            themes: r.string(14), style: r.string(15), text: withLyrics ? r.string(16) : ""))
        }
        try store.each("select ZSONG, count(*) from ZSONGVERSION where ZSONG \(list) group by ZSONG") {
            if let at = place[$0.int(0)] { rows[at].versions = Int($0.int(1)) }
        }
        if withLyrics {
            // Counted in letters, as elsewhere: "ț" can be two for SQLite.
            // The first there is: with 0 asked for, a song whose verses begin at 1
            // had no words in the list.
            try store.each("select ZSONG, substr(ZTEXT, 1, 480), min(ZORDER) from ZSONGVERSE where ZSONG \(list) group by ZSONG") {
                if let at = place[$0.int(0)] { rows[at].firstLine = SongText.opening($0.string(1)) }
            }
            var version: Int64 = -1
            try store.each("""
            select v.ZSONG, v.Z_PK, s.ZPLAINTEXT from ZSONGVERSION v join ZSONGSECTION s on s.ZVERSION = v.Z_PK
            where v.ZSONG \(list) order by v.ZSONG, v.ZORDER, v.Z_PK, s.ZORDER
            """) { r in
                guard let at = place[r.int(0)] else { return }
                if r.int(1) != version { version = r.int(1); rows[at].lyrics.append("") }
                rows[at].lyrics[rows[at].lyrics.count - 1] += r.string(2) + "\n"
            }
        }

        // Folding and cutting into words is the expensive part: spread over
        // the cores, two left for the window and the operator.
        let input = rows
        let parts = max(1, min(8, ProcessInfo.processInfo.activeProcessorCount - 2))
        let done = Mutex<[Int: [Row]]>([:])
        DispatchQueue.concurrentPerform(iterations: parts) { part in
            let from = input.count * part / parts, to = input.count * (part + 1) / parts
            var slice = Array(input[from..<to])
            for i in slice.indices { slice[i].derive(withLyrics: withLyrics) }
            done.withLock { $0[part] = slice }
        }
        rows = done.withLock { d in (0..<parts).flatMap { d[$0] ?? [] } }

        let put = try catalog.prepare("insert or replace into song values (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)")
        let dropText = try catalog.prepare("delete from song_text where rowid = ?")
        let putText = try catalog.prepare("insert into song_text (rowid, body) values (?, ?)")
        let dropLyrics = try catalog.prepare("delete from lyric where song = ?")
        let putLyric = try catalog.prepare("insert or ignore into lyric values (?, ?)")
        for r in rows {
            try put.run([.int(r.pk), .int(r.opt), .blob(r.id), .text(r.title), .text(r.author), .text(r.language),
                         .text(r.number), r.songbook.map { .int($0) } ?? .null, r.collection.map { .int($0) } ?? .null,
                         .int(Int64(r.versions)), .int(r.media ? 1 : 0), .int(r.verified ? 1 : 0), .double(r.modified),
                         .text(r.firstLine), .text(r.ccli), .text(r.songKey), .text(r.webHost), .text(r.foldedTitle),
                         .text(r.titleKey), .text(r.themes), .text(r.style)])
            guard withLyrics else { continue }
            try dropText.run([.int(r.pk)])
            try putText.run([.int(r.pk), .text(r.words)])
            try dropLyrics.run([.int(r.pk)])
            for digest in r.digests { try putLyric.run([.int(digest), .int(r.pk)]) }
        }
    }

    // MARK: Duplicates

    /// The songs that could be the same as one about to be imported: the same
    /// title, the same CCLI number, or an arrangement with the same words.
    func lookalikes(titleKeys: Set<String>, cclis: Set<String>, digests: Set<Int64>) throws -> [UUID] {
        guard let catalog = try? openCatalog(for: openStore()) else { return [] }
        var found: Set<UUID> = []
        func collect(_ sql: String, _ values: [SQLiteDatabase.Value]) throws {
            let statement = try catalog.prepare(sql)
            for value in values {
                try statement.bind([value])
                while try statement.step() { if let id = statement.uuid(0) { found.insert(id) } }
                statement.reset()
            }
        }
        try collect("select id from song where title_key = ?", titleKeys.filter { !$0.isEmpty }.map { .text($0) })
        try collect("select id from song where ccli = ?", cclis.filter { !$0.isEmpty }.map { .text($0) })
        try collect("select s.id from lyric l join song s on s.pk = l.song where l.digest = ?", digests.map { .int($0) })
        return Array(found)
    }
}

// MARK: - Searching

/// The words of every song, on disk. A search opens one connection and keeps
/// it; searches run off the main thread, one at a time per published state.
nonisolated final class SongTextIndex: TokenLookup {
    private let fileURL: URL
    /// Song key → its place in the published list.
    private let position: [Int64: Int32]
    private struct Open { var database: SQLiteDatabase?; var vocabulary: [String]? }
    private let open = Mutex(Open())

    init(fileURL: URL, position: [Int64: Int32]) {
        self.fileURL = fileURL
        self.position = position
    }

    func candidates(for token: String) -> Set<Int32> {
        guard !token.isEmpty else { return [] }
        // A number matches whole ("12" is not "120"), a word by its start.
        return songs(matching: "\"\(token)\"" + (token.allSatisfy(\.isNumber) ? "" : "*"))
    }

    func fuzzyCandidates(token: String, maxDistance: Int) -> Set<Int32> {
        let query = token.unicodeScalars.map(\.value)
        guard maxDistance > 0, query.count > maxDistance else { return [] }
        let near = words().filter { word in
            guard word.count >= query.count - maxDistance, TokenIndex.mayBe(query, word.unicodeScalars.first?.value, maxDistance) else { return false }
            return TokenIndex.prefixDistanceWithin(query, word.unicodeScalars.prefix(query.count + maxDistance).map(\.value),
                                                   maxDistance)
        }
        guard !near.isEmpty else { return [] }
        return songs(matching: near.map { "\"\($0)\"" }.joined(separator: " OR "))
    }

    private func songs(matching expression: String) -> Set<Int32> {
        open.withLock { open in
            guard let database = connection(&open) else { return [] }
            var out: Set<Int32> = []
            try? database.each("select rowid from song_text where song_text match ?", [.text(expression)]) {
                if let at = position[$0.int(0)] { out.insert(at) }
            }
            return out
        }
    }

    private func words() -> [String] {
        open.withLock { open in
            if let known = open.vocabulary { return known }
            var out: [String] = []
            try? connection(&open)?.each("select term from song_term") { out.append($0.string(0)) }
            open.vocabulary = out
            return out
        }
    }

    private func connection(_ open: inout Open) -> SQLiteDatabase? {
        if open.database == nil { open.database = try? SQLiteDatabase(url: fileURL, readOnly: true) }
        return open.database
    }
}

// MARK: - Comparing songs by their words

nonisolated enum SongText {
    /// The words of a text, folded: two copies that differ in line breaks,
    /// punctuation, case or diacritics have the same key.
    static func key(_ text: String) -> String { searchTokens(text).joined(separator: " ") }
    /// "Don't" and "Dont" are one title.
    static func letters(_ text: String) -> String { searchTokens(text).joined() }

    /// What a list shows of the words, with its line breaks as line breaks
    /// (`SongLine.isRunTogether`).
    static func opening(_ text: String) -> String { String(text.prefix(120)).replacingOccurrences(of: "\u{0B}", with: "\n") }

    /// The first lines after those the title says already, in one line and
    /// without the signs of a repeat: of eight songs with one title each row
    /// said the title twice.
    static func after(title: String, _ opening: String) -> String {
        let title = key(title)
        var lines = opening.split(whereSeparator: \.isNewline).map {
            $0.replacing(/[\/|‖]+:|:[\/|‖]+/, with: "").trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        while let first = lines.first.map(key), !title.isEmpty, first.isEmpty || title.hasPrefix(first) || first.hasPrefix(title) { lines.removeFirst() }
        return lines.joined(separator: " / ")
    }

    /// A number for a whole text's words. nil for one too short to say
    /// anything: "Aleluia, aleluia" is not evidence of the same song.
    static func digest(_ text: String) -> Int64? {
        let words = key(text)
        guard words.utf8.count >= 40 else { return nil }
        // FNV-1a: the same on every machine and in every version of the app,
        // which `Hasher` is not.
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in words.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return Int64(bitPattern: hash)
    }

    /// The digits of a CCLI number: "CCLI Song # 22025" and "22025" are one
    /// song. "" for a placeholder: files exported with `<ccli>0</ccli>` are
    /// not all the same song.
    static func ccli(_ raw: String) -> String {
        let runs = raw.split { !("0"..."9").contains($0) }
        let number = runs.max { $0.count < $1.count } ?? ""
        return number.contains { $0 != "0" } ? String(number) : ""
    }
}
