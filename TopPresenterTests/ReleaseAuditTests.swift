//
//  ReleaseAuditTests.swift
//  TopPresenterTests
//
//  Cases from the review of everything changed since 1.0.1-beta.1: text
//  encodings, plain-text headings, OpenSong line order and chord columns,
//  priority rules that rank alike.
//

import Testing
import Foundation
@testable import TopPresenter

@Suite("Text decoding — the ANSI code page follows the bytes")
struct AnsiCodePageTests {
    @Test func spanishIsReadAsWestern() throws {
        let text = "Señor, ¿quién podrá? Què faré"
        let data = try #require(text.data(using: .windowsCP1252))
        #expect(TextFileDecoding.decode(data) == text, "read as Windows-1250: Seńor, żquién…")
    }

    @Test func romanianIsReadAsCentralEuropean() throws {
        // ş ţ ă as Windows-1250 stores them (cedilla forms).
        let text = "\u{0162}ine-m\u{0103}, Isuse, l\u{00E2}ng\u{0103} Tine \u{015F}i m\u{0103} poart\u{0103}"
        let data = try #require(text.data(using: .windowsCP1250))
        #expect(TextFileDecoding.decode(data) == text)
    }

    @Test func aSpanishOrdinalIsNotARomanianLetter() throws {
        let text = "Salmo 1º del Señor"
        let data = try #require(text.data(using: .windowsCP1252))
        #expect(TextFileDecoding.decode(data) == text)
    }
}

@Suite("Plain text — headings with repeat markers")
struct PlainTextHeadingTests {
    @Test func repeatMarkersAndFullStopsAreStillHeadings() {
        let content = "Refren x2\nLinia unu\n\nStrofa 1.\nLinia doi\n\nChorus (bis)\nLinia trei\n\nPre Chorus\nLinia patru"
        let sections = PlainTextSongImporter.parse(content: content, fallbackTitle: "x").versions.first?.sections ?? []
        let lines = sections.flatMap(\.lines).map(\.text)
        #expect(!lines.contains("Refren x2"), "the heading was projected as the first lyric line")
        #expect(!lines.contains("Strofa 1."))
        #expect(!lines.contains("Chorus (bis)"))
        #expect(!lines.contains("Pre Chorus"))
        #expect(sections.first?.type == "chorus")
        #expect(sections.contains { $0.type == "prechorus" })
    }

    @Test func aLyricLineThatStartsLikeAHeadingStaysALyric() {
        let content = "Preamărit să fie Domnul\nCoroana vieții"
        let sections = PlainTextSongImporter.parse(content: content, fallbackTitle: "x").versions.first?.sections ?? []
        #expect(sections.flatMap(\.lines).map(\.text).contains("Coroana vieții"))
    }
}

@Suite("OpenSong — line order and chord columns")
struct OpenSongLineTests {
    private func sections(_ lyrics: String) async throws -> [SongImportSection] {
        let xml = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<song><title>Test</title>\n<lyrics>\(lyrics)</lyrics></song>"
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).xml")
        try Data(xml.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try await OpenSongImporter().parse(fileURL: url).versions.first?.sections ?? []
    }

    @Test func aLineStartingWithADigitStaysWhereItIs() async throws {
        let result = try await sections("[V1]\n Am stat in mormant\n3 zile am plans\n Dar Domnul a venit\n")
        #expect(result.count == 1, "one digit-led line is not a set of numbered verses")
        #expect(result.first?.lines.map(\.text) == ["Am stat in mormant", "3 zile am plans", "Dar Domnul a venit"],
                "the digit-led line was moved to the end of the section")
    }

    @Test func numbersThatAreNotOneTwoThreeAreLyrics() async throws {
        let result = try await sections("[V1]\n3 zile am plans\n7 ani am asteptat\n")
        #expect(result.count == 1)
        #expect(result.first?.lines.map(\.text) == ["3 zile am plans", "7 ani am asteptat"])
    }

    @Test func chordsFollowTheirSyllablesPastUnderscores() async throws {
        // G stands over the I of "Lo___rd I lift" (column 8 as typed).
        let result = try await sections("[V1]\n.C       G\n Lo___rd I lift\n")
        let line = try #require(result.first?.lines.first)
        #expect(line.text == "Lord I lift")
        #expect(line.chords.map(\.sym) == ["C", "G"])
        #expect(line.chords.last?.pos == 5, "the chord kept its typed column and sat three letters late")
    }

    @Test func aBrokenLineKeepsItsChords() async throws {
        // G stands over the s of "second" (column 13 as typed, after the break at 11).
        let result = try await sections("[V1]\n.C            G\n First part | second part\n")
        let lines = result.first?.lines ?? []
        #expect(lines.map(\.text) == ["First part", "second part"])
        #expect(lines.first?.chords.map(\.sym) == ["C"])
        #expect(lines.last?.chords.map(\.sym) == ["G"], "a line with | lost every chord")
    }
}

@Suite("Song priority — rules that rank alike")
struct PriorityRankAlikeTests {
    @Test func aBandsNameDoesNotChangeTheRanking() {
        let a = SongPriorityRules(isEnabled: true, bands: [SongPriorityBand(name: "Hymnal", facet: .songbook)])
        var b = a
        b.bands[0].name = "Hymnals"
        #expect(a != b)
        #expect(a.ranksLike(b), "every letter typed into a band's name re-ranked the library")
        b.bands[0].values = ["Cântările Evangheliei"]
        #expect(!a.ranksLike(b))
        var c = a
        c.bands.append(SongPriorityBand(name: "Off", facet: .author, isEnabled: false))
        #expect(a.ranksLike(c), "a disabled band ranks nothing")
    }
}
