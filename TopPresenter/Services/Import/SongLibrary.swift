//
//  SongLibrary.swift
//  TopPresenter
//
//  How an import reads and writes the songs of the library.
//
//  A library on disk is written with Core Data objects over the same file
//  (`SwiftDataModelBridge`), a fresh context per batch: about seven times the
//  rows per second of SwiftData, and nothing of an earlier batch is still in
//  memory. The import used to hold every song it had met until the end, and
//  opened every song of the target collection to add one. A library in memory
//  (tests, previews) has no file, and goes through its `ModelContext`.
//
//  A batch is one transaction: all of it is in the library, or none.
//

import CoreData
import Foundation
import SwiftData

nonisolated enum SongChange: Sendable {
    case add(id: UUID, SongRecord)
    /// More arrangements of a song, after the ones it has.
    case append(song: UUID, [SongRecord.Version])
    /// The file in place of what is here. `places`: which of the song's
    /// arrangements each one of the record's is written over; nil: it is a new
    /// one. The others stay, and so do all the ids: a session names the song
    /// and the arrangement by them. `isSong`: what the file says of the song
    /// goes with it; else one of its arrangements only is meant.
    case replace(song: UUID, SongRecord, places: [Int?], isSong: Bool)
    /// Another book the song is in, or its number.
    case place(song: UUID, SongPlace)
    /// The chords of this one, for an arrangement with the same words and none.
    /// Its own words stay as they are written (`SongLineEditing.puttingChords`).
    /// The key goes with the chords: without it they could not be transposed,
    /// and by another one they were moved to the wrong key.
    case setChords(song: UUID, version: Int, SongRecord.Version)
}

/// Where a file says a song is that the library does not know of.
nonisolated enum SongPlace: Sendable, Equatable {
    /// It was in no book.
    case book(SongRecord.Songbook, number: String)
    /// In the book it is in.
    case number(String)
    /// In one more, "Imnuri Crestine 682": a theme, for the song has one book.
    case also(String)

    /// nil: nothing new. An album has no numbers, and says little of a song.
    init?(of record: SongRecord, in song: KnownSong) {
        guard let book = record.songbook, !book.name.isEmpty else { return nil }
        let number = record.songbookNumber
        // A number that somebody gave a song without a book stays its own.
        if song.book.isEmpty, song.number.isEmpty || number.isEmpty || song.number == number {
            self = .book(book, number: number)
        } else if song.book == book.name, song.number.isEmpty {
            guard !number.isEmpty else { return nil }
            self = .number(number)
        } else {
            guard !number.isEmpty, song.book != book.name || song.number != number else { return nil }
            let theme = Self.name(book.name, number)
            guard !song.themes.contains(theme) else { return nil }
            self = .also(theme)
        }
    }

    static func name(_ book: String, _ number: String) -> String {
        "\(book) \(number)".replacingOccurrences(of: ",", with: " ")
    }

    /// "Imnuri Crestine 682", among themes such as "Diverse".
    static func isNamed(by theme: String) -> Bool {
        theme.contains(" ") && theme.split(separator: " ").last?.first?.isNumber == true
    }

    /// What a file knows nothing of when it is written over `song`: the other
    /// books that is in. By the file of another book its own becomes one of
    /// them, and a file that names no book leaves it where it is.
    static func keep(of song: KnownSong, in record: inout SongRecord) {
        let isInNone = (record.songbook?.name ?? "").isEmpty
        if isInNone, record.songbookNumber.isEmpty {
            if !song.book.isEmpty { record.songbook = .init(name: song.book) }
            if !song.number.isEmpty {
                record.songbookNumber = song.number
                // The number of a file such as "682 Titlu" is not one of this book.
                if !song.book.isEmpty || record.songNumber.isEmpty { record.songNumber = song.number }
            }
        } else if record.songbookNumber.isEmpty, record.songbook?.name == song.book {
            record.songbookNumber = song.number
            if record.songNumber.isEmpty { record.songNumber = song.number }
        }
        let book = record.songbook?.name ?? "", own = name(book, record.songbookNumber)
        var others = song.themes.filter(isNamed)
        // Another number in the same book corrects the one it has, unless the
        // song stands there twice.
        if !song.book.isEmpty, !song.number.isEmpty, song.book != book || others.contains(own) { others.append(name(song.book, song.number)) }
        others.removeAll { $0 == own }
        func add(to themes: inout [String]) { themes += others.filter { !themes.contains($0) } }
        add(to: &record.themes)
        // The original speaks for the song once it has themes of its own.
        if !record.versions[record.original].themes.isEmpty { add(to: &record.versions[record.original].themes) }
    }
}

nonisolated protocol SongLibrary {
    /// The songs with these ids, with what comparing needs of their lyrics.
    func songs(_ ids: [UUID]) throws -> [KnownSong]
    /// Candidates for being the same as `records`.
    /// `byPage`: those from one web page too.
    func lookalikes(of records: [SongRecord], byPage: Bool) async throws -> [UUID]
    /// Writes a batch into the collection with this name, or into the one a
    /// record names, made when missing.
    func write(_ changes: [SongChange], collection: String) throws
}

nonisolated extension SongLibrary {
    func lookalikes(of records: [SongRecord]) async throws -> [UUID] { try await lookalikes(of: records, byPage: false) }
}

// MARK: - On disk

