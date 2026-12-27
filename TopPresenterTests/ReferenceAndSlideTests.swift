//
//  ReferenceAndSlideTests.swift
//  TopPresenterTests
//
//  Names of books, references and the texts filled into slides.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - Book Names In The App's Language

/// A module carries the book names its source file used. The library has to read
/// in the operator's language whatever translation is loaded — and must never
/// rename a book it cannot positively identify.
struct BibleBookLocalizationTests {

    @Test func everyLanguageHasAllSixtySixBooks() {
        for language in ["en", "ro", "es", "fr", "de", "ru"] {
            #expect(BibleBookLocalization.name(number: 1, language: language) != nil,
                    "\(language) is missing Genesis")
            #expect(BibleBookLocalization.name(number: 66, language: language) != nil,
                    "\(language) is missing Revelation")
            for number in 1...66 {
                let name = BibleBookLocalization.name(number: number, language: language) ?? ""
                #expect(!name.isEmpty, "\(language) book \(number) is blank")
            }
        }
        // Outside the canon there is no table — deuterocanonical books keep the
        // module's own wording rather than being renamed into a guess.
        #expect(BibleBookLocalization.name(number: 0) == nil)
        #expect(BibleBookLocalization.name(number: 67) == nil)
    }

    @Test func noTwoBooksShareAName() {
        // The whole table is one flat name→number index. If two DIFFERENT books
        // fold to the same key, which one a name resolves to depends on
        // dictionary order — silently, and differently per launch.
        let duplicates = BibleBookLocalization.duplicateNameKeys
        #expect(duplicates.isEmpty,
                "these names claim more than one book: \(duplicates.keys.sorted())")
    }

    @Test func aBookIsIdentifiedFromAnyLanguage() {
        for name in ["Genesis", "Geneza", "Génesis", "Genèse", "1. Mose", "Бытие", "Facerea"] {
            #expect(BibleBookLocalization.canonicalNumber(forName: name) == 1, "\(name) → 1")
        }
        for name in ["Revelation", "Apocalipsa", "Apocalipsis", "Apocalypse",
                     "Offenbarung", "Откровение"] {
            #expect(BibleBookLocalization.canonicalNumber(forName: name) == 66, "\(name) → 66")
        }
        // Case and diacritics fold away; ordinal dots do too.
        #expect(BibleBookLocalization.canonicalNumber(forName: "CÂNTAREA CÂNTĂRILOR") == 22)
        #expect(BibleBookLocalization.canonicalNumber(forName: "cantarea cantarilor") == 22)
        #expect(BibleBookLocalization.canonicalNumber(forName: "2. Korinther") == 47)
        // Nonsense stays unidentified rather than resolving to something near.
        #expect(BibleBookLocalization.canonicalNumber(forName: "Cartea Mormonilor") == nil)
        #expect(BibleBookLocalization.canonicalNumber(forName: "") == nil)
    }

    @Test func anUnknownBookKeepsItsOwnName() {
        // The safety property the whole feature rests on.
        #expect(BibleBookLocalization.localizedName(for: "Înțelepciunea lui Solomon",
                                                    language: "en")
                == "Înțelepciunea lui Solomon")
        #expect(BibleBookLocalization.localizedName(for: "Sirach", language: "ro") == "Sirach")
    }

    @Test func namesCrossOverBetweenLanguages() {
        #expect(BibleBookLocalization.localizedName(for: "Geneza", language: "en") == "Genesis")
        #expect(BibleBookLocalization.localizedName(for: "Genesis", language: "ro") == "Geneza")
        #expect(BibleBookLocalization.localizedName(for: "Faptele Apostolilor", language: "es")
                == "Hechos")
        #expect(BibleBookLocalization.localizedName(for: "1 Ioan", language: "de")
                == "1. Johannes")
        #expect(BibleBookLocalization.localizedName(for: "Song of Solomon", language: "fr")
                == "Cantique des Cantiques")
    }

    @Test func ambiguousEditionsAreLeftAlone() {
        // Orthodox Romanian editions number 1–4 Regi from 1 Samuel; others start
        // at 1 Kings. Guessing would put the wrong book name on the screen, so
        // „Regi" is not in the table at all.
        #expect(BibleBookLocalization.canonicalNumber(forName: "1 Regi") == nil)
        #expect(BibleBookLocalization.localizedName(for: "1 Regi", language: "en") == "1 Regi")
        // The unambiguous Cornilescu wording still resolves.
        #expect(BibleBookLocalization.localizedName(for: "1 Împărați", language: "en") == "1 Kings")
    }

    @Test func aBookNumberedByACounterIsNotRenamed() {
        // `OSISBibleImporter` numbers books with a running counter, so an NT-only
        // file has Matthew at 1. Resolving by NAME is what keeps that honest —
        // this is the test that would fail if anyone switched to the number.
        let matthew = BibleBook(name: "Matthew", bookNumber: 1, testament: "NT")
        #expect(matthew.displayName(language: "ro") == "Matei")

        // And in a file whose numbering we DO trust, a name that lands somewhere
        // else is an edition naming books its own way — Douay-Rheims calls
        // 1 Samuel "1 Kings". Renaming that would show the wrong book.
        let douay = BibleBook(name: "1 Kings", bookNumber: 9, testament: "OT")
        #expect(douay.displayName(language: "ro") == "1 Kings")
    }

    @Test func englishNameWinsOverTheDisplayName() {
        // TopPresenter's own format carries `nameEnglish`; it is the most
        // reliable field in the record, so it is consulted first.
        let book = BibleBook(name: "Ps", bookNumber: 19, testament: "OT",
                             nameEnglish: "Psalms")
        #expect(book.displayName(language: "ro") == "Psalmii")
    }

    @Test func aNumberedBookFallsBackOnItsPositionOnlyWhenTheTestamentAgrees() {
        // Last resort for a module whose names we cannot read at all (a
        // transliterated or abbreviated file).
        let readable = BibleBook(name: "Kniha Genezis", bookNumber: 1, testament: "OT")
        #expect(readable.displayName(language: "en") == "Genesis")
        // Counter-numbered NT-only file: position 1 says Genesis, testament says
        // NT. Contradiction → keep the file's own name.
        let counter = BibleBook(name: "Evangelium podľa Matúša", bookNumber: 1, testament: "NT")
        #expect(counter.displayName(language: "en") == "Evangelium podľa Matúša")
    }

    @Test func storedReferencesAreRestatedWithoutTouchingTheNumbers() {
        // History rows and session items persist one string in the translation's
        // language. The chapter/verse tail must survive exactly.
        #expect(BibleBookLocalization.localizedReference("Geneza 1:1", language: "en")
                == "Genesis 1:1")
        #expect(BibleBookLocalization.localizedReference("Faptele Apostolilor 2:1-4",
                                                         language: "en")
                == "Acts 2:1-4")
        #expect(BibleBookLocalization.localizedReference("1 Ioan 4:7,9", language: "es")
                == "1 Juan 4:7,9")
        #expect(BibleBookLocalization.localizedReference("Psalmii 23", language: "de")
                == "Psalmen 23")
        // Unidentifiable book, no numeric tail, empty — all returned untouched.
        #expect(BibleBookLocalization.localizedReference("Sirah 2:1", language: "en")
                == "Sirah 2:1")
        #expect(BibleBookLocalization.localizedReference("Geneza", language: "en") == "Geneza")
        #expect(BibleBookLocalization.localizedReference("", language: "en") == "")
    }

    @Test func theProjectedReferenceFollowsTheTranslationNotTheFile() {
        // The published KJV module carries ROMANIAN book names, so it projected
        // „Geneza 1:6" over English verses. The module declares its language;
        // that is what the congregation is reading, so that is what wins.
        let kjv = BibleModule(name: "King James Version", abbreviation: "KJV",
                              language: "en", sourceFormat: "toppresenter")
        let genesis = BibleBook(name: "Geneza", bookNumber: 1, testament: "OT")
        genesis.module = kjv
        #expect(genesis.presentationName == "Genesis")

        let cornilescu = BibleModule(name: "Cornilescu", abbreviation: "VDC",
                                     language: "ro", sourceFormat: "toppresenter")
        let geneza = BibleBook(name: "Genesis", bookNumber: 1, testament: "OT")
        geneza.module = cornilescu
        #expect(geneza.presentationName == "Geneza")
    }

    @Test func aTranslationInALanguageWeHaveNoTableForKeepsItsOwnNames() {
        // 17 languages ship in the Bible library; six have a table. Answering
        // "Genesis" for a Dutch module would be worse than leaving it alone.
        let hetBoek = BibleModule(name: "Het Boek", abbreviation: "HTB",
                                  language: "nl", sourceFormat: "zefania")
        let genesis = BibleBook(name: "Genesis", bookNumber: 1, testament: "OT")
        genesis.module = hetBoek
        #expect(genesis.presentationName == "Genesis")

        let dutch = BibleBook(name: "Spreuken", bookNumber: 20, testament: "OT")
        dutch.module = hetBoek
        #expect(dutch.presentationName == "Spreuken")
        // …while the operator's own list still reads in the app's language,
        // because the book is identifiable even though Dutch is not a UI option.
        #expect(dutch.displayName(language: "en") == "Proverbs")
    }

    @Test func aBookWithNoModuleFallsBackRatherThanCrashing() {
        // Verses reached through a broken relationship still have to render.
        let orphan = BibleBook(name: "Geneza", bookNumber: 1, testament: "OT")
        #expect(orphan.presentationName == "Geneza")
    }

    /// One test, not two, and deliberately so: both halves drive the SAME
    /// `UserDefaults` key, and Swift Testing runs tests in parallel — as two
    /// tests they raced and one read the other's value.
    @Test func theLibraryNameLanguageIsASettingWithASafeDefault() {
        let key = BibleBookLocalization.NameMode.settingKey
        let stored = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(stored, forKey: key) }

        // Default is the translation's own language: the list then matches the
        // text beside it and the reference on the projector.
        UserDefaults.standard.removeObject(forKey: key)
        #expect(BibleBookLocalization.nameMode == .translation)

        // Junk in the slot must not leave the library nameless.
        UserDefaults.standard.set("nonsense", forKey: key)
        #expect(BibleBookLocalization.nameMode == .translation)

        UserDefaults.standard.set("app", forKey: key)
        #expect(BibleBookLocalization.nameMode == .app)

        // A Romanian module whose file happens to name its books in English.
        let cornilescu = BibleModule(name: "Cornilescu", abbreviation: "VDC",
                                     language: "ro", sourceFormat: "toppresenter")
        let book = BibleBook(name: "Genesis", bookNumber: 1, testament: "OT")
        book.module = cornilescu

        #expect(book.displayName == book.displayName(language: BibleBookLocalization.uiLanguage))

        UserDefaults.standard.set("translation", forKey: key)
        #expect(book.displayName == "Geneza")

        // Either way the projector follows the translation.
        #expect(book.presentationName == "Geneza")
    }

    @Test func theUILanguageIsAlwaysOneWeHaveATableFor() {
        // A Catalan or Polish system localization must not leave book names nil.
        #expect(BibleBookLocalization.name(number: 1,
                                           language: BibleBookLocalization.uiLanguage) != nil)
    }
}

