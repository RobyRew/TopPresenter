//
//  LiveOutputTests.swift
//  TopPresenterTests
//
//  The output hand-over (what a show lets go of), the session runner's start
//  position, the palette's verse snapshot and the reference parser's book
//  choice.
//

import Testing
import Foundation
import SwiftData
import CoreGraphics
import SwiftUI
@testable import TopPresenter

private func memoryContainer() throws -> ModelContainer {
    try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
}

// MARK: - What a show lets go of

@MainActor
@Suite("Live output — a show releases the previous content's state")
struct OutputHandoverTests {
    @Test func aSongReplacesTheBibleAnchor() {
        let pm = makeTestManager()
        let module = UUID()
        pm.showBibleVerse(text: "Fiindcă atât de mult a iubit Dumnezeu lumea", reference: "Ioan 3:16",
                          translationName: "VDC", bookNumber: 43, bookName: "Ioan", chapter: 3,
                          verseStart: 16, verseEnd: 16, translation: "VDC", moduleID: module)
        #expect(pm.bibleLiveAnchor?.moduleID == module)

        pm.showSongVerse(text: "Cât de mare ești", title: "Cât de mare ești", verseLabel: "Verse 1")
        #expect(pm.bibleLiveAnchor == nil,
                "the anchor outlived the passage, so the Bible panel could put verses back over the song")
    }

    @Test func aPassageWithoutCoordinatesDropsTheOldAnchor() {
        let pm = makeTestManager()
        pm.showBibleVerse(text: "a", reference: "Ioan 3:16", bookNumber: 43, chapter: 3,
                          verseStart: 16, verseEnd: 16, translation: "VDC")
        pm.showBibleVerse(text: "b", reference: "Psalmul 23")
        #expect(pm.bibleLiveAnchor == nil)
    }

    @Test func theLiveSongIsKnownUntilSomethingElseShows() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let song = SongFactory.create(title: "Mare ești Tu", context: ctx)
        let pm = makeTestManager()
        pm.showSongVerse(text: "x", title: song.title, verseLabel: "Verse 1", song: song,
                         version: song.activeVersion)
        #expect(pm.liveSongID == song.id)
        pm.showCustomText(text: "Anunțuri", title: "Anunțuri")
        #expect(pm.liveSongID == nil)
        #expect(pm.liveCustomSlideID == nil)
    }

    @Test func aReplacedPDFIsNoLongerLive() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 150)
        let pdf = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<3 { pdf.beginPDFPage(nil); pdf.endPDFPage() }
        pdf.closePDF()
        defer { try? FileManager.default.removeItem(at: url) }

        let pm = makeTestManager()
        pm.showDocument(url: url, page: 1)
        #expect(pm.isPresentingDocument)
        pm.showSongVerse(text: "x", title: "t", verseLabel: "Verse 1")
        #expect(!pm.isPresentingDocument)
        #expect(pm.documentURL == nil,
                "the Media arrows kept paging the PDF back over the song")
        pm.turnDocumentPage(by: 1)
        #expect(pm.liveContent.contentType == .song)
    }

    @Test func clearingForgetsEveryLiveIdentity() {
        let pm = makeTestManager()
        pm.showCustomText(text: "x", title: "t", slideID: UUID())
        #expect(pm.liveCustomSlideID != nil)
        pm.clearOutput()
        #expect(pm.liveCustomSlideID == nil)
        #expect(pm.liveSongID == nil)
        #expect(pm.bibleLiveAnchor == nil)
    }
}

// MARK: - Starting a session at a row

@MainActor
@Suite("Session runner — starting at a clicked row")
struct SessionStartAtTests {
    @Test func startingAtARowPresentsOnlyThatRow() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let schedule = ServiceSchedule(name: "Duminică")
        ctx.insert(schedule)
        for i in 0..<3 {
            let item = ScheduleItem(title: "T\(i)", itemType: "text", content: "c\(i)", order: i)
            ctx.insert(item)
            item.schedule = schedule
        }
        try ctx.save()

        let pm = makeTestManager()
        let runner = SessionRunner()
        runner.pm = pm
        runner.start(schedule, at: 2, context: ctx)
        #expect(runner.itemIndex == 2)
        #expect(pm.liveContent.mainText == "c2")
    }
}

// MARK: - The palette's verses belong to the shown translation

