//
//  SearchTests.swift
//  TopPresenterTests
//
//  The search index, the palette and what Spotlight is told.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - Search Index Tests (token inverted index + folding)

struct SearchIndexTests {
    @Test func tokenIndexPrefixMatchAndIntersection() {
        let blobs = [
            searchFold("Măreț ești Tu Doamne mare"),      // 0
            searchFold("Ce mare ești Tu Isuse"),           // 1
            searchFold("Aleluia cântați Domnului"),        // 2
        ]
        let idx = TokenIndex.build(blobs: blobs)

        // Prefix match, diacritic-insensitive.
        #expect(idx.candidates(prefix: "mare") == Set([0, 1]))
        #expect(idx.candidates(prefix: "mar") == Set([0, 1]))       // "maret" + "mare"
        // Multi-token AND.
        #expect(idx.match(queryTokens: ["mare", "isuse"]) == Set([1]))
        #expect(idx.match(queryTokens: ["mare", "aleluia"])?.isEmpty == true)
        // Empty query → nil (no filter).
        #expect(idx.match(queryTokens: []) == nil)
        // Diacritic query folds the same way.
        #expect(searchTokens("Cântați") == ["cantati"])
        #expect(idx.match(queryTokens: searchTokens("cântați")) == Set([2]))
    }
}

// MARK: - Palette Search Tests (typo tolerance + verse token search)

struct PaletteSearchTests {
    private func song(_ title: String, author: String = "", lyrics: String = "") -> SongIndexEntry {
        SongIndexEntry(id: UUID(), title: title, author: author, language: "", songNumber: "",
                       songbookName: "", collectionID: nil, collectionName: "", versionCount: 1,
                       hasMedia: false, verified: false, modifiedDate: .now,
                       firstLine: "", blob: searchFold("\(title) \(author) \(lyrics)"),
                       songKey: HistoryStore.songKey(ccli: "", title: title, source: ""),
                       sourceFormat: "", webHost: "", foldedTitle: searchFold(title))
    }

    private func verse(_ book: Int, _ bookName: String, _ chapter: Int, _ v: Int,
                       _ text: String, moduleID: UUID = UUID()) -> VerseIndexEntry {
        VerseIndexEntry(moduleID: moduleID, bookNumber: book, bookName: bookName,
                        chapter: chapter, verse: v, text: text, folded: searchFold(text))
    }

    private func snapshot(songs: [SongIndexEntry] = [], verses: [VerseIndexEntry] = [],
                          books: [BookIndexEntry] = [],
                          presentCounts: [String: Int] = [:]) -> PaletteSnapshot {
        PaletteSnapshot(songs: songs,
                        songTokens: TokenIndex.build(blobs: songs.map(\.blob)),
                        verses: verses,
                        verseTokens: TokenIndex.build(blobs: verses.map(\.folded)),
                        media: [], sessions: [], books: books,
                        presentCounts: presentCounts,
                        priority: SongPriorityRules(isEnabled: false), ranks: [])
    }

    @Test func fuzzyPrefixToleratesTypos() {
        let idx = TokenIndex.build(blobs: [searchFold("Amazing grace how sweet the sound")])
        // No exact prefix for the typo…
        #expect(idx.candidates(prefix: "amaizng").isEmpty)
        // …but the fuzzy fallback finds it (transposition = 2 edits).
        #expect(idx.fuzzyCandidates(token: "amaizng", maxDistance: 2) == Set([0]))
        #expect(idx.fuzzyCandidates(token: "grce", maxDistance: 1) == Set([0]))
        // Distance policy: short tokens never fuzz.
        #expect(TokenIndex.fuzzyDistance(for: "hai") == 0)
        #expect(TokenIndex.fuzzyDistance(for: "grace") == 1)
        #expect(TokenIndex.fuzzyDistance(for: "amazing") == 2)
    }

