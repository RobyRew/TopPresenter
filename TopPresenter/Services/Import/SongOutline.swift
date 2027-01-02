//
//  SongOutline.swift
//  TopPresenter
//
//  What every song format has to say sooner or later: this is verse 2, this is
//  the chorus, now the chorus again. One place that reads a heading, names the
//  sections and keeps the order they are sung in.
//
//  Each importer used to have its own copy, and they disagreed: „Refren x2" was
//  a heading in a text file and a lyric in a presentation, "v1a" was v1 in one
//  format and v1a in another, and two sections could end up with one key, so
//  one was sung twice and the other never.
//

import Foundation

// MARK: - Headings

/// "[Chorus 2]", "Refren x2", "Strofa 3.", "2. Text", "R: Text".
nonisolated struct SongHeading: Equatable, Sendable {
    /// nil when the line only gives a number.
    var kind: SongSectionKind?
    var number: Int?
    /// The letter of a verse in parts: "a" in "1a".
    var part = ""
    var repeats = 1
    /// What follows the heading on the same line.
    var rest = ""
    /// "Repeat Chorus", "Repiten coro": one that was sung already.
    var isAgain = false
    /// "Half-Chorus": not the one that "Chorus" alone means.
    var isVariant = false
    /// "Refren x2" and no colon: with other words under it, it asks for the
    /// chorus. "Refren x2:" stands over its own.
    var isCounted = false

    private static let again: Set<String> = ["repeat", "reepat", "repeta", "repetam", "repite", "repiten", "repitir", "repetir", "repetin", "repitan"]
    private static let variants: Set<String> = ["last", "final", "ultimul", "half", "mitad", "meio", "medio", "alt", "down", "post", "double", "spontaneous", "modified", "build", "acorde"]

    private static let words: [String: SongSectionKind] = {
        let table: [(SongSectionKind, String)] = [
            (.verse, "v verse vers verset verso versul strofa strophe estrofa couplet estrofe cobla stanza strophe cuplet str srofa strofe versszak zwrotka sloka куплет строфа вірш"),
            (.chorus, "c r ref refr refre refren reffren efren refrenul refrain refrao refran chorus chrous chourus chours corus cor corul coro estribillo estribilho tornada refrén kar припев приспів хор"),
            (.bridge, "b bridge brdige pasaj pod punte puntea puente pont ponte brucke most hid мост бридж міст"),
            (.prechorus, "p prechorus prerefren prerefrain prestribillo preestribillo precoro prerefrao предприпев"),
            (.intro, "i intro introducere introduccion introduction introducao einleitung vorspiel вступление вступ"),
            (.ending, "e ending end outro final finale coda codda schluss incheiere concluzie конец концовка окончание кінцівка"),
            (.tag, "t tag"),
            (.interlude, "interlude interludiu interludio interludium instrumental intrumental turnaround giro canal channel zwischenspiel проигрыш"),
        ]
        var out: [String: SongSectionKind] = [:]
        for (kind, list) in table { for word in list.split(separator: " ") { out[folded(String(word))] = kind } }
        return out
    }()

    /// By its first word and without reading it, whether a line may be one: of
    /// a library, every line is asked.
    static func mayBegin(_ text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            var word: UInt64 = 0, count = 0
            for byte in bytes {
                let small = byte | 0x20
                if (0x61...0x7A).contains(small) {
                    count += 1
                    if count <= 8 { word = word << 8 | UInt64(small) }
                } else if byte >= 0x80 {
                    // "» Refren", "– Strofa": other signs, not letters yet.
                    if count == 0, [0xC2, 0xA0, 0xBB, 0xE2, 0x80, 0x93, 0x94].contains(byte) { continue }
                    return true
                } else if count > 0 { break }
            }
            return beginnings.contains(word) || count > 3 && count <= 8 && word & 0xFF == 0x78 && beginnings.contains(word >> 8)
        }
    }
    /// Of the names, and of what may stand before one, the first eight letters.
    private static let beginnings: Set<UInt64> = Set((Array(words.keys) + Array(again) + Array(variants) + ["pre", "pred"]).map { $0.utf8.prefix(8).reduce(0) { $0 << 8 | UInt64($1) } })

    private static func folded(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    /// nil for a line of lyrics. A label is a label WORD, whole, and what may
    /// follow it: matching by its first letters took „Preamărit să fie Domnul"
    /// for a pre-chorus. Read character by character; the pattern this replaces
    /// did not finish on „Refren" followed by a hundred spaces.
    init?(_ line: String) {
        var text = Substring(line.trimmingCharacters(in: .whitespaces))
        var bracketed = false
        if let first = text.first, let last = text.last, text.count > 2,
           (first == "[" && last == "]") || (first == "(" && last == ")") {
            text = text.dropFirst().dropLast()
            bracketed = true
        }
        func skipSpaces() { text = text.drop { $0 == " " || $0 == "\t" || $0 == "\u{A0}" } }
        skipSpaces()

        // "-CHORUS-", "* Refren *", "» REFREN ↻": drawn around a heading. With
        // words behind it, it is a lyric in a list.
        if let first = text.first, "-–—*=~_#»►▶•".contains(first) {
            let drawing = CharacterSet(charactersIn: "-–—*=~_#»►▶•«↻⟳").union(.whitespaces)
            guard let head = SongHeading(text.trimmingCharacters(in: drawing)), head.kind != nil, head.rest.isEmpty else { return nil }
            self = head
            return
        }

        // "2. Text", "2)", "2"
        let lead = text.prefix(while: \.isNumber)
        if !lead.isEmpty {
            guard lead.count <= 3, let value = Int(lead) else { return nil }
            var after = text.dropFirst(lead.count).drop { $0 == " " }
            if after.isEmpty { number = value; return }
            guard let mark = after.first, mark == "." || mark == ")" else { return nil }
            after = after.dropFirst()
            // "10.000 de motive" is a lyric.
            if let next = after.first, next.isNumber { return nil }
            number = value
            rest = after.trimmingCharacters(in: .whitespaces)
            return
        }

        var word = text.prefix(while: \.isLetter)
        guard !word.isEmpty, word.count <= 16 else { return nil }
        text = text.dropFirst(word.count)
        /// The word behind a space or a hyphen: "Pre - Chorus".
        func second() -> (word: Substring, after: Substring)? {
            let gap = text.prefix { " -.".contains($0) }, next = text.dropFirst(gap.count).prefix(while: \.isLetter)
            return (1...4).contains(gap.count) && next.count > 2 ? (next, text.dropFirst(gap.count + next.count)) : nil
        }
        func joinPre() {
            guard ["pre", "pred"].contains(Self.folded(String(word))), let (next, after) = second() else { return }
            (word, text) = (Substring("pre" + next), after)
        }
        func meaning(_ key: String) -> SongSectionKind? {
            if let known = Self.words[key] { return known }
            return key.hasPrefix("pre") && Self.words[String(key.dropFirst(3))] == .chorus ? .prechorus : nil
        }
        joinPre()
        var key = Self.folded(String(word))
        // "Refx2".
        if key.count > 3, key.hasSuffix("x"), text.first?.isNumber == true, Self.words[String(key.dropLast())] != nil { text = Substring(word.suffix(1) + text); key.removeLast() }
        // "Repeat chorus", "Last Chorus", "Down Half-Chorus".
        var before: Set<String> = []
        while Self.again.contains(key) || Self.variants.contains(key), before.count < 3, let (next, after) = second() {
            before.insert(key)
            (word, text) = (next, after)
            joinPre()
            key = Self.folded(String(word))
        }
        kind = meaning(key)
        guard kind != nil else { return nil }
        isAgain = !before.isDisjoint(with: Self.again)
        isVariant = !before.isDisjoint(with: Self.variants.subtracting(["last", "final", "ultimul", "double"]))
        if before.contains("post"), kind == .chorus { kind = .tag }

        skipSpaces()
        // "Strofa #2".
        if text.first == "#", text.dropFirst().first?.isNumber == true { text = text.dropFirst() }
        let digits = text.prefix(while: \.isNumber)
        if (1...3).contains(digits.count) {
            let after = text.dropFirst(digits.count)
            if after.first == "x" || after.first == "X" || after.first == "×" {
                // "Refren 2x": how often, not which.
            } else {
                number = Int(digits)
                text = after
                if let letter = text.first, letter.isLetter, letter.isASCII, text.dropFirst().first?.isLetter != true {
                    part = letter.lowercased()
                    text = text.dropFirst()
                }
            }
        }
        skipSpaces()
        var mark: Character?
        func takeMark() {
            guard let next = text.first, ".:".contains(next) else { return }
            mark = next
            text = text.dropFirst()
            // "Refr.: …", but "Refren: ...slavă" has its dots.
            if let other = text.first, other != next, ".:".contains(other), text.dropFirst().first != other { mark = ":"; text = text.dropFirst() }
            skipSpaces()
        }
        takeMark()
        if let (count, after) = Self.repeatMarker(text) { repeats = count; text = after; skipSpaces(); isCounted = mark != ":"; takeMark(); isCounted = isCounted && mark != ":" }
        if before.contains("double") { repeats = max(repeats, 2) }

        if !text.isEmpty {
            guard mark != nil else { return nil }
            // "C. S. Lewis" is a name; "R. Aleluia" a response.
            if word.count == 1, mark == ".", key != "r", number == nil { return nil }
            rest = text.trimmingCharacters(in: .whitespaces)
        } else if word.count == 1, word != "R", !bracketed, number == nil, mark == nil {
            return nil                              // „E" is a word; „R" is how songbooks mark the chorus
        }
    }

    /// "x2", "2x", "×2", "(bis)", "bis" at the start of `text`.
    private static func repeatMarker(_ text: Substring) -> (Int, Substring)? {
        var text = text
        let wrapped = text.first == "("
        if wrapped { text = text.dropFirst().drop { $0 == " " } }
        var count: Int?
        if let first = text.first, "xX×".contains(first) {
            let after = text.dropFirst().drop { $0 == " " }
            let digits = after.prefix(while: \.isNumber)
            count = Int(digits)
            text = after.dropFirst(digits.count)
        } else if let digits = Optional(text.prefix(while: \.isNumber)), !digits.isEmpty {
            let after = text.dropFirst(digits.count).drop { $0 == " " }
            if let next = after.first, "xX×".contains(next) { count = Int(digits); text = after.dropFirst() }
        } else if let word = ["bis", "twice"].first(where: { text.lowercased().hasPrefix($0) && text.dropFirst($0.count).first?.isLetter != true }) {
            count = 2
            text = text.dropFirst(word.count)
        }
        guard let count, (1...20).contains(count) else { return nil }
        if wrapped {
            text = text.drop { $0 == " " }
            guard text.first == ")" else { return nil }
            text = text.dropFirst()
        } else if let next = text.first, next.isLetter || next.isNumber { return nil }
        return (count, text)
    }
}