// MARK: - Bible Reference Parser Tests

struct BibleReferenceParserTests {
    private let books: [BookIndexEntry] = [
        .init(moduleID: UUID(), bookNumber: 43, name: "Ioan", folded: "ioan",
              abbreviationFolded: "in", chapterCount: 21),
        .init(moduleID: UUID(), bookNumber: 62, name: "1 Ioan", folded: "1 ioan",
              abbreviationFolded: "1in", chapterCount: 5),
        .init(moduleID: UUID(), bookNumber: 46, name: "1 Corinteni", folded: "1 corinteni",
              abbreviationFolded: "1cor", chapterCount: 16),
        .init(moduleID: UUID(), bookNumber: 19, name: "Psalmii", folded: "psalmii",
              abbreviationFolded: "ps", chapterCount: 150),
    ]

    @Test func parsesSimpleAndRangedReferences() {
        let simple = BibleReferenceParser.parse("ioan 3:16", books: books)
        #expect(simple == BibleReferenceMatch(bookNumber: 43, bookName: "Ioan",
                                              chapter: 3, verses: VerseNumbers([16...16])))
        // Space instead of colon + range.
        let range = BibleReferenceParser.parse("1 corinteni 13 4-7", books: books)
        #expect(range?.bookNumber == 46)
        #expect(range?.chapter == 13)
        #expect(range?.verses?.first == 4)
        #expect(range?.verses?.last == 7)
        // Chapter only.
        let chapter = BibleReferenceParser.parse("Psalmii 23", books: books)
        #expect(chapter == BibleReferenceMatch(bookNumber: 19, bookName: "Psalmii",
                                               chapter: 23, verses: nil))
    }

    @Test func matchesPrefixesAbbreviationsAndLeadingDigits() {
        // Prefix: shortest name wins ("ioan" → Ioan, not 1 Ioan).
        #expect(BibleReferenceParser.parse("ioan 1:1", books: books)?.bookNumber == 43)
        // Leading-digit book.
        #expect(BibleReferenceParser.parse("1 ioan 4:8", books: books)?.bookNumber == 62)
        // Abbreviation.
        #expect(BibleReferenceParser.parse("ps 23:1", books: books)?.bookNumber == 19)
        // Diacritics in the query.
        #expect(BibleReferenceParser.parse("PSALMII 23", books: books)?.bookNumber == 19)
        // Fuzzy word match with leading digit: "1 cor 13".
        #expect(BibleReferenceParser.parse("1 cor 13", books: books)?.bookNumber == 46)
        // Non-references stay nil.
        #expect(BibleReferenceParser.parse("maret esti tu", books: books) == nil)
        // A bare book name now resolves as an OPEN-BOOK reference.
        let bare = BibleReferenceParser.parse("ioan", books: books)
        #expect(bare?.isBookOnly == true)
        #expect(bare?.bookNumber == 43)
    }

    @Test func bareBookNamesAndVerseClamping() {
        // Bare book: name prefix ≥ 3 chars or exact abbreviation, shortest wins.
        #expect(BibleReferenceParser.parse("psal", books: books)
                == BibleReferenceMatch(bookNumber: 19, bookName: "Psalmii", chapter: 1,
                                       verses: nil, isBookOnly: true))
        #expect(BibleReferenceParser.parse("1 ioan", books: books)?.isBookOnly == true)
        #expect(BibleReferenceParser.parse("ps", books: books)?.bookNumber == 19)  // exact abbrev
        #expect(BibleReferenceParser.parse("io", books: books) == nil)             // 2-char non-abbrev
        #expect(BibleReferenceParser.parse("xyzzy", books: books) == nil)

        // Verse sanity against indexed per-chapter counts.
        let counted = [BookIndexEntry(moduleID: UUID(), bookNumber: 66, name: "Apocalipsa",
                                      folded: "apocalipsa", abbreviationFolded: "ap",
                                      chapterCount: 22, verseCounts: [22: 21])]
        // Impossible START verse → falls back to a chapter reference.
        let dropped = BibleReferenceParser.parse("apocalipsa 22 420", books: counted)
        #expect(dropped?.chapter == 22)
        #expect(dropped?.verses?.first == nil)
        #expect(dropped?.isBookOnly == false)
        // Impossible END verse → clamps to the chapter's last verse.
        let clamped = BibleReferenceParser.parse("apocalipsa 22:15-420", books: counted)
        #expect(clamped?.verses?.first == 15)
        #expect(clamped?.verses?.last == 21)
        // Valid verses untouched.
        #expect(BibleReferenceParser.parse("apocalipsa 22:20", books: counted)?.verses?.last == 20)
    }

    // MARK: Cross-language queries

    @Test func aRomanianModuleAnswersToEnglishNames() {
        // The operator reads "John" in the book list, so "john 3:16" has to work
        // even though the module says "Ioan".
        let match = BibleReferenceParser.parse("john 3:16", books: books)
        #expect(match?.bookNumber == 43)
        // The MODULE's name is what goes to the output — the audience is reading
        // this translation.
        #expect(match?.bookName == "Ioan")
        // …and the palette row shows the name the list of books has.
        #expect(match?.bookDisplayName == (BibleBookLocalization.nameMode == .app ? BibleBookLocalization.localizedName(for: "Ioan") : "Ioan"))

        #expect(BibleReferenceParser.parse("1 corinthians 13:4", books: books)?.bookNumber == 46)
        #expect(BibleReferenceParser.parse("salmos 23", books: books)?.bookNumber == 19)
        #expect(BibleReferenceParser.parse("psalmen 23", books: books)?.bookNumber == 19)
    }

    @Test func standardAbbreviationsWorkWithoutTheModuleDeclaringThem() {
        // Most source formats carry no abbreviation at all, so these come from
        // the shared table rather than the file.
        let untagged: [BookIndexEntry] = [
            .init(moduleID: UUID(), bookNumber: 44, name: "Faptele Apostolilor",
                  folded: "faptele apostolilor", abbreviationFolded: "", chapterCount: 28)
        ]
        #expect(BibleReferenceParser.parse("fap 2:1", books: untagged)?.bookNumber == 44)
        #expect(BibleReferenceParser.parse("acts 2:1", books: untagged)?.bookNumber == 44)
        #expect(BibleReferenceParser.parse("hechos 2", books: untagged)?.bookNumber == 44)
    }

    @Test func germanOrdinalReferencesParse() {
        // "1. Mose 1" used to fall through the regex to the bare-book path and
        // match nothing at all.
        let german: [BookIndexEntry] = [
            .init(moduleID: UUID(), bookNumber: 1, name: "1. Mose", folded: "1. mose",
                  abbreviationFolded: "", chapterCount: 50)
        ]
        #expect(BibleReferenceParser.parse("1. mose 1:1", books: german)?.bookNumber == 1)
        #expect(BibleReferenceParser.parse("genesis 1:1", books: german)?.bookNumber == 1)
    }

    @Test func shortAliasesNeedAChapterToCountAsAReference() {
        // With a chapter number the intent is unambiguous; bare, a two-letter
        // alias would turn ordinary palette queries into Bible references.
        let amos: [BookIndexEntry] = [
            .init(moduleID: UUID(), bookNumber: 30, name: "Amos", folded: "amos",
                  abbreviationFolded: "", chapterCount: 9)
        ]
        #expect(BibleReferenceParser.parse("am 5", books: amos)?.bookNumber == 30)
        #expect(BibleReferenceParser.parse("am", books: amos) == nil)
    }
}

