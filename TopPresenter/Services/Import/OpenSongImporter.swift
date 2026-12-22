//
//  OpenSongImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  OpenSong: one XML file per song, usually without a file extension. The
//  lyrics are lines whose first character says what they are:
//
//      [V1]      a section
//      .G   C    chords, over the columns of the line below
//       Text     a line of lyrics
//      1Text     a line of verse 1 of a section holding several verses
//      ;Text     a comment
//      ---  -!!  a column or page break in print
//

import Foundation

nonisolated final class OpenSongImporter: SongImporter {
    let format: SupportedSongFormat = .openSongXML

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw SongImportError.fileNotFound }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw SongImportError.emptyFile }
        // "Nr. 12 Mare ești" has no extension; ".xml" is one.
        let isXML = fileURL.pathExtension.lowercased() == "xml"
        return try Self.parse(XMLTree.read(data),
                              fallbackTitle: (isXML ? fileURL.deletingPathExtension() : fileURL).lastPathComponent)
    }

    static func parse(_ song: XMLTree, fallbackTitle: String) throws -> SongImportResult {
        guard song.name == "song" else { throw SongImportError.invalidFormat("OpenSong") }
        // Direct children only: a song with its own <style> has a <title> in
        // there as well, an empty one.
        func field(_ names: String...) -> String { names.lazy.map(song.text).first { !$0.isEmpty } ?? "" }
        func split(_ text: String, _ separators: String) -> [String] {
            text.components(separatedBy: CharacterSet(charactersIn: separators))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }

        var lyrics = Lyrics()
        for line in TextFileDecoding.lines(song.first("lyrics")?.rawText ?? "") { lyrics.read(line) }
        lyrics.endSection()
        let outline = lyrics.outline
        guard !outline.sections.isEmpty else { throw SongImportError.noSongsFound }

        let order = split(field("presentation"), " ,;\n\t").compactMap(lyrics.key)
        let arrangement = order == outline.sections.map(\.sectionKey) ? [] : order
        let aliases = split(field("aka"), ";\n")
        var themes: [String] = []
        for theme in split(field("theme"), ";,/\n") + split(field("alttheme"), ";,/\n") where !themes.contains(theme) { themes.append(theme) }
        let notes = [field("user1"), field("user2"), field("user3")].filter { !$0.isEmpty }.joined(separator: "\n")

        let version = SongImportVersion(
            name: "Original", titles: aliases, notes: notes, key: field("key"), capo: Int(field("capo")) ?? 0,
            tempo: field("tempo"), timeSignature: field("time_sig", "timesig"), arrangement: arrangement, sections: outline.sections)
        let title = field("title")
        return SongImportResult(
            title: title.isEmpty ? fallbackTitle : title, author: field("author"), copyright: field("copyright"),
            ccliNumber: field("ccli"), key: field("key"), tempo: field("tempo"), songNumber: field("hymn_number"),
            tags: themes.joined(separator: ", "), verses: outline.verses, titles: aliases,
            language: SongLanguage.guess(outline.text), themes: themes, notes: notes, versions: [version])
    }

    // MARK: Lyrics

    private struct Lyrics {
        private(set) var outline = SongOutline()
        /// What the file calls a section → its key.
        private var names: [String: String] = [:]

        private struct Entry { var number: Int?; var text: String; var chords: [SongChord] }
        private var tag = ""
        private var entries: [Entry] = []
        private var chords: [SongChord] = []
        /// The chord line above belongs to a group of numbered lines, and not
        /// to the plain line after the group.
        private var chordsAreForNumbers = false

        mutating func read(_ line: String) {
            guard let first = line.first else { return }
            switch first {
            case "[":
                endSection()
                tag = String(line.dropFirst().prefix { $0 != "]" }).trimmingCharacters(in: .whitespaces)
            case ".":
                chords = Self.chords(in: line)
                chordsAreForNumbers = false
            case ";": break
            case "-" where line.hasPrefix("---") || line.hasPrefix("-!!"): break
            case "0"..."9" where line.dropFirst().first?.isNumber != true:
                entries.append(Entry(number: Int(String(first)), text: line, chords: chords))
                chordsAreForNumbers = true
            default:
                if chordsAreForNumbers { chords = []; chordsAreForNumbers = false }
                entries.append(Entry(number: nil, text: first == " " ? String(line.dropFirst()) : line, chords: chords))
                chords = []
            }
        }

        mutating func endSection() {
            defer { entries = []; chords = []; chordsAreForNumbers = false }
            // Lines numbered 1, 2 … k are the verses of this section. Any other
            // digit at the start of a line („3 zile am plâns") is a lyric.
            let numbers = Set(entries.compactMap(\.number))
            let holdsVerses = numbers.count >= 2 && numbers == Set(1...numbers.count)
            let heading = tag.isEmpty ? nil : SongHeading("[\(tag)]")
            let kind = tag.isEmpty ? .verse : heading?.kind ?? .other

            let plain = trimmed(entries.filter { !holdsVerses || $0.number == nil }.flatMap { Self.lines($0.text, chords: $0.chords) })
            if plain.contains(where: { !$0.text.isEmpty }) {
                // Every line of the section in file order.
                let key = outline.add(.init(kind: kind, number: holdsVerses ? nil : heading?.number, part: heading?.part ?? "",
                                            label: kind == .other ? tag : "", repeats: heading?.repeats ?? 1, lines: plain),
                                      key: kind == .other && !tag.isEmpty ? tag : nil)
                if names[tag.lowercased()] == nil { names[tag.lowercased()] = key }
            }
            guard holdsVerses else { return }
            for number in numbers.sorted() {
                let lines = entries.filter { $0.number == number }.flatMap { entry in
                    // The number takes the first column, as the space of an
                    // ordinary line does.
                    Self.lines(String(entry.text.dropFirst()), chords: entry.chords)
                }
                let key = outline.add(.init(kind: kind, number: number, label: kind == .other ? "\(tag) \(number)" : "", lines: lines),
                                      key: kind == .other ? "\(tag)\(number)" : nil)
                names["\(tag)\(number)".lowercased()] = key
            }
        }

        /// The section a word of the play order means: "V1", "C", "Coda".
        func key(_ token: String) -> String? {
            if let key = names[token.lowercased()] { return key }
            guard let heading = SongHeading("[\(token)]"), let kind = heading.kind else { return nil }
            return outline.key(of: kind, number: heading.number ?? 1)
                ?? outline.sections.first { $0.type == kind.rawValue }?.sectionKey
        }

        private func trimmed(_ lines: [SongLine]) -> [SongLine] {
            func isBlank(_ line: SongLine) -> Bool { line.text.isEmpty && line.chords.isEmpty }
            guard let from = lines.firstIndex(where: { !isBlank($0) }), let to = lines.lastIndex(where: { !isBlank($0) }) else { return [] }
            return Array(lines[from...to])
        }

        /// ".G    C" → the chords at their columns; column 0 follows the dot.
        private static func chords(in line: String) -> [SongChord] {
            var out: [SongChord] = []
            var symbol = "", start = 0
            for (column, character) in line.dropFirst().enumerated() {
                if character == " " || character == "\t" || character == "|" {
                    if !symbol.isEmpty { out.append(SongChord(sym: symbol, pos: start)); symbol = "" }
                } else {
                    if symbol.isEmpty { start = column }
                    symbol.append(character)
                }
            }
            if !symbol.isEmpty { out.append(SongChord(sym: symbol, pos: start)) }
            return out
        }

        /// `|` and `||` break a line, `_` only makes room under a long chord.
        /// The chords were typed over the line with both in it, so each is
        /// moved to the character it stood over.
        private static func lines(_ text: String, chords: [SongChord]) -> [SongLine] {
            var parts: [(characters: [Character], columns: [Int], start: Int)] = [([], [], 0)]
            for (column, character) in text.enumerated() {
                if character == "|" { parts.append(([], [], column + 1)); continue }
                if character == "_" { continue }
                parts[parts.count - 1].characters.append(character)
                parts[parts.count - 1].columns.append(column)
            }
            var lines: [SongLine] = []
            var carried: [SongChord] = []           // over a part without letters
            for (index, part) in parts.enumerated() {
                let end = index + 1 < parts.count ? parts[index + 1].start : Int.max
                let leading = part.characters.prefix { $0 == " " || $0 == "\t" }.count
                let words = String(part.characters).trimmingCharacters(in: .whitespaces)
                let own = chords.filter { $0.pos >= part.start && $0.pos < end }
                guard !words.isEmpty else { carried += own.map { SongChord(sym: $0.sym, pos: 0) }; continue }
                lines.append(SongLine(text: words, chords: carried + own.map { chord in
                    let before = part.columns.prefix { $0 < chord.pos }.count
                    return SongChord(sym: chord.sym, pos: min(max(before - leading, 0), words.count))
                }))
                carried = []
            }
            return lines.isEmpty ? [SongLine(text: "", chords: carried)] : lines
        }
    }
}
