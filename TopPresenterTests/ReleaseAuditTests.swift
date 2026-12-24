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
import SwiftData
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

    private func version(_ content: String) -> SongImportVersion? {
        PlainTextSongImporter.parse(content: content, fallbackTitle: "x").versions.first
    }

    @Test func aHeadingInsideAParagraphBeginsASection() {
        let song = version("1. Rând unu\nRând doi\nR: Cor unu\nCor doi\n3. Rând trei")
        #expect(song?.sections.map(\.sectionKey) == ["v1", "c", "v3"])
        #expect(song?.sections[1].lines.map(\.text) == ["Cor unu", "Cor doi"])
        #expect(song?.sections[2].lines.map(\.text) == ["Rând trei"])
    }

    @Test func aHeadingAloneNamesTheParagraphAfterItOnlyOnce() {
        let song = version("Rând unu\n\nRefren:\n\nCor unu\n\nRând doi\n\nRefren\n\nRând trei")
        #expect(song?.sections.map(\.sectionKey) == ["v1", "c", "v2", "v3"], "the third verse was taken for the chorus")
        #expect(song?.arrangement == ["v1", "c", "v2", "c", "v3"])
    }

    @Test func chordsStandOverTheWordsAfterTheVerseNumber() {
        let song = version("   G     D\n1. Rând unu\nEm   C")
        #expect(song?.sections.first?.lines.map(\.text) == ["Rând unu", ""])
        #expect(song?.sections.first?.lines.first?.chords.map(\.pos) == [0, 6])
        #expect(song?.sections.first?.lines.last?.chords.map(\.sym) == ["Em", "C"], "chords with no words under them were dropped")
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

// MARK: - Orderings built from a rough pre-sort

/// `SongOrdering.order` sorts by a cheap key first and by the real comparison
/// second. The result has to be the one a single sort by `precedes` gives.
@Suite("Song ordering pre-sort")
struct SongOrderingPresortTests {
    private func entry(_ title: String, author: String = "", songbook: String = "", language: String = "ro",
                       modified: TimeInterval = 0) -> SongIndexEntry {
        SongIndexEntry(id: UUID(), title: title, author: author, language: language, songNumber: "",
                       songbookName: songbook, collectionID: nil, collectionName: "", versionCount: 1,
                       hasMedia: false, verified: false, modifiedDate: Date(timeIntervalSince1970: modified),
                       firstLine: "", blob: searchFold(title), songKey: title, sourceFormat: "",
                       webHost: "", foldedTitle: searchFold(title))
    }

    @Test func everyKeyGivesTheOrderOfASingleSort() {
        // Titles where a byte-wise order of the folded text and the
        // locale-aware order disagree: digits, punctuation, case, diacritics,
        // equal titles.
        let titles = ["Zidurile Ierihonului", "- Acolo unde nu-s furtuni", "10 000 de motive", "2 inimi",
                      "Țara mea", "tara mea", "Tara Mea", "Ăsta e harul", "asta e harul", "Isus", "isus",
                      "Isus!", "\"Calea\" Volumul 8", "(Glorious Ruins)", "Sfânt", "Sfant", "Șoaptă", "soapta",
                      "Imn 9", "Imn 10", "Imn 100", "", "Isus", "Ánima", "Über allem", "ñandú"]
        let authors = ["Nicolae Moldoveanu", "", "anonim", "Anonim", "Ștefan", "Stefan", "Émile", "emile"]
        let books = ["", "Cântările Evangheliei", "cantarile evangheliei", "Speranța", "10 imnuri", "2 imnuri"]
        let languages = ["ro", "en", "", "es", "RO"]
        var songs: [SongIndexEntry] = []
        for (i, title) in (titles + titles.reversed()).enumerated() {
            songs.append(entry(title, author: authors[i % authors.count], songbook: books[i % books.count],
                               language: languages[i % languages.count], modified: TimeInterval((i * 37) % 11)))
        }
        for key in SongSortKey.allCases {
            let single = Array(Int32(0) ..< Int32(songs.count)).sorted {
                SongOrdering.precedes($0, $1, in: songs, key: key)
            }
            #expect(SongOrdering.order(for: key, songs: songs) == single, "\(key)")
        }
    }

    /// „Isus e viu” belongs with the I and “- Rămâi cu noi” with the R, not
    /// before the A among the numbers.
    @Test func signsBeforeATitleDoNotCount() {
        let songs = ["Zori", "- Rămâi cu noi", "„Isus e viu”", "(Glorious Ruins)", "2 inimi", "Acolo", "…"].map { entry($0) }
        #expect(SongOrdering.order(for: .title, songs: songs).map { songs[Int($0)].title }.filter { $0 != "…" }
                == ["2 inimi", "Acolo", "(Glorious Ruins)", "„Isus e viu”", "- Rămâi cu noi", "Zori"])
        #expect(SongOrdering.sortable("…") == "…")
        #expect(SongOrdering.sortable("Țara") == "Țara")
        #expect(SongSweep.initialLetter("„Isus e viu”") == "I")
        #expect(SongSweep.initialLetter("- Ăsta e harul") == "A")
    }
}

// MARK: - A verse index asked for before the store is known

@Suite("Verse index requested early")
@MainActor
struct VerseIndexEarlyRequestTests {
    /// The window asks for the open Bible's verses on its first render, before
    /// `configure`. The request marked the module active and returned, and
    /// every later request for that module was skipped as already active.
    @Test func aRequestBeforeConfigureIsMadeOnceTheStoreArrives() async throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let module = BibleModule(name: "Test", abbreviation: "TST", sourceFormat: "test")
        context.insert(module)
        let book = BibleBook(name: "Ioan", bookNumber: 43, testament: "NT")
        book.module = module
        context.insert(book)
        let chapter = BibleChapter(chapterNumber: 3)
        chapter.book = book
        context.insert(chapter)
        let verse = BibleVerse(verseNumber: 16, text: "Fiindcă atât de mult a iubit Dumnezeu lumea")
        verse.chapter = chapter
        context.insert(verse)
        try context.save()
        let moduleID = module.id
        defer { VerseIndexCache.delete(moduleID: moduleID) }

        let index = SearchIndex()
        index.indexVerses(moduleID: moduleID)          // no store yet
        #expect(index.publishedVerseModuleID == nil)
        index.configure(container: container)
        for _ in 0..<200 where index.publishedVerseModuleID != moduleID {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(index.publishedVerseModuleID == moduleID)
        #expect(index.snapshot(verseModule: moduleID).verses.count == 1)

        // And a request repeated while nothing is published or on its way is
        // not skipped as "already active".
        index.indexVerses(moduleID: moduleID)
        #expect(index.publishedVerseModuleID == moduleID)
    }
}
