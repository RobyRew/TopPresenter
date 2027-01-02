//
//  SongRepeats.swift
//  TopPresenter
//
//  "/: … :/", "//: … :// x3", "|: … :|": how songbooks write that something is
//  sung again. The same rules as `repeats` in scrapers/lib/song-text.mjs.
//

import Foundation

nonisolated enum SongRepeats {
    /// How often something is sung: "x3", "(3x)", "bis".
    nonisolated(unsafe) private static let times = #/\(?\s*(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×]|bis)(?:\s*ori)?\s*\)?/#.ignoresCase()
    nonisolated(unsafe) private static let opens = #/(?:/{1,2}|\|{1,2}|\[)\s?:/#
    /// With spaces between, and not where the slash opens the next one.
    nonisolated(unsafe) private static let closes = #/:(?:/{1,2}|\|{1,2}|\]|\s{1,3}(?:/{1,2}|\|{1,2}|\])(?!\s?:))/#
    /// An opening mark that ends a line was meant to close it.
    nonisolated(unsafe) private static let opensAtEnd = #/(?:/{1,2}|\|{1,2}):(?=\s*(?:\(?\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|bis)\s*\)?)?\s*$)/#.ignoresCase()

    /// How often, in a line that says nothing else.
    static func times(_ line: String) -> Int? {
        // "|2x|" and "x2:" too.
        let words = line.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "|:.")))
        guard words.utf8.count < 16 else { return nil }
        if let hit = words.wholeMatch(of: times) { return count(hit.output) }
        return ["repeat", "repeta", "se repeta"].contains(SongText.key(words)) ? 2 : nil
    }

    /// The marks written one way, "/: … :/ x3", and how often a stanza is sung
    /// that is repeated whole: that one is without them. Marks around some of
    /// its lines stay in the words. As a repeat of the whole stanza they made
    /// the congregation sing the rest twice too.
    static func read(_ lines: [SongLine]) -> (lines: [SongLine], times: Int) {
        var out = lines
        if out.count > 1, let last = out.last?.text.trimmingCharacters(in: .whitespaces), let hit = last.wholeMatch(of: times), !out.contains(where: hasMark) {
            return (Array(out.dropLast()), count(hit.output))
        }
        guard out.contains(where: hasMark) else { return (lines, 1) }
        for i in out.indices where !out[i].text.contains("http") {
            if let place = out[i].text.ranges(of: opensAtEnd).last { replace(place, in: &out[i], with: ":/") }
            for place in out[i].text.ranges(of: closes).reversed() { replace(place, in: &out[i], with: ":/") }
            for place in out[i].text.ranges(of: opens).reversed() { replace(place, in: &out[i], with: "/:") }
        }
        func places(_ mark: String) -> [(line: Int, range: Range<String.Index>)] { out.indices.flatMap { i in out[i].text.ranges(of: mark).map { (i, $0) } } }
        // Opened and never closed: to the end.
        if places("/:").count == 1, places(":/").isEmpty, let last = out.lastIndex(where: { !$0.text.allSatisfy(\.isWhitespace) }) { out[last].text += " :/" }

        let first = places("/:"), last = places(":/")
        if last.count == 1, let end = last.first {
            let tail = out[end.line].text[end.range.upperBound...].trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".,;!"))), hit = tail.wholeMatch(of: times)
            let isAtEnd = (tail.isEmpty || hit != nil) && out[(end.line + 1)...].allSatisfy { $0.text.allSatisfy(\.isWhitespace) }
            // Closed at its very end and opened nowhere: from the beginning.
            let isWhole = first.isEmpty || (first.count == 1 && first[0].line == out.firstIndex { !$0.text.allSatisfy(\.isWhitespace) } && out[first[0].line].text[..<first[0].range.lowerBound].allSatisfy(\.isWhitespace))
            if isAtEnd, isWhole {
                replace(end.range.lowerBound ..< out[end.line].text.endIndex, in: &out[end.line], with: "")
                if let start = first.first, let place = out[start.line].text.firstRange(of: "/:") { replace(out[start.line].text.startIndex ..< place.upperBound, in: &out[start.line], with: "") }
                for i in out.indices { trim(&out[i]) }
                out.removeAll { $0.text.isEmpty && $0.chords.isEmpty }
                return (out, hit.map { count($0.output) } ?? 2)
            }
        }
        for i in out.indices { trim(&out[i]) }
        return (out, 1)
    }

    private static func hasMark(_ line: SongLine) -> Bool {
        guard let colon = line.text.firstIndex(of: ":") else { return false }
        return line.text[colon...].contains { "/|]".contains($0) } || line.text[..<colon].contains { "/|[".contains($0) }
    }

    private static func count(_ hit: (Substring, Substring?, Substring?)) -> Int { min(max((hit.1 ?? hit.2).flatMap { Int($0) } ?? 2, 1), 20) }

    /// The chords stay over their letters.
    private static func replace(_ range: Range<String.Index>, in line: inout SongLine, with new: String) {
        let from = line.text.distance(from: line.text.startIndex, to: range.lowerBound), length = line.text.distance(from: range.lowerBound, to: range.upperBound), step = new.count - length
        line.text.replaceSubrange(range, with: new)
        guard step != 0 else { return }
        for i in line.chords.indices where line.chords[i].pos > from { line.chords[i].pos = max(from, line.chords[i].pos + step) }
    }

    private static func trim(_ line: inout SongLine) {
        let start = line.text.prefix { $0.isWhitespace }
        if !start.isEmpty { replace(start.startIndex ..< start.endIndex, in: &line, with: "") }
        while line.text.last?.isWhitespace == true { line.text.removeLast() }
    }
}