// MARK: - Tab Auto-naming Tests

@MainActor struct TabAutoNamingTests {
    @Test @MainActor func scheduleTabDetailCombinesNameAndDate() {
        // Fixed date: 2026-07-06 (a Monday).
        var comps = DateComponents(); comps.year = 2026; comps.month = 7; comps.day = 6; comps.hour = 12
        let date = Calendar(identifier: .gregorian).date(from: comps)!

        let detail = WindowTitle.scheduleTabDetail(name: "Sesiune Duminică", date: date)
        #expect(detail.hasPrefix("Sesiune Duminică – "))
        #expect(detail.contains("6"))   // day number, locale-independent

        // Empty / whitespace name → just the formatted date (no dangling dash).
        let noName = WindowTitle.scheduleTabDetail(name: "   ", date: date)
        #expect(!noName.contains("–"))
        #expect(noName.contains("6"))
    }
}

// MARK: - Verse index disk cache (version-switch beachball fix)

struct VerseIndexCacheTests {
    private func sample(moduleID: UUID) -> VerseIndexCache {
        let verses = [
            VerseIndexEntry(moduleID: moduleID, bookNumber: 43, bookName: "Ioan",
                            chapter: 3, verse: 16, text: "Fiindcă atât de mult a iubit Dumnezeu lumea",
                            folded: searchFold("Fiindcă atât de mult a iubit Dumnezeu lumea")),
            VerseIndexEntry(moduleID: moduleID, bookNumber: 43, bookName: "Ioan",
                            chapter: 3, verse: 17, text: "Dumnezeu nu a trimis pe Fiul Său",
                            folded: searchFold("Dumnezeu nu a trimis pe Fiul Său")),
        ]
        let books = [BookIndexEntry(moduleID: moduleID, bookNumber: 43, name: "Ioan",
                                    folded: "ioan", abbreviationFolded: "in",
                                    chapterCount: 21, verseCounts: [3: 36])]
        return VerseIndexCache(moduleID: moduleID, stamp: 1000, books: books, verses: verses,
                               tokens: TokenIndex.build(blobs: verses.map(\.folded)))
    }

