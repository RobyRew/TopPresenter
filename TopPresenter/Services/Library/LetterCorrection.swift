//
//  LetterCorrection.swift
//  TopPresenter
//
//  `RomanianLetters` for what is in the library already: songs, their books
//  and collections, and Bibles. The rows that have an old letter are found with
//  SQL, and only those are read and written, so a second run finds nothing to
//  do and one that was stopped goes on where it was. Of the songs earlier
//  versions read from PowerPoint, also the lines, the text of the template and
//  the stanzas (`TemplateText`, `StanzaSplit`). And what stands among the words
//  of any song and is not sung: chords, names of parts, credits
//  (`takeOutWhatIsNotSung`), and what a web page left in it (`WebCode`).
//

import CoreData
import SwiftData

/// What PowerPoint writes in the empty boxes of a template, and earlier versions
/// read as a verse: "Click to edit Master title style", "Second level". The
/// other lines of a template are taken out only where that one is: alone, an
/// address or a sign may be meant.
nonisolated enum TemplateText {
    /// How such a line begins, in the languages of the files that came in: of
    /// PowerPoint, and of LibreOffice ("Click to edit the title text format").
    static let marks = ["Click to edit ", "Clic pentru edit", "Se face clic pentru edit", "Titelmasterformat durch Klicken", "Textmasterformate durch Klicken"]
    private static let levels: Set<String> = {
        let ordinals = ["second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth"]
        let english = ordinals.flatMap { ["\($0) level", "\($0) outline level"] }
        let others = ["nivelul secund", "al doilea nivel", "al treilea nivel", "al patrulea nivel", "al cincilea nivel",
                      "zweite ebene", "dritte ebene", "vierte ebene", "fünfte ebene"]
        return Set(english + others)
    }()
    /// A line of one song in the template of many files of cantaricrestine.ro.
    private static let leftover = "O, ce valuri, de-ndurare"

    static func removed<Line>(from lines: [Line], text: (Line) -> String) -> [Line] {
        func trimmed(_ line: Line) -> String { text(line).trimmingCharacters(in: .whitespaces) }
        guard lines.contains(where: { isMark(trimmed($0)) }) else { return lines }
        let left = lines.filter { line in
            let words = trimmed(line)
            return !isOwn(words) && words != "*" && words.wholeMatch(of: /(www\.)?[\w-]+(\.[\w-]+)*\.[a-z]{2,4}/.ignoresCase()) == nil
        }
        return left.allSatisfy { [leftover, ""].contains(trimmed($0)) } ? [] : left
    }

    private static func isMark(_ words: String) -> Bool { marks.contains(where: words.hasPrefix) }
    /// Nobody sings it, wherever it is.
    static func isOwn(_ words: String) -> Bool { isMark(words) || levels.contains(words.lowercased()) }

    /// Which rows of a table to look at.
    static func isIn(_ column: String) -> String { "(" + marks.map { "instr(\(column), '\($0)') > 0" }.joined(separator: " or ") + ")" }

    /// "Verse 2" is the first one when what was called "Verse 1" was a template.
    static func renumbered(_ label: String, without gone: [String]) -> String {
        func parts(_ label: String) -> (word: Substring, number: Int)? {
            guard let space = label.lastIndex(of: " "), let number = Int(label[label.index(after: space)...]) else { return nil }
            return (label[..<space], number)
        }
        guard let own = parts(label) else { return label }
        let before = Set(gone.compactMap(parts).filter { $0.word == own.word && $0.number < own.number }.map(\.number)).count
        return before == 0 ? label : "\(own.word) \(own.number - before)"
    }
}

