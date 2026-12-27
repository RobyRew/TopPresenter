//
//  BibleReferenceParser.swift
//  TopPresenter
//
//  Pure, testable parser for Bible reference queries against the ACTIVE
//  translation's book list: "ioan 3:16", "1 cor 13 4-7", "ps 23", "geneza 1",
//  plus BARE book names ("apocalipsa" → open the book).
//  Diacritic/case-insensitive, matches book-name prefixes AND abbreviations,
//  tolerates ":" or space between chapter and verse, "-" ranges and lists
//  ("3:16-18,20"), and clamps impossible verse numbers against the indexed
//  per-chapter counts.
//

import Foundation

nonisolated struct BibleReferenceMatch: Sendable, Equatable {
    let bookNumber: Int
    /// The module's OWN name for the book — what goes to the live output, where
    /// the audience is reading this translation.
    let bookName: String
    let chapter: Int
    /// nil for the whole chapter.
    let verses: VerseNumbers?
    /// The query was JUST a book name ("apocalipsa") — chapter defaults to 1;
    /// the palette renders it as „Deschide cartea".
    var isBookOnly: Bool = false
    /// Of the translation: a file may have its names in another one than its text.
    var language = ""

    /// Whether a verse of this chapter is asked for: all are, without a number.
    func includes(_ verse: VerseIndexEntry) -> Bool { verses?.includes(verse.verse, verse.lastVerse) ?? true }

    /// "Ioan 3:16-18,20", "Ioan 3" or "Ioan", with the book as given.
    func label(book: String) -> String {
        isBookOnly ? book : "\(book) \(chapter)" + (verses.map { ":\($0.text)" } ?? "")
    }

    /// For the rows the OPERATOR reads, as the setting for the names of books
    /// says. It was always the app's language: "Genesis 1" was found under a list
    /// that said "Geneza".
    var bookDisplayName: String { BibleBookLocalization.nameMode == .app ? BibleBookLocalization.localizedName(for: bookName) : BibleBookLocalization.localizedName(for: bookName, language: language) }
}