@MainActor
@Suite("Palette snapshot — verses only from the translation shown")
struct PaletteSnapshotModuleTests {
    @Test func anotherModulesVersesAreNotServed() {
        let index = SearchIndex()
        let snapshot = index.snapshot(verseModule: UUID())
        #expect(snapshot.verses.isEmpty)
        #expect(snapshot.books.isEmpty)
        #expect(index.publishedVerseModuleID == nil)
    }
}

// MARK: - Reference parser: which book a reference names

@Suite("Reference parser — the chapter decides between books")
struct ReferenceParserBookChoiceTests {
    private func book(_ number: Int, _ name: String, chapters: Int,
                      counts: [Int: Int] = [:]) -> BookIndexEntry {
        BookIndexEntry(moduleID: UUID(), bookNumber: number, name: name, folded: searchFold(name),
                       abbreviationFolded: "", chapterCount: chapters, verseCounts: counts)
    }

    /// Names as an OSIS or USFM import has them: no abbreviations at all.
    private var english: [BookIndexEntry] {
        [book(7, "Judges", chapters: 21), book(11, "1 Kings", chapters: 22),
         book(27, "Daniel", chapters: 2, counts: [6: 28, 8: 27]),
         book(40, "Matthew", chapters: 28, counts: [5: 48, 7: 29]),
         book(41, "Mark", chapters: 16), book(42, "Luke", chapters: 24),
         book(43, "John", chapters: 21), book(50, "Philippians", chapters: 4),
         book(54, "1 Timothy", chapters: 6), book(55, "2 Timothy", chapters: 4),
         book(57, "Philemon", chapters: 1), book(62, "1 John", chapters: 5),
         book(65, "Jude", chapters: 1)]
    }

    private func parse(_ query: String) -> BibleReferenceMatch? {
        BibleReferenceParser.parse(query, books: english)
    }

    @Test func booksThatShareAPrefix() {
        #expect(parse("Phil 4:13")?.bookNumber == 50, "Philemon has one chapter; this was nil")
        #expect(parse("Phil 1:6")?.bookNumber == 50, "this opened Philemon 1:6")
        #expect(parse("Phlm 1:6")?.bookNumber == 57)
        #expect(parse("Jud 6:1")?.bookNumber == 7)
    }

    @Test func aChapterPastTheEndDoesNotOpenAnotherBook() {
        let books = [book(43, "Ioan", chapters: 21), book(63, "2 Ioan", chapters: 1, counts: [1: 13]),
                     book(64, "3 Ioan", chapters: 1, counts: [1: 15]), book(65, "Iuda", chapters: 1, counts: [1: 25])]
        #expect(BibleReferenceParser.parse("Ioan 22", books: books) == nil, "this opened 2 Ioan 1")
        let jude = BibleReferenceParser.parse("Iuda 3", books: books)
        #expect(jude?.bookNumber == 65)
        #expect(jude?.chapter == 1)
        #expect(jude?.verseStart == 3)
        #expect(BibleReferenceParser.parse("2 Ioan 5", books: books)?.bookNumber == 63)
    }

    @Test func ordinalsAsRomanNumeralsOrWords() {
        #expect(parse("II Timothy 3:16")?.bookNumber == 55, "this opened 1 Timothy")
        #expect(parse("I John 4:8")?.bookNumber == 62, "this opened the Gospel of John")
        #expect(parse("first john 1:9")?.bookNumber == 62)
        #expect(parse("1 Jn 1:9")?.bookNumber == 62)
    }

    @Test func separatorsAndRanges() {
        let comma = parse("John 3,16")
        #expect(comma?.chapter == 3)
        #expect(comma?.verseStart == 16)
        #expect(parse("John 3.16")?.verseStart == 16)
        let dash = parse("John 3:16–18")
        #expect(dash?.verseStart == 16)
        #expect(dash?.verseEnd == 18)
        let cross = parse("Matthew 5:1-7:29")
        #expect(cross?.chapter == 5)
        #expect(cross?.verseStart == 1)
        #expect(cross?.verseEnd == 48, "a range into the next chapter reads to the end of this one")
    }

    @Test func oneChapterBooksAndPartialModules() {
        let jude = parse("Jude 3")
        #expect(jude?.bookNumber == 65)
        #expect(jude?.chapter == 1)
        #expect(jude?.verseStart == 3)
        let daniel = parse("Daniel 8:1")
        #expect(daniel?.chapter == 8, "chapter 8 exists although the module holds only two chapters")
        #expect(parse("Daniel 7:1") == nil)
    }

