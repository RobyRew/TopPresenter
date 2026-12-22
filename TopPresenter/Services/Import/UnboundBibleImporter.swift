//
//  UnboundBibleImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  Unbound Bible (Biola University): tab-separated rows, with "#name",
//  "#language", "#columns" and the like on top. Files come with their own verse
//  numbers alone, or "mapped", with those of the NRSVA beside them.
//

import Foundation

nonisolated final class UnboundBibleImporter: BibleImporter {
    let format: SupportedBibleFormat = .unboundBible

    func parse(fileURL: URL) async throws -> BibleImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw BibleImportError.fileNotFound }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw BibleImportError.emptyFile }
        guard let content = TextFileDecoding.decode(data) else {
            throw BibleImportError.parsingFailed(String(localized: "Unable to read file encoding", comment: "Import error"))
        }

        var header: [String: String] = [:]
        var columns: Columns?
        var rows: [Row] = []
        for line in TextFileDecoding.lines(content) {
            if line.hasPrefix("#") {
                let fields = line.dropFirst().split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
                if fields.first?.lowercased().hasPrefix("columns") == true {
                    columns = Columns(names: fields.dropFirst().map { $0.lowercased() })
                } else {
                    let at = line.firstIndex { $0 == "\t" || $0 == ":" } ?? line.endIndex
                    let name = line[..<at].dropFirst().trimmingCharacters(in: .whitespaces).lowercased()
                    let value = line[at...].dropFirst().trimmingCharacters(in: .whitespaces)
                    if !value.isEmpty { header[name] = value }
                }
                continue
            }
            // The line as it is: in a mapped file the first columns of a verse
            // the NRSVA does not have are empty, and trimmed away they moved
            // every other column.
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard var row = columns?.read(fields) ?? Columns.guess(fields)?.read(fields) else { continue }
            // A row without its place stays after the one above it.
            if row.order == nil { row.order = rows.last?.order }
            rows.append(row)
        }

        // A mapped file is written in the order of the NRSVA; `order_by` is that
        // of the translation itself.
        let order = rows.indices.sorted { (rows[$0].order ?? 0, $0) < (rows[$1].order ?? 0, $1) }
        var books: [Int: [Int: BibleChapterBuilder]] = [:]
        for row in order.lazy.map({ rows[$0] }) {
            // Rows with one verse number are its parts (orig_subverse).
            var chapter = books[row.book]?[row.chapter] ?? BibleChapterBuilder(number: row.chapter)
            chapter.startVerse(row.verse)
            for piece in HTMLText.pieces(row.text) { if piece.isTag { chapter.space() } else { chapter.append(piece.text) } }
            books[row.book, default: [:]][row.chapter] = chapter
        }

        let result = books.keys.sorted().compactMap { number -> BibleImportBook? in
            let chapters = books[number]!.values.sorted { $0.number < $1.number }.compactMap { $0.chapter() }
            guard !chapters.isEmpty else { return nil }
            let known = BibleBookNumbers.mapping[number]?.name
            return BibleImportBook(name: known ?? "Book \(number)", bookNumber: number, testament: canonTestament(forBookNumber: number),
                                   chapters: chapters, nameEnglish: known ?? "")
        }
        guard !result.isEmpty else {
            throw BibleImportError.invalidFormat(String(localized: "No verses found in Unbound Bible file", comment: "Import error"))
        }
        let name = header["name"] ?? fileURL.deletingPathExtension().lastPathComponent
        var bible = BibleImportResult(
            moduleName: name, abbreviation: header["abbreviation"] ?? header["short_name"] ?? BibleAbbreviation.declared(in: name),
            language: header["language"] ?? "",             // told from the text when the file does not say
            description: header["note"] ?? "", books: result)
        bible.copyright = header["copyright"] ?? ""
        return bible
    }

    // MARK: Columns

    private struct Row { var book: Int, chapter: Int, verse: Int, order: Double?, text: String }

    private struct Columns {
        var book = -1, chapter = -1, verse = -1, text = -1, order = -1

        init(book: Int, chapter: Int, verse: Int, text: Int) {
            (self.book, self.chapter, self.verse, self.text) = (book, chapter, verse, text)
        }

        init?(names: [String]) {
            // The translation's own numbers before the NRSVA's.
            func index(_ wanted: String...) -> Int { wanted.lazy.compactMap { names.firstIndex(of: $0) }.first ?? -1 }
            book = index("orig_book_index", "book", "book_number", "booknum", "nrsva_book_index")
            chapter = index("orig_chapter", "chapter", "chap", "nrsva_chapter")
            verse = index("orig_verse", "verse", "nrsva_verse")
            text = index("text", "scripture")
            order = index("order_by")
            guard [book, chapter, verse, text].allSatisfy({ $0 >= 0 }) else { return nil }
        }

        /// A file without "#columns": book, chapter, verse, then in the longer
        /// rows the sub-verse and the order, then the text.
        static func guess(_ fields: [Substring]) -> Columns? {
            switch fields.count {
            case 4: Columns(book: 0, chapter: 1, verse: 2, text: 3)
            case 5: Columns(book: 0, chapter: 1, verse: 2, text: 4)
            case 6...: Columns(book: 0, chapter: 1, verse: 2, text: 5)
            default: nil
            }
        }

        func read(_ fields: [Substring]) -> Row? {
            guard fields.count > max(book, chapter, verse, text) else { return nil }
            func number(_ index: Int) -> Int { Int(fields[index].trimmingCharacters(in: .whitespaces)) ?? 0 }
            let row = Row(book: UnboundBibleImporter.bookNumber(from: String(fields[book])), chapter: number(chapter), verse: number(verse),
                          order: fields.indices.contains(order) ? Double(fields[order].trimmingCharacters(in: .whitespaces)) : nil,
                          text: fields[text].trimmingCharacters(in: .whitespaces))
            return row.book > 0 && row.chapter > 0 && row.verse > 0 && !row.text.isEmpty ? row : nil
        }
    }

    /// "01O", "40N", "67A" → 1, 40, 67: two digits and a letter for the part of
    /// the Bible (A = the books outside the 66, in the order of
    /// `DeuterocanonicalBooks`).
    static func bookNumber(from raw: String) -> Int {
        Int(raw.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber }) ?? 0
    }
}
