//
//  OpenLyricsImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  OpenLyrics 0.7 to 0.9 (docs.openlyrics.org), written by OpenLP and others.
//

import Foundation

nonisolated final class OpenLyricsImporter: SongImporter {
    let format: SupportedSongFormat = .openLyricsXML

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw SongImportError.fileNotFound }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw SongImportError.emptyFile }
        return try Self.parse(XMLTree.read(data), fallbackTitle: fileURL.deletingPathExtension().lastPathComponent)
    }

    static func parse(_ song: XMLTree, fallbackTitle: String) throws -> SongImportResult {
        guard song.name == "song", let lyrics = song.first("lyrics") else {
            throw SongImportError.invalidFormat("OpenLyrics")
        }
        let properties = song.first("properties")
        func property(_ name: String) -> String { properties?.text(name) ?? "" }
        func list(_ group: String, _ item: String) -> [XMLTree] { properties?.first(group)?.all(item) ?? [] }
        let songLanguage = song.attribute("lang") ?? ""

        let (outline, names, instrumental, comments) = read(lyrics, songLanguage: songLanguage)
        guard !outline.sections.isEmpty else { throw SongImportError.noSongsFound }

        // A play order names verses as the file does; an instrumental part has
        // nothing to project and is left out of it.
        let order = property("verseOrder").split(whereSeparator: \.isWhitespace).compactMap { names[$0.lowercased()] }
        let arrangement = order == outline.sections.map(\.sectionKey) ? [] : order

        // The title in the song's language; a transliteration is an alias.
        let titles = list("titles", "title").filter { !$0.text.isEmpty }
        let main = titles.first { $0.attribute("translit") == nil && ($0.attribute("lang") ?? songLanguage) == songLanguage }
            ?? titles.first { $0.attribute("original") == "true" } ?? titles.first
        let aliases = titles.filter { $0 !== main }.map(\.text)

        func authors(_ types: String...) -> String {
            unique(list("authors", "author").filter { types.contains($0.attribute("type")?.lowercased() ?? "") }.map(\.text))
                .joined(separator: ", ")
        }
        let words = authors("words", "lyrics"), music = authors("music"), translation = authors("translation", "translator")
        // The translator is not the author of the song.
        let author = unique(list("authors", "author").filter {
            !["translation", "translator"].contains($0.attribute("type")?.lowercased() ?? "")
        }.map(\.text)).joined(separator: ", ")

        let themes = unique(list("themes", "theme").filter { $0.attribute("translit") == nil }.map(\.text))
        let keywords = property("keywords").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }

        let books = list("songbooks", "songbook").compactMap { book in
            (book.attribute("name") ?? (book.text.isEmpty ? nil : book.text)).map { ($0, book.attribute("entry") ?? "") }
        }

        // What the app has no field for is kept where the operator can read it.
        var notes = list("comments", "comment").map(\.text) + comments
        for (name, value) in [("Released", property("released")), ("Publisher", property("publisher")),
                              ("Arranger", authors("arrangement")), ("Version", property("version"))] where !value.isEmpty {
            notes.append("\(name): \(value)")
        }
        notes += books.dropFirst().map { "Songbook: \($0.0)" + ($0.1.isEmpty ? "" : " \($0.1)") }
        notes += instrumental
        let note = notes.filter { !$0.isEmpty }.joined(separator: "\n")

        let variant = property("variant")
        let version = SongImportVersion(
            name: variant.isEmpty ? "Original" : variant, authorWords: words, authorMusic: music, authorTranslation: translation,
            songbookNumber: books.first?.1 ?? "", songbookName: books.first?.0 ?? "", notes: note, language: songLanguage,
            key: property("key"), tempo: property("tempo"), timeSignature: property("timeSignature"),
            arrangement: arrangement, sections: outline.sections)

        return SongImportResult(
            title: main?.text ?? fallbackTitle, author: author, copyright: property("copyright"), ccliNumber: property("ccliNo"),
            key: property("key"), tempo: property("tempo"),
            songNumber: property("songNumber").isEmpty ? books.first?.1 ?? "" : property("songNumber"),
            tags: unique(themes + keywords.filter { !$0.isEmpty }).joined(separator: ", "), verses: outline.verses,
            titles: aliases, language: songLanguage.isEmpty ? SongLanguage.guess(outline.text) : songLanguage, themes: themes,
            songbook: books.first.map { SongImportSongbook(name: $0.0, number: $0.1) }, authorWords: words, authorMusic: music,
            authorTranslation: translation, notes: note, versions: [version])
    }

    private static func unique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    // MARK: Lyrics

    /// A verse in one language: the same `name` appears once per language, and
    /// again for a transliteration.
    private struct Text {
        var language: String
        var translit: String?
        var lines: [SongLine]
        var repeats = 1

        /// The code its lines are kept under as a translation.
        var track: String {
            guard let translit else { return language }
            // Hebrew written for an English reader is Hebrew in Latin letters.
            let cyrillic = ["ru", "uk", "bg", "sr", "mk", "be"].contains(String(translit.prefix(2)).lowercased())
            return language + (cyrillic ? "-Cyrl" : "-Latn")
        }
    }

    private static func read(_ lyrics: XMLTree, songLanguage: String)
        -> (SongOutline, names: [String: String], instrumental: [String], comments: [String]) {
        var order: [String] = []
        var verses: [String: [Text]] = [:]
        var comments: [String] = []
        // <br/> is the only line break there is. A file without a single one
        // was written by a program that did not know.
        let hasBreaks = contains(lyrics, ["br", "line"])

        for element in lyrics.elements where ["verse", "instrument"].contains(element.name) {
            let name = (element.attribute("name") ?? "v\(order.count + 1)").lowercased()
            var text = Text(language: element.attribute("lang") ?? songLanguage, translit: element.attribute("translit"), lines: [])
            let blocks = element.all("lines")
            for block in blocks {
                var reader = LineReader(keepsNewlines: !hasBreaks)
                reader.read(block)
                let (lines, notes) = reader.finish()
                comments += notes
                let count = block.attribute("repeat").flatMap(Int.init) ?? 1
                // Repeated as a whole when it is all there is, else written out.
                if blocks.count == 1 { text.repeats = max(1, min(count, 20)); text.lines += lines } else {
                    for _ in 0..<max(1, min(count, 20)) { text.lines += lines }
                }
            }
            guard !text.lines.isEmpty else { continue }
            if verses[name] == nil { order.append(name) }
            verses[name, default: []].append(text)
        }

        var outline = SongOutline()
        var names: [String: String] = [:]
        var instrumental: [String] = []
        for name in order {
            let texts = verses[name]!
            // The text that is sung: the song's language, never a
            // transliteration when there is something else.
            let at = texts.firstIndex { $0.translit == nil && $0.language == songLanguage }
                ?? texts.firstIndex { $0.translit == nil } ?? 0
            var lines = texts[at].lines
            for (index, other) in texts.enumerated() where index != at && !other.track.isEmpty {
                for (i, line) in other.lines.enumerated() where i < lines.count && !line.text.isEmpty {
                    lines[i].translations[other.track] = line.text
                }
            }
            let heading = SongHeading("[\(name)]")
            guard lines.contains(where: { !$0.text.isEmpty }) else {
                let chords = lines.flatMap(\.chords).map(\.sym).joined(separator: " ")
                if !chords.isEmpty { instrumental.append("\(name): \(chords)") }
                continue
            }
            let kind = heading?.kind ?? .other
            names[name] = outline.add(.init(kind: kind, number: heading?.number, part: heading?.part ?? Self.part(of: name),
                                            label: kind == .other ? name : "", repeats: texts[at].repeats, lines: lines))
        }
        return (outline, names, instrumental, comments)
    }

    /// "ca" is part a of the chorus; it has no number to stand after.
    private static func part(of name: String) -> String { name.count == 2 ? String(name.suffix(1)) : "" }

    private static func contains(_ element: XMLTree, _ names: Set<String>) -> Bool {
        element.elements.contains { names.contains($0.name) || contains($0, names) }
    }

    /// Text with chords, breaks and formatting mixed into it → lines.
    private struct LineReader {
        let keepsNewlines: Bool
        private var lines: [SongLine] = []
        private var text = ""
        private var chords: [SongChord] = []
        private var comments: [String] = []

        init(keepsNewlines: Bool) { self.keepsNewlines = keepsNewlines }

        mutating func read(_ element: XMLTree) {
            for node in element.children {
                switch node {
                case .text(let raw): append(raw)
                case .element(let child):
                    switch child.name {
                    case "br": endLine()
                    case "line": read(child); endLine()
                    case "comment": if !child.text.isEmpty { comments.append(child.text) }
                    case "chord":
                        if let symbol = Self.symbol(of: child) { chords.append(SongChord(sym: symbol, pos: text.count)) }
                        read(child)                 // the syllables the chord is on
                    default: read(child)            // <tag>, <beat>: what is inside counts
                    }
                }
            }
        }

        mutating func finish() -> ([SongLine], comments: [String]) {
            endLine()
            return (lines, comments)
        }

        /// White space in XML is layout: a run of it is one space, and none at
        /// the start of a line, where a chord would otherwise move with it.
        private mutating func append(_ raw: String) {
            for character in raw {
                if character.isNewline, keepsNewlines { endLine(); continue }
                if character.isWhitespace {
                    if !text.isEmpty, text.last != " " { text.append(" ") }
                } else {
                    text.append(character)
                }
            }
        }

        private mutating func endLine() {
            while text.last == " " { text.removeLast() }
            if !text.isEmpty || !chords.isEmpty {
                lines.append(SongLine(text: text, chords: chords.map { SongChord(sym: $0.sym, pos: min($0.pos, text.count)) }))
            }
            text = ""
            chords = []
        }

        /// 0.8 names a chord as it is written; 0.9 takes it apart.
        private static func symbol(of chord: XMLTree) -> String? {
            if let name = chord.attribute("name") { return name }
            guard let root = chord.attribute("root") else { return nil }
            let structure = chord.attribute("structure") ?? ""
            return root + (structures[structure] ?? structure) + (chord.attribute("bass").map { "/" + $0 } ?? "")
        }

        private static let structures = [
            "major": "", "maj": "", "power": "5", "min": "m", "aug": "+", "dim": "dim", "dom7": "7", "maj7": "maj7",
            "min7": "m7", "dim7": "dim7", "halfdim7": "m7b5", "minmaj7": "m(maj7)", "augmaj7": "+maj7", "aug7": "+7",
            "maj6": "6", "maj6b": "b6", "min6": "m6", "min6b": "mb6", "dom9": "9", "dom9b": "7b9", "maj9": "maj9",
            "min9": "m9", "minmaj9": "m(maj9)", "aug9": "+9", "halfdim9": "m9b5", "sus4": "sus4", "sus2": "sus2", "add9": "add9",
        ]
    }
}
