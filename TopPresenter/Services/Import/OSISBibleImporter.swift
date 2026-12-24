//
//  OSISBibleImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  OSIS 2.1.1 (Open Scripture Information Standard), read by CrossWire's rules
//  for Bibles. Verses, chapters and quotations come either as elements around
//  their text or as pairs of empty ones, <verse sID="x"/> … <verse eID="x"/>,
//  because a verse may begin in one paragraph and end in another.
//

import Foundation

nonisolated final class OSISBibleImporter: BibleImporter {
    let format: SupportedBibleFormat = .osisXML

    func parse(fileURL: URL) async throws -> BibleImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw BibleImportError.fileNotFound }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw BibleImportError.emptyFile }

        let reader = OSISReader()
        try reader.read(data)
        guard !reader.books.isEmpty else {
            throw BibleImportError.invalidFormat(String(localized: "No books found in OSIS file", comment: "Import error"))
        }
        let work = reader.work
        var result = BibleImportResult(
            moduleName: work["title"] ?? fileURL.deletingPathExtension().lastPathComponent,
            abbreviation: reader.abbreviation,
            language: work["language"] ?? reader.language,      // "" when undeclared: told from the names and the text
            description: work["description"] ?? "",
            books: reader.books)
        result.copyright = work["rights"] ?? ""
        result.textSource = work["source"] ?? ""
        result.versification = work["refsystem"].flatMap { $0.split(separator: ".").last.map { $0.lowercased() } }
        result.year = work["date"].flatMap { Int($0.prefix(while: \.isNumber)) }.flatMap { (1000...2999).contains($0) ? $0 : nil }
        let verses = result.books.lazy.flatMap(\.chapters).flatMap(\.verses)
        result.hasWordsOfChrist = verses.contains(where: \.hasWordsOfChrist)
        result.hasStrongs = verses.contains { $0.runs?.contains { $0.strong != nil } == true }
        return result
    }
}

