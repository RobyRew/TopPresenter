//
//  WebCode.swift
//  TopPresenter
//
//  What a web page left in a song that was taken from it: the end of a link in
//  the copyright, "<br />" and "&amp;" among the words, a tag in the name of a
//  chord, and the rest of the page behind a stanza.
//

import Foundation

nonisolated enum WebCode {
    /// Whether a text may have any of it: most have not.
    static func maySay(_ text: String) -> Bool {
        text.utf8.contains { $0 == UInt8(ascii: "<") || $0 == UInt8(ascii: ">") || $0 == UInt8(ascii: "&") } && (words(text) != text || isProgram(text))
    }

    // MARK: A field

    /// Who wrote it, or owns it. Of `copyright/">Copyright`, the end of a link
    /// and its text, nothing is left; of "Tim Hughes Theme(s): <p" the name.
    static func name(_ text: String) -> String {
        guard text.contains(where: { "<>&".contains($0) }) || text.hasSuffix(":") || text.contains("Theme") || isCut(text) else { return text }
        let end = text.range(of: "\">", options: .backwards)?.upperBound ?? text.startIndex
        // The page was cut after a number of letters: in a tag, or in the name
        // of its next field.
        let name = words(String(text[end...])).replacing(#/\s*<\/?\w*[^<>]*$/#, with: "")
            .replacing(#/(?:[\s,]*\b(?:Theme\(?s?\)?:?|(?:Original |Recommended )?Key(?:\(s\))?:|Tempo:|BPM:|Ministry:|Scripture(?: References?)?(?:\(s\))?:))+\s*$/#, with: "")
        if isCut(name), let gap = name.lastIndex(of: " ") { return String(name[..<gap]) }
        return ["copyright", "link", ""].contains(name.trimmingCharacters(in: .whitespaces).lowercased()) ? "" : name
    }

    /// Cut within "Theme": only of a long list of names, a short one may end so.
    private static func isCut(_ name: String) -> Bool {
        name.count >= cutLength && name.contains(",") && cutEnds.contains(where: name.hasSuffix)
    }
    static let cutLength = 90
    static let cutEnds = [" T", " Th", " The", " Them"]

    // MARK: Words

    private static let signs = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "bdquo": "„",
        "hellip": "…", "ndash": "–", "mdash": "—", "copy": "©", "acirc": "â", "Acirc": "Â", "icirc": "î", "Icirc": "Î", "abreve": "ă", "Abreve": "Ă",
        "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "agrave": "à", "egrave": "è", "ecirc": "ê", "ocirc": "ô", "ccedil": "ç",
        "ntilde": "ñ", "atilde": "ã", "otilde": "õ", "auml": "ä", "euml": "ë", "iuml": "ï", "ouml": "ö", "uuml": "ü", "szlig": "ß",
    ]

    /// "&lt;br /&gt;" is a sign first, and then a tag.
    static func words(_ text: String) -> String {
        guard text.contains(where: { $0 == "<" || $0 == "&" }) else { return text }
        let plain = text.replacing(#/&(?:\s*#(?<number>\d{2,6})|#[xX](?<hex>[0-9a-fA-F]{2,5})|(?<name>[a-zA-Z]{2,7}));(?<gap> ?)/#) { match -> String in
            if let name = match.name { return signs[String(name)].map { $0 + match.gap } ?? String(match.0) }
            let code = match.number.flatMap { UInt32($0) } ?? match.hex.flatMap { UInt32($0, radix: 16) }
            guard let sign = code.flatMap(Unicode.Scalar.init) else { return String(match.0) }
            // "iube& #351; te": a reader that put spaces round the signs. These
            // two end no word; after "ă" the letters do not tell.
            guard match.0.hasPrefix("& "), let letter = ["ş": "ș", "ţ": "ț", "Ş": "Ș", "Ţ": "Ț", "ș": "ș", "ț": "ț", "Ș": "Ș", "Ț": "Ț"][String(Character(sign))] else { return String(Character(sign)) + match.gap }
            return letter
        }
        // Words in "< … >" that begin with "a" or "I" are none.
        let tag = #/<\s*/?\s*(?:br|b|i|u|em|strong|span|p|div|font|a|sup|sub|small|center|h[1-6])(?:\s+[\w-]+\s*=[^<>]*)?/?\s*>/#.ignoresCase()
        // "No chord", and a line that ends; then a separator of a table that went
        // through two programs.
        return plain.replacing(#/\s*<b>\s*N\.?\s?C\.?\s*</b>\s*/#, with: " ").replacing(#/\s*<\s*br\s*/?\s*>\s*/#.ignoresCase(), with: " ").replacing(tag, with: "")
            .replacing(#/~[,"„”“'_!\s]*&[&,"„”“'\s]*~/#) { $0.0.contains("!") ? $0.0.contains("”") ? "!”" : "!\"" : "" }
    }

    // MARK: Chords

    /// A chord that stood in the name of another cut it in two: "As" before the
    /// tag, and "us4" behind the last word of the line. And of "[E][A]" the
    /// second stayed there. Nothing where it may be words.
    private static func joined(_ line: SongLine) -> SongLine {
        guard let start = line.chords.lazy.filter(isMarked).map(\.pos).min(), start < line.text.count else { return line }
        let rest = Array(line.text)[start...]
        guard rest.first?.isWhitespace == false else { return line }
        // Of a chord it stands right behind the last letter. What begins a word
        // is one: "Amin", "sus"; and so is the end of "Isus".
        let before = line.text.prefix(start).last
        guard rest.first == "[" || before.map({ !$0.isWhitespace }) ?? false, !(rest.starts(with: "sus") && "Ii".contains(before ?? " ")) else { return line }
        func cut(_ chord: SongChord) -> Substring? {
            guard let tag = chord.sym.firstIndex(of: "<"), tag > chord.sym.startIndex, !chord.sym[..<tag].contains("]") else { return nil }
            return chord.sym[..<tag].drop { $0 == "[" }
        }
        var line = line, names: [SongChord] = [], place = rest.startIndex
        while place < rest.endIndex {
            guard !"[] ".contains(rest[place]) else { place += 1; continue }
            var end = place + 1
            while end < rest.endIndex, !"[] ".contains(rest[end]), !("A"..."G").contains(rest[end]) || rest[end - 1] == "/", !line.chords.contains(where: { $0.pos == end && cut($0) != nil }) { end += 1 }
            let name = String(rest[place..<end]), isWhole = ("A"..."G").contains(rest[place])
            if let first = line.chords.lastIndex(where: { chord in chord.pos == place && cut(chord).map { (!isWhole || $0.last == "/") && ChordLine.isChord($0 + name) } ?? false }), let begun = cut(line.chords[first]) {
                line.chords[first].sym = begun + name + line.chords[first].sym.drop { $0 != "<" }
            } else if isWhole, ChordLine.isChord(name) {
                names.append(SongChord(sym: name, pos: place))
            } else { return line }
            place = end
        }
        for name in names { line.chords.insert(name, at: line.chords.firstIndex { $0.pos > name.pos } ?? line.chords.endIndex) }
        for place in line.chords.indices { line.chords[place].pos = min(line.chords[place].pos, start) }
        line.text = String(line.text.prefix(start))
        return line
    }

    /// "G]<div class="chord">D/F#" is a G and a D/F#, "[Am7" an Am7: what the
    /// reader of a page took for the name of one.
    static func chords(_ chord: SongChord) -> [SongChord] {
        guard isMarked(chord) else { return [chord] }
        let isCut = chord.sym.contains("<")
        return chord.sym.replacing(#/<[^>]*>?/#, with: "]").split { "[]".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { name in
            // Of an "Asus" before a tag the last two letters are missing.
            SongChord(sym: isCut && name.count == 2 && name.hasSuffix("s") ? name + "us" : name, pos: chord.pos)
        }
    }

    private static func isMarked(_ chord: SongChord) -> Bool { chord.sym.utf8.contains { $0 == UInt8(ascii: "<") || $0 == UInt8(ascii: "[") || $0 == UInt8(ascii: "]") } }

    /// Whether the lines of a part as they are kept may have what its words alone
    /// do not show: a line break in a line, or a tag in a chord.
    static func maySay(json: String) -> Bool { marksInJSON.contains(where: json.contains) }
    static let marksInJSON = ["\\n", "\\r", "\u{2028}", "\u{2029}", "<div", "\"sym\":\"["]

    // MARK: Lines

    private static func isProgram(_ text: String) -> Bool { text.contains("function(") && text.contains("{") }
    /// Of a line that is two: read from a page, or from a file with other line ends.
    static func hasBreak(_ text: String) -> Bool { text.contains(where: \.isNewline) }

    /// The lines of the parts of a song without it; nil where there is none.
    ///
    /// A bracket that was not closed ("[E]]") made an earlier version read the
    /// page to its end into that stanza: the other stanzas once more, and the
    /// programs of the page. All of it stands behind a line break in a line. What
    /// has neither a program nor the whole of another part is sung there, and of
    /// a part with one line, which a stanza may end with, two are asked for.
    ///
    /// `beforeNames`: "<b>Coro</b>" keeps its tags, which tell `PartNames` that
    /// it is the name of a part.
    static func takenOut(of parts: [[SongLine]], beforeNames: Bool = false) -> [[SongLine]]? {
        func clean(_ line: SongLine) -> SongLine? { beforeNames && line.text.contains("<") && PartNames.heading(line) != nil ? line : Self.clean(line) }
        guard parts.contains(where: { $0.contains { hasBreak($0.text) || $0.chords.contains(where: isMarked) || maySay($0.text) && clean($0) != $0 } }) else { return nil }
        let breaks = parts.map { $0.firstIndex { hasBreak($0.text) } }
        guard breaks.contains(where: { $0 != nil }) else { return parts.map { $0.compactMap(clean) } }
        func key(_ line: SongLine) -> String { SongText.letters(line.text) }
        let apart = zip(parts, breaks).map { lines, at -> (own: [SongLine], rest: [SongLine]) in
            guard let at else { return (lines, []) }
            let first = pieces(of: lines[at])
            return (Array(lines[..<at] + first.prefix(1)), Array(first.dropFirst()) + lines[(at + 1)...].flatMap(pieces))
        }
        let keys = apart.map { $0.own.map(key).filter { !$0.isEmpty } }, own = Set(keys.joined()), isPage = parts.contains { $0.contains { isProgram($0.text) } }
        return apart.indices.map { place in
            let part = apart[place], rest = part.rest.map(key).filter { !$0.isEmpty }
            let others = keys.indices.filter { $0 != place && !keys[$0].isEmpty }.map { keys[$0] }
            func isAt(_ start: Int, _ other: [String]) -> Bool { rest[start...].starts(with: other) }
            func isCopy(from start: Int) -> Bool {
                others.contains { one in
                    isAt(start, one) && (one.count > 1 || others.contains { $0 != one && isAt(start + one.count, $0) })
                }
            }
            let isLeft = rest.isEmpty || parts[place].contains { isProgram($0.text) } || (isPage || rest.allSatisfy(own.contains)) && rest.indices.contains(where: isCopy)
            guard isLeft else { return (part.own + part.rest).compactMap(clean) }
            var lines = part.own
            // The bracket itself.
            if !part.rest.isEmpty, let last = lines.indices.last {
                lines[last] = joined(lines[last])
                while lines[last].text.hasSuffix("]"), !lines[last].text.contains("[") { lines[last].text.removeLast() }
            }
            return lines.compactMap(clean)
        }
    }

    private static func pieces(of line: SongLine) -> [SongLine] {
        guard hasBreak(line.text) else { return [line] }
        var out: [SongLine] = [], start = 0
        for text in line.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let end = start + text.count, margin = text.prefix(while: \.isWhitespace).count
            let chords = line.chords.filter { $0.pos >= start && $0.pos <= end }.map { SongChord(sym: $0.sym, pos: max($0.pos - start - margin, 0)) }
            if !chords.isEmpty || margin < text.count {
                out.append(SongLine(text: text.trimmingCharacters(in: .whitespaces), chords: chords, translations: out.isEmpty ? line.translations : [:]))
            }
            start = end + 1
        }
        return out
    }

    /// nil for a line that was nothing else.
    private static func clean(_ line: SongLine) -> SongLine? {
        var line = joined(line)
        if line.chords.contains(where: isMarked) { line.chords = line.chords.flatMap(chords) }
        guard maySay(line.text) else { return line }
        guard !isProgram(line.text) else { return nil }
        // A chord stays over the letter it was over.
        if !line.chords.isEmpty {
            let text = line.text
            for place in line.chords.indices { line.chords[place].pos = words(String(text.prefix(line.chords[place].pos))).count }
        }
        line.text = words(line.text)
        while line.text.last == " " { line.text.removeLast() }
        return line.text.allSatisfy(\.isWhitespace) && line.chords.isEmpty ? nil : line
    }
}
