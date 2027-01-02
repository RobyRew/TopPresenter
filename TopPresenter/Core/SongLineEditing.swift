//
//  SongLineEditing.swift
//  TopPresenter
//
//  The editor's text box rebuilds a section's lines from what was typed. A
//  line is more than its text: it carries the second-language translations
//  (importers write them; the app has no editor for them) and, with inline
//  chords hidden, its chords. Rebuilding bare lines erased both on the first
//  keystroke.
//

import Foundation

nonisolated enum SongLineEditing {
    /// `lines` with the chords of `source`, which has the same words. Only the
    /// chords are taken: its spelling, its line breaks and its missing
    /// translations replaced a text written with care by one typed without
    /// diacritics. A chord goes by the word it stands on, a line of chords
    /// alone, such as a turnaround, after the word before it.
    static func puttingChords(of source: [SongLine], on lines: [SongLine]) -> [SongLine] {
        func words(_ text: String) -> [Range<Int>] {
            var found: [Range<Int>] = [], start: Int?
            for (place, character) in text.enumerated() {
                if character.isLetter || character.isNumber {
                    if start == nil { start = place }
                } else if let from = start {
                    found.append(from..<place)
                    start = nil
                }
            }
            if let start { found.append(start..<text.count) }
            return found
        }
        let targets = lines.enumerated().flatMap { index, line in words(line.text).map { (line: index, word: $0) } }
        /// A line of chords without words, whatever stands between them.
        func bare(_ line: SongLine) -> SongLine { SongLine(text: "", chords: line.chords.map { SongChord(sym: $0.sym, pos: 0) }) }
        // An intro: there is no word they could stand on, and nothing to lose.
        guard !targets.isEmpty else {
            let own = source.filter { !$0.chords.isEmpty }
            return own.isEmpty ? lines : own.map(bare)
        }
        var result = lines, before = 0, alone: [(place: Int, line: SongLine)] = []
        for index in result.indices { result[index].chords = [] }
        for line in source {
            let own = words(line.text)
            if own.isEmpty, !line.chords.isEmpty {
                alone.append((before == 0 ? 0 : targets[min(before, targets.count) - 1].line + 1, bare(line)))
                continue
            }
            for chord in line.chords {
                let place = own.lastIndex { $0.lowerBound <= chord.pos } ?? 0
                let target = targets[min(before + place, targets.count - 1)], offset = chord.pos - own[place].lowerBound
                let position = offset < own[place].count ? min(offset, target.word.count) : target.word.count + offset - own[place].count
                result[target.line].chords.append(SongChord(sym: chord.sym, pos: min(max(target.word.lowerBound + position, 0), lines[target.line].text.count)))
            }
            before += own.count
        }
        for (place, line) in alone.reversed() { result.insert(line, at: place) }
        return result
    }

    /// `lines` with the chords of `old`, where some of the words are others
    /// now; as they are where `moving` finds another text.
    static func movingChords(of old: [SongLine], to lines: [SongLine]) -> [SongLine] { moving(old, to: lines)?.lines ?? lines }

    /// The words of some lines, and where each stands.
    private typealias Word = (line: Int, range: Range<Int>, key: [Character])

    private static func words(_ lines: [SongLine]) -> [Word] {
        lines.enumerated().flatMap { index, line in
            let text = Array(line.text)
            var found: [Range<Int>] = []
            for place in text.indices where text[place].isLetter || text[place].isNumber {
                if let last = found.last, last.upperBound == place { found[found.count - 1] = last.lowerBound..<place + 1 } else { found.append(place..<place + 1) }
            }
            return found.map { (index, $0, Array(SongText.key(String(text[$0])))) }
        }
    }

    /// One word, or one with a wrong letter: "vieții" and "vieți", "Cristos"
    /// and "Hristos".
    private static func isOne(_ a: [Character], _ b: [Character]) -> Bool {
        if a == b { return true }
        guard min(a.count, b.count) > 3, abs(a.count - b.count) < 2 else { return false }
        let start = zip(a, b).prefix { $0 == $1 }.count, rest = min(a.count, b.count) - start
        let end = zip(a.reversed(), b.reversed()).prefix { $0 == $1 }.count
        return max(a.count, b.count) - start - min(end, rest) < 2
    }

    /// The words that stand in both, in order.
    private static func stayed(_ from: [Word], _ to: [Word]) -> [(from: Int, to: Int)] {
        var removed: Set<Int> = [], inserted: Set<Int> = []
        for change in to.map(\.key).difference(from: from.map(\.key), by: isOne) {
            switch change {
            case .remove(let place, _, _): removed.insert(place)
            case .insert(let place, _, _): inserted.insert(place)
            }
        }
        return Array(zip(from.indices.filter { !removed.contains($0) }, to.indices.filter { !inserted.contains($0) }))
    }

    /// How much of two lines is the same, from 0 to 1. Less than half is 0; of
    /// a short line one less, for "Nici un merit" is "Niciun merit" now.
    static func likeness(_ a: SongLine, _ b: SongLine) -> Double {
        let from = words([a]), to = words([b]), same = stayed(from, to).count, all = max(from.count, to.count)
        return same == 0 || same * 2 < all - 1 ? 0 : Double(same) / Double(all)
    }

    /// The chords of `old` on `lines`: each goes by its word, or by the nearest
    /// one before it or after it that stayed. Those of a line that is gone go
    /// with it. nil for another text, when less than half of the words stayed
    /// (`likeness`). `homes`: where the first and the last word of each old line
    /// stand now.
    static func moving(_ old: [SongLine], to lines: [SongLine]) -> (lines: [SongLine], homes: [(first: Int, last: Int)?])? {
        let from = words(old), to = words(lines), stayed = stayed(from, to)
        guard !stayed.isEmpty, stayed.count * 2 >= max(from.count, to.count) - 1 else { return nil }
        let same = Dictionary(grouping: stayed) { from[$0.from].line }
        /// The word there that this one is now.
        func target(_ word: Int) -> Int? {
            let before = stayed.last { $0.from <= word }, after = stayed.first { $0.from > word }
            if before?.from == word { return before?.to }
            let free = (before.map { $0.to + 1 } ?? 0)..<(after?.to ?? to.count)
            if free.isEmpty, same[from[word].line] == nil { return nil }
            if let before { return min(before.to + word - before.from, max(free.upperBound - 1, before.to)) }
            return after.map { max($0.to - ($0.from - word), 0) }
        }
        var result = lines
        for index in result.indices { result[index].chords = [] }
        for (index, line) in old.enumerated() {
            for chord in line.chords {
                guard let word = from.lastIndex(where: { $0.line == index && $0.range.lowerBound <= chord.pos }) ?? from.firstIndex(where: { $0.line == index }),
                      let now = target(word) else { continue }
                let place = to[now], offset = chord.pos - from[word].range.lowerBound, length = from[word].range.count
                let position = offset < length ? min(offset, place.range.count) : place.range.count + offset - length
                result[place.line].chords.append(SongChord(sym: chord.sym, pos: min(max(place.range.lowerBound + position, 0), lines[place.line].text.count)))
            }
        }
        for index in result.indices { result[index].chords.sort { $0.pos < $1.pos } }
        let homes: [(first: Int, last: Int)?] = old.indices.map { index in
            if let same = same[index], let first = same.first, let last = same.last { return (to[first.to].line, to[last.to].line) }
            guard let first = from.firstIndex(where: { $0.line == index }), let last = from.lastIndex(where: { $0.line == index }),
                  let start = target(first), let end = target(last) else { return nil }
            return (to[start].line, to[end].line)
        }
        return (result, homes)
    }

    /// `typed` with the translations (and, when `keepChords`, the chords) of the
    /// lines they replace.
    ///
    /// A line whose text is unchanged takes its old line's extras. When the
    /// number of lines is unchanged, an edited line takes the extras of the
    /// line at its position (a typo fix). Lines that were added get none, and
    /// the extras of removed lines go with them.
    static func merging(_ typed: [SongLine], into old: [SongLine], keepChords: Bool) -> [SongLine] {
        var used = Array(repeating: false, count: old.count)
        var source: [Int?] = Array(repeating: nil, count: typed.count)

        for (i, line) in typed.enumerated() {
            // Same position first, so repeated lines keep their own extras.
            if i < old.count, !used[i], old[i].text == line.text {
                source[i] = i; used[i] = true
            } else if let j = old.indices.first(where: { !used[$0] && old[$0].text == line.text }) {
                source[i] = j; used[j] = true
            }
        }
        if typed.count == old.count {
            for i in typed.indices where source[i] == nil && !used[i] {
                source[i] = i; used[i] = true
            }
        }
        return typed.enumerated().map { i, line in
            guard let j = source[i] else { return line }
            var merged = line
            merged.translations = old[j].translations
            if keepChords {
                let limit = line.text.count
                merged.chords = old[j].chords.map { SongChord(sym: $0.sym, pos: min($0.pos, limit)) }
            }
            return merged
        }
    }
}
