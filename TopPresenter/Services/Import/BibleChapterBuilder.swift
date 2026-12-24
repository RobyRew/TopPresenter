//
//  BibleChapterBuilder.swift
//  TopPresenter
//
//  Puts a chapter together from what a Bible file says in reading order: a
//  heading, a verse number, words, a note, more words. Every format goes
//  through here, so the rules that are the same in all of them (white space,
//  a verse in parts, which verse a heading stands before) are written once.
//
//  A verse's text IS its runs joined together. The two used to be collected
//  side by side by separate code, and differed wherever markup met a space.
//

import Foundation

/// What the file says about some words, beside the words.
nonisolated struct VerseStyle: Equatable, Sendable {
    /// "plain" | "woc" | "add" | "divineName" | "quote", as in `VerseRun.kind`.
    var kind = "plain"
    var strong: String?
    var morph: String?
    var gloss: String?

    static let plain = VerseStyle()
    var isPlain: Bool { self == .plain }

    /// The style of words inside several marks at once. The words of Christ
    /// win: they are what the app colours, and a supplied word or the name of
    /// God in the middle of them is still His.
    static func kind(of open: [String]) -> String { open.contains("woc") ? "woc" : open.last ?? "plain" }
}

/// Text in runs, with every stretch of white space made one space.
nonisolated struct VerseTextBuilder {
    private(set) var runs: [VerseRun] = []
    private var styles: [VerseStyle] = []
    private var endsWithSpace = true            // nothing yet: no leading space

    var isEmpty: Bool { runs.isEmpty }
    var text: String {
        let joined = runs.map(\.text).joined()
        return joined.hasSuffix(" ") ? String(joined.dropLast()) : joined
    }
    /// nil when the verse is plain text.
    var styledRuns: [VerseRun]? {
        guard styles.contains(where: { !$0.isPlain }) else { return nil }
        var out = runs
        if out[out.count - 1].text.hasSuffix(" ") { out[out.count - 1].text.removeLast() }
        return out.filter { !$0.text.isEmpty }
    }

    mutating func append(_ text: some StringProtocol, style: VerseStyle = .plain) {
        var piece = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                if !endsWithSpace { piece.append(" "); endsWithSpace = true }
            } else {
                piece.append(scalar)
                endsWithSpace = false
            }
        }
        guard !piece.isEmpty else { return }
        // A space on its own belongs to the words before it: no style of its own.
        let onlySpace = piece.count == 1 && piece.first == " "
        if let last = runs.indices.last, onlySpace || (styles[last] == style && style.strong == nil) {
            runs[last].text += String(piece)
        } else {
            runs.append(VerseRun(text: String(piece), kind: style.kind, strong: style.strong, morph: style.morph, gloss: style.gloss))
            styles.append(style)
        }
    }

    /// Where the file breaks a line or a paragraph, the words on both sides are
    /// two words.
    mutating func space() { append(" ") }

    /// The number belongs to the word before it.
    mutating func annotateLastWord(strong: String? = nil, morph: String? = nil) {
        guard let last = runs.indices.last else { return }
        if styles[last].strong == nil, strong != nil {
            var text = runs[last].text
            let trailing = text.hasSuffix(" ")
            if trailing { text.removeLast() }
            if let gap = text.lastIndex(of: " ") {
                let word = String(text[text.index(after: gap)...]) + (trailing ? " " : "")
                runs[last].text = String(text[...gap])
                var style = styles[last]
                style.strong = strong
                runs.append(VerseRun(text: word, kind: style.kind, strong: strong))
                styles.append(style)
            } else {
                runs[last].strong = strong
                styles[last].strong = strong
            }
        } else if let strong, let have = styles[last].strong, !have.split(separator: " ").contains(Substring(strong)) {
            // One word of the translation for two of the original.
            runs[last].strong = have + " " + strong
            styles[last].strong = have + " " + strong
        }
        let index = runs.count - 1
        if let morph {
            let all = [styles[index].morph, morph].compactMap(\.self).joined(separator: " ")
            runs[index].morph = all
            styles[index].morph = all
        }
    }
}

