//
//  PartNames.swift
//  TopPresenter
//
//  Names of parts that stand among the words: "Refren:" between two stanzas,
//  "Chorus" under a verse, "R" and "465" from the corners of a slide. Files
//  from the internet have them, and so has what earlier versions read from
//  PowerPoint. They were projected, and the chorus under one of them could not
//  be chosen. Here each begins a part, or asks for the one it names again.
//

import Foundation

nonisolated enum PartNames {
    typealias Section = SongRecord.Section

    // MARK: Names

    /// Words nobody sings on a line by themselves. The others say it with a
    /// mark: "Tag" is a day in German, and "cor" a heart in Catalan.
    private static let sure: Set<String> = ["refren", "refrenul", "refrain", "refrao", "ref", "chorus", "coro", "cor", "estribillo", "bridge", "strofa", "strophe", "estrofa", "verse",
                                            "prechorus", "prerefren", "pre", "pasaj", "refr", "chrous", "chourus", "chours", "corus", "intro", "outro", "coda", "interlude", "interludiu", "interludio", "instrumental", "turnaround", "giro", "canal", "puente", "ponte", "estrofe", "estribilho", "припев", "приспів", "куплет"]

    /// Names of what the band plays, where chords alone stand under them.
    private static let played = Set(["build", "rap", "break", "vuelta", "volta", "vamp", "solo", "instr", "turn"].map { $0.utf8.reduce(UInt64(0)) { $0 << 8 | UInt64($1) } })

    /// The part a line names. With words behind it only where a colon stands
    /// between. Of single letters only "R" is one: "F:" and "B:" are who sings.
    static func heading(_ line: SongLine) -> SongHeading? {
        guard mayName(line.text), SongHeading.mayBegin(line.text), line.translations.isEmpty else { return nil }
        // "<b>Coro</b>", as it was copied from a page.
        let text = line.text.contains("<") ? line.text.replacing(#/</?[a-zA-Z]{1,3}>/#, with: "") : line.text
        guard let heading = SongHeading(text.replacing("\u{A0}", with: " ")), let kind = heading.kind else { return nil }
        let bare = text.drop { !$0.isLetter }, word = bare.prefix(while: \.isLetter), behind = bare.dropFirst(word.count)
        if word.count == 1, word != "R" || heading.rest.isEmpty { return heading.rest.isEmpty && (word.lowercased() == "r" || word == "V" && heading.number != nil) ? heading : nil }
        guard heading.rest.isEmpty else {
            return word.count != 2 && behind.prefix(5).contains(":") && [.verse, .chorus, .bridge, .prechorus, .ending].contains(kind) ? heading : nil
        }
        let isMarked = line.text.contains { ":[](){}<»*#=".contains($0) || $0.isNumber }
        guard isMarked || bare.contains(where: { $0 == " " || $0 == "-" }) || sure.contains(word.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)) else { return nil }
        return isMarked || word.first?.isUppercase == true || word.count > 4 ? heading : nil
    }

    /// Told from its letters: nearly all lines are words, and more than a name
    /// and a number have only the lines with a colon.
    private static func mayName(_ text: String) -> Bool {
        var words = 0, count = 0, isInWord = false
        for byte in text.utf8 {
            if byte == 0x3A || byte == 0x3C { return true }
            count += 1
            guard count <= 32 else { return false }
            let isLetter = byte >= 0x80 || (0x41...0x5A).contains(byte & 0xDF)
            if isLetter, !isInWord { words += 1; if words > 3 { return false } }
            isInWord = isLetter
        }
        return words > 0
    }

    /// Whether a text may have something for `read` or `ofDeck`, by one line.
    static func maySay(_ line: String) -> Bool { heading(SongLine(text: line)) != nil || isPlayed(line) || SheetLetters.maySay(line) }

    /// Read by its letters, as every line of a library is asked: one word, and
    /// signs round it.
    private static func isPlayed(_ line: String) -> Bool {
        var line = line
        return line.withUTF8 { bytes in
            guard bytes.count < 30 else { return false }
            var word: UInt64 = 0, count = 0, isOver = false, isInTag = false
            for byte in bytes {
                if byte == 0x3C { isInTag = true } else if byte == 0x3E { isInTag = false; continue }
                if isInTag { continue }
                guard byte < 0x80 else { return false }
                if (0x61...0x7A).contains(byte | 0x20) {
                    guard !isOver, count < 8 else { return false }
                    count += 1
                    word = word << 8 | UInt64(byte | 0x20)
                } else if count > 0 { isOver = true }
            }
            return played.contains(word)
        }
    }

    /// Of each line the part it names.
    private static func names(_ lines: [SongLine]) -> [SongHeading?] {
        lines.indices.map { place in
            if let name = heading(lines[place]) { return name }
            guard lines[place].chords.isEmpty, isPlayed(lines[place].text), let next = lines[(place + 1)...].first(where: { !isBlank($0) }), !next.chords.isEmpty, !next.text.contains(where: \.isLetter) else { return nil }
            return SongHeading("Instrumental")
        }
    }

    // MARK: Parts that hold more than one

    /// nil when none of them names another, and no stanza stands in a chorus. `order`: as they are sung, empty
    /// for one after the other. `isDeck`: a name after the words is theirs, as
    /// it stood in a corner of their slide. `preface`: the title and the author
    /// where they stand above "Verse 1".
    static func read(_ sections: [Section], order: [String], title: String, isDeck: Bool) -> (outline: SongOutline, preface: [String])? {
        let sections = drawn(SheetLetters.named(sections))
        // Without a name, the only thing to find is where a chorus ends.
        let isNamed = sections.contains { names($0.lines).contains { $0 != nil } }
        guard isNamed || !isDeck && sections.contains(where: { kind($0) == .verse && holdsNext($0.lines, after: nil) }) || mayHoldStanza(sections.filter { [.chorus, .bridge].contains(kind($0)) }.map { $0.lines.map(\.text).joined(separator: "\n") }) else { return nil }
        let walk = inOrder(sections, order), kinds = walk.map(kind)
        var units: [SongOutline.Unit] = [], named: SongOutline.Unit?, preface: [String] = [], seen: Set<String> = []
        /// What a verse had of the chorus at its end: a request, or its words.
        var ending: SongOutline.Unit?
        /// The chorus that a part was, by its key.
        var choruses: [String: String] = [:]
        /// Units of a part that the order sings once more.
        var repeated: Set<Int> = []
        /// What was before a part when it came first: it ends there each time.
        var befores: [String: Before] = [:], holdsMore: Set<String> = []
        for (place, section) in walk.enumerated() {
            // The order had the chorus after each verse, and after this one too.
            // After "Half-Chorus", or another one, it is sung.
            if let asked = ending, !order.isEmpty, kinds[place] == .chorus, seen.contains(section.key), !asked.isVariant,
               asked.words.isEmpty ? asked.number == nil || asked.number == SongHeading(section.label)?.number ?? 1 : asked.words == choruses[section.key] { ending = nil; continue }
            let verse = units.last { $0.kind == .verse }, rest = walk.indices.filter { $0 > place && kinds[$0] == .verse && !seen.contains(walk[$0].key) }
            let before = befores[section.key] ?? {
                let inside = (verse.map(apart) ?? []).last?.number
                return Before(number: inside, isBare: verse?.lines.contains { line in counted(line).map { !$0.isSure && $0.half == 0 && $0.number == inside } ?? false } ?? false, later: rest.isEmpty ? nil : Set(rest.flatMap { numbers(in: walk[$0].lines) }))
            }()
            befores[section.key] = before
            var own = pieces(of: section, kind: kinds[place], hasIntro: kinds.contains(.intro), after: units, count: before)
            // The stanzas go on in the chorus: where several are in the one
            // before it, each is a part too.
            if let verse, kinds[place] == .chorus, verse.number != before.number, own.contains(where: { $0.kind == .verse && $0.number == before.number.map { $0 + 1 } }) { holdsMore.insert(verse.words) }
            // "Verse 2" inside the part of a chorus: once, and not each time the
            // chorus is sung.
            let isNew = seen.insert(section.key).inserted
            if !isNew, kinds[place] == .chorus { own = [own[0]] + own.dropFirst().filter { $0.kind != .verse } }
            // The bridge inside it comes after the last one.
            if kinds[place] == .chorus, walk[(place + 1)...].contains(where: { $0.key == section.key }) { own = [own[0]] + own.dropFirst().filter { $0.kind != .bridge && $0.kind != .ending } }
            // Chords alone under "Refren x2": the one that has words, and then
            // these.
            for offset in own.indices.dropFirst().reversed() where !own[offset].lines.isEmpty && own[offset].words.isEmpty && !own[offset].isAgain && (units + own[..<offset]).contains(where: { $0.kind == own[offset].kind && !$0.words.isEmpty }) {
                own.insert(SongOutline.Unit(kind: .interlude, lines: own[offset].lines), at: offset + 1)
                own[offset].lines = []
            }
            // Named at the end of the part before.
            if let name = named, own[0].kind == .verse, !own[0].lines.isEmpty { (own[0].kind, own[0].label, own[0].number, own[0].repeats, own[0].isVariant) = (name.kind, "", name.number, max(name.repeats, own[0].repeats), name.isVariant) }
            named = nil
            // Its first line says what it is.
            let hasTop = !own[0].lines.isEmpty
            if !hasTop, own.count > 1 || own[0].kind != .chorus {
                if own.count > 1, own[0].repeats > 1 { (own[1].repeats, own[1].isRepeatedAlone) = (max(own[1].repeats, own[0].repeats), false) }
                own.removeFirst()
            }
            if place == 0, hasTop, own.count > 1, own[0].kind == .verse {
                if let head = ChordSheet.head(own[0].lines, title: title) {
                    own.removeFirst()
                    preface = head
                } else if own[1].kind == .verse, (own[1].number ?? 1) == 1, own[0].lines.count < 4, own[0].lines.allSatisfy(\.chords.isEmpty) { preface = own.removeFirst().lines.map(\.text) }
            }
            if let last = own.last, last.lines.isEmpty, let kind = last.kind, let line = section.lines.last(where: { !isBlank($0) }), heading(line)?.isAgain != true {
                let next = place + 1 < walk.count ? walk[place + 1] : nil, words = next?.lines.filter { !isBlank($0) } ?? [], name = words.first.flatMap(heading)
                // The same name again over the next part, or the next part is one.
                let isNext = if let name { name.kind == kind && (words.count > 1 || !name.rest.isEmpty) && (last.number == nil || name.number == nil || last.number == name.number) } else { next.map { self.kind($0) == kind } ?? false }
                // "(Chorus)" twice is asked for twice.
                if own.count > 1, own[own.count - 2].kind == kind, !own[own.count - 2].lines.isEmpty {
                    own[own.count - 2].repeats = max(own[own.count - 2].repeats, last.repeats)
                    own.removeLast()
                } else if isNext {
                    own.removeLast()
                } else if isDeck, own.count == 2, name == nil {
                    (own[0].kind, own[0].label, own[0].number, own[0].repeats) = (kind, "", nil, max(last.repeats, own[0].repeats))
                    own.removeLast()
                } else if !kinds.contains(kind), !units.contains(where: { $0.kind == kind }), !own.dropLast().contains(where: { $0.kind == kind }) {
                    if let next, name == nil, self.kind(next) == .verse { named = last }
                    own.removeLast()
                }
            }
            if !isNew { repeated.formUnion(units.count..<units.count + own.count) }
            units += own
            if kinds[place] == .chorus, choruses[section.key] == nil { choruses[section.key] = own.first { $0.kind == .chorus }?.words }
            ending = kinds[place] == .verse && own.last?.kind == .chorus ? own.last : nil
        }
        var ended: [SongOutline.Unit] = [], last = 0, parted: [String: Int] = [:]
        for var unit in endChorus(units, repeated: repeated, isNamed: isNamed) {
            guard unit.kind == .verse else { ended.append(unit); continue }
            // A file that has two stanzas in each part counts the parts.
            let places = [unit.number, last + 1].compactMap(\.self), place = isDeck ? nil : parted[unit.words] ?? places.first { holdsNext(unit.lines, after: $0) }
            // The same each time the order sings it.
            if let place { (unit.number, parted[unit.words]) = (place, place) }
            ended += place != nil || holdsMore.contains(unit.words) ? apart(unit) : [unit]
            last = ended.last?.number ?? last + 1
        }
        guard isNamed || ended.count > walk.count else { return nil }
        units = counted(ended)
        guard units.contains(where: { !$0.words.isEmpty }) else { return nil }
        var outline = SongOutline(units, keepsPlayed: true)
        if !isDeck, order.isEmpty || order == sections.map(\.key) { outline.returnToChorus() }
        return (outline, preface)
    }

    /// The verses counted again, with those that were inside another part. One
    /// that is asked for by its number is asked for by the new one; one that
    /// was not sung yet ("STR 2:" by itself) asks for nothing.
    private static func counted(_ units: [SongOutline.Unit]) -> [SongOutline.Unit] {
        var out: [SongOutline.Unit] = [], count = 0, places: [String: Int] = [:], numbers: [Int: Int] = [:], isDropped = false
        for var unit in units {
            // Words under "Repeat Chorus": the chorus again, or what comes
            // after it. "Chorus" in a part by itself stands over the next one.
            if !unit.words.isEmpty, unit.kind == .verse || unit.isAgain, let last = out.last, last.kind != .verse, last.lines.isEmpty {
                let known = out.filter { $0.kind == last.kind && !$0.words.isEmpty }.map(\.words)
                if known.contains(unit.words) || known.isEmpty && unit.isAgain && last.isAgain {
                    out.removeLast()
                    (unit.kind, unit.number, unit.repeats) = (last.kind, last.number, max(last.repeats, unit.repeats))
                }
            }
            if unit.kind == .verse, !unit.lines.isEmpty {
                let words = unit.words, place = places[words] ?? count + 1
                count = max(count, place)
                if !words.isEmpty { places[words] = place }
                if let number = unit.number, numbers[number] == nil { numbers[number] = place }
                unit.number = nil
            } else if unit.kind == .verse, let number = unit.number {
                guard let place = numbers[number] else { isDropped = true; continue }
                unit.number = place
            } else if unit.lines.isEmpty, unit.number != nil, Set(out.filter { $0.kind == unit.kind && !$0.words.isEmpty }.map(\.words)).count == 1 {
                // "Chorus 2" alone: the second time.
                unit.number = nil
            }
            if let last = out.last, last.kind == unit.kind {
                // The chorus around a part that is no more.
                if isDropped, last.words == unit.words { isDropped = false; continue }
            }
            isDropped = false
            out.append(unit)
        }
        return out
    }

    /// "####CHORUS:" over the chorus, and "####" where it comes again.
    private static func drawn(_ sections: [Section]) -> [Section] {
        guard sections.contains(where: { $0.lines.contains { $0.text.hasPrefix("####") && heading($0)?.kind == .chorus } }) else { return sections }
        return sections.map { section in
            var section = section
            for place in section.lines.indices where section.lines[place].text.count > 2 && section.lines[place].text.allSatisfy({ $0 == "#" }) { section.lines[place].text = "Chorus" }
            return section
        }
    }

    /// "1. Mare ești Tu", "2: …", "3 Mare …", in front of the words of a stanza:
    /// its number and its words. `isSure`: with a dot or the like.
    static func counted(_ line: SongLine) -> (number: Int, line: SongLine, isSure: Bool, half: Int)? {
        guard let first = line.text.utf8.first(where: { $0 != 0x20 }), (0x30...0x39).contains(first) || first == 0x28 || first == 0x5B, !isOrder(line.text) else { return nil }
        guard let (number, words, isSure, half) = stanza(line.text), let next = words.first, !next.isNumber, next != ")" else { return nil }
        return (number, rest(of: line, words), isSure, half)
    }

    /// Whether one of the choruses of a song may have a stanza under it: by a
    /// number in it, or by another that begins like it and is not as long.
    static func mayHoldStanza(_ parts: some Sequence<(type: String, text: String)>) -> Bool {
        mayHoldStanza(parts.filter { $0.type == SongSectionKind.chorus.rawValue || $0.type == SongSectionKind.bridge.rawValue }.map(\.text))
    }

    private static func mayHoldStanza(_ choruses: [String]) -> Bool {
        var counts: [String: Int] = [:]
        for text in choruses {
            let lines = text.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
            guard let first = lines.first else { continue }
            if lines.count > 2, lines.dropFirst(2).contains(where: { counted(SongLine(text: String($0))) != nil }) { return true }
            if choruses.count > 1, counts.updateValue(lines.count, forKey: SongText.key(String(first))).map({ $0 != lines.count }) == true { return true }
        }
        return false
    }

    /// "1 R 2 2xR C": the order they are sung in, and no stanza.
    private static func isOrder(_ line: String) -> Bool {
        let letters: Set<Substring> = ["R", "C", "B", "P", "PR", "PC", "F", "T", "S", "V", "E", "I", "x", "X", "xR", "xC", "xB", "Rx", "Cx", "Bx"]
        return line.split { !$0.isLetter }.allSatisfy(letters.contains)
    }

    /// "5. …", "5: …", "5} …", "5 Text", "5Text", "5 /: …", "5| …", "[5]": the number of a
    /// stanza, and what follows it. "5A. …" is the first half of one, `half` 1.
    /// "2:4" is a place in the Bible, and so is "1 Ioan 4".
    private static func stanza(_ line: String) -> (number: Int, rest: String, isSure: Bool, half: Int)? {
        if let heading = SongHeading(line) { return heading.kind == nil ? heading.number.map { ($0, heading.rest, !heading.rest.isEmpty, 0) } : nil }
        let words = line.drop { $0 == " " }, digits = words.prefix(while: \.isNumber), behind = words.dropFirst(digits.count)
        guard (1...2).contains(digits.count), let number = Int(digits), let sign = behind.first else { return nil }
        let rest = behind.trimmingCharacters(in: .whitespaces), next = behind.dropFirst()
        if sign == ":" { return next.first.map { !$0.isNumber } == true ? (number, next.trimmingCharacters(in: .whitespaces), true, 0) : nil }
        if sign == "}" { return next.contains(where: \.isLetter) ? (number, next.trimmingCharacters(in: .whitespaces), true, 0) : nil }
        if let half = Array("ABCD").firstIndex(of: sign), next.hasPrefix(". ") { return (number, next.dropFirst(2).trimmingCharacters(in: .whitespaces), true, half + 1) }
        if ["/:", "//:", "|:", "||:", "\\:", "‖:"].contains(where: rest.hasPrefix) { return (number, rest, true, 0) }
        if rest.first == "|" {
            let words = rest.drop { $0 == "|" || $0 == " " }
            return !words.contains("|") && words.first?.isUppercase == true && words.dropFirst().first?.isLowercase == true && !words.split(separator: " ").allSatisfy({ ChordLine.isChord(String($0)) }) ? (number, String(words), true, 0) : nil
        }
        // "2X", "2Nd": no word begins there.
        guard sign == " " ? rest.first?.isUppercase == true : sign.isUppercase && sign != "X" && next.first?.isLowercase == true && !["Nd", "St", "Rd", "Th"].contains(rest.prefix(2)),
              rest.wholeMatch(of: #/\p{L}+\.? \d+(?: ?[:.,] ?\d+(?: ?[-–] ?\d+)?)?/#) == nil else { return nil }
        return (number, rest, false, 0)
    }

    /// The numbers written in front of lines of the songs' stanzas.
    private static func numbers(in lines: [SongLine]) -> [Int] { lines.compactMap { counted($0).flatMap { $0.half == 0 ? $0.number : nil } } }

    /// What tells whether "3. …" in a chorus is the next stanza.
    private struct Before {
        /// The last number of the stanza before, also where it holds several.
        var number: Int?
        /// It is written there without a sign, as the next one may be.
        var isBare = false
        /// Numbers of the stanzas that come after this part. None: nil.
        var later: Set<Int>?
    }

    /// Under a stanza stands the next one, and its number is the only one in
    /// that part. A psalm has more of them, or a small one at its beginning.
    /// `number` nil: whichever it is.
    private static func holdsNext(_ lines: [SongLine], after number: Int?) -> Bool {
        let lines = lines.filter { !isBlank($0) }, places = lines.indices.filter { counted(lines[$0]) != nil }
        guard places.count == 1, let place = places.first, place > 1, place + 1 < lines.count, let next = counted(lines[place]),
              !"⁰¹²³⁴⁵⁶⁷⁸⁹".contains(lines[0].text.first ?? " ") else { return false }
        return next.isSure && next.half == 0 && next.number == (number ?? next.number - 1) + 1
    }

    /// "1. …" says more than the place it has among the parts.
    private static func number(of section: Section) -> Int? {
        section.lines.first { !isBlank($0) }.flatMap { stanza($0.text) }.flatMap { $0.isSure && $0.half == 0 ? $0.number : nil } ?? SongHeading(section.label)?.number
    }

    /// A stanza with those that go on counting under it, each by itself.
    private static func apart(_ unit: SongOutline.Unit) -> [SongOutline.Unit] {
        var out = [unit], number = unit.number
        out[0].lines = []
        // "3 Crai …" under "1. …" and "2. …" is sung.
        let isSure = unit.lines.contains { counted($0)?.isSure == true }
        for (place, line) in unit.lines.enumerated() {
            if place > 0, let next = counted(line), next.isSure == isSure, let last = number, next.number == last + 1 {
                out.append(SongOutline.Unit(kind: .verse, number: next.number, repeats: unit.isRepeatedAlone ? 1 : unit.repeats, lines: [next.line]))
                number = next.number
            } else {
                out[out.count - 1].lines.append(line)
            }
        }
        for place in out.indices { trim(&out[place].lines) }
        return out
    }

    /// `after`: what came before this part, and what it says about its numbers.
    private static func pieces(of section: Section, kind: SongSectionKind, hasIntro: Bool, after before: [SongOutline.Unit], count: Before) -> [SongOutline.Unit] {
        // "Turnaround" is an interlude with a name of its own.
        var out = [SongOutline.Unit(kind: kind, number: kind == .verse ? number(of: section) : nil,
                                    label: SongSectionKind.classify(section.label) == kind && kind != .other ? "" : section.label, repeats: section.repeatCount, lines: [])]
        let names = names(section.lines)
        /// A stanza began here by its number, with a sign or without: the next
        /// one may too.
        var counting: Bool?
        for (place, line) in section.lines.enumerated() {
            guard let name = names[place] else {
                // "R:" and "5. …" under it, or under its words where that is the
                // number that comes next: the chorus, and then this stanza.
                if let last = out.last, last.kind != .verse || counting != nil && counted(line)?.isSure == counting && last.lines.count(where: { !isBlank($0) }) > 1, out.count > 1, let (number, words, isSure, _) = stanza(line.text),
                   isSure && last.lines.allSatisfy(isBlank) || out.last(where: { $0.kind == .verse })?.number == number - 1 {
                    counting = isSure
                    out.append(SongOutline.Unit(kind: .verse, number: number, lines: words.isEmpty ? [] : [rest(of: line, words)]))
                // Of a part that is the chorus, or a bridge, two lines stand
                // before it; and "3. …" may come under it.
                } else if kind == .chorus || kind == .bridge, let last = out.last, last.kind == kind || out.count > 1 && last.kind == .verse, last.lines.count(where: { !isBlank($0) }) > 1, section.lines[(place + 1)...].contains(where: { !isBlank($0) }),
                          let (number, words, isSure, half) = counted(line), number > 1, half == 0, Self.isNext(number, isSure: isSure, after: out, count), !section.lines.contains(where: { counted($0)?.number == 1 }) {
                    // "2: C: …", as one wrote "cuplet".
                    out.append(SongOutline.Unit(kind: .verse, number: number, lines: [words.text.hasPrefix("C: ") ? rest(of: words, String(words.text.dropFirst(3))) : words]))
                } else if let last = out.last, last.isAgain, last.lines.isEmpty, !isBlank(line) {
                    out.append(SongOutline.Unit(kind: .verse, isAgain: true, lines: [line]))
                } else {
                    out[out.count - 1].lines.append(line)
                }
                continue
            }
            let after = names.indices.dropFirst(place + 1), words = after.prefix { names[$0] == nil }.count { !isBlank(section.lines[$0]) }, isLast = after.allSatisfy { names[$0] == nil }
            // What comes after it is sung as before. An intro is sung where a
            // name ends it, and asked for again where there is one.
            if name.kind == .interlude || name.kind == .intro && !(words == 0 ? hasIntro : words < 5 && !isLast) {
                if !line.chords.isEmpty { out[out.count - 1].lines.append(played(line)) }
                continue
            }
            var unit = SongOutline.Unit(kind: name.kind, number: name.number, repeats: name.repeats, isRepeatedAlone: name.number != nil, isVariant: name.isVariant, isAgain: name.isAgain && name.rest.isEmpty, lines: [])
            // "Refren x2" over the next stanza, where the chorus is known.
            if name.isCounted, name.kind == .chorus, name.number == nil, let next = after.first(where: { !isBlank(section.lines[$0]) }), names[next] == nil, section.lines[next].text.contains(where: \.isLetter) {
                let tops = (before + out).filter { $0.kind == .chorus }.compactMap { $0.lines.first { $0.text.contains(where: \.isLetter) } }.map { SongText.key($0.text) }
                unit.isAgain = !tops.isEmpty && !tops.contains(SongText.key(section.lines[next].text))
            }
            if !name.rest.isEmpty { unit.lines = [Self.rest(of: line, name.rest)] } else if !line.chords.isEmpty { unit.lines = [SongLine(text: "", chords: line.chords)] }
            out.append(unit)
        }
        for place in out.indices {
            trim(&out[place].lines)
            // "(repeat)" under its words.
            if out[place].lines.count > 1, let last = out[place].lines.last, last.chords.isEmpty, last.translations.isEmpty, let times = SongRepeats.times(last.text) {
                out[place].lines.removeLast()
                (out[place].repeats, out[place].isRepeatedAlone) = (max(times, out[place].repeats), false)
                trim(&out[place].lines)
            }
            if out[place].isAgain, !out[place].lines.isEmpty, out[place].words.isEmpty { out[place].kind = .interlude }
            // "Refren", and "x2" under it.
            if place > 0, out[place].lines.count == 1, out[place].lines[0].chords.isEmpty, let times = SongRepeats.times(out[place].lines[0].text) { (out[place].lines, out[place].repeats) = ([], max(times, out[place].repeats)) }
            // "*" alone is no part.
            if out[place].lines.allSatisfy({ $0.chords.isEmpty && $0.translations.isEmpty && !$0.text.contains { $0.isLetter || $0.isNumber } }) { out[place].lines = [] }
        }
        return out
    }

    /// A number without a sign may be one that is sung: it counts where the
    /// stanza before has its own, and without one too, or where no stanza comes
    /// after the chorus. One that a later stanza has is none of this chorus.
    private static func isNext(_ number: Int, isSure: Bool, after out: [SongOutline.Unit], _ count: Before) -> Bool {
        if let verse = out.last(where: { $0.kind == .verse }) { return verse.number == number - 1 }
        return count.number == number - 1 && (isSure || count.isBare || count.later == nil) && count.later?.contains(number) != true
    }

    /// Where no blank line stood between the chorus and the next stanza, both
    /// are in it. It ends where it comes again after that and is shorter, or
    /// before the words of a stanza that the song has. "Half-Chorus" says
    /// nothing about the whole one, and neither do its last lines in a tag. Where
    /// the order sings the same part once more, the stanza is not sung with it
    /// again. The last one first: a copy may hold a stanza too.
    ///
    /// In a song without a name of a part only a whole copy says it, and only
    /// where the chorus did not stand there without those lines before: then they
    /// are its longer end. Where another one goes on as it does, it is that long,
    /// and the copy only its beginning once more.
    private static func endChorus(_ units: [SongOutline.Unit], repeated: Set<Int>, isNamed: Bool) -> [SongOutline.Unit] {
        let written = units.map { unit in unit.lines.filter { !isBlank($0) }.map { SongText.key($0.text) } }
        var ends: [[String]: Int] = [:], all = written
        for place in units.indices.dropFirst().reversed() where units[place].kind == .chorus && written[place].count > 3 {
            let own = written[place]
            var end: Int?
            defer { if let end = ends[own] { all[place] = Array(own[..<end]) } }
            if units.indices.contains(place + 1), units[place + 1].kind == .chorus {
                let later = units.indices.filter { $0 > place && units[$0].kind == .chorus && !units[$0].isVariant && !isBroken(units[$0]) }.map { other in (words: all[other], same: zip(own, all[other]).prefix { $0 == $1 }.count) }.filter { $0.same > 1 }
                let begun = later.filter { $0.same + 3 <= own.count && ($0.words.count - $0.same) * 3 <= $0.same }
                // One that is in it whole says more than one that ends otherwise.
                let whole = later.filter { $0.same == $0.words.count && $0.same + 2 <= own.count }.map(\.same).max()
                if isNamed, !begun.isEmpty { end = max(whole ?? 0, begun.map { goOn(own, $0.words, from: $0.same) }.max() ?? 0) }
                if !isNamed, let whole, !own[..<whole].contains(own[whole]), !units.indices.contains(where: { $0 < place && units[$0].kind == .chorus && written[$0].count < own.count && written[$0].starts(with: own[..<whole]) || $0 != place && !repeated.contains($0) && units[$0].kind == .chorus && written[$0].starts(with: own[...whole]) }) { end = whole }
            }
            guard isNamed else { if let end { ends[own] = min(ends[own] ?? end, end) }; continue }
            if end == nil {
                let verses = units.indices.filter { units[$0].kind == .verse && all[$0].count > 1 && all[$0].count + 1 < own.count && own.suffix(all[$0].count).elementsEqual(all[$0]) }
                let before = verses.filter { verse in verse < place || units.indices.contains { units[$0].kind == .chorus && all[$0].elementsEqual(own.dropLast(all[verse].count)) } }
                if let verse = before.map({ all[$0].count }).max() { end = own.count - verse }
            }
            // Asked for where it stands itself: a stanza came between.
            if end == nil, units.indices.contains(place + 1), units[place + 1].kind == .chorus, units[place + 1].lines.isEmpty { end = stanzaInside(units[place], first: units.first { $0.kind == .verse && !$0.words.isEmpty }) }
            if let end { ends[own] = min(ends[own] ?? end, end) }
        }
        guard !ends.isEmpty else { return units }
        return units.indices.flatMap { place -> [SongOutline.Unit] in
            guard units[place].kind == .chorus, let count = ends[written[place]] else { return [units[place]] }
            let lines = units[place].lines, end = lines.indices.filter { !isBlank(lines[$0]) }[count]
            var chorus = units[place]
            chorus.lines = Array(lines[..<end])
            trim(&chorus.lines)
            return repeated.contains(place) ? [chorus] : [chorus, SongOutline.Unit(kind: .verse, lines: Array(lines[end...]))]
        }
    }

    /// How far a chorus goes on as the copy does, when a line is not written
    /// quite the same: with "x2", with another word, or on two lines.
    private static func goOn(_ own: [String], _ copy: [String], from same: Int) -> Int {
        func words(_ line: String) -> [Substring] { line.split(separator: " ").filter { !$0.allSatisfy { $0.isNumber || $0 == "x" } } }
        func isNear(_ line: [Substring], _ other: [Substring]) -> Bool { line == other || Set(line).intersection(other).count * 2 > max(Set(line).count, Set(other).count) }
        var end = same
        for line in copy[same...] {
            guard end + 2 < own.count else { break }
            if words(own[end] + " " + own[end + 1]) == words(line) { end += 2 } else if isNear(words(own[end]), words(line)) { end += 1 } else { break }
        }
        return end
    }

    /// "Only Jesus…": not written to its end.
    private static func isBroken(_ unit: SongOutline.Unit) -> Bool {
        unit.lines.last { !isBlank($0) }.map { $0.text.hasSuffix("...") || $0.text.hasSuffix("…") } ?? false
    }

    /// The line with which a stanza begins in a chorus, as its chords tell: after
    /// bars that are only played, where there are none any more, or where those
    /// of the first stanza come.
    private static func stanzaInside(_ chorus: SongOutline.Unit, first verse: SongOutline.Unit?) -> Int? {
        let lines = chorus.lines.filter { !isBlank($0) }
        func isSung(_ line: SongLine) -> Bool { line.text.contains(where: \.isLetter) }
        func isCut(_ place: Int) -> Int? { lines[..<place].count(where: isSung) > 1 && lines[place...].count(where: isSung) > 1 ? place : nil }
        let played = lines.indices.filter { !isSung(lines[$0]) && !lines[$0].chords.isEmpty }
        if played.count == 1 { return isCut(played[0] + 1) }
        guard let last = lines.lastIndex(where: { !$0.chords.isEmpty }) else { return nil }
        if lines.count - last > 3 { return isCut(last + 1) }
        func chords(_ lines: some Sequence<SongLine>) -> [[String]] { lines.map { $0.chords.map(\.sym) } }
        let start = chords((verse?.lines ?? []).filter(isSung))
        guard start.count > 2, start.count(where: { !$0.isEmpty }) * 2 >= start.count, lines.count > start.count + 1, chords(lines.suffix(start.count)) == start else { return nil }
        return isCut(lines.count - start.count)
    }

    /// "Intro: {G D}": nothing to sing, and the chords behind the name.
    private static func played(_ line: SongLine) -> SongLine {
        let name = line.text.trimmingCharacters(in: .whitespaces), step = max(name.count + 1 - (line.chords.map(\.pos).min() ?? 0), 0)
        return SongLine(text: "", chords: [SongChord(sym: name, pos: 0)] + line.chords.map { SongChord(sym: $0.sym, pos: $0.pos + step) })
    }

    /// The words behind the name, with their chords over them.
    private static func rest(of line: SongLine, _ rest: String) -> SongLine {
        var line = line
        let cut = line.text.count - rest.count
        line.text = rest
        for place in line.chords.indices { line.chords[place].pos = max(line.chords[place].pos - cut, 0) }
        return line
    }

    private static func kind(_ section: Section) -> SongSectionKind { SongSectionKind(rawValue: section.type) ?? .classify(section.type) }
    private static func isBlank(_ line: SongLine) -> Bool { line.chords.isEmpty && line.text.allSatisfy(\.isWhitespace) }
    private static func trim(_ lines: inout [SongLine]) {
        while lines.first.map(isBlank) == true { lines.removeFirst() }
        while lines.last.map(isBlank) == true { lines.removeLast() }
    }

    /// An order that leaves one out says nothing of where that one belongs.
    private static func inOrder(_ sections: [Section], _ order: [String]) -> [Section] {
        guard Set(order).isSuperset(of: sections.map(\.key)) else { return sections }
        return order.compactMap { key in sections.first { $0.key == key } }
    }

    // MARK: The corners of a slide

    /// A slide of a hymn book as earlier versions read it: the title, the
    /// words, "1" for the stanza or "R", and "465" for the hymn, in one part.
    private struct Slide {
        var kind: SongSectionKind, repeats: Int
        var before: [SongLine], after: [SongLine] = []
        var hymn: Int?, stanza: Int?, isChorus = false, isTemplate = false
        /// It has a line of `leftovers`.
        var isLeft = false
    }

    /// Two lines of other hymns that were in the template of a book.
    private static let leftovers: Set<String> = [SongText.key("O, ce valuri, de-ndurare"), "template"]
    /// And how the stanzas of the hymns they were made with begin.
    private static let templates: Set<String> = [SongText.key("Sfânt ești, sfânt ești, sfânt ești,"), SongText.key("Cât timp Isus ne va domni")]

    /// nil for a song without such numbers.
    static func ofDeck(_ sections: [Section], order: [String], title: String) -> SongOutline? {
        let digits = title.prefix(while: \.isNumber), own = Int(digits), name = SongText.letters(String(title.dropFirst(digits.count)))
        let walk = inOrder(sections, order)
        var counts: [Int: Int] = [:]
        for section in sections { for number in Set(section.lines.compactMap(number)) { counts[number, default: 0] += 1 } }
        guard counts.contains(where: { $0.value > 1 || $0.key == own }) else { return nil }
        var slides = walk.map { slide($0, own: own, counts: counts, of: sections.count) }
        guard slides.contains(where: { $0.hymn != nil || $0.stanza != nil }) else { return nil }
        // What all slides of a hymn begin with, or have beside its number, is
        // its title.
        for hymn in Set(slides.compactMap(\.hymn)) {
            let places = slides.indices.filter { slides[$0].hymn == hymn }
            var hasTitle = false
            func isTitle(_ keys: [String]) -> Bool {
                guard let first = keys.first, !first.isEmpty, keys.allSatisfy({ $0 == first }) else { return false }
                return first.filter { $0 != " " } == name || !hasTitle && keys.count > 2 && Set(places.map { slides[$0].before.map(\.text) + slides[$0].after.map(\.text) }).count > 1
            }
            // Beside the number, with the words of the stanza under it.
            let behind = places.filter { slides[$0].after.count > 1 && !slides[$0].before.isEmpty }
            if behind.count == places.count, places.count > 1, !places.contains(where: { slides[$0].before.contains { SongText.letters($0.text) == name } }), places.allSatisfy({ SongText.letters(slides[$0].after[0].text) == name }) {
                for place in places { slides[place].after.removeFirst() }
                hasTitle = true
            }
            let beside = places.filter { slides[$0].after.count == 1 && !slides[$0].before.isEmpty }
            if beside.count * 2 >= places.count, isTitle(beside.map { SongText.key(slides[$0].after[0].text) }) {
                for place in beside { slides[place].after = [] }
                hasTitle = true
            }
            if isTitle(places.map { slides[$0].before.first.map { SongText.key($0.text) } ?? "" }), places.allSatisfy({ slides[$0].before.count + slides[$0].after.count > 1 }) {
                for place in places { slides[place].before.removeFirst() }
            }
        }
        // The one a template of the book came with.
        if let own, slides.contains(where: { $0.hymn == own }) { slides.removeAll { $0.isTemplate && $0.hymn != own } }
        // Or the first stanza of the hymn that the template was made with.
        if slides.count > 1, slides[0].isLeft, let other = slides[0].hymn, other != own, !slides.dropFirst().contains(where: { $0.hymn == other }) { slides.removeFirst() }
        // Its stanza under the number of this one.
        if slides.count > 1, slides[0].isLeft, slides[1].stanza == slides[0].stanza, slides[1].hymn == slides[0].hymn, slides[0].before.contains(where: { templates.contains(SongText.key($0.text)) }),
           slides[1].before.map(\.text) != slides[0].before.map(\.text) { slides.removeFirst() }
        // The file of the hymn before it in the book was the beginning of this
        // one, and its slides are still in front.
        if let own, let first = slides.firstIndex(where: { $0.hymn == own }), first > 0, slides[first].stanza == 1, slides[..<first].allSatisfy({ $0.hymn == own - 1 }), !slides[first...].contains(where: { $0.hymn == own - 1 }) { slides.removeFirst(first) }
        let main = own.flatMap { own in slides.contains { $0.hymn == own } ? own : nil } ?? slides.lazy.compactMap(\.hymn).first
        var units: [SongOutline.Unit] = [], used: Set<Int> = []
        // Read before they are compared, or "3x" and "x3" make a stanza two.
        let sung = SongRepeats.read(slides.map { slide in
            var lines = slide.before + slide.after
            trim(&lines)
            return lines
        }, counts: slides.map(\.repeats))
        for (slide, sung) in zip(slides, sung) {
            var unit = SongOutline.Unit(kind: slide.isChorus ? .chorus : slide.stanza != nil ? .verse : slide.kind, repeats: sung.times, lines: sung.lines)
            guard !unit.words.isEmpty else { continue }
            if let last = units.indices.last, unit.words == units[last].words { units[last].repeats = max(units[last].repeats, unit.repeats); continue }
            if let stanza = slide.stanza, !slide.isChorus, slide.hymn == nil || slide.hymn == main {
                // A stanza on two slides is one of them in two halves.
                if let last = units.last, last.kind == .verse, last.number == stanza { (unit.number, unit.part) = (stanza, last.part.isEmpty ? "b" : "c") } else if used.insert(stanza).inserted { unit.number = stanza }
            }
            units.append(unit)
        }
        guard !units.isEmpty else { return nil }
        var outline = SongOutline(units)
        outline.returnToChorus()
        return outline
    }

    private static func number(_ line: SongLine) -> Int? {
        let text = line.text.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".)")))
        return line.chords.isEmpty && (1...4).contains(text.count) && text.allSatisfy(\.isNumber) ? Int(text) : nil
    }

    private static func slide(_ section: Section, own: Int?, counts: [Int: Int], of total: Int) -> Slide {
        let lines = section.lines.filter { !isBlank($0) }
        func isMark(_ line: SongLine) -> Bool { number(line) != nil || heading(line)?.rest.isEmpty == true }
        var run: Range<Int>?
        for start in lines.indices where isMark(lines[start]) && (start == 0 || !isMark(lines[start - 1])) {
            let end = lines[start...].firstIndex { !isMark($0) } ?? lines.endIndex
            guard lines[start..<end].contains(where: { number($0) != nil }) else { continue }
            if run == nil || lines[start..<end].contains(where: { number($0) == own }) { run = start..<end }
        }
        let out = Slide(kind: kind(section), repeats: section.repeatCount, before: lines)
        guard let run else { return out }
        var slide = out, numbers = lines[run].compactMap(number)
        let name = lines[run].lazy.compactMap(heading).first
        slide.isChorus = name?.kind == .chorus
        let hymn = numbers.first { $0 == own } ?? numbers.filter { counts[$0, default: 0] > 1 && $0 > total }.max() ?? (numbers.count > 1 || name != nil || numbers[0] > total ? numbers.max() : nil)
        if let hymn, let place = numbers.firstIndex(of: hymn) { numbers.remove(at: place); slide.hymn = hymn }
        slide.stanza = numbers.first { $0 > 0 && $0 < 30 }
        slide.isTemplate = lines.first.map { SongText.key($0.text) == "template" } == true
        slide.isLeft = slide.isTemplate || lines[run.upperBound...].contains { leftovers.contains(SongText.key($0.text)) }
        func words(_ part: ArraySlice<SongLine>) -> [SongLine] { slide.isLeft ? part.filter { !leftovers.contains(SongText.key($0.text)) } : Array(part) }
        (slide.before, slide.after) = (words(lines[..<run.lowerBound]), words(lines[run.upperBound...]))
        return slide
    }
}

