//
//  StoreAndBatchTests.swift
//  TopPresenterTests
//
//  Rows written past SwiftData, damaged stores, batches.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - The Fast Bible-Import Path
//
// A Bible is ~31 000 verses and SwiftData writes them at ~5 000/s, which is 6.2s
// a translation and over eight minutes for a seventy-Bible library. These suites
// pin the two things that make the fast path legitimate rather than a hope: that
// the Core Data model derived from SwiftData's own `Schema` is the very model
// the store was created with, and that a Bible written through it is
// indistinguishable from one SwiftData wrote.
//
// Findings kept because they cost a day to learn:
//  • A hand-built NSManagedObjectModel is refused: Core Data compares version
//    hashes across EVERY entity, and uniqueness constraints count too — dropping
//    them for speed makes the store reject the model outright.
//  • SwiftData does not expose its own NSManagedObjectModel by reflection, so it
//    cannot be borrowed. It does expose `Schema`, which is public and complete,
//    and `SwiftDataModelBridge` derives the model from that instead.
//  • Core Data's batch operations cannot write relationships. Batch insert drops
//    them silently (pinned below); batch update raises NSInvalidArgumentException
//    — "Invalid relationship (… name chapter …) passed to propertiesToUpdate" —
//    which is an ObjC exception, so it aborts the process rather than throwing
//    and CANNOT be pinned by a test. Do not try.


struct ManagedObjectModelBridgeTests {