nonisolated final class StoredSongLibrary: SongLibrary {
    private let coordinator: NSPersistentStoreCoordinator
    private let catalog: SongCatalog
    private let storeURL: URL
    /// The songs by the pages they are from: read once, at the first batch that
    /// asks, and what the run writes is added.
    private var pages: [String: Set<UUID>]?

    /// Throws for a store that has no file.
    init(container: ModelContainer) async throws {
        guard let catalog = SongCatalog(container: container), let url = container.configurations.first?.url else {
            throw SwiftDataModelBridge.StoreAccessError.inMemoryStore
        }
        // A container that has saved nothing yet has no file.
        coordinator = try SwiftDataModelBridge.coordinator(for: container)
        self.catalog = catalog
        storeURL = url
    }

    // MARK: Many songs at once

    /// nil for a library that has no file.
    private static func coordinator(of container: ModelContainer) throws -> NSPersistentStoreCoordinator? {
        do { return try SwiftDataModelBridge.coordinator(for: container) } catch is SwiftDataModelBridge.StoreAccessError { return nil }
    }

    /// In a context of its own, or the rows of all batches would stay in one.
    private static func inContext<T>(of coordinator: NSPersistentStoreCoordinator, _ work: (NSManagedObjectContext) throws -> T) throws -> T {
        try autoreleasepool {
            let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
            context.undoManager = nil
            return try context.sync { try work(context) }
        }
    }

    private static func collection(_ id: UUID, in context: NSManagedObjectContext) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: "SongCollection")
        request.predicate = NSPredicate(format: "id == %@", id as NSUUID)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    /// The songs of a collection; all there are for nil.
    private static func songs(of collection: NSManagedObject?, in context: NSManagedObjectContext) throws -> [NSManagedObjectID] {
        let request = NSFetchRequest<NSManagedObjectID>(entityName: "Song")
        request.resultType = .managedObjectIDResultType
        request.predicate = collection.map { NSPredicate(format: "collection == %@", $0) }
        return try context.fetch(request)
    }

    /// Those that are still in `collection`, when it is one: between two
    /// batches the operator can take a song out of a collection that is being
    /// deleted, and it was deleted all the same.
    private static func rows(_ songs: ArraySlice<NSManagedObjectID>, in collection: NSManagedObjectID?) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "Song")
        request.predicate = collection.map { NSPredicate(format: "SELF IN %@ AND collection == %@", Array(songs), $0) }
            ?? NSPredicate(format: "SELF IN %@", Array(songs))
        return request
    }

    /// Gives the songs of one collection to another: how many, or nil for a
    /// library that has no file. An error in between leaves the batches before
    /// it moved, and the same command moves the rest.
    static func move(from source: UUID, to target: UUID, in container: ModelContainer) throws -> Int? {
        guard let coordinator = try coordinator(of: container) else { return nil }
        var origin: NSManagedObjectID?, destination: NSManagedObjectID?, all: [NSManagedObjectID] = [], moved = 0
        try inContext(of: coordinator) { context in
            guard let from = try collection(source, in: context), let to = try collection(target, in: context) else { return }
            (origin, destination) = (from.objectID, to.objectID)
            all = try songs(of: from, in: context)
        }
        guard let destination else { return 0 }
        for start in stride(from: 0, to: all.count, by: 400) {
            try inContext(of: coordinator) { context in
                let to = context.object(with: destination)
                let songs = try context.fetch(rows(all[start..<min(start + 400, all.count)], in: origin))
                for song in songs { song.setValue(to, forKey: "collection") }
                try context.save()
                moved += songs.count
            }
        }
        return moved
    }

    /// Deletes the songs of a collection, or all of them, with their
    /// arrangements and verses. Batch by batch, `next` is told how many are
    /// deleted, of how many, and says whether to go on. False: it did not; nil:
    /// a library that has no file.
    ///
    /// The batch delete of SwiftData is refused by Core Data as soon as one of
    /// the songs is in a songbook ("mandatory OTO nullify inverse on
    /// Song/songbook"). It took the collection with all that is in it, so none
    /// made from a hymn book could be deleted, nor could the library.
    static func delete(songsOf id: UUID?, in container: ModelContainer, next: (_ deleted: Int, _ of: Int) async -> Bool) async throws -> Bool? {
        guard let coordinator = try coordinator(of: container) else { return nil }
        let (owner, all): (NSManagedObjectID?, [NSManagedObjectID]) = try inContext(of: coordinator) { context in
            guard let id else { return (nil, try songs(of: nil, in: context)) }
            return try collection(id, in: context).map { ($0.objectID, try songs(of: $0, in: context)) } ?? (nil, [])
        }
        var deleted = 0
        for start in stride(from: 0, to: all.count, by: 400) {
            guard await next(deleted, all.count) else { return false }
            deleted += try inContext(of: coordinator) { context in
                let request = rows(all[start..<min(start + 400, all.count)], in: owner)
                request.relationshipKeyPathsForPrefetching = ["versions.sections", "verses"]
                let songs = try context.fetch(request)
                songs.forEach(context.delete)
                try context.save()
                return songs.count
            }
        }
        _ = await next(deleted, all.count)
        return true
    }

    private func note(_ versions: [SongRecord.Version], of song: UUID) {
        guard pages != nil else { return }
        for version in versions {
            let page = KnownSong.Version.page(of: version.source)
            if !page.isEmpty { pages?[page, default: []].insert(song) }
        }
    }

    private func readPages() throws -> [String: Set<UUID>] {
        if let pages { return pages }
        var out: [String: Set<UUID>] = [:]
        let rows = try SQLiteDatabase(url: storeURL, readOnly: true).prepare("select s.ZID, v.ZSOURCE from ZSONGVERSION v join ZSONG s on s.Z_PK = v.ZSONG where v.ZSOURCE like '%://%'")
        while try rows.step() {
            let page = KnownSong.Version.page(of: rows.string(1))
            if !page.isEmpty, let id = rows.uuid(0) { out[page, default: []].insert(id) }
        }
        pages = out
        return out
    }

    func lookalikes(of records: [SongRecord], byPage: Bool) async throws -> [UUID] {
        // The songs the batch before this one wrote have to be found too.
        try await catalog.follow()
        // What an earlier version stored is found as it is there: with the lines
        // that are taken out now, and a presentation by the name of its file,
        // which was its title.
        let files = records.filter { SongRecord.isDeck($0.sourceFile) }.map { SongText.key(($0.sourceFile as NSString).deletingPathExtension) }
        let alike = try await catalog.lookalikes(
            titleKeys: Set(records.map { SongText.key($0.title) } + files), cclis: Set(records.map(\.ccliNumber)),
            digests: Set(records.flatMap { $0.asWritten + $0.versions.compactMap { SongText.digest($0.text) } }))
        guard byPage else { return alike }
        let pages = try readPages()
        return Array(records.reduce(into: Set(alike)) { ids, record in
            for version in record.versions { ids.formUnion(pages[KnownSong.Version.page(of: version.source)] ?? []) }
        })
    }

    func songs(_ ids: [UUID]) throws -> [KnownSong] {
        guard !ids.isEmpty else { return [] }
        let store = try SQLiteDatabase(url: storeURL, readOnly: true)
        let song = try store.prepare("""
        select s.Z_PK, s.ZTITLE, s.ZCCLINUMBER, c.ZNAME, b.ZNAME, s.ZSONGBOOKNUMBER, s.ZTHEMESJSON, s.ZORIGINALVERSIONID, s.ZSOURCEFILE from ZSONG s
        left join ZSONGCOLLECTION c on c.Z_PK = s.ZCOLLECTION left join ZSONGBOOK b on b.Z_PK = s.ZSONGBOOK where s.ZID = ?
        """)
        let sections = try store.prepare("""
        select v.Z_PK, s.ZPLAINTEXT, (length(s.ZLINESJSON) - length(replace(s.ZLINESJSON, '"sym"', ''))) / 5, v.ZID, v.ZKEY, v.ZNAME, s.ZLINESJSON,
            s.ZSECTIONKEY, s.ZTYPE, s.ZLABEL, s.ZREPEATCOUNT, v.ZARRANGEMENTJSON, v.ZDISPLAYTITLE, v.ZSOURCE
        from ZSONGVERSION v left join ZSONGSECTION s on s.ZVERSION = v.Z_PK where v.ZSONG = ?
        order by v.ZORDER, v.Z_PK, s.ZORDER
        """)
        var out: [KnownSong] = []
        for id in ids {
            try song.bind([.blob(id.sqliteBlob)])
            defer { song.reset() }
            guard try song.step() else { continue }
            var versions: [(texts: [String], chords: Int, key: String, name: String, lines: [String], record: SongRecord.Version)] = []
            var current: Int64 = -1, original = 0
            try sections.bind([.int(song.int(0))])
            while try sections.step() {
                if sections.int(0) != current {
                    current = sections.int(0)
                    if sections.uuid(3)?.uuidString == song.string(7) { original = versions.count }
                    versions.append(([], 0, sections.string(4), sections.string(5), [],
                                     SongRecord.Version(displayTitle: sections.string(12), key: sections.string(4), source: sections.string(13), arrangement: tpDecodeJSON(sections.string(11), as: [String].self, fallback: []))))
                }
                guard !sections.isNull(1) else { continue }
                versions[versions.count - 1].texts.append(sections.string(1))
                versions[versions.count - 1].chords += Int(sections.int(2))
                versions[versions.count - 1].lines.append(sections.string(6))
                versions[versions.count - 1].record.sections.append(.init(key: sections.string(7), type: sections.string(8), label: sections.string(9), repeatCount: Int(sections.int(10)), lines: []))
            }
            sections.reset()
            // Of a song with one arrangement too: a file with the words in G and
            // in D is told by it which of the two this one is.
            func harmony(_ lines: [String], _ chords: Int) -> Int64? {
                chords > 0 ? KnownSong.Version.harmony(of: lines.map { tpDecodeJSON($0, as: [SongLine].self, fallback: []) }) : nil
            }
            // Chords and names of parts that an earlier version left among the
            // words: the same file is the same song all the same.
            let title = song.string(1), isDeck = SongRecord.isDeck(song.string(8))
            func tidied(_ texts: [String], _ lines: [String], _ version: SongRecord.Version) -> SongRecord.Version? {
                guard texts.contains(where: { SongRecord.Version.maySayMore($0, isDeck: isDeck) }) || lines.contains(where: WebCode.maySay(json:))
                        || PartNames.mayHoldStanza(zip(version.sections, texts).map { (type: $0.type, text: $1) }) else { return nil }
                var version = version
                for place in lines.indices { version.sections[place].lines = tpDecodeJSON(lines[place], as: [SongLine].self, fallback: []) }
                return version.takeOutWhatIsNotSung(title: version.displayTitle.isEmpty ? title : version.displayTitle, isDeck: isDeck) ? version : nil
            }
            out.append(KnownSong(id: id, title: title, ccli: SongText.ccli(song.string(2)), collection: song.string(3),
                                 book: song.string(4), number: song.string(5),
                                 themes: tpDecodeJSON(song.string(6), as: [String].self, fallback: []),
                                 versions: versions.map {
                                     if var record = tidied($0.texts, $0.lines, $0.record) { record.name = $0.name; return .init(record) }
                                     return .init(sections: $0.texts, chords: $0.chords, harmony: harmony($0.lines, $0.chords), key: $0.key, name: $0.name, source: $0.record.source)
                                 }, original: original))
        }
        return out
    }

    func write(_ changes: [SongChange], collection name: String) throws {
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        context.undoManager = nil
        try context.sync {
            func one(_ entity: String, _ key: String, _ value: CVarArg) throws -> NSManagedObject? {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.predicate = NSPredicate(format: "%K == %@", key, value)
                request.fetchLimit = 1
                return try context.fetch(request).first
            }
            func new(_ entity: String, _ columns: [String: Any], id: UUID = UUID()) -> NSManagedObject {
                let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
                row.setValuesForKeys(columns)
                row.setValue(id, forKey: "id")
                return row
            }
            var books: [String: NSManagedObject] = [:]
            func songbook(_ book: SongRecord.Songbook) throws -> NSManagedObject {
                if let known = books[book.name] { return known }
                let row = try one("Songbook", "name", book.name) ?? new("Songbook", [
                    "name": book.name, "publisher": book.publisher, "language": book.language, "year": book.year])
                books[book.name] = row
                return row
            }
            var targets: [String: NSManagedObject] = [:]
            func collection(_ name: String) throws -> NSManagedObject {
                if let target = targets[name] { return target }
                let row = try one("SongCollection", "name", name) ?? new("SongCollection", [
                    "name": name, "collectionDescription": "", "sourceFormat": "mixed", "importDate": Date.now])
                targets[name] = row
                return row
            }
            var made: [UUID: NSManagedObject] = [:]
            func song(_ id: UUID) throws -> NSManagedObject? { try made[id] ?? one("Song", "id", id as NSUUID) }

            func ordered(_ relation: String, of owner: NSManagedObject) -> [NSManagedObject] { owner.ordered(relation) }
            func setSections(of version: NSManagedObject, _ sections: [SongRecord.Section]) {
                version.setRows("sections", of: "SongSection", sections.enumerated().map { $1.columns(order: $0) })
            }
            func setFacts(of song: NSManagedObject, _ record: SongRecord) throws {
                song.setValuesForKeys(record.columns())
                song.setValue(try record.songbook.map(songbook), forKey: "songbook")
            }
            func add(_ version: SongRecord.Version, to song: NSManagedObject, at order: Int) -> NSManagedObject {
                let row = new("SongVersion", version.columns(order: order))
                row.setValue(song, forKey: "song")
                setSections(of: row, version.sections)
                return row
            }
            func isOriginal(_ version: NSManagedObject, of song: NSManagedObject) -> Bool { song.isOriginal(version) }
            func setOriginal(_ version: NSManagedObject?, of song: NSManagedObject) {
                song.setValue((version?.value(forKey: "id") as? UUID)?.uuidString ?? "", forKey: "originalVersionID")
            }
            func fill(_ song: NSManagedObject, with record: SongRecord) throws {
                try setFacts(of: song, record)
                let rows = record.versions.enumerated().map { add($1, to: song, at: $0) }
                setOriginal(rows[record.original], of: song)
                song.setVerses(record.versions[record.original].sections.map { ($0.label, $0.type, $0.plainText) })
            }
            func replace(_ song: NSManagedObject, with record: SongRecord, at places: [Int?], isSong: Bool) throws {
                let rows = ordered("versions", of: song), isWhole = Set(places.compactMap { $0 }).count == rows.count
                let shown = rows.firstIndex { isOriginal($0, of: song) } ?? 0, merged = record.versionsForMerging()
                var next = nextOrder(of: rows), keepsChords = false, had: SongRecord?
                if isSong, rows.indices.contains(shown) {
                    _ = song.takeOutWhatIsNotSung(from: rows[shown])
                    had = song.songFacts().told(by: rows[shown].arrangement())
                } else if isSong {
                    had = song.songFacts()
                }
                for index in record.versions.indices {
                    // What the file says of ITS song is told by an arrangement
                    // here, but not by the one that is the song here.
                    var version = isSong || places[index] == shown ? record.versions[index] : merged[index]
                    let row: NSManagedObject
                    if let place = places[index] {
                        row = rows[place]
                        // It was compared without what is not sung.
                        _ = song.takeOutWhatIsNotSung(from: row)
                        var part = record
                        part.versions[index] = version
                        version = part.version(at: index, over: row.arrangement(), of: index == record.original ? had : nil)
                        if index == record.original, part.versions[index].chordCount == 0, version.chordCount > 0 { keepsChords = true }
                        var columns = version.columns(order: place)
                        // Its place is the library's, and mostly its name.
                        columns["order"] = nil
                        if !isWhole || !SongVersion.isGiven(version.name) { columns["name"] = nil }
                        row.setValuesForKeys(columns)
                        setSections(of: row, version.sections)
                    } else {
                        row = add(version.named(at: next), to: song, at: next)
                        next += 1
                    }
                    if isSong, index == record.original { setOriginal(row, of: song) }
                }
                if let had { try setFacts(of: song, record.keeping(had, chorded: keepsChords)) }
                song.flattenSong()
            }
            func nextOrder(of versions: [NSManagedObject]) -> Int { (versions.last?.value(forKey: "order") as? Int ?? -1) + 1 }
            /// More to find it by, without reading what it has.
            func addSearchText(_ words: String, to song: NSManagedObject) {
                song.setValue((song.value(forKey: "searchText") as? String ?? "") + " " + words.lowercased(), forKey: "searchText")
            }
            func addTheme(_ theme: String, to row: NSManagedObject) {
                let themes = tpDecodeJSON(row.value(forKey: "themesJSON") as? String ?? "[]", as: [String].self, fallback: [])
                if !themes.contains(theme) { row.setValue(tpEncodeJSON(themes + [theme], fallback: "[]"), forKey: "themesJSON") }
            }

            func setNumber(_ number: String, of song: NSManagedObject) {
                guard !number.isEmpty else { return }
                song.setValue(number, forKey: "songbookNumber")
                addSearchText(number, to: song)
                if (song.value(forKey: "songNumber") as? String ?? "").isEmpty { song.setValue(number, forKey: "songNumber") }
            }

            for change in changes {
                switch change {
                case .add(let id, let record), .replace(let id, let record, _, _): note(record.versions, of: id)
                case .append(let id, let versions): note(versions, of: id)
                case .place, .setChords: break
                }
                switch change {
                case .add(let id, let record):
                    let row = new("Song", ["modifiedDate": Date.now, "editLogJSON": "[]", "originalVersionID": ""], id: id)
                    row.setValue(try collection(record.collection ?? name), forKey: "collection")
                    try fill(row, with: record)
                    made[id] = row
                case .append(let id, let added):
                    guard let song = try song(id) else { continue }
                    let base = nextOrder(of: ordered("versions", of: song))
                    for (offset, version) in added.enumerated() {
                        _ = add(version.named(at: base + offset), to: song, at: base + offset)
                        addSearchText(version.searchText, to: song)
                    }
                    song.setValue(Date.now, forKey: "modifiedDate")
                case .replace(let id, let record, let places, let isSong):
                    guard let song = try song(id) else { continue }
                    try replace(song, with: record, at: places, isSong: isSong)
                    song.setValue(Date.now, forKey: "modifiedDate")
                case .place(let id, let place):
                    guard let song = try song(id) else { continue }
                    switch place {
                    case .book(let book, let number):
                        song.setValue(try songbook(book), forKey: "songbook")
                        setNumber(number, of: song)
                    case .number(let number): setNumber(number, of: song)
                    case .also(let theme):
                        addTheme(theme, to: song)
                        addSearchText(theme, to: song)
                        // The original speaks for the song once it has themes
                        // of its own, as after an edit: the next one took this
                        // away again.
                        if let original = ordered("versions", of: song).first(where: { isOriginal($0, of: song) }),
                           (original.value(forKey: "themesJSON") as? String ?? "[]") != "[]" { addTheme(theme, to: original) }
                    }
                    song.setValue(Date.now, forKey: "modifiedDate")
                case .setChords(let id, let index, let source):
                    guard let song = try song(id) else { continue }
                    let rows = ordered("versions", of: song)
                    guard rows.indices.contains(index) else { continue }
                    // It was compared without what is not sung.
                    var isLonger = song.takeOutWhatIsNotSung(from: rows[index])
                    let sections = ordered("sections", of: rows[index])
                    guard sections.count == source.sections.count else { continue }
                    for (section, chorded) in zip(sections, source.sections) {
                        let here = tpDecodeJSON(section.value(forKey: "linesJSON") as? String ?? "[]", as: [SongLine].self, fallback: [])
                        let lines = SongLineEditing.puttingChords(of: chorded.lines, on: here), text = lines.map(\.text).joined(separator: "\n")
                        section.setValue(tpEncodeJSON(lines, fallback: "[]"), forKey: "linesJSON")
                        // A line of chords alone is a line more.
                        if section.value(forKey: "plainText") as? String != text { section.setValue(text, forKey: "plainText"); isLonger = true }
                    }
                    if isLonger { song.flattenSong() }
                    let isSong = isOriginal(rows[index], of: song)
                    func isEmpty(_ row: NSManagedObject, _ key: String) -> Bool { (row.value(forKey: key) as? String ?? "").isEmpty }
                    if !source.key.isEmpty {
                        // Another key than the song's is one of its own facts.
                        if !isSong, song.value(forKey: "key") as? String != source.key { rows[index].setValue(true, forKey: "overridesMetadata") }
                        rows[index].setValue(source.key, forKey: "key")
                        if isSong { song.setValue(source.key, forKey: "key") }
                    }
                    if source.capo > 0 { rows[index].setValue(source.capo, forKey: "capo") }
                    if isEmpty(rows[index], "timeSignature") { rows[index].setValue(source.timeSignature, forKey: "timeSignature") }
                    if isEmpty(rows[index], "tempo") { rows[index].setValue(source.tempo, forKey: "tempo") }
                    if isSong, isEmpty(song, "tempo") { song.setValue(source.tempo, forKey: "tempo") }
                    // The number the catalogue watches is the song's own row's.
                    song.setValue(Date.now, forKey: "modifiedDate")
                }
            }
            try context.save()
        }
    }
}