    @Test func roundTripsThroughDisk() throws {
        let moduleID = UUID()
        defer { VerseIndexCache.delete(moduleID: moduleID) }
        let cache = sample(moduleID: moduleID)
        cache.save()

        let loaded = try #require(VerseIndexCache.load(moduleID: moduleID, stamp: 1000))
        #expect(loaded.moduleID == moduleID)
        #expect(loaded.verses.count == 2)
        #expect(loaded.verses[0].text == cache.verses[0].text)
        #expect(loaded.books[0].verseCounts[3] == 36)
        // The token index survives byte-for-byte: same query → same postings.
        #expect(loaded.tokens.candidates(prefix: "dumnezeu") == cache.tokens.candidates(prefix: "dumnezeu"))
        #expect(loaded.tokens.candidates(prefix: "dumnezeu") == Set([0, 1]))
    }

    @Test func rejectsStaleFormatAndForeignModule() throws {
        let moduleID = UUID()
        defer { VerseIndexCache.delete(moduleID: moduleID) }
        var stale = sample(moduleID: moduleID)
        stale.format = VerseIndexCache.currentFormat + 1
        stale.save()
        // Wrong format version → treated as missing (rebuild, never migrate).
        #expect(VerseIndexCache.load(moduleID: moduleID, stamp: 1000) == nil)
        // And a module with no file at all → nil.
        #expect(VerseIndexCache.load(moduleID: UUID(), stamp: 1000) == nil)
    }