    @Test func standardAbbreviations() {
        #expect(parse("Jn 3:16")?.bookNumber == 43)
        #expect(parse("Mk 1:1")?.bookNumber == 41)
        #expect(parse("Lk 2:1")?.bookNumber == 42)
        #expect(parse("1 Kgs 18:21")?.bookNumber == 11)
    }
}

// MARK: - Re-importing an edited session

@MainActor
@Suite("Session import — an edited session and the duplicate policy")
struct SessionReimportTests {
    /// A library holding session S with text "A", and an archive of S with "B".
    private func setUp() throws -> (ModelContainer, ServiceSchedule, Data) {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let schedule = SessionService.createSession(name: "Duminică", context: ctx)
        let item = SessionService.append(.text(title: "Anunț", content: "B"), to: schedule, context: ctx)
        let archive = try SessionArchiveService.export(schedule)
        item.content = "A"
        try ctx.save()
        return (container, schedule, archive)
    }

    @Test func replaceRewritesTheItems() throws {
        let (container, schedule, archive) = try setUp()
        let ctx = container.mainContext
        let result = try SessionArchiveService.importSession(archive, context: ctx, policy: .replace)
        #expect(result.outcome == .replaced, "an edited session counted as one already imported")
        #expect(result.schedule.id == schedule.id)
        #expect(schedule.sortedItems.map(\.content) == ["B"])
        #expect(try ctx.fetch(FetchDescriptor<ServiceSchedule>()).count == 1)
    }

    @Test func skipKeepsTheLocalSession() throws {
        let (container, schedule, archive) = try setUp()
        let result = try SessionArchiveService.importSession(archive, context: container.mainContext, policy: .skip)
        #expect(result.outcome == .skipped)
        #expect(schedule.sortedItems.map(\.content) == ["A"])
    }

    @Test func keepBothAddsACopyWithItsOwnIdentity() throws {
        let (container, schedule, archive) = try setUp()
        let ctx = container.mainContext
        let result = try SessionArchiveService.importSession(archive, context: ctx, policy: .keepBoth)
        #expect(result.outcome == .imported)
        #expect(try ctx.fetch(FetchDescriptor<ServiceSchedule>()).count == 2)
        #expect(result.schedule.portableID != schedule.portableID)
    }
}

// MARK: - Auto-fit measures what is drawn

@MainActor
@Suite("Auto-fit — weight, letter spacing, the box's own switch")
struct AutoFitMeasurementTests {
    private let text = String(repeating: "Mare ești Tu, Doamne, cântă inima mea ", count: 12)
    private let box = CGSize(width: 900, height: 320)

    @Test func aBoxSetToFitShrinksWithTheGlobalSwitchOff() {
        let pm = makeTestManager()
        pm.autoFitVerseFont = false
        let size = pm.fittedVerseFontSize(text: text, boxSize: box, maxSize: 96, padding: 10,
                                          fontName: "", lineSpacing: 1)
        #expect(size < 96, "the global switch made a box set to fit truncate instead")
    }

    @Test func boldAndLetterSpacedTextIsMeasuredAsDrawn() {
        let pm = makeTestManager()
        let regular = pm.fittedVerseFontSize(text: text, boxSize: box, maxSize: 96, padding: 10,
                                             fontName: "", lineSpacing: 1)
        let bold = pm.fittedVerseFontSize(text: text, boxSize: box, maxSize: 96, padding: 10,
                                          fontName: "", lineSpacing: 1, weight: .heavy)
        let spaced = pm.fittedVerseFontSize(text: text, boxSize: box, maxSize: 96, padding: 10,
                                            fontName: "", lineSpacing: 1, tracking: 6)
        #expect(bold < regular, "bold text was measured at regular weight and overflowed")
        #expect(spaced < regular, "letter spacing was not measured")
    }

    @Test func aDeletedChordBoxNoLongerHidesTheLyrics() {
        let pm = makeTestManager()
        pm.setSectionVisible(true, for: .chords, in: "song")
        #expect(pm.chordsReplaceVerse(in: "song", hasChartLines: true))
        pm.removeSection(.chords, in: "song")
        #expect(!pm.chordsReplaceVerse(in: "song", hasChartLines: true),
                "deleting the chord box hid the lyrics of every song with chords")
    }
}
