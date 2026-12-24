//
//  USFMBibleImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  USFM 3 (Unified Standard Format Markers, docs.usfm.bible): text with
//  backslash markers, one book to a file as a rule and a folder to a Bible, or
//  everything in one file.
//

import Foundation

nonisolated final class USFMBibleImporter: BibleImporter {
    let format: SupportedBibleFormat = .usfm

    static let fileExtensions: Set<String> = ["usfm", "sfm"]

    func parse(fileURL: URL) async throws -> BibleImportResult {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory) else {
            throw BibleImportError.fileNotFound
        }
        var books: [USFMReader.Book] = []
        if isDirectory.boolValue {
            let files = try FileManager.default.contentsOfDirectory(at: fileURL, includingPropertiesForKeys: nil)
                .filter { Self.fileExtensions.contains($0.pathExtension.lowercased()) }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            guard !files.isEmpty else {
                throw BibleImportError.invalidFormat(String(localized: "No USFM files found in directory", comment: "Import error"))
            }
            for file in files { books += try autoreleasepool { try Self.read(file) } }
        } else {
            books = try Self.read(fileURL)
        }
        let name = isDirectory.boolValue ? fileURL.lastPathComponent : fileURL.deletingPathExtension().lastPathComponent
        return try Self.result(books, fallbackName: name)
    }

    /// Whether the files of a folder are the books of one Bible: at least two,
    /// and no book twice. A folder of translations with a file for each is
    /// several Bibles, which used to be read as one with the verses of the last.
    static func isOneBible(folder: URL) -> Bool {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .filter { fileExtensions.contains($0.pathExtension.lowercased()) }
        guard files.count > 1 else { return false }
        var seen: Set<String> = []
        for file in files {
            for code in Set(bookCodes(in: file)) where !notScripture.contains(code) && !seen.insert(code).inserted { return false }
        }
        return !seen.isEmpty
    }

    /// The book codes in a file, from its \id lines, without reading the rest.
    static func bookCodes(in url: URL) -> [String] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        var codes: [String] = [], from = data.startIndex
        let marker = Data("\\id ".utf8)
        while let at = data.range(of: marker, in: from..<data.endIndex) {
            let code = data[at.upperBound...].drop { $0 == 0x20 }.prefix(3)
            codes.append(String(decoding: code, as: UTF8.self).uppercased())
            from = at.upperBound
        }
        return codes
    }

    private static func read(_ url: URL) throws -> [USFMReader.Book] {
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { throw BibleImportError.emptyFile }
        guard let content = TextFileDecoding.decode(data) else { throw BibleImportError.parsingFailed("Unreadable text encoding") }
        return USFMReader.books(in: content)
    }

    // MARK: Books → one Bible

    /// Front and back matter, glossaries and the like are not scripture.
    private static let notScripture: Set<String> = ["FRT", "BAK", "OTH", "INT", "GLO", "CNC", "TDX", "NDX",
                                                    "XXA", "XXB", "XXC", "XXD", "XXE", "XXF", "XXG"]

    static func result(_ read: [USFMReader.Book], fallbackName: String) throws -> BibleImportResult {
        var books: [BibleImportBook] = []
        var codes: [String: Int] = [:]
        // A code outside the tables goes after every known book, in the order read.
        var nextUnknown = 200
        for book in read where !notScripture.contains(book.code) && !book.chapters.isEmpty {
            if let index = codes[book.code] {
                // A long book in two files is one book. The same chapters twice
                // are two translations in one folder, and mixing them would
                // make a Bible nobody printed.
                let have = Set(books[index].chapters.map(\.chapterNumber))
                guard have.isDisjoint(with: book.chapters.map(\.chapterNumber)) else {
                    throw BibleImportError.invalidFormat(String(
                        localized: "\(books[index].name) is there twice: these files hold more than one translation", comment: "Import error"))
                }
                let old = books[index]
                books[index] = BibleImportBook(
                    name: old.name, bookNumber: old.bookNumber, testament: old.testament,
                    chapters: (old.chapters + book.chapters).sorted { $0.chapterNumber < $1.chapterNumber },
                    introduction: old.introduction, nameEnglish: old.nameEnglish, abbreviation: old.abbreviation)
                continue
            }
            let known = USFMBookIDs.mapping[book.code] ?? DeuterocanonicalBooks.book(usfm: book.code).map { ($0.name, $0.number) }
            var number = known?.number ?? 0
            if known == nil { number = nextUnknown; nextUnknown += 1 }
            // The running head, then the short title. The long one („El Primer
            // Libro de Moisés, llamado Génesis") is for a title page.
            let name = ["h", "toc2", "toc1", "mt"].lazy.compactMap { book.names[$0] }.first { !$0.isEmpty }
            codes[book.code] = books.count
            books.append(BibleImportBook(
                name: name ?? known?.name ?? book.code, bookNumber: number, testament: canonTestament(forBookNumber: number),
                chapters: book.chapters, introduction: book.introduction.isEmpty ? nil : book.introduction.joined(separator: "\n"),
                nameEnglish: known?.name ?? "", abbreviation: book.names["toc3"] ?? ""))
        }
        guard !books.isEmpty else {
            throw BibleImportError.invalidFormat(String(localized: "No books found in USFM content", comment: "Import error"))
        }
        books.sort { $0.bookNumber < $1.bookNumber }

        let name = commonName(read) ?? fallbackName
        var result = BibleImportResult(
            moduleName: name, abbreviation: BibleAbbreviation.declared(in: name),
            language: "",                       // USFM has no field for it: told from the book names and the text
            description: "", books: books)
        let runs = books.lazy.flatMap(\.chapters).flatMap(\.verses)
        result.hasWordsOfChrist = runs.contains(where: \.hasWordsOfChrist)
        result.hasStrongs = runs.contains { $0.runs?.contains { $0.strong != nil } == true }
        return result
    }

    /// What follows the code on the \id lines, when the books agree on it: the
    /// translation's name. One book alone usually has its own name there, and
    /// \mt is always the title of the BOOK; both made every Bible "Genesis".
    private static func commonName(_ books: [USFMReader.Book]) -> String? {
        var seen: [String: Int] = [:]
        for book in books {
            let words = book.identification.split(separator: " ").drop {
                let word = $0.lowercased()
                return word.hasSuffix(".sfm") || word.hasSuffix(".usfm") || word.allSatisfy { !$0.isLetter }
            }
            let name = words.joined(separator: " ")
            if !name.isEmpty { seen[name, default: 0] += 1 }
        }
        guard let best = seen.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), best.value > 1, best.value * 2 >= books.count else { return nil }
        return best.key
    }
}