nonisolated struct BibleChapterBuilder {
    private struct Verse {
        var number: Int
        var end: Int?
        var text = VerseTextBuilder()
        var footnotes: [BibleFootnote] = []
        var references: [BibleCrossRef] = []
        var poetryIndent: Int?
        var isEmpty: Bool { text.isEmpty }
    }

    private(set) var number = 0
    private var verses: [Verse] = []
    private var headings: [BibleHeading] = []
    /// Headings that wait for the verse they stand before.
    private var waiting: [(text: String, level: Int)] = []
    private var waitingFootnotes: [BibleFootnote] = []
    private var waitingReferences: [BibleCrossRef] = []
    private var waitingIndent: Int?
    private(set) var isInVerse = false

    init(number: Int = 0) { self.number = number }

    var currentVerse: Int? { isInVerse ? verses.last?.number : nil }

    /// A number that comes twice in a row ("2a", "2b") is one verse.
    mutating func startVerse(_ number: Int, through end: Int? = nil) {
        isInVerse = true
        if let last = verses.last, last.number == number {
            verses[verses.count - 1].text.space()
            if let end, end > number { verses[verses.count - 1].end = max(end, last.end ?? 0) }
        } else {
            verses.append(Verse(number: number, end: end.flatMap { $0 > number ? $0 : nil }, poetryIndent: waitingIndent))
        }
        headings += waiting.map { BibleHeading(beforeVerse: number, level: $0.level, text: $0.text) }
        verses[verses.count - 1].footnotes += waitingFootnotes
        verses[verses.count - 1].references += waitingReferences
        waiting = []
        waitingFootnotes = []
        waitingReferences = []
        waitingIndent = nil
    }

    mutating func endVerse() { isInVerse = false }

    mutating func append(_ text: some StringProtocol, style: VerseStyle = .plain) {
        guard isInVerse else { return }
        verses[verses.count - 1].text.append(text, style: style)
    }

    /// Words read on their own, with their styles.
    mutating func append(_ words: VerseTextBuilder) {
        for run in words.runs { append(run.text, style: VerseStyle(kind: run.kind, strong: run.strong, morph: run.morph, gloss: run.gloss)) }
    }

    mutating func space() { if isInVerse { verses[verses.count - 1].text.space() } }

    mutating func annotateLastWord(strong: String? = nil, morph: String? = nil) {
        guard isInVerse else { return }
        verses[verses.count - 1].text.annotateLastWord(strong: strong, morph: morph)
    }

    /// How far the lines of this verse, or of the next one, are set in.
    mutating func poetry(indent: Int?) {
        if isInVerse, verses[verses.count - 1].isEmpty { verses[verses.count - 1].poetryIndent = indent }
        waitingIndent = indent
    }

    /// Stands before the verse being started when that has no words yet, and
    /// before the next one otherwise.
    mutating func heading(_ text: String, level: Int = 1) {
        let text = Self.tidy(text)
        guard !text.isEmpty else { return }
        if isInVerse, let verse = verses.last, verse.isEmpty {
            headings.append(BibleHeading(beforeVerse: verse.number, level: level, text: text))
        } else {
            waiting.append((text, level))
        }
    }

    /// The headings no verse has followed yet: at the end of a chapter they
    /// are those of the next one.
    mutating func takeWaitingHeadings() -> [(text: String, level: Int)] {
        defer { waiting = [] }
        return waiting
    }

    /// `onHeading`: the note hangs on a heading, and goes with the verse the
    /// heading stands before.
    mutating func footnote(_ text: String, marker: String = "", onHeading: Bool = false) {
        let text = Self.tidy(text)
        guard !text.isEmpty else { return }
        let note = BibleFootnote(marker: marker, text: text)
        if onHeading || !isInVerse { waitingFootnotes.append(note) } else { verses[verses.count - 1].footnotes.append(note) }
    }

    mutating func reference(_ targets: [String], label: String? = nil, onHeading: Bool = false) {
        let targets = targets.map(Self.tidy).filter { !$0.isEmpty }
        guard !targets.isEmpty else { return }
        let reference = BibleCrossRef(label: label, targets: targets)
        if onHeading || !isInVerse { waitingReferences.append(reference) } else { verses[verses.count - 1].references.append(reference) }
    }

    /// nil when the chapter has no words.
    func chapter() -> BibleImportChapter? {
        var headings = headings
        let last = verses.last?.number ?? 0
        var verses = verses
        if let index = verses.indices.last {
            verses[index].footnotes += waitingFootnotes
            verses[index].references += waitingReferences
        }
        // After the last verse: the ending of a letter, the close of a psalm book.
        headings += waiting.map { BibleHeading(beforeVerse: last + 1, level: $0.level, text: $0.text) }
        let written = verses.compactMap { verse -> BibleImportVerse? in
            guard !verse.isEmpty else { return nil }
            let runs = verse.text.styledRuns
            var out = BibleImportVerse(
                verseNumber: verse.number, text: verse.text.text, runs: runs,
                footnotes: verse.footnotes.isEmpty ? nil : verse.footnotes,
                crossReferences: verse.references.isEmpty ? nil : verse.references,
                hasWordsOfChrist: runs?.contains { $0.kind == "woc" } ?? false,
                poetryIndent: verse.poetryIndent)
            out.verseEnd = verse.end
            return out
        }
        guard !written.isEmpty else { return nil }
        return BibleImportChapter(chapterNumber: number, verses: written, headings: headings.isEmpty ? nil : headings)
    }

    static func tidy(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// "Rom 5:8; John 1:29, 36" → "Rom 5:8" and "John 1:29, 36": a number
    /// after a comma belongs to the place before it.
    static func targets(in text: String) -> [String] {
        var out: [String] = []
        for group in text.split(whereSeparator: { $0 == ";" || $0 == "|" }) {
            var first = true
            for part in group.split(separator: ",") {
                let place = part.trimmingCharacters(in: CharacterSet(charactersIn: " .\n\r\t()[]"))
                guard !place.isEmpty else { continue }
                if first || place.contains(where: \.isLetter) { out.append(place) } else { out[out.count - 1] += ", " + place }
                first = false
            }
        }
        return out
    }
}

// MARK: - Verse numbers as files write them

nonisolated enum VerseNumber {
    /// "16", "16a", "16-17", "2a-3b", "4,5" → the first and the last of them.
    static func read(_ text: some StringProtocol) -> (first: Int, last: Int?)? {
        var numbers: [Int] = []
        for part in text.split(whereSeparator: { "-–—,_".contains($0) }) {
            // Hebrew and Arabic files put direction marks around the digits.
            let digits = part.drop { !$0.isNumber }.prefix { $0.isASCII && $0.isNumber }
            if let number = Int(digits) { numbers.append(number) }
        }
        guard let first = numbers.first else { return nil }
        return (first, numbers.last.flatMap { $0 > first ? $0 : nil })
    }

    /// The last number of an OSIS id: "Gen.1.2" → 2, "Gen.2.4!a" → 4.
    static func last(ofID id: some StringProtocol) -> Int? {
        let plain = id.prefix { $0 != "!" }
        return plain.split(separator: ".").last.flatMap { Int($0.prefix(while: \.isNumber)) }
    }
}

/// A translation's short name when the file gives one in brackets, as
/// "World English Bible (WEB)" does. Nothing is made up: an invented one took
/// two translations for the same, and one was deleted for the other.
nonisolated enum BibleAbbreviation {
    static func declared(in name: String) -> String {
        guard let open = name.lastIndex(of: "("), let close = name[open...].firstIndex(of: ")") else { return "" }
        let inside = name[name.index(after: open)..<close]
        let isShort = (2...12).contains(inside.count) && inside.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        return isShort && inside.contains(where: \.isUppercase) && inside.filter(\.isUppercase).count * 2 >= inside.filter(\.isLetter).count ? String(inside) : ""
    }
}
