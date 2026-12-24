//
//  SongLineMarkup.swift
//  TopPresenter
//
//  Lines of a song as text: chords in brackets, repeat marks.
//

import Foundation

// ChordPro round-trip so the editor can show/edit inline [G] chords without losing them.
func songLinesToChordPro(_ lines: [SongLine]) -> String {
    lines.map { line in
        let chords = line.chords.sorted { $0.pos < $1.pos }
        var out = ""
        var ci = 0
        for (i, ch) in line.text.enumerated() {
            while ci < chords.count && chords[ci].pos <= i { out += "[\(chords[ci].sym)]"; ci += 1 }
            out.append(ch)
        }
        while ci < chords.count { out += "[\(chords[ci].sym)]"; ci += 1 }
        return out
    }.joined(separator: "\n")
}

func songChordProToLines(_ text: String) -> [SongLine] {
    text.components(separatedBy: "\n").map { raw in
        var t = ""
        var chords: [SongChord] = []
        var i = raw.startIndex
        while i < raw.endIndex {
            if raw[i] == "[", let close = raw[i...].firstIndex(of: "]") {
                let sym = String(raw[raw.index(after: i)..<close])
                // Empty brackets stay as they are: they are being typed into.
                if sym.isEmpty { t += "[]" } else { chords.append(SongChord(sym: sym, pos: t.count)) }
                i = raw.index(after: close)
                continue
            }
            t.append(raw[i])
            i = raw.index(after: i)
        }
        return SongLine(text: t, chords: chords)
    }
}

/// Apply the theme's repeat-marker style to a repeated section's lines (count > 1).
/// Opening/closing bracket glyphs for a repeat-bracket style ("" when none).
func repeatBracketGlyphs(_ bracket: String) -> (open: String, close: String) {
    switch bracket {
    case "slash": return ("/: ", " :/")
    case "bar":   return ("‖: ", " :‖")
    case "pipe":  return ("|: ", " :|")
    default:      return ("", "")
    }
}

/// The inline repeat-count suffix for a count style ("" when none/≤1).
func repeatCountSuffix(_ countStyle: String, count: Int) -> String {
    guard count > 1 else { return "" }
    switch countStyle {
    case "times":  return " (×\(count))"
    case "bister": return " " + (count == 2 ? "bis" : (count == 3 ? "ter" : "×\(count)"))
    default:       return ""
    }
}

/// Decorate display lines with a repeat BRACKET (wraps first/last line) and/or a
/// repeat COUNT (appended inline to the last line) — the two combine, e.g.
/// "‖: … :‖ (×2)". Line count is unchanged, so text + rich chunk identically.
func applyRepeatMarker(_ lines: [String], count: Int, bracket: String, countStyle: String) -> [String] {
    guard count > 1, !lines.isEmpty else { return lines }
    let (open, close) = repeatBracketGlyphs(bracket)
    let suffix = repeatCountSuffix(countStyle, count: count)
    guard !open.isEmpty || !suffix.isEmpty else { return lines }
    var out = lines
    out[0] = open + out[0]
    out[out.count - 1] = out[out.count - 1] + close + suffix
    return out
}

/// Repeat markers on rich (chorded) lines — mirrors `applyRepeatMarker`, shifting
/// the first line's chord positions by the opening bracket so chords stay aligned.
func applyRepeatMarkerRich(_ lines: [SongLine], count: Int, bracket: String, countStyle: String) -> [SongLine] {
    guard count > 1, !lines.isEmpty else { return lines }
    let (open, close) = repeatBracketGlyphs(bracket)
    let suffix = repeatCountSuffix(countStyle, count: count)
    guard !open.isEmpty || !suffix.isEmpty else { return lines }
    var out = lines
    let first = out[0]
    out[0] = SongLine(text: open + first.text,
                      chords: first.chords.map { SongChord(sym: $0.sym, pos: $0.pos + open.count) },
                      translations: first.translations)
    let li = out.count - 1
    let last = out[li]
    out[li] = SongLine(text: last.text + close + suffix, chords: last.chords, translations: last.translations)
    return out
}

/// Resolve the effective repeat bracket + count for a version, honoring its single
/// legacy `repeatStyle` override: slash/bar/pipe overrides the bracket; times/bister
/// overrides the count; "none" disables both; "" inherits the globals.
func resolveRepeat(versionStyle: String, globalBracket: String, globalCount: String) -> (bracket: String, count: String) {
    switch versionStyle {
    case "slash", "bar", "pipe": return (versionStyle, globalCount)
    case "times", "bister":      return (globalBracket, versionStyle)
    case "none":                 return ("none", "none")
    default:                     return (globalBracket, globalCount)
    }
}
