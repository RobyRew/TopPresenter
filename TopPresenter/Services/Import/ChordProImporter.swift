//
//  ChordProImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 17/06/2026.
//
//  ChordPro 6 (chordpro.org): lyrics with [chords] between the letters, and
//  {directives} on lines of their own. A file may hold several songs.
//

import Foundation

nonisolated final class ChordProImporter: SongImporter {
    let format: SupportedSongFormat = .chordPro

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        guard let first = try Self.songs(in: fileURL).first else { throw SongImportError.noSongsFound }
        return first
    }

    func parseAll(fileURL: URL) async throws -> sending [SongImportResult] { try Self.songs(in: fileURL) }

    private static func songs(in url: URL) throws -> [SongImportResult] {
        guard FileManager.default.fileExists(atPath: url.path) else { throw SongImportError.fileNotFound }
        let data = try Data(contentsOf: url)
        guard !data.isEmpty else { throw SongImportError.emptyFile }
        guard let content = TextFileDecoding.decode(data) else {
            throw SongImportError.parsingFailed("Unreadable text encoding")
        }
        return parseAll(content: content, fallbackTitle: url.deletingPathExtension().lastPathComponent)
    }

    /// The songs of a file, cut at {new_song}.
    static func parseAll(content: String, fallbackTitle: String) -> [SongImportResult] {
        var parts: [[String]] = [[]]
        for line in joined(TextFileDecoding.lines(content)) {
            if let name = Directive(line)?.name, name == "new_song" || name == "ns" { parts.append([]) } else { parts[parts.count - 1].append(line) }
        }
        let songs = parts.compactMap { lines -> Song? in
            var song = Song()
            for line in lines { song.read(line) }
            song.endSection()
            return song.isEmpty ? nil : song
        }
        return songs.enumerated().map { index, song in
            song.result(fallbackTitle: songs.count == 1 ? fallbackTitle : "\(fallbackTitle) \(index + 1)")
        }
    }

    static func parse(content: String, fallbackTitle: String) -> SongImportResult {
        parseAll(content: content, fallbackTitle: fallbackTitle).first ?? Song().result(fallbackTitle: fallbackTitle)
    }

    /// A backslash at the end of a line carries it on.
    private static func joined(_ lines: [String]) -> [String] {
        var out: [String] = []
        var open = false
        for line in lines {
            let text = open ? String(line.drop { $0 == " " || $0 == "\t" }) : line
            let carriesOn = text.hasSuffix("\\")
            let piece = carriesOn ? String(text.dropLast()) : text
            if open { out[out.count - 1] += piece } else { out.append(piece) }
            open = carriesOn
        }
        return out
    }

    // MARK: Directives

    /// "{name: value}", "{name value}" or "{name label="value"}", with an
    /// optional "-selector" after the name.
    struct Directive {
        var name: String
        var value: String
        var selector: String?

        init?(_ line: String) {
            let line = line.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("{"), line.hasSuffix("}") else { return nil }
            let inner = line.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            let head = inner.prefix { !$0.isWhitespace && $0 != ":" }
            var rest = inner.dropFirst(head.count).drop(while: \.isWhitespace)
            if rest.first == ":" { rest = rest.dropFirst() }
            let parts = head.lowercased().split(separator: "-", maxSplits: 1)
            guard let first = parts.first else { return nil }
            name = String(first)
            selector = parts.count > 1 ? String(parts[1]) : nil
            value = Self.label(in: rest.trimmingCharacters(in: .whitespaces))
        }

        /// `label="Verse 1"` → Verse 1; any other text is the value itself.
        private static func label(in text: String) -> String {
            guard let range = text.range(of: #"\blabel\s*=\s*"#, options: .regularExpression),
                  let quote = text[range.upperBound...].first, quote == "\"" || quote == "'" else { return text }
            return String(text[text.index(after: range.upperBound)...].prefix { $0 != quote })
        }
    }

    // MARK: One song

    private struct Song {
        private var meta: [String: [String]] = [:]
        private var units: [SongOutline.Unit] = []
        private var current = SongOutline.Unit(lines: [])
        /// Between {start_of_…} and {end_of_…}, where a blank line is a blank
        /// line and not the end of the stanza.
        private var inSection = false
        /// The end of a block that is not lyrics: a tab, a grid, music.
        private var skippingUntil: String?

        private static let short = [
            "t": "title", "st": "subtitle", "soc": "start_of_chorus", "eoc": "end_of_chorus", "sov": "start_of_verse",
            "eov": "end_of_verse", "sob": "start_of_bridge", "eob": "end_of_bridge", "sot": "start_of_tab",
            "eot": "end_of_tab", "sog": "start_of_grid", "eog": "end_of_grid", "sop": "start_of_part", "eop": "end_of_part",
            "c": "comment", "ci": "comment_italic", "cb": "comment_box", "highlight": "comment",
        ]
        private static let notLyrics: Set<String> = ["tab", "grid", "abc", "ly", "svg", "textblock"]
        private static let fields: Set<String> = [
            "title", "sorttitle", "subtitle", "artist", "composer", "lyricist", "author", "arranger", "copyright", "album",
            "year", "key", "time", "tempo", "bpm", "duration", "capo", "tag", "ccli", "language", "topic", "number",
        ]

        var isEmpty: Bool { meta.isEmpty && !units.contains { !$0.lines.isEmpty } }

        mutating func read(_ line: String) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let directive = Directive(trimmed)
            let name = directive.map { Self.short[$0.name] ?? $0.name }
            if let end = skippingUntil {
                if name == end { skippingUntil = nil }
                return
            }
            if trimmed.hasPrefix("#") { return }            // a remark for whoever edits the file
            if let directive, let name { apply(name, directive); return }

            if trimmed.isEmpty {
                if inSection { if !current.lines.isEmpty { current.lines.append(SongLine(text: "")) } } else { endSection() }
                return
            }
            // "[Chorus]" on a line of its own, as chord websites write it.
            if !inSection, trimmed.hasPrefix("["), trimmed.hasSuffix("]"), !trimmed.dropFirst().dropLast().contains("["),
               let heading = SongHeading(trimmed), heading.kind != nil, !Self.looksLikeChord(trimmed) {
                begin(heading, label: "")
                return
            }
            current.lines.append(Self.line(line))
        }

        private mutating func apply(_ name: String, _ directive: Directive) {
            // Meant for one instrument or one voice, and there is no telling
            // which this is: left out, and with it the block it opens.
            if let selector = directive.selector, !selector.hasSuffix("!") {
                if name.hasPrefix("start_of_") { skippingUntil = "end_of_" + name.dropFirst(9) }
                return
            }
            let value = Self.withoutMarkup(directive.value)
            if name == "meta" {
                let field = value.prefix { !$0.isWhitespace }
                add(String(field).lowercased(), value.dropFirst(field.count).trimmingCharacters(in: .whitespaces))
            } else if Self.fields.contains(name) {
                add(name, value)
            } else if name.hasPrefix("start_of_") {
                let block = String(name.dropFirst(9))
                endSection()
                guard !Self.notLyrics.contains(block) else { skippingUntil = "end_of_" + block; return }
                let label = value.split(separator: "\\n").first.map(String.init) ?? value
                var heading = SongHeading("[\(label)]")
                let kind = SongHeading("[\(block)]")?.kind
                // {start_of_verse: Pre-Chorus} says two things; the label is
                // what the author meant.
                if heading?.kind == nil { heading?.kind = kind }
                begin(heading ?? SongHeading("[\(block)]"), label: heading?.kind == nil ? label : "")
                if current.kind == nil { current.kind = .other; current.label = label.isEmpty ? block.capitalized : label }
                inSection = true
            } else if name.hasPrefix("end_of_") {
                endSection()
                inSection = false
            } else if name == "chorus" {
                endSection()
                units.append(.init(kind: .chorus, number: SongHeading("[\(value)]")?.number, lines: []))
            } else if name.hasPrefix("comment"), !inSection, let heading = SongHeading(value), heading.kind != nil, heading.rest.isEmpty {
                // {comment: Chorus}, the way files from before {chorus} and
                // most song websites mark a section. With nothing under it,
                // the section is sung again.
                begin(heading, label: "")
            }
        }

        private mutating func add(_ field: String, _ value: String) {
            if !value.isEmpty { meta[field, default: []].append(value) }
        }

        private mutating func begin(_ heading: SongHeading?, label: String) {
            endSection()
            current = .init(kind: heading?.kind, number: heading?.number, part: heading?.part ?? "", label: label,
                            repeats: heading?.repeats ?? 1, lines: [])
        }

        mutating func endSection() {
            while current.lines.last.map({ $0.text.isEmpty && $0.chords.isEmpty }) == true { current.lines.removeLast() }
            if !current.lines.isEmpty || current.kind != nil { units.append(current) }
            current = .init(lines: [])
        }

        func result(fallbackTitle: String) -> SongImportResult {
            // Chords without a word over them are played, not projected.
            var instrumental: [String] = []
            let sung = units.filter { unit in
                guard !unit.lines.isEmpty, unit.lines.allSatisfy(\.text.isEmpty) else { return true }
                instrumental.append((unit.kind.map { $0.rawValue.capitalized + ": " } ?? "")
                    + unit.lines.flatMap(\.chords).map(\.sym).joined(separator: " "))
                return false
            }
            let outline = SongOutline(sung)
            func all(_ field: String) -> [String] { meta[field] ?? [] }
            func one(_ fields: String...) -> String { fields.lazy.compactMap { meta[$0]?.first }.first ?? "" }
            func joined(_ fields: String...) -> String { fields.flatMap(all).joined(separator: ", ") }

            let words = joined("lyricist", "author"), music = joined("composer"), artist = joined("artist")
            let author = [words, music, artist].first { !$0.isEmpty } ?? ""
            // Album and year have no field of their own.
            let notes = [("Album", joined("album")), ("Year", joined("year")), ("Artist", artist == author ? "" : artist),
                         ("Arranger", joined("arranger"))]
                .filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" } + instrumental
            let themes = all("tag") + all("topic")
            let version = SongImportVersion(
                name: "Original", authorWords: words, authorMusic: music, notes: notes.joined(separator: "\n"), key: one("key"),
                capo: Int(one("capo").prefix(while: \.isNumber)) ?? 0, tempo: one("tempo", "bpm"), timeSignature: one("time"),
                source: "ChordPro", arrangement: outline.arrangement, sections: outline.sections)
            let title = all("title").first ?? (fallbackTitle.isEmpty ? "Untitled" : fallbackTitle)
            return SongImportResult(
                title: title, author: author, copyright: joined("copyright"), ccliNumber: one("ccli"), key: one("key"),
                tempo: one("tempo", "bpm"), songNumber: one("number"), tags: themes.joined(separator: ", "), verses: outline.verses,
                titles: Array(all("title").dropFirst()) + all("subtitle"),
                language: one("language").isEmpty ? SongLanguage.guess(outline.text) : one("language"), themes: themes,
                authorWords: words, authorMusic: music, notes: notes.joined(separator: "\n"), versions: [version])
        }

        // MARK: Lines

        private static func looksLikeChord(_ bracketed: String) -> Bool {
            // [E] and [C] are chords; [Chorus] and [V1] are not.
            ChordLine.isChord(String(bracketed.dropFirst().dropLast()))
        }

        /// The words, and each chord at the character it stands before. A
        /// "[*remark]" is an annotation and neither.
        private static func line(_ raw: String) -> SongLine {
            var text = ""
            var chords: [SongChord] = []
            var rest = Substring(withoutMarkup(raw))
            while let character = rest.first {
                if character == "[", let close = rest.firstIndex(of: "]") {
                    let symbol = rest[rest.index(after: rest.startIndex)..<close].trimmingCharacters(in: .whitespaces)
                    if !symbol.isEmpty, !symbol.hasPrefix("*") { chords.append(SongChord(sym: symbol, pos: text.count)) }
                    rest = rest[rest.index(after: close)...]
                } else {
                    text.append(character)
                    rest = rest.dropFirst()
                }
            }
            let leading = text.prefix(while: \.isWhitespace).count
            let words = text.trimmingCharacters(in: .whitespaces)
            return SongLine(text: words, chords: chords.map { SongChord(sym: $0.sym, pos: min(max($0.pos - leading, 0), words.count)) })
        }

        private static let markup: Set<String> = ["b", "i", "u", "s", "big", "small", "sub", "sup", "tt", "span"]

        /// Without <b>, <span …> and the like; any other "<" is a character.
        private static func withoutMarkup(_ text: String) -> String {
            guard text.contains("<") else { return text }
            var out = "", rest = Substring(text)
            while let character = rest.first {
                if character == "<", let close = rest.firstIndex(of: ">") {
                    let name = rest.dropFirst().drop { $0 == "/" }.prefix(while: \.isLetter).lowercased()
                    if markup.contains(name) { rest = rest[rest.index(after: close)...]; continue }
                }
                out.append(character)
                rest = rest.dropFirst()
            }
            return out
        }
    }
}