    @Test func paletteSearchFindsSongsDespiteTypos() {
        let s = snapshot(songs: [song("Amazing Grace"), song("Mărire Ție"), song("Ce mare ești Tu")])
        #expect(PaletteSearch.run("amazing", in: s).songsByTitle.first?.title == "Amazing Grace")
        // One typo'd token + one clean token still AND-match (typo'd tokens
        // can't be verified against the title, so they land in the content bucket).
        let typo = PaletteSearch.run("amaizng grace", in: s)
        #expect((typo.songsByTitle + typo.songsByContent).first?.title == "Amazing Grace")
        // Typo over a diacritic word.
        let dia = PaletteSearch.run("marrire", in: s)
        #expect((dia.songsByTitle + dia.songsByContent).first?.title == "Mărire Ție")
        // Nonsense stays empty.
        let none = PaletteSearch.run("xyzzyq", in: s)
        #expect(none.songsByTitle.isEmpty && none.songsByContent.isEmpty)
    }

    @Test func titleMatchesRankAboveLyricsMatches() {
        let s = snapshot(songs: [
            song("Isus e viu"),
            song("Cântare de laudă", lyrics: "isus este domn peste toate"),
        ])
        let hits = PaletteSearch.run("isus", in: s)
        #expect(hits.songsByTitle.map(\.title) == ["Isus e viu"])
        #expect(hits.songsByContent.map(\.title) == ["Cântare de laudă"])
    }

    @Test func numericTokensMatchExactlyNotByPrefix() {
        let s = snapshot(songs: [
            song("Cântare specială", lyrics: "cum spune in matei 28 19 mergeti"),
            song("Cântarea 5"),
        ])
        // "matei 1 2" must NOT match a song quoting Matei 28:19 (1⊄19, 2⊄28).
        let wrong = PaletteSearch.run("matei 1 2", in: s)
        #expect(wrong.songsByTitle.isEmpty && wrong.songsByContent.isEmpty)
        // The exact numbers DO match.
        let right = PaletteSearch.run("matei 28 19", in: s)
        #expect((right.songsByTitle + right.songsByContent).count == 1)
        // Single digits are indexed and match exactly.
        #expect(PaletteSearch.run("cantarea 5", in: s).songsByTitle.first?.title == "Cântarea 5")
        // Numbers never fuzz: "12" must not drift to anything.
        let idx = TokenIndex.build(blobs: ["psalm 121"])
        #expect(PaletteSearch.matchTokens(["psalm", "12"], index: idx)?.isEmpty == true)
    }

    @Test func verseTokenSearchFindsPhrasesAndTypos() {
        let verses = [
            verse(1, "Geneza", 1, 1, "La început, Dumnezeu a făcut cerurile și pământul."),
            verse(43, "Ioan", 3, 16, "Fiindcă atât de mult a iubit Dumnezeu lumea"),
        ]
        let s = snapshot(verses: verses)
        // Whole phrase ranks first.
        #expect(PaletteSearch.run("facut cerurile", in: s).verses.first?.bookNumber == 1)
        // Typo'd verse word still matches via fuzzy.
        #expect(PaletteSearch.run("ceruriel", in: s).verses.count == 1)
        // Both verses share "dumnezeu"; the total travels with the hits.
        let both = PaletteSearch.run("dumnezeu", in: s)
        #expect(both.verses.count == 2)
        #expect(both.versesTotal == 2)
    }

    private var romanianBooks: [BookIndexEntry] {
        let mod = UUID()
        return [
            .init(moduleID: mod, bookNumber: 40, name: "Matei", folded: "matei",
                  abbreviationFolded: "mt", chapterCount: 28),
            .init(moduleID: mod, bookNumber: 44, name: "Faptele Apostolilor", folded: "faptele apostolilor",
                  abbreviationFolded: "fa", chapterCount: 28),
            .init(moduleID: mod, bookNumber: 48, name: "Galateni", folded: "galateni",
                  abbreviationFolded: "gal", chapterCount: 6),
            .init(moduleID: mod, bookNumber: 22, name: "Cântarea Cântărilor", folded: "cantarea cantarilor",
                  abbreviationFolded: "cant", chapterCount: 8),
        ]
    }

