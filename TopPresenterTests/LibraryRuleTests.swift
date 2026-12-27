//
//  LibraryRuleTests.swift
//  TopPresenterTests
//
//  Deleting in bulk, sections, ranking, splitting into slides.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

/// The delete of seventy Bibles beach-balled even after it moved to its own
/// actor, and the CoreData log said why: a `wal_checkpoint(TRUNCATE)` and an
/// `incremental_vacuum` after EVERY save, each taking an exclusive store lock
/// that stalls the main thread's next read.
///
/// The cure is to stop faulting two million objects into memory to delete them.
/// `modelContext.delete(model:where:)` is an `NSBatchDeleteRequest` — it runs
/// as SQL and never builds the objects. The question this suite answers, before
/// any of it is relied on, is whether that SQL path still honours the
/// `.cascade` delete rules four levels deep. If it does not, batch-deleting a
/// module leaves 31 000 orphaned verses per Bible — a silently growing store,
/// which is far worse than being slow.
@Suite("Bulk delete")
struct BulkDeleteSpike {

    /// On DISK deliberately: batch delete is a store-level operation and an
    /// in-memory store is not the thing being shipped.
    private func makeDiskContainer() throws -> (ModelContainer, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tp-bulk-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(url: dir.appendingPathComponent("store.sqlite"))]
        )
        return (container, dir)
    }

    private func seedModule(_ ctx: ModelContext, name: String,
                           books: Int = 3, chapters: Int = 4, verses: Int = 25) {
        let module = BibleModule(name: name, abbreviation: name, sourceFormat: "test")
        ctx.insert(module)
        for b in 0..<books {
            let book = BibleBook(name: "\(name) B\(b)", bookNumber: b, testament: "OT")
            book.module = module
            for c in 0..<chapters {
                let chapter = BibleChapter(chapterNumber: c)
                chapter.book = book
                for v in 0..<verses {
                    let verse = BibleVerse(verseNumber: v, text: "\(name) \(b):\(c):\(v)")
                    verse.chapter = chapter
                }
            }
        }
    }

    @Test func batchDeletingAModuleCascadesAllTheWayDownToVerses() throws {
        let (container, dir) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ctx = ModelContext(container)

        seedModule(ctx, name: "GONE")
        seedModule(ctx, name: "KEPT")
        try ctx.save()

        #expect(try ctx.fetchCount(FetchDescriptor<BibleVerse>()) == 600)

        let doomed = try #require(
            try ctx.fetch(FetchDescriptor<BibleModule>(predicate: #Predicate { $0.name == "GONE" })).first
        ).id
        try ctx.delete(model: BibleModule.self, where: #Predicate { $0.id == doomed })
        try ctx.save()

        // A batch delete does not update the in-memory graph, so read through a
        // context that never saw the rows.
        let fresh = ModelContext(container)
        #expect(try fresh.fetchCount(FetchDescriptor<BibleModule>()) == 1)
        #expect(try fresh.fetchCount(FetchDescriptor<BibleBook>()) == 3,
                "cascade stopped before books")
        #expect(try fresh.fetchCount(FetchDescriptor<BibleChapter>()) == 12,
                "cascade stopped before chapters")
        #expect(try fresh.fetchCount(FetchDescriptor<BibleVerse>()) == 300,
                "cascade stopped before verses — batch delete would orphan them")
    }

    /// Documented finding, not a live test: the bottom-up fallback is IMPOSSIBLE.
    ///
    /// `#Predicate<BibleVerse> { $0.chapter?.book?.module?.id == id }` compiles
    /// and then **aborts the process** at fetch time — a three-hop optional
    /// traversal is more than SwiftData's predicate backend can lower to SQL.
    /// It is left written down because the obvious reaction to a cascade that
    /// did not reach far enough would be to reach up from the leaves, and that
    /// road ends in a crash rather than in a wrong number.

    /// Does a context that is ALREADY holding a module notice the SQL delete?
    ///
    /// It does, and that is worth knowing precisely, because the two obvious
    /// remedies are both unavailable or harmful: `ModelContext` has no
    /// `reset()` (that is an NSManagedObjectContext API), and a blanket
    /// `rollback()` would throw away any unsaved edit the user had in flight.
    ///
    /// Neither is needed. FETCHES go to the store, so `@Query` and every
    /// descriptor-based read return the truth the moment the delete commits.
    ///
    /// What does NOT fix itself is a strong reference someone already holds —
    /// `LibraryManager.selectedBibleModule` and friends. Those point at rows
    /// that are gone, and clearing them is the caller's job. That is why
    /// `LibraryTaskRunner` tears the selection down rather than trusting the
    /// context to do it.
    @Test func fetchesSeeTheBatchDeleteImmediately() throws {
        let (container, dir) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }

        let writer = ModelContext(container)
        seedModule(writer, name: "GONE")
        seedModule(writer, name: "KEPT")
        try writer.save()

        // Stand in for the main context: fetch both, so both are materialized.
        let live = ModelContext(container)
        let before = try live.fetch(FetchDescriptor<BibleModule>(sortBy: [SortDescriptor(\.name)]))
        #expect(before.count == 2)

        let doomed = try #require(before.first).id      // "GONE" sorts before "KEPT"
        try writer.delete(model: BibleModule.self, where: #Predicate { $0.id == doomed })
        try writer.save()

        #expect(try live.fetchCount(FetchDescriptor<BibleModule>()) == 1,
                "the live context is still serving a module that no longer exists")
        #expect(try live.fetch(FetchDescriptor<BibleModule>()).map(\.name) == ["KEPT"])
        #expect(try live.fetchCount(FetchDescriptor<BibleVerse>()) == 300,
                "the survivor's verses went with it, or the doomed module's did not")
    }

    /// What the fix is actually worth, on a Bible the size of a real one.
    ///
    /// Measured when this landed: **7.97 s via the object graph, 0.17 s via the
    /// batch delete** — 47x, for one module. Seventy of them is the difference
    /// between nine minutes and twelve seconds, which is exactly the complaint.
    ///
    /// The ratio is asserted rather than an absolute time, so the guard means
    /// the same thing on a slower machine. It exists to catch a REGRESSION —
    /// someone reinstating `context.delete(module)` — not to police the number.
    @Test func batchDeleteIsOrdersOfMagnitudeFasterThanTheObjectGraph() throws {
        let (container, dir) = try makeDiskContainer()
        defer { try? FileManager.default.removeItem(at: dir) }

        // A third of a Bible, ~10 000 verses each: the longer way takes most of a minute with a whole one.
        let ctx = ModelContext(container)
        seedModule(ctx, name: "GRAPH", books: 22, chapters: 20, verses: 24)
        seedModule(ctx, name: "BATCH", books: 22, chapters: 20, verses: 24)
        try ctx.save()

        let graphStart = Date()
        let viaGraph = try #require(
            try ctx.fetch(FetchDescriptor<BibleModule>(predicate: #Predicate { $0.name == "GRAPH" })).first)
        ctx.delete(viaGraph)
        try ctx.save()
        let graphSeconds = Date().timeIntervalSince(graphStart)

        let batchStart = Date()
        let doomed = try #require(
            try ctx.fetch(FetchDescriptor<BibleModule>(predicate: #Predicate { $0.name == "BATCH" })).first).id
        try ctx.delete(model: BibleModule.self, where: #Predicate { $0.id == doomed })
        try ctx.save()
        let batchSeconds = Date().timeIntervalSince(batchStart)

        let fresh = ModelContext(container)
        #expect(try fresh.fetchCount(FetchDescriptor<BibleVerse>()) == 0)
        #expect(batchSeconds * 5 < graphSeconds,
                "batch \(String(format: "%.2f", batchSeconds))s vs graph \(String(format: "%.2f", graphSeconds))s — expected far faster, so the bulk path has probably fallen back to faulting the whole graph again")
    }
}

// MARK: - PDF as media

/// PDF is the one page-based format macOS renders natively, so it is the one
/// TopPresenter accepts. These tests draw a REAL PDF and rasterise it, because
/// "it compiled" says nothing about whether a page arrives as a visible image
/// or as a blank rectangle.
@Suite("PDF media")
struct PDFMediaTests {

    /// A two-page PDF: page 1 portrait, page 2 landscape, each filled with a
    /// solid colour so the render can be checked by sampling a pixel.
    private func makePDF(at url: URL) throws {
        let portrait = CGRect(x: 0, y: 0, width: 200, height: 400)
        let landscape = CGRect(x: 0, y: 0, width: 400, height: 200)
        var box = portrait
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for (rect, color) in [(portrait, CGColor(red: 1, green: 0, blue: 0, alpha: 1)),
                              (landscape, CGColor(red: 0, green: 0, blue: 1, alpha: 1))] {
            var pageBox = rect
            ctx.beginPage(mediaBox: &pageBox)
            ctx.setFillColor(color)
            ctx.fill(rect)
            ctx.endPage()
        }
        ctx.closePDF()
    }

    private func withPDF<T>(_ body: (URL) throws -> T) throws -> T {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tp-\(UUID().uuidString).pdf")
        try makePDF(at: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try body(url)
    }

    @Test func countsPages() throws {
        try withPDF { url in
            #expect(DocumentPages.contents(of: url).pageCount == 2)
        }
    }

    @Test func nonPDFReportsNoPagesRatherThanCrashing() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tp-\(UUID().uuidString).pdf")
        try Data("this is not a pdf".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(DocumentPages.contents(of: url).pageCount == 0)
        #expect(DocumentPages.render(url: url, page: 0) == nil)
    }

    @Test func rendersAPageAsAnImageOfTheRightShape() throws {
        try withPDF { url in
            let page = try #require(DocumentPages.render(url: url, page: 0, maxPixels: 800))
            // Portrait 200x400 → taller than wide, whatever the scale.
            #expect(page.size.height > page.size.width)

            let landscape = try #require(DocumentPages.render(url: url, page: 1, maxPixels: 800))
            #expect(landscape.size.width > landscape.size.height,
                    "page 2 is 400x200 and came back \(landscape.size) — the render is not following page geometry")
        }
    }

    /// The failure this guards is invisible in a unit test that only checks
    /// sizes: a PDF page has no background, so drawing it without filling white
    /// first gives a transparent bitmap that projects as black.
    @Test func pageContentIsActuallyDrawnAndNotTransparent() throws {
        try withPDF { url in
            let image = try #require(DocumentPages.render(url: url, page: 0, maxPixels: 200))
            let cg = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let bitmap = NSBitmapImageRep(cgImage: cg)
            let middle = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2,
                                                     y: bitmap.pixelsHigh / 2))
            #expect(middle.alphaComponent > 0.99, "the page came out transparent")
            // The fixture's page one is solid red.
            #expect(middle.redComponent > 0.8 && middle.greenComponent < 0.2,
                    "expected the page's red fill, got \(middle)")
        }
    }

    @Test func outOfRangePagesAreRefused() throws {
        try withPDF { url in
            #expect(DocumentPages.render(url: url, page: -1) == nil)
            #expect(DocumentPages.render(url: url, page: 2) == nil)
        }
    }

    /// The import side has to file a `.pdf` as media, and must not have started
    /// claiming anything else along the way.
    @Test func pdfClassifiesAsDocumentMedia() {
        #expect(MediaKind.classify(extension: "pdf") == .document)
        #expect(MediaKind.classify(extension: "PDF") == .document)
        // A PowerPoint file is one too. Imported among other files it is a song,
        // until the import sheet is told otherwise.
        #expect(MediaKind.classify(extension: "pptx") == .document)
        #expect(DragDropImportHandler.classify(URL(filePath: "/tmp/a.pptx")).kind == .song)
        #expect(ImportCatalog.importable.contains { $0.fileExtensions.contains("pdf") })
    }
}