    /// A merge keeps the module id and stamps a new `importDate`. The file
    /// built before it must be refused, or the merged verses are never found.
    @Test func rejectsAFileBuiltBeforeTheModuleChanged() {
        let moduleID = UUID()
        defer { VerseIndexCache.delete(moduleID: moduleID) }
        sample(moduleID: moduleID).save()
        #expect(VerseIndexCache.load(moduleID: moduleID, stamp: 1000) != nil)
        #expect(VerseIndexCache.load(moduleID: moduleID, stamp: 2000) == nil)
    }

    @Test func deleteRemovesTheFile() {
        let moduleID = UUID()
        sample(moduleID: moduleID).save()
        VerseIndexCache.delete(moduleID: moduleID)
        #expect(VerseIndexCache.load(moduleID: moduleID, stamp: 1000) == nil)
    }
}

// MARK: - ⌘K context-aware section order

struct PaletteSectionOrderTests {
    @Test func bibleContextFloatsVersesAboveSongs() {
        let order = paletteSectionOrder(context: "Bible")
        #expect(order.firstIndex(of: "verses")! < order.firstIndex(of: "songs")!)
        #expect(order.first == "ref")
    }

    @Test func defaultContextKeepsSongsFirst() {
        for context in ["Songs", "Custom Slides", "History", "Settings", "Account", "whatever"] {
            let order = paletteSectionOrder(context: context)
            #expect(order.firstIndex(of: "songs")! < order.firstIndex(of: "verses")!, "\(context)")
            #expect(order.first == "ref", "\(context)")
        }
    }

    @Test func mediaAndScheduleFloatTheirOwnKind() {
        #expect(paletteSectionOrder(context: "Media").dropFirst().first == "media")
        #expect(paletteSectionOrder(context: "Schedule").dropFirst().first == "sessions")
    }

    @Test func everyContextListsAllSixSections() {
        let all = Set(["ref", "songs", "verses", "songContent", "media", "sessions"])
        for context in ["Bible", "Songs", "Media", "Schedule", "Custom Slides", "x"] {
            #expect(Set(paletteSectionOrder(context: context)) == all, "\(context)")
        }
    }

    private func hits(_ query: String, songs: [String] = [], media: [String] = []) -> PaletteHits {
        PaletteHits(query: query, tokens: searchTokens(query), reference: nil,
                    songsByTitle: songs.map { title in
                        SongIndexEntry(id: UUID(), title: title, author: "", language: "ro", songNumber: "", songbookName: "", collectionID: nil, collectionName: "",
                                       versionCount: 1, hasMedia: false, verified: false, modifiedDate: .now, firstLine: "", blob: searchFold(title), songKey: title,
                                       sourceFormat: "", webHost: "", foldedTitle: searchFold(title))
                    }, songsByTitleTotal: songs.count, songsByContent: [], songsByContentTotal: 0, verses: [], versesTotal: 0,
                    media: media.map { MediaIndexEntry(id: UUID(), name: $0, mediaType: "image", folded: searchFold($0)) }, mediaTotal: media.count,
                    sessions: [], sessionsTotal: 0)
    }

    /// A picture with the very name that was typed came after verses that only
    /// have the words, and ⏎ took the first verse.
    @Test func aFileThatIsCalledWhatWasTypedComesFirst() {
        #expect(paletteSectionOrder(context: "", hits: hits("seara la mare", songs: ["Când seara la mare"], media: ["Seara la mare.jpg"])).prefix(2) == ["ref", "media"])
        #expect(paletteSectionOrder(context: "", hits: hits("seara", songs: ["Seara e aici"], media: ["Seara la mare.jpg"])).prefix(3) == ["ref", "songs", "media"])
        #expect(paletteSectionOrder(context: "Bible", hits: hits("mare", media: ["Seara la mare.jpg"])) == paletteSectionOrder(context: "Bible"))
    }
}

// MARK: - ⌘K search history (HistoryStore.SearchEvent)

@MainActor struct SearchHistoryTests {
    private func makeStore() -> HistoryStore { HistoryStore(inMemory: true) }

