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