// MARK: - Scanning a folder of .tptheme packages

/// Selecting the unzipped theme pack must find the themes inside it.
///
/// This is what the themes-1 release tells people to do — "unzip, then Import →
/// choose the folder" — and it came back with nothing when tried by hand.
@Suite("Theme folder scanning")
struct ThemeFolderScanTests {

    /// A `.tptheme` is a DIRECTORY, so the fixture has to be one too.
    private func makePack(at root: URL, names: [String]) throws {
        for name in names {
            let pkg = root.appendingPathComponent("\(name).tptheme")
            try FileManager.default.createDirectory(at: pkg.appendingPathComponent("media"),
                                                    withIntermediateDirectories: true)
            let payload: [String: Any] = [
                "name": name, "format": "all", "version": 1,
                "themeID": UUID().uuidString, "assets": [], "payload": [:],
            ]
            try JSONSerialization.data(withJSONObject: payload)
                .write(to: pkg.appendingPathComponent("theme.json"))
        }
    }

    @Test func scanningTheParentFolderFindsEveryThemePackage() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tp-themes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try makePack(at: root, names: ["Grafit", "Indigo", "Cer înstelat"])

        let result = ImportScanner.scan([root])
        let found = result.files.filter { $0.pathExtension == "tptheme" }
        #expect(found.count == 3,
                "found \(found.count) themes instead of 3; all files = \(result.files.map(\.lastPathComponent))")
    }

    /// And the package must be taken WHOLE, never walked into: its theme.json
    /// and its media are parts of one document, not loose importable files.
    @Test func aThemePackageIsNotWalkedIntoAsLooseFiles() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("tp-themes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try makePack(at: root, names: ["Grafit"])

        let result = ImportScanner.scan([root])
        #expect(!result.files.contains { $0.lastPathComponent == "theme.json" },
                "the package was walked into and its theme.json picked up as a loose file")
    }

    /// `tptheme` has to be in the directory-source set, or the walk treats the
    /// package as an ordinary folder.
    @Test func themeIsRegisteredAsADirectorySource() {
        #expect(ImportCatalog.directoryExtensions.contains("tptheme"),
                "directoryExtensions = \(ImportCatalog.directoryExtensions.sorted())")
    }
}