// MARK: - Reading the markers

/// Reads USFM as one stream of markers and words. A line break is white space
/// in USFM and nothing more: read line by line, the words after a note at the
/// start of a line were dropped, and a note that ran on to a second line stayed
/// in the verse.
nonisolated struct USFMReader {
    struct Book {
        var code: String
        /// What the \id line says after the code.
        var identification = ""
        /// h, toc1, toc2, toc3, mt.
        var names: [String: String] = [:]
        var introduction: [String] = []
        var chapters: [BibleImportChapter] = []
    }

    static func books(in content: String) -> [Book] {
        var reader = USFMReader(bytes: Array(content.utf8))
        reader.read()
        return reader.books
    }

    /// Where the words being read go.
    private enum Place: Equatable {
        case nowhere, identification, field(String), introduction, chapterNumber, heading(Int), parallel, verseNumber, body
    }

    private struct Note {
        var marker: String
        var isReference: Bool
        var caller: String?
        /// The part of the note being read: fr, ft, fq, xo, xt…
        var field = ""
        var text = ""
        var targets = ""
    }

    private struct Word { var text = ""; var attributes = ""; var kind = "plain" }

    private let bytes: [UInt8]
    private var books: [Book] = []
    private var book: Book?
    private var chapter: BibleChapterBuilder?
    private var place = Place.nowhere
    private var buffer = ""
    /// Words of a chapter before its first verse number.
    private var beforeVerses = ""
    /// Read before the `\c` of their chapter: "\ms1 BOOK 2" above Psalm 42.
    private var nextHeadings: [(text: String, level: Int)] = []
    private var styles: [(marker: String, kind: String)] = []
    private var note: Note?
    private var word: Word?
    /// Inside something that is not the text: a picture, an alternate number.
    private var dropping: String?
    private var inSidebar = false

    private init(bytes: [UInt8]) { self.bytes = bytes }

    // MARK: Markers

    private static let styleKinds = ["wj": "woc", "add": "add", "addpn": "add", "nd": "divineName", "qt": "quote"]
    private static let notes: Set<String> = ["f", "fe", "ef", "x", "ex"]
    private static let dropped: Set<String> = ["va", "vp", "ca", "fig", "rq", "pro", "cat"]
    private static let introductions: Set<String> = ["imt", "imte", "is", "ip", "ipi", "im", "imi", "ipq", "imq", "ipr", "iq", "ili", "iot", "io", "iex"]
    private static let silent: Set<String> = ["ide", "usfm", "sts", "rem", "toca", "mte", "cl", "cp", "mr", "sr", "sd", "lit", "ie", "ib", "periph", "restore"]
    private static let paragraphs: Set<String> = [
        "p", "m", "po", "pr", "cls", "pmo", "pm", "pmc", "pmr", "pi", "mi", "nb", "pc", "ph", "b", "pb", "phi", "ps", "psi",
        "li", "lh", "lf", "lim", "q", "qr", "qc", "qm", "qd", "tr", "th", "thr", "tc", "tcr",
    ]

    private mutating func read() {
        var at = 0
        while at < bytes.count {
            guard bytes[at] == 0x5C else {                  // "\"
                let start = at
                while at < bytes.count, bytes[at] != 0x5C { at += 1 }
                text(String(decoding: bytes[start..<at], as: UTF8.self))
                continue
            }
            at += 1
            if at < bytes.count, bytes[at] == 0x2B { at += 1 }          // "+": inside another marker
            let start = at
            while at < bytes.count, Self.isNamePart(bytes[at]) { at += 1 }
            let name = String(decoding: bytes[start..<at], as: UTF8.self).lowercased()
            if at < bytes.count, bytes[at] == 0x2A {                    // "*"
                at += 1
                if !name.isEmpty { close(name) }
                continue
            }
            guard !name.isEmpty else { continue }
            if let end = milestoneEnd(name, from: at) {
                milestone(name, attributes: String(decoding: bytes[at..<end], as: UTF8.self))
                at = end + 2
                continue
            }
            // One space ends the marker and is not part of the text.
            if at < bytes.count, bytes[at] == 0x20 { at += 1 }
            open(name)
        }
        finishBook()
    }

    private static func isNamePart(_ byte: UInt8) -> Bool {
        (0x61...0x7A).contains(byte) || (0x41...0x5A).contains(byte) || (0x30...0x39).contains(byte) || byte == 0x2D || byte == 0x5F
    }

    /// A milestone is a marker that closes itself: "\qt-s |who="Pilate"\*",
    /// "\ts\*". Returns where its "\*" is.
    private func milestoneEnd(_ name: String, from start: Int) -> Int? {
        var at = start
        while at < bytes.count, bytes[at] == 0x20 { at += 1 }
        guard at < bytes.count, bytes[at] == 0x7C || bytes[at] == 0x5C else { return nil }
        while at + 1 < bytes.count, bytes[at] != 0x5C { at += 1 }
        return at + 1 < bytes.count && bytes[at + 1] == 0x2A ? at : nil
    }

    private mutating func milestone(_ name: String, attributes: String) {
        guard name.hasPrefix("qt") else { return }
        if name.hasSuffix("-s") {
            styles.append(("qt-", attributes.lowercased().contains("jesus") ? "woc" : "plain"))
        } else if name.hasSuffix("-e"), let last = styles.lastIndex(where: { $0.marker == "qt-" }) {
            styles.remove(at: last)
        }
    }

    private mutating func open(_ name: String) {
        // "\v16" without its space, and "\q2": a name and a number.
        let base = String(name.prefix { !$0.isNumber })
        let level = Int(name.dropFirst(base.count).prefix(while: \.isNumber)) ?? 1

        if note != nil {
            if base == "v" || base == "c" || base == "id" { closeNote() } else { noteField(name); return }
        }
        if inSidebar { if base == "esbe" { inSidebar = false }; return }
        if dropping != nil, !(Self.paragraphs.contains(base) || base == "v" || base == "c" || base == "id") { return }
        dropping = nil

        switch base {
        case "id":
            finishBook()
            place = .identification
        case "h": begin(level == 1 ? .field("h") : .nowhere)
        case "toc": begin(.field(name))
        case "mt": begin(.field("mt"))
        case "c":
            endParagraph()
            nextHeadings += chapter?.takeWaitingHeadings() ?? []
            finishChapter()
            place = .chapterNumber
            if name.count > 1 { startChapter(level) }
        case "v":
            endParagraph(keepingStyles: true)
            place = .verseNumber
            if name.count > 1 { startVerse(level, through: nil) }
        case "ms": begin(.heading(1))
        case "s": begin(.heading(level))
        case "d", "cd": begin(.heading(2))
        case "sp", "qa": begin(.heading(3))
        case "r": begin(.parallel)
        case "esb":
            endParagraph()
            inSidebar = true
        case _ where Self.introductions.contains(base): begin(.introduction)
        case _ where Self.silent.contains(base): begin(.nowhere)
        case _ where Self.paragraphs.contains(base):
            begin(.body)
            chapter?.space()
            if base == "q" || base == "qm" { chapter?.poetry(indent: level) } else if base != "b" { chapter?.poetry(indent: nil) }
        case _ where Self.notes.contains(base): note = Note(marker: base, isReference: base.hasSuffix("x"))
        case _ where Self.dropped.contains(base): dropping = base
        case "w", "rb":
            closeWord()
            word = Word(kind: VerseStyle.kind(of: styles.map(\.kind)))
        default:
            if let kind = Self.styleKinds[base] { styles.append((base, kind)) }
            // Any other marker styles words that are still the text.
        }
    }

    private mutating func close(_ name: String) {
        let base = String(name.prefix { !$0.isNumber })
        if let open = note {
            if base == open.marker { closeNote() } else { note?.field = "" }
            return
        }
        if let open = dropping {
            if base == open { dropping = nil }
            return
        }
        if base == "w" || base == "rb" { closeWord(); return }
        if let last = styles.lastIndex(where: { $0.marker == base }) { styles.remove(at: last) }
    }

    // MARK: Words

    private mutating func text(_ raw: String) {
        if inSidebar || dropping != nil { return }
        if note != nil { noteText(raw); return }
        if word != nil {
            let parts = raw.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            if word?.attributes.isEmpty == true { word?.text += parts[0] }
            if parts.count > 1 { word?.attributes += parts[1] }
            return
        }
        // What follows "|" describes the words before it.
        var words = raw.prefix { $0 != "|" }
        switch place {
        case .nowhere: return
        case .identification, .field, .introduction, .heading, .parallel: buffer += words
        case .chapterNumber:
            let digits = words.drop(while: \.isWhitespace).prefix { !$0.isWhitespace }
            guard !digits.isEmpty else { return }
            startChapter(VerseNumber.read(digits)?.first ?? (chapter?.number ?? book?.chapters.last?.chapterNumber ?? 0) + 1)
        case .verseNumber:
            words = words.drop(while: \.isWhitespace)
            guard !words.isEmpty else { return }
            let label = words.prefix { !$0.isWhitespace }
            if let span = VerseNumber.read(label) {
                startVerse(span.first, through: span.last)
                words = words.dropFirst(label.count)
            } else {
                place = .body                      // a number is missing: the words are not
            }
            append(words)
        case .body: append(words)
        }
    }

    private mutating func append(_ words: Substring) {
        guard chapter != nil else { return }
        // "~" is a space that does not break, "//" a place where a line may.
        let plain = words.contains("~") || words.contains("//")
            ? Substring(words.replacingOccurrences(of: "~", with: " ").replacingOccurrences(of: "//", with: " ")) : words
        guard chapter?.isInVerse == true else { beforeVerses += plain; return }
        chapter?.append(plain, style: VerseStyle(kind: VerseStyle.kind(of: styles.map(\.kind))))
    }

    private mutating func closeWord() {
        guard let closed = word else { return }
        word = nil
        guard case .body = place, chapter?.isInVerse == true else {
            if place != .nowhere { text(closed.text) }
            return
        }
        let attributes = Self.attributes(closed.attributes)
        func value(_ names: String...) -> String? { names.lazy.compactMap { attributes[$0] }.first { !$0.isEmpty } }
        // A bare "|H1234" stands for the lemma; so does "|grace", which is none.
        let bare = value("", "lemma")?.uppercased()
        let isNumber = bare.map { ($0.hasPrefix("G") || $0.hasPrefix("H")) && $0.count > 1 && $0.dropFirst().allSatisfy(\.isNumber) } ?? false
        let strong = value("strong", "x-strong")?.uppercased().replacingOccurrences(of: ",", with: " ") ?? (isNumber ? bare : nil)
        chapter?.append(closed.text, style: VerseStyle(
            kind: closed.kind, strong: strong.map { BibleChapterBuilder.tidy($0) }, morph: value("x-morph", "morph"), gloss: value("gloss", "x-gloss")))
    }

    /// `lemma="grace" strong="G5485"`; a value without a name is kept as "".
    private static func attributes(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        var rest = Substring(text)
        while let equals = rest.firstIndex(of: "=") {
            let name = rest[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let after = rest[rest.index(after: equals)...].drop { $0 == " " }
            guard let quote = after.first, quote == "\"" || quote == "'" else { break }
            let value = after.dropFirst().prefix { $0 != quote }
            out[name] = String(value)
            rest = after.dropFirst(value.count + 2)
        }
        if out.isEmpty { out[""] = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return out
    }

    // MARK: Notes

    private mutating func noteField(_ name: String) {
        note?.field = name
        note?.text += " "
        note?.targets += name == "xt" ? ";" : ""
    }

    private mutating func noteText(_ raw: String) {
        var words = raw.prefix { $0 != "|" }
        if note?.caller == nil {
            // "+", "-" or the letter to print, before the note itself.
            words = words.drop(while: \.isWhitespace)
            let caller = words.prefix { !$0.isWhitespace }
            let isCaller = (1...2).contains(caller.count) || words.dropFirst(caller.count).allSatisfy(\.isWhitespace)
            note?.caller = isCaller ? String(caller) : ""
            if isCaller { words = words.dropFirst(caller.count) }
        }
        switch note?.field {
        case "fr", "xo", "xop": break           // the verse the note is on, which is known
        case "xt": note?.targets += words; note?.text += words
        default: note?.text += words
        }
    }

    private mutating func closeNote() {
        guard let closed = note else { return }
        note = nil
        let onHeading = switch place { case .heading, .parallel: true; default: false }
        if closed.isReference {
            let named = BibleChapterBuilder.targets(in: closed.targets)
            chapter?.reference(named.isEmpty ? BibleChapterBuilder.targets(in: closed.text) : named, onHeading: onHeading)
        } else {
            chapter?.footnote(closed.text, marker: closed.caller ?? "", onHeading: onHeading)
        }
    }

    // MARK: Paragraphs, chapters, books

    private mutating func begin(_ new: Place) {
        endParagraph()
        place = new
    }

    private mutating func endParagraph(keepingStyles: Bool = false) {
        closeNote()
        closeWord()
        dropping = nil
        if !keepingStyles { styles = [] }
        let words = BibleChapterBuilder.tidy(buffer)
        buffer = ""
        guard !words.isEmpty else { return }
        switch place {
        case .identification:
            let code = words.prefix { !$0.isWhitespace }
            book = Book(code: code.uppercased(), identification: String(words.dropFirst(code.count)).trimmingCharacters(in: .whitespaces))
        case .field(let name):
            let before = book?.names[name].map { $0 + " " } ?? ""
            book?.names[name] = before + words
        case .introduction: if chapter == nil { book?.introduction.append(words) }
        case .heading(let level): if chapter == nil { nextHeadings.append((words, level)) } else { chapter?.heading(words, level: level) }
        case .parallel: chapter?.reference(BibleChapterBuilder.targets(in: words), onHeading: true)
        default: break
        }
    }

    private mutating func startChapter(_ number: Int) {
        chapter = BibleChapterBuilder(number: number)
        for heading in nextHeadings { chapter?.heading(heading.text, level: heading.level) }
        nextHeadings = []
        beforeVerses = ""
        place = .body
    }

    private mutating func startVerse(_ number: Int, through end: Int?) {
        // Text without a \c before it is chapter 1 of a one-chapter book.
        if chapter == nil { startChapter(1) }
        // A psalm's title that was not marked as one.
        if chapter?.currentVerse == nil { chapter?.heading(beforeVerses, level: 2) }
        beforeVerses = ""
        chapter?.startVerse(number, through: end)
        place = .body
    }

    private mutating func finishChapter() {
        if let done = chapter?.chapter() { book?.chapters.append(done) }
        chapter = nil
    }

    private mutating func finishBook() {
        endParagraph()
        finishChapter()
        if let book { books.append(book) }
        book = nil
        nextHeadings = []
        place = .nowhere
        inSidebar = false
    }
}