nonisolated enum BibleReferenceParser {
    /// Parse a query against a book list. Returns nil when the query doesn't
    /// look like a reference (and isn't a bare book name).
    static func parse(_ query: String, books: [BookIndexEntry]) -> BibleReferenceMatch? {
        let folded = normalize(searchFold(query.trimmingCharacters(in: .whitespacesAndNewlines)))
        guard !folded.isEmpty, !books.isEmpty else { return nil }

        // "1 cor 13:4-7" → book part may START with a digit ("1 cor", "2 imp"),
        // then chapter, optional verse, optional "-end".
        // The `\.?` after the leading digit is for German ordinals — "1. Mose 1",
        // "2. Korinther 5:17" — which otherwise fell through to the bare-book
        // path and matched nothing.
        // Chapter and verse are separated by ':', ',' or '.' ("Juan 3,16",
        // "Joh 3.16") or a space. Groups: 1 book, 2 chapter, 3 what separates
        // it from 4, the verses; or 5, the end of "Ioan 3-4".
        let verses = #"\d+(?:\s*-\s*\d+(?:\s*:\s*\d+)?)?(?:\s*[,.;]\s*\d+(?:\s*-\s*\d+)?)*"#
        let pattern = #"^(\d?\s*\.?\s*[\p{L}][\p{L}\s.]*?)\s+(\d+)(?:(\s*[:,.]\s*|\s+)("# + verses
            + #")|\s*-\s*(?:\d+\s*[:,.]\s*)?(\d+))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)),
              let bookRange = Range(match.range(at: 1), in: folded),
              let chapterRange = Range(match.range(at: 2), in: folded)
        else {
            // No trailing numbers → maybe the query IS a book name ("apocalipsa").
            return bareBook(folded, books: books)
        }

        let bookQuery = folded[bookRange]
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "  ", with: " ")
        let typedChapter = Int(folded[chapterRange]) ?? 0
        guard typedChapter > 0, !bookQuery.isEmpty else { return nil }

        func group(_ index: Int) -> Substring? { Range(match.range(at: index), in: folded).map { folded[$0] } }
        var chapter = typedChapter
        var spans = group(4).map { Self.spans($0, after: typedChapter, sign: group(3)?.first { !$0.isWhitespace }) } ?? []

        // Only books that HAVE this chapter compete. The shortest-name
        // tie-break used to run first: „Phil 4:13" became Philemon (one
        // chapter) and then nothing. A one-chapter book also answers to
        // „Iuda 3" (chapter 1, verse 3).
        let fitting = books.filter { book in
            Self.hasChapter(book, typedChapter) || (spans.isEmpty && Self.isOneChapter(book))
        }
        guard let book = bestBook(for: bookQuery, in: fitting) else { return nil }
        if !Self.hasChapter(book, chapter) {
            // A one-chapter book answers only when it is the book the name
            // means among ALL books. „Ioan 22" names John, which has no
            // chapter 22 and so was not in `fitting`; the loose word match
            // then found „2 Ioan" there and opened it.
            guard bestBook(for: bookQuery, in: books)?.bookNumber == book.bookNumber else { return nil }
            // „Iuda 3-5" → 1:3-5.
            spans = [typedChapter...max(typedChapter, group(5).flatMap { Int($0) } ?? typedChapter)]
            chapter = 1
        }
        // Else „Ioan 3-4": a chapter range opens chapter 3.

        // Verse sanity against the indexed counts: "Apocalipsa 22:420" must not
        // offer a verse that doesn't exist — an impossible START drops to a
        // chapter reference; an impossible END clamps to the last verse.
        if let last = book.verseCounts[chapter], last > 0 {
            spans = spans.filter { $0.lowerBound <= last }.map { $0.lowerBound...min($0.upperBound, last) }
        }
        return BibleReferenceMatch(bookNumber: book.bookNumber, bookName: book.name, chapter: chapter, verses: VerseNumbers(spans))
    }

    /// "16-18,20" as 16...18 and 20.
    ///
    /// The number after a dash is a CHAPTER when what follows it also stands
    /// between chapter and verse: "5:1-7:29" and "5,1-7,29" are read up to the
    /// end of chapter 5, "3:16-18,20" and "3,16-18.20" are lists. The comma
    /// used to make a chapter of 18 in "3:16-18,20", which is how the app
    /// itself writes a selection with a gap, and all of 16-36 went on screen.
    private static func spans(_ list: Substring, after chapter: Int, sign: Character?) -> [ClosedRange<Int>] {
        let numbers = list.split { !$0.isNumber }.map { Int($0) ?? .max }
        let signs = list.filter { !$0.isNumber && !$0.isWhitespace }.map(\.self)
        var spans: [ClosedRange<Int>] = [], at = 0
        while at < numbers.count {
            let first = numbers[at]
            guard signs.indices.contains(at), signs[at] == "-" else { spans.append(first...first); at += 1; continue }
            let last = numbers[at + 1]
            if at == 0, signs.count > 1, signs[1] == ":" || signs[1] == sign {
                // "3:16-3:18" stays in its chapter.
                spans.append(first...max(first, last > chapter ? .max : numbers[2]))
                at += 3
            } else {
                spans.append(first...max(first, last))
                at += 2
            }
        }
        // A number too long to be one; at the end of a range it is all the rest.
        let numbered = spans.filter { $0.lowerBound < .max }
        return numbered.isEmpty ? spans : numbered
    }

    /// Roman and spelled-out ordinals become digits („II Timotei" → „2
    /// timotei", "first john" → "1 john"); en and em dashes become '-'. „II
    /// Timothy 3:16" used to open 1 Timothy, and a pasted „3:16–18" matched
    /// nothing.
    static func normalize(_ folded: String) -> String {
        var s = folded.replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
        let ordinals = [("iii ", "3 "), ("ii ", "2 "), ("i ", "1 "),
                        ("third ", "3 "), ("second ", "2 "), ("first ", "1 ")]
        for (word, digit) in ordinals where s.hasPrefix(word) {
            s = digit + s.dropFirst(word.count)
            break
        }
        return s
    }

    /// The book has this chapter NUMBER. The per-chapter verse counts are
    /// keyed by real numbers; comparing with the chapter COUNT rejected
    /// „Dan 8:1" in a module whose Daniel holds only chapters 6 and 8.
    static func hasChapter(_ book: BookIndexEntry, _ chapter: Int) -> Bool {
        if !book.verseCounts.isEmpty { return book.verseCounts[chapter] != nil }
        return book.chapterCount == 0 || chapter <= book.chapterCount
    }

    static func isOneChapter(_ book: BookIndexEntry) -> Bool {
        book.verseCounts.isEmpty ? book.chapterCount == 1 : Set(book.verseCounts.keys) == [1]
    }

    /// "1 jn" and "1jn" are the same key: digit-led keys are compared without
    /// spaces, since the table stores "1jn" and people type "1 Jn".
    static func compact(_ key: String) -> String {
        key.first?.isNumber == true ? key.replacingOccurrences(of: " ", with: "") : key
    }

    /// A query that is ONLY a book name (or a ≥3-char prefix / exact abbrev):
    /// "apocal", "apocalipsa", "1 ioan", "fa". STRICT matching — never the
    /// fuzzy word fallback (a lyric word must not hijack the reference slot).
    private static func bareBook(_ folded: String, books: [BookIndexEntry]) -> BibleReferenceMatch? {
        var matches = books.filter {
            $0.folded == folded || (!$0.abbreviationFolded.isEmpty && $0.abbreviationFolded == folded)
        }
        if matches.isEmpty, folded.count >= 3 {
            matches = books.filter { $0.folded.hasPrefix(folded) }
        }
        var book = matches.min(by: { $0.folded.count < $1.folded.count })
        // Nothing under the module's own wording — try every other language's
        // name for the same books. ≥3 characters, because with no chapter number
        // to anchor it a two-letter alias would turn ordinary words typed in the
        // palette into Bible references.
        if book == nil { book = aliasBook(folded, in: books, minLength: 3) }
        guard let book else { return nil }
        return BibleReferenceMatch(bookNumber: book.bookNumber, bookName: book.name,
                                   chapter: 1, verses: nil, isBookOnly: true)
    }

    /// The book a query names in SOME language, matched through
    /// `BibleBookLocalization`.
    ///
    /// Each entry is identified by its NAME, never by `bookNumber` — an OSIS
    /// file numbers books with a running counter, so an NT-only module has
    /// Matthew at 1 and matching "genesis" against the number would open it.
    /// Shortest matching key wins, the same tie-break the name paths use.
    static func aliasBook(_ foldedQuery: String, in books: [BookIndexEntry],
                          minLength: Int, exactOnly: Bool = false) -> BookIndexEntry? {
        let q = compact(BibleBookLocalization.matchKey(foldedQuery))
        guard q.count >= minLength, !q.isEmpty else { return nil }
        var best: (book: BookIndexEntry, keyLength: Int)?
        for book in books {
            guard let number = BibleBookLocalization.canonicalNumber(forName: book.name) else { continue }
            for raw in BibleBookLocalization.searchKeys(number: number) {
                let key = compact(raw)
                guard key == q || (!exactOnly && q.count >= 3 && key.hasPrefix(q)) else { continue }
                if best == nil || key.count < best!.keyLength { best = (book, key.count) }
            }
        }
        return best?.book
    }

    /// Best book for a folded name fragment: exact name/abbrev → name prefix →
    /// abbrev prefix → word-boundary contains. Shortest name wins ties (so
    /// "ioan" prefers "Ioan" over "1 Ioan").
    static func bestBook(for foldedQuery: String, in books: [BookIndexEntry]) -> BookIndexEntry? {
        let q = foldedQuery
        if let exact = books.first(where: { $0.folded == q || $0.abbreviationFolded == q }) {
            return exact
        }
        // A standard abbreviation typed in full beats a name that merely
        // starts with it: "phil" is Philippians, "jud" Judges, not the
        // shorter-named Philemon and Jude.
        if let curated = aliasBook(q, in: books, minLength: 2, exactOnly: true) { return curated }
        let namePrefix = books.filter { $0.folded.hasPrefix(q) }
        if !namePrefix.isEmpty {
            return namePrefix.min { $0.folded.count < $1.folded.count }
        }
        let abbrevPrefix = books.filter { !$0.abbreviationFolded.isEmpty && $0.abbreviationFolded.hasPrefix(q) }
        if !abbrevPrefix.isEmpty {
            return abbrevPrefix.min { $0.folded.count < $1.folded.count }
        }
        // The module's own wording has had its turn — now the same book under
        // any other language's name or a standard abbreviation, so "genesis 1"
        // and "gen 1" reach a Cornilescu module and "geneza 1" an English one.
        // A chapter number follows, so even a two-letter shortcut is unambiguous
        // here; the bare-book path is the one that has to stay strict.
        if let alias = aliasBook(q, in: books, minLength: 1) { return alias }
        // "1 cor" → last word prefix-matches a word of the name with same leading digit.
        let words = q.split(separator: " ")
        guard let last = words.last, last.count >= 2 else { return nil }
        let leadingDigit = q.first?.isNumber == true ? String(q.first!) : nil
        let fuzzy = books.filter { book in
            if let d = leadingDigit, !book.folded.hasPrefix(d) { return false }
            return book.folded.split(separator: " ").contains { $0.hasPrefix(last) }
        }
        return fuzzy.min { $0.folded.count < $1.folded.count }
    }
}