// MARK: - Song sections: kind + label

@Suite("Song section kinds")
struct SongSectionKindTests {

    @Test func classifiesTheVocabularyImportersActuallyWrite() {
        #expect(SongSectionKind.classify("verse") == .verse)
        #expect(SongSectionKind.classify("Strofa 2") == .verse)
        #expect(SongSectionKind.classify("Estrofa") == .verse)
        #expect(SongSectionKind.classify("chorus") == .chorus)
        #expect(SongSectionKind.classify("Refren") == .chorus)
        #expect(SongSectionKind.classify("Estribillo") == .chorus)
        #expect(SongSectionKind.classify("bridge") == .bridge)
        #expect(SongSectionKind.classify("Punte") == .bridge)
    }

    /// The failure this ordering exists to prevent: "prechorus" contains
    /// "chorus", so a naive contains-match files every pre-chorus as a chorus.
    @Test func preChorusIsNotAChorus() {
        #expect(SongSectionKind.classify("prechorus") == .prechorus)
        #expect(SongSectionKind.classify("Pre-Chorus") == .prechorus)
        #expect(SongSectionKind.classify("Pre-refren") == .prechorus)
    }

    /// Forcing an unrecognised kind into `.verse` would renumber the verses on
    /// the projector, so anything unknown has to land in `.other`.
    @Test func unknownWordsStayOther() {
        #expect(SongSectionKind.classify("zzz") == .other)
        #expect(SongSectionKind.classify("") == .other)
    }
}

@Suite("Song section labels")
@MainActor
struct SongSectionLabelingTests {

    /// The shape the operator asked for: a verse says where it is in the song.
    @Test func versesAreNumberedAgainstTheVerseCount() {
        let labels = SongSectionLabeling.names(
            forTypes: ["verse", "chorus", "verse", "chorus", "verse", "verse"]).map { $0.text() }
        #expect(labels[0] == "1/4")
        #expect(labels[2] == "2/4")
        #expect(labels[4] == "3/4")
        #expect(labels[5] == "4/4")
    }

    /// Choruses are counted among CHORUSES, not among all sections — a song
    /// with one chorus must not label it "1/1".
    @Test func aSingleChorusIsNamedNotNumbered() {
        let labels = SongSectionLabeling.names(forTypes: ["verse", "chorus", "verse"]).map { $0.text() }
        #expect(labels[1] == SongSectionKind.chorus.localizedName)
    }

    @Test func twoChorusesAreNumbered() {
        let labels = SongSectionLabeling.names(forTypes: ["chorus", "chorus"]).map { $0.text() }
        #expect(labels[0] == "\(SongSectionKind.chorus.localizedName) 1")
        #expect(labels[1] == "\(SongSectionKind.chorus.localizedName) 2")
    }

