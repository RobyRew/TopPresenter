//
//  BibleContentDigest.swift
//  TopPresenter
//
//  Whether two Bibles say the same, from every word of both. The answer used
//  to come from the verse counts and the text of three verses, so a corrected
//  edition was "already in the library" and could never be imported.
//
//  A module in the library is read straight from its table: the whole of one
//  through model objects takes seconds and is needed for each file dropped a
//  second time.
//

import Foundation
import SwiftData

nonisolated struct BibleContentDigest: Equatable {
    private(set) var books = 0
    private(set) var verses = 0
    /// Numbers and words.
    private var words: UInt64 = 0
    /// Styles, Strong's numbers, notes, references, headings.
    private var details: UInt64 = 0

    var wordsDigest: String { String(words, radix: 36) }
    var detailsDigest: String { String(details, radix: 36) }

    init(of result: BibleImportResult) {
        books = result.books.count
        for book in result.books {
            for chapter in book.chapters {
                add(headings: chapter.headings, book: book.bookNumber, chapter: chapter.chapterNumber)
                for verse in chapter.verses {
                    add(book: book.bookNumber, chapter: chapter.chapterNumber, verse: verse.verseNumber, text: verse.text,
                        details: [BibleRichData.encode(verse.runs), BibleRichData.encode(verse.footnotes),
                                  BibleRichData.encode(verse.crossReferences)], gloss: verse.gloss)
                }
            }
        }
    }

    /// A module in the library, from the store's file; through its objects for
    /// a store that has none (a test's, in memory).
    init(of module: BibleModule, in container: ModelContainer) {
        if (try? read(module.id, in: container)) == true { return }
        self.books = 0; verses = 0; words = 0; details = 0
        for book in module.books {
            books += 1
            for chapter in book.chapters {
                add(headings: chapter.headings, book: book.bookNumber, chapter: chapter.chapterNumber)
                for verse in chapter.verses {
                    add(book: book.bookNumber, chapter: chapter.chapterNumber, verse: verse.verseNumber, text: verse.text,
                        details: [verse.runsJSON, verse.footnotesJSON, verse.crossRefsJSON], gloss: verse.gloss)
                }
            }
        }
    }

    private mutating func read(_ module: UUID, in container: ModelContainer) throws -> Bool {
        guard container.configurations.count == 1, let configuration = container.configurations.first,
              !configuration.isStoredInMemoryOnly else { return false }
        let store = try SQLiteDatabase(url: configuration.url, readOnly: true)
        let books = "from ZBIBLEBOOK b join ZBIBLEMODULE m on m.Z_PK = b.ZMODULE and m.ZID = ?"
        let id = [SQLiteDatabase.Value.blob(module.sqliteBlob)]
        try store.each("select count(*) \(books)", id) { self.books = Int($0.int(0)) }
        guard self.books > 0 else { return false }
        try store.each("""
            select b.ZBOOKNUMBER, c.ZCHAPTERNUMBER, c.ZHEADINGSJSON \(books) join ZBIBLECHAPTER c on c.ZBOOK = b.Z_PK
            where c.ZHEADINGSJSON is not null
            """, id) { row in
            let headings = try? JSONDecoder().decode([BibleHeading].self, from: Data(row.string(2).utf8))
            add(headings: headings, book: Int(row.int(0)), chapter: Int(row.int(1)))
        }
        try store.each("""
            select b.ZBOOKNUMBER, c.ZCHAPTERNUMBER, v.ZVERSENUMBER, v.ZTEXT, v.ZRUNSJSON, v.ZFOOTNOTESJSON, v.ZCROSSREFSJSON, v.ZGLOSS
            \(books) join ZBIBLECHAPTER c on c.ZBOOK = b.Z_PK join ZBIBLEVERSE v on v.ZCHAPTER = c.Z_PK
            """, id) { row in
            add(book: Int(row.int(0)), chapter: Int(row.int(1)), verse: Int(row.int(2)), text: row.string(3),
                details: (4...6).map { row.string($0) }, gloss: row.string(7))
        }
        return true
    }

    // Added up, so the order rows are read in does not matter.

    private mutating func add(book: Int, chapter: Int, verse: Int, text: String, details parts: [String?], gloss: String) {
        verses += 1
        let place = UInt64(book) << 32 | UInt64(chapter) << 16 | UInt64(verse)
        words &+= Self.mixed(Self.hash(text.utf8) ^ Self.mixed(place))
        for (index, part) in parts.enumerated() {
            guard let part, !part.isEmpty, part != "[]" else { continue }
            details &+= Self.mixed(Self.unordered(part) ^ Self.mixed(place &+ UInt64(index + 1) << 56))
        }
        if !gloss.isEmpty { details &+= Self.mixed(Self.hash(gloss.utf8) ^ Self.mixed(place &+ UInt64(4) << 56)) }
    }

    /// The same for JSON with its keys in any order: the encoder has none, and
    /// two rows with the same notes can differ in it. Texts and numbers count
    /// whole, everything between them mark by mark. Whole, "]," after a list in
    /// the middle was not "]}" after one at the end, and a Bible imported a
    /// second time was now and then another one.
    private static func unordered(_ json: String) -> UInt64 {
        var sum: UInt64 = 0, value = start, isInText = false, isEscaped = false
        for byte in json.utf8 {
            if isInText, byte != 0x22 || isEscaped {
                isEscaped = byte == 0x5C && !isEscaped
                value = joined(value, byte)
            } else if byte == 0x22 || !isWord(byte) {
                if isInText || value != start { sum &+= mixed(value) }
                value = start
                if byte == 0x22 { isInText.toggle() } else { sum &+= mixed(UInt64(byte)) }
            } else {
                value = joined(value, byte)
            }
        }
        return sum &+ mixed(value)
    }

    /// Of a number, `true` or `null`.
    private static func isWord(_ byte: UInt8) -> Bool {
        switch byte {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2B, 0x2D, 0x2E: true
        default: false
        }
    }

    private mutating func add(headings: [BibleHeading]?, book: Int, chapter: Int) {
        for heading in headings ?? [] {
            let place = UInt64(book) << 32 | UInt64(chapter) << 16 | UInt64(max(0, heading.beforeVerse))
            details &+= Self.mixed(Self.hash(heading.text.utf8) ^ Self.mixed(place ^ 0xFF << 56))
        }
    }

    private static let start: UInt64 = 0xcbf2_9ce4_8422_2325
    private static func joined(_ value: UInt64, _ byte: UInt8) -> UInt64 { (value ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
    private static func hash(_ bytes: some Sequence<UInt8>) -> UInt64 { bytes.reduce(start, joined) }

    private static func mixed(_ value: UInt64) -> UInt64 {
        var z = value &+ 0x9e37_79b9_7f4a_7c15
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
