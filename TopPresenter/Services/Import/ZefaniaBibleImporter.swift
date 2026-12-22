//
//  ZefaniaBibleImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  Zefania XML: XMLBIBLE > BIBLEBOOK bnumber > CHAPTER cnumber > VERS vnumber,
//  with CAPTION, PROLOG and REMARK beside the verses and STYLE, GRAM, NOTE and
//  XREF inside them. Files are written with every mix of upper and lower case.
//

import Foundation

nonisolated final class ZefaniaBibleImporter: BibleImporter {
    let format: SupportedBibleFormat = .zefaniaXML

    func parse(fileURL: URL) async throws -> BibleImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw BibleImportError.fileNotFound }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw BibleImportError.emptyFile }

        let reader = ZefaniaReader()
        try reader.read(data)
        guard !reader.books.isEmpty else {
            throw BibleImportError.invalidFormat(String(localized: "No books found in Zefania file", comment: "Import error"))
        }
        let info = reader.information
        var result = BibleImportResult(
            moduleName: info["title"] ?? reader.name ?? fileURL.deletingPathExtension().lastPathComponent,
            abbreviation: info["identifier"] ?? "",
            language: info["language"] ?? "",               // told from the names and the text
            description: info["description"] ?? "",
            books: reader.books)
        result.copyright = info["rights"] ?? ""
        result.textSource = info["source"] ?? ""
        result.year = info["date"].flatMap { date in
            date.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.first { (1000...2999).contains($0) }
        }
        let verses = result.books.lazy.flatMap(\.chapters).flatMap(\.verses)
        result.hasWordsOfChrist = verses.contains(where: \.hasWordsOfChrist)
        result.hasStrongs = verses.contains { $0.runs?.contains { $0.strong != nil } == true }
        return result
    }
}

nonisolated private final class ZefaniaReader: BibleXMLReader {
    private(set) var name: String?
    private(set) var information: [String: String] = [:]
    private var isInInformation = false

    private struct OpenBook { var number: Int; var name: String; var short: String }
    private var book: OpenBook?
    /// CAPTION, PROLOG and REMARK say which verse they belong to.
    private var beside: [(name: String, verse: Int?)] = []
    private var pending: [(text: String, level: Int, verse: Int)] = []
    private var remarks: [(text: String, verse: Int)] = []
    private var references: [String] = []

    override func reset() {
        super.reset()
        name = nil; information = [:]; isInInformation = false; book = nil; beside = []; pending = []; remarks = []; references = []
    }

    override func start(_ name: String, _ raw: [String: String]) -> Effect {
        let a = Dictionary(raw.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        if isInInformation { return .capture }
        switch name {
        case "xmlbible":
            self.name = a["biblename"].flatMap { $0.isEmpty ? nil : $0 }
            return .none
        case "information":
            isInInformation = true
            return .then { [unowned self] in isInInformation = false }
        case "biblebook":
            finishBook()
            book = OpenBook(number: Int(a["bnumber"] ?? "") ?? 0, name: BibleChapterBuilder.tidy(a["bname"] ?? ""), short: a["bsname"] ?? "")
            return .then { [unowned self] in finishBook() }
        case "chapter":
            finishChapter()
            builder = BibleChapterBuilder(number: Int(a["cnumber"] ?? "") ?? (chapters.last?.chapterNumber ?? 0) + 1)
            return .then { [unowned self] in endChapter() }
        case "vers", "verse":
            let number = Int(a["vnumber"] ?? "") ?? (builder?.currentVerse ?? 0) + 1
            standBefore(number)
            builder?.startVerse(number, through: a["enumber"].flatMap { Int($0) })
            for remark in remarks where remark.verse == number { builder?.footnote(remark.text) }
            remarks.removeAll { $0.verse == number }
            return .then { [unowned self] in builder?.endVerse() }

        case "caption", "prolog", "remark":
            beside.append((name, a["vref"].flatMap { Int($0) }))
            return .capture
        case "note": return .capture
        case "xref":
            references = (a["fscope"] ?? a["mscope"] ?? "").split(whereSeparator: { ";,|".contains($0) })
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return .capture
        case "style": return Self.isRed(a) ? .style("woc") : .none
        case "gram", "gr": return .word(VerseStyle(strong: strong(a["str"] ?? a["strong"]), morph: a["rmac"] ?? a["morph"]))
        case "br", "div", "p": lineBreak(); return .none
        default: return .none
        }
    }

    override func captured(_ name: String, _ text: String) {
        if isInInformation {
            let text = BibleChapterBuilder.tidy(text)
            if !text.isEmpty, information[name] == nil { information[name] = text }
            return
        }
        switch name {
        case "caption", "prolog", "remark":
            guard let where_ = beside.popLast() else { return }
            if name == "remark" {
                let verse = where_.verse ?? lastVerse
                if verse == lastVerse { builder?.footnote(text) } else { remarks.append((text, verse)) }
            } else {
                // Without a verse, it stands before the one that comes next.
                pending.append((text, name == "prolog" ? 2 : 1, where_.verse ?? 0))
            }
        case "note": builder?.footnote(text)
        case "xref":
            builder?.reference(references.isEmpty ? BibleChapterBuilder.targets(in: text) : references)
            references = []
        default: break
        }
    }

    private var lastVerse = 0

    private func standBefore(_ number: Int) {
        lastVerse = number
        for heading in pending where heading.verse <= number { builder?.endVerse(); builder?.heading(heading.text, level: heading.level) }
        pending.removeAll { $0.verse <= number }
    }

    private func endChapter() {
        for heading in pending { builder?.endVerse(); builder?.heading(heading.text, level: heading.level) }
        pending = []
        remarks = []
        lastVerse = 0
        finishChapter()
    }

    private func finishBook() {
        finishChapter()
        defer { book = nil; chapters = [] }
        guard let book, !chapters.isEmpty else { return }
        let canonical = BibleBookNumbers.mapping[book.number]?.name
        books.append(BibleImportBook(
            name: book.name.isEmpty ? canonical ?? "Book \(book.number)" : book.name, bookNumber: book.number,
            testament: canonTestament(forBookNumber: book.number), chapters: chapters,
            nameEnglish: canonical ?? "", abbreviation: book.short))
    }

    override func finished() { finishBook() }

    /// "3056" is a number in both of Strong's lists; the testament says which.
    private func strong(_ value: String?) -> String? {
        let letter = (book?.number ?? 0) <= 39 ? "H" : "G"
        let numbers = (value ?? "").uppercased().split(whereSeparator: { " ,;".contains($0) }).map { $0.first?.isNumber == true ? letter + $0 : String($0) }
        return numbers.isEmpty ? nil : numbers.joined(separator: " ")
    }

    private static func isRed(_ a: [String: String]) -> Bool {
        let style = ["css", "fs", "id", "class"].compactMap { a[$0] }.joined(separator: " ").lowercased()
        if ["jesus", "words-of-christ", "cl_wj"].contains(where: style.contains) { return true }
        // "color:red", not the "red" inside another word.
        let words = style.split { !($0.isLetter || $0.isNumber || $0 == "#") }
        return words.contains { ["red", "#ff0000", "#f00", "#cc0000"].contains($0) || $0.hasPrefix("#e30") }
    }
}