// MARK: - An arrangement without what is not sung

nonisolated extension SongRecord {
    /// What the original arrangement says for its song too (`SongFacts`), and
    /// the others where they say nothing else.
    struct Told: Equatable { var notes = "", copyright = "", key = "", capo = 0 }

    /// Chords, names of parts and credits that a file has among the words.
    mutating func takeOutWhatIsNotSung() {
        guard versions.indices.contains(original) else { return }
        let isDeck = Self.isDeck(sourceFile)
        var told = Told(notes: notes, copyright: copyright, key: key)
        for place in [original] + versions.indices.filter({ $0 != original }) {
            let before = versions[place]
            guard versions[place].takeOutWhatIsNotSung(title: title, told: &told, original: place == original ? nil : versions[original], isDeck: isDeck) else { continue }
            if let digest = SongText.digest(before.text) { asWritten.append(digest) }
            (notes, copyright, key) = (told.notes, told.copyright, told.key)
        }
    }

    /// As earlier versions read a PowerPoint file, the numbers of a slide are
    /// among its words.
    static func isDeck(_ sourceFile: String) -> Bool { (sourceFile as NSString).pathExtension.lowercased().hasPrefix("pp") }
}

nonisolated extension SongRecord.Version {
    /// The same for an arrangement of a song, with its notes, copyright and
    /// key: the original has those of its song, and its song has them from it.
    /// `original`: nil for that one itself, which comes first.
    mutating func takeOutWhatIsNotSung(title: String, told: inout SongRecord.Told, original: Self?, isDeck: Bool) -> Bool {
        let fields: [(own: WritableKeyPath<Self, String>, shared: WritableKeyPath<SongRecord.Told, String>)] = [(\.notes, \.notes), (\.copyright, \.copyright), (\.key, \.key)]
        var version = self
        if original == nil { for field in fields where version[keyPath: field.own].isEmpty { version[keyPath: field.own] = told[keyPath: field.shared] } }
        let before = version, isChanged = version.takeOutWhatIsNotSung(title: displayTitle.isEmpty ? title : displayTitle, isDeck: isDeck)
        if original == nil { told.capo = version.capo }
        guard isChanged else { return false }
        self = version
        if original == nil {
            for field in fields where told[keyPath: field.shared] == before[keyPath: field.own] { told[keyPath: field.shared] = version[keyPath: field.own] }
        } else if let original, !overridesMetadata, key != before.key && key != told.key || capo != before.capo && capo != told.capo || copyright != before.copyright && copyright != told.copyright {
            // Another key, capo or owner than the song's is a fact of its own.
            setOwnFacts(as: original)
        }
        return true
    }

    /// Its own facts start as those of the original (`SongFacts.setOwn`).
    private mutating func setOwnFacts(as original: Self) {
        let fields: [WritableKeyPath<Self, String>] = [\.displayTitle, \.author, \.language, \.key, \.tempo, \.timeSignature, \.copyright, \.ccliNumber, \.repeatStyle]
        let others: [WritableKeyPath<Self, String>] = [\.authorWords, \.authorMusic, \.authorTranslation, \.style, \.songbookNumber, \.songbookName, \.notes]
        for field in fields + others where self[keyPath: field].isEmpty { self[keyPath: field] = original[keyPath: field] }
        if capo == 0 { capo = original.capo }
        if themes.isEmpty { themes = original.themes }
        overridesMetadata = true
    }

    /// Whether `takeOutWhatIsNotSung` may find something in a text, by its
    /// lines alone: in a library, the songs worth reading.
    static func maySayMore(_ text: some StringProtocol, isDeck: Bool) -> Bool {
        text.split(separator: "\n").contains { line in
            let line = String(line)
            return ChordSheet.maySay(line) || SongRepeats.maySay(line) || SongRepeats.times(line) != nil || PartNames.maySay(line) || PartNames.counted(SongLine(text: line)) != nil || ChordSheet.maySign(line) || WebCode.maySay(line) || isDeck && line.utf8.count < 6 && line.contains(where: \.isNumber)
        }
    }

    private mutating func addNotes(_ lines: [String]) {
        notes = ([notes] + lines.filter { !notes.contains($0) }).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Takes parts out, and out of the order. The chorus came after each verse:
    /// after one that was none it would follow itself.
    private mutating func remove(_ gone: Set<String>) {
        sections.removeAll { gone.contains($0.key) }
        let verses = Set(sections.filter { $0.type == SongSectionKind.verse.rawValue }.map(\.key))
        var order: [String] = [], rest = arrangement[...]
        while let key = rest.popFirst() {
            guard gone.contains(key) else { order.append(key); continue }
            let behind = rest.prefix { !verses.contains($0) && !gone.contains($0) }
            if !behind.isEmpty, let same = (1...behind.count).last(where: { order.suffix($0).elementsEqual(behind.prefix($0)) }) { rest = rest.dropFirst(same) }
        }
        arrangement = order
    }

    /// The number of a stanza in front of its words: as earlier versions read a
    /// PowerPoint file, each; and elsewhere where at least two parts count on, or
    /// one stanza has the number that is its own. A part with more of them is a
    /// psalm, and they are its verses; "1A." and "1B." are not. One without a
    /// sign may be sung ("12 Ucenici"): the one before or after it is asked for.
    private mutating func takeNumbersOff(isDeck: Bool) -> Bool {
        typealias Number = (part: Int, line: Int, number: Int, half: Int, isSure: Bool, words: SongLine)
        let verse = SongSectionKind.verse.rawValue, others = [SongSectionKind.chorus.rawValue, SongSectionKind.bridge.rawValue]
        var found: [Number] = []
        for part in sections.indices where isDeck || sections[part].type == verse || others.contains(sections[part].type) {
            let lines = sections[part].lines, first = lines.firstIndex { !$0.text.allSatisfy(\.isWhitespace) }
            let own = lines.indices.compactMap { line in PartNames.counted(lines[line]).map { (part: part, line: line, number: $0.number, half: $0.half, isSure: $0.isSure, words: $0.line) as Number } }
            if isDeck { found += own.filter(\.isSure) } else if own.first?.line == first, own.count == 1 || own.allSatisfy({ $0.half > 0 }) { found += own }
        }
        func isOwn(_ one: Number) -> Bool {
            let verses = sections.indices.filter { sections[$0].type == verse }
            return verses.firstIndex(of: one.part) == one.number - 1 && (one.isSure || one.number == 1 && verses.count > 1)
        }
        func isCounting(_ all: [Number]) -> Bool {
            all.count > 1 && zip(all, all.dropFirst()).allSatisfy { ($0.number, $0.half) < ($1.number, $1.half) }
        }
        // One that is sung says nothing about the others.
        if !isDeck { found = found.filter { one in one.isSure || one.number == 1 || found.contains { !$0.isSure && abs($0.number - one.number) == 1 } } }
        if !isDeck, !isCounting(found) {
            let verses = found.filter { sections[$0.part].type == verse }, rest = found.filter { sections[$0.part].type != verse }
            found = (isCounting(verses) || verses.count == 1 && isOwn(verses[0]) ? verses : []) + (isCounting(rest) ? rest : [])
        }
        for one in found { sections[one.part].lines[one.line] = one.words }
        return !found.isEmpty
    }

    /// "/: … :/" around all of a part is how often it is sung, and around some of
    /// its lines it is written one way. In the words, the setting for repeats
    /// said nothing about it.
    private mutating func countRepeats() -> Bool {
        var isChanged = false
        for (place, sung) in SongRepeats.read(sections.map(\.lines), counts: sections.map(\.repeatCount)).enumerated() where sung.times > sections[place].repeatCount || sung.lines != sections[place].lines {
            guard !sections[place].lines.contains(where: { !$0.translations.isEmpty }) else { continue }
            // "(Coro) x2" is a name, and there are no words to count.
            if sung.lines.count == 1, SongHeading(sung.lines[0].text)?.rest.isEmpty == true { continue }
            sections[place].lines = sung.lines
            sections[place].repeatCount = max(sections[place].repeatCount, sung.times)
            isChanged = true
        }
        return isChanged
    }

    /// "|2x|" as a part by itself: the one sung before it once more. As the
    /// part of a chorus, or over the words of one, it is the chorus that is
    /// sung so often, and the words are the next stanza.
    private mutating func repeatMarked() -> Bool {
        guard sections.contains(where: { $0.lines.first { !$0.chords.isEmpty || !$0.text.allSatisfy(\.isWhitespace) }.map { $0.chords.isEmpty && SongRepeats.times($0.text) != nil } ?? false }) else { return false }
        let chorus = SongSectionKind.chorus.rawValue, keys = sections.map(\.key), walk = arrangement.isEmpty ? keys : arrangement
        var marks: [String: Int] = [:], isNamed: Set<String> = [], isChanged = false, top: String?
        for place in sections.indices {
            let key = keys[place], lines = sections[place].lines.indices.filter { !sections[place].lines[$0].chords.isEmpty || !sections[place].lines[$0].text.allSatisfy(\.isWhitespace) }
            let words = lines.map { SongText.key(sections[place].lines[$0].text) }.filter { !$0.isEmpty }, isChorus = sections[place].type == chorus
            guard let first = lines.first, sections[place].lines[first].chords.isEmpty, sections[place].lines[first].translations.isEmpty, let times = SongRepeats.times(sections[place].lines[first].text) else {
                if isChorus, top == nil { top = words.first }
                continue
            }
            isChanged = true
            if isChorus, let top, lines.count == 1 || words.dropFirst().first != top {
                let before = walk.firstIndex(of: key).flatMap { $0 > 0 ? walk[$0 - 1] : nil }
                if lines.count == 1, let before, !isNamed.contains(before), sections.first(where: { $0.key == before })?.type == chorus { marks[key] = times; continue }
                // `PartNames` reads it.
                sections[place].lines[first].text = "Repeat Chorus" + (times > 1 ? " x\(times)" : "")
                isNamed.insert(key)
            } else if lines.count == 1 {
                marks[key] = times
            } else {
                sections[place].lines.remove(at: first)
                if isChorus || place == 0 { sections[place].repeatCount = max(sections[place].repeatCount, times) } else { marks[key] = times }
            }
        }
        guard !marks.isEmpty else { return isChanged }
        let gone = Set(sections.filter { marks[$0.key] != nil && $0.lines.allSatisfy { SongRepeats.times($0.text) != nil || $0.chords.isEmpty && $0.text.allSatisfy(\.isWhitespace) } }.map(\.key))
        guard gone.count < sections.count else { return false }
        var order: [String] = []
        for key in walk {
            if let times = marks[key], let last = order.last, let place = keys.firstIndex(of: last) {
                if walk.count(where: { $0 == last }) == 1 { sections[place].repeatCount = max(sections[place].repeatCount, times) } else {
                    // It may have its own in or under its words, which are read later.
                    let own = max(SongRepeats.read(sections.map { $0.lines.filter { !$0.chords.isEmpty || !$0.text.allSatisfy(\.isWhitespace) } }, counts: sections.map(\.repeatCount))[place].times, 1)
                    order += Array(repeating: last, count: (times + own - 1) / own - 1)
                }
            }
            if !gone.contains(key) { order.append(key) }
        }
        sections.removeAll { gone.contains($0.key) }
        arrangement = order == sections.map(\.key) ? [] : order
        return true
    }

    /// Chords over their words, each part by itself, and remarks in the notes.
    /// `title` is the song's; `isDeck`: an earlier version read it from
    /// PowerPoint. True when something was there.
    mutating func takeOutWhatIsNotSung(title: String, isDeck: Bool) -> Bool {
        var isChanged = false
        // Some files have two parts of one key. Parts are taken out by it.
        let written = self.sections
        var keys: Set<String> = []
        for place in self.sections.indices {
            let key = self.sections[place].key
            guard !keys.insert(key).inserted else { continue }
            let free = (2...).lazy.map { "\(key)-\($0)" }.first { name in !keys.contains(name) && !written.contains { $0.key == name } }
            if let free { self.sections[place].key = free; keys.insert(free) }
        }
        func isLeft(_ section: SongRecord.Section) -> Bool { section.lines.contains { !$0.chords.isEmpty || !$0.text.allSatisfy(\.isWhitespace) } }
        func sections(_ outline: SongOutline) -> [SongRecord.Section] {
            outline.sections.map { SongRecord.Section(key: $0.sectionKey, type: $0.type, label: $0.label, repeatCount: $0.repeatCount, lines: $0.lines) }
        }
        if isDeck, let outline = PartNames.ofDeck(self.sections, order: arrangement, title: title) {
            (self.sections, arrangement, isChanged) = (sections(outline), outline.arrangement, true)
        }
        /// Parts that have no line any more are gone from the order too.
        func keep(_ lines: [[SongLine]]) {
            isChanged = true
            let hadWords = Set(self.sections.filter(isLeft).map(\.key))
            for place in self.sections.indices { self.sections[place].lines = lines[place] }
            let gone = Set(self.sections.filter { hadWords.contains($0.key) && !isLeft($0) }.map(\.key))
            if !gone.isEmpty, gone.count < self.sections.count { remove(gone) }
        }
        if let lines = WebCode.takenOut(of: self.sections.map(\.lines), beforeNames: true) { keep(lines) }
        // The title and who wrote it, in a part by themselves.
        if self.sections.count > 1, let about = ChordSheet.head(self.sections[0].lines, title: title) {
            remove([self.sections[0].key])
            addNotes(about)
            isChanged = true
        }
        if let named = SheetLetters.withNames(self.sections) { (self.sections, isChanged) = (named, true) }
        if let (lines, about) = SheetLetters.withoutInformation(self.sections.map(\.lines)) {
            keep(lines)
            take(ChordSheet(about: about))
        }
        let orders = self.sections.flatMap { $0.lines.filter { SheetLetters.order($0.text) != nil } }.map(\.text)
        if !orders.isEmpty { keep(self.sections.map { $0.lines.filter { SheetLetters.order($0.text) == nil } }) }
        let sheet = ChordSheet(self.sections.map(\.lines), title: title)
        // A song that is tablature and nothing else stays as it is.
        if sheet.isChanged, sheet.sections.contains(where: { $0.contains { !$0.chords.isEmpty || !$0.text.allSatisfy(\.isWhitespace) } }) {
            keep(sheet.sections)
            take(sheet)
        }
        if repeatMarked() { isChanged = true }
        if let (outline, preface) = PartNames.read(self.sections, order: arrangement, title: title, isDeck: isDeck) {
            (self.sections, arrangement, isChanged) = (sections(outline), outline.arrangement, true)
            addNotes(preface.filter { SongText.letters($0) != SongText.letters(title) && !$0.allSatisfy(\.isWhitespace) })
        }
        if let lines = WebCode.takenOut(of: self.sections.map(\.lines)) { keep(lines) }
        // "(repeat)" under the words of a part.
        for place in self.sections.indices {
            let lines = self.sections[place].lines
            guard let last = lines.lastIndex(where: { !$0.chords.isEmpty || !$0.text.allSatisfy(\.isWhitespace) }), last > 0, lines[last].chords.isEmpty, lines[last].translations.isEmpty,
                  let times = SongRepeats.times(lines[last].text) else { continue }
            self.sections[place].lines.removeSubrange(last...)
            self.sections[place].repeatCount = max(self.sections[place].repeatCount, times)
            isChanged = true
        }
        if takeNumbersOff(isDeck: isDeck) { isChanged = true }
        if countRepeats() {
            isChanged = true
            // "/: 1. Text", "/: Cor: Text": a number or a name stands first only
            // once the mark is gone.
            if self.sections.contains(where: { $0.lines.contains { PartNames.maySay($0.text) || PartNames.counted($0) != nil } }) { _ = takeOutWhatIsNotSung(title: title, isDeck: isDeck) }
        }
        if let line = orders.first {
            if let keys = SheetLetters.order(line).flatMap({ SheetLetters.keys($0, in: self.sections) }) {
                arrangement = keys == self.sections.map(\.key) ? [] : keys
            } else { addNotes([line.trimmingCharacters(in: .whitespaces)]) }
        }
        if !isChanged { self.sections = written }
        return isChanged
    }

    /// What the song says already stays, and the sheet's goes to the notes.
    private mutating func take(_ sheet: ChordSheet) {
        var remarks = sheet.remarks
        func add(_ line: String) { if !line.isEmpty, !remarks.contains(line) { remarks.append(line) } }
        if capo == 0 { capo = sheet.capo } else if sheet.capo != 0, sheet.capo != capo { add(sheet.capoLine) }
        if key.isEmpty { key = sheet.key } else if !sheet.key.isEmpty, sheet.key != key { add(sheet.keyLine) }
        // Both are the same, but for a space or a dot; or the song's was cut at
        // 160 letters, also within an "&#x27;", and the sheet has all of it.
        let own = SongText.letters(copyright.replacing(#/&#?\w*$/#, with: "")), whole = SongText.letters(sheet.copyrightLine)
        if copyright.isEmpty { copyright = sheet.copyright } else if own.count > 40, whole.count > own.count, whole.hasPrefix(own) { copyright = sheet.copyrightLine }
        if !SongText.letters(copyright).contains(SongText.letters(sheet.copyright)) { add(sheet.copyright) }
        addNotes(remarks)
    }
}
