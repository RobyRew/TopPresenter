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