// MARK: - Chords written above the words

nonisolated enum ChordLine {
    /// "G", "F#m7", "Bbsus4", "C/E", "N.C."
    static func isChord(_ token: String) -> Bool {
        if token == "N.C." { return true }
        guard let root = token.first, ("A"..."H").contains(root) else { return false }
        let halves = token.split(separator: "/", omittingEmptySubsequences: false)
        guard halves.count <= 3 else { return false }
        var quality = halves[0].dropFirst()
        if let sign = quality.first, "#b♯♭".contains(sign) { quality = quality.dropFirst() }
        for bass in halves.dropFirst() {
            let isNote = bass.first.map { ("A"..."H").contains($0) } == true && bass.dropFirst().allSatisfy { "#b♯♭".contains($0) }
            guard isNote || (!bass.isEmpty && bass.allSatisfy(\.isNumber)) else { return false }
        }
        // What is left has to be made of the parts chord names are made of.
        var rest = quality.lowercased()
        for part in ["maj", "min", "sus", "add", "dim", "aug", "omit", "no", "m"] { rest = rest.replacingOccurrences(of: part, with: "") }
        return rest.allSatisfy { $0.isNumber || "#b♯♭+-°øδ△()".contains($0) }
    }

    /// What stands between chords and is none: "-", "///", "\\\\", "||:", "x2".
    private static func isBetween(_ token: Substring) -> Bool {
        token.allSatisfy { "/\\-–—.:*%[]()•".contains($0) } || token.wholeMatch(of: /\(?[x×]\d{1,2}\)?/) != nil
    }

    /// The chords of a line that holds nothing else, each at its column. One
    /// chord alone is not taken for one: „A" and "Am" are words.
    static func read(_ line: String) -> [SongChord]? {
        var chords: [SongChord] = []
        var token = Substring(), start = 0
        for (column, character) in (line + " ").enumerated() {
            guard " \t|,".contains(character) else {
                if token.isEmpty { start = column }
                token.append(character)
                continue
            }
            defer { token = "" }
            guard !token.isEmpty, !isBetween(token) else { continue }
            // "D///": the beats it is held for.
            while let last = token.last, "/\\".contains(last) { token.removeLast() }
            // "C /B Am": the bass goes on alone under the chord before it.
            if token.first == "/" {
                let isBass = token.count < 4 && !token.hasSuffix("m"), before = chords.last?.sym.prefix { $0 != "/" }
                token = if isBass, let before { before + token } else { token.dropFirst() }
            }
            guard isChord(String(token)) else { return nil }
            chords.append(SongChord(sym: String(token), pos: start))
        }
        guard chords.count >= 2 || chords.contains(where: { $0.sym.count > 1 && $0.sym != "Am" }) else { return nil }
        return chords
    }
}