    /// A one-verse song has no position to report, so it gets the word.
    @Test func aLoneVerseIsNamed() {
        #expect(SongSectionLabeling.names(forTypes: ["verse"]).map { $0.text() } == [SongSectionKind.verse.localizedName])
    }
}

// MARK: - Creating a song by hand

@Suite("Song creation")
@MainActor
struct SongFactoryTests {

    private func context() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
    }

    /// A created song must be immediately editable AND presentable: a version
    /// with a section to type into, and a flattened verse so the presenter has
    /// something to show before the first save.
    @Test func aNewSongArrivesReadyToEdit() throws {
        let ctx = try context()
        let song = SongFactory.create(title: "Test", context: ctx)
        #expect(song.title == "Test")
        #expect(song.collection != nil)
        #expect(song.versions.count == 1)
        #expect(song.activeVersion?.sections.count == 1)
        #expect(song.verses.count == 1)
    }

    /// `originalVersionID` drives `activeVersion`; leaving it empty would make
    /// the song depend on relationship ordering, which SwiftData does not fix.
    @Test func theCreatedVersionIsTheOriginal() throws {
        let ctx = try context()
        let song = SongFactory.create(context: ctx)
        #expect(song.originalVersionID == song.versions.first?.id.uuidString)
    }

    /// Two songs share one collection — matched on `sourceFormat`, so renaming
    /// it does not start a second one beside it.
    @Test func songsShareOneCollectionEvenAfterItIsRenamed() throws {
        let ctx = try context()
        let first = SongFactory.create(context: ctx)
        first.collection?.name = "Renamed by the operator"
        let second = SongFactory.create(context: ctx)
        #expect(first.collection?.id == second.collection?.id)
        #expect(try ctx.fetchCount(FetchDescriptor<SongCollection>()) == 1)
    }
}

// MARK: - Bible navigation by coordinate

@Suite("Bible navigator")
@MainActor
struct BibleNavigatorTests {

    /// Two books: book 1 has chapters 1-3, book 2 has chapters 1-2. Book 3 is
    /// deliberately EMPTY — a partial module carries books with no text, and
    /// stepping has to walk past them rather than land on nothing.
    private func seed(_ ctx: ModelContext) -> UUID {
        let module = BibleModule(name: "Nav", abbreviation: "NAV", sourceFormat: "test")
        ctx.insert(module)
        for (bookNumber, chapters) in [(1, 3), (2, 2), (3, 0), (4, 1)] {
            let book = BibleBook(name: "B\(bookNumber)", bookNumber: bookNumber, testament: "OT")
            book.module = module
            // `1...0` traps before a `where` clause ever runs, and book 3 is
            // deliberately empty — the range has to be built from a stride.
            for c in stride(from: 1, through: chapters, by: 1) {
                let chapter = BibleChapter(chapterNumber: c)
                chapter.book = book
                for v in 1...5 {
                    let verse = BibleVerse(verseNumber: v, text: "B\(bookNumber) \(c):\(v)")
                    verse.chapter = chapter
                }
            }
        }
        try? ctx.save()
        return module.id
    }

