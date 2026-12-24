//
//  LetterCorrection.swift
//  TopPresenter
//
//  `RomanianLetters` for what is in the library already: songs, their books
//  and collections, and Bibles. The rows that have an old letter are found with
//  SQL, and only those are read and written, so a second run finds nothing to
//  do and one that was stopped goes on where it was.
//

import CoreData
import SwiftData

nonisolated struct LetterCorrection {
    struct Outcome: Sendable, Equatable { var songs = 0, bibles = 0, wasCancelled = false }

    private let coordinator: NSPersistentStoreCoordinator
    private let store: URL, identifier: String

    init(container: ModelContainer) throws {
        coordinator = try SwiftDataModelBridge.coordinator(for: container)
        guard let first = coordinator.persistentStores.first, let url = first.url, let id = first.identifier else {
            throw SwiftDataModelBridge.StoreAccessError.inMemoryStore
        }
        (store, identifier) = (url, id)
    }

    /// ş, ţ, and an s or a t with its mark beside it.
    private static let marks = "[şţŞŢ\u{326}\u{327}]", all = "[şţŞŢ\u{326}\u{327}ãÃǎǍþÞºª]"

    private static func has(_ columns: [String], _ letters: String) -> String {
        columns.map { "ifnull(\($0), '') glob '*\(letters)*'" }.joined(separator: " or ")
    }

    private func keys(_ sql: String, _ values: [SQLiteDatabase.Value] = []) throws -> [Int64] {
        var keys: [Int64] = []
        try SQLiteDatabase(url: store, readOnly: true).each(sql, values) { keys.append($0.int(0)) }
        return keys
    }

    private func rows(_ entity: String, _ keys: some Sequence<Int64>, in context: NSManagedObjectContext) throws -> [NSManagedObject] {
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        request.predicate = NSPredicate(format: "SELF IN %@", keys.compactMap { key in
            URL(string: "x-coredata://\(identifier)/\(entity)/p\(key)").flatMap(coordinator.managedObjectID(forURIRepresentation:))
        })
        request.returnsObjectsAsFaults = false
        return try context.fetch(request)
    }

    /// In a context of its own, or the rows of all batches would stay in one.
    private func save<T>(_ work: (NSManagedObjectContext) throws -> T) throws -> T {
        try autoreleasepool {
            let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
            context.undoManager = nil
            return try context.sync {
                let result = try work(context)
                if context.hasChanges { try context.save() }
                return result
            }
        }
    }

    /// Only what is different: a value set is a value saved. True when one was.
    @discardableResult
    private static func correct(_ row: NSManagedObject, _ fields: [String], _ letters: RomanianLetters) -> Bool {
        var isChanged = false
        for field in fields {
            guard let old = row.value(forKey: field) as? String else { continue }
            let new = letters(old)
            if !new.utf8.elementsEqual(old.utf8) { row.setValue(new, forKey: field); isChanged = true }
        }
        return isChanged
    }

    private static func text(_ row: NSManagedObject, _ field: String) -> String { row.value(forKey: field) as? String ?? "" }
    private static func many(_ row: NSManagedObject, _ field: String) -> Set<NSManagedObject> { row.value(forKey: field) as? Set<NSManagedObject> ?? [] }

    // MARK: Songs

    private static let ofSong = ["title", "author", "copyright", "tags", "titlesJSON", "themesJSON", "style", "authorWords", "authorMusic",
                                 "authorTranslation", "notes", "searchText"]
    private static let ofVersion = ["name", "displayTitle", "author", "copyright", "source", "titlesJSON", "themesJSON", "style", "authorWords",
                                    "authorMusic", "authorTranslation", "songbookName", "notes"]

    /// Those that are open in an editor stay: its Done writes over them.
    func songs(next: (Double) async -> Bool) async throws -> (count: Int, isDone: Bool) {
        func columns(_ names: [String], _ table: String) -> [String] { names.map { "\(table).Z\($0.uppercased())" } }
        func query(_ letters: String, _ condition: String) -> String {
            """
            select s.Z_PK from ZSONG s where \(condition) and (\(Self.has(columns(Self.ofSong, "s"), letters))
            or exists (select 1 from ZSONGVERSE t where t.ZSONG = s.Z_PK and (\(Self.has(columns(["text", "label"], "t"), letters))))
            or exists (select 1 from ZSONGVERSION v where v.ZSONG = s.Z_PK and (\(Self.has(columns(Self.ofVersion, "v"), letters))
            or exists (select 1 from ZSONGSECTION p where p.ZVERSION = v.Z_PK and (\(Self.has(columns(["label", "linesJSON"], "p"), letters)))))))
            """
        }
        let found = try keys(query(Self.all, "s.ZLANGUAGE like 'ro%'") + " union " + query(Self.marks, "s.ZLANGUAGE not like 'ro%'"))
        var count = 0
        for start in stride(from: 0, to: found.count, by: 200) {
            guard await next(Double(start) / Double(found.count)) else { return (count, false) }
            let edited = SongEditing.open
            count += try save { context in
                try rows("Song", found[start..<min(start + 200, found.count)], in: context).count { song in
                    if let id = song.value(forKey: "id") as? UUID, edited.contains(id) { return false }
                    return Self.correct(song: song)
                }
            }
        }
        return (count, true)
    }

    private static func correct(song: NSManagedObject) -> Bool {
        let versions = many(song, "versions"), sections = versions.map { many($0, "sections") }, language = text(song, "language")
        let sample = sections.joined().map { text($0, "plainText") }.joined(separator: "\n")
        let letters = RomanianLetters(language: language, sample: sample)
        var isChanged = correct(song, ofSong, letters)
        for verse in many(song, "verses") where correct(verse, ["text", "label"], letters) { isChanged = true }
        for (version, sections) in zip(versions, sections) {
            let own = text(version, "language"), letters = own.isEmpty ? letters : RomanianLetters(language: own, sample: sample)
            if correct(version, ofVersion, letters) { isChanged = true }
            for section in sections {
                if correct(section, ["plainText", "label"], letters) { isChanged = true }
                // Its translations are in other languages.
                let lines = tpDecodeJSON(text(section, "linesJSON"), as: [SongLine].self, fallback: []), new = letters.lines(lines)
                if !zip(lines, new).allSatisfy({ $0.text.utf8.elementsEqual($1.text.utf8) && $0.translations.values.joined().utf8.elementsEqual($1.translations.values.joined().utf8) }) {
                    section.setValue(tpEncodeJSON(new, fallback: "[]"), forKey: "linesJSON")
                    isChanged = true
                }
            }
        }
        return isChanged
    }

    /// The songs of a book that is here under both spellings go into the one
    /// with the letters of today: imported since, it has the same songs' others.
    func booksAndCollections() throws {
        try save { context in
            let letters = RomanianLetters(language: "")
            for entity in ["Songbook", "SongCollection"] {
                let all = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: entity))
                var names = Dictionary(all.map { (Self.text($0, "name"), $0) }, uniquingKeysWith: { first, _ in first })
                for row in all {
                    let old = Self.text(row, "name"), new = letters(old)
                    Self.correct(row, entity == "Songbook" ? ["publisher"] : ["collectionDescription"], letters)
                    guard !new.utf8.elementsEqual(old.utf8) else { continue }
                    // Two collections are the operator's to put together.
                    guard let other = names[new] else { row.setValue(new, forKey: "name"); names[new] = row; continue }
                    guard entity == "Songbook" else { continue }
                    for song in Self.many(row, "songs") { song.setValue(other, forKey: "songbook") }
                    context.delete(row)
                }
            }
        }
    }

    // MARK: Bibles

    struct Bible: Sendable { var key: Int64, name: String, language: String }

    func bibles() throws -> [Bible] {
        var out: [Bible] = []
        try SQLiteDatabase(url: store, readOnly: true).each("select Z_PK, ZNAME, ZLANGUAGE from ZBIBLEMODULE order by ZNAME") {
            out.append(Bible(key: $0.int(0), name: $0.string(1), language: $0.string(2)))
        }
        return out
    }

    /// True when something in it was changed; nil when Stop came first.
    func correct(_ bible: Bible, next: (Double) async -> Bool) async throws -> Bool? {
        let letters = RomanianLetters(language: bible.language), beside = RomanianLetters(language: bible.language, sample: "ão")
        let pattern = BibleLanguageDetection.normalize(bible.language) == "ro" ? Self.all : Self.marks
        let verses = try keys("""
            select v.Z_PK from ZBIBLEBOOK b join ZBIBLECHAPTER c on c.ZBOOK = b.Z_PK join ZBIBLEVERSE v on v.ZCHAPTER = c.Z_PK
            where b.ZMODULE = ? and (\(Self.has(["v.ZTEXT", "v.ZRUNSJSON", "v.ZGLOSS"], pattern)) or \(Self.has(["v.ZFOOTNOTESJSON"], Self.marks)))
            """, [.int(bible.key)])
        let chapters = try keys("""
            select c.Z_PK from ZBIBLEBOOK b join ZBIBLECHAPTER c on c.ZBOOK = b.Z_PK where b.ZMODULE = ? and (\(Self.has(["c.ZHEADINGSJSON"], pattern)))
            """, [.int(bible.key)])
        let books = try keys("select Z_PK from ZBIBLEBOOK where ZMODULE = ?", [.int(bible.key)])
        var isChanged = false
        for start in stride(from: 0, to: verses.count, by: 1_000) {
            guard await next(Double(start) / Double(verses.count)) else {
                if isChanged { try touch(bible) }
                return nil
            }
            isChanged = try save { context in
                try rows("BibleVerse", verses[start..<min(start + 1_000, verses.count)], in: context).reduce(false) { changed, verse in
                    let words = Self.correct(verse, ["text", "runsJSON", "gloss"], letters)
                    return Self.correct(verse, ["footnotesJSON"], beside) || words || changed
                }
            } || isChanged
        }
        isChanged = try save { context in
            var changed = false
            for chapter in try rows("BibleChapter", chapters, in: context) where Self.correct(chapter, ["headingsJSON"], letters) { changed = true }
            for book in try rows("BibleBook", books, in: context) {
                if Self.correct(book, ["name", "abbreviation"], letters) { changed = true }
                if Self.correct(book, ["introduction"], beside) { changed = true }
            }
            for module in try rows("BibleModule", [bible.key], in: context) {
                if Self.correct(module, ["name", "nameLocal"], letters) { changed = true }
                if Self.correct(module, ["moduleDescription", "copyright", "aboutText", "textSource"], beside) { changed = true }
            }
            return changed
        } || isChanged
        if isChanged { try touch(bible) }
        return isChanged
    }

    /// The verse index of a Bible is made again when this date is another
    /// (`VerseIndexCache.stamp`).
    private func touch(_ bible: Bible) throws {
        try save { context in
            for module in try rows("BibleModule", [bible.key], in: context) { module.setValue(Date.now, forKey: "importDate") }
        }
    }
}

extension LibraryMaintenanceActor {
    func correctLetters(
        onPlanned: @escaping @MainActor @Sendable (Int) -> Void,
        onProgress: @escaping @MainActor @Sendable (String) -> Void,
        onFraction: @escaping @MainActor @Sendable (Double) -> Void,
        isCancelled: @escaping @MainActor @Sendable () -> Bool
    ) async throws -> LetterCorrection.Outcome {
        let correction = try LetterCorrection(container: modelContainer), bibles = try correction.bibles()
        func next(_ fraction: Double) async -> Bool {
            await onFraction(fraction)
            return await !isCancelled()
        }
        var outcome = LetterCorrection.Outcome()
        await onPlanned(bibles.count + 1)
        await onProgress(String(localized: "Songs", comment: "Delete progress"))
        let songs = try await correction.songs(next: next)
        outcome.songs = songs.count
        guard songs.isDone else { outcome.wasCancelled = true; return outcome }
        try correction.booksAndCollections()
        for bible in bibles {
            await onProgress(bible.name)
            guard await next(0), let isChanged = try await correction.correct(bible, next: next) else {
                outcome.wasCancelled = true
                break
            }
            if isChanged { outcome.bibles += 1 }
        }
        return outcome
    }
}