    @Test func bookHintResolvesAnyTokenPosition() {
        let books = romanianBooks
        // Book word in ANY position, remaining tokens = the text query.
        let hint1 = PaletteSearch.bookHint(tokens: ["isus", "fapte"], books: books)
        #expect(hint1?.book.bookNumber == 44)
        #expect(hint1?.remaining == ["isus"])
        let hint2 = PaletteSearch.bookHint(tokens: ["fapte", "isus"], books: books)
        #expect(hint2?.book.bookNumber == 44)
        #expect(hint2?.remaining == ["isus"])
        // "galile" is Galileea (text), not Galateni — no prefix match, no hint.
        #expect(PaletteSearch.bookHint(tokens: ["isus", "galile"], books: books) == nil)
        // All-numeric remainder is a REFERENCE — parser owns it, no hint.
        #expect(PaletteSearch.bookHint(tokens: ["matei", "1", "2"], books: books) == nil)
        // Single token = no hint (nothing left to search).
        #expect(PaletteSearch.bookHint(tokens: ["fapte"], books: books) == nil)
    }

    @Test func bookScopedVersesRankAboveGlobalMatches() {
        let verses = [
            // Luca-style verse containing BOTH words as text (global match).
            verse(42, "Luca", 24, 19, "Ce s-a întâmplat cu Isus, prooroc puternic în fapte și cuvinte"),
            // Verse IN Faptele Apostolilor containing doar "isus" (scoped match).
            verse(44, "Faptele Apostolilor", 1, 1, "Teofile, am vorbit despre tot ce a început Isus să facă"),
        ]
        let s = snapshot(verses: verses, books: romanianBooks)
        let hits = PaletteSearch.run("isus fapte", in: s).verses
        // Faptele verse first (book-scoped), the Luca text match after.
        #expect(hits.first?.bookNumber == 44)
        #expect(hits.count == 2)
    }

    @Test func globalVerseFillSpreadsAcrossBooksThenRelaxes() {
        let verses = [
            verse(40, "Matei", 1, 1, "Isus unu"),
            verse(40, "Matei", 1, 2, "Isus doi"),
            verse(40, "Matei", 1, 3, "Isus trei"),
            verse(41, "Marcu", 1, 1, "Isus la Marcu"),
        ]
        let s = snapshot(verses: verses)
        let r = PaletteSearch.run("isus", in: s)
        // Diversity first (max 2/book), then relaxed fill keeps everything reachable.
        #expect(r.verses.map(\.bookNumber) == [40, 40, 41, 40])
        #expect(r.versesTotal == 4)
    }

    @Test func popularSongsRankFirstWithinBucket() {
        let a = song("Isus e viu")
        let b = song("Isus, Numele minunat")
        let s = snapshot(songs: [a, b],
                         presentCounts: [b.songKey: 12])
        // Alphabetical would put A first — popularity boosts B.
        #expect(PaletteSearch.run("isus", in: s).songsByTitle.map(\.title)
                == ["Isus, Numele minunat", "Isus e viu"])
    }

    @Test func bareBookQueryOffersTheBook() {
        let books = romanianBooks + [.init(moduleID: UUID(), bookNumber: 66, name: "Apocalipsa",
                                           folded: "apocalipsa", abbreviationFolded: "ap",
                                           chapterCount: 22)]
        let s = snapshot(books: books)
        // "apocal" / "apocalipsa" were dead ends — now they open the book.
        let partial = PaletteSearch.run("apocal", in: s)
        #expect(partial.reference?.isBookOnly == true)
        #expect(partial.reference?.bookNumber == 66)
        #expect(!partial.isEmpty)
        #expect(PaletteSearch.run("apocalipsa", in: s).reference?.bookNumber == 66)
    }
}

// MARK: - Search Index Builder Order Tests

@MainActor struct SearchIndexBuilderOrderTests {
    /// Relationship arrays are unordered — the verse index must come out in
    /// canonical Bible order regardless of insertion order.
    @Test func verseIndexIsCanonicallyOrdered() async throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let context = ModelContext(container)
        let module = BibleModule(name: "Test", abbreviation: "TST", sourceFormat: "test")
        context.insert(module)
        let book = BibleBook(name: "Matei", bookNumber: 40, testament: "NT")
        book.module = module
        context.insert(book)
        // Chapters and verses inserted deliberately OUT of order.
        for chapterNumber in [2, 1] {
            let chapter = BibleChapter(chapterNumber: chapterNumber)
            chapter.book = book
            context.insert(chapter)
            for verseNumber in [3, 1, 2] {
                let verse = BibleVerse(verseNumber: verseNumber, text: "c\(chapterNumber) v\(verseNumber)")
                verse.chapter = chapter
                context.insert(verse)
            }
        }
        try context.save()