    private func context() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
    }

    @Test func resolvesAPassageWithItsVersesInOrder() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let nav = BibleNavigator()
        let passage = try #require(nav.passage(moduleID: moduleID, bookNumber: 1, chapter: 2, in: ctx))
        #expect(passage.book.bookNumber == 1)
        #expect(passage.chapter.chapterNumber == 2)
        #expect(passage.verses.map(\.verseNumber) == [1, 2, 3, 4, 5])
    }

    /// The list of the translations read all of each of them, with its foreword,
    /// for every letter that was typed in its filter.
    /// A name that is not there was looked for in all translations with each
    /// question, and a service asks for each reading ten times.
    @Test func aMissingTranslationIsLookedForOncePerChange() throws {
        let ctx = try context(), other = ModelContext(ctx.container), nav = BibleNavigator()
        _ = seed(ctx)
        #expect(nav.module(abbreviation: "vdc", in: ctx) == nil)
        other.insert(BibleModule(name: "Cornilescu", abbreviation: "VDC", language: "ro", sourceFormat: "test"))
        try other.save()
        #expect(nav.module(abbreviation: "vdc", in: ctx) == nil)
        #expect(nav.module(abbreviation: "vdc", in: other) != nil, "asked in another library")
        nav.forgetTranslations()
        #expect(nav.module(abbreviation: "vdc", in: ctx) != nil)
    }

    /// The first of twenty Bibles of an import can be opened before the last.
    @Test func aViewWithTheListIsToldOfANewOne() throws {
        let ctx = try context(), nav = BibleNavigator()
        _ = seed(ctx)
        let told = Told()
        withObservationTracking { _ = nav.translations(in: ctx) } onChange: { told.count += 1 }
        #expect(told.count == 0)
        nav.forgetTranslations()
        #expect(told.count == 1)
    }

    private final class Told: @unchecked Sendable { var count = 0 }

    @Test func theListOfTranslationsIsReadOncePerChange() throws {
        let ctx = try context(), other = ModelContext(ctx.container)
        let moduleID = seed(ctx), nav = BibleNavigator()
        try ctx.save()
        let names = nav.translations(in: ctx).map(\.name)
        #expect(nav.translations(in: ctx).map(\.id) == [moduleID])
        #expect(BibleScope(id: moduleID, added: .now, isIncomplete: false, in: ctx).label == String(localized: "Old Testament", comment: "Section header"))
        let second = BibleModule(name: "A doua", abbreviation: "AD", language: "ro", sourceFormat: "test")
        other.insert(second)
        try other.save()
        #expect(nav.translations(in: ctx).map(\.name) == names)
        #expect(Set(nav.translations(in: other).map(\.name)) == Set(names + ["A doua"]), "an opened file has its own")
        Notification.Name.postLibraryChange(.song)
        Notification.Name.postLibraryChange(.bible)
        let all = nav.translations(in: ctx)
        #expect(Set(all.map(\.name)) == Set(names + ["A doua"]))
        #expect(all.first { $0.id == second.id }.map { "\($0.shortName) \($0.language) \($0.words.contains("doua"))" } == "AD ro true")
    }

    @Test func aCoordinateThatDoesNotExistResolvesToNothing() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let nav = BibleNavigator()
        #expect(nav.passage(moduleID: moduleID, bookNumber: 1, chapter: 99, in: ctx) == nil)
    }

    @Test func stepsWithinABook() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let nav = BibleNavigator()
        let next = nav.adjacentChapter(moduleID: moduleID, bookNumber: 1, chapter: 1,
                                       direction: 1, in: ctx)
        #expect(next?.bookNumber == 1)
        #expect(next?.chapter == 2)
    }

    /// The live path used to stop dead at the last chapter of a book, so a
    /// reading could not continue past it.
    @Test func stepsIntoTheNextBook() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let nav = BibleNavigator()
        let next = nav.adjacentChapter(moduleID: moduleID, bookNumber: 1, chapter: 3,
                                       direction: 1, in: ctx)
        #expect(next?.bookNumber == 2)
        #expect(next?.chapter == 1)
    }

    @Test func steppingBackLandsOnTheLastChapterOfThePreviousBook() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let nav = BibleNavigator()
        let prev = nav.adjacentChapter(moduleID: moduleID, bookNumber: 2, chapter: 1,
                                       direction: -1, in: ctx)
        #expect(prev?.bookNumber == 1)
        #expect(prev?.chapter == 3)
    }

    /// Book 3 has no chapters at all; stepping forward from book 2 must reach
    /// book 4 rather than returning a book with nothing to show.
    @Test func walksPastABookWithNoChapters() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let nav = BibleNavigator()
        let next = nav.adjacentChapter(moduleID: moduleID, bookNumber: 2, chapter: 2,
                                       direction: 1, in: ctx)
        #expect(next?.bookNumber == 4)
        #expect(next?.chapter == 1)
    }

    @Test func stoppingAtTheEndsOfTheModule() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let nav = BibleNavigator()
        #expect(nav.adjacentChapter(moduleID: moduleID, bookNumber: 1, chapter: 1,
                                    direction: -1, in: ctx) == nil)
        #expect(nav.adjacentChapter(moduleID: moduleID, bookNumber: 4, chapter: 1,
                                    direction: 1, in: ctx) == nil)
    }

    /// What the book list renders per row. It read `book.chapters.count`, which
    /// faults every chapter of every book on every render.
    @Test func reportsChapterCountsPerBook() throws {
        let ctx = try context()
        let moduleID = seed(ctx)
        let counts = BibleNavigator().chapterCounts(moduleID: moduleID, in: ctx)
        #expect(counts[1] == 3)
        #expect(counts[2] == 2)
        #expect(counts[3] == 0)
        #expect(counts[4] == 1)
    }

    @Test func findsAModuleByAbbreviationWhateverTheCase() throws {
        let ctx = try context()
        _ = seed(ctx)
        let nav = BibleNavigator()
        #expect(nav.module(abbreviation: "nav", in: ctx)?.abbreviation == "NAV")
        #expect(nav.module(abbreviation: "NAV", in: ctx)?.abbreviation == "NAV")
        #expect(nav.module(abbreviation: "nope", in: ctx) == nil)
    }
}

// MARK: - One ranking for both search boxes

@Suite("Song search ranking")
struct SongSearchRankingTests {

    private func entry(_ title: String, author: String = "", key: String = "") -> SongIndexEntry {
        SongIndexEntry(id: UUID(), title: title, author: author, language: "",
                       songNumber: "", songbookName: "", collectionID: nil,
                       collectionName: "", versionCount: 1, hasMedia: false,
                       verified: false, modifiedDate: .now, firstLine: "",
                       blob: searchFold("\(title) \(author)"),
                       songKey: key.isEmpty ? title : key,
                       sourceFormat: "", webHost: "", foldedTitle: searchFold(title))
    }

    /// What the settings offer for a category: the values the library has.
    @Test func theValuesOfTheLibraryAreOfferedMostCommonFirst() async {
        let songs = [entry("Unu", author: "Ion"), entry("Doi", author: "Șerban"), entry("Trei"), entry("Patru", author: "Șerban"), entry("Cinci", author: "Ana")]
        let ranked = await SongFacet.author.ranked(in: songs)
        #expect(ranked.map(\.value) == ["Șerban", "Ana", "Ion"])
        #expect(ranked.first?.folded == searchFold("Șerban"))
        #expect(await SongFacet.songbook.ranked(in: songs).isEmpty)
    }

    private func fixture() -> (songs: [SongIndexEntry], tokens: TokenIndex) {
        let songs = [
            entry("Mare este Domnul"),                       // title prefix
            entry("Cât de mare"),                            // title contains
            entry("Cântare nouă", author: "Mare, Ion"),      // author only
        ]
        return (songs, TokenIndex.build(blobs: songs.map(\.blob)))
    }

