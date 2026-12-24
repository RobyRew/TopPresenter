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

    private static let words: [String: SongSectionKind] = {
        let table: [(SongSectionKind, String)] = [
            (.verse, "v verse vers verset verso versul strofa strophe estrofa couplet cobla stanza strophe versszak zwrotka sloka куплет строфа вірш"),
            (.chorus, "c r ref refren refrenul refrain refrao refran chorus cor corul coro estribillo tornada refrén kar припев приспів хор"),
            (.bridge, "b bridge pod punte puntea puente pont ponte brucke most hid мост бридж міст"),
            (.prechorus, "p prechorus prerefren prerefrain prestribillo preestribillo precoro prerefrao предприпев"),
            (.intro, "i intro introducere introduccion introduction introducao einleitung vorspiel вступление вступ"),
            (.ending, "e ending end outro final finale coda schluss incheiere concluzie конец концовка окончание кінцівка"),
            (.tag, "t tag"),
            (.interlude, "interlude interludiu interludio interludium instrumental zwischenspiel проигрыш"),
        ]
        var out: [String: SongSectionKind] = [:]
        for (kind, list) in table { for word in list.split(separator: " ") { out[folded(String(word))] = kind } }
        return out
    }()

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
        if ["pre", "pred"].contains(Self.folded(String(word))), let gap = text.first, " -".contains(gap) {
            let second = text.dropFirst().prefix(while: \.isLetter)
            text = text.dropFirst(1 + second.count)
            word = Substring("pre" + second)
        }
        let key = Self.folded(String(word))
        if key == "prechorus" || key == "prerefren" { kind = .prechorus } else { kind = Self.words[key] }
        if kind == nil, key.hasPrefix("pre"), let base = Self.words[String(key.dropFirst(3))], base == .chorus { kind = .prechorus }
        guard kind != nil else { return nil }

        skipSpaces()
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
            if let next = text.first, ".:".contains(next) { mark = next; text = text.dropFirst(); skipSpaces() }
        }
        takeMark()
        if let (count, after) = Self.repeatMarker(text) { repeats = count; text = after; skipSpaces(); takeMark() }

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
        } else if text.lowercased().hasPrefix("bis"), text.dropFirst(3).first?.isLetter != true {
            count = 2
            text = text.dropFirst(3)
        }
        guard let count, (2...20).contains(count) else { return nil }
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

    init() {}

    /// A song from pieces in the order they are sung. A piece that comes back
    /// is one section sung again, and the chorus when the file does not say
    /// otherwise; a heading with nothing under it („Refren") asks for the
    /// section it names once more.
    init(_ units: [Unit]) {
        var shown: [String: Int] = [:]
        for unit in units where !unit.words.isEmpty { shown[unit.words, default: 0] += 1 }
        var known: [String: String] = [:]
        for unit in units {
            let words = unit.words
            guard !words.isEmpty else {
                if let kind = unit.kind { replay(kind, number: unit.number) }
                continue
            }
            if let key = known[words] { sung.append(key); continue }
            var unit = unit
            // The number it carried was its place among the verses.
            if unit.kind == nil, shown[words, default: 0] > 1 { unit.kind = .chorus; unit.number = nil }
            known[words] = add(unit)
        }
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
        sung.append(free)
        return free
    }

    /// The section of this kind that is sung again: the one with the number, or
    /// the last one so far.
    mutating func replay(_ kind: SongSectionKind, number: Int? = nil) {
        if let key = key(of: kind, number: number) { sung.append(key) }
    }

    func key(of kind: SongSectionKind, number: Int?) -> String? {
        let same = sections.map(\.sectionKey).filter { numbers[$0]?.kind == kind }
        return number.flatMap { wanted in same.first { numbers[$0]?.number == wanted } } ?? (number == nil ? same.last : nil)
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