    @Test func groupsByFoldedQueryNewestFirst() throws {
        let s = makeStore()
        // Same query in three spellings (case + diacritics) + one other query.
        s.recordSearch(query: "marire", resultKind: "abandoned", resultTitle: "", module: "Songs")
        s.recordSearch(query: "Mărire", resultKind: "song", resultTitle: "Mărire Ție", module: "Songs")
        s.recordSearch(query: "MARIRE", resultKind: "song", resultTitle: "Mărire, mărire", module: "Bible")
        s.recordSearch(query: "ioan 3 16", resultKind: "reference", resultTitle: "Ioan 3:16", module: "Bible")

        let sums = s.reader.searchSummaries()
        #expect(sums.count == 2)
        let marire = try #require(sums.first { $0.key == "marire" })
        #expect(marire.count == 3)
        // Last COMMITTED result wins (newest first), abandoned rows don't.
        #expect(marire.lastResultTitle == "Mărire, mărire")
        #expect(marire.lastResultKind == "song")
        #expect(s.reader.totalSearches() == 4)
    }

    @Test func abandonedOnlyGroupHasEmptyResult() throws {
        let s = makeStore()
        s.recordSearch(query: "nimic găsit", resultKind: "abandoned", resultTitle: "", module: "Songs")
        let sum = try #require(s.reader.searchSummaries().first)
        #expect(sum.count == 1)
        #expect(sum.lastResultKind.isEmpty)
        #expect(sum.lastResultTitle.isEmpty)
    }

    @Test func emptyQueriesAreNeverRecorded() {
        let s = makeStore()
        s.recordSearch(query: "   ", resultKind: "song", resultTitle: "X", module: "Songs")
        #expect(s.reader.totalSearches() == 0)
    }

    @Test func clearAllForgetsPresentationsAndSearches() {
        let s = makeStore()
        s.record(PresentationEvent(timestamp: .now, sessionID: UUID(), dwellSeconds: 5,
                                   contentType: "song", songKey: "ccli:1", songTitle: "A", verseLabel: "v1"))
        s.recordSearch(query: "test", resultKind: "song", resultTitle: "A", module: "Songs")
        #expect(s.reader.totalSearches() == 1)
        #expect(s.reader.totalEvents() == 1)
        s.clearAll()
        #expect(s.reader.totalSearches() == 0)
        #expect(s.reader.totalEvents() == 0)
    }
}

// MARK: - Custom Slides v2 — token grammar

struct SlideTemplateTests {
    @Test func parsesLiteralsAndTokens() {
        let segs = SlideTemplate.parse("Azi: {{date}} — {{bible:Ioan 3:16#ref|VDC}}!")
        #expect(segs.count == 5)
        #expect(segs[0] == .literal("Azi: "))
        #expect(segs[1] == .token(SlideToken(scheme: "date", argument: "", field: "", option: "")))
        #expect(segs[2] == .literal(" — "))
        #expect(segs[3] == .token(SlideToken(scheme: "bible", argument: "Ioan 3:16",
                                             field: "ref", option: "VDC")))
        #expect(segs[4] == .literal("!"))
    }

    @Test func optionOnArgumentAndOnField() {
        // |option directly on the argument…
        let a = SlideTemplate.parse("{{bible:Psalmi 23|KJV}}")
        #expect(a == [.token(SlideToken(scheme: "bible", argument: "Psalmi 23", field: "", option: "KJV"))])
        // …and after the field — both accepted.
        let b = SlideTemplate.parse("{{bible:Psalmi 23#full|KJV}}")
        #expect(b == [.token(SlideToken(scheme: "bible", argument: "Psalmi 23", field: "full", option: "KJV"))])
    }

    @Test func escapesAndMalformedStayLiteral() {
        #expect(SlideTemplate.parse("a {{{{ b") == [.literal("a {{ b")])
        #expect(SlideTemplate.parse("open {{bible:Ioan") == [.literal("open {{bible:Ioan")])
        #expect(SlideTemplate.parse("{{}}") == [.literal("{{}}")])
        #expect(SlideTemplate.parse("{{123:x}}") == [.literal("{{123:x}}")])
    }

    @Test func aSlideIsCalledByItsTitleOrFirstLineWithoutBraces() {
        #expect(SlideTemplate.name(title: "Bun venit", content: "Azi") == "Bun venit")
        #expect(SlideTemplate.name(title: "", content: "\n• Azi: {{bible:Ioan 3:16#ref|VDC}}\nAmin") == "Azi: Ioan 3:16")
        #expect(SlideTemplate.name(title: " ", content: "{{date}}\n{{song:Mare ești Tu#title}}") == "Mare ești Tu")
        #expect(SlideTemplate.name(title: "Program {{date:d MMMM}}", content: "Azi") == "Program")
        #expect(SlideTemplate.name(title: "", content: "{{time}}").isEmpty)
        #expect(SlideTemplate.name(title: "{{{{ a", content: "") == "{{ a", "an escaped one is a word")
        #expect(SlideTemplate.name(title: "", content: "Astăzi, {{date}}\nAmin") == "Astăzi", "and not the comma before it")
        #expect(SlideTemplate.name(title: "{{time}} – Program ({{date}})", content: "") == "Program")
        #expect(SlideTemplate.name(title: "Joi {{time}} la Iași", content: "") == "Joi la Iași")
        #expect(SlideTemplate.name(title: "", content: "{{date}}.\nAstăzi este {{date:EEEE}}.") == "Astăzi este")
        #expect(SlideTemplate.name(title: "Cine este Isus? {{date}}", content: "") == "Cine este Isus?")
        #expect(SlideTemplate.name(title: "({{time}}) Bine ai venit!", content: "") == "Bine ai venit!")
        #expect(SlideTemplate.name(title: "Azi:{{date}}.", content: "") == "Azi")
        #expect(SlideTemplate.name(title: "Bun venit:", content: "") == "Bun venit:", "as it was written")
        #expect(SlideTemplate.nameTemplate(title: "", content: "{{date}}\n{{{{ {{bible:Ioan 3:16#ref|VDC}}, {{date:d MMMM}}") == "{{{{ Ioan 3:16, {{date:d MMMM}}")
        #expect(SlideTemplate.nameTemplate(title: "", content: "\n{{rss:https://a.ro/x#title|2}}") == "{{rss:https://a.ro/x#title|2}}")
    }

    @MainActor @Test func aTextWithoutATitleHasANameInAService() {
        #expect(ScheduleItem(title: "", itemType: "text", content: "Azi: {{bible:Ioan 3:16}}", subtitle: "", order: 0).displayTitle == "Azi: Ioan 3:16")
        #expect(ScheduleItem(title: "", itemType: "text", content: "", subtitle: "", order: 0).displayTitle.isEmpty == false)
        #expect(ScheduleItem(title: "Iona 2", itemType: "song", content: "x", subtitle: "", order: 0).displayTitle == "Iona 2")
    }

    @Test func countsTokens() {
        #expect(SlideTemplate.tokenCount("{{date}} și {{time}}") == 2)
        #expect(SlideTemplate.containsTokens("text simplu") == false)
        #expect(SlideTemplate.containsTokens("{{song:Nume}}") == true)
    }
}

