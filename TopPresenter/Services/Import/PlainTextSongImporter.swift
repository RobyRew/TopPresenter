//
//  PlainTextSongImporter.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 17/06/2026.
//

import Foundation

/// Importer for plain-text songs (.txt): blank-line-separated stanzas become sections.
/// A stanza whose first line is a bracketed/keyword label (e.g. "[Chorus]", "Refren:")
/// is typed accordingly; everything else is a verse.
nonisolated final class PlainTextSongImporter: SongImporter {
    let format: SupportedSongFormat = .plainText

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw SongImportError.fileNotFound
        }
        let data = try Data(contentsOf: fileURL)
        guard !data.isEmpty else { throw SongImportError.emptyFile }
        guard let content = TextFileDecoding.decode(data) else {
            throw SongImportError.parsingFailed("Unreadable text encoding")
        }
        return Self.parse(content: content, fallbackTitle: fileURL.deletingPathExtension().lastPathComponent)
    }

    static func parse(content: String, fallbackTitle: String) -> SongImportResult {
        // Stanzas are separated by a blank line, and a line holding only
        // spaces or tabs is blank too: such lines used to merge two stanzas.
        let lines = TextFileDecoding.lines(content)
        var blocks: [String] = []
        var current: [String] = []
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !current.isEmpty { blocks.append(Self.block(current)); current = [] }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { blocks.append(Self.block(current)) }

        var sections: [SongImportSection] = []
        var counters: [String: Int] = [:]

        for block in blocks {
            var lines = block.components(separatedBy: "\n")
            var type = "verse"
            var explicitLabel = ""

            if let first = lines.first, let detected = detectLabel(first) {
                type = detected.type
                explicitLabel = detected.label
                lines.removeFirst()
            }
            let songLines = lines
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }
                .filter { !$0.isEmpty }
                .map { SongLine(text: $0) }
            guard !songLines.isEmpty else { continue }

            let n = (counters[type] ?? 0) + 1
            counters[type] = n
            let (key, label) = keyAndLabel(type: type, n: n, explicit: explicitLabel)
            sections.append(SongImportSection(sectionKey: key, type: type, label: label, order: sections.count, lines: songLines))
        }

        let version = SongImportVersion(name: "Original", source: "Plain Text", sections: sections)
        let title = fallbackTitle.isEmpty ? "Untitled" : fallbackTitle

        return SongImportResult(
            title: title, author: "", copyright: "", ccliNumber: "", key: "", tempo: "",
            songNumber: "", tags: "", verses: [], versions: [version]
        )
    }

    private static func block(_ lines: [String]) -> String {
        lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func detectLabel(_ raw: String) -> (type: String, label: String)? {
        var s = raw.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        // Strip [ ] or trailing :
        if s.hasPrefix("["), s.hasSuffix("]") { s = String(s.dropFirst().dropLast()) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        // A label is a label WORD, optionally numbered — nothing else on the line.
        // Matching by prefix ate real first lines: „Preamărit să fie Domnul"
        // became a pre-chorus marker and „Coroana vieții" a chorus marker, and
        // the line itself was dropped.
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        //
        // After the word and its number a repeat marker may follow („Refren x2",
        // „Chorus (bis)", „Verse 1 (2x)") and a full stop or colon. Requiring
        // the bare word left those headings in the stanza as its first lyric
        // line, on the projector, and typed the stanza as a verse.
        let labelPattern = /(refren|chorus|cor|punte|bridge|pre[- ]?refren|pre[- ]?chorus|strofa|verse|vers|v\.?|final|ending)\s*\.?\s*(\d+)?\s*[.:]?\s*(\(?\s*(x\s*\d+|\d+\s*x|bis)\s*\)?)?\s*[.:]?/
        guard let match = folded.wholeMatch(of: labelPattern) else { return nil }
        let word = String(match.1)
        if word.hasPrefix("pre") { return ("prechorus", "Pre-Chorus") }
        switch word {
        case "refren", "chorus", "cor": return ("chorus", "Chorus")
        case "punte", "bridge": return ("bridge", "Bridge")
        case "final", "ending": return ("ending", "Ending")
        default: return ("verse", s)
        }
    }


    private static func keyAndLabel(type: String, n: Int, explicit: String) -> (String, String) {
        switch type {
        case "chorus": return (n == 1 ? "c" : "c\(n)", explicit.isEmpty ? (n == 1 ? "Chorus" : "Chorus \(n)") : explicit)
        case "bridge": return ("b\(n)", explicit.isEmpty ? "Bridge" : explicit)
        case "prechorus": return ("p\(n)", "Pre-Chorus")
        case "ending": return ("e", "Ending")
        default: return ("v\(n)", explicit.isEmpty ? "Verse \(n)" : explicit)
        }
    }
}