        let builder = SearchIndexBuilder(modelContainer: container)
        let payload = await builder.buildVerses(moduleID: module.id)
        #expect(payload.verses.map { "\($0.chapter):\($0.verse)" }
                == ["1:1", "1:2", "1:3", "2:1", "2:2", "2:3"])
    }
}

// MARK: - Palette Highlight Tests

@MainActor
struct PaletteHighlightTests {
    @Test func highlightsDiacriticInsensitiveRanges() {
        let attr = paletteHighlight("Mărire Ție, Doamne", tokens: ["marire"],
                                    highlightFont: .body.bold())
        let colored = attr.runs.filter { $0.foregroundColor != nil }
        #expect(colored.count == 1)
        if let run = colored.first {
            #expect(String(attr.characters[run.range]) == "Mărire")
        }
    }
}

// MARK: - Spotlight Identifier Tests

struct SpotlightIdentifierTests {
    @Test func parsesKnownKindsAndRejectsJunk() {
        let id = UUID()
        let song = SpotlightIndexer.parse(identifier: "song:\(id.uuidString)")
        #expect(song?.kind == "song")
        #expect(song?.id == id)
        let session = SpotlightIndexer.parse(identifier: "session:\(id.uuidString)")
        #expect(session?.kind == "session")
        #expect(SpotlightIndexer.parse(identifier: "media:\(id.uuidString)") == nil)
        #expect(SpotlightIndexer.parse(identifier: "song:not-a-uuid") == nil)
        #expect(SpotlightIndexer.parse(identifier: "garbage") == nil)
    }
}

// MARK: - Book abbreviations (compact grid + narrow columns)
//
// Most modules carry no `abbreviation` — the field exists only when the source
// format had one — so the compact views cannot depend on it and derive a label
// instead. What matters is that derived labels stay DISTINCT: an abbreviation
// that collides is worse than a truncation, because it looks authoritative.

struct BookAbbreviationTests {

    @Test func aDerivedAbbreviationKeepsItsOrdinal() {
        // 1/2 Samuel, 1/2 Împărați, 1/2/3 Ioan all share a stem. Dropping the
        // ordinal would render them identically in the grid.
        #expect(BibleBook.deriveAbbreviation(from: "1 Împărați") == "1Împ")
        #expect(BibleBook.deriveAbbreviation(from: "2 Împărați") == "2Împ")
        #expect(BibleBook.deriveAbbreviation(from: "1 Samuel") == "1Sam")
        #expect(BibleBook.deriveAbbreviation(from: "2 Samuel") == "2Sam")
        #expect(BibleBook.deriveAbbreviation(from: "1 Ioan") == "1Ioa")
        #expect(BibleBook.deriveAbbreviation(from: "3 Ioan") == "3Ioa")
    }

    @Test func ordinalBooksStayDistinctFromEachOther() {
        let names = ["1 Împărați", "2 Împărați", "1 Cronici", "2 Cronici",
                     "1 Samuel", "2 Samuel", "1 Ioan", "2 Ioan", "3 Ioan",
                     "1 Corinteni", "2 Corinteni", "1 Petru", "2 Petru",
                     "1 Tesaloniceni", "2 Tesaloniceni", "1 Timotei", "2 Timotei"]
        let derived = names.map { BibleBook.deriveAbbreviation(from: $0) }
        #expect(Set(derived).count == names.count, "two books abbreviate the same: \(derived)")
    }

    @Test func aSingleWordBookUsesItsOwnStem() {
        #expect(BibleBook.deriveAbbreviation(from: "Geneza") == "Gene")
        #expect(BibleBook.deriveAbbreviation(from: "Exodul") == "Exod")
        #expect(BibleBook.deriveAbbreviation(from: "Apocalipsa") == "Apoc")
    }