    /// Title matches outrank lyric/author matches, and a title PREFIX outranks a
    /// title that merely contains the word.
    @Test func titlePrefixOutranksTitleContainsOutranksContent() {
        let f = fixture()
        let ranked = PaletteSearch.rankedSongList(["mare"], songs: f.songs,
                                                  tokens: f.tokens, presentCounts: [:])
        #expect(ranked.map(\.title) == ["Mare este Domnul", "Cât de mare", "Cântare nouă"])
    }

    /// The Songs tab used to rank alphabetically, so the most-used song in the
    /// church sat wherever its title happened to fall.
    @Test func presentationHistoryBreaksTiesInsideABucket() {
        let songs = [entry("Mare A", key: "a"), entry("Mare B", key: "b")]
        let tokens = TokenIndex.build(blobs: songs.map(\.blob))
        let ranked = PaletteSearch.rankedSongList(["mare"], songs: songs, tokens: tokens,
                                                  presentCounts: ["b": 9])
        #expect(ranked.map(\.title) == ["Mare B", "Mare A"])
    }

    /// Both boxes read the same function, so a query cannot rank one way in ⌘K
    /// and another way in the Songs tab.
    @Test func theListAndTheBucketsAgree() {
        let f = fixture()
        let buckets = PaletteSearch.songBuckets(["mare"], songs: f.songs,
                                                tokens: f.tokens, presentCounts: [:])
        let list = PaletteSearch.rankedSongList(["mare"], songs: f.songs,
                                                tokens: f.tokens, presentCounts: [:])
        #expect(list == buckets.prefix + buckets.titleHit + buckets.rest)
    }
}

// MARK: - Operator-configured result priority

@Suite("Song priority")
struct SongPriorityTests {

    private func entry(_ title: String, songbook: String = "", author: String = "",
                       source: String = "", web: String = "", key: String = "") -> SongIndexEntry {
        SongIndexEntry(id: UUID(), title: title, author: author, language: "",
                       songNumber: "", songbookName: songbook, collectionID: nil,
                       collectionName: "", versionCount: 1, hasMedia: false,
                       verified: false, modifiedDate: .now, firstLine: "",
                       blob: searchFold(title), songKey: key.isEmpty ? title : key,
                       sourceFormat: source, webHost: web, foldedTitle: searchFold(title))
    }

    /// The ladder the operator described: from a hymnal, then with an author,
    /// then written here, then off a website, then everything else.
    @Test func theStandardLadderBandsInTheStatedOrder() {
        let rules = SongPriorityRules.standard
        #expect(rules.rank(entry("a", songbook: "Laudele Domnului")).band == 0)
        #expect(rules.rank(entry("b", author: "Ion")).band == 1)
        #expect(rules.rank(entry("c", source: SongFactory.manualSourceFormat)).band == 2)
        #expect(rules.rank(entry("d", web: "cantaricrestine.ro")).band == 3)
        #expect(rules.rank(entry("e")).band == 4, "a song matching nothing must land last")
    }

    /// Inside a band, the listed books come first in the order they were listed.
    @Test func listedValuesOrderTheBand() {
        let rules = SongPriorityRules(bands: [
            SongPriorityBand(name: "Cărți", facet: .songbook,
                             values: ["Laudele Domnului", "Pe drumul credinței"])
        ])
        #expect(rules.rank(entry("a", songbook: "Laudele Domnului")).position == 0)
        #expect(rules.rank(entry("b", songbook: "Pe drumul credinței")).position == 1)
        // Still in the band — just after everything named.
        let other = rules.rank(entry("c", songbook: "Altă carte"))
        #expect(other.band == 0)
        #expect(other.position == 2)
    }

    /// Book names are typed by hand, so matching must survive diacritics and case.
    @Test func valueMatchingIgnoresCaseAndDiacritics() {
        let rules = SongPriorityRules(bands: [
            SongPriorityBand(name: "Cărți", facet: .songbook, values: ["Pe drumul credinței"])
        ])
        #expect(rules.rank(entry("a", songbook: "PE DRUMUL CREDINTEI")).position == 0)
    }

    /// Every song has a `sourceFormat`, so "written here" can only work as a
    /// band restricted to that one value — otherwise it would swallow the lot.
    @Test func aRestrictedBandTakesOnlyItsOwnValues() {
        let band = SongPriorityBand(name: "Scrise aici", facet: .source,
                                    values: [SongFactory.manualSourceFormat],
                                    restrictedToValues: true)
        #expect(band.position(of: entry("a", source: SongFactory.manualSourceFormat)) == 0)
        #expect(band.position(of: entry("b", source: "OpenSong")) == nil)
    }

