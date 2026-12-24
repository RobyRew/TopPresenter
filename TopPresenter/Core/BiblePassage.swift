//
//  BiblePassage.swift
//  TopPresenter
//
//  Verses of one chapter and everything the output shows of them. The Bible
//  list, the preview panel, ⌘K, a session and the arrow keys each put this
//  together themselves, and a theme's heading and note boxes were filled or
//  empty depending on which of them the verse came from.
//

import Foundation

struct BiblePassage {
    let module: BibleModule?
    let book: BibleBook
    let chapter: BibleChapter
    /// In the order of their numbers; never empty.
    let verses: [BibleVerse]

    init?(module: BibleModule?, book: BibleBook?, chapter: BibleChapter?, verses: [BibleVerse]) {
        guard let book, let chapter, !verses.isEmpty else { return nil }
        self.module = module
        self.book = book
        self.chapter = chapter
        self.verses = verses.sorted { $0.verseNumber < $1.verseNumber }
    }

    init?(_ verse: BibleVerse) {
        self.init(module: verse.chapter?.book?.module, book: verse.chapter?.book, chapter: verse.chapter, verses: [verse])
    }

    var firstNumber: Int { verses[0].verseNumber }
    var lastNumber: Int { verses[verses.count - 1].lastNumber }

    /// "Ioan 3:16-18,20", in the language of the translation: it is what the
    /// congregation reads.
    var reference: String { "\(book.presentationName) \(chapter.chapterNumber):\(numbers.text)" }

    /// The same in the language of the app, for the operator.
    var localizedReference: String { BibleBookLocalization.localizedReference(reference) }

    /// There is a verse, so there is a number.
    var numbers: VerseNumbers { VerseNumbers(verses.map(\.numbers))! }

    // MARK: What the boxes of a theme show

    struct Layout: Hashable {
        /// "inline" or "newLine".
        var layout = "inline"
        var showNumbers = false
        var customEnabled = false
        /// {verses}, {ref} and {n}; without {verses} they come after it.
        var customText = ""

        var separator: String { layout == "newLine" ? "\n" : " " }
    }

    /// The words alone. What is on the output keeps them, not the verses: those
    /// are gone when their Bible is deleted, and reading them then ends the app.
    struct Words: Equatable {
        struct Verse: Equatable { var number: String, text: String }
        var verses: [Verse]
        var reference: String

        func text(_ layout: Layout) -> String {
            let joined = verses.map { layout.showNumbers ? "(\($0.number)) \($0.text)" : $0.text }.joined(separator: layout.separator)
            let template = layout.customText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard layout.customEnabled, verses.count > 1, !template.isEmpty else { return joined }
            let filled = template
                .replacingOccurrences(of: "{ref}", with: reference)
                .replacingOccurrences(of: "{n}", with: "\(verses.count)")
                .replacingOccurrences(of: "{verses}", with: joined)
            return template.contains("{verses}") ? filled : filled + layout.separator + joined
        }
    }

    var words: Words { Words(verses: verses.map { .init(number: $0.numberLabel, text: $0.text) }, reference: reference) }

    func text(_ layout: Layout = Layout()) -> String { words.text(layout) }

    /// Styles and Strong's numbers belong to one verse; several are plain.
    var runs: [VerseRun] { verses.count == 1 ? verses[0].runs : [] }
    var strongs: String { runs.compactMap(\.strong).joined(separator: " ") }
    var gloss: String { verses.map(\.gloss).filter { !$0.isEmpty }.joined(separator: " ") }
    var footnotes: String {
        verses.flatMap(\.footnotes).map { $0.marker.isEmpty ? $0.text : "\($0.marker) \($0.text)" }.joined(separator: "\n")
    }
    var crossReferences: String {
        let language = module?.language ?? ""
        return verses.flatMap(\.crossReferences).map { reference in
            let targets = reference.targets.map { BibleTarget.label($0, language: language) }.joined(separator: "; ")
            return [reference.label ?? "", targets].filter { !$0.isEmpty }.joined(separator: " ")
        }.filter { !$0.isEmpty }.joined(separator: "; ")
    }
    var heading: String {
        chapter.headings.filter { (firstNumber...max(firstNumber, lastNumber)).contains($0.beforeVerse) }.map(\.text).joined(separator: "\n")
    }
}

extension BibleVerse {
    /// The last of the verses printed as this one.
    var lastNumber: Int { max(verseNumber, VerseSpan.end(in: extensionsJSON) ?? 0) }
    var numberLabel: String { lastNumber == verseNumber ? "\(verseNumber)" : "\(verseNumber)-\(lastNumber)" }
    var numbers: ClosedRange<Int> { verseNumber...lastNumber }
}

