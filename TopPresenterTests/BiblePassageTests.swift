//
//  BiblePassageTests.swift
//  TopPresenterTests
//
//  Verses on their way to the output, references on their way to a verse, and
//  what makes two Bibles the same.
//

import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@MainActor private struct Gospel {
    let context: ModelContext
    let module: BibleModule
    let book: BibleBook
    let chapter: BibleChapter

    /// John 3, where 4 and 5 are printed as one verse, and 3 and 7 are missing.
    init() throws {
        context = ModelContext(try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                                  configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        module = BibleModule(name: "Probă", abbreviation: "PRB", language: "ro", sourceFormat: "test")
        book = BibleBook(name: "Ioan", bookNumber: 43, testament: "NT", abbreviation: "In")
        chapter = BibleChapter(chapterNumber: 3, headingsJSON: BibleRichData.encode([
            BibleHeading(beforeVerse: 1, level: 1, text: "Un titlu"), BibleHeading(beforeVerse: 5, level: 1, text: "În mijloc")]))
        context.insert(module)
        book.module = module
        chapter.book = book
        for number in [8, 1, 2, 4, 6] {
            let verse = BibleVerse(verseNumber: number, text: "textul \(number)",
                                   runsJSON: number == 1 ? BibleRichData.encode([VerseRun(text: "textul 1", kind: "woc", strong: "G1")]) : nil,
                                   footnotesJSON: number == 2 ? BibleRichData.encode([BibleFootnote(marker: "a", text: "O notă")]) : nil,
                                   crossRefsJSON: number == 2 ? BibleRichData.encode([BibleCrossRef(label: "1", targets: ["Rom.8.28-Rom.8.30", "Gen 1:1"])]) : nil,
                                   extensionsJSON: number == 4 ? VerseSpan.extensions(nil, end: 5) : nil)
            context.insert(verse)
            verse.chapter = chapter
        }
        try context.save()
    }

    func passage(_ numbers: Int...) throws -> BiblePassage {
        try #require(BiblePassage(module: module, book: book, chapter: chapter, verses: chapter.verses.filter { numbers.contains($0.verseNumber) }))
    }
}

@Suite("Bible passage — reference, text, notes")
@MainActor struct BiblePassageTests {
    @Test func theReferenceNamesTheVersesThatAreShown() throws {
        let gospel = try Gospel()
        #expect(try gospel.passage(1).reference == "Ioan 3:1")
        #expect(try gospel.passage(2, 1).reference == "Ioan 3:1-2")
        #expect(try gospel.passage(4).reference == "Ioan 3:4-5")
        #expect(try gospel.passage(4, 6).reference == "Ioan 3:4-6")
        #expect(try gospel.passage(1, 2, 6, 8).reference == "Ioan 3:1-2,6,8")
    }

    @Test func verseNumbersKeepTheirGaps() {
        #expect(VerseNumbers([20...20, 16...17, 18...18])?.text == "16-18,20")
        #expect(VerseNumbers([16...20, 17...18])?.text == "16-20", "one inside another")
        #expect(VerseNumbers("16-18,20") == VerseNumbers([16...18, 20...20]))
        #expect(VerseNumbers("") == nil && VerseNumbers("abc") == nil)
        let some = VerseNumbers([16...16, 18...20])
        #expect(some?.includes(17, 17) == false && some?.includes(17, 18) == true && some?.includes(21, 21) == false)
        #expect(some?.hasGap == true && some?.first == 16 && some?.last == 20)
    }

    @Test func severalVersesAreLaidOutAsAsked() throws {
        let passage = try Gospel().passage(2, 4)
        #expect(passage.text() == "textul 2 textul 4")
        #expect(passage.text(.init(layout: "newLine", showNumbers: true)) == "(2) textul 2\n(4-5) textul 4")
        #expect(passage.text(.init(customEnabled: true, customText: "{ref} · {n}\n{verses}")) == "Ioan 3:2,4-5 · 2\ntextul 2 textul 4")
        #expect(passage.text(.init(customEnabled: true, customText: "Citim")) == "Citim textul 2 textul 4")
    }

    @Test func theBoxesOfAThemeAreFilled() throws {
        let gospel = try Gospel()
        let one = try gospel.passage(1), two = try gospel.passage(1, 2)
        #expect(one.strongs == "G1" && one.runs.map(\.kind) == ["woc"])
        #expect(two.runs.isEmpty, "styles belong to one verse")
        #expect(two.footnotes == "a O notă")
        #expect(two.crossReferences == "1 Romani 8:28-30; Gen 1:1")
        #expect(one.heading == "Un titlu")
        #expect(try gospel.passage(4).heading == "În mijloc", "a title inside verses printed together")
        #expect(try gospel.passage(6).heading.isEmpty)
    }

    @Test func aNumberFindsTheVerseItIsPrintedIn() throws {
        let verses = try Gospel().chapter.verses
        #expect(verses.verse(numbered: 5)?.verseNumber == 4)
        #expect(verses.verse(numbered: 7) == nil)
    }

    @Test func theIndexAndTheSlideFieldsKnowVersesPrintedTogether() throws {
        let gospel = try Gospel()
        let index = try #require(SearchIndexBuilder.buildVerses(moduleID: gospel.module.id, in: gospel.context))
        #expect(index.verses.map(\.number) == ["1", "2", "4-5", "6", "8"])
        #expect(index.books.first?.verseCounts == [3: 8])
        func field(_ reference: String, _ field: String) -> String? {
            BibleTokenProvider.resolve(reference: reference, field: field, books: index.books, verses: index.verses, language: "ro")
        }
        #expect(field("Ioan 3:5", "ref") == "Ioan 3:4-5")
        #expect(field("Ioan 3:5", "text") == "textul 4")
        #expect(field("Ioan 3:2-4", "full") == "(2) textul 2 (4-5) textul 4 — Ioan 3:2,4-5")
    }

    @Test func aSessionKeepsTheGapOfASelection() throws {
        let gospel = try Gospel()
        let session = SessionService.createSession(name: "", context: gospel.context)
        let draft = try #require(SessionItemDraft.bible(gospel.passage(1, 6)))
        let item = try #require(SessionService.append(draft, to: session, context: gospel.context))
        #expect(SessionService.payload(for: item).verses == "1,6")
        guard case .bible(let passage) = SessionService.resolve(item, context: gospel.context) else {
            Issue.record("the passage was not found"); return
        }
        #expect(passage.verses.map(\.verseNumber) == [1, 6])
    }

    @Test func aPassageIsFoundInAnotherTranslation() throws {
        let gospel = try Gospel()
        // An NT-only module numbered by a counter.
        gospel.book.bookNumber = 4
        #expect(gospel.book.canonicalNumber == 43)
        let found = gospel.module.passage(in: gospel.module.book(canon: 43, number: 43), chapter: 3, verses: VerseNumbers([5...5, 8...9]))
        #expect(found?.verses.map(\.verseNumber) == [4, 8])
        #expect(gospel.module.book(canon: 4, number: 4) == nil, "Numbers, which it does not have")
        #expect(gospel.module.passage(in: gospel.book, chapter: 3, verses: VerseNumbers([7...7])) == nil)
    }

    /// Up to 1.0.1-beta.1 such a module was also stored as an Old Testament.
    @Test func aCounterAndAWrongTestamentDoNotRenameABook() {
        let matthew = BibleBook(name: "Matei", bookNumber: 1, testament: "OT")
        #expect(matthew.canonicalNumber == 40)
        #expect(matthew.displayName(language: "en") == "Matthew")
        let kings = BibleBook(name: "1 Kings", bookNumber: 9, testament: "OT")
        #expect(kings.canonicalNumber == 9, "Douay-Rheims: 1 Samuel")
    }
}

@Suite("Verses chosen in the list")
@MainActor struct VerseSelectionTests {
    private let gospel: Gospel
    private let library = LibraryManager()

    init() throws {
        gospel = try Gospel()
        library.selectModule(gospel.module)
    }

    private var chosen: [Int] { library.selectedVerses.map(\.verseNumber) }
    private func verse(_ number: Int) throws -> BibleVerse { try #require(library.cachedSortedVerses.first { $0.verseNumber == number }) }

    @Test func shiftExtendsFromTheVerseChosenLast() throws {
        library.selectVerse(try verse(4))
        library.extendVerseSelection(to: try verse(8))
        #expect(chosen == [4, 6, 8])
        library.extendVerseSelection(to: try verse(1))
        #expect(chosen == [1, 2, 4], "to the other side of it")
        library.toggleVerseSelection(try verse(8))
        library.extendVerseSelection(to: try verse(6))
        #expect(chosen == [6, 8], "⌘-click chose where it starts")
    }

    @Test func theArrowsMoveOneEndOfIt() throws {
        library.selectVerse(try verse(4))
        #expect(library.moveVerseSelection(1, extending: true)?.verseNumber == 6)
        #expect(chosen == [4, 6])
        _ = library.moveVerseSelection(-1, extending: true)
        #expect(library.moveVerseSelection(-1, extending: true)?.verseNumber == 2)
        #expect(chosen == [2, 4])
        #expect(library.moveVerseSelection(-1, extending: true)?.verseNumber == 1)
        #expect(library.moveVerseSelection(-1, extending: true)?.verseNumber == 1, "there is none above")
        #expect(chosen == [1, 2, 4])
        #expect(library.moveVerseSelection(1, extending: false)?.verseNumber == 6)
        #expect(chosen == [6])
    }

    /// What one translation prints as 4 and 5 is one verse in the other.
    @Test func anotherTranslationKeepsWhatWasChosen() throws {
        let other = BibleModule(name: "Alta", abbreviation: "ALT", language: "ro", sourceFormat: "test")
        let book = BibleBook(name: "Ioan", bookNumber: 4, testament: "NT", abbreviation: "In"), chapter = BibleChapter(chapterNumber: 3)
        gospel.context.insert(other)
        book.module = other
        chapter.book = book
        for number in 1...8 {
            let verse = BibleVerse(verseNumber: number, text: "alt text \(number)")
            gospel.context.insert(verse)
            verse.chapter = chapter
        }
        library.selectVerse(try verse(4))
        library.selectModule(other)
        #expect(chosen == [4, 5])
        library.selectVerse(try verse(5))
        library.selectModule(gospel.module)
        #expect(chosen == [4])
        // Where none was, none is: the first one was added to the service in
        // place of the chapter.
        library.clearVerseSelection()
        library.selectModule(other)
        #expect(chosen == [])
    }

    @Test func theTranslationOfTheLastTimeIsOpened() throws {
        let defaults = try #require(UserDefaults(suiteName: "remembered-\(UUID().uuidString)"))
        defaults.set("Probă", forKey: "defaultBibleModuleName")
        let window = LibraryManager()
        window.openRememberedTranslation(in: gospel.context, defaults: defaults)
        #expect(window.selectedBibleModule?.id == gospel.module.id)

        defaults.set(false, forKey: "rememberLastModule")
        let another = LibraryManager()
        another.openRememberedTranslation(in: gospel.context, defaults: defaults)
        #expect(another.selectedBibleModule == nil)
    }
}

@Suite("Cross references — where they point")
@MainActor struct BibleTargetTests {
    @Test(arguments: [
        ("Rom.8.28", 45, 8, 28), ("Rom.8.28-Rom.8.30", 45, 8, 28), ("Bible.KJV:Rom.8.28", 45, 8, 28), ("45.8.28", 45, 8, 28),
        ("Ioan 3:16", 43, 3, 16), ("Ioan 3:16-18", 43, 3, 16), ("Exod 7-10", 2, 7, nil), ("Geneza 5", 1, 5, nil), ("Book 67 3:16", 67, 3, 16),
    ] as [(String, Int, Int, Int?)])
    func isRead(text: String, book: Int, chapter: Int, verse: Int?) throws {
        let target = try #require(BibleTarget(text))
        #expect(target.book == book)
        #expect(target.chapter == chapter)
        #expect(target.verse == verse)
    }

    @Test(arguments: ["64", "vezi și", "", "Ioan"])
    func isNotAPlace(text: String) { #expect(BibleTarget(text) == nil) }

    @Test func aCodedPlaceIsShownInWords() {
        #expect(BibleTarget.label("Rom.8.28-Rom.9.2", language: "ro") == "Romani 8:28-9:2")
        #expect(BibleTarget.label("Rom.8.28-30", language: "en") == "Romans 8:28-30")
        #expect(BibleTarget.label("Fapt 13:46", language: "ro") == "Fapt 13:46", "in words already")
    }

    @Test func theTranslationsOwnShortNamesComeFirst() throws {
        let gospel = try Gospel()
        for (name, number, short) in [("Filipeni", 50, "Fil"), ("Filimon", 57, "Flm"), ("Tobit", 67, "Tob")] {
            let book = BibleBook(name: name, bookNumber: number, testament: number > 66 ? "DC" : "NT", abbreviation: short)
            gospel.context.insert(book)
            book.module = gospel.module
        }
        func number(_ text: String) -> Int? { BibleTarget(text)?.book(in: gospel.module)?.bookNumber }
        #expect(number("Fil 1:3") == 50)
        #expect(number("Flm 1:3") == 57)
        #expect(number("Tob 4:2") == 67)
        #expect(number("In 3:16") == 43)
        #expect(number("John.3.16") == 43)
        #expect(number("Rom 8:1") == nil, "a book this translation does not have")
    }
}