    @Test func disabledBandsAreSkippedWithoutShiftingTheRest() {
        var rules = SongPriorityRules.standard
        rules.bands[0].isEnabled = false
        #expect(rules.rank(entry("a", author: "Ion")).band == 0, "author moves up into the gap")
        #expect(rules.rank(entry("b", songbook: "X")).band == 3,
                "a hymnal song now falls through to the website band's position")
    }

    @Test func turningTheRulesOffFlattensEverything() {
        var rules = SongPriorityRules.standard
        rules.isEnabled = false
        #expect(rules.rank(entry("a", songbook: "X")) == (0, 0))
        #expect(rules.rank(entry("b")) == (0, 0))
    }

    /// Priority decides between equally relevant hits — it must not promote a
    /// weaker match over a stronger one.
    @Test func relevanceStillOutranksPriority() {
        let songs = [
            entry("Cântare mare", songbook: "Laudele Domnului"),  // title CONTAINS
            entry("Mare este", source: "web"),                    // title PREFIX, no book
        ]
        let tokens = TokenIndex.build(blobs: songs.map(\.blob))
        let ranked = PaletteSearch.rankedSongList(["mare"], songs: songs, tokens: tokens,
                                                  presentCounts: [:],
                                                  priority: .standard)
        #expect(ranked.map(\.title) == ["Mare este", "Cântare mare"])
    }

    /// …but between two equally relevant hits, the operator's order wins.
    @Test func priorityBreaksTiesInsideARelevanceBucket() {
        let songs = [
            entry("Mare A", source: "web"),
            entry("Mare B", songbook: "Laudele Domnului"),
        ]
        let tokens = TokenIndex.build(blobs: songs.map(\.blob))
        let ranked = PaletteSearch.rankedSongList(["mare"], songs: songs, tokens: tokens,
                                                  presentCounts: [:], priority: .standard)
        #expect(ranked.map(\.title) == ["Mare B", "Mare A"])
    }

    /// Priority is explicit configuration; popularity is inferred from history.
    @Test func priorityOutranksPopularity() {
        let songs = [
            entry("Mare A", source: "web", key: "a"),
            entry("Mare B", songbook: "Laudele Domnului", key: "b"),
        ]
        let tokens = TokenIndex.build(blobs: songs.map(\.blob))
        let ranked = PaletteSearch.rankedSongList(["mare"], songs: songs, tokens: tokens,
                                                  presentCounts: ["a": 99], priority: .standard)
        #expect(ranked.map(\.title) == ["Mare B", "Mare A"])
    }
}

@Suite("Song priority storage")
@MainActor
struct SongPriorityStoreTests {

    @Test func rulesSurviveARelaunch() {
        let defaults = makeTestDefaults()
        let store = SongPriorityStore(defaults: defaults)
        store.rules.bands.append(SongPriorityBand(name: "Al meu", facet: .language,
                                                  values: ["ro"]))
        let reopened = SongPriorityStore(defaults: defaults)
        #expect(reopened.rules.bands.last?.name == "Al meu")
        #expect(reopened.rules.bands.last?.values == ["ro"])
    }

    @Test func anEmptyStoreStartsOnTheStandardLadder() {
        let store = SongPriorityStore(defaults: makeTestDefaults())
        #expect(store.rules == .standard)
    }

    @Test func resetRestoresTheStandardLadder() {
        let store = SongPriorityStore(defaults: makeTestDefaults())
        store.rules.bands.removeAll()
        store.resetToStandard()
        #expect(store.rules == .standard)
    }
}

// MARK: - Lines per slide actually splits

@Suite("Song slide splitting")
@MainActor
struct SongSlideSplittingTests {

    private func context() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
    }

    /// One song, one verse of `lines` lines, plus the flattened SongVerse the
    /// presenter panel used to step through.
    private func song(lines: Int, in ctx: ModelContext) -> Song {
        let song = Song(title: "Lung")
        ctx.insert(song)
        let version = SongVersion(name: "Original", order: 0)
        version.song = song
        song.originalVersionID = version.id.uuidString
        let text = (1...lines).map { "Rândul \($0)" }
        let section = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1",
                                  order: 0, lines: text.map { SongLine(text: $0) })
        section.version = version
        ctx.insert(version)
        // The flattened cache: ONE row for the whole section, never split.
        let verse = SongVerse(label: section.label, verseType: section.type,
                              text: text.joined(separator: "\n"), order: 0)
        verse.song = song
        try? ctx.save()
        return song
    }

    @Test func aSectionLongerThanTheLimitBecomesSeveralSlides() throws {
        let ctx = try context()
        let s = song(lines: 12, in: ctx)
        let slides = buildSongSlides(song: s, version: s.activeVersion, maxLines: 6,
                                     bilingual: false, language: nil)
        #expect(slides.count == 2)
        #expect(slides.allSatisfy { $0.text.components(separatedBy: "\n").count <= 6 })
        #expect(slides.allSatisfy { $0.total == 2 }, "every slide reports the same total")
    }

    @Test func anUnevenSectionPutsTheRemainderOnTheLastSlide() throws {
        let ctx = try context()
        let s = song(lines: 13, in: ctx)
        let slides = buildSongSlides(song: s, version: s.activeVersion, maxLines: 6,
                                     bilingual: false, language: nil)
        #expect(slides.count == 3)
        #expect(slides.last?.text.components(separatedBy: "\n").count == 1)
    }

    @Test func zeroMeansNeverSplit() throws {
        let ctx = try context()
        let s = song(lines: 12, in: ctx)
        let slides = buildSongSlides(song: s, version: s.activeVersion, maxLines: 0,
                                     bilingual: false, language: nil)
        #expect(slides.count == 1)
    }

    /// THE regression this suite exists for.
    ///
    /// The presenter panel stepped `Song.sortedVerses` — one row per whole
    /// section — while the filmstrip stepped `buildSongSlides`, which splits at
    /// the lines-per-slide setting. So a twelve-line verse was two slides in the
    /// library and one twelve-line slide on the projector, and the setting
    /// silently did nothing where it mattered. Both now go through
    /// `SongSlideCache`, so the counts cannot diverge again.
    @Test func theFlattenedVerseCacheIsNotASlideSource() throws {
        let ctx = try context()
        let s = song(lines: 12, in: ctx)
        #expect(s.sortedVerses.count == 1, "the cache holds one row for the whole section")
        let slides = SongSlideCache.slides(for: s, version: s.activeVersion)
        let limit = SongSlideCache.maxLines
        let expected = limit > 0 ? Int(ceil(Double(12) / Double(limit))) : 1
        #expect(slides.count == expected)
        #expect(slides.count != s.sortedVerses.count || limit >= 12,
                "with the default limit the two must differ — that was the bug")
    }

    /// The shared builder must agree with the pure function it wraps, or the
    /// filmstrip and the projector drift apart again.
    @Test func theSharedCacheMatchesTheBuilder() throws {
        let ctx = try context()
        let s = song(lines: 9, in: ctx)
        let cached = SongSlideCache.slides(for: s, version: s.activeVersion)
        let direct = buildSongSlides(
            song: s, version: s.activeVersion, maxLines: SongSlideCache.maxLines,
            bilingual: SongSlideCache.bilingual,
            language: songBilingualLanguage(bilingual: SongSlideCache.bilingual,
                                            version: s.activeVersion),
            bracket: SongSlideCache.repeatBracket, countStyle: SongSlideCache.repeatCount)
        #expect(cached.map(\.text) == direct.map(\.text))
        #expect(cached.map(\.label) == direct.map(\.label))
    }
}