// MARK: - Custom Slides v2 — providers (pure paths)

struct SlideProviderTests {
    private func verse(_ chapter: Int, _ v: Int, _ text: String) -> VerseIndexEntry {
        VerseIndexEntry(moduleID: UUID(), bookNumber: 43, bookName: "Ioan",
                        chapter: chapter, verse: v, text: text, folded: searchFold(text))
    }
    private var books: [BookIndexEntry] {
        [BookIndexEntry(moduleID: UUID(), bookNumber: 43, name: "Ioan", folded: "ioan",
                        abbreviationFolded: "in", chapterCount: 21, verseCounts: [3: 36])]
    }

    @Test func bibleTokenResolvesTextRefAndFull() {
        let verses = [verse(3, 16, "Fiindcă atât de mult a iubit Dumnezeu lumea"),
                      verse(3, 17, "Dumnezeu nu a trimis pe Fiul Său să judece")]
        #expect(BibleTokenProvider.resolve(reference: "Ioan 3:16", field: "",
                                           books: books, verses: verses)
                == "Fiindcă atât de mult a iubit Dumnezeu lumea")
        #expect(BibleTokenProvider.resolve(reference: "Ioan 3:16-17", field: "ref",
                                           books: books, verses: verses)
                == "Ioan 3:16-17")
        let full = BibleTokenProvider.resolve(reference: "Ioan 3:16-17", field: "full",
                                              books: books, verses: verses)
        #expect(full?.contains("(16)") == true)
        #expect(full?.hasSuffix("— Ioan 3:16-17") == true)
        #expect(BibleTokenProvider.resolve(reference: "Nimicul 9:9", field: "",
                                           books: books, verses: verses) == nil)
    }

    @Test func songProjectionFields() {
        let entry = SongIndexEntry(id: UUID(), title: "Ce mare ești Tu", author: "Stuart Hine",
                                   language: "ro", songNumber: "27", songbookName: "Cântările Evangheliei",
                                   collectionID: nil, collectionName: "", versionCount: 1,
                                   hasMedia: false, verified: true, modifiedDate: .now,
                                   firstLine: "O, Doamne mare, când privesc eu lumea",
                                   blob: "", songKey: "x", sourceFormat: "", webHost: "",
                                   foldedTitle: searchFold("Ce mare ești Tu"))
        #expect(SongTokenProvider.projectionField("", entry: entry) == "O, Doamne mare, când privesc eu lumea")
        #expect(SongTokenProvider.projectionField("title", entry: entry) == "Ce mare ești Tu")
        #expect(SongTokenProvider.projectionField("author", entry: entry) == "Stuart Hine")
        #expect(SongTokenProvider.projectionField("book", entry: entry) == "Cântările Evangheliei")
        #expect(SongTokenProvider.projectionField("number", entry: entry) == "27")
        #expect(SongTokenProvider.projectionField("ccli", entry: entry) == nil)   // model fetch
    }

    /// Two songs called the same: the first of them came onto the slide,
    /// whichever had been chosen.
    @Test func aSongIsToldFromItsNamesakeByTheAuthor() throws {
        func song(_ author: String) -> SongIndexEntry {
            SongIndexEntry(id: UUID(), title: "Mare ești Tu", author: author, language: "ro", songNumber: "", songbookName: "", collectionID: nil, collectionName: "",
                           versionCount: 1, hasMedia: false, verified: false, modifiedDate: .now, firstLine: "", blob: "", songKey: author, sourceFormat: "", webHost: "",
                           foldedTitle: searchFold("Mare ești Tu"))
        }
        func token(_ raw: String) throws -> SlideToken {
            guard case .token(let token)? = SlideTemplate.parse(raw).first else { throw CocoaError(.formatting) }
            return token
        }
        let songs = [song("Ana"), song("Dan")]
        #expect(try SongTokenProvider.chosen(token("{{song:Mare ești Tu#title|Dan}}"), among: songs)?.author == "Dan")
        #expect(try SongTokenProvider.chosen(token("{{song:Mare ești Tu|dan}}"), among: songs)?.author == "Dan")
        #expect(try SongTokenProvider.chosen(token("{{song:Mare ești Tu}}"), among: songs)?.author == "Ana")
        #expect(try SongTokenProvider.chosen(token("{{song:Mare ești Tu|Ion}}"), among: songs)?.author == "Ana", "its author was corrected since")
    }

    @Test func dateFormatsDeterministically() {
        var comps = DateComponents(); comps.year = 2026; comps.month = 7; comps.day = 19; comps.hour = 10; comps.minute = 30
        let date = Calendar(identifier: .gregorian).date(from: comps)!
        let ro = Locale(identifier: "ro_RO")
        #expect(DateTokenProvider.format(date, pattern: "dd.MM.yyyy", locale: ro) == "19.07.2026")
        #expect(DateTokenProvider.format(date, pattern: "EEEE", locale: ro).lowercased() == "duminică")
        #expect(DateTokenProvider.format(date, pattern: "", locale: ro).contains("2026"))
        #expect(TimeTokenProvider.format(date, pattern: "HH:mm", locale: ro) == "10:30")
    }
}

