//
//  MySwordBibleImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  Bibles kept in a SQLite file: MySword (.bbl.mybible, a `Bible` table with
//  GBF tags, mysword.info/modules-format) and MyBible (.SQLite3, a `verses`
//  table with its own book numbers and tags).
//

import Foundation
import SQLite3

nonisolated final class MySwordBibleImporter: BibleImporter {
    let format: SupportedBibleFormat = .mySword

    func parse(fileURL: URL) async throws -> BibleImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw BibleImportError.fileNotFound }
        let database: SQLiteDatabase
        do {
            database = try Self.open(fileURL)
        } catch {
            throw BibleImportError.parsingFailed("SQLite: \(error)")
        }
        let details = Self.details(in: database)
        let books = try Self.books(in: database)
        guard !books.isEmpty else {
            throw BibleImportError.invalidFormat(String(localized: "No books found in MySword database", comment: "Import error"))
        }

        func value(_ names: String...) -> String { names.lazy.compactMap { details[$0] }.first { !$0.isEmpty } ?? "" }
        let title = value("title", "description")
        let about = value("information", "info", "comments", "detailed_info")
        var result = BibleImportResult(
            moduleName: title.isEmpty ? fileURL.deletingPathExtension().deletingPathExtension().lastPathComponent : title,
            abbreviation: value("abbreviation"),
            language: value("language"),                    // told from the text when the file does not say
            description: value("title").isEmpty ? about : value("description"),
            books: books)
        result.copyright = value("rights", "copyright")
        result.about = HTMLText.pieces(about).filter { !$0.isTag }.map(\.text).joined()
        result.year = Int(value("versiondate", "publishdate").prefix(4)).flatMap { (1000...2999).contains($0) ? $0 : nil }
        if ["1", "true"].contains(value("righttoleft", "right_to_left").lowercased()) { result.direction = "rtl" }
        let verses = books.lazy.flatMap(\.chapters).flatMap(\.verses)
        result.hasWordsOfChrist = verses.contains(where: \.hasWordsOfChrist)
        result.hasStrongs = verses.contains { $0.runs?.contains { $0.strong != nil } == true }
        return result
    }

    /// A module that was last written with a journal (WAL) asks for a file
    /// beside it, also to be read. The app may not make one: it was given this
    /// file alone, or the disk is read-only.
    private static func open(_ file: URL) throws -> SQLiteDatabase {
        let database = try SQLiteDatabase(url: file, readOnly: true)
        do {
            try database.each("SELECT count(*) FROM sqlite_master") { _ in }
            return database
        } catch let failure as SQLiteDatabase.Failure where [SQLITE_CANTOPEN, SQLITE_READONLY].contains(failure.code & 0xff) {
            return try SQLiteDatabase(url: file, readOnly: true, isImmutable: true)
        }
    }

    // MARK: Details

    /// One row of columns (`Details`), or name and value on every row (`info`).
    private static func details(in database: SQLiteDatabase) -> [String: String] {
        var out: [String: String] = [:]
        try? database.each("SELECT * FROM Details LIMIT 1") { row in
            for column in 0..<row.columnCount { out[row.columnName(column).lowercased()] = row.string(column) }
        }
        if out.isEmpty {
            try? database.each("SELECT name, value FROM info") { out[$0.string(0).lowercased()] = $0.string(1) }
        }
        return out
    }

    // MARK: Verses

    private static func books(in database: SQLiteDatabase) throws -> [BibleImportBook] {
        let sources: [(query: String, dialect: MySwordGBF.Dialect)] = [
            ("SELECT Book, Chapter, Verse, Scripture FROM Bible ORDER BY Book, Chapter, Verse", .gbf),
            ("SELECT book_number, chapter, verse, text FROM verses ORDER BY book_number, chapter, verse", .myBible),
            ("SELECT book, chapter, verse, text FROM bible ORDER BY book, chapter, verse", .gbf),
        ]
        guard let source = sources.first(where: { database.canRun($0.query) }) else {
            throw BibleImportError.invalidFormat(String(localized: "Could not find Bible/verses table in database", comment: "Import error"))
        }

        var names: [Int: (name: String, short: String)] = [:]
        if source.dialect == .myBible {
            try? database.each("SELECT book_number, long_name, short_name FROM books") {
                names[Int($0.int(0))] = (BibleChapterBuilder.tidy($0.string(1)), $0.string(2))
            }
        }

        var maximum = 0
        if source.dialect == .myBible { try database.each("SELECT max(book_number) FROM verses") { maximum = Int($0.int(0)) } }

        var books: [(number: Int, chapters: [BibleImportChapter])] = []
        var builder: BibleChapterBuilder?
        func finishChapter() {
            if let done = builder?.chapter() { books[books.count - 1].chapters.append(done) }
            builder = nil
        }
        try database.each(source.query) { row in
            let book = Int(row.int(0)), chapter = Int(row.int(1)), verse = Int(row.int(2))
            if books.last?.number != book { finishChapter(); books.append((book, [])) }
            if builder?.number != chapter { finishChapter(); builder = BibleChapterBuilder(number: chapter) }
            // Counted in tens, the New Testament begins at 470; in ones, at 40.
            let isNew = source.dialect == .myBible && maximum > 100 ? book >= 470 : book >= 40
            let parsed = MySwordGBF.parse(row.string(3), dialect: source.dialect, testament: isNew ? "NT" : "OT")
            guard !parsed.text.isEmpty else { return }
            builder?.endVerse()
            for heading in parsed.headings { builder?.heading(heading) }
            builder?.startVerse(verse)
            builder?.append(parsed.builder)
            for note in parsed.footnotes { builder?.footnote(note.text, marker: note.marker) }
            for reference in parsed.crossRefs { builder?.reference(reference.targets) }
        }
        finishChapter()

        // MyBible counts in tens (10 Genesis … 730 Revelation), with the
        // books outside the 66 in between.
        let inTens = maximum > 100
        var unknown = 199
        return books.filter { !$0.chapters.isEmpty }.map { book in
            var number = inTens ? myBibleNumbers[book.number] ?? 0 : book.number
            if number == 0 { unknown += 1; number = unknown }
            let known = BibleBookNumbers.mapping[number]?.name
            let own = names[book.number]
            return BibleImportBook(name: own.flatMap { $0.name.isEmpty ? nil : $0.name } ?? known ?? "Book \(book.number)", bookNumber: number,
                                   testament: canonTestament(forBookNumber: number), chapters: book.chapters,
                                   nameEnglish: known ?? "", abbreviation: own?.short ?? "")
        }.sorted { $0.bookNumber < $1.bookNumber }
    }

    private static let myBibleNumbers: [Int: Int] = {
        let old = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110, 120, 130, 140, 150, 160, 190, 220, 230, 240, 250, 260,
                   290, 300, 310, 330, 340, 350, 360, 370, 380, 390, 400, 410, 420, 430, 440, 450, 460]
        var out: [Int: Int] = [165: 81, 468: 82, 170: 67, 180: 68, 192: 69, 270: 70, 280: 71, 315: 73, 320: 72, 323: 74, 325: 75, 345: 76,
                               462: 77, 464: 78, 466: 79, 467: 80, 790: 83]
        for (index, number) in old.enumerated() { out[number] = index + 1 }
        for index in 0..<27 { out[470 + index * 10] = 40 + index }
        return out
    }()
}