nonisolated extension VerseNumbers {
    func includes(_ verse: BibleVerse) -> Bool { includes(verse.verseNumber, verse.lastNumber) }
}

extension BibleModule {
    /// A book of another translation in this one: by its place in the canon,
    /// by the number in the file when it has none.
    func book(canon: Int?, number: Int?) -> BibleBook? {
        let books = books.sorted { $0.bookNumber < $1.bookNumber }
        if let canon { return books.first { $0.canonicalNumber == canon } }
        return books.first { $0.bookNumber == number }
    }

    /// `verses`: nil for the whole chapter.
    @MainActor func passage(in book: BibleBook?, chapter number: Int, verses: VerseNumbers?) -> BiblePassage? {
        guard let book, let chapter = book.chapters.first(where: { $0.chapterNumber == number }) else { return nil }
        return BiblePassage(module: self, book: book, chapter: chapter, verses: chapter.verses.filter { verses?.includes($0) ?? true })
    }
}

extension Sequence<BibleVerse> {
    /// The verse a number is printed in: 17 is in "16-17".
    func verse(numbered number: Int) -> BibleVerse? {
        first { $0.verseNumber == number } ?? first { ($0.verseNumber...$0.lastNumber).contains(number) }
    }
}

// MARK: - Where a cross reference points

/// "Rom.8.28" and "Rom.8.28-Rom.8.30" (OSIS), "45.8.28" (MySword), "Ioan 3:16".
struct BibleTarget {
    let book: Int?
    let bookName: String
    let chapter: Int
    let verse: Int?
    private let isCoded: Bool
    private let places: String

    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        // "Bible.KJV:Rom.8.28": the work comes before the colon.
        let coded = text.firstIndex(of: ":").map { text[text.index(after: $0)...] }.flatMap { $0.contains(".") && !$0.contains(" ") ? $0 : nil } ?? text[...]
        let ends = coded.split(separator: "-", maxSplits: 1).map { $0.split(separator: ".") }
        if !coded.contains(where: \.isWhitespace), let first = ends.first, first.count >= 2, let chapter = Int(first[1]),
           let book = Int(first[0]) ?? OSISCanon.number(of: String(first[0])) {
            self.book = book
            bookName = ""
            self.chapter = chapter
            verse = first.count > 2 ? Int(first[2].prefix(while: \.isNumber)) : nil
            isCoded = true
            var places = verse.map { "\(chapter):\($0)" } ?? "\(chapter)"
            // "8.28-30", "Rom.8.28-Rom.8.30", "Rom.8.28-Rom.9.2"
            if ends.count > 1, let last = ends[1].last {
                let sameChapter = ends[1].count < 3 || Int(ends[1][1]) == chapter
                places += "-" + (sameChapter ? String(last) : ends[1].suffix(2).joined(separator: ":"))
            }
            self.places = places
            return
        }
        let parts = text.split(separator: ":", maxSplits: 1)
        // "Exod 7-10" opens at the first of its chapters.
        guard let left = parts.first?.split(separator: " "), left.count >= 2, let last = left.last, last.first?.isNumber == true,
              let chapter = Int(last.prefix(while: \.isNumber)) else { return nil }
        bookName = left.dropLast().joined(separator: " ")
        // The books outside the 66 may have only a number: "Book 67 3:16".
        // "Exod" is the coded name of a book, in a place written in words.
        book = bookName.lowercased().hasPrefix("book ") ? Int(bookName.dropFirst(5))
            : BibleBookLocalization.canonicalNumber(forName: bookName) ?? OSISCanon.number(of: bookName)
        self.chapter = chapter
        verse = parts.count > 1 ? Int(parts[1].prefix(while: \.isNumber)) : nil
        isCoded = false
        places = ""
    }

    /// A coded place in words; one written in words as it is.
    static func label(_ text: String, language: String) -> String {
        guard let target = BibleTarget(text), target.isCoded, let book = target.book,
              let name = BibleBookLocalization.name(number: book, language: language) ?? BibleBookNumbers.mapping[book]?.name else { return text }
        return "\(name) \(target.places)"
    }

    func book(in module: BibleModule) -> BibleBook? {
        let books = module.books.sorted { $0.bookNumber < $1.bookNumber }
        if !bookName.isEmpty {
            let name = bookName.lowercased()
            if let exact = books.first(where: { $0.abbreviation.lowercased() == name || $0.name.lowercased() == name }) { return exact }
        }
        if let book, let found = books.first(where: { $0.canonOrder == book }) { return found }
        // A shortened name last: "Fil" is Filipeni before it is Filimon.
        return bookName.isEmpty ? nil : books.first { $0.name.lowercased().hasPrefix(bookName.lowercased()) }
    }
}