// MARK: - In memory

nonisolated final class ModelSongLibrary: SongLibrary {
    private let context: ModelContext

    init(context: ModelContext) { self.context = context }

    func lookalikes(of records: [SongRecord], byPage: Bool) async throws -> [UUID] {
        // A library in memory is small: every song is a candidate.
        try context.fetch(FetchDescriptor<Song>()).map(\.id)
    }

    func songs(_ ids: [UUID]) throws -> [KnownSong] {
        try ids.compactMap { id in
            try song(id).map { song in
                KnownSong(id: id, title: song.title, ccli: SongText.ccli(song.ccliNumber), collection: song.collection?.name ?? "",
                          book: song.songbook?.name ?? "", number: song.songbookNumber, themes: song.themes,
                          versions: song.sortedVersions.map { version in
                    var record = SongRecord.Version(version)
                    _ = record.takeOutWhatIsNotSung(title: record.displayTitle.isEmpty ? song.title : record.displayTitle, isDeck: SongRecord.isDeck(song.sourceFile))
                    return .init(sections: record.sections.map(\.plainText), chords: record.chordCount, source: record.source)
                }, original: song.sortedVersions.firstIndex { $0.id.uuidString == song.originalVersionID } ?? 0)
            }
        }
    }

    private func song(_ id: UUID) throws -> Song? {
        var descriptor = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func write(_ changes: [SongChange], collection name: String) throws {
        do {
            for change in changes {
                switch change {
                case .add(let id, let record):
                    let row = Song(title: record.title)
                    row.id = id
                    context.insert(row)
                    row.collection = try collection(record.collection ?? name)
                    row.fill(with: record, in: context)
                case .append(let id, let added):
                    guard let song = try song(id) else { continue }
                    let base = (song.sortedVersions.last?.order ?? -1) + 1
                    for (offset, version) in added.enumerated() {
                        SongVersion(version.named(at: base + offset), order: base + offset).song = song
                        song.searchText += " " + version.searchText.lowercased()
                    }
                    song.modifiedDate = .now
                case .replace(let id, let record, let places, let isSong):
                    try song(id)?.replace(with: record, at: places, isSong: isSong, in: context)
                case .place(let id, let place):
                    try song(id)?.add(place, in: context)
                case .setChords(let id, let index, let source):
                    guard let song = try song(id), song.sortedVersions.indices.contains(index) else { continue }
                    let row = song.sortedVersions[index], isOriginal = row.id.uuidString == song.originalVersionID
                    var record = SongRecord.Version(row)
                    if record.takeOutWhatIsNotSung(title: record.displayTitle.isEmpty ? song.title : record.displayTitle, isDeck: SongRecord.isDeck(song.sourceFile)) { row.put(record, in: context) }
                    let sections = row.sortedSections
                    guard sections.count == source.sections.count else { continue }
                    for (section, chorded) in zip(sections, source.sections) {
                        section.lines = SongLineEditing.puttingChords(of: chorded.lines, on: section.lines)
                    }
                    song.rebuildFlattenedCache(in: context)
                    if !source.key.isEmpty {
                        if !isOriginal, song.key != source.key { row.overridesMetadata = true }
                        row.key = source.key
                        if isOriginal { song.key = source.key }
                    }
                    if source.capo > 0 { row.capo = source.capo }
                    if row.timeSignature.isEmpty { row.timeSignature = source.timeSignature }
                    if row.tempo.isEmpty { row.tempo = source.tempo }
                    if isOriginal, song.tempo.isEmpty { song.tempo = source.tempo }
                    song.modifiedDate = .now
                }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func collection(_ name: String) throws -> SongCollection {
        if let known = try context.fetch(FetchDescriptor<SongCollection>(predicate: #Predicate { $0.name == name })).first { return known }
        let made = SongCollection(name: name, sourceFormat: "mixed")
        context.insert(made)
        return made
    }
}

private nonisolated extension SongRecord.Version {
    init(_ row: SongVersion) {
        self.init(name: row.name, displayTitle: row.displayTitle, key: row.key, copyright: row.copyright, notes: row.notes, arrangement: row.arrangement, capo: row.capo)
        sections = row.sortedSections.map { .init(key: $0.sectionKey, type: $0.type, label: $0.label, repeatCount: $0.repeatCount, lines: $0.lines) }
    }
}

nonisolated extension SongVersion {
    convenience init(_ record: SongRecord.Version, order: Int) {
        self.init(name: record.name, order: order)
        fill(with: record)
        add(record.sections)
    }

    /// All that it holds, its words as they are sung.
    fileprivate func arrangementRecord() -> SongRecord.Version {
        var out = SongRecord.Version(self)
        _ = out.takeOutWhatIsNotSung(title: displayTitle.isEmpty ? song?.title ?? "" : displayTitle, isDeck: SongRecord.isDeck(song?.sourceFile ?? ""))
        (out.author, out.language, out.tempo, out.timeSignature, out.ccliNumber, out.source) = (author, language, tempo, timeSignature, ccliNumber, source)
        (out.repeatStyle, out.authorWords, out.authorMusic, out.authorTranslation, out.style) = (repeatStyle, authorWords, authorMusic, authorTranslation, style)
        (out.songbookName, out.songbookNumber, out.titles, out.themes, out.overridesMetadata) = (songbookName, songbookNumber, titles, themes, overridesMetadata)
        return out
    }

    fileprivate func add(_ sections: [SongRecord.Section]) {
        for (index, section) in sections.enumerated() {
            SongSection(sectionKey: section.key, type: section.type, label: section.label, order: index,
                        repeatCount: section.repeatCount, lines: section.lines).version = self
        }
    }

    /// The words, and what was read beside them.
    fileprivate func put(_ record: SongRecord.Version, in context: ModelContext) {
        let old = sections
        sections = []
        for section in old { context.delete(section) }
        add(record.sections)
        (capo, key, copyright, notes, arrangementJSON) = (record.capo, record.key, record.copyright, record.notes, tpEncodeJSON(record.arrangement, fallback: "[]"))
    }

    /// The facts: everything but its name, its place and its sections.
    fileprivate func fill(with record: SongRecord.Version) {
        language = record.language
        key = record.key
        capo = record.capo
        tempo = record.tempo
        timeSignature = record.timeSignature
        copyright = record.copyright
        ccliNumber = record.ccliNumber
        source = record.source
        displayTitle = record.displayTitle
        author = record.author
        titlesJSON = tpEncodeJSON(record.titles, fallback: "[]")
        authorWords = record.authorWords
        authorMusic = record.authorMusic
        authorTranslation = record.authorTranslation
        style = record.style
        songbookNumber = record.songbookNumber
        themesJSON = tpEncodeJSON(record.themes, fallback: "[]")
        notes = record.notes
        songbookName = record.songbookName
        repeatStyle = record.repeatStyle
        overridesMetadata = record.overridesMetadata
        arrangementJSON = tpEncodeJSON(record.arrangement, fallback: "[]")
    }
}

nonisolated extension Song {
    /// Gives the song this content: every field, and new arrangements in place
    /// of the ones it has. They take over the ids in order, as in the stored
    /// library: sessions point at an arrangement by its id.
    func fill(with record: SongRecord, in context: ModelContext) {
        setFacts(record, in: context)

        // DETACH first: a deleted object stays in the relationship until the
        // save, and everything below reads `versions` — the original could
        // otherwise resolve to the version being deleted, which is what
        // happened when a revert reused its id.
        let oldVersions = sortedVersions, ids = oldVersions.map(\.id)
        versions = []
        for version in oldVersions { context.delete(version) }
        let made = record.versions.enumerated().map { SongVersion($1, order: $0) }
        for (version, id) in zip(made, ids) { version.id = id }
        for version in made { version.song = self }
        originalVersionID = made.indices.contains(record.original) ? made[record.original].id.uuidString : ""
        rebuildFlattenedCache(in: context)
    }

    /// As the stored library's `replace`.
    func replace(with record: SongRecord, at places: [Int?], isSong: Bool, in context: ModelContext) {
        let rows = sortedVersions, isWhole = Set(places.compactMap { $0 }).count == rows.count
        let shown = rows.firstIndex { $0.id.uuidString == originalVersionID } ?? 0, merged = record.versionsForMerging()
        var next = (rows.last?.order ?? -1) + 1, keepsChords = false
        let facts = isSong && rows.indices.contains(shown) ? songFacts().told(by: rows[shown].arrangementRecord()) : isSong ? songFacts() : nil
        for index in record.versions.indices {
            var version = isSong || places[index] == shown ? record.versions[index] : merged[index]
            let row: SongVersion
            if let place = places[index] {
                row = rows[place]
                let old = row.sections
                var part = record
                part.versions[index] = version
                version = part.version(at: index, over: row.arrangementRecord(), of: index == record.original ? facts : nil)
                if index == record.original, part.versions[index].chordCount == 0, version.chordCount > 0 { keepsChords = true }
                row.fill(with: version)
                if isWhole, SongVersion.isGiven(version.name) { row.name = version.name }
                row.sections = []
                for section in old { context.delete(section) }
                row.add(version.sections)
            } else {
                row = SongVersion(version.named(at: next), order: next)
                row.song = self
                next += 1
            }
            if isSong, index == record.original { originalVersionID = row.id.uuidString }
        }
        if let facts { setFacts(record.keeping(facts, chorded: keepsChords), in: context) }
        rebuildFlattenedCache(in: context)
        modifiedDate = .now
    }

    private func songFacts() -> SongRecord {
        var out = SongRecord()
        (out.author, out.copyright, out.ccliNumber, out.key, out.tempo, out.songNumber, out.tags) = (author, copyright, ccliNumber, key, tempo, songNumber, tags)
        (out.titles, out.themes, out.language, out.style, out.notes) = (titles, themes, language, style, notes)
        (out.authorWords, out.authorMusic, out.authorTranslation, out.mediaJSON, out.extensionsJSON) = (authorWords, authorMusic, authorTranslation, mediaJSON, extensionsJSON)
        return out
    }

    private func setFacts(_ record: SongRecord, in context: ModelContext) {
        title = record.title
        author = record.author
        copyright = record.copyright
        ccliNumber = record.ccliNumber
        key = record.key
        tempo = record.tempo
        songNumber = record.songNumber
        tags = record.tags
        titlesJSON = tpEncodeJSON(record.titles, fallback: "[]")
        language = record.language
        themesJSON = tpEncodeJSON(record.themes, fallback: "[]")
        style = record.style
        songbookNumber = record.songbookNumber
        authorWords = record.authorWords
        authorMusic = record.authorMusic
        authorTranslation = record.authorTranslation
        notes = record.notes
        verified = record.verified
        if !record.sourceFile.isEmpty { sourceFile = record.sourceFile }
        extensionsJSON = record.extensionsJSON
        mediaJSON = record.mediaJSON
        songbook = record.songbook.map { Self.stored($0, in: context) }
    }

    private static func stored(_ book: SongRecord.Songbook, in context: ModelContext) -> Songbook {
        let name = book.name
        if let known = (try? context.fetch(FetchDescriptor<Songbook>(predicate: #Predicate { $0.name == name })))?.first { return known }
        let made = Songbook(name: book.name, publisher: book.publisher, language: book.language, year: book.year)
        context.insert(made)
        return made
    }

    fileprivate func add(_ place: SongPlace, in context: ModelContext) {
        switch place {
        case .book(let book, let number):
            songbook = Self.stored(book, in: context)
            if !number.isEmpty { songbookNumber = number }
        case .number(let number): songbookNumber = number
        case .also(let theme):
            themesJSON = tpEncodeJSON(themes + [theme], fallback: "[]")
            if let original = activeVersion, !original.themes.isEmpty, !original.themes.contains(theme) { original.themes += [theme] }
        }
        if songNumber.isEmpty { songNumber = songbookNumber }
        rebuildFlattenedCache(in: context)
        modifiedDate = .now
    }
}

// MARK: - Rows that have an order

nonisolated extension NSManagedObject {
    func ordered(_ relation: String) -> [NSManagedObject] {
        // Of two with one number the older first, as `songs(_:)` reads them.
        func number(_ row: NSManagedObject) -> Int { Int(row.objectID.uriRepresentation().lastPathComponent.dropFirst()) ?? .max }
        // One that was deleted stays in the relation until the next save, and
        // came back into the words from there.
        let rows = (value(forKey: relation) as? Set<NSManagedObject> ?? []).filter { !$0.isDeleted }
        let numbered = rows.map { (row: $0, order: $0.value(forKey: "order") as? Int ?? 0) }
        return numbered.sorted { $0.order == $1.order ? number($0.row) < number($1.row) : $0.order < $1.order }.map(\.row)
    }

    /// `relation` holds these rows afterwards; the ones it has are written over
    /// in order.
    @discardableResult
    func setRows(_ relation: String, of entity: String, _ columns: [[String: Any]]) -> [NSManagedObject] {
        guard let context = managedObjectContext else { return [] }
        let old = ordered(relation)
        for extra in old.dropFirst(columns.count) { context.delete(extra) }
        let rows = columns.enumerated().map { index, columns in
            if old.indices.contains(index) { old[index].setValuesForKeys(columns); return old[index] }
            let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
            row.setValuesForKeys(columns)
            row.setValue(UUID(), forKey: "id")
            return row
        }
        setValue(NSSet(array: rows), forKey: relation)
        return rows
    }

    private func text(_ key: String) -> String { value(forKey: key) as? String ?? "" }

    // MARK: Of a song

    func isOriginal(_ version: NSManagedObject) -> Bool { (version.value(forKey: "id") as? UUID)?.uuidString == value(forKey: "originalVersionID") as? String }

    /// The flattened copy of the original, which the projector, sessions and
    /// the index read.
    func setVerses(_ sections: [(label: String, type: String, text: String)]) {
        setRows("verses", of: "SongVerse", sections.enumerated().map { order, section in
            ["label": section.label, "verseType": section.type, "text": section.text, "order": order]
        })
    }

    /// The flattened copy and the search text, from what the rows say now, as
    /// `Song.rebuildFlattenedCache` makes them. Words were only ever added here:
    /// a line corrected in an arrangement was found by its old words, and not by
    /// the new ones.
    func flattenSong() {
        func list(_ key: String) -> [String] { tpDecodeJSON(text(key), as: [String].self, fallback: []) }
        let rows = ordered("versions"), title = text("title"), author = text("author")
        if let original = rows.first(where: isOriginal) ?? rows.first {
            setVerses(original.ordered("sections").map { ($0.text("label"), $0.text("type"), $0.text("plainText")) })
        }
        var lyrics = rows.flatMap { $0.ordered("sections").map { $0.text("plainText") } }.filter { !$0.isEmpty }
        if lyrics.isEmpty { lyrics = ordered("verses").map { $0.text("text") } }
        lyrics += rows.flatMap { [$0.text("author"), $0.text("songbookNumber")] }.filter { !$0.isEmpty && $0 != author }
        setValue(Song.makeSearchText(
            title: title, titles: list("titlesJSON") + rows.map { $0.text("displayTitle") }.filter { !$0.isEmpty && $0 != title },
            author: author, authorWords: text("authorWords"), songNumber: text("songNumber"), songbookNumber: text("songbookNumber"),
            themes: list("themesJSON"), lyrics: lyrics.joined(separator: " ")), forKey: "searchText")
    }

    /// Chords, names of parts and credits among the words of its arrangements
    /// (`SongRecord.Version`), the original's first: the others say only what
    /// that one does not. True when there were any: then the flattened copy has
    /// to be made again.
    func takeOutWhatIsNotSung() -> Bool {
        let rows = ordered("versions"), original = rows.first(where: isOriginal) ?? rows.first
        return (rows.filter { $0 == original } + rows.filter { $0 != original }).map { takeOutWhatIsNotSung(from: $0) }.contains(true)
    }

    /// The same for one of them.
    func takeOutWhatIsNotSung(from version: NSManagedObject) -> Bool {
        let isDeck = SongRecord.isDeck(text("sourceFile")), parts = version.ordered("sections")
        guard parts.contains(where: { SongRecord.Version.maySayMore($0.text("plainText"), isDeck: isDeck) || WebCode.maySay(json: $0.text("linesJSON")) })
                || PartNames.mayHoldStanza(parts.map { (type: $0.text("type"), text: $0.text("plainText")) }) else { return false }
        var record = version.facts()
        record.arrangement = tpDecodeJSON(version.text("arrangementJSON"), as: [String].self, fallback: [])
        record.sections = parts.map {
            SongRecord.Section(key: $0.text("sectionKey"), type: $0.text("type"), label: $0.text("label"), repeatCount: $0.value(forKey: "repeatCount") as? Int ?? 1,
                               lines: tpDecodeJSON($0.text("linesJSON"), as: [SongLine].self, fallback: []))
        }
        let rows = ordered("versions"), original = rows.first(where: isOriginal) ?? rows.first, other = original == version ? nil : original?.facts()
        var told = SongRecord.Told(notes: text("notes"), copyright: text("copyright"), key: text("key"), capo: other?.capo ?? 0)
        guard record.takeOutWhatIsNotSung(title: text("title"), told: &told, original: other, isDeck: isDeck) else { return false }
        version.setRows("sections", of: "SongSection", record.sections.enumerated().map { $1.columns(order: $0) })
        version.setValuesForKeys(Dictionary(uniqueKeysWithValues: Self.factKeys.map { ($0.key, record[keyPath: $0.value]) }))
        version.setValuesForKeys(["capo": record.capo, "overridesMetadata": record.overridesMetadata, "themesJSON": tpEncodeJSON(record.themes, fallback: "[]"),
                                  "arrangementJSON": tpEncodeJSON(record.arrangement, fallback: "[]")])
        setValuesForKeys(["notes": told.notes, "copyright": told.copyright, "key": told.key])
        return true
    }

    /// What it says of itself, without its arrangements.
    fileprivate func songFacts() -> SongRecord {
        func list(_ key: String) -> [String] { tpDecodeJSON(text(key), as: [String].self, fallback: []) }
        var out = SongRecord()
        let fields: [String: WritableKeyPath<SongRecord, String>] = [
            "author": \.author, "copyright": \.copyright, "ccliNumber": \.ccliNumber, "key": \.key, "tempo": \.tempo, "songNumber": \.songNumber, "tags": \.tags,
            "language": \.language, "style": \.style, "authorWords": \.authorWords, "authorMusic": \.authorMusic, "authorTranslation": \.authorTranslation,
            "notes": \.notes, "mediaJSON": \.mediaJSON, "extensionsJSON": \.extensionsJSON]
        for (key, field) in fields { out[keyPath: field] = text(key) }
        (out.titles, out.themes) = (list("titlesJSON"), list("themesJSON"))
        return out
    }

    // MARK: Of an arrangement

    /// All that it holds.
    fileprivate func arrangement() -> SongRecord.Version {
        var out = facts()
        (out.name, out.source, out.titles) = (text("name"), text("source"), tpDecodeJSON(text("titlesJSON"), as: [String].self, fallback: []))
        out.arrangement = tpDecodeJSON(text("arrangementJSON"), as: [String].self, fallback: [])
        out.sections = ordered("sections").map {
            SongRecord.Section(key: $0.text("sectionKey"), type: $0.text("type"), label: $0.text("label"), repeatCount: $0.value(forKey: "repeatCount") as? Int ?? 1,
                               lines: tpDecodeJSON($0.text("linesJSON"), as: [SongLine].self, fallback: []))
        }
        return out
    }

    private static var factKeys: [String: WritableKeyPath<SongRecord.Version, String>] {
        ["displayTitle": \.displayTitle, "author": \.author, "language": \.language, "key": \.key, "tempo": \.tempo, "timeSignature": \.timeSignature,
         "copyright": \.copyright, "ccliNumber": \.ccliNumber, "repeatStyle": \.repeatStyle, "authorWords": \.authorWords, "authorMusic": \.authorMusic,
         "authorTranslation": \.authorTranslation, "style": \.style, "songbookNumber": \.songbookNumber, "songbookName": \.songbookName, "notes": \.notes]
    }

    /// What it says of itself, without its words.
    private func facts() -> SongRecord.Version {
        var out = SongRecord.Version(themes: tpDecodeJSON(text("themesJSON"), as: [String].self, fallback: []), capo: value(forKey: "capo") as? Int ?? 0,
                                     overridesMetadata: value(forKey: "overridesMetadata") as? Bool ?? false)
        for (key, path) in Self.factKeys { out[keyPath: path] = text(key) }
        return out
    }
}