// MARK: - The tags inside a verse

nonisolated enum MySwordGBF {
    enum Dialect { case gbf, myBible }

    struct Result {
        fileprivate(set) var builder = VerseTextBuilder()
        var footnotes: [BibleFootnote] = []
        var crossRefs: [BibleCrossRef] = []
        var headings: [String] = []
        var text: String { builder.text }
        var runs: [VerseRun]? { builder.styledRuns }
        var woc: Bool { builder.runs.contains { $0.kind == "woc" } }
    }

    /// In GBF the case of a tag says whether it opens (<FR>) or closes (<Fr>),
    /// and a tag may carry its value in itself (<WG5485>, <RX43.3.16>).
    /// `testament`: MyBible writes Strong's numbers without the H or the G.
    static func parse(_ raw: String, dialect: Dialect = .gbf, testament: String = "") -> Result {
        var reader = Reader(dialect: dialect, letter: testament == "NT" ? "G" : testament == "OT" ? "H" : "")
        for piece in HTMLText.pieces(raw) { if piece.isTag { reader.tag(piece.text) } else { reader.words(piece.text) } }
        reader.finish()
        return reader.result
    }

    private struct Reader {
        enum Region { case note(String), reference, heading, strong, morphology, dropped }
        /// One word of an interlinear verse: <Q> … <q>.
        struct Block { var original = "", gloss = "", strongs: [String] = [], morphs: [String] = [], inGloss = false, inSound = false }

        let dialect: Dialect
        let letter: String
        var result = Result()
        var kinds: [String] = []
        var region: Region?
        var kept = ""
        var block: Block?

        init(dialect: Dialect, letter: String) { (self.dialect, self.letter) = (dialect, letter) }

        mutating func words(_ text: String) {
            if region != nil { kept += text; return }
            if block != nil {
                if block!.inSound { return }
                if block!.inGloss { block!.gloss += text } else { block!.original += text }
                return
            }
            result.builder.append(text, style: VerseStyle(kind: VerseStyle.kind(of: kinds)))
        }

        private mutating func open(_ new: Region) {
            if region != nil { finish() }
            region = new
            kept = ""
        }

        private mutating func close() {
            guard let closing = region else { return }
            region = nil
            let text = BibleChapterBuilder.tidy(kept)
            kept = ""
            guard !text.isEmpty else { return }
            switch closing {
            case .note(let marker): result.footnotes.append(BibleFootnote(marker: marker, text: text))
            case .reference: result.crossRefs.append(BibleCrossRef(targets: BibleChapterBuilder.targets(in: text)))
            case .heading: result.headings.append(text)
            case .strong: number(text.first?.isNumber == true ? letter + text : text.uppercased())
            case .morphology: morphology(text)
            case .dropped: break
            }
        }

        /// A note, title or reference that is never closed was no note: its
        /// words go back into the verse.
        mutating func finish() {
            guard region != nil else { closeBlock(); return }
            let text = kept
            region = nil
            kept = ""
            words(text)
            closeBlock()
        }

        private mutating func number(_ code: String) {
            if block != nil { block!.strongs.append(code) } else { result.builder.annotateLastWord(strong: code) }
        }
        private mutating func morphology(_ code: String) {
            if block != nil { block!.morphs.append(code) } else { result.builder.annotateLastWord(morph: code) }
        }

        private mutating func closeBlock() {
            guard let done = block else { return }
            block = nil
            func joined(_ parts: [String]) -> String? { parts.isEmpty ? nil : parts.joined(separator: " ") }
            let original = BibleChapterBuilder.tidy(done.original), gloss = BibleChapterBuilder.tidy(done.gloss)
            // With no word of the original there is only the translation.
            result.builder.append(original.isEmpty ? gloss : original, style: VerseStyle(
                kind: VerseStyle.kind(of: kinds), strong: joined(done.strongs), morph: joined(done.morphs),
                gloss: original.isEmpty || gloss.isEmpty ? nil : gloss))
            result.builder.space()
        }

        mutating func tag(_ tag: String) {
            let name = tag.prefix { $0.isLetter }
            let value = tag.dropFirst(name.count).trimmingCharacters(in: .whitespaces)

            if dialect == .gbf {
                switch name {
                case "Ts", "Rf", "Rx": close(); return
                case "TS": open(.heading); return
                case "RF": open(.note(value.hasPrefix("q=") ? value.dropFirst(2).trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")) : "")); return
                case "RX":
                    if value.isEmpty { open(.reference) } else { result.crossRefs.append(BibleCrossRef(targets: [MySwordGBF.place(value)])) }
                    return
                default: break
                }
                // Inside a note only its own end matters.
                guard region == nil else { return }
                switch name {
                case "FR": kinds.append("woc"); return
                case "FI": kinds.append("add"); return
                case "FO": kinds.append("quote"); return
                case "Fr": pop("woc"); return
                case "Fi": pop("add"); return
                case "Fo": pop("quote"); return
                case "CM", "CL", "CI", "CG", "PF", "PI": space(); return
                case "Q": closeBlock(); block = Block(); return
                case "q": closeBlock(); return
                case "T", "E": block?.inGloss = true; return
                case "t", "e": block?.inGloss = false; return
                case "X": block?.inSound = true; return
                case "x": block?.inSound = false; return
                case "H", "h", "G", "g", "D", "wh", "wg", "wt": if value.isEmpty { return }
                default: break
                }
                // <WG5485>, <WH2617>, <WTN-NSF>
                if tag.hasPrefix("WG") || tag.hasPrefix("WH") {
                    let digits = tag.dropFirst(2).filter(\.isNumber)
                    if !digits.isEmpty { number(String(tag.dropFirst().prefix(1)) + digits) }
                    return
                }
                if tag.hasPrefix("WT") {
                    let code = tag.dropFirst(2).split(separator: " ").first.map(String.init) ?? ""
                    if !code.isEmpty { morphology(code) }
                    return
                }
            } else {
                switch tag {
                case "S": open(.strong); return
                case "m": open(.morphology); return
                case "f": open(.dropped); return                    // the note's mark; its text is in another file
                case "n": open(.note("")); return
                case "h": open(.heading); return
                case "x": open(.reference); return
                case "/S", "/m", "/f", "/n", "/h", "/x": close(); return
                case "J": kinds.append("woc"); return
                case "/J": pop("woc"); return
                default: break
                }
            }
            html(tag.lowercased())
        }

        private mutating func html(_ tag: String) {
            let isEnd = tag.hasPrefix("/")
            let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }
            switch name {
            case "br", "p", "div", "pb", "t", "li", "tr", "td": space()
            case "h1", "h2", "h3", "h4", "h5", "h6": if isEnd { close() } else { open(.heading) }
            case "i", "em": if isEnd { pop("add") } else { kinds.append("add") }
            case "font", "span":
                if isEnd {
                    if let last = kinds.lastIndex(where: { $0 == "plain" || $0 == "woc" }) { kinds.remove(at: last) }
                } else {
                    let isRed = ["red", "#ff0000", "#f00", "jesus", "woj"].contains { tag.contains($0) }
                    kinds.append(isRed ? "woc" : "plain")
                }
            default: break
            }
        }

        private mutating func space() {
            if region != nil { kept += " " } else if block == nil { result.builder.space() }
        }
        private mutating func pop(_ kind: String) { if let last = kinds.lastIndex(of: kind) { kinds.remove(at: last) } }
    }

    /// "43.3.16" → "John.3.16", the form references have in OSIS.
    static func place(_ value: String) -> String {
        let parts = value.split(separator: ".", maxSplits: 1)
        guard parts.count == 2, let book = Int(parts[0]), (1...66).contains(book) else { return value }
        return OSISCanon.order[book - 1] + "." + parts[1]
    }
}