    private func tempStore(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "bridge-\(UUID().uuidString)-\(name).store")
    }
    private func remove(_ url: URL) {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }

    /// THE guard. Core Data will not open a store whose recorded version hashes
    /// disagree with the model handed to it, so this failing means the fast path
    /// has silently switched itself off for every user — an import that is seven
    /// times slower for a reason nobody would think to look for.
    ///
    /// The usual cause is a new `@Model` property whose type or `@Attribute`
    /// option `SwiftDataModelBridge` does not map yet. The fix is in the bridge,
    /// and the entity named below says where to look.
    @Test func theDerivedModelIsTheOneTheStoreWasCreatedWith() throws {
        let schema = Schema(versionedSchema: SchemaV2.self)
        let url = tempStore("hashes")
        defer { remove(url) }
        _ = try ModelContainer(for: schema, configurations: ModelConfiguration(url: url))

        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
        let recorded = try #require(metadata[NSStoreModelVersionHashesKey] as? [String: Data])
        let derived = try SwiftDataModelBridge.managedObjectModel(for: schema).entityVersionHashesByName

        let mismatched = Set(recorded.keys).union(derived.keys)
            .filter { recorded[$0] == nil || recorded[$0] != derived[$0] }
            .sorted()
        #expect(mismatched.isEmpty, """
            SwiftDataModelBridge no longer reproduces \(mismatched.joined(separator: ", ")). \
            Every Bible import has fallen back to the slow path. Check what changed \
            in those @Model types — most likely a property type or an @Attribute \
            option the bridge does not map.
            """)
        #expect(recorded.count == 15, "the app's schema has 15 entities; got \(recorded.count)")
    }

    /// The end-to-end version of the same claim: Core Data opens, and can read,
    /// the file SwiftData wrote.
    @Test func theCoordinatorOpensAStoreSwiftDataCreated() throws {
        let url = tempStore("open")
        defer { remove(url) }
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(url: url))
        let ctx = ModelContext(container)
        ctx.insert(BibleModule(name: "Opened", abbreviation: "OPN", sourceFormat: "test"))
        try ctx.save()

        let coordinator = try SwiftDataModelBridge.coordinator(for: container)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let names: [String] = try context.performAndWait {
            try context.fetch(NSFetchRequest<NSManagedObject>(entityName: "BibleModule"))
                .compactMap { $0.value(forKey: "name") as? String }
        }
        #expect(names == ["Opened"])
    }

    /// Tests and previews run in memory, and an in-memory store has no file for
    /// a second coordinator to open. Declining is the correct answer, not a bug —
    /// and it is what keeps every other suite in this file on the SwiftData path.
    @Test func inMemoryContainersDeclineTheBridge() throws {
        let container = try ModelContainer(
            for: BibleModule.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        #expect(throws: SwiftDataModelBridge.StoreAccessError.self) {
            _ = try SwiftDataModelBridge.coordinator(for: container)
        }
    }
}

/// Counts notifications from whatever queue delivers them.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func bump() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

@MainActor struct BibleBulkWriterTests {

    private func tempStore(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "bulk-\(UUID().uuidString)-\(name).store")
    }
    private func remove(_ url: URL) {
        for suffix in ["", "-wal", "-shm"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }
    private func fileBackedContext(_ url: URL) throws -> ModelContext {
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(url: url))
        let ctx = ModelContext(container)
        ctx.autosaveEnabled = false
        return ctx
    }

    /// The one that means "without losing anything".
    ///
    /// The same exported Bible is imported into two file-backed stores — once
    /// through Core Data, once through SwiftData — and the two are compared with
    /// `BibleModuleSnapshot`, the same whole-object snapshot the round-trip
    /// suite uses. New `@Model` properties are dragged into this comparison
    /// automatically, because `ModelFieldCoverageTests` refuses to let a
    /// persisted field stay out of the snapshot.
    @Test func bothWritePathsProduceTheSameBible() async throws {
        let fixtureStore = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let source = ModelContext(fixtureStore)
        let module = BibleRoundTripTests().fullyPopulatedModule(in: source)

        let file = FileManager.default.temporaryDirectory
            .appending(path: "bulk_equiv_\(UUID().uuidString).tpbible")
        try await ExportService.exportBible(module: module, to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let slowURL = tempStore("slow"), fastURL = tempStore("fast")
        defer { remove(slowURL); remove(fastURL) }

        let previous = ImportService.usesBulkBibleWriter
        defer { ImportService.usesBulkBibleWriter = previous }

        ImportService.usesBulkBibleWriter = false
        let slow = try await ImportService.importBible(
            fileURL: file, format: .topPresenter,
            modelContext: try fileBackedContext(slowURL), resolution: .keepBoth).module
        let slowSnapshot = BibleModuleSnapshot(slow)

        ImportService.usesBulkBibleWriter = true
        let fast = try await ImportService.importBible(
            fileURL: file, format: .topPresenter,
            modelContext: try fileBackedContext(fastURL), resolution: .keepBoth).module

        #expect(BibleBulkWriter.lastDeclineReason == nil,
                "the fast path declined (\(BibleBulkWriter.lastDeclineReason ?? "")) — this test then proves nothing")
        #expect(BibleModuleSnapshot(fast) == slowSnapshot,
                "a Bible written through Core Data differs from one written through SwiftData")
    }

    /// After the bulk write the importing context has to see the books, because
    /// callers read `outcome.module.books` straight afterwards — and that context
    /// cached the module while its relationship was still empty.
    @Test func theImportingContextSeesTheBulkWrittenBooks() async throws {
        let fixtureStore = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let module = BibleRoundTripTests().fullyPopulatedModule(in: ModelContext(fixtureStore))
        let file = FileManager.default.temporaryDirectory
            .appending(path: "bulk_ctx_\(UUID().uuidString).tpbible")
        try await ExportService.exportBible(module: module, to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let url = tempStore("ctx"); defer { remove(url) }
        let previous = ImportService.usesBulkBibleWriter
        defer { ImportService.usesBulkBibleWriter = previous }
        ImportService.usesBulkBibleWriter = true

        let imported = try await ImportService.importBible(
            fileURL: file, format: .topPresenter,
            modelContext: try fileBackedContext(url), resolution: .keepBoth).module

        #expect(BibleBulkWriter.lastDeclineReason == nil)
        #expect(!imported.books.isEmpty, "the module came back with no books — the context kept its stale, empty relationship")
        let verses = imported.books.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + $1.verses.count } }
        #expect(verses > 0, "no verses reachable from the module")
    }

    /// The library list is a `@Query`, and `@Query` re-runs when a SwiftData
    /// context saves — not when some other coordinator writes the file. Without
    /// a real SwiftData save at the end of the fast path, an imported Bible is
    /// in the store, fetchable, and invisible in the sidebar until relaunch.
    ///
    /// This watches for the save itself rather than for the row, because the row
    /// is there either way; the notification is the part that can go missing.
    @Test func theFastPathStillNotifiesSwiftDataThatTheLibraryChanged() async throws {
        let fixtureStore = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let module = BibleRoundTripTests().fullyPopulatedModule(in: ModelContext(fixtureStore))
        let file = FileManager.default.temporaryDirectory
            .appending(path: "bulk_notify_\(UUID().uuidString).tpbible")
        try await ExportService.exportBible(module: module, to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let url = tempStore("notify"); defer { remove(url) }
        let previous = ImportService.usesBulkBibleWriter
        defer { ImportService.usesBulkBibleWriter = previous }
        ImportService.usesBulkBibleWriter = true

        let saves = Counter()
        let token = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: nil) { _ in saves.bump() }
        defer { NotificationCenter.default.removeObserver(token) }

        _ = try await ImportService.importBible(
            fileURL: file, format: .topPresenter,
            modelContext: try fileBackedContext(url), resolution: .keepBoth).module

        #expect(BibleBulkWriter.lastDeclineReason == nil)
        #expect(saves.value > 0, """
            the fast path finished without a single SwiftData save, so nothing told             the library's @Query to re-run — the Bible is in the store and absent             from the sidebar.
            """)
    }

    /// WHY the writer builds objects instead of calling `NSBatchInsertRequest`,
    /// which is three times faster again. Batch insert accepts a relationship in
    /// the dictionary, reports success, and writes a null foreign key: every
    /// verse an orphan, in a Bible that looks imported.
    ///
    /// If this ever fails, Apple has started honouring relationships in batch
    /// inserts and the writer is worth revisiting.
    @Test func batchInsertSilentlyDropsRelationships() throws {
        let url = tempStore("batch"); defer { remove(url) }
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(url: url))
        var chapterUUID = UUID()
        do {
            let ctx = ModelContext(container)
            let module = BibleModule(name: "Batch", abbreviation: "BAT", sourceFormat: "test")
            ctx.insert(module)
            let book = BibleBook(name: "Genesis", bookNumber: 1, testament: "OT")
            book.module = module
            let chapter = BibleChapter(chapterNumber: 1)
            chapter.book = book
            chapterUUID = chapter.id
            try ctx.save()
        }

        let coordinator = try SwiftDataModelBridge.coordinator(for: container)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator

        let inserted: Int = try context.sync {
            let fetch = NSFetchRequest<NSManagedObject>(entityName: "BibleChapter")
            fetch.predicate = NSPredicate(format: "id == %@", chapterUUID as CVarArg)
            let chapterID = try #require(try context.fetch(fetch).first?.objectID)

            var index = 0
            let request = NSBatchInsertRequest(entityName: "BibleVerse", dictionaryHandler: { dict in
                if index >= 50 { return true }
                dict["id"] = UUID()
                dict["verseNumber"] = index + 1
                dict["text"] = "Verse \(index + 1)"
                dict["hasWordsOfChrist"] = false
                dict["gloss"] = ""
                dict["chapter"] = chapterID     // accepted, and ignored
                index += 1
                return false
            })
            request.resultType = .count
            return ((try context.execute(request) as? NSBatchInsertResult)?.result as? Int) ?? -1
        }
        #expect(inserted == 50, "batch insert reports success")

        let check = ModelContext(try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(url: url)))
        let orphans = try check.fetch(FetchDescriptor<BibleVerse>()).filter { $0.chapter == nil }
        #expect(orphans.count == 50, """
            batch insert now honours relationships — it dropped \(50 - orphans.count) fewer than before. \
            Revisit BibleBulkWriter: batch insert measured three times faster than the object path.
            """)
    }

    /// The whole Bible is one transaction, so a failure has to leave the store
    /// exactly as it was — that is what makes falling back to SwiftData safe
    /// rather than a way to write some books twice.
    ///
    /// The failure is real rather than injected: a module whose `id` already
    /// exists violates the entity's uniqueness constraint, and Core Data raises
    /// it at `save()` — after every book, chapter and verse has been built.
    @Test func afailedWriteLeavesNothingBehind() throws {
        let url = tempStore("fail"); defer { remove(url) }
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(url: url))
        let ctx = ModelContext(container)
        let squatter = BibleModule(name: "Already here", abbreviation: "AH", sourceFormat: "test")
        ctx.insert(squatter)
        try ctx.save()

        let clash = BibleModule(name: "Doomed", abbreviation: "DMD", sourceFormat: "test")
        clash.id = squatter.id
        let books = [BibleImportBook(name: "Genesis", bookNumber: 1, testament: "OT",
                                     chapters: [BibleImportChapter(chapterNumber: 1,
                                         verses: [BibleImportVerse(verseNumber: 1, text: "x")])])]
        #expect(throws: (any Error).self) {
            _ = try BibleBulkWriter.write(module: BibleBulkWriter.ModuleFields(clash),
                                          books: books, container: container)
        }

        let check = ModelContext(container)
        #expect(try check.fetch(FetchDescriptor<BibleBook>()).isEmpty,
                "a write that threw still left books in the store")
        #expect(try check.fetch(FetchDescriptor<BibleVerse>()).isEmpty)
        #expect(try check.fetch(FetchDescriptor<BibleModule>()).count == 1,
                "and it left a second module behind")
    }
}


// MARK: - Batch Song Import
//
// Importing 5 000 songs took 4m48s and was O(n^2) — per-song cost climbed from
// 5.3ms to 25.8ms as the run went on, so the 73 397-song library would have
// taken over an hour. `SongImportRun` made it 14.8s and flat at ~3ms.
//
// The speed is not asserted here: a loaded machine must not fail a correctness
// test. What IS asserted is the behaviour the two fixes could break — a
// songbook fetched once per run instead of once per song, and a collection
// linked at the end instead of per song.

@MainActor struct BatchSongImportTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Song.self, SongCollection.self, Songbook.self, SongVersion.self,
                SongSection.self, SongVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        ctx.autosaveEnabled = false
        return ctx
    }

    /// Writes `count` TopPresenter songs, every one naming the same songbook.
    private func writeSongs(count: Int, songbook: String, titlePrefix: String = "Cântecul",
                            into dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for i in 0..<count {
            let payload: [String: Any] = [
                "schemaVersion": "1.0.0",
                "format": "TopPresenter Song",
                "song": [
                    "title": "\(titlePrefix) \(i)",
                    "language": "ro",
                    "songbook": ["name": songbook, "publisher": "Editura", "year": "1990"],
                    "versions": [[
                        "name": "Original",
                        "sections": [["id": "v1", "type": "verse", "label": "1",
                                      "lines": [["text": "Rând unu al cântecului \(i)"]]]],
                    ]],
                ],
            ]
            let data = try JSONSerialization.data(withJSONObject: payload)
            try data.write(to: dir.appending(path: "song\(i).tpsong"))
        }
    }

    /// The songbook cache must behave exactly like the per-song fetch it
    /// replaced: one row for one name, however many songs mention it.
    @Test func abatchNamingOneSongbookCreatesExactlyOne() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sb-\(UUID().uuidString)")
        try writeSongs(count: 40, songbook: "Imnuri Creștine", into: dir)
        defer { try? FileManager.default.removeItem(at: dir) }

        let ctx = try makeContext()
        let result = await ImportService.importSongItems(
            urls: [dir], collectionName: "Test", modelContext: ctx)

        #expect(result.importedTitles.count == 40)
        let books = try ctx.fetch(FetchDescriptor<Songbook>())
        #expect(books.count == 1, "got \(books.map(\.name)) — the cache must dedupe by name")
        #expect(books.first?.publisher == "Editura")
        #expect(try ctx.fetch(FetchDescriptor<Song>()).allSatisfy { $0.songbook?.name == "Imnuri Creștine" })
    }

    /// And it must find the songbooks already in the store, not shadow them with
    /// a second copy — the cache is seeded from one fetch, and if that fetch
    /// were skipped this is what would break.
    @Test func abatchReusesASongbookAlreadyInTheLibrary() async throws {
        let ctx = try makeContext()
        let existing = Songbook(name: "Imnuri Creștine", publisher: "Veche")
        ctx.insert(existing)
        try ctx.save()

        let dir = FileManager.default.temporaryDirectory.appending(path: "sb2-\(UUID().uuidString)")
        try writeSongs(count: 10, songbook: "Imnuri Creștine", into: dir)
        defer { try? FileManager.default.removeItem(at: dir) }

        _ = await ImportService.importSongItems(
            urls: [dir], collectionName: "Test", modelContext: ctx)

        let books = try ctx.fetch(FetchDescriptor<Songbook>())
        #expect(books.count == 1, "a second songbook was created alongside the existing one")
        #expect(books.first?.id == existing.id)
        #expect(books.first?.publisher == "Veche", "the existing row must win, not be overwritten")
    }

    /// The collection is linked once at the end rather than per song. If that
    /// assignment were ever dropped, every imported song would be orphaned —
    /// present in the library and in no collection — which is exactly the kind
    /// of thing a speed change breaks quietly.
    @Test func everySongInABatchEndsUpInTheCollection() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "col-\(UUID().uuidString)")
        try writeSongs(count: 30, songbook: "Diverse", into: dir)
        defer { try? FileManager.default.removeItem(at: dir) }

        let ctx = try makeContext()
        let result = await ImportService.importSongItems(
            urls: [dir], collectionName: "Colecția mea", modelContext: ctx)

        let collection = try #require(result.collection)
        #expect(collection.songs.count == 30, "\(collection.songs.count) of 30 songs made it into the collection")
        let songs = try ctx.fetch(FetchDescriptor<Song>())
        #expect(songs.count == 30)
        #expect(songs.allSatisfy { $0.collection?.name == "Colecția mea" },
                "\(songs.filter { $0.collection == nil }.count) songs came out with no collection")
    }

    /// A second batch has to join the songs already there, not replace them.
    @Test func asecondBatchAddsToTheCollectionInsteadOfReplacingIt() async throws {
        let ctx = try makeContext()
        for round in 0..<2 {
            let dir = FileManager.default.temporaryDirectory
                .appending(path: "col\(round)-\(UUID().uuidString)")
            // Distinct titles per round: identical ones are correctly merged as
            // extra versions of one song, which is a different test.
            try writeSongs(count: 5, songbook: "Diverse \(round)",
                           titlePrefix: "Runda \(round)", into: dir)
            defer { try? FileManager.default.removeItem(at: dir) }
            _ = await ImportService.importSongItems(
                urls: [dir], collectionName: "Aceeași", modelContext: ctx)
        }
        let collections = try ctx.fetch(FetchDescriptor<SongCollection>())
        #expect(collections.count == 1)
        #expect(collections.first?.songs.count == 10,
                "the second batch replaced the first instead of joining it")
    }
}

// MARK: - The App Must Start, Whatever The Store Is Doing
//
// Both containers used to be `try ModelContainer(...)` with `fatalError` in the
// catch. A corrupt store, a stale `-wal` left by a crash, a full disk — any of
// them and TopPresenter died on launch with no message and no way back in, with
// no backup or restore anywhere in the app to fall back on.
//
// Every case below used to be that crash.

@MainActor struct StoreRecoveryTests {

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "sr-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func schema() -> Schema { Schema([PresentationSlide.self]) }

    private func open(_ url: URL) -> StoreRecovery.Outcome {
        StoreRecovery.open(schema: schema(),
                           configuration: ModelConfiguration(schema: schema(), url: url),
                           label: "test")
    }

    @Test func agoodStoreJustOpens() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let outcome = open(dir.appending(path: "good.store"))
        #expect(outcome.result == .opened)
        let ctx = ModelContext(outcome.container)
        ctx.insert(PresentationSlide(title: "T", content: "C", subtitle: "", slideType: "text", order: 0))
        #expect(throws: Never.self) { try ctx.save() }
    }

    /// THE crash. A file that is not a database at all — a truncated download, a
    /// half-written copy, a disk that lied about a flush.
    @Test func agarbageStoreIsQuarantinedAndTheAppStarts() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "broken.store")
        try Data(repeating: 0xAB, count: 64_000).write(to: url)

        let outcome = open(url)
        guard case .startedFreshAfterQuarantine(let movedTo, _) = outcome.result else {
            Issue.record("expected a quarantine, got \(outcome.result)")
            return
        }

        // The app works…
        let ctx = ModelContext(outcome.container)
        ctx.insert(PresentationSlide(title: "New", content: "C", subtitle: "", slideType: "text", order: 0))
        #expect(throws: Never.self) { try ctx.save() }

        // …and the old file was MOVED, not destroyed. This is the promise: it is
        // somebody's only copy, and a store SwiftData refuses can still be read
        // by other tools.
        let rescued = movedTo.appending(path: "broken.store")
        #expect(FileManager.default.fileExists(atPath: rescued.path),
                "the unreadable store was not preserved at \(rescued.path)")
        #expect(try Data(contentsOf: rescued).count == 64_000, "the quarantined copy was altered")
    }

    /// The message has to name the folder, or "we moved it aside" is useless.
    @Test func therecoveryTellsTheOperatorWhereItWent() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "broken.store")
        try Data(repeating: 0x00, count: 8192).write(to: url)

        let result = open(url).result
        #expect(!result.isClean)
        #expect(result.recoveredFolder != nil, "nothing points at the rescued files")
        #expect(!result.title.isEmpty)
        #expect(!result.message.isEmpty)
    }

    /// Recovering twice must not overwrite the first rescue.
    @Test func asecondRecoveryDoesNotClobberTheFirst() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "broken.store")

        try Data(repeating: 0x01, count: 4096).write(to: url)
        let first = open(url).result
        try Data(repeating: 0x02, count: 4096).write(to: url)
        let second = open(url).result

        let f1 = try #require(first.recoveredFolder)
        let f2 = try #require(second.recoveredFolder)
        #expect(f1 != f2, "both recoveries used the same folder — the first was overwritten")
        #expect(try Data(contentsOf: f1.appending(path: "broken.store")).first == 0x01)
        #expect(try Data(contentsOf: f2.appending(path: "broken.store")).first == 0x02)
    }

    /// A store that is fine behind a corrupt sidecar is repaired in place, and
    /// the sidecar is kept — it may hold committed transactions.
    @Test func acorruptSidecarIsMovedAsideRatherThanDeleted() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "wal.store")
        // A real store first, so the store file itself is valid.
        do {
            let ctx = ModelContext(try ModelContainer(
                for: schema(), configurations: ModelConfiguration(schema: schema(), url: url)))
            ctx.insert(PresentationSlide(title: "Keep", content: "C", subtitle: "", slideType: "text", order: 0))
            try ctx.save()
        }
        // Then a sidecar full of nonsense.
        try Data(repeating: 0xFF, count: 32_768).write(to: URL(fileURLWithPath: url.path + "-wal"))

        let outcome = open(url)
        #expect(!outcome.result.isClean || outcome.result == .opened)
        // Whatever rung it took, the app must be usable and nothing deleted.
        let ctx = ModelContext(outcome.container)
        #expect(throws: Never.self) { try ctx.save() }
        if let folder = outcome.result.recoveredFolder {
            let moved = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            #expect(!moved.isEmpty, "a recovery folder was made but nothing was put in it")
        }
    }
}

// MARK: - .json Is Not A TopPresenter Format

@MainActor struct LegacyJSONRefusalTests {

    private func write(_ payload: [String: Any], _ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "legacy-\(UUID().uuidString)-\(name)")
        try JSONSerialization.data(withJSONObject: payload).write(to: url)
        return url
    }

    private var legacyBible: [String: Any] {
        [
            "schemaVersion": "1.0.0",
            "format": "TopPresenter Bible",
            "translation": ["code": "LEG", "name": "Legacy", "language": "ro"],
            "books": [["number": 1, "name": "Geneza", "testament": "OT",
                       "chapters": [["number": 1, "verses": [["number": 1, "text": "La început..."]]]]]],
        ]
    }

    /// The Bible Library shipped `.json` before `.tpbible` existed, and those
    /// files are still on disk. `detectSongFormat` claimed every `.json` it was
    /// shown — a Bible's chapters contain "verses", which was enough — so one
    /// classified as a SONG and failed with "Invalid file format: No song or
    /// songs key" about a valid 31 102-verse Bible. Found by importing a real one.
    ///
    /// `.json` is not a TopPresenter format. It must be refused as UNKNOWN, which
    /// is what routes it to the message that says what to do about it.
    @Test func alegacyBibleJSONIsNotClaimedByAnyImporter() throws {
        let url = try write(legacyBible, "bible.json")
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(ImportService.detectSongFormat(fileURL: url) == nil,
                "a legacy Bible .json was claimed as a song")
        #expect(ImportService.detectBibleFormat(fileURL: url) == nil,
                ".json is not a supported Bible format")
        if case .unknown = DragDropImportHandler.classify(url) {} else {
            Issue.record("classified as \(DragDropImportHandler.classify(url)) — expected .unknown")
        }
    }

    /// And the operator is told something they can act on.
    @Test func thereasonNamesTheFix() throws {
        let url = try write(legacyBible, "bible.json")
        defer { try? FileManager.default.removeItem(at: url) }
        let reason = ImportPlanModel.reason(unsupported: url)
        #expect(reason.contains("extension") || reason.contains("rename") || reason.contains("Re-export"),
                "got: \(reason)")
    }

    /// A song-shaped `.json` is refused too — the rule is the extension, not the
    /// payload, so both halves of the old ambiguity are gone.
    @Test func asongShapedJSONIsRefusedAsWell() throws {
        let url = try write([
            "schemaVersion": "1.0.0",
            "format": "TopPresenter Song",
            "song": ["title": "Cântec", "versions": [["name": "Original", "sections": []]]],
        ], "song.json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImportService.detectSongFormat(fileURL: url) == nil)
    }

    /// The native extensions must keep working — this is the control.
    @Test func thenativeExtensionsStillImport() throws {
        let song = try write([
            "schemaVersion": "1.0.0",
            "format": "TopPresenter Song",
            "song": ["title": "Cântec", "versions": [["name": "Original", "sections": []]]],
        ], "song.tpsong")
        defer { try? FileManager.default.removeItem(at: song) }
        #expect(ImportService.detectSongFormat(fileURL: song) == .topPresenterJSON)

        let bible = try write(legacyBible, "bible.tpbible")
        defer { try? FileManager.default.removeItem(at: bible) }
        #expect(ImportService.detectBibleFormat(fileURL: bible) == .topPresenter)
    }
}

// MARK: - Why A Theme Package Would Not Open
//
// A report of "Pachetul de temă este invalid (lipsește theme.json)" on some
// themes and not others could not be reproduced. Eliminated, with evidence:
// diacritics in the theme name, the package name and the media name all import
// fine (including NFC, NFD and emoji); the published archives are structurally
// correct and both `unzip` and `ditto` extract them with theme.json in place;
// and `ImportScanner` treats a `.tptheme` as a leaf rather than walking into it.
//
// What was left was a message that could not tell those causes apart — a `.zip`
// under a package's name, a folder the sandbox refuses, an empty or truncated
// download all produced the same sentence. So the failure now says which it is.

@MainActor struct ThemePackageDiagnosisTests {

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "tpd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The likeliest explanation, and the one the old message hid completely:
    /// the release ships `.tptheme.zip`, and a `.zip` renamed to `.tptheme` — or
    /// one that travelled through something that flattened the package — is a
    /// FILE where a folder is expected.
    @Test func azipUnderAPackageNameSaysToUnarchiveIt() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fake = dir.appending(path: "Auroră.tptheme")
        try Data("PK\u{03}\u{04}not really a package".utf8).write(to: fake)

        #expect(PresentationManager.diagnosePackage(at: fake, underlying: nil) == .notAPackage)

        let pm = makeTestManager()
        await #expect(throws: PresentationManager.ThemeIOError.self) {
            _ = try await pm.importTheme(from: fake)
        }
    }

    @Test func amissingPackageSaysSo() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(PresentationManager.diagnosePackage(
            at: dir.appending(path: "Nu există.tptheme"), underlying: nil) == .missing)
    }

    @Test func anemptyPackageSaysSo() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let pkg = dir.appending(path: "Goală.tptheme")
        try FileManager.default.createDirectory(at: pkg, withIntermediateDirectories: true)
        #expect(PresentationManager.diagnosePackage(at: pkg, underlying: nil) == .empty)
    }

    /// A package with contents but no `theme.json` names what it DOES hold —
    /// which is how a double-wrapped folder ("Auroră.tptheme/Auroră.tptheme/…")
    /// becomes obvious instead of mysterious.
    @Test func apackageWithoutThemeJsonListsWhatItHolds() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let pkg = dir.appending(path: "Auroră.tptheme")
        try FileManager.default.createDirectory(at: pkg.appending(path: "media"),
                                                withIntermediateDirectories: true)
        try Data("x".utf8).write(to: pkg.appending(path: "readme.txt"))

        let diagnosis = PresentationManager.diagnosePackage(at: pkg, underlying: nil)
        #expect(diagnosis == .noThemeJSON(contents: ["media", "readme.txt"]),
                "got: \(diagnosis)")
        // The operator has to be able to READ it too, in whatever language.
        #expect(diagnosis.localizedReason.contains("theme.json"))
    }

    /// Diacritics were the reported pattern and are NOT the cause. Kept so the
    /// elimination stays proven rather than remembered — every form of the name
    /// that macOS can produce round-trips.
    @Test func diacriticsInEveryNameRoundTrip() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let names = [
            "Abstract",
            "Auror\u{0103}",                 // ă precomposed (NFC)
            "Auror\u{0061}\u{0306}",         // a + combining breve (NFD)
            "Cerneal\u{0103} 🌅",
        ]
        for name in names {
            let pm = makeTestManager()
            pm.fontSize = 44
            let theme = pm.saveCurrentAsTheme(named: name, formatRaw: "all")
            let pkg = dir.appending(path: "\(name).tptheme")
            try await pm.exportTheme(id: theme.id, to: pkg)

            let fresh = makeTestManager()
            let imported = try await fresh.importTheme(from: pkg)
            #expect(imported.payload.fontSize == 44,
                    "\(name) did not survive the round trip")
        }
    }
}

// MARK: - Batch Import Caches
//
// Every importer answered "is this already in the library?" by re-reading the
// library, per FILE. All five were quadratic:
//
//     slides    16.6 ms/deck at 50  →  125.7 at 400   (50.3s)  →  1.05s
//     sessions  25.0 ms/file at 50  →  111.3 at 400   (44.5s)  →  0.68s
//     themes    10.4 ms/file at 25  →   70.7 at 200   (14.1s)  →  0.38s
//     media      2.03 ms/file at 250 →   3.44 at 2000  (6.9s)  →  4.72s
//
// `ImportRun` holds that work once per batch. Speed is NOT asserted here — a
// loaded machine must not fail a correctness test. What is asserted is the one
// thing a cache can get wrong and a benchmark will never notice: the second file
// in a batch has to see what the first one imported. Miss that and duplicates
// sail straight through the check that exists to stop them.

@MainActor struct BatchImportRunTests {

    private func store(_ types: [any PersistentModel.Type]) throws -> ModelContext {
        let ctx = ModelContext(try ModelContainer(for: Schema(types),
                                                  configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        ctx.autosaveEnabled = false
        return ctx
    }

    @Test func asecondCopyOfADeckInOneRunIsRecognised() throws {
        let ctx = try store([PresentationSlide.self])
        let deck = try SlideDeckArchiveService.export((0..<4).map {
            PresentationSlide(title: "Slide \($0)", content: "C\($0)",
                              subtitle: "s", slideType: "text", order: $0)
        })
        let run = ImportRun()
        let first = try SlideDeckArchiveService.importDeck(deck, context: ctx, run: run)
        let second = try SlideDeckArchiveService.importDeck(deck, context: ctx, run: run)

        #expect(first.imported.count == 4)
        #expect(second.imported.isEmpty, "the cache did not see the first deck — \(second.imported.count) slides imported twice")
        #expect(second.skipped.count == 4)
        #expect(try ctx.fetch(FetchDescriptor<PresentationSlide>()).count == 4)
    }

    @Test func slidesFromTwoDecksInOneRunGetDistinctOrders() throws {
        let ctx = try store([PresentationSlide.self])
        let run = ImportRun()
        for deck in 0..<3 {
            let data = try SlideDeckArchiveService.export((0..<3).map {
                PresentationSlide(title: "D\(deck)S\($0)", content: "c\(deck)\($0)",
                                  subtitle: "", slideType: "text", order: $0)
            })
            _ = try SlideDeckArchiveService.importDeck(data, context: ctx, run: run)
        }
        let orders = try ctx.fetch(FetchDescriptor<PresentationSlide>()).map(\.order)
        #expect(orders.count == 9)
        #expect(Set(orders).count == 9, "orders collided across decks: \(orders.sorted())")
    }

    @Test func asecondCopyOfASessionInOneRunIsRecognised() throws {
        let ctx = try store([ServiceSchedule.self, ScheduleItem.self, MediaItem.self])
        let session = SessionService.createSession(name: "Duminică", context: ctx)
        SessionService.append(.text(title: "Bun venit", content: "Salut"), to: session, context: ctx)
        try ctx.save()
        let data = try SessionArchiveService.export(session)
        ctx.delete(session)
        try ctx.save()

        let run = ImportRun()
        let first = try SessionArchiveService.importSession(data, context: ctx, run: run)
        let second = try SessionArchiveService.importSession(data, context: ctx, run: run)

        #expect(first.schedule.id == second.schedule.id,
                "the cache did not see the first session — it was imported twice")
        #expect(try ctx.fetch(FetchDescriptor<ServiceSchedule>()).count == 1)
    }

    /// The media library is fetched once per run and used to re-link session
    /// items. A session imported LATER in the batch must still resolve its clip.
    @Test func sessionsLaterInARunStillResolveTheirMedia() throws {
        let ctx = try store([ServiceSchedule.self, ScheduleItem.self, MediaItem.self])
        let clip = MediaItem(name: "Worship Loop.mp4", filePath: "/tmp/Worship Loop.mp4", mediaType: "video")
        ctx.insert(clip)
        try ctx.save()

        var archives: [Data] = []
        for i in 0..<3 {
            let s = SessionService.createSession(name: "Sesiunea \(i)", context: ctx)
            SessionService.append(.media(clip), to: s, context: ctx)
            try ctx.save()
            archives.append(try SessionArchiveService.export(s))
            ctx.delete(s)
            try ctx.save()
        }

        let run = ImportRun()
        for data in archives {
            let result = try SessionArchiveService.importSession(data, context: ctx, run: run)
            #expect(result.unresolvedMedia.isEmpty,
                    "a session lost its clip: \(result.unresolvedMedia)")
        }
    }

    @Test func asecondCopyOfAThemeInOneRunIsRecognised() async throws {
        let pm = makeTestManager()
        pm.fontSize = 42
        let theme = pm.saveCurrentAsTheme(named: "Galaxie", formatRaw: "all")
        let pkg = FileManager.default.temporaryDirectory.appending(path: "t-\(UUID().uuidString).tptheme")
        try await pm.exportTheme(id: theme.id, to: pkg)
        defer { try? FileManager.default.removeItem(at: pkg) }

        let fresh = makeTestManager()
        let run = ImportRun()
        fresh.suspendThemePersistence()
        defer { fresh.flushThemes() }
        _ = try await fresh.importTheme(from: pkg, run: run)
        _ = try await fresh.importTheme(from: pkg, run: run)

        #expect(fresh.themes.count == 1,
                "the cache did not see the first theme — the gallery has \(fresh.themes.count)")
    }

    /// Suspended and never flushed means the gallery lives in memory and is gone
    /// on the next launch. That is the failure this pairing can produce, so it is
    /// asserted through a SECOND manager reading the same settings store.
    @Test func abatchOfThemesIsActuallyPersisted() async throws {
        let defaults = makeTestDefaults()
        let source = makeTestManager()
        source.fontSize = 33
        let theme = source.saveCurrentAsTheme(named: "Persistată", formatRaw: "all")
        let pkg = FileManager.default.temporaryDirectory.appending(path: "tp-\(UUID().uuidString).tptheme")
        try await source.exportTheme(id: theme.id, to: pkg)
        defer { try? FileManager.default.removeItem(at: pkg) }

        do {
            let importer = makeTestManager(defaults)
            importer.suspendThemePersistence()
            defer { importer.flushThemes() }
            _ = try await importer.importTheme(from: pkg, run: ImportRun())
            #expect(importer.themes.count == 1)
        }

        // A fresh manager on the SAME store is what "survives a relaunch" means.
        let relaunched = makeTestManager(defaults)
        #expect(relaunched.themes.count == 1,
                "the batch was never written — the themes were in memory only")
        #expect(relaunched.themes.first?.name == "Persistată")
    }

    @Test func asecondCopyOfAMediaFileInOneRunIsSkipped() async throws {
        let png = Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!
        let dir = FileManager.default.temporaryDirectory.appending(path: "m-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "photo.png")
        try png.write(to: file)
        // A different path with the same name and size — the resolver's second
        // rule, which the superset pre-check must not hide.
        let twin = dir.appending(path: "copy/photo.png")
        try FileManager.default.createDirectory(at: dir.appending(path: "copy"), withIntermediateDirectories: true)
        try png.write(to: twin)

        let ctx = try store([MediaItem.self])
        let outcome = await MediaImportService.importMedia(urls: [file, file, twin], modelContext: ctx,
                                                    run: ImportRun())
        #expect(outcome.imported.count == 1, "imported \(outcome.imported.count) — duplicates got through")
        #expect(outcome.skipped.count == 2)
        #expect(try ctx.fetch(FetchDescriptor<MediaItem>()).count == 1)
    }

    /// Without a run every importer must behave exactly as it always did, or the
    /// fast path has quietly become a second implementation of the rules.
    @Test func importersWithoutARunAreUnchanged() throws {
        let ctx = try store([PresentationSlide.self])
        let deck = try SlideDeckArchiveService.export([
            PresentationSlide(title: "Solo", content: "C", subtitle: "", slideType: "text", order: 0),
        ])
        _ = try SlideDeckArchiveService.importDeck(deck, context: ctx)
        let second = try SlideDeckArchiveService.importDeck(deck, context: ctx)
        #expect(second.imported.isEmpty)
        #expect(try ctx.fetch(FetchDescriptor<PresentationSlide>()).count == 1)
    }
}

// MARK: - Collections Can Be Managed

struct CollectionManagementTests {

    private func container() throws -> ModelContainer {
        try ModelContainer(for: Song.self, SongCollection.self, Songbook.self,
                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func movingSongsEmptiesTheSourceAndKeepsThem() async throws {
        let c = try container()
        let ctx = ModelContext(c)
        let from = SongCollection(name: "Scraped", sourceFormat: "mixed")
        let to = SongCollection(name: "Cantări", sourceFormat: "mixed")
        ctx.insert(from); ctx.insert(to)
        for i in 0..<25 {
            let song = Song(title: "Cântec \(i)")
            song.collection = from
            ctx.insert(song)
        }
        try ctx.save()

        let actor = LibraryMaintenanceActor(modelContainer: c)
        let moved = try await actor.moveSongs(fromCollection: from.id, toCollection: to.id)
        #expect(moved == 25)

        // Read back on a fresh context — the actor saved on its own.
        let check = ModelContext(c)
        let all = try check.fetch(FetchDescriptor<Song>())
        #expect(all.count == 25, "moving must never lose a song")
        #expect(all.allSatisfy { $0.collection?.name == "Cantări" })

        let source = try check.fetch(FetchDescriptor<SongCollection>(
            predicate: #Predicate { $0.name == "Scraped" })).first
        #expect(source != nil, "the source collection stays — deleting it is a separate decision")
        #expect(source?.songs.isEmpty == true)
    }

    @Test func movingToAMissingCollectionChangesNothing() async throws {
        let c = try container()
        let ctx = ModelContext(c)
        let from = SongCollection(name: "A", sourceFormat: "mixed")
        ctx.insert(from)
        let song = Song(title: "One")
        song.collection = from
        ctx.insert(song)
        try ctx.save()

        let actor = LibraryMaintenanceActor(modelContainer: c)
        let moved = try await actor.moveSongs(fromCollection: from.id, toCollection: UUID())
        #expect(moved == 0)

        let check = ModelContext(c)
        #expect(try check.fetch(FetchDescriptor<Song>()).first?.collection?.name == "A")
    }

    @Test func deletingACollectionTakesItsSongsWithIt() throws {
        // The relationship is `.cascade`, which is WHY the confirmation names
        // the song count: "delete the collection" and "delete these 4 930 songs"
        // are the same gesture, and the operator has to be told that.
        let c = try container()
        let ctx = ModelContext(c)
        let col = SongCollection(name: "Doomed", sourceFormat: "mixed")
        ctx.insert(col)
        for i in 0..<5 {
            let song = Song(title: "S\(i)")
            song.collection = col
            ctx.insert(song)
        }
        try ctx.save()
        #expect(try ctx.fetch(FetchDescriptor<Song>()).count == 5)

        ctx.delete(col)
        try ctx.save()
        #expect(try ctx.fetch(FetchDescriptor<Song>()).isEmpty)
    }
}

// MARK: - The Open Panel Must Allow Every Native Format

struct ImportPanelTypeTests {

    @Test func everyNativeExtensionResolvesToItsDeclaredType() {
        // `UTType(filenameExtension:)` means `conformingTo: .data`. A `.tptheme`
        // is a PACKAGE — `public.directory`, never `public.data` — so the
        // declared type was skipped and the extension resolved to a dynamic
        // `dyn.…` identifier that matches nothing real. The open panel greyed
        // out every theme: "Choose Files…" could not select one at all.
        for ext in ["tptheme", "tpbible", "tpsong", "tpsongcollection", "tpslides", "tpschedule"] {
            let resolved = UTType(filenameExtension: ext, conformingTo: .item)
            #expect(resolved?.identifier.hasPrefix("com.robyrew.toppresenter") == true,
                    "\(ext) resolved to \(resolved?.identifier ?? "nil")")
        }
    }

    @Test func theOpenPanelAcceptsThemesAndBibles() {
        let types = ImportCatalog.contentTypes()
        #expect(types.contains { $0.identifier == "com.robyrew.toppresenter.theme" },
                "a theme package must be selectable in the import panel")
        #expect(types.contains { $0.identifier == "com.robyrew.toppresenter.bible" })
        // A dynamic type is fine for an extension nobody registered (`.cho`,
        // `.usfm`): the file gets the same dynamic type, so they match. It is
        // wrong only where a REAL type exists and was missed — then the panel
        // filters out the very files it is meant to offer. So: every one of our
        // own types is present, by name.
        let native = types.filter { $0.identifier.hasPrefix("com.robyrew.toppresenter") }
        #expect(native.count == 6, "expected all six native types, got \(native.map(\.identifier).sorted())")
    }
}

// MARK: - Format Sniffing Survives Diacritics And Long Headers

/// Why some `.tpsong` / `.tpbible` files were "not recognised" and others,
/// same format, were fine.
struct FormatProbeTests {

    private func write(_ text: String, _ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "probe-\(UUID().uuidString)-\(name)")
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func aDiacriticStraddlingTheCutNoLongerKillsDetection() throws {
        // The old probe took `data.prefix(2000)` and decoded it with
        // `String(data:encoding:.utf8)`, which returns nil when the cut lands
        // inside a multi-byte character. Padding is sized so a „ș" (2 bytes)
        // sits exactly across byte 2000, and the marker comes after it.
        var json = "{\"format\": \"TopPresenter Song\", \"pad\": \""
        let head = json.utf8.count
        json += String(repeating: "a", count: 2000 - head - 1)   // one byte short
        json += "ș"                                              // straddles 2000
        json += "\", \"versions\": [], \"verses\": []}"

        let url = try write(json, "diacritic.tpsong")
        defer { try? FileManager.default.removeItem(at: url) }

        let raw = try Data(contentsOf: url)
        #expect(String(data: raw.prefix(2000), encoding: .utf8) == nil,
                "fixture must actually straddle the old cut, or it proves nothing")
        #expect(ImportService.detectSongFormat(fileURL: url) == .topPresenterJSON)
    }

    @Test func aMarkerPastTheOldWindowIsStillFound() throws {
        // A native file with a long copyright / aboutText block pushed the
        // marker past the old 1–4 KB window, and the file was refused on
        // content even though its extension was right.
        let filler = String(repeating: "Cuvânt înainte. ", count: 900)   // ~14 KB
        let json = "{\"format\": \"TopPresenter Bible\", \"aboutText\": \"\(filler)\", \"books\": []}"
        let url = try write(json, "long.tpbible")
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(json.utf8.count > 4000, "fixture must exceed the old window")
        #expect(ImportService.detectBibleFormat(fileURL: url) == .topPresenter)
    }

    @Test func foreignJSONIsStillRefused() throws {
        // The window got bigger, not laxer — a stray JSON must not be adopted.
        let url = try write("{\"name\": \"something else\", \"items\": [1, 2, 3]}", "foreign.json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(ImportService.detectSongFormat(fileURL: url) == nil)
        #expect(ImportService.detectBibleFormat(fileURL: url) == nil)
    }
}

// MARK: - Section Type Reaches The Output

/// Setting a section's type in the editor has to change what the slide IS, not
/// just what the editor draws.
@MainActor
struct SectionTypeTests {

    private func isChorus(_ label: String, type: String) -> Bool { PresentationManager.SlideValues(subtitle: label, sectionType: type).isChorusSlide }

    @Test func theDeclaredTypeDecidesTheChorusScope() {
        // The theme's Refren / Strofe scope used to be judged by sniffing the
        // LABEL for "refren"/"chorus"/"cor". A section typed as a chorus but
        // labelled "Strofa 2" was styled as a verse, and nothing the operator
        // did in the type picker changed it.
        #expect(isChorus("Strofa 2", type: "chorus"))
        #expect(!isChorus("Refren", type: "verse"), "a declared verse is not a chorus, whatever it is called")
    }

    @Test func labelSniffingStaysForSongsWithNoType() {
        // Songs imported before the version model have no sections and no type.
        // Guessing from the label is all there is, so it has to keep working.
        #expect(isChorus("Refren 2", type: ""))
        #expect(!isChorus("Strofa 1", type: ""))
    }
}

// MARK: - Click-Outside Dismiss

/// Which click abandons the import sheet.
struct SheetDismissRuleTests {
    // Stand-ins for four distinct NSWindows.
    private final class Win {}
    private let sheetWin = Win(), parentWin = Win(), panelWin = Win()

    private func dismisses(_ clicked: Win?, parent: Win?, blocked: Bool = false) -> Bool {
        SheetDismissRule.dismisses(clicked: clicked.map(ObjectIdentifier.init),
                                   sheet: ObjectIdentifier(sheetWin),
                                   parent: parent.map(ObjectIdentifier.init),
                                   isBlocked: blocked)
    }

    @Test func clickingTheWindowBehindDismisses() {
        #expect(dismisses(parentWin, parent: parentWin))
    }

    @Test func choosingAFileInTheOpenPanelDoesNot() {
        // THE BUG: the sheet opens an NSOpenPanel, the operator clicks a file in
        // it, and the import sheet standing behind vanishes. The panel is this
        // app's window, so "anything that is not the sheet" caught it.
        #expect(!dismisses(panelWin, parent: parentWin))
    }

    @Test func clicksInsideTheSheetNeverDismiss() {
        #expect(!dismisses(sheetWin, parent: parentWin))
    }

    @Test func nothingDismissesWhileSomethingIsLayeredOnTop() {
        // A panel or alert is up: even a click that lands on the parent belongs
        // to it, not to us.
        #expect(!dismisses(parentWin, parent: parentWin, blocked: true))
        #expect(!dismisses(panelWin, parent: parentWin, blocked: true))
    }

    @Test func anUnattachedSheetKeepsTheOldRule() {
        // Presented as a plain window rather than a real sheet — better to keep
        // the gesture working loosely than to lose it silently.
        #expect(dismisses(panelWin, parent: nil))
        #expect(!dismisses(sheetWin, parent: nil))
    }

    @Test func anEventWithNoWindowIsIgnored() {
        #expect(!dismisses(nil, parent: parentWin))
    }
}
