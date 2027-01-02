//
//  SheetLetters.swift
//  TopPresenter
//
//  What one letter and a colon say in Romanian song sheets: "O: 1 R 2 R C R"
//  is the order a song is sung in, "I:" what is known about it, "B:" the bridge
//  and "C:" the coda. They stand among the words, and were projected with them.
//

import Foundation

nonisolated enum SheetLetters {
    typealias Section = SongRecord.Section

    /// "R1: Words" → "R", "1", "Words". A point says it only of "B" and "C",
    /// with enough words behind it that it is no "C. Austin Miles".
    private static func mark(_ line: String) -> (letter: Character, number: String, rest: String)? {
        let words = line.drop(while: \.isWhitespace)
        guard let letter = words.first, "ABCFIORS".contains(letter) else { return nil }
        let number = words.dropFirst().prefix(while: \.isNumber), after = words.dropFirst(1 + number.count).drop { $0 == " " }
        guard let sign = after.first, sign == ":" || sign == "." && "ABC".contains(letter), number.count < 2 else { return nil }
        let rest = after.dropFirst().trimmingCharacters(in: .whitespaces)
        if sign == "." { guard after.dropFirst().first == " ", rest.split(separator: " ").count > 3 else { return nil } }
        return (letter, String(number), rest)
    }

    /// Whether a line may be one of them, by its first letters: a library asks
    /// for every line.
    static func maySay(_ line: String) -> Bool {
        var line = line
        return line.withUTF8 { bytes in
            guard let start = bytes.firstIndex(where: { $0 != 0x20 && $0 != 9 }) else { return false }
            // "[C4]".
            if bytes[start] == 0x5B { return tag(String(decoding: bytes, as: UTF8.self)) != nil }
            guard [0x42, 0x43, 0x49, 0x4F].contains(bytes[start]) else { return bytes[start] == 0x53 && (bytes[start...].starts(with: "Structura".utf8) || bytes.count > start + 2 && (0x31...0x39).contains(bytes[start + 1]) && bytes[start + 2] == 0x3A) }
            if bytes[start...].starts(with: "Ordin".utf8) { return true }
            let sign = bytes[(start + 1)...].prefix(3).first { !($0 == 0x20 || (0x30...0x39).contains($0)) }
            return sign == 0x3A || sign == 0x2E && bytes[start] < 0x44
        }
    }

    /// "[C4]", "[V10]", "[T]": the name of a part as its program wrote it. ""
    /// for "[S]", which stands over a text from the Bible.
    private static func tag(_ line: String) -> String? {
        let words = line.trimmingCharacters(in: .whitespaces)
        guard words.utf8.count < 6, words.first == "[", words.last == "]", let letter = words.dropFirst().first else { return nil }
        let number = words.dropFirst(2).dropLast()
        guard number.allSatisfy(\.isNumber), let name = ["C": "Chorus", "V": "Verse", "S": "", "T": "Tag"][letter], number.isEmpty == "ST".contains(letter) else { return nil }
        return name.isEmpty ? "" : name + (number.isEmpty ? "" : " " + number) + ":"
    }

    /// These written out, in a song without chords: "C4" is one too.
    static func withNames(_ sections: [Section]) -> [Section]? {
        func first(_ lines: [SongLine]) -> Int? { lines.firstIndex { !$0.text.allSatisfy(\.isWhitespace) } }
        guard sections.allSatisfy({ $0.lines.allSatisfy(\.chords.isEmpty) }), sections.contains(where: { section in first(section.lines).flatMap { tag(section.lines[$0].text) } != nil }) else { return nil }
        let isRomanian = sections.contains { $0.label.hasPrefix("Strof") }
        return sections.map { section in
            guard let place = first(section.lines), section.lines.count > place + 1, let name = tag(section.lines[place].text) else { return section }
            var section = section
            guard name.isEmpty else { section.lines[place].text = name; return section }
            section.lines.removeSubrange(...place)
            // "(Ioan 14: 16)". Under some "[S]" stands another stanza.
            if section.lines.contains(where: { $0.text.contains(#/\d\s?:\s?\d/#) }) { (section.type, section.label) = (SongSectionKind.other.rawValue, isRomanian ? "Text biblic" : "Scripture") }
            return section
        }
    }

    // MARK: I: about the song

    /// Without the lines about the song, and these. nil when there are none.
    static func withoutInformation(_ sections: [[SongLine]]) -> (sections: [[SongLine]], about: [String])? {
        func isMarked(_ line: SongLine) -> Bool { mark(line.text)?.letter == "I" && line.translations.isEmpty }
        guard sections.contains(where: { $0.contains(where: isMarked) }) else { return nil }
        var out = sections, about: [String] = []
        for place in sections.indices {
            while let first = out[place].firstIndex(where: isMarked), let rest = mark(out[place][first].text)?.rest {
                let step = out[place][first].text.count - rest.count
                out[place][first].text = rest
                for chord in out[place][first].chords.indices { out[place][first].chords[chord].pos = max(out[place][first].chords[chord].pos - step, 0) }
                if ChordLine.read(rest) != nil { out[place][first].text = "Intro: " + rest; continue }
                // "I: Final: …" is sung, and so is what has chords over it.
                if let name = SongHeading(rest), name.kind != nil, !name.rest.isEmpty, rest.contains(":") { continue }
                guard out[place][first].chords.isEmpty, first == 0 || ChordLine.read(out[place][first - 1].text) == nil else { continue }
                var lines = out[place][first...].prefix { order($0.text) == nil && $0.chords.isEmpty }
                // Below it stand more of it, at the end of a song or over the
                // first part; below "Capo 3", the song.
                if ChordSheet.isForPlayers(rest) || first > 0 && place + 1 < sections.count { lines = lines.prefix(1) }
                // The words of an introduction have the same letter.
                guard lines.count == 1 || lines.prefix(2).contains(where: { says($0.text) }) && !lines.contains(where: { ChordLine.read($0.text) != nil }) else { continue }
                // The words may begin right under it: what says nothing of the
                // kind is theirs, but for one line, or two between others.
                var end = 1
                for (offset, line) in lines.enumerated().dropFirst() {
                    if says(line.text) { end = offset + 1 } else if offset - end > 1 { break }
                }
                lines = lines.prefix(sections.count > 1 && lines.count == end + 1 ? end + 1 : end)
                about += lines.map(\.text)
                out[place].removeSubrange(lines.indices)
            }
        }
        return (out, about)
    }

    /// A date, an address, "Vocals by", "Versuri - ".
    private static func says(_ line: String) -> Bool {
        if line.contains(where: { $0 == ":" || $0 == "@" || $0.isNumber }) || line.contains("[email") { return true }
        let words = line.lowercased().split { !$0.isLetter }
        return words.contains { ["by", "text", "versuri", "muzica", "muzică", "melodie", "melodia", "traducere", "autor"].contains($0) }
    }

    // MARK: B: and C: parts

    /// With their names written out, as `PartNames` reads them. Where "S:" or
    /// "F:" stand too, the letters are who sings; after "A." they count.
    static func named(_ sections: [Section]) -> [Section] {
        let marks = sections.flatMap { $0.lines.compactMap { mark($0.text) } }
        guard marks.contains(where: { $0.letter == "B" || $0.letter == "C" }), !marks.contains(where: { "AFS".contains($0.letter) && ($0.letter != "S" || $0.number.isEmpty) }) else { return sections }
        // Where the chorus has another name, "C" is what comes after it all.
        let hasChorus = sections.contains { section in
            section.type == SongSectionKind.chorus.rawValue && section.lines.first { !$0.text.allSatisfy(\.isWhitespace) }.map { mark($0.text)?.letter != "C" } ?? true
                || section.lines.contains { PartNames.heading($0)?.kind == .chorus }
        }
        return sections.map { section in
            var section = section
            for place in section.lines.indices {
                let line = section.lines[place]
                guard line.translations.isEmpty, let mark = mark(line.text), "BC".contains(mark.letter) || mark.letter == "S" && !mark.number.isEmpty, mark.rest.isEmpty || mark.rest.contains(where: \.isLetter) && ChordLine.read(mark.rest) == nil else { continue }
                let name = (mark.letter == "S" ? "Verse" : mark.letter == "B" ? "Bridge" : hasChorus ? "Coda" : "Chorus") + (mark.number.isEmpty ? "" : " " + mark.number) + (mark.rest.isEmpty ? ":" : ": ")
                section.lines[place].text = name + mark.rest
                let step = name.count + mark.rest.count - line.text.count
                for chord in line.chords.indices where line.chords[chord].pos > 0 { section.lines[place].chords[chord].pos += step }
            }
            return section
        }
    }

    // MARK: O: the order

    struct Step: Equatable {
        var kind: SongSectionKind
        var number: Int?
        var times = 1
    }

    /// The steps of a line that says in which order a song is sung: none when
    /// it says so with names this does not know. nil for any other line.
    static func order(_ line: String) -> [Step]? {
        guard let colon = line.prefix(12).firstIndex(of: ":"), ["o", "ordine", "ordinea", "structura"].contains(line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()) else { return nil }
        // "R1x2", "3R", "Strofa I": cut into letters and numbers.
        var runs: [(text: String, isAttached: Bool)] = [], isAttached = false
        for character in line[line.index(after: colon)...].lowercased().replacing("×", with: " x") {
            guard character.isLetter || character.isNumber else { isAttached = false; continue }
            if isAttached, let last = runs.last?.text.last, last.isNumber == character.isNumber { runs[runs.count - 1].text.append(character) } else { runs.append((String(character), isAttached)) }
            isAttached = true
        }
        let names: [String: SongSectionKind] = [
            "s": .verse, "strofa": .verse, "r": .chorus, "ref": .chorus, "refren": .chorus, "refrenul": .chorus, "ch": .chorus, "chorus": .chorus,
            "pc": .prechorus, "prech": .prechorus, "prechorus": .prechorus, "b": .bridge, "bridge": .bridge, "c": .ending, "coda": .ending, "f": .ending, "final": .ending,
        ]
        // What is only played is not in the words; "v" is of another language,
        // where "C" is the chorus.
        let played: Set = ["intro", "instr", "i", "o"], others: Set = ["strofe", "v"]
        let roman = ["i": 1, "ii": 2, "iii": 3, "iv": 4]
        var steps: [Step] = [], isKnown = true, isWord = false, isTimes = false
        /// The number behind "Intro" is not that of a verse.
        var isSkipped = false
        for (text, isAttached) in runs {
            defer { if Int(text) != nil { isSkipped = false } }
            if let number = Int(text) {
                if isSkipped, isTimes || isAttached { continue }
                if isTimes { if !steps.isEmpty { steps[steps.count - 1].times = min(max(number, 1), 20) } } else if !steps.isEmpty, steps[steps.count - 1].number == nil, isAttached || isWord { steps[steps.count - 1].number = number } else { steps.append(Step(kind: .verse, number: number)) }
                (isWord, isTimes) = (false, false)
                continue
            }
            if isWord, let number = roman[text], !steps.isEmpty { steps[steps.count - 1].number = number; isWord = false; continue }
            // "Rx2".
            let name = text.count > 1 && text.hasSuffix("x") ? String(text.dropLast()) : text
            isTimes = name != text || text == "x"
            if text == "x" { continue }
            isWord = name.count > 2
            if let kind = names[name] { steps.append(Step(kind: kind)) } else if others.contains(name) { isKnown = false } else if played.contains(name) { isSkipped = true } else { return nil }
        }
        return runs.count < 2 ? nil : isKnown ? steps : []
    }

    /// The keys of these parts as the steps ask for them. nil when one of them
    /// is not there, or a part with words would never be sung.
    static func keys(_ steps: [Step], in sections: [Section]) -> [String]? {
        func isSung(_ section: Section) -> Bool { section.lines.contains { $0.text.contains(where: \.isLetter) } }
        func all(_ kind: SongSectionKind) -> [Section] { parts.filter { $0.type == kind.rawValue } }
        // An introduction that is only played has no letter.
        var lead = sections.prefix { !isSung($0) }.map(\.key), parts = sections.filter(isSung)
        // "Re major", or the title: a line above the first verse.
        if let first = parts.first, first.type == SongSectionKind.verse.rawValue, first.lines.count == 1, all(.verse).count == (steps.compactMap { $0.kind == .verse ? $0.number : nil }.max() ?? 0) + 1 {
            lead.append(first.key)
            parts.removeFirst()
        }
        // The coda is the last chorus, where the file took its "C" for that.
        let choruses = all(.chorus), coda = all(.ending).isEmpty && choruses.count > 1 && steps.contains { $0.kind == .ending } && !steps.contains { $0.kind == .chorus && $0.number != nil } ? choruses.last : nil
        var out: [String] = [], last: [SongSectionKind: String] = [:], isMissing = false
        for step in steps {
            let same = step.kind == .ending && coda != nil ? [coda!] : all(step.kind).filter { $0.key != coda?.key }
            guard !same.isEmpty else {
                // "C" that the file has no words for.
                if step.kind == .verse || step.kind == .chorus { return nil }
                isMissing = true
                continue
            }
            var section: Section?
            if let number = step.number { section = same.indices.contains(number - 1) ? same[number - 1] : nil } else {
                // The one that stands under this verse, or the one before.
                let after = out.last.flatMap { key in parts.firstIndex { $0.key == key } }.map { parts[($0 + 1)...].prefix { $0.type != SongSectionKind.verse.rawValue } } ?? []
                section = after.first { one in same.contains { $0.key == one.key } } ?? last[step.kind].flatMap { key in same.first { $0.key == key } } ?? same[0]
            }
            guard let section else { return nil }
            last[step.kind] = section.key
            defer { isMissing = false }
            if isMissing, out.last == section.key { continue }
            out += Array(repeating: section.key, count: max(step.times / max(section.repeatCount, 1), 1))
        }
        guard !out.isEmpty, parts.allSatisfy({ out.contains($0.key) }) else { return nil }
        return lead + out
    }
}
