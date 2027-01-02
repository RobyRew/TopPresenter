//
//  SongRepeats.swift
//  TopPresenter
//
//  "/: … :/", "//: … :// x3", "|: … :|": how songbooks write that something is
//  sung again. The same rules as `repeats` in scrapers/lib/song-text.mjs.
//

import Foundation

nonisolated enum SongRepeats {
    /// How often something is sung: "x3", "(3x)", "bis", "(bis × 4)", "(de 3x)".
    nonisolated(unsafe) fileprivate static let times = #/\(?\s*(?:repeat\s*)?(?:de\s+)?(?:(?:bis\s*)?[x×*]\s*(\d{1,2})|(?:bis\s*)?(\d{1,2})\s*(?:[x×]|times)|bis)(?:\s*ori)?\s*\)?/#.ignoresCase()

    /// How often, in a line that says nothing else.
    static func times(_ line: String) -> Int? {
        guard line.utf8.lazy.filter({ $0 > 0x20 }).prefix(18).count < 18 else { return nil }
        // "|2x|" and "x2:" too.
        let words = line.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "|:.")))
        guard words.utf8.count < 20 else { return nil }
        if let hit = words.wholeMatch(of: times) { return count(hit.output) }
        return ["repeat", "repeta", "se repeta"].contains(SongText.key(words)) ? 2 : nil
    }

    /// Whether a line may have a mark in it or a count at its end.
    static func maySay(_ line: String) -> Bool {
        var last: UInt8 = 0
        for byte in line.utf8 {
            if byte == 0x2F || byte == 0x7C || byte == 0x5C || byte == 0x25 || byte == 0x3A && (last == 0x5B || last == 0x28) || (byte == 0x5D || byte == 0x29) && last == 0x3A { return true }
            if byte != 0x20 { last = byte }
        }
        return endsCounted(line)
    }

    /// Whether a line may end with a count: "x2", "3x)", "× 4".
    fileprivate static func endsCounted(_ line: String) -> Bool {
        var end: (UInt8, UInt8, UInt8) = (0, 0, 0), count = 0
        for byte in line.utf8.reversed() where ![0x20, 0x29, 0x2E, 0x2C, 0x3B, 0x21].contains(byte) {
            if count == 0 { end.2 = byte } else if count == 1 { end.1 = byte } else { end.0 = byte; break }
            count += 1
        }
        func isTimes(_ byte: UInt8) -> Bool { byte == 0x78 || byte == 0x58 || byte == 0x97 }
        func isDigit(_ byte: UInt8) -> Bool { (0x30...0x39).contains(byte) }
        return isTimes(end.2) && (isDigit(end.1) || isDigit(end.0)) || isDigit(end.2) && (isTimes(end.1) || isTimes(end.0))
    }

    /// The marks written one way, "/: … :/ x3", and how often a stanza is sung
    /// that is repeated whole: that one is without them. Marks around some of
    /// its lines stay in the words. As a repeat of the whole stanza they made
    /// the congregation sing the rest twice too.
    static func read(_ lines: [SongLine]) -> (lines: [SongLine], times: Int) { read([lines])[0] }

    /// The parts of a song, one after another. What is opened in one and closed
    /// in a later one is sung again over all of them, and each keeps its mark:
    /// read by itself, each was sung twice before the next began. `counts`: how
    /// often each is sung as something else says; its last line may say it again.
    static func read(_ parts: [[SongLine]], counts: [Int] = []) -> [(lines: [SongLine], times: Int)] {
        let brackets = parts.contains { $0.contains { $0.text.utf8.contains(0x5B) && $0.text.contains(#/\[\s?:/#) } }
        var spelled = parts.map { Spelled($0, brackets: brackets) }
        var opened: Int?
        for place in spelled.indices where spelled[place].isRead && !spelled[place].hasNone {
            if let from = opened, spelled[place].isClosed { (spelled[from].goesOn, spelled[place].goesOn) = (true, true) }
            opened = spelled[place].isOpen ? place : nil
        }
        return spelled.enumerated().map { place, spelled in
            let lines = parts[place], said = counts.indices.contains(place) ? counts[place] : 1
            if lines.count > 1, let last = spelled.lines.last?.text.trimmingCharacters(in: .whitespaces), let hit = last.wholeMatch(of: times), spelled.hasNone {
                // The others may still say it of themselves.
                return Spelled(Array(spelled.lines.dropLast()), brackets: brackets).counted(max(said, count(hit.output)))
            }
            // A part that is only marks has nothing to sing twice.
            guard spelled.isRead, lines.contains(where: { $0.text.contains(where: \.isLetter) }) else { return (lines, said) }
            let sung = spelled.counted(said)
            return sung.times == said && sung.lines.map(\.text) == lines.map(\.text) ? (lines, said) : sung
        }
    }

    fileprivate static func count(_ hit: (Substring, Substring?, Substring?)) -> Int { min(max((hit.1 ?? hit.2).flatMap { Int($0) } ?? 2, 1), 20) }
}

// MARK: - The marks, written one way

/// What the bytes of a line say before any rule is asked: a library has 40,000
/// lines with "/: … :/" in them, and the rules for the others take their time.
nonisolated private struct Signs {
    var hasAny = false
    /// Every mark is "/:" before words or ":/" behind them.
    var areProper = true

    init(_ text: String) {
        var text = text
        (hasAny, areProper) = text.withUTF8 { bytes in
            func at(_ i: Int) -> UInt8 { bytes.indices.contains(i) ? bytes[i] : 0 }
            func isSlash(_ byte: UInt8) -> Bool { byte == 0x2F || byte == 0x7C }
            var hasAny = false, isProper = true, opened = -1
            for i in bytes.indices {
                switch bytes[i] {
                case 0x2F:
                    hasAny = true
                    let before = at(i - 1) == 0x3A, after = at(i + 1) == 0x3A
                    if before == after || at(i - 1) == 0x2F || at(i + 1) == 0x2F || at(i + 1) == 0x5C || after && [0x2F, 0x3A].contains(at(i + 2)) || before && [0x2F, 0x3A].contains(at(i - 2)) { isProper = false }
                    if after { opened = i }
                case 0x7C, 0x5C, 0x25: (hasAny, isProper) = (true, false)
                case 0x3A:
                    if at(i - 1) == 0x20 && isSlash(at(i - 2)) || at(i - 1) == 0x5B || at(i - 1) == 0x20 && at(i - 2) == 0x5B || (i + 1 ..< i + 5).contains(where: { next in at(next) == 0x5D && (i + 1 ..< next).allSatisfy { at($0) == 0x20 } }) { (hasAny, isProper) = (true, false) }
                    if at(i + 1) != 0x2F { for next in i + 1 ..< i + 4 where isSlash(at(next)) && (i + 1 ..< next).allSatisfy({ at($0) == 0x20 }) { isProper = false } }
                case 0x3B: if at(i - 1) == 0x2F || at(i + 1) == 0x2F { isProper = false }
                default: break
                }
            }
            guard isProper, opened >= 0 else { return (hasAny, isProper) }
            // Words behind the last one that opens, and no "3x" or "." before it.
            var letters = 0
            for i in opened + 2 ..< max(opened + 2, bytes.count) where bytes[i] | 0x20 >= 0x61 && bytes[i] | 0x20 <= 0x7A || bytes[i] > 0x7F { letters += 1 }
            var before = bytes[..<opened].lastIndex { $0 != 0x20 } ?? -1
            if letters < 4 || before >= 0 && [0x2E, 0x2C, 0x3B, 0x78, 0x58, 0x97].contains(at(before)) { return (true, false) }
            before = bytes.firstIndex { $0 != 0x20 } ?? 0
            return (true, ![0x2E, 0x2C, 0x3B].contains(at(before)))
        }
    }
}

/// Which of the rules a line can have something for.
nonisolated private struct Oddities {
    /// A digit; a slash without a colon beside it, and as the first sign; marks
    /// run together, or with a sign too many.
    var hasDigit = false, hasBare = false, startsWithBare = false, hasRun = false

    init(_ text: String) {
        // The signs without the spaces: a letter is 1, a colon 2, a slash 3.
        var signs: [UInt8] = []
        for byte in text.utf8 where byte != 0x20 && byte != 9 {
            switch byte {
            case 0x3A: signs.append(2)
            case 0x2F, 0x7C, 0x5D, 0x5B: signs.append(3)
            default:
                if (0x30...0x39).contains(byte) { hasDigit = true }
                if signs.last != 1 { signs.append(1) }
            }
        }
        var i = 0
        while i < signs.count {
            guard signs[i] != 1 else { i += 1; continue }
            var end = i, colons = 0
            while end < signs.count, signs[end] != 1 { if signs[end] == 2 { colons += 1 }; end += 1 }
            let slashes = end - i - colons
            if slashes > 0 {
                if colons == 0 { hasBare = true; if i == 0 { startsWithBare = true } }
                // ":/", "/:", "//:" and "://" are one mark each.
                if colons > 1 || slashes > 2 || colons == 1 && signs[i] == 3 && signs[end - 1] == 3 { hasRun = true }
            }
            i = end
        }
    }
}

nonisolated private struct Spelled {
    nonisolated(unsafe) private static let opens = #/(?:\/{1,2}|\|{1,2}|\[)\s?:(?!\/)/#
    /// With spaces between, and not where the slash opens the next one.
    nonisolated(unsafe) private static let closes = #/:(?:\/{1,2}|\|{1,2}|\]|\s{1,3}(?:\/{1,2}|\|{1,2}|\])(?!\s?:))/#

    private typealias Mark = (line: Int, range: Range<String.Index>, isOpen: Bool)

    private(set) var lines: [SongLine]
    /// Lines of bars, chords or an address have such signs and no repeat.
    private var signed: [Int] = [], skipped: Set<Int> = []
    /// "[: … :]" is a repeat only where something opens with it.
    private let brackets: Bool
    /// False: no line has anything that looks like a mark.
    let isRead: Bool
    /// It is closed in the part after it, or was opened in the one before it.
    var goesOn = false

    init(_ lines: [SongLine], brackets: Bool) {
        (self.lines, self.brackets) = (lines, brackets)
        isRead = lines.contains { SongRepeats.maySay($0.text) }
        guard isRead else { return }
        roundMarks()
        countedSlashes()
        closeBrackets()
        var odd: [Int] = []
        for (i, line) in self.lines.enumerated() {
            let signs = Signs(line.text)
            guard signs.hasAny || SongRepeats.maySay(line.text) else { continue }
            if Self.isPlayed(line) { skipped.insert(i); continue }
            guard signs.hasAny else { continue }
            signed.append(i)
            if !signs.areProper { odd.append(i) }
        }
        if !odd.isEmpty { spell(odd) }
    }

    private static func isPlayed(_ line: SongLine) -> Bool {
        if line.text.contains("http") { return true }
        let signs = line.text.split(whereSeparator: \.isWhitespace).count { $0.allSatisfy { "/|\\-".contains($0) } }
        guard signs < 3, line.text.contains(where: \.isLetter) || signs < 2 else { return true }
        // "/: G D Bm A :/", "%A G%"
        guard line.chords.isEmpty else { return false }
        let words = line.text.split { $0.isWhitespace || ":|%\\".contains($0) }.map { $0.trimmingCharacters(in: .init(charactersIn: "/().")) }.filter { !$0.isEmpty && SongRepeats.times($0) == nil && Int($0) == nil && !["x", "X", "×"].contains($0) }
        return words.count > 1 && words.allSatisfy { ChordLine.isChord($0) && !ChordLine.isAmen($0) }
    }

    /// Each "/:" and ":/", as they stand.
    private func marks() -> [Mark] {
        var out: [Mark] = []
        for line in signed {
            let bytes = lines[line].text.utf8
            var place = bytes.startIndex, last: UInt8 = 0, before = bytes.startIndex
            while place < bytes.endIndex {
                let byte = bytes[place], next = bytes.index(after: place)
                if last == 0x2F && byte == 0x3A || last == 0x3A && byte == 0x2F { out.append((line, before ..< next, last == 0x2F)); last = 0 } else { last = byte }
                (before, place) = (place, next)
            }
        }
        return out
    }

    var hasNone: Bool { marks().isEmpty }
    var isOpen: Bool { let marks = marks(); return marks.count == 1 && marks[0].isOpen }
    var isClosed: Bool { let marks = marks(); return marks.count == 1 && !marks[0].isOpen }

    private mutating func change<Output>(_ regex: Regex<Output>, _ i: Int, _ new: (Regex<Output>.Match) -> String?) {
        for hit in lines[i].text.matches(of: regex).reversed() { if let words = new(hit) { Self.replace(hit.range, in: &lines[i], with: words) } }
    }

    /// "(: Pune, Doamne … frați!:)": marks as well, where each has its other
    /// half. "… biruitor.:) :/" is closed once, and "(: Fie pace,)" too.
    private mutating func roundMarks() {
        guard lines.contains(where: { Self.hasRound($0.text) }) else { return }
        var found: [(mark: Mark, isRound: Bool)] = []
        for i in lines.indices {
            let text = lines[i].text
            guard text.utf8.contains(where: { $0 == 0x28 || $0 == 0x29 || $0 == 0x2F }), text.utf8.contains(0x3A) else { continue }
            // "(Refren:)" is a bracket of its own.
            var within = 0
            for hit in text.matches(of: #/\(\s?:|:?\s?\)(?:\s*:\/)?|\(|\/:|:\//#) {
                switch hit.output {
                case "(": within += 1
                case "/:", ":/": found.append(((i, hit.range, hit.output == "/:"), false))
                case let sign where sign.first == "(": found.append(((i, hit.range, true), true))
                case let sign:
                    if within > 0 { within -= 1 } else if sign.first == ":" || found.last.map({ $0.isRound && $0.mark.isOpen && $0.mark.line == i }) == true { found.append(((i, hit.range, false), true)) }
                }
            }
        }
        guard found.contains(where: \.isRound) else { return }
        // "(: … /: Spre cer ne conduce: ) :/": a reader before this one put its
        // marks around the last line.
        found.indices.dropFirst().dropLast().reversed().forEach { place in
            guard !found[place].isRound, found[place].mark.isOpen, found[place - 1].mark.isOpen, found[place - 1].isRound, found[place + 1].isRound, !found[place + 1].mark.isOpen, found[place].mark.line == found[place + 1].mark.line else { return }
            found[place].isRound = true
            found[place].mark.isOpen = false
            extra.insert(place)
        }
        let pairs = found.indices.filter { !extra.contains($0) }.map { found[$0].mark.isOpen }
        defer { extra = [] }
        guard pairs.count.isMultiple(of: 2), pairs.enumerated().allSatisfy({ $1 == $0.isMultiple(of: 2) }) else { return }
        for place in found.indices.reversed() where found[place].isRound {
            let mark = found[place].mark
            Self.replace(mark.range, in: &lines[mark.line], with: extra.contains(place) ? "" : mark.isOpen ? "/:" : " :/")
        }
    }
    private var extra: Set<Int> = []

    /// "(:" or ":)", with a space between or none.
    private static func hasRound(_ text: String) -> Bool {
        var last: UInt8 = 0
        for byte in text.utf8 {
            if byte == 0x3A && last == 0x28 || byte == 0x29 && last == 0x3A { return true }
            if byte != 0x20 { last = byte }
        }
        return false
    }

    /// Digits or an "x" and then a slash, as the first signs; one before them too.
    private static func startsWithCount(_ text: String) -> Bool {
        var hasCount = false, isFirst = true
        for byte in text.utf8 where byte != 0x20 && byte != 9 {
            if byte == 0x2F { if hasCount { return true }; if !isFirst { return false } } else if (0x30...0x39).contains(byte) || byte | 0x20 == 0x78 || byte == 0xC3 || byte == 0x97 { hasCount = true } else { return false }
            isFirst = false
        }
        return false
    }

    /// "x2/ Mai trimite Harul Tău … robul tău. /x2", "/4X/ … /4x/": the count
    /// stands at both ends. Read as the count of the last line alone, it was
    /// that of the whole stanza.
    private mutating func countedSlashes() {
        guard lines.contains(where: { Self.startsWithCount($0.text) }) else { return }
        let start = #/^\s*(?:\/\s*)?(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×])\s*\/{1,2}\s*(?=[\p{L}„“"'’])/#.ignoresCase()
        let end = #/(?:\s+(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×]))?\s*\/{1,2}\s*(?:(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×])\s*\/?)?\s*[.,;!]?\s*$/#.ignoresCase()
        for from in lines.indices where Self.startsWithCount(lines[from].text) {
            guard let opened = lines[from].text.firstMatch(of: start), let times = opened.1 ?? opened.2 else { continue }
            let rest = lines[from].text[opened.range.upperBound...]
            guard let to = rest.utf8.contains(0x2F) ? from : lines[(from + 1)...].firstIndex(where: { $0.text.utf8.contains { $0 == 0x2F || $0 == 0x7C } }) else { continue }
            // "/: Ca să te pot lauda. / :/": a reader before this one put its
            // marks around the last line.
            if to > from, lines[to].text.contains(#/^\s*\/:[^\/:|]+\/\s*:\/\s*$/#) {
                change(#/\s*:\/\s*$/#, to) { _ in "" }
                change(#/^\s*\/:\s*/#, to) { _ in "" }
            }
            let text = to == from ? rest : lines[to].text[...]
            guard let closed = text.firstMatch(of: end), [closed.1, closed.2, closed.3, closed.4].allSatisfy({ $0 == nil || $0 == times }), !text[..<closed.range.lowerBound].utf8.contains(where: { $0 == 0x2F || $0 == 0x7C }), text[..<closed.range.lowerBound].last != ":" else { continue }
            let marked = " :/ x\(times)", range = opened.range
            Self.replace(closed.range, in: &lines[to], with: marked)
            Self.replace(range, in: &lines[from], with: "/: ")
        }
    }

    /// "(Rămâi, Isus … Tău!) x4": brackets around some lines, and the count is
    /// that of all of them. And those that were cut by a reader before this one,
    /// which put its marks around the last line: "/: … Tău!) :/ x4", "(bis :/".
    private mutating func closeBrackets() {
        func depth(_ i: Int) -> Int { lines[i].text.utf8.reduce(0) { $0 + ($1 == 0x28 ? 1 : $1 == 0x29 ? -1 : 0) } }
        for i in lines.indices {
            let open = depth(i)
            guard open != 0, SongRepeats.maySay(lines[i].text) else { continue }
            if open > 0 {
                change(#/^\s*\/:\s*\(\s*repeat\s*:\//#.ignoresCase(), i) { _ in "" }
                change(#/\s*\(\s*(?:repeat|repet[aă]|bis|de)?\s*:\//#.ignoresCase(), i) { _ in " :/" }
            } else if let from = lines[..<i].lastIndex(where: { $0.text.utf8.contains { $0 == 0x28 || $0 == 0x29 } }), open == -1, self.lines[from].text.utf8.first(where: { $0 > 0x20 }) == 0x28,
                      lines[from].text.utf8.count(where: { $0 == 0x28 || $0 == 0x29 }) == 1, lines[i].text.contains(#/\)\s*(?::\/\s*)?(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×])\s*$|^\s*\/:.*\)\s*:\/\s*$/#.ignoresCase()),
                      lines[from ..< i].allSatisfy({ !SongRepeats.maySay($0.text) }) {
                change(#/\s*\)\s*(?::\/\s*)?(?:[x×]\s*(\d{1,2})|(\d{1,2})\s*[x×])?\s*$/#.ignoresCase(), i) { " :/ x\($0.1 ?? $0.2 ?? "2")" }
                change(#/^\s*\/:\s*/#, i) { _ in "" }
                change(#/^\s*\(\s*/#, from) { _ in "/: " }
            }
        }
    }

    private mutating func spell(_ odd: [Int]) {
        // "… | 3x |" of a chart, and ". /: Text": what is left of a number.
        var oddities = odd.map { Oddities(lines[$0].text) }
        for i in odd where lines[i].text.utf8.contains(0x7C) { change(#/\|\s*(\d{1,2})\s*[x×]\s*\|\s*$/#.ignoresCase(), i) { "x\($0.1)" } }
        if let first = odd.first, first == signed.first, lines[first].text.utf8.first(where: { $0 != 0x20 }).map({ [0x2E, 0x2C, 0x3B].contains($0) }) == true { change(#/^\s*[.,;]\s+(?=[\/|])/#, first) { _ in "" } }
        // ";/" and "/;" are ":/" and "/:" with a slip of the finger.
        let slips = odd.filter { lines[$0].text.utf8.contains(0x3B) }
        if slips.contains(where: { lines[$0].text.contains(#/\/;\s*\p{L}/#) }), slips.contains(where: { lines[$0].text.contains(#/;\/(?![:\/])/#) }) {
            for i in slips { change(#/\/;(?=\s*\p{L})/#, i) { _ in "/:" }; change(#/;\/(?![:\/])/#, i) { _ in ":/" } }
        }
        // "… împăcat! : \\": the other slash. "R: \\" is none.
        for i in odd where lines[i].text.utf8.contains(0x5C) {
            change(#/(\S*)\s*:\s*\/?\\{1,2}(?!\p{L})/#, i) { $0.1.count(where: \.isLetter) == 1 ? nil : "\($0.1) :/" }
            change(#/\\{1,2}\s*:/#, i) { _ in "/:" }
        }
        percents(odd)
        oddities = odd.map { Oddities(lines[$0].text) }
        // "3x /: cu tine :/ Isuse": how often, behind what is repeated.
        for (i, line) in zip(odd, oddities) where line.hasDigit && lines[i].text.utf8.contains(0x3A) {
            for hit in lines[i].text.matches(of: #/(?:^|\s)(\d)\s*[x×]\s*((?:\/{1,2}|\|{1,2})\s?:[^:]+:\s?(?:\/{1,2}|\|{1,2}))(?!\s*[x×]?\s*\d)/#.ignoresCase()).reversed() {
                let times = " x\(hit.1)"
                Self.replace(hit.2.endIndex ..< hit.2.endIndex, in: &lines[i], with: times)
                Self.replace(hit.1.startIndex ..< hit.2.startIndex, in: &lines[i], with: "")
            }
        }
        // "… viață. /X3" under a stanza without marks counts it (`markCounted`).
        if signed.count == 1, oddities[0].hasDigit, oddities[0].hasBare, lines[odd[0]].text.contains(#/\S\s*\/\s*(?:[x×*]\s*\d{1,2}|\d{1,2}\s*[x×])\s*$/#.ignoresCase()), !lines[odd[0]].text.contains(#/[:\/|]\s*\S*[:\/|]/#),
           lines[(odd[0] + 1)...].allSatisfy({ $0.text.allSatisfy(\.isWhitespace) }) {
            change(#/\s*\/\s*[x×*]?\s*(\d{1,2})\s*[x×]?\s*$/#.ignoresCase(), odd[0]) { " / x\($0.1)" }
        }
        if signed.contains(where: { lines[$0].text.utf8.first { $0 != 0x20 && $0 != 9 } == 0x3A }) { turned() }
        if oddities.contains(where: \.hasBare) { colons() }
        oddities = odd.map { Oddities(lines[$0].text) }
        let brackets = brackets, isBare = oddities.contains(where: \.startsWithBare)
        for (i, line) in zip(odd, oddities) {
            // "/ … / 2x" is the same thing without its colons.
            if line.startsWithBare, line.hasDigit, let hit = lines[i].text.firstMatch(of: #/^\s*\/(?![:\/])\s*(.+?)\s*\/\s*(\d)\s*[x×]\s*$/#.ignoresCase()) {
                let times = " :/ x\(hit.2)"
                Self.replace(hit.1.endIndex ..< hit.range.upperBound, in: &lines[i], with: times)
                Self.replace(hit.range.lowerBound ..< hit.1.startIndex, in: &lines[i], with: "/: ")
            }
            guard lines[i].text.utf8.contains(0x3A) else { continue }
            // Two that were run together, and one with a colon or a slash too many.
            if line.hasRun {
                change(#/:(?:\/{1,2}|\s\/):(?:\/|\s*\])/#, i) { _ in ":/ :/" }
                change(#/(^|\s)\/\s:\/:/#, i) { "\($0.1)/: /:" }
                if !isBare { change(#/([^:\/|\s]\s*)[\/|]{1,2}\s?:\s?[\/|]{1,2}(?=\s*(?:\(?\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|bis)\s*\)?)?\s*$)/#.ignoresCase(), i) { "\($0.1):/" } }
                let text = lines[i].text
                change(#/(^|\s)?:(\/{1,2}):/#, i) { hit -> String? in
                    let isOpen = hit.range.lowerBound > text.startIndex && text[..<hit.range.lowerBound].contains(#/[\/|]\s?:/#)
                    return hit.2.count == 2 || isOpen ? "\(hit.1 ?? ""):/ /:" : hit.1.map { "\($0)/:" }
                }
                change(#/::\/|:\/{3}/#, i) { _ in ":/" }
                change(#/\/::|\/{3}:|\/:\s*\/(?=\s*\p{L})/#, i) { _ in "/:" }
            }
            change(Self.closes, i) { $0.output.last == "]" && !brackets ? nil : ":/" }
            change(Self.opens, i) { $0.output.first == "[" && !brackets ? nil : "/:" }
        }
        // One that opens at the end of a line was meant to close it, where
        // something is open or nothing closes what it would open.
        var isOpen = false
        let marks = marks()
        for (place, mark) in marks.enumerated() {
            let text = lines[mark.line].text
            if mark.isOpen, text[..<mark.range.lowerBound].contains(where: { !$0.isWhitespace }), Self.saysTimes(text[mark.range.upperBound...]) != nil,
               isOpen || place + 1 == marks.count || marks[place + 1].isOpen {
                lines[mark.line].text.replaceSubrange(mark.range, with: ":/")
                isOpen = false
            } else { isOpen = mark.isOpen }
        }
        // ":/ :/" closes two, and where only one is open the same one twice.
        let found = self.marks()
        if found.count(where: \.isOpen) < found.count(where: { !$0.isOpen }),
           let place = found.indices.dropLast().first(where: { !found[$0].isOpen && !found[$0 + 1].isOpen && found[$0].line == found[$0 + 1].line && lines[found[$0].line].text[found[$0].range.upperBound ..< found[$0 + 1].range.lowerBound].allSatisfy(\.isWhitespace) }) {
            Self.replace(found[place].range.upperBound ..< found[place + 1].range.upperBound, in: &lines[found[place].line], with: "")
        }
        alone()
    }

    /// How often, where a text says that or nothing.
    private static func saysTimes(_ text: Substring) -> Int? {
        let words = text.trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".,;!")))
        guard !words.isEmpty else { return 2 }
        return words.utf8.count < 20 ? words.wholeMatch(of: SongRepeats.times).map { SongRepeats.count($0.output) } : nil
    }

    /// ": | Un rând … alt rând |:": each of them written the wrong way round.
    private mutating func turned() {
        let start = #/^\s*:\s?(?:\/{1,2}|\|{1,2})(?=\s*[\p{L}„“"'’])/#, end = #/(?:\/{1,2}|\|{1,2})\s?:(?=\s*$)/#
        let starts = signed.filter { lines[$0].text.contains(start) }
        guard !starts.isEmpty else { return }
        let ends = signed.filter { lines[$0].text.contains(end) }
        guard starts.count == ends.count, zip(starts, ends).allSatisfy({ $0 <= $1 }), signed.allSatisfy({ starts.contains($0) || ends.contains($0) }) else { return }
        for i in starts { change(start, i) { _ in "/:" } }
        for i in ends { change(end, i) { _ in ":/" } }
    }

    /// A mark in a line by itself goes to the words it belongs to.
    private mutating func alone() {
        func isBlank(_ i: Int) -> Bool { lines[i].text.allSatisfy(\.isWhitespace) && lines[i].chords.isEmpty }
        for i in signed where lines[i].chords.isEmpty {
            let text = lines[i].text.trimmingCharacters(in: .whitespaces)
            if text == "/:", let next = lines.indices.first(where: { $0 > i && !isBlank($0) }), !skipped.contains(next), lines[next].translations.isEmpty {
                Self.replace(lines[next].text.startIndex ..< lines[next].text.startIndex, in: &lines[next], with: "/: ")
                lines[i].text = ""
            } else if text.hasPrefix(":/"), Self.saysTimes(text.dropFirst(2)) != nil, let last = lines.indices.last(where: { $0 < i && !isBlank($0) }), !skipped.contains(last), lines[last].translations.isEmpty {
                lines[last].text += " " + text
                lines[i].text = ""
            } else { continue }
            emptied.insert(i)
        }
        guard !emptied.isEmpty else { return }
        // They are gone, and the places of the others are others.
        let kept = lines.indices.filter { !emptied.contains($0) }
        skipped = Set(kept.indices.filter { skipped.contains(kept[$0]) })
        lines = kept.map { lines[$0] }
        signed = lines.indices.filter { !skipped.contains($0) && Signs(lines[$0].text).hasAny }
        emptied = []
    }
    private var emptied: Set<Int> = []

    /// "% Un rând … alt rând %": marks as well, where each has its other half.
    private mutating func percents(_ odd: [Int]) {
        let signed = odd.filter { lines[$0].text.utf8.contains(0x25) }
        guard !signed.isEmpty else { return }
        let start = #/^\s*%\s*(?=[\p{L}„“"'])/#, end = #/\s*%(?=\s*(?:\(?\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|bis)\s*\)?)?\s*[.,;!]?\s*$)/#.ignoresCase()
        let starts = signed.count { lines[$0].text.contains(start) }, ends = signed.count { lines[$0].text.contains(end) && lines[$0].text.trimmingCharacters(in: .whitespaces) != "%" }
        guard starts > 0, starts == ends else { return }
        for i in signed { change(end, i) { _ in " :/" }; change(start, i) { _ in "/: " } }
    }

    /// "/ Un rând … alt rând /": the marks without their colons, one at the start
    /// of a line and one at the end of the same or a later one. Only when each
    /// has its other half: a slash alone can be anything.
    private mutating func colons() {
        let start = #/^\s*\/{1,2}(?=\s*[\p{L}\p{N}„“"'’´])/#, end = #/([^:\/\s])\s*\/{1,2}(?=\s*(?:\(?\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×]|bis)\s*\)?)?\s*[.,;!]?\s*$)/#.ignoresCase()
        let opens = #/(?:\/{1,2}|\|{1,2})\s?:(?!\s*(?:[x×]?\d?[x×]?\s*)?$)/#, closes = #/:\s{0,3}\/{1,2}|\/{1,2}:\s*(?:[x×]\s*\d{1,2}|\d{1,2}\s*[x×])?\s*$/#
        var marks: [(line: Int, isOpen: Bool, isBare: Bool)] = []
        for i in signed {
            let text = lines[i].text
            if text.contains(start) { marks.append((i, true, true)) } else if text.contains(opens) { marks.append((i, true, false)) }
            if text.contains(closes) { marks.append((i, false, false)) } else if text.contains(end) { marks.append((i, false, true)) }
        }
        guard marks.count.isMultiple(of: 2), marks.contains(where: \.isBare), marks.enumerated().allSatisfy({ $1.isOpen == $0.isMultiple(of: 2) }) else { return }
        for mark in marks where mark.isBare {
            if mark.isOpen { change(start, mark.line) { _ in "/:" } } else { change(end, mark.line) { "\($0.1) :/" } }
        }
    }

    // MARK: How often

    /// "Un rând x2" without marks around anything. Far to the right of the last
    /// line it counts the stanza, as it does under a stanza of one line; at the
    /// end of a line it counts that line. `times`: how often the stanza is sung.
    /// The same number in its last line says it again. Another number stays as
    /// it was written: on the pages such songs were read from, it meant the
    /// stanza in some and its last lines in others.
    private mutating func markCounted(_ times: Int, beside marks: [Mark]? = nil) -> Int {
        let counted = #/^(.*?[^\s\/|])((?:\s+[-–])?[\s\/|]+|(?=\())\(?\s*(?:de\s+)?(?:bis\s*)?(?:[x×]\s*([2-9]|1\d)|([2-9]|1\d)\s*[x×])\s*\)?\s*[.,;!]?\s*$/#.ignoresCase()
        // Not in what other marks go around.
        var within: Set<Int> = [], opened: Int?
        for mark in marks ?? [] {
            within.insert(mark.line)
            if mark.isOpen { opened = mark.line } else if let from = opened { within.formUnion(from ... mark.line); opened = nil }
        }
        if opened != nil { return times }
        // "Ava 3x Tu ești Ava Tatăl 8x": it counts words, and not the line.
        let hits = lines.indices.filter { !skipped.contains($0) && !within.contains($0) && SongRepeats.endsCounted(lines[$0].text) && lines[$0].text.contains(#/\p{L}{2}/#) && lines[$0].text.matches(of: #/(?:^|[^\p{L}\d])(?:\d\s*[x×]|[x×]\s*\d)(?![\p{L}\d])/#.ignoresCase()).count == 1 }
            .compactMap { i in lines[i].text.firstMatch(of: counted).flatMap { $0.1.count(where: { $0 == "(" }) != $0.1.count(where: { $0 == ")" }) ? nil : (line: i, words: String($0.1), gap: $0.2.count(where: \.isWhitespace), hasSlash: $0.2.contains { "/|".contains($0) }, times: Int($0.3 ?? $0.4 ?? "") ?? 2) } }
        guard let first = hits.first, let top = lines.firstIndex(where: { !$0.text.allSatisfy(\.isWhitespace) }), let end = lines.lastIndex(where: { !$0.text.allSatisfy(\.isWhitespace) }) else { return times }
        // "// … / x4" closes what a slash opened further up.
        let bare = lines.firstIndex { $0.text.utf8.first { $0 != 0x20 && $0 != 9 } == 0x2F }
        if marks != nil {
            if hits.contains(where: { $0.hasSlash || $0.line == end && times > 1 }) || hits.count == 1 && first.gap > 2 { return times }
        } else if hits.count == 1, first.line == end {
            let others = first.hasSlash ? lines[..<end].dropFirst(top + 1).filter { $0.text.utf8.contains(0x2F) } : []
            // "R; /Doar prin crucea … / X2": it begins there.
            if others.contains(where: { $0.text.contains(#/^\s*\p{L}{1,2}\d?[;:.]?\s+\/\s?\p{L}{2}/#) }) { return times }
            // "… spre cer/2" above it: each counts its own.
            let isApart = others.contains { $0.text.contains(#/\p{L}\s?\/\s?\d\s*$/#) }
            if top == end || first.times == times || times == 1 && !isApart && (first.hasSlash ? bare == nil : first.gap > 2) {
                lines[end].text = first.words
                return max(times, first.times)
            }
            if times > 1 { return times }
        }
        // "Zidurile înalte | de la Ierihon 3x", and right after it or before it
        // the two lines once more: one line that was broken in two, and both
        // are meant. A stanza further on they only come back with the rest.
        // Without other marks around it, such a line is mostly one of its own.
        let words = lines.indices.map { i in SongText.key(hits.first { $0.line == i }?.words ?? lines[i].text) }
        func isBroken(_ line: Int) -> Bool {
            marks != nil && line > 0 && !words[line - 1].isEmpty && words[line - 1] != words[line]
                && [line - 2, line + 2].contains { $0 > 0 && $0 < words.count && words[$0] == words[line] && words[$0 - 1] == words[line - 1] }
        }
        for hit in hits where (!hit.hasSlash || bare.map({ $0 > hit.line }) != false) && !isBroken(hit.line) {
            lines[hit.line].text = hit.words + " :/" + (hit.times > 2 ? " x\(hit.times)" : "")
            Self.replace(lines[hit.line].text.startIndex ..< lines[hit.line].text.startIndex, in: &lines[hit.line], with: "/: ")
        }
        return times
    }

    /// The lines, and how often all of them are sung; `times` if something else
    /// said so already.
    func counted(_ times: Int = 1) -> (lines: [SongLine], times: Int) {
        var sung = self
        let times = sung.fold(times)
        return (sung.lines, times)
    }

    private mutating func fold(_ said: Int) -> Int {
        func isBlank(_ text: some StringProtocol) -> Bool { text.allSatisfy(\.isWhitespace) }
        var marks = marks()
        // "Plin de îndurare x 2 :/" where nothing opens: the count of that line.
        if !marks.isEmpty, !marks.contains(where: \.isOpen) {
            for i in Set(marks.map(\.line)) { change(#/(\s[x×]\s*\d{1,2})\s*:\/\s*$/#.ignoresCase(), i) { "\($0.1)" } }
            marks = self.marks()
        }
        guard !marks.isEmpty else { return markCounted(said) }
        let top = lines.firstIndex { !isBlank($0.text) }, end = lines.lastIndex { !isBlank($0.text) }
        func begins(_ mark: Mark) -> Bool { mark.line == top && isBlank(lines[mark.line].text[..<mark.range.lowerBound]) }
        /// How often, where nothing but that stands behind a mark.
        func tail(_ mark: Mark) -> Int? { mark.line == end ? Self.saysTimes(lines[mark.line].text[mark.range.upperBound...]) : nil }
        if !goesOn {
            if marks.count == 1, marks[0].isOpen, let end, !skipped.contains(end) {
                // Opened and never closed, or only with "/": to the end.
                change(#/\s*\/\s*$/#, end) { _ in "" }
                lines[end].text += " :/"
                if !signed.contains(end) { signed.append(end) }
                marks = self.marks()
            }
            // Closed and opened nowhere stays: on the pages such songs were read
            // from, it was from the beginning in most choruses, and in one verse
            // of six.
            if let last = marks.last, !last.isOpen, let times = tail(last), marks.count == 1 && top == end || marks.count == 2 && marks[0].isOpen && begins(marks[0]) {
                Self.replace(last.range.lowerBound ..< lines[last.line].text.endIndex, in: &lines[last.line], with: "")
                if marks.count == 2, let range = lines[marks[0].line].text.firstRange(of: "/:") { Self.replace(lines[marks[0].line].text.startIndex ..< range.upperBound, in: &lines[marks[0].line], with: "") }
                for i in lines.indices { Self.trim(&lines[i]) }
                // The places of lines of chords are others then.
                if skipped.isEmpty { lines.removeAll { $0.text.isEmpty && $0.chords.isEmpty && $0.translations.isEmpty } }
                return markCounted(max(times, said))
            }
        }
        // What stands between two marks is sung twice: ":/ x2" says it again.
        for i in Set(marks.filter { !$0.isOpen && !isBlank(lines[$0.line].text[$0.range.upperBound...]) }.map(\.line)) {
            change(#/:\/\s*\(?\s*(?:de\s+)?(?:(?:bis\s*)?[x×*]\s*(\d{1,2})|(?:bis\s*)?(\d{1,2})\s*[x×]|bis(?!\s*\d))(?:\s*ori)?(?:\s*\))?(?![\p{L}\d\-])/#.ignoresCase(), i) { hit in
                let times = SongRepeats.count(hit.output)
                return times == 2 ? ":/" : ":/ x\(times)"
            }
        }
        return goesOn ? said : markCounted(said, beside: self.marks())
    }

    // MARK: A line

    /// The chords stay over their letters.
    private static func replace(_ range: Range<String.Index>, in line: inout SongLine, with new: String) {
        // What is the same at the beginning is not replaced: the chords over the
        // last word moved with the mark behind it.
        let same = zip(line.text[range], new).prefix { $0 == $1 }.count
        let from = line.text.distance(from: line.text.startIndex, to: range.lowerBound) + same, length = line.text.distance(from: range.lowerBound, to: range.upperBound) - same, step = new.count - same - length
        line.text.replaceSubrange(range, with: new)
        guard step != 0 else { return }
        for i in line.chords.indices where line.chords[i].pos > from || length == 0 && line.chords[i].pos == from { line.chords[i].pos = max(from, line.chords[i].pos + step) }
    }

    private static func trim(_ line: inout SongLine) {
        let start = line.text.prefix { $0.isWhitespace }
        if !start.isEmpty { replace(start.startIndex ..< start.endIndex, in: &line, with: "") }
        while line.text.last?.isWhitespace == true { line.text.removeLast() }
    }
}