// MARK: - Incremental token index

@Suite("Token index — incremental replace")
struct TokenIndexIncrementalTests {

    private let blobs = [
        searchFold("Mare este Domnul, mare și minunat"),
        searchFold("Isus, lumina lumii"),
        searchFold("Cântare nouă pentru Domnul"),
    ]

    /// The invariant everything else rests on: swapping one entry's tokens must
    /// land on EXACTLY the index a full rebuild over the edited blobs produces.
    /// If these ever differ, search results depend on whether the operator
    /// edited a song or restarted the app.
    @Test func replacingOneEntryEqualsAFullRebuild() {
        let index = TokenIndex.build(blobs: blobs)
        var edited = blobs
        edited[1] = searchFold("Isus, Păstorul cel bun")     // drops "lumina lumii", adds "pastorul cel bun"
        let incremental = index.replacing(entry: 1, oldBlob: blobs[1], newBlob: edited[1])
        let full = TokenIndex.build(blobs: edited)
        #expect(incremental.tokens == full.tokens)
        #expect(incremental.postings == full.postings)
    }

    @Test func appendingANewEntryEqualsAFullRebuild() {
        let index = TokenIndex.build(blobs: blobs)
        let added = searchFold("Aleluia, slavă Ție")
        let incremental = index.replacing(entry: Int32(blobs.count), oldBlob: "", newBlob: added)
        let full = TokenIndex.build(blobs: blobs + [added])
        #expect(incremental.tokens == full.tokens)
        #expect(incremental.postings == full.postings)
    }

    /// A token that only this entry used must disappear from the table, not
    /// linger with an empty posting list.
    @Test func removingTheLastUseOfATokenDropsIt() {
        let index = TokenIndex.build(blobs: blobs)
        #expect(index.candidates(exact: "lumina") == [1])
        let after = index.replacing(entry: 1, oldBlob: blobs[1], newBlob: searchFold("Isus"))
        #expect(after.candidates(exact: "lumina").isEmpty)
        #expect(!after.tokens.contains("lumina"))
        #expect(after.candidates(exact: "isus") == [1], "the kept token still finds the entry")
    }

    @Test func anUnchangedBlobIsANoOp() {
        let index = TokenIndex.build(blobs: blobs)
        let same = index.replacing(entry: 0, oldBlob: blobs[0], newBlob: blobs[0])
        #expect(same.tokens == index.tokens)
        #expect(same.postings == index.postings)
    }

    /// Postings must stay ascending — `build` leaves them that way and the
    /// intersection logic in `match` does not sort.
    @Test func postingsStaySortedAfterAnInsertInTheMiddle() {
        let index = TokenIndex.build(blobs: blobs)
        // Give entry 1 the word "domnul", which entries 0 and 2 already have.
        let after = index.replacing(entry: 1, oldBlob: blobs[1],
                                    newBlob: searchFold("Isus, Domnul lumii"))
        let i = after.tokens.firstIndex(of: "domnul")!
        #expect(after.postings[i] == [0, 1, 2])
    }

    /// The tokeniser used for the swap must be the one `build` uses, or a
    /// single-letter rule difference silently desynchronises the two paths.
    @Test func theSwapTokeniserMatchesBuild() {
        let blob = searchFold("A 5 ab abc")     // "a" dropped (single letter), "5" kept (digit)
        #expect(TokenIndex.tokens(in: blob) == ["5", "ab", "abc"])
        let built = TokenIndex.build(blobs: [blob])
        #expect(Set(built.tokens) == TokenIndex.tokens(in: blob))
    }
}

@Suite("Song projection — one path")
@MainActor
struct SongProjectionTests {
    private func context() throws -> ModelContext {
        ModelContext(try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
    }

    /// `buildSong(id:)` (the incremental path) and `buildSongState()` (the full
    /// path) must agree on every field for the same song, or an edited song
    /// ranks differently until the next restart.
    @Test func theSingleSongProjectionMatchesTheFullBuild() async throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        let book = Songbook(name: "Laudele Domnului")
        ctx.insert(book)
        let song = SongFactory.create(title: "Mare este Domnul", context: ctx)
        song.author = "Ion"
        song.songbook = book
        song.language = "ro"
        song.verified = true
        try ctx.save()

        let builder = SearchIndexBuilder(modelContainer: container)
        let full = await builder.buildSongState().entries.first { $0.id == song.id }
        let single = await builder.buildSong(id: song.id)
        #expect(full != nil && single != nil)
        #expect(full == single)
    }
}
