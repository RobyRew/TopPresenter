//
//  PlainTextSongImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 17/06/2026.
//
//  A song as anybody types it: stanzas with a blank line between them, some
//  with a heading („Refren:", "[Chorus]", "2."), some with chords above.
//

import Foundation

nonisolated final class PlainTextSongImporter: SongImporter {
    let format: SupportedSongFormat = .plainText

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { throw SongImportError.fileNotFound }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw SongImportError.emptyFile }
        guard let content = TextFileDecoding.decode(data) else {
            throw SongImportError.parsingFailed("Unreadable text encoding")
        }
        let song = Self.parse(content: content, fallbackTitle: fileURL.deletingPathExtension().lastPathComponent)
        guard song.versions.first?.sections.isEmpty == false else { throw SongImportError.noSongsFound }
        return song
    }

    static func parse(content: String, fallbackTitle: String) -> SongImportResult {
        // A line of spaces is a blank line too.
        var stanzas = TextFileDecoding.lines(content)
            .map { $0.replacingOccurrences(of: "\u{A0}", with: " ") }
            .split { $0.allSatisfy(\.isWhitespace) }.map(Array.init)

        // The title typed over the song is the title, not its first verse.
        if stanzas.count > 1, stanzas[0].count == 1, SongText.key(stanzas[0][0]) == SongText.key(fallbackTitle) { stanzas.removeFirst() }

        var outline = SongOutline(units(stanzas.map(songLines)))
        outline.returnToChorus()
        let version = SongImportVersion(name: "Original", source: "Plain Text", arrangement: outline.arrangement, sections: outline.sections)
        return SongImportResult(
            title: fallbackTitle.isEmpty ? "Untitled" : fallbackTitle, author: "", copyright: "", ccliNumber: "", key: "",
            tempo: "", songNumber: "", tags: "", verses: outline.verses, language: SongLanguage.guess(outline.text), versions: [version])
    }

    /// Paragraphs → the pieces of the song. A heading begins one also in the
    /// middle of a paragraph: „R:" under the lines of a verse left the chorus
    /// inside it.
    private static func units(_ paragraphs: [[SongLine]]) -> [SongOutline.Unit] {
        // "1." … are verse numbers when they start at 1; „7. …" alone is a list
        // item or a date.
        let numbersVerses = paragraphs.contains { $0.contains { SongHeading($0.text).map { $0.kind == nil && $0.number == 1 } == true } }
        var units: [SongOutline.Unit] = []
        var open: SongOutline.Unit?
        var verse = 0
        func close() {
            if let unit = open { units.append(unit) }
            open = nil
        }
        /// Songs skip a number now and then, or leave the first verse without.
        func isVerseNumber(_ number: Int, startsParagraph: Bool) -> Bool {
            numbersVerses && (startsParagraph || (verse + 1...verse + 3).contains(number))
        }
        for paragraph in paragraphs {
            for (index, line) in paragraph.enumerated() {
                guard let heading = SongHeading(line.text),
                      heading.kind != nil || heading.number.map({ isVerseNumber($0, startsParagraph: index == 0) }) == true else {
                    if open == nil { open = SongOutline.Unit(lines: []) }
                    open?.lines.append(line)
                    continue
                }
                close()
                let kind = heading.kind ?? .verse
                if kind == .verse, let number = heading.number { verse = number }
                var unit = SongOutline.Unit(lines: [])
                (unit.kind, unit.number, unit.part, unit.repeats) = (kind, heading.number, heading.part, heading.repeats)
                (unit.isVariant, unit.isAgain) = (heading.isVariant, heading.isAgain)
                if !heading.rest.isEmpty {
                    let cut = line.text.count - heading.rest.count
                    unit.lines = [SongLine(text: heading.rest, chords: line.chords.map { SongChord(sym: $0.sym, pos: max($0.pos - cut, 0)) })]
                }
                open = unit
            }
            // „Refren:" in a paragraph of its own: the words are in the next one,
            // unless they have been given already and it asks for them again.
            if let unit = open, unit.lines.isEmpty,
               !units.contains(where: { $0.kind == unit.kind && !$0.lines.isEmpty && (unit.number == nil || $0.number == unit.number) }) { continue }
            close()
        }
        close()
        return units
    }

    /// "2. Cm  Fm  G", "Refren: G D Em": the name of a part, and the chords of
    /// the line below it at their columns. Read as words, they were projected.
    private static func chordsBehindHeading(_ line: String) -> (name: String, chords: [SongChord])? {
        guard let heading = SongHeading(line.trimmingCharacters(in: .whitespaces)), !heading.rest.isEmpty,
              let range = line.range(of: heading.rest, options: .backwards),
              let chords = ChordLine.read(heading.rest), chords.count > 1 else { return nil }
        let name = line[..<range.lowerBound]
        return (name.trimmingCharacters(in: .whitespaces), chords.map { SongChord(sym: $0.sym, pos: $0.pos + name.count) })
    }

    /// Puts a line of chords over the line of words below it.
    private static func songLines(_ lines: [String]) -> [SongLine] {
        var out: [SongLine] = []
        var chords: [SongChord] = []
        /// Chords with no words under them: an intro, or the end of a verse.
        func flush() {
            if !chords.isEmpty { out.append(SongLine(text: "", chords: chords)) }
            chords = []
        }
        for line in lines {
            if let read = ChordLine.read(line) { flush(); chords = read; continue }
            if let (name, read) = chordsBehindHeading(line) {
                flush()
                out.append(SongLine(text: name))
                chords = read
                continue
            }
            let leading = ChordLine.opened(line).prefix(while: \.isWhitespace).count
            let words = line.trimmingCharacters(in: .whitespaces)
            out.append(SongLine(text: words, chords: chords.map {
                SongChord(sym: $0.sym, pos: min(max($0.pos - leading, 0), words.count))
            }))
            chords = []
        }
        flush()
        return out
    }
}