// MARK: - Sections and their order

nonisolated struct SongOutline {
    /// One piece of lyrics as the file has it.
    struct Unit {
        /// nil: the file does not say.
        var kind: SongSectionKind?
        var number: Int?
        var part = ""
        var label = ""
        var repeats = 1
        /// "Verse 1 x2": this stanza, and not those that stand under it.
        var isRepeatedAlone = false
        /// "Chorus" alone does not ask for it (`SongHeading.isVariant`).
        var isVariant = false
        /// "Repeat Chorus", and what stands under that line.
        var isAgain = false
        var lines: [SongLine]

        /// The words alone: line breaks and punctuation differ between two
        /// copies of the same chorus.
        var words: String { SongText.key(lines.map(\.text).joined(separator: " ")) }
    }

    private(set) var sections: [SongImportSection] = []
    /// Section keys as they are sung.
    private(set) var sung: [String] = []
    private var counters: [SongSectionKind: Int] = [:]
    private var numbers: [String: (kind: SongSectionKind, number: Int?)] = [:]
    private var variants: Set<String> = []

    init() {}

    /// A song from pieces in the order they are sung. A piece that comes back
    /// is one section sung again, and the chorus when the file does not say
    /// otherwise; a heading with nothing under it („Refren") asks for the
    /// section it names once more. `keepsPlayed`: a piece with chords and no
    /// word is one too.
    init(_ units: [Unit], keepsPlayed: Bool = false) {
        var shown: [String: Int] = [:]
        /// What is the chorus in one place is it in all: "Intro" was written
        /// over the first one.
        var choruses: [String: Int?] = [:]
        for unit in units where !unit.words.isEmpty {
            shown[unit.words, default: 0] += 1
            if unit.kind == .chorus, choruses[unit.words] == nil { choruses[unit.words] = .some(unit.number) }
        }
        var known: [String: [String]] = [:]
        for unit in units {
            var unit = unit
            let words = unit.words
            guard !words.isEmpty else {
                if keepsPlayed, !unit.lines.isEmpty {
                    // The same bars in the same role are one part.
                    let bars = "\n\(unit.kind?.rawValue ?? "")\n" + unit.lines.map { $0.text + $0.chords.map(\.sym).joined(separator: " ") }.joined(separator: "\n")
                    if let key = known[bars]?.first { again(key, unit.repeats) } else { known[bars] = [add(unit)] }
                    continue
                }
                if let kind = unit.kind, let key = key(of: kind, number: unit.number) { again(key, unit.repeats) }
                continue
            }
            // Words under "Repeat Chorus" that are others: the chorus again, and
            // then these.
            if unit.isAgain, let kind = unit.kind, kind != .verse, let key = key(of: kind, number: unit.number), known[words]?.contains(key) != true {
                again(key, unit.repeats)
                (unit.kind, unit.number, unit.label, unit.repeats) = (nil, nil, "", 1)
            }
            // A step higher at the end, the chords are others.
            if let key = known[words]?.first(where: { key in sections.first { $0.sectionKey == key }.map { !Self.isMoved($0.lines, unit.lines) } ?? true }) {
                again(key, unit.repeats)
                continue
            }
            if let number = choruses[words], [.intro, .verse, .ending, .tag].contains(unit.kind) { (unit.kind, unit.number, unit.label) = (.chorus, number, "") }
            // The number it carried was its place among the verses.
            if unit.kind == nil, shown[words, default: 0] > 1 { unit.kind = .chorus; unit.number = nil }
            known[words, default: []].append(add(unit))
        }
    }

    /// Once more, or as often as the file asks for it here.
    private mutating func again(_ key: String, _ repeats: Int) {
        // Its marks may still be in its words. "x3" of one that is sung twice
        // each time is twice: once would be one too few.
        guard repeats > 1, let place = sections.firstIndex(where: { $0.sectionKey == key }) else { return sung.append(key) }
        let own = max(SongRepeats.read(sections.map(\.lines), counts: sections.map(\.repeatCount))[place].times, 1)
        sung += Array(repeating: key, count: (repeats + own - 1) / own)
    }

    /// The same chords in another key, by the lines that have as many in both.
    private static func isMoved(_ lines: [SongLine], _ others: [SongLine]) -> Bool {
        func roots(_ lines: [SongLine]) -> [[Int]] { lines.map { $0.chords.compactMap { root($0.sym) } }.filter { !$0.isEmpty } }
        let steps = zip(roots(lines), roots(others)).compactMap { one, other -> Int? in
            guard one.count == other.count else { return nil }
            let steps = Set(zip(one, other).map { ($1 - $0 + 12) % 12 })
            return steps.count == 1 ? steps.first : 0
        }
        return steps.count > 1 && steps[0] != 0 && Set(steps).count == 1
    }

    private static func root(_ symbol: String) -> Int? {
        guard let letter = symbol.first, let place = Array("C D EF G A B").firstIndex(of: letter) else { return symbol.first == "H" ? 11 : nil }
        let sign = symbol.dropFirst().first
        return place + (sign == "#" || sign == "♯" ? 1 : sign == "b" || sign == "♭" ? -1 : 0)
    }

    /// Adds a section, sung once here. Returns its key: unique, whatever the
    /// file calls it.
    @discardableResult
    mutating func add(_ unit: Unit, key wanted: String? = nil) -> String {
        let kind = unit.kind ?? .verse
        let count = (counters[kind] ?? 0) + 1
        counters[kind] = max(count, unit.number ?? 0)
        let number = unit.number ?? count
        // The first chorus is "c", its second "c2"; verses always say which.
        let short = "\(number == 1 && unit.part.isEmpty ? "" : "\(number)")\(unit.part)"
        let full = "\(number)\(unit.part)"
        let (key, name): (String, String) = switch kind {
        case .verse: ("v" + full, "Verse " + full)
        case .chorus: ("c" + short, "Chorus " + short)
        case .bridge: ("b" + full, "Bridge " + short)
        case .prechorus: ("p" + full, "Pre-Chorus " + short)
        case .intro: ("i" + short, "Intro " + short)
        case .ending: ("e" + short, "Ending " + short)
        case .tag: ("t" + full, "Tag " + short)
        case .interlude: ("int" + full, "Interlude " + short)
        case .other: ("s\(count)", unit.label)
        }
        let free = Self.free(wanted ?? key, taken: sections.map(\.sectionKey))
        sections.append(SongImportSection(sectionKey: free, type: kind.rawValue,
                                          label: unit.label.isEmpty ? name.trimmingCharacters(in: .whitespaces) : unit.label,
                                          order: sections.count, repeatCount: max(1, unit.repeats), lines: unit.lines))
        numbers[free] = (kind, unit.number ?? count)
        if unit.isVariant { variants.insert(free) }
        sung.append(free)
        return free
    }

    /// The section of this kind that is sung again: the one with the number, or
    /// the one sung last.
    mutating func replay(_ kind: SongSectionKind, number: Int? = nil) {
        if let key = key(of: kind, number: number) { sung.append(key) }
    }

    func key(of kind: SongSectionKind, number: Int?) -> String? {
        let same = sections.map(\.sectionKey).filter { numbers[$0]?.kind == kind }
        if let number { return same.first { numbers[$0]?.number == number } }
        return sung.last { numbers[$0]?.kind == kind && !variants.contains($0) } ?? same.last
    }

    /// A song sheet writes its chorus once, after the first verse or above it,
    /// and means after every verse. Where a section comes back, the file gives
    /// the order itself.
    mutating func returnToChorus() {
        let keys = sections.map(\.sectionKey), kinds = keys.map { numbers[$0]?.kind }
        guard sung == keys, let chorus = kinds.firstIndex(of: .chorus), chorus == kinds.lastIndex(of: .chorus),
              let last = kinds.lastIndex(of: .verse), last > chorus,
              kinds[..<chorus].allSatisfy({ $0 == .verse }), Set(keys[..<chorus].map { numbers[$0]?.number }).count <= 1,
              kinds[(chorus + 1)...last].allSatisfy({ $0 == .verse }) else { return }
        var order = chorus == 0 ? [keys[0]] : []
        for place in keys.indices.prefix(last + 1) where place != chorus {
            order.append(keys[place])
            // "2a" and "2b" are one verse.
            let next = keys.indices.contains(place + 1) && place + 1 != chorus ? numbers[keys[place + 1]] : nil
            if next?.kind != .verse || next?.number != numbers[keys[place]]?.number { order.append(keys[chorus]) }
        }
        sung = order + keys[(last + 1)...]
    }

    /// Empty when the sections are simply sung from the first to the last.
    var arrangement: [String] { sung == sections.map(\.sectionKey) ? [] : sung }

    var verses: [SongImportVerse] {
        sections.map {
            SongImportVerse(label: $0.label, verseType: $0.type, text: $0.lines.map(\.text).joined(separator: "\n"), order: $0.order)
        }
    }

    var text: String { sections.flatMap(\.lines).map(\.text).joined(separator: "\n") }

    static func free(_ wanted: String, taken: [String]) -> String {
        guard taken.contains(wanted) else { return wanted }
        return (2...).lazy.map { "\(wanted)-\($0)" }.first { !taken.contains($0) } ?? wanted
    }
}
