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
//  - a box holding only a number is the number of the verse next to it;
//  - "2. …" starts verse 2, "Refren: …" the chorus;
//  - a verse that is shown more than once is the chorus;
//  - text after a numbered verse that is not repeated is the rest of the verse,
//    unless it is the only such text in the deck: then it is the chorus.
//

import Foundation

nonisolated enum SlideDeckSong {

    static func result(fileName: String, documentTitle: String, slides: [[SlideTextBox]]) -> SongImportResult? {
        let slides = slides.map { $0.map(cleaned).filter { !$0.lines.isEmpty } }.filter { !$0.isEmpty }
        guard !slides.isEmpty else { return nil }

        let name = named(fileName: fileName, documentTitle: documentTitle, slides: slides)
        let units = numbered(units(of: slides, title: name.title))
        guard !units.isEmpty else { return nil }

        let outline = SongOutline(units.map { unit in
            .init(kind: unit.type, number: unit.number, repeats: unit.repeats, lines: unit.lines.map { SongLine(text: $0) })
        })
        guard !outline.sections.isEmpty else { return nil }

        let version = SongImportVersion(name: "Original",
                                        arrangement: outline.arrangement, sections: outline.sections)
        var result = SongImportResult(
            title: name.title, author: "", copyright: "", ccliNumber: "", key: "", tempo: "",
            songNumber: name.number, tags: "powerpoint",
            verses: outline.verses)
        result.language = SongLanguage.guess(outline.text)
        result.versions = [version]
        return result
    }

    // MARK: Boxes

    private static func cleaned(_ box: SlideTextBox) -> SlideTextBox {
        var box = box
        var lines = box.lines.map {
            // A soft hyphen is where a word MAY be broken, but this font used
            // it for the hyphen of "într-un".
            $0.replacingOccurrences(of: "\u{AD}", with: "-")
                .replacingOccurrences(of: "\u{A0}", with: " ")
                .trimmingCharacters(in: .whitespaces)
        }
        lines.removeAll { isWebAddress($0) || $0 == "*" || isSlideCount($0) }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        // Blank lines inside a box are kept as ONE blank line.
        box.lines = lines.enumerated().filter { !($0.element.isEmpty && lines[$0.offset - 1].isEmpty) }.map(\.element)
        return box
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
                              slides: [[SlideTextBox]]) -> (title: String, number: String) {
        // The file name first: decks are copied from a template or from last
        // week's song, so the document's own title is often stale.
        let generic: Set<String> = ["presentation", "presentation1", "prezentare", "prezentare1", "untitled",
                                    "powerpoint presentation", "prezentare powerpoint", ""]
        let file = fileName.trimmingCharacters(in: .whitespaces)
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

    // MARK: Units: one piece of lyrics as one box shows it

    private struct Unit {
        var lines: [String]
        var type: SongSectionKind?
        var number: Int?
        var repeats = 1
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

    private static func units(of slides: [[SlideTextBox]], title: String) -> [Unit] {
        // Headings: the one-line boxes every slide repeats.
        var constant: Set<String> = []
        if slides.count > 1 {
            constant = Set(slides[0].filter { $0.lines.count == 1 }.map { $0.lines[0] })
            for slide in slides.dropFirst() { constant.formIntersection(slide.filter { $0.lines.count == 1 }.map { $0.lines[0] }) }
        }
        let titleKey = searchKey(title)

        var out: [Unit] = []
        for slide in slides {
            let hasLyrics = slide.contains { $0.lines.count > 1 }
            var number: Int?
            var counted: Int?
            var type: SongSectionKind?
            var repeats = 1
            for box in slide {
                if box.lines.count == 1 {
                    let line = box.lines[0]
                    if let value = loneNumber(line) {
                        // The song's number in the book is constant; a verse's is not.
                        if !constant.contains(line) { number = value; counted = value }
                        continue
                    }
                    if let label = SongHeading(line), label.rest.isEmpty { type = label.kind; number = label.number ?? number; repeats = label.repeats; continue }
                    if hasLyrics {
                        if constant.contains(line) || searchKey(line) == titleKey { continue }
                        // A template's heading next to a book-style page.
                        if box.role == .title, slide.count > 2 { continue }
                    }
                }
                var unit = Unit(lines: box.lines, type: type, number: number, repeats: repeats)
                if let label = SongHeading(box.lines[0]) {
                    unit.type = label.kind ?? unit.type
                    unit.repeats = max(unit.repeats, label.repeats)
                    unit.number = label.number ?? unit.number
                    if label.rest.isEmpty { unit.lines.removeFirst() } else { unit.lines[0] = label.rest }
                    while unit.lines.first?.isEmpty == true { unit.lines.removeFirst() }
                }
                // A lone number beside a chorus is the song's place in the book.
                if let kind = unit.type, kind != .verse, unit.number == counted { unit.number = nil }
                number = nil
                counted = nil
                type = nil
                repeats = 1
                if !unit.lines.isEmpty, !unit.key.isEmpty { out.append(unit) }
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
        // than one, or a verse grown past what a verse holds, is not.
        var out: [Unit] = []
        for (index, unit) in units.enumerated() {
            if loose.contains(index), index > 0, !loose.contains(index - 1), !loose.contains(index + 1),
               let last = out.last, last.number != nil, last.type == nil || last.type == .verse,
               shown[last.key, default: 0] <= 1, last.lines.count + unit.lines.count <= 12 {
                out[out.count - 1].lines += unit.lines
            } else {
                out.append(unit)
            }
        }
        return out
    }
}