nonisolated struct LetterCorrection {
    struct Outcome: Sendable, Equatable {
        var songs = 0, bibles = 0, wasCancelled = false
    }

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
    private static func correct(_ row: NSManagedObject, _ fields: [String], _ letters: RomanianLetters, areNames: Bool = false) -> Bool {
        var isChanged = false
        for field in fields {
            guard let old = row.value(forKey: field) as? String else { continue }
            let new = (areNames ? letters.name(old) : letters(old)).replacingOccurrences(of: "\u{0B}", with: ["text", "plainText", "notes", "searchText"].contains(field) ? "\n" : " ")
            let words = areNames ? WebCode.name(new) : ["title", "displayTitle", "notes"].contains(field) ? WebCode.words(new) : new
            if !words.utf8.elementsEqual(old.utf8) { row.setValue(words, forKey: field); isChanged = true }
        }
        return isChanged
    }

    private static func text(_ row: NSManagedObject, _ field: String) -> String { row.value(forKey: field) as? String ?? "" }
    private static func many(_ row: NSManagedObject, _ field: String) -> Set<NSManagedObject> { row.value(forKey: field) as? Set<NSManagedObject> ?? [] }

    // MARK: Songs

    func songCount() throws -> Int { Int(try keys("select count(*) from ZSONG").first ?? 0) }

    private static let ofSong = ["title", "tags", "titlesJSON", "themesJSON", "style", "notes"]
    private static let ofVersion = ["name", "displayTitle", "titlesJSON", "themesJSON", "style", "notes"]
    private static let names = ["author", "copyright", "authorWords", "authorMusic", "authorTranslation"]

    /// Those that are open in an editor stay: its Done writes over them.
    /// `onRenamed`: the key a song has in the history, before and after: "viaþa"
    /// and "viața" are two there. With each batch, as the next run does not find
    /// these songs again.
    func songs(next: (Double) async -> Bool, onRenamed: ([String: String]) async -> Void) async throws -> (count: Int, isDone: Bool) {
        func columns(_ names: [String], _ table: String) -> [String] { names.map { "\(table).Z\($0.uppercased())" } }
        func query(_ letters: String, _ condition: String) -> String {
            """
            select s.Z_PK from ZSONG s where \(condition) and (\(Self.has(columns(Self.ofSong + ["searchText"] + Self.names, "s"), letters))
            or exists (select 1 from ZSONGVERSE t where t.ZSONG = s.Z_PK and (\(Self.has(columns(["text", "label"], "t"), letters))))
            or exists (select 1 from ZSONGVERSION v where v.ZSONG = s.Z_PK and \(ofVersion(letters))))
            """
        }
        func ofVersion(_ letters: String) -> String {
            """
            (\(Self.has(columns(Self.ofVersion + Self.names, "v"), letters))
            or exists (select 1 from ZSONGSECTION p where p.ZVERSION = v.Z_PK
                and (\(Self.has(columns(["label", "linesJSON"], "p"), letters)) or instr(p.ZLINESJSON, '\\u000b') > 0 or instr(p.ZPLAINTEXT, char(11)) > 0
                    or \(WebCode.marksInJSON.map { "instr(p.ZLINESJSON, '\($0)') > 0" }.joined(separator: " or ")))))
            """
        }
        func hasCode(_ table: String) -> String {
            (columns([table == "s" ? "title" : "displayTitle", "notes"] + Self.names, table)
                .map { "instr(\($0), '\">') > 0 or instr(\($0), '</') > 0 or instr(\($0), '<b') > 0 or instr(\($0), '&') > 0 and instr(\($0), ';') > 0" }
                // A field that was cut in a tag, or in the name of the next one.
                + columns(Self.names, table).map { name in
                    "instr(\(name), '<') > 0 or instr(\(name), 'Theme') > 0 or substr(\(name), -1) = ':' or length(\(name)) >= \(WebCode.cutLength) and ("
                        + WebCode.cutEnds.map { "\(name) glob '*\($0)'" }.joined(separator: " or ") + ")"
                }).joined(separator: " or ")
        }
        // A Romanian arrangement of a song in another language too.
        let marked = try keys(query(Self.all, "s.ZLANGUAGE like 'ro%'") + " union " + query(Self.marks, "s.ZLANGUAGE not like 'ro%'")
            + " union select v.ZSONG from ZSONGVERSION v where v.ZSONG is not null and v.ZLANGUAGE like 'ro%' and \(ofVersion(Self.all))"
            + " union select ZSONG from ZSONGVERSE where ZSONG is not null and \(TemplateText.isIn("ZTEXT"))"
            + " union select v.ZSONG from ZSONGSECTION p join ZSONGVERSION v on p.ZVERSION = v.Z_PK where v.ZSONG is not null and \(TemplateText.isIn("p.ZPLAINTEXT"))"
            + " union select s.Z_PK from ZSONG s where \(hasCode("s"))"
            + " union select v.ZSONG from ZSONGVERSION v where v.ZSONG is not null and (\(hasCode("v")))"
            // Those that may have all their stanzas in one part.
            + " union select v.ZSONG from ZSONGSECTION p join ZSONGVERSION v on p.ZVERSION = v.Z_PK where v.ZSONG is not null and p.ZTYPE = 'verse'"
            + " and instr(p.ZPLAINTEXT, char(10) || '2') > 0 group by p.ZVERSION having (select count(*) from ZSONGSECTION q where q.ZVERSION = p.ZVERSION) = 1")
        guard let unsung = try await unsung(next: { await next($0 * 0.2) }) else { return (0, false) }
        let found = Array(Set(marked).union(unsung)).sorted()
        var count = 0
        for start in stride(from: 0, to: found.count, by: 200) {
            guard await next(0.2 + 0.8 * Double(start) / Double(found.count)) else { return (count, false) }
            let edited = SongEditing.open
            // A window that shows one of them holds the rows that are deleted
            // here (`SongImport`).
            let songs = try ids(found[start..<min(start + 200, found.count)])
            await Self.tell(.songsWillBeReplaced, songs)
            let result = Result { try save { context in
                var count = 0, renamed: [String: String] = [:], cut: Set<UUID> = []
                for song in try rows("Song", found[start..<min(start + 200, found.count)], in: context) {
                    if let id = song.value(forKey: "id") as? UUID, edited.contains(id) { continue }
                    let before = Self.historyKey(song)
                    // The search has them too.
                    let hadCode = ["title", "author", "authorWords"].contains { Self.text(song, $0) != WebCode.name(Self.text(song, $0)) }
                    var isChanged = Self.correct(song: song)
                    let isShorter = Self.removeTemplates(from: song, in: context), isApart = Self.separateStanzas(of: song), hasLess = song.takeOutWhatIsNotSung()
                    if hasLess || hadCode { song.flattenSong() }
                    if isShorter || isApart || hasLess {
                        isChanged = true
                        if let id = song.value(forKey: "id") as? UUID { cut.insert(id) }
                    }
                    guard isChanged else { continue }
                    count += 1
                    let after = Self.historyKey(song)
                    if before != after { renamed[before] = after }
                }
                return (count, renamed, cut)
            } }
            await Self.tell(.songsWereReplaced, (try? result.get().2) ?? [])
            let batch = try result.get()
            count += batch.0
            if !batch.1.isEmpty { await onRenamed(batch.1) }
        }
        return (count, true)
    }

    private static func tell(_ name: Notification.Name, _ songs: Set<UUID>) async {
        await MainActor.run { NotificationCenter.default.post(name: name, object: nil, userInfo: ["songs": songs]) }
    }

    private func ids(_ keys: some Sequence<Int64>) throws -> Set<UUID> {
        var out: Set<UUID> = []
        try SQLiteDatabase(url: store, readOnly: true).each("select ZID from ZSONG where Z_PK in (\(keys.map(String.init).joined(separator: ",")))", []) { row in
            if let id = row.uuid(0) { out.insert(id) }
        }
        return out
    }

    /// The songs that may have chords, names of parts or credits among their
    /// words: SQL cannot tell them, so every line of the library is looked at,
    /// in four places at once. nil when Stop came first.
    private func unsung(next: (Double) async -> Bool) async throws -> [Int64]? {
        var last: Int64 = 0
        try SQLiteDatabase(url: store, readOnly: true).each("select ifnull(max(Z_PK), 0) from ZSONG") { last = $0.int(0) }
        let store = store, size: Int64 = 2_000
        return try await withThrowingTaskGroup(of: [Int64].self) { group in
            var out: [Int64] = [], start: Int64 = 0
            func look() {
                guard start <= last else { return }
                let songs = start..<(start + size)
                group.addTask { try Self.unsung(songs, in: store) }
                start += size
            }
            for _ in 0..<4 { look() }
            while let found = try await group.next() {
                out += found
                guard await next(min(Double(start) / Double(last + 1), 1)) else { group.cancelAll(); return nil }
                look()
            }
            return out
        }
    }

    private static func unsung(_ songs: Range<Int64>, in store: URL) throws -> [Int64] {
        var out: [Int64] = []
        // The choruses of one arrangement are looked at together.
        var version: (song: Int64, id: Int64) = (0, 0), parts: [(type: String, text: String)] = []
        func close() {
            if out.last != version.song, PartNames.mayHoldStanza(parts) { out.append(version.song) }
            parts = []
        }
        try SQLiteDatabase(url: store, readOnly: true).each("""
            select s.Z_PK, p.ZPLAINTEXT, s.ZSOURCEFILE, v.Z_PK, p.ZTYPE from ZSONG s join ZSONGVERSION v on v.ZSONG = s.Z_PK join ZSONGSECTION p on p.ZVERSION = v.Z_PK
            where s.Z_PK >= ? and s.Z_PK < ? order by s.Z_PK, v.Z_PK, p.ZORDER
            """, [.int(songs.lowerBound), .int(songs.upperBound)]) { row in
            let song = row.int(0), id = row.int(3), text = row.string(1)
            if version.id != id { close(); version = (song, id) }
            guard out.last != song else { return }
            if SongRecord.Version.maySayMore(text, isDeck: SongRecord.isDeck(row.string(2))) { out.append(song) } else { parts.append((row.string(4), text)) }
        }
        close()
        return out
    }

    private static func historyKey(_ song: NSManagedObject) -> String {
        HistoryStore.songKey(ccli: text(song, "ccliNumber"), title: text(song, "title"), source: (song.value(forKey: "collection") as? NSManagedObject).map { text($0, "sourceFormat") } ?? "")
    }

    private static func correct(song: NSManagedObject) -> Bool {
        let versions = many(song, "versions"), sections = versions.map { many($0, "sections") }, language = text(song, "language")
        func sample(_ sections: some Sequence<NSManagedObject>) -> String { sections.map { text($0, "plainText") }.joined(separator: "\n") }
        let letters = RomanianLetters(language: language, sample: sample(sections.joined()))
        var isChanged = correct(song, ofSong, letters)
        // Made of the words, those of arrangements in other languages too: "Eº"
        // in an English one was a correction here each time.
        correct(song, ["searchText"], letters)
        if correct(song, names, letters, areNames: true) { isChanged = true }
        for verse in many(song, "verses") where correct(verse, ["text", "label"], letters) { isChanged = true }
        for (version, sections) in zip(versions, sections) {
            let own = text(version, "language"), letters = RomanianLetters(language: own.isEmpty ? language : own, sample: sample(sections))
            if correct(version, ofVersion, letters) { isChanged = true }
            if correct(version, names, letters, areNames: true) { isChanged = true }
            for section in sections {
                if correct(section, ["plainText", "label"], letters) { isChanged = true }
                // Its translations are in other languages.
                let lines = tpDecodeJSON(text(section, "linesJSON"), as: [SongLine].self, fallback: []), new = letters.lines(SongLine.separated(lines))
                if lines.count != new.count || !zip(lines, new).allSatisfy({ $0.text.utf8.elementsEqual($1.text.utf8) && $0.translations.values.joined().utf8.elementsEqual($1.translations.values.joined().utf8) }) {
                    section.setValue(tpEncodeJSON(new, fallback: "[]"), forKey: "linesJSON")
                    isChanged = true
                }
            }
        }
        return isChanged
    }

    /// The lines of a template, and the parts that were nothing else.
    private static func removeTemplates(from song: NSManagedObject, in context: NSManagedObjectContext) -> Bool {
        var words = text(song, "searchText")
        func clean(_ parts: Set<NSManagedObject>, _ field: String, remove: (NSManagedObject) -> Void) -> Bool {
            var empty: [NSManagedObject] = [], isChanged = false
            for part in parts {
                let lines = text(part, field).components(separatedBy: "\n"), left = TemplateText.removed(from: lines) { $0 }
                guard left.count != lines.count else { continue }
                isChanged = true
                for line in lines.map({ $0.trimmingCharacters(in: .whitespaces) }) where TemplateText.isOwn(line) {
                    words = words.replacingOccurrences(of: line, with: "", options: [.caseInsensitive, .diacriticInsensitive])
                }
                part.setValue(left.joined(separator: "\n"), forKey: field)
                if field == "plainText" {
                    let rich = TemplateText.removed(from: tpDecodeJSON(text(part, "linesJSON"), as: [SongLine].self, fallback: []), text: \.text)
                    part.setValue(tpEncodeJSON(rich, fallback: "[]"), forKey: "linesJSON")
                }
                if left.isEmpty { empty.append(part) }
            }
            // A song keeps one part, without words if there were none.
            guard empty.count < parts.count else { return isChanged }
            let left = parts.subtracting(empty), labels = Set(left.map { text($0, "label") })
            let gone = empty.map { text($0, "label") }.filter { !labels.contains($0) }
            for part in left {
                let label = text(part, "label"), new = TemplateText.renumbered(label, without: gone)
                if new != label { part.setValue(new, forKey: "label") }
            }
            empty.forEach(remove)
            func order(_ part: NSManagedObject) -> Int { part.value(forKey: "order") as? Int ?? 0 }
            for (place, part) in left.sorted(by: { order($0) < order($1) }).enumerated() where order(part) != place { part.setValue(place, forKey: "order") }
            return isChanged
        }
        var isChanged = clean(many(song, "verses"), "text") { context.delete($0) }
        for version in many(song, "versions") {
            var keys: Set<String> = []
            guard clean(many(version, "sections"), "plainText", remove: { keys.insert(text($0, "sectionKey")); context.delete($0) }) else { continue }
            isChanged = true
            let order = tpDecodeJSON(text(version, "arrangementJSON"), as: [String].self, fallback: [])
            if order.contains(where: keys.contains) { version.setValue(tpEncodeJSON(order.filter { !keys.contains($0) }, fallback: "[]"), forKey: "arrangementJSON") }
        }
        guard isChanged else { return false }
        song.setValue(words, forKey: "searchText")
        return true
    }

    /// The stanzas of an arrangement that stand in one part, each into its own.
    private static func separateStanzas(of song: NSManagedObject) -> Bool {
        let versions = song.ordered("versions")
        var isChanged = false
        for version in versions {
            let sections = version.ordered("sections")
            guard sections.count == 1, text(sections[0], "type") == "verse",
                  let outline = StanzaSplit.read(SongLine.separated(tpDecodeJSON(text(sections[0], "linesJSON"), as: [SongLine].self, fallback: []))) else { continue }
            version.setRows("sections", of: "SongSection", outline.sections.enumerated().map {
                SongRecord.Section(key: $1.sectionKey, type: $1.type, label: $1.label, repeatCount: $1.repeatCount, lines: $1.lines).columns(order: $0)
            })
            version.setValue(tpEncodeJSON(outline.arrangement, fallback: "[]"), forKey: "arrangementJSON")
            isChanged = true
        }
        guard isChanged, let original = versions.first(where: { ($0.value(forKey: "id") as? UUID)?.uuidString == text(song, "originalVersionID") }) ?? versions.first else { return false }
        song.setRows("verses", of: "SongVerse", original.ordered("sections").enumerated().map {
            ["label": text($1, "label"), "verseType": text($1, "type"), "text": text($1, "plainText"), "order": $0]
        })
        return true
    }

    /// The language of a book that does not say it, by a few of its songs.
    private static func language(_ book: NSManagedObject) -> String {
        let own = book.entity.attributesByName["language"] == nil ? "" : text(book, "language")
        guard own.isEmpty else { return own }
        let songs = many(book, "songs").prefix(20).map { text($0, "language") }
        return songs.first { RomanianLetters(language: $0).isLeft }.flatMap { left in songs.count { $0 == left } * 2 > songs.count ? left : nil } ?? ""
    }

    /// The songs of a book that is here under both spellings go into the one
    /// with the letters of today: imported since, it has the same songs' others.
    func booksAndCollections() throws {
        try save { context in
            for entity in ["Songbook", "SongCollection"] {
                let all = try context.fetch(NSFetchRequest<NSManagedObject>(entityName: entity))
                var names = Dictionary(all.map { (Self.text($0, "name"), $0) }, uniquingKeysWith: { first, _ in first })
                for row in all {
                    let letters = RomanianLetters(language: "").ofBook(Self.language(row)), old = Self.text(row, "name"), new = letters(old)
                    Self.correct(row, entity == "Songbook" ? ["publisher"] : ["collectionDescription"], letters)
                    guard !new.utf8.elementsEqual(old.utf8) else { continue }
                    if entity == "Songbook" {
                        // Where its songs name it.
                        let request = NSFetchRequest<NSManagedObject>(entityName: "SongVersion")
                        request.predicate = NSPredicate(format: "songbookName == %@", old)
                        for version in try context.fetch(request) { version.setValue(new, forKey: "songbookName") }
                    }
                    // Two collections are the operator's to put together. "ş" as
                    // two characters is the same name to Swift: the row itself.
                    guard let other = names[new], other !== row else { row.setValue(new, forKey: "name"); names[new] = row; continue }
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
        let isRo = BibleLanguageDetection.normalize(bible.language) == "ro", pattern = isRo ? Self.all : Self.marks
        // Portuguese Bibles are marked "ro" too.
        var verses = 0, portuguese = 0
        if isRo {
            try SQLiteDatabase(url: store, readOnly: true).each("""
                select count(*), sum(v.ZTEXT glob '*ão*' or v.ZTEXT glob '*ÃO*' or v.ZTEXT glob '*[õÕ]*') from ZBIBLEBOOK b join ZBIBLECHAPTER c on c.ZBOOK = b.Z_PK
                join ZBIBLEVERSE v on v.ZCHAPTER = c.Z_PK where b.ZMODULE = ? and v.ZTEXT glob '*[ãÃ]*'
                """, [.int(bible.key)]) { (verses, portuguese) = (Int($0.int(0)), Int($0.int(1))) }
        }
        let letters = RomanianLetters(language: bible.language, verses: verses, portuguese: portuguese), beside = RomanianLetters(language: bible.language, sample: "ão")
        let found = try keys("""
            select v.Z_PK from ZBIBLEBOOK b join ZBIBLECHAPTER c on c.ZBOOK = b.Z_PK join ZBIBLEVERSE v on v.ZCHAPTER = c.Z_PK
            where b.ZMODULE = ? and (\(Self.has(["v.ZTEXT", "v.ZRUNSJSON", "v.ZGLOSS"], pattern)) or \(Self.has(["v.ZFOOTNOTESJSON"], Self.marks)))
            """, [.int(bible.key)])
        let chapters = try keys("""
            select c.Z_PK from ZBIBLEBOOK b join ZBIBLECHAPTER c on c.ZBOOK = b.Z_PK where b.ZMODULE = ? and (\(Self.has(["c.ZHEADINGSJSON"], pattern)))
            """, [.int(bible.key)])
        let books = try keys("select Z_PK from ZBIBLEBOOK where ZMODULE = ?", [.int(bible.key)])
        var isChanged = false
        for start in stride(from: 0, to: found.count, by: 1_000) {
            guard await next(Double(start) / Double(found.count)) else { return nil }
            isChanged = try save { context in
                let isChanged = try rows("BibleVerse", found[start..<min(start + 1_000, found.count)], in: context).reduce(false) { changed, verse in
                    let words = Self.correct(verse, ["text", "runsJSON", "gloss"], letters)
                    return Self.correct(verse, ["footnotesJSON"], beside) || words || changed
                }
                if isChanged { try touch(bible, in: context) }
                return isChanged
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
            if changed { try touch(bible, in: context) }
            return changed
        } || isChanged
        return isChanged
    }

    /// The verse index of a Bible is made again when this date is another
    /// (`VerseIndexCache.stamp`). Saved with the verses: a run that ended
    /// between the two left the search with the old words.
    private func touch(_ bible: Bible, in context: NSManagedObjectContext) throws {
        for module in try rows("BibleModule", [bible.key], in: context) { module.setValue(Date.now, forKey: "importDate") }
    }
}

extension LibraryMaintenanceActor {
    func correctLetters(
        onPlanned: @escaping @MainActor @Sendable (Int) -> Void,
        onProgress: @escaping @MainActor @Sendable (_ name: String, _ weight: Int) -> Void,
        onFraction: @escaping @MainActor @Sendable (Double) -> Void,
        onRenamed: @escaping @MainActor @Sendable ([String: String]) -> Void = { _ in },
        isCancelled: @escaping @MainActor @Sendable () -> Bool
    ) async throws -> LetterCorrection.Outcome {
        let correction = try LetterCorrection(container: modelContainer), bibles = try correction.bibles()
        // 54 000 songs were one step beside 70 Bibles: the bar stood at 1 % for
        // three minutes. A Bible takes as long as some hundred songs.
        let weight = try max(correction.songCount() / 300, 1)
        func next(_ fraction: Double) async -> Bool {
            await onFraction(fraction)
            return await !isCancelled()
        }
        var outcome = LetterCorrection.Outcome()
        await onPlanned(bibles.count + weight)
        await onProgress(String(localized: "Songs", comment: "Delete progress"), weight)
        let songs = try await correction.songs(next: next, onRenamed: { await onRenamed($0) })
        outcome.songs = songs.count
        guard songs.isDone else { outcome.wasCancelled = true; return outcome }
        try correction.booksAndCollections()
        for bible in bibles {
            await onProgress(bible.name, 1)
            guard await next(0), let isChanged = try await correction.correct(bible, next: next) else {
                outcome.wasCancelled = true
                break
            }
            if isChanged { outcome.bibles += 1 }
        }
        return outcome
    }
}