nonisolated private final class OSISReader: BibleXMLReader {
    private(set) var language = ""
    /// The header describes the text and the works it refers to (Strong's, a
    /// reference system), each in a <work>.
    private var works: [(id: String, fields: [String: String])] = []
    private var mainWork = ""

    private struct OpenBook { var id: String; var isMilestone: Bool; var introduction: [String] = [] }
    private var book: OpenBook?
    private var unknownBooks = 0
    /// Headings that come before the chapter they belong to.
    private var headings: [(text: String, level: Int)] = []
    private var introductionDepth = 0

    private struct Heading { var level: Int; var type: String }
    private var openHeadings: [Heading] = []
    private struct Note { var isReference: Bool; var marker: String; var targets: [String] = [] }
    private var note: Note?
    /// Ids of the quotations of Jesus that are open as milestones.
    private var openQuotations: [String: String] = [:]

    var work: [String: String] { (works.first { $0.id == mainWork } ?? works.first)?.fields ?? [:] }

    var abbreviation: String {
        // "KJV", or the last part of "Bible.en.KJV".
        let id = mainWork.isEmpty ? works.first?.id ?? "" : mainWork
        let short = id.split(separator: ".").last.map(String.init) ?? ""
        return ["bible", "osis", "text"].contains(short.lowercased()) ? "" : short
    }

    override func reset() {
        super.reset()
        language = ""; works = []; mainWork = ""; book = nil; unknownBooks = 0; headings = []
        introductionDepth = 0; openHeadings = []; note = nil; openQuotations = [:]
    }

    // MARK: Elements

    override func start(_ name: String, _ a: [String: String]) -> Effect {
        switch name {
        case "osistext":
            mainWork = a["osisIDWork"] ?? ""
            language = a["xml:lang"] ?? a["lang"] ?? ""
            return .none
        case "work":
            works.append((a["osisWork"] ?? "", [:]))
            return .none
        case "revisiondesc": return .drop
        case "language", "description", "rights", "source", "refsystem", "date", "identifier", "publisher", "creator", "contributor", "coverage", "format", "subject", "type", "scope", "relation", "castlist", "teiheader":
            return book == nil ? .capture : .none

        case "div": return startDivision(a)
        case "chapter": return startChapter(a)
        case "verse": return startVerse(a)

        case "title":
            if book == nil { return .capture }
            let type = a["type"]?.lowercased() ?? ""
            openHeadings.append(Heading(level: Int(a["level"] ?? "") ?? (["psalm", "sub"].contains(type) || a["canonical"] == "true" ? 2 : 1), type: type))
            return .capture
        case "speaker":
            guard book != nil else { return .capture }
            openHeadings.append(Heading(level: 3, type: "speaker"))
            return .capture

        case "note":
            guard note == nil else { return .none }
            let type = a["type"]?.lowercased() ?? ""
            // The marks a word processor left ("x-strongsMarkup") are no notes.
            guard !type.contains("strongsmarkup") else { return .drop }
            note = Note(isReference: type.contains("cross") || type == "parallel", marker: a["n"] ?? "")
            return .capture
        case "reference":
            if let target = a["osisRef"], !target.isEmpty { note?.targets.append(target) }
            return .none

        case "q": return startQuotation(a)
        case "transchange": return .style("add")
        case "divinename": return .style("divineName")
        case "seg" where a["type"]?.lowercased().contains("otpassage") == true: return .style("quote")
        case "w":
            return .word(VerseStyle(strong: Self.strong(a["lemma"]), morph: Self.morphology(a["morph"]), gloss: a["gloss"]))

        case "l":
            lineBreak()
            if a["eID"] == nil { builder?.poetry(indent: max(1, Int(a["level"] ?? "") ?? 1)) }
            return .none
        case "p":
            lineBreak()
            builder?.poetry(indent: nil)
            return .none
        case "lb", "lg", "item", "list", "row", "cell", "milestone", "closer", "salute", "signed": lineBreak(); return .none
        case "figure", "index": return .drop
        case "rdggroup" where note == nil: return .drop
        default: return .none
        }
    }

    override func end(_ name: String) {
        switch name {
        case "l", "p", "lg", "item", "list", "row", "cell", "closer", "salute", "signed", "div": lineBreak()
        default: break
        }
    }

    override func captured(_ name: String, _ text: String) {
        switch name {
        case "title", "speaker":
            guard let heading = openHeadings.popLast() else {
                if name == "title" { setWork(name, text) }
                return
            }
            // "Chapter 1" and the title page are printed by the app itself.
            guard !["chapter", "main", "runninghead", "scope"].contains(heading.type), introductionDepth == 0 else { return }
            if heading.type == "parallel" {
                builder?.reference(BibleChapterBuilder.targets(in: text), onHeading: true)
            } else if builder != nil {
                builder?.heading(text, level: heading.level)
            } else {
                headings.append((text, heading.level))
            }
        case "note":
            guard let note else { return }
            self.note = nil
            if note.isReference {
                builder?.reference(note.targets.isEmpty ? BibleChapterBuilder.targets(in: text) : note.targets, onHeading: !openHeadings.isEmpty)
            } else {
                builder?.footnote(text, marker: note.marker, onHeading: !openHeadings.isEmpty)
            }
        case "div": if introductionDepth == 0 { book?.introduction.append(BibleChapterBuilder.tidy(text)) }
        default: setWork(name, text)
        }
    }

    private func setWork(_ field: String, _ text: String) {
        let text = BibleChapterBuilder.tidy(text)
        guard !works.isEmpty, !text.isEmpty, works[works.count - 1].fields[field] == nil else { return }
        works[works.count - 1].fields[field] = text
    }

    // MARK: Books, chapters, verses

    private func startDivision(_ a: [String: String]) -> Effect {
        let type = a["type"]?.lowercased() ?? ""
        if type == "book" {
            if a["eID"] != nil { finishBook(); return .none }
            finishBook()
            book = OpenBook(id: a["osisID"] ?? a["sID"] ?? "", isMilestone: a["sID"] != nil)
            return .then { [unowned self] in if book?.isMilestone == false { finishBook() } }
        }
        if type == "introduction", builder == nil, book != nil {
            introductionDepth += 1
            return .then { [unowned self] in introductionDepth -= 1 }
        }
        lineBreak()
        return .none
    }

    override func words(_ text: String) {
        // An introduction is prose between the book and its first chapter.
        if introductionDepth > 0, builder == nil, !isCapturing, book != nil {
            let line = BibleChapterBuilder.tidy(text)
            if !line.isEmpty { book?.introduction.append(line) }
            return
        }
        super.words(text)
    }

    private func startChapter(_ a: [String: String]) -> Effect {
        guard a["eID"] == nil else { finishChapter(); return .none }
        // A chapter that was never closed ends where the next begins.
        finishChapter()
        let id = a["osisID"] ?? a["sID"] ?? ""
        let number = id.split(separator: ".").count > 1 ? VerseNumber.last(ofID: id) : nil
        beginChapter(number ?? a["n"].flatMap { Int($0) } ?? (chapters.last?.chapterNumber ?? 0) + 1)
        return a["sID"] == nil ? .then { [unowned self] in finishChapter() } : .none
    }

    private func beginChapter(_ number: Int) {
        builder = BibleChapterBuilder(number: number)
        for heading in headings { builder?.heading(heading.text, level: heading.level) }
        headings = []
    }

    private func startVerse(_ a: [String: String]) -> Effect {
        guard a["eID"] == nil else { builder?.endVerse(); return .none }
        // `osisID` names the verse, or the verses, "Gen.1.2 Gen.1.3". `sID`
        // only pairs a start with its end and may be any text.
        let ids = (a["osisID"] ?? "").split(whereSeparator: { $0 == " " || $0 == "-" })
        let numbers = ids.compactMap { VerseNumber.last(ofID: $0) }
        let first = ids.first.map { $0.prefix { $0 != "!" }.split(separator: ".") } ?? []
        if first.count >= 3, let chapter = Int(first[first.count - 2]), chapter != builder?.number {
            // Some files have no <chapter> at all.
            finishChapter()
            beginChapter(chapter)
        }
        if builder == nil { beginChapter((chapters.last?.chapterNumber ?? 0) + 1) }
        let named = numbers.first ?? a["n"].flatMap { VerseNumber.read($0)?.first }
            ?? a["sID"].flatMap { $0.split(separator: ".").count >= 3 ? VerseNumber.last(ofID: $0) : nil }
        builder?.startVerse(named ?? (builder?.currentVerse ?? 0) + 1, through: numbers.last)
        return a["sID"] == nil ? .then { [unowned self] in builder?.endVerse() } : .none
    }

    private func finishBook() {
        finishChapter()
        defer { book = nil; chapters = []; headings = []; openQuotations = [:] }
        guard let book, !chapters.isEmpty else { return }
        // The number is the book's place in the canon, not in the file: an
        // NT-only file began at 1. Unknown ids go after every known book.
        let known = OSISCanon.number(of: book.id)
        if known == nil { unknownBooks += 1 }
        let number = known ?? 199 + unknownBooks
        let name = OSISBookIDs.mapping[book.id] ?? DeuterocanonicalBooks.book(osisID: book.id)?.name ?? book.id
        // A quotation nobody closed ends with its book.
        for _ in openQuotations.values.filter({ $0 == "woc" }) { closeStyle("woc") }
        books.append(BibleImportBook(name: name, bookNumber: number, testament: canonTestament(forBookNumber: number), chapters: chapters,
                                     introduction: book.introduction.isEmpty ? nil : book.introduction.joined(separator: "\n"),
                                     nameEnglish: known == nil ? "" : name))
    }

    override func finished() { finishBook() }

    // MARK: Quotations, Strong's numbers

    /// The quotation mark, when the file leaves it to the reader: `marker`
    /// gives it ("" for none); without it, one that is only a pair of
    /// milestones is printed " and, inside another, '.
    private func startQuotation(_ a: [String: String]) -> Effect {
        let isMilestone = a["sID"] != nil || a["eID"] != nil
        let isJesus = a["who"]?.lowercased().contains("jesus") == true
        let mark = a["marker"] ?? (isMilestone && !isJesus ? ((Int(a["level"] ?? "") ?? 1) % 2 == 1 ? "\"" : "'") : "")
        if let id = a["sID"] {
            words(mark)
            openQuotations[id] = isJesus ? "woc" : ""
            if isJesus { openStyle("woc") }
        } else if let id = a["eID"] {
            // The end pairs by id and often does not repeat who speaks.
            let kind = openQuotations.removeValue(forKey: id) ?? (isJesus ? "woc" : "")
            if kind == "woc" { closeStyle("woc") }
            words(a["marker"] ?? (kind == "woc" ? "" : mark))
        } else if isJesus {
            return .style("woc")
        }
        return .none
    }

    /// "strong:H0853 strong:H03045 lemma.TR:λόγος" → "H0853 H03045": a word of
    /// the translation may stand for several of the original.
    private static func strong(_ lemma: String?) -> String? {
        guard let lemma else { return nil }
        let numbers = lemma.split(separator: " ").compactMap { part -> String? in
            let value = (part.split(separator: ":").last.map(String.init) ?? "").uppercased()
            guard let letter = value.first, letter == "G" || letter == "H", value.count > 1,
                  value.dropFirst().first?.isNumber == true else { return nil }
            return value
        }
        return numbers.isEmpty ? nil : numbers.joined(separator: " ")
    }

    /// "robinson:N-ASM" → "N-ASM"
    private static func morphology(_ morph: String?) -> String? {
        let codes = (morph ?? "").split(separator: " ").compactMap { $0.split(separator: ":").last }
        return codes.isEmpty ? nil : codes.joined(separator: " ")
    }
}
