//
//  OpenSongImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import Foundation

/// Importer for OpenSong XML format songs.
/// OpenSong uses one file per song, typically without a file extension.
///
/// Rich mapping: `.`-prefixed chord lines become positioned `SongChord`s on the following
/// lyric line, and the `<presentation>` order becomes the version `arrangement`.
nonisolated final class OpenSongImporter: SongImporter {
    let format: SupportedSongFormat = .openSongXML

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw SongImportError.fileNotFound
        }

        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw SongImportError.emptyFile }

        let delegate = OpenSongParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate

        guard parser.parse() else {
            let errorDesc = parser.parserError?.localizedDescription ?? "Unknown error"
            throw SongImportError.parsingFailed(errorDesc)
        }

        let title = delegate.title.isEmpty ? fileURL.lastPathComponent : delegate.title
        let sections = parseSections(delegate.lyrics)
        let arrangement = mapPresentation(delegate.presentation, sections: sections)

        let aliases = delegate.aka
            .components(separatedBy: CharacterSet(charactersIn: ";\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let notes = [delegate.user1, delegate.user2, delegate.user3]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        let version = SongImportVersion(
            name: "Original",
            titles: aliases,
            notes: notes,
            key: delegate.key,
            capo: Int(delegate.capo) ?? 0,
            tempo: delegate.tempo,
            timeSignature: delegate.timeSignature,
            arrangement: arrangement,
            sections: sections
        )

        // Flat verses follow the arrangement when present (legacy presentation order).
        let orderedSections: [SongImportSection]
        if arrangement.isEmpty {
            orderedSections = sections
        } else {
            let byKey = Dictionary(sections.map { ($0.sectionKey, $0) }, uniquingKeysWith: { a, _ in a })
            orderedSections = arrangement.compactMap { byKey[$0] }
        }
        let flatVerses = orderedSections.enumerated().map { idx, sec in
            SongImportVerse(label: sec.label, verseType: sec.type,
                            text: sec.lines.map { $0.text }.joined(separator: "\n"), order: idx)
        }

        let themes = delegate.theme
            .components(separatedBy: CharacterSet(charactersIn: ";,/"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return SongImportResult(
            title: title,
            author: delegate.author,
            copyright: delegate.copyright,
            ccliNumber: delegate.ccli,
            key: delegate.key,
            tempo: delegate.tempo,
            songNumber: delegate.hymn_number,
            tags: delegate.theme,
            verses: flatVerses,
            titles: aliases,
            themes: themes,
            notes: notes,
            versions: [version]
        )
    }

    /// Parse OpenSong lyrics into rich sections (chords kept as positions).
    private func parseSections(_ lyrics: String) -> [SongImportSection] {
        let rawLines = lyrics.components(separatedBy: .newlines)
        var sections: [SongImportSection] = []
        var counters: [String: Int] = [:]

        var curType = "verse"
        var curLabel = "Verse 1"
        var curKey = "v1"
        var curLines: [SongLine] = []
        var pendingChords: [SongChord] = []
        var started = false
        // Multi-verse sections: a lyric line starting with a digit N is a
        // line of verse N ("1Amazing grace…", "2'Twas grace…"). The digit
        // used to be imported as part of the lyric. Only when the numbers of
        // a section are 1, 2, … k with k ≥ 2: a hand-written line such as
        // „3 zile am plâns" stays a lyric, where it stands.
        //
        // Every line of the section in file order; `n` is set for a
        // digit-led one. Digit-led lines were kept apart and appended after
        // the others, so a stanza with one of them was projected as lines
        // 1, 3, 2.
        var entries: [(n: Int?, raw: String, chords: [SongChord])] = []

        func flush() {
            let numbers = Set(entries.compactMap(\.n))
            let multi = numbers.count >= 2 && numbers == Set(1...numbers.count)
            for entry in entries where !multi || entry.n == nil {
                curLines += lyric(entry.raw, chords: entry.chords)
            }
            if !curLines.isEmpty {
                sections.append(SongImportSection(sectionKey: curKey, type: curType, label: curLabel, order: sections.count, lines: curLines))
                curLines = []
            }
            if multi {
                for n in numbers.sorted() {
                    let key = curType == "verse" ? "v\(n)" : "\(curKey)\(n)"
                    let label = curType == "verse" ? "Verse \(n)" : "\(curLabel) \(n)"
                    // The number takes the lyric's first column, like the
                    // space of an ordinary line.
                    let lines = entries.filter { $0.n == n }
                        .flatMap { lyric(String($0.raw.dropFirst()), chords: $0.chords) }
                    sections.append(SongImportSection(sectionKey: key, type: curType, label: label,
                                                      order: sections.count, lines: lines))
                }
            }
            entries = []
        }

        /// One lyric line: `|` and `||` break it, `_` is dropped, and the
        /// chords follow their syllables through both. The columns of a chord
        /// line count the lyric as typed, so with the `_` removed and the
        /// indentation trimmed every chord after them sat too far right, and
        /// a line with `|` lost its chords altogether.
        func lyric(_ text: String, chords: [SongChord]) -> [SongLine] {
            // Each part: the characters kept, and the typed column of each.
            var parts: [(chars: [Character], columns: [Int], start: Int)] = [([], [], 0)]
            for (column, character) in text.enumerated() {
                if character == "|" { parts.append(([], [], column + 1)); continue }
                if character == "_" { continue }
                parts[parts.count - 1].chars.append(character)
                parts[parts.count - 1].columns.append(column)
            }
            var lines: [SongLine] = []
            var carried: [SongChord] = []   // chords over a part that came out empty
            for (index, part) in parts.enumerated() {
                let end = index + 1 < parts.count ? parts[index + 1].start : Int.max
                let leading = part.chars.prefix { $0 == " " || $0 == "\t" }.count
                let trimmed = String(part.chars).trimmingCharacters(in: .whitespaces)
                let own = chords.filter { $0.pos >= part.start && $0.pos < end }
                guard !trimmed.isEmpty else { carried += own.map { SongChord(sym: $0.sym, pos: 0) }; continue }
                let placed = own.map { chord in
                    let before = part.columns.prefix { $0 < chord.pos }.count
                    return SongChord(sym: chord.sym, pos: min(max(before - leading, 0), trimmed.count))
                }
                lines.append(makeLine(text: trimmed, chords: carried + placed))
                carried = []
            }
            if lines.isEmpty { return [makeLine(text: "", chords: carried)] }
            return lines
        }

        /// A digit-led line just went by: the chord line above it belongs to
        /// that group, not to the plain line after it too.
        var chordsBelongToNumbered = false

        for line in rawLines {
            if line.hasPrefix("[") {
                flush()
                let tag = line.replacingOccurrences(of: "[", with: "")
                    .replacingOccurrences(of: "]", with: "")
                    .trimmingCharacters(in: .whitespaces)
                let classified = classifySection(tag, counters: &counters)
                curType = classified.type
                curLabel = classified.label
                curKey = classified.key
                pendingChords = []
                chordsBelongToNumbered = false
                started = true
            } else if line.hasPrefix(".") {
                pendingChords = parseChordLine(line)
                chordsBelongToNumbered = false
            } else if line.hasPrefix(";") {
                continue  // comment
            } else if line.hasPrefix("---") || line.hasPrefix("-!!") {
                continue  // page / column break markers, not lyrics
            } else if let digit = line.first, digit.isNumber, let n = Int(String(digit)),
                      line.dropFirst().first?.isNumber != true {
                // The chord line above applies to every numbered line of the group.
                entries.append((n, line, pendingChords))
                chordsBelongToNumbered = true
            } else if line.hasPrefix(" ") {
                if chordsBelongToNumbered { pendingChords = [] }
                entries.append((nil, String(line.dropFirst()), pendingChords))
                pendingChords = []
            } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                if chordsBelongToNumbered { pendingChords = [] }
                entries.append((nil, line, pendingChords))
                pendingChords = []
            }
        }
        flush()

        // Some files have no section markers at all — keep one verse.
        if sections.isEmpty && started == false && !curLines.isEmpty {
            sections.append(SongImportSection(sectionKey: "v1", type: "verse", label: "Verse 1", order: 0, lines: curLines))
        }
        return sections
    }

    private func makeLine(text: String, chords: [SongChord]) -> SongLine {
        guard !chords.isEmpty else { return SongLine(text: text) }
        let clamped = chords.map { SongChord(sym: $0.sym, pos: min(max($0.pos, 0), text.count)) }
        return SongLine(text: text, chords: clamped)
    }

    /// Parse a `.`-prefixed chord line into chords at column positions (column 0 == after the dot).
    private func parseChordLine(_ line: String) -> [SongChord] {
        let chars = Array(line)
        var chords: [SongChord] = []
        var i = 1  // skip leading "."
        while i < chars.count {
            if chars[i] == " " { i += 1; continue }
            var sym = ""
            let start = i
            while i < chars.count, chars[i] != " " {
                sym.append(chars[i]); i += 1
            }
            if !sym.isEmpty { chords.append(SongChord(sym: sym, pos: max(start - 1, 0))) }
        }
        return chords
    }

    private func classifySection(_ tag: String, counters: inout [String: Int]) -> (key: String, label: String, type: String) {
        let upper = tag.uppercased()
        let num = tag.filter { $0.isNumber }

        func nextKey(_ prefix: String) -> Int {
            let n = (counters[prefix] ?? 0) + 1
            counters[prefix] = n
            return n
        }

        // A section kind is a one-letter tag (V, C2, B…) or its word. Any tag
        // starting with C used to be a chorus, so a custom [Coda] became a
        // second "c" and its own key never existed.
        let short = tag.range(of: #"^[A-Za-z]\d*$"#, options: .regularExpression) != nil
        let word = upper.folding(options: .diacriticInsensitive, locale: nil).filter(\.isLetter)
        func kind(_ letter: String, _ words: [String]) -> Bool {
            (short && upper.hasPrefix(letter)) || words.contains { word.hasPrefix($0) }
        }
        if kind("V", ["VERSE", "VERS", "STROFA"]) {
            let n = num.isEmpty ? "\(nextKey("v"))" : num
            return ("v\(n)", "Verse \(n)", "verse")
        } else if kind("C", ["CHORUS", "REFREN"]) {
            let n = num.isEmpty ? nextKey("c") : (Int(num) ?? 1)
            return (n == 1 ? "c" : "c\(n)", n == 1 ? "Chorus" : "Chorus \(n)", "chorus")
        } else if kind("B", ["BRIDGE", "PUNTE"]) {
            let n = num.isEmpty ? nextKey("b") : (Int(num) ?? 1)
            return ("b\(n)", n == 1 ? "Bridge" : "Bridge \(n)", "bridge")
        } else if kind("P", ["PRECHORUS", "PREREFREN"]) {
            return ("p\(nextKey("p"))", "Pre-Chorus", "prechorus")
        } else if kind("T", ["TAG"]) {
            return ("t\(nextKey("t"))", "Tag", "tag")
        } else if kind("E", ["ENDING", "FINAL"]) {
            return ("e", "Ending", "ending")
        } else {
            return (tag.isEmpty ? "s\(counters.count)" : tag, tag, "other")
        }
    }

    /// Map an OpenSong `<presentation>` string (e.g. "V1 C V2 C B") to section keys.
    private func mapPresentation(_ presentation: String, sections: [SongImportSection]) -> [String] {
        let tokens = presentation.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return [] }
        // A token names the section with the key its [tag] got: "C2" is c2,
        // "B2" b2, a custom tag its own key. The number was ignored for
        // everything but verses (C2 played the first chorus again) and custom
        // tags never matched, so those sections were never projected.
        var keys: [String] = []
        for token in tokens {
            if let exact = sections.first(where: { $0.sectionKey.caseInsensitiveCompare(token) == .orderedSame }) {
                keys.append(exact.sectionKey)
                continue
            }
            let upper = token.uppercased()
            let num = Int(token.filter { $0.isNumber })
            let (type, expected): (String, String?) = {
                switch upper.first {
                case "V": return ("verse", num.map { "v\($0)" })
                case "C": return ("chorus", num.map { $0 == 1 ? "c" : "c\($0)" } ?? "c")
                case "B": return ("bridge", "b\(num ?? 1)")
                case "P": return ("prechorus", "p\(num ?? 1)")
                case "T": return ("tag", "t\(num ?? 1)")
                case "E": return ("ending", "e")
                default: return ("", nil)
                }
            }()
            guard !type.isEmpty else { continue }
            if let expected, let hit = sections.first(where: { $0.sectionKey == expected }) {
                keys.append(hit.sectionKey)
            } else if let first = sections.first(where: { $0.type == type }) {
                keys.append(first.sectionKey)
            }
        }
        return keys
    }
}

// MARK: - OpenSong XML Parser Delegate
nonisolated private final class OpenSongParserDelegate: NSObject, XMLParserDelegate {
    var title = ""
    var author = ""
    var copyright = ""
    var ccli = ""
    var key = ""
    var tempo = ""
    var hymn_number = ""
    var theme = ""
    var lyrics = ""
    var presentation = ""
    var capo = ""
    var aka = ""
    var timeSignature = ""
    var user1 = ""
    var user2 = ""
    var user3 = ""

    private var currentElement = ""
    private var currentText = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        switch elementName {
        case "title": title = trimmed
        case "author": author = trimmed
        case "copyright": copyright = trimmed
        case "ccli": ccli = trimmed
        case "key": key = trimmed
        case "tempo": tempo = trimmed
        case "hymn_number": hymn_number = trimmed
        case "theme": theme = trimmed
        case "lyrics": lyrics = currentText  // Don't trim - whitespace matters
        case "presentation": presentation = trimmed
        case "capo": capo = trimmed
        case "aka": aka = trimmed
        case "time_sig", "timesig": timeSignature = trimmed
        case "user1": user1 = trimmed
        case "user2": user2 = trimmed
        case "user3": user3 = trimmed
        default: break
        }

        currentText = ""
    }
}