// MARK: - Custom Slides v2 — remote extraction (pure)

struct RemoteExtractionTests {
    @Test func jsonKeypathWalksDictsAndArrays() {
        let json = #"{"items":[{"title":"Primul","views":12},{"title":"Al doilea"}],"ok":true}"#.data(using: .utf8)!
        #expect(RemoteContentService.extractJSON(json, keypath: "items.0.title") == "Primul")
        #expect(RemoteContentService.extractJSON(json, keypath: "items.1.title") == "Al doilea")
        #expect(RemoteContentService.extractJSON(json, keypath: "items.0.views") == "12")
        #expect(RemoteContentService.extractJSON(json, keypath: "items.9.title") == nil)
        #expect(RemoteContentService.extractJSON(json, keypath: "missing") == nil)
        // Container leaves are not slide text; scalar fragments are.
        #expect(RemoteContentService.extractJSON(json, keypath: "items") == nil)
        #expect(RemoteContentService.extractJSON(#""doar text""#.data(using: .utf8)!, keypath: "") == "doar text")
    }

    @Test func rssAndAtomItemsParse() {
        let rss = """
        <?xml version="1.0"?><rss version="2.0"><channel><title>Canal</title>
        <item><title>Știrea unu</title><description><![CDATA[Detalii unu]]></description>\
        <pubDate>Sun, 19 Jul 2026 08:00:00 +0000</pubDate></item>
        <item><title>Știrea doi</title><description>Detalii doi</description></item>
        </channel></rss>
        """.data(using: .utf8)!
        let items = RemoteContentService.parseFeedItems(rss)
        #expect(items.count == 2)
        #expect(RemoteContentService.rssField(items: items, field: "") == "Știrea unu")
        #expect(RemoteContentService.rssField(items: items, field: "0.description") == "Detalii unu")
        #expect(RemoteContentService.rssField(items: items, field: "1.title") == "Știrea doi")
        #expect(RemoteContentService.rssField(items: items, field: "0.date")?.contains("2026") == true)
        #expect(RemoteContentService.rssField(items: items, field: "5.title") == nil)

        let atom = """
        <?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom">
        <title>Feed</title><entry><title>Intrare Atom</title><summary>Rezumat</summary>\
        <updated>2026-07-19T08:00:00Z</updated></entry></feed>
        """.data(using: .utf8)!
        let entries = RemoteContentService.parseFeedItems(atom)
        #expect(entries.count == 1)
        #expect(RemoteContentService.rssField(items: entries, field: "0.title") == "Intrare Atom")
        #expect(RemoteContentService.rssField(items: entries, field: "0.description") == "Rezumat")
    }
}


// MARK: - Media Profile Tests

@MainActor struct MediaProfileTests {
    @Test func mediaIsAFourthProfileWithEverythingHiddenByDefault() {
        #expect(PresentationManager.profileKeys == ["bible", "song", "text", "media"])

        let profile = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        // The media IS the content — no built-in text box may cover it until the
        // operator turns one on.
        #expect(profile.visibility.values.allSatisfy { $0 == false })

        // The same three generic casete every presenter gets. Media used to offer
        // a caption alone, so two thirds of the common source core had nowhere to
        // live and the presenter behaved unlike every other one.
        #expect(PresentationManager.relevantSections(for: "media") == [.verseContent, .reference, .subtitle])
    }

    @Test func showingMediaSwitchesTheOutputProfile() {
        let pm = makeTestManager()

        pm.showBibleVerse(text: "Test", reference: "Gen 1:1")
        #expect(pm.outputProfileKey == "bible")

        pm.showMedia(.video, url: URL(filePath: "/tmp/clip.mp4"))
        // Before this, media left the previous presenter's profile live, so a
        // song's boxes stayed on screen over a full-screen video.
        #expect(pm.outputProfileKey == "media")

        pm.clearOutput()
    }
}