    @Test func aMultiWordBookAbbreviatesOnItsLastWord() {
        // "Cântarea Cântărilor" and "Faptele Apostolilor" are the two that blow
        // out the grid; the distinguishing word is the last one.
        #expect(BibleBook.deriveAbbreviation(from: "Cântarea Cântărilor") == "Cânt")
        #expect(BibleBook.deriveAbbreviation(from: "Faptele Apostolilor") == "Apos")
    }

    @Test func aShortNameIsLeftAlone() {
        // Shorter than the stem length: prefix() must not pad or crash.
        #expect(BibleBook.deriveAbbreviation(from: "Iov") == "Iov")
        #expect(BibleBook.deriveAbbreviation(from: "Ezra") == "Ezra")
        #expect(BibleBook.deriveAbbreviation(from: "") == "")
    }

    @Test func aModuleSuppliedAbbreviationWins() {
        // When the source format DID carry one, it is authoritative — the
        // translator's own short form beats anything derived from the name.
        // Language is explicit: the abbreviation has to match the name shown
        // beside it, so it only wins while the module's own name is displayed.
        let book = BibleBook(name: "Cântarea Cântărilor", bookNumber: 22,
                             testament: "OT", abbreviation: "Cânt.C")
        #expect(book.displayAbbreviation(language: "ro") == "Cânt.C")

        let untagged = BibleBook(name: "Cântarea Cântărilor", bookNumber: 22, testament: "OT")
        #expect(untagged.displayAbbreviation(language: "ro") == "Cânt")
        // A name no table has: made from its words.
        let unknown = BibleBook(name: "Cartea Jubileelor", bookNumber: 90, testament: "OT")
        #expect(unknown.displayAbbreviation(language: "ro") == "Jubi")
    }

    @Test func aBlankAbbreviationFallsBackRatherThanShowingNothing() {
        // Some importers write "" or "   " into the field; an empty grid cell
        // would be worse than a derived label.
        let book = BibleBook(name: "Geneza", bookNumber: 1, testament: "OT", abbreviation: "   ")
        #expect(book.displayAbbreviation(language: "ro") == "Gen")
    }

    @Test func aTranslationAbbreviationIsDroppedWhenTheNameIsLocalized() {
        // „Cânt.C" beside "Song of Solomon" is a mismatch the operator has to
        // decode; the short form of that language matches the name above it.
        let book = BibleBook(name: "Cântarea Cântărilor", bookNumber: 22,
                             testament: "OT", abbreviation: "Cânt.C")
        #expect(book.displayAbbreviation(language: "en") == "Song")
    }

    @Test func anAbbreviationThatStillFitsTheLocalizedNameIsKept() {
        // The published KJV module names its books in Romanian but abbreviates
        // them "Gen", "Ex", "1Sam" — which read perfectly beside the English
        // names, and beat anything derived.
        let genesis = BibleBook(name: "Geneza", bookNumber: 1, testament: "OT",
                                abbreviation: "Gen")
        #expect(genesis.displayAbbreviation(language: "en") == "Gen")

        // Dots and spaces fold away, so an ordinal short form still fits.
        let samuel = BibleBook(name: "1 Samuel", bookNumber: 9, testament: "OT",
                               abbreviation: "1Sam")
        #expect(samuel.displayAbbreviation(language: "en") == "1Sam")

        // A short form from the other language does not fit and is dropped.
        let facerea = BibleBook(name: "Geneza", bookNumber: 1, testament: "OT",
                                abbreviation: "Fac")
        #expect(facerea.displayAbbreviation(language: "en") == "Gen")
    }

    @Test func germanOrdinalsKeepTheirNumber() {
        // Without stripping the ordinal's dot, 1.–5. Mose all abbreviated to
        // "Mose" — five identical cells in the grid.
        #expect(BibleBook.deriveAbbreviation(from: "1. Mose") == "1Mos")
        #expect(BibleBook.deriveAbbreviation(from: "2. Korinther") == "2Kor")
        #expect(BibleBook.deriveAbbreviation(from: "1 Ioan") == "1Ioa")
    }
}
