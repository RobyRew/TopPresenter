//
//  SlideDeckSong.swift
//  TopPresenter
//
//  Turns the slides of a presentation into a song: which boxes are lyrics,
//  which are headings, what is a verse and what is the chorus. Used for both
//  PowerPoint formats.
//
//  A deck has no such structure, so it is told from what decks have in common.
//  The rules were written against 9 524 decks of nine printed songbooks whose
//  lyrics were also available as text:
//
//  - a one-line box that is the same on every slide is a heading (the book, the
//    song's title, its number);
//  - a box holding only a number is the number of the verse next to it, and
//    "2B/3" says that it is the second half of the second verse of three;
//  - "2. …" starts verse 2, "Refren: …" the chorus, also in the middle of a
//    box;
//  - a verse that is shown more than once is the chorus;
//  - text after a numbered verse that is not repeated is the rest of the verse,
//    unless it is the only such text in the deck: then it is the chorus;
//  - "/: … :/" around all of it is how often it is sung.
//

import CoreGraphics
import Foundation

nonisolated enum SlideDeckSong {

    static func result(fileName: String, deck: Deck) -> SongImportResult? {
        let slides = deck.slides.map { boxes(of: $0, in: deck.size) }.filter { !$0.isEmpty }
        guard !slides.isEmpty else { return nil }

        var name = named(fileName: fileName, documentTitle: deck.title, slides: slides)
        if name.number.isEmpty {
            name.number = deck.slides.lazy.flatMap(\.shapes).compactMap(\.text).flatMap(\.lines).compactMap { numberInBook($0.trimmingCharacters(in: .whitespaces)) }.first ?? ""
        }
        let units = numbered(units(of: slides, title: name.title, number: Int(name.number)))
        guard !units.isEmpty else { return nil }

        let outline = SongOutline(units.map { unit in
            .init(kind: unit.type, number: unit.number, part: unit.part, repeats: unit.repeats, isVariant: unit.isVariant, isAgain: unit.isAgain, lines: unit.lines.map { SongLine(text: $0) })
        })
        guard !outline.sections.isEmpty else { return nil }

        let version = SongImportVersion(name: "Original",
                                        arrangement: outline.arrangement, sections: outline.sections)
        var result = SongImportResult(
            title: spelled(name.title, asIn: outline.text), author: "", copyright: "", ccliNumber: "", key: "", tempo: "",
            songNumber: name.number, tags: "powerpoint",
            verses: outline.verses)
        result.language = SongLanguage.guess(outline.text)
        result.versions = [version]
        return result
    }

    // MARK: Boxes

    private struct Box {
        var isTitle: Bool
        var lines: [String]
    }

    /// In the order they are read: from the top, and beside each other from the
    /// left.
    private static func boxes(of slide: DeckSlide, in size: CGSize) -> [Box] {
        let page = CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1)
        let shapes = slide.shapes.filter { shape in
            // What lies beside the slide is not shown.
            shape.isOwn && shape.role != .margin && shape.text != nil && page.contains(CGPoint(x: min(max(shape.frame.midX, shape.frame.minX), shape.frame.maxX), y: shape.frame.midY))
        }
        var rows: [[DeckShape]] = []
        for shape in shapes.enumerated().sorted(by: { ($0.element.frame.minY, $0.offset) < ($1.element.frame.minY, $1.offset) }).map(\.element) {
            if let first = rows.last?.first, shape.frame.minY - first.frame.minY < size.height * 0.05, !rows.last!.contains(where: { $0.frame.insetBy(dx: 2, dy: 0).minX < shape.frame.maxX && shape.frame.minX < $0.frame.maxX - 2 }) { rows[rows.count - 1].append(shape) } else { rows.append([shape]) }
        }
        return rows.flatMap { $0.sorted { $0.frame.minX < $1.frame.minX } }
            .map { Box(isTitle: $0.role == .title, lines: cleaned($0.text?.lines ?? [])) }
            .filter { !$0.lines.isEmpty && !forms.contains(searchKey($0.lines.joined(separator: " "))) }
    }

    /// What an empty box says, where a program wrote it down.
    private static let forms: Set<String> = ["template", "click to add title", "click to add text", "click to add subtitle", "click to edit master title style",
                                             "faceti clic pentru a adauga titlu", "faceti clic pentru a adauga text", "faceti clic pentru a adauga subtitlu"]

    private static func cleaned(_ lines: [String]) -> [String] {
        var lines = lines.map { line in
            // A soft hyphen is where a word MAY be broken, but this font used
            // it for the hyphen of "într-un".
            line.replacingOccurrences(of: "\u{AD}", with: "-").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        lines.removeAll { isWebAddress($0) || $0 == "*" || isSlideCount($0) || numberInBook($0) != nil }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines
    }

    /// The verses of one box: blank lines stand between them, or a line that
    /// says what follows. Where each line has a blank one after it, those are
    /// only space.
    private static func stanzas(_ lines: [String]) -> [[String]] {
        var parts = lines.split(separator: "").map(Array.init)
        if parts.count > 1, parts.allSatisfy({ $0.count == 1 }) { parts = [parts.flatMap(\.self)] }
        return parts.flatMap { part in
            var out: [[String]] = []
            for line in part {
                // „R:" between a verse and its chorus. Of a number there it is
                // not known whether it counts verses.
                if out.isEmpty || SongHeading(line)?.kind != nil { out.append([line]) } else { out[out.count - 1].append(line) }
            }
            return out
        }
    }

    /// "2B/3": the second half of the second of three verses.
    private static func half(_ line: String) -> (number: Int, part: String)? {
        guard let mark = line.wholeMatch(of: #/(\d{1,2})\s*([A-Da-d])\s*/\s*\d{1,2}/#), let number = Int(mark.1) else { return nil }
        let part = mark.2.lowercased()
        return (number, part == "a" ? "" : part)
    }

    /// "Nr. 84"
    private static func numberInBook(_ line: String) -> String? {
        line.wholeMatch(of: #/(?:nr|no)\s*[.:]?\s*0*(\d{1,4})\.?/#.ignoresCase()).map { String($0.1) }
    }

    /// "2 / 8"
    private static func isSlideCount(_ line: String) -> Bool {
        let halves = line.split(separator: "/", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        return halves.count == 2 && halves.allSatisfy { (1...2).contains($0.count) && $0.allSatisfy(\.isNumber) }
    }

    private static func isWebAddress(_ line: String) -> Bool {
        guard line.contains("."), !line.contains(" ") else { return false }
        let lower = line.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.") { return true }
        let host = lower.prefix { $0 != "/" }
        guard host.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { return false }
        return ["ro", "com", "org", "net", "eu", "info"].contains(host.split(separator: ".").last.map(String.init) ?? "")
    }

    // MARK: Title and number

    private static func named(fileName: String, documentTitle: String,
                              slides: [[Box]]) -> (title: String, number: String) {
        // The file name first: decks are copied from a template or from last
        // week's song, so the document's own title is often stale.
        let generic: Set<String> = ["presentation", "presentation1", "prezentare", "prezentare1", "untitled",
                                    "powerpoint presentation", "prezentare powerpoint", ""]
        // "Voi veni cu bucurie_v2": the second deck of the same song.
        let file = fileName.replacing(#/_+(?:v?\d+|[a-z]{1,6}\d?)$/#.ignoresCase(), with: "").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        if !generic.contains(file.lowercased()) {
            // "251 Unde, Doamne": the number in the book, then the title.
            let digits = file.prefix(while: \.isNumber)
            let rest = file.dropFirst(digits.count)
            if (1...4).contains(digits.count), let first = rest.first, " .-–)".contains(first) {
                let title = rest.drop { " .-–)".contains($0) }
                if let start = title.first, !start.isNumber {
                    return (String(title), Int(digits).map(String.init) ?? String(digits))
                }
            }
            // "- Rămâi cu noi", with the number left out.
            let title = String(file.drop { " .-–_".contains($0) })
            return (title.isEmpty ? file : title, "")
        }
        let document = documentTitle.trimmingCharacters(in: .whitespaces)
        if !generic.contains(document.lowercased()) { return (document, "") }
        return (slides[0][0].lines[0], "")
    }

    /// Files are named without the signs over letters: "Cat de scurta e viata" is
    /// written as the words have it.
    private static func spelled(_ title: String, asIn lyrics: String) -> String {
        let wanted = searchKey(title).split(separator: " ")
        guard !wanted.isEmpty, title.utf8.allSatisfy({ $0 < 128 }) else { return title }
        let words = lyrics.matches(of: #/[\p{L}\p{N}\p{M}]+/#).map { (key: searchKey(String($0.output)), text: String($0.output)) }
        guard let start = words.indices.first(where: { i in i + wanted.count <= words.count && zip(words[i...], wanted).allSatisfy { $0.key == $1 } }) else { return title }
        var next = start
        // With the capitals and the signs of the name.
        return title.replacing(#/[\p{L}\p{N}]+/#) { hit -> String in
            guard words.indices.contains(next) else { return String(hit.output) }
            let own = Array(hit.output), word = words[next].text
            next += 1
            return word.enumerated().map { own.indices.contains($0.offset) && own[$0.offset].isUppercase ? $0.element.uppercased() : $0.element.lowercased() }.joined()
        }
    }

    // MARK: Units: one piece of lyrics as one box shows it

    private struct Unit {
        var lines: [String]
        var type: SongSectionKind?
        var number: Int?
        var part = ""
        var repeats = 1
        /// As in `SongHeading`.
        var isVariant = false, isAgain = false
        /// The words, for telling a repeated verse; line breaks and
        /// punctuation differ between two copies of the same chorus.
        var key: String {
            searchKey(lines.joined(separator: " "))
        }
    }

    private static func searchKey(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func units(of slides: [[Box]], title: String, number ofSong: Int?) -> [Unit] {
        // Headings: the one-line boxes every slide repeats.
        var constant: Set<String> = []
        if slides.count > 1 {
            constant = Set(slides[0].filter { $0.lines.count == 1 }.map { $0.lines[0] })
            for slide in slides.dropFirst() { constant.formIntersection(slide.filter { $0.lines.count == 1 }.map { $0.lines[0] }) }
        }
        let titleKey = searchKey(title)
        /// The number of the song in its book is no verse's.
        func ofVerse(_ number: Int?) -> Int? { number.flatMap { $0 == ofSong && $0 > slides.count || $0 > slides.count * 3 + 3 ? nil : $0 } }

        var out: [Unit] = []
        for slide in slides {
            let hasLyrics = slide.contains { $0.lines.count > 1 }
            var number: Int?
            var counted: Int?
            var type: SongSectionKind?
            var repeats = 1, isVariant = false, isAgain = false
            // Above its verse or below it.
            var half = slide.lazy.filter { $0.lines.count == 1 }.compactMap { Self.half($0.lines[0]) }.first
            for box in slide {
                if box.lines.count == 1 {
                    let line = box.lines[0]
                    if Self.half(line) != nil { continue }
                    if let value = loneNumber(line) {
                        // The song's number in the book is constant; a verse's is not.
                        if !constant.contains(line) { number = ofVerse(value); counted = number }
                        continue
                    }
                    if let label = SongHeading(line), label.rest.isEmpty { type = label.kind; number = label.number ?? number; repeats = label.repeats; (isVariant, isAgain) = (label.isVariant, label.isAgain); continue }
                    if hasLyrics {
                        if constant.contains(line) || searchKey(line) == titleKey { continue }
                        // A template's heading next to a book-style page.
                        if box.isTitle, slide.count > 2 { continue }
                    }
                }
                for lines in stanzas(box.lines) {
                    var unit = Unit(lines: lines, type: type, number: number, repeats: repeats, isVariant: isVariant, isAgain: isAgain)
                    if let label = SongHeading(lines[0]) {
                        unit.type = label.kind ?? unit.type
                        unit.repeats = max(unit.repeats, label.repeats)
                        unit.number = ofVerse(label.number) ?? unit.number
                        if label.kind != nil { (unit.isVariant, unit.isAgain) = (label.isVariant, label.isAgain) }
                        if label.rest.isEmpty { unit.lines.removeFirst() } else { unit.lines[0] = label.rest }
                    }
                    if let mark = half, unit.number == nil, unit.type == nil || unit.type == .verse {
                        (unit.number, unit.part) = mark
                        half = nil
                    }
                    // A lone number beside a chorus is the song's place in the book.
                    if let kind = unit.type, kind != .verse, unit.number == counted { unit.number = nil }
                    // „R:" with a blank line under it is said of the next one.
                    if unit.lines.isEmpty { (type, number, repeats, isVariant, isAgain) = (unit.type, unit.number, unit.repeats, unit.isVariant, unit.isAgain); continue }
                    (number, counted, type, repeats, isVariant, isAgain) = (nil, nil, nil, 1, false, false)
                    let sung = SongRepeats.read(unit.lines.map { SongLine(text: $0) })
                    unit.lines = sung.lines.map(\.text)
                    unit.repeats = max(unit.repeats, sung.times)
                    if !unit.key.isEmpty { out.append(unit) }
                }
            }
            // „Refren" alone on a slide: the chorus once more.
            if let type, !hasLyrics { out.append(Unit(lines: [], type: type, number: number)) }
        }
        return out
    }

    /// "3", "3." or "3)".
    private static func loneNumber(_ line: String) -> Int? {
        let digits = line.prefix(while: \.isNumber)
        guard (1...3).contains(digits.count), line.dropFirst(digits.count).allSatisfy({ " .)".contains($0) }) else { return nil }
        return Int(digits)
    }

    /// Joins the parts of a verse shown on several slides and names the chorus.
    private static func numbered(_ units: [Unit]) -> [Unit] {
        guard units.contains(where: { $0.number != nil }) else { return units }
        var shown: [String: Int] = [:]
        for unit in units { shown[unit.key, default: 0] += 1 }
        let loose = Set(units.indices.filter { !units[$0].lines.isEmpty && units[$0].number == nil && units[$0].type == nil && shown[units[$0].key] == 1 })
        if loose.count == 1, let only = loose.first, only > 0, !units.contains(where: { shown[$0.key, default: 0] > 1 || $0.type == .chorus }) {
            var out = units
            out[only].type = .chorus
            return out
        }
        // One slide of unrepeated text after a verse is the rest of it. More
        // than one, or a verse grown past what a verse holds, is not one with
        // it: "1b" stands after "1".
        let isCounted = Set(units.filter { $0.type == nil || $0.type == .verse }.compactMap(\.number)).count > 1
        var out: [Unit] = []
        for (index, unit) in units.enumerated() {
            guard loose.contains(index), let last = out.last, let number = last.number, last.type == nil || last.type == .verse, shown[last.key, default: 0] <= 1 else { out.append(unit); continue }
            if !loose.contains(index - 1), !loose.contains(index + 1), last.lines.count + unit.lines.count <= 12, last.repeats == unit.repeats, last.repeats == 1 {
                out[out.count - 1].lines += unit.lines
            } else if isCounted {
                var next = unit
                next.number = number
                next.part = last.part.unicodeScalars.first.flatMap { UnicodeScalar($0.value + 1) }.map { String($0) } ?? "b"
                out.append(next)
            } else {
                out.append(unit)
            }
        }
        return out
    }
}
