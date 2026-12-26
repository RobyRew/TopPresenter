//
//  DataPathTests.swift
//  TopPresenterTests
//
//  The library's write and index paths at the points that broke on a large
//  library: where the "background" actors run, the search index's incremental
//  updates and orderings, song identity on import, the editor's flattened
//  cache and arrangement edits, and the export of songs older than versions.
//

import Testing
import Foundation
import SwiftData
@testable import TopPresenter

private func entry(_ title: String, id: UUID = UUID(), author: String = "", language: String = "ro",
                   collection: UUID? = nil, modified: TimeInterval = 0, blob: String? = nil) -> SongIndexEntry {
    SongIndexEntry(id: id, title: title, author: author, language: language, songNumber: "",
                   songbookName: "", collectionID: collection, collectionName: "", versionCount: 1,
                   hasMedia: false, verified: false, modifiedDate: Date(timeIntervalSince1970: modified),
                   firstLine: "", blob: searchFold(blob ?? title), songKey: title, sourceFormat: "",
                   webHost: "", foldedTitle: searchFold(title))
}

// MARK: - Where the actors run

/// A `@ModelActor` ran its jobs on the main thread on this OS, so the song
/// import, the index build and the bulk deletes all froze the window. These
/// pin the replacement: plain actors on the cooperative pool.
@Suite("Library actors run off the main thread")
struct LibraryActorThreadTests {
    @Test func theIndexBuilder() async throws {
        let builder = SearchIndexBuilder(modelContainer: try memoryContainer())
        #expect(await builder.executesOnMainThread() == false)
    }

    @Test func theImporter() async throws {
        let importer = BackgroundImportActor(modelContainer: try memoryContainer())
        #expect(await importer.executesOnMainThread() == false)
    }

    @Test func theMaintenanceActor() async throws {
        let maintenance = LibraryMaintenanceActor(modelContainer: try memoryContainer())
        #expect(await maintenance.executesOnMainThread() == false)
    }
}

// MARK: - Search index state

@Suite("Search index — incremental state")
struct SongIndexStateTests {
    private func library(_ n: Int) -> [SongIndexEntry] {
        (0..<n).map { i in
            entry("Cântec \((i * 7919) % 1000) \(i % 13)", author: "Autor \(i % 5)",
                  language: i % 4 == 0 ? "en" : "ro", collection: nil,
                  modified: Double((i * 31) % 97), blob: "cuvant\(i % 17) refren\(i % 3) cantec")
        }
    }

    private func renamed(_ e: SongIndexEntry, _ title: String) -> SongIndexEntry {
        entry(title, id: e.id, author: e.author, language: e.language, collection: e.collectionID,
              modified: e.modifiedDate.timeIntervalSince1970 + 1000, blob: title + " nou")
    }

    /// Edits, deletes and new songs in one change must leave the state exactly
    /// as a full build over the same entries would — orderings, postings and
    /// the derived tables alike.
    @Test func editsDeletesAndAppendsMatchAFullBuild() throws {
        let base = SongIndexState.build(entries: library(300))
        var fresh: [UUID: SongIndexEntry] = [:]
        var requested = Set<UUID>()
        for i in stride(from: 0, to: 60, by: 10) {
            let old = base.entries[i]
            fresh[old.id] = renamed(old, "Zz \(i) " + old.title)
            requested.insert(old.id)
        }
        for i in stride(from: 3, to: 300, by: 41) { requested.insert(base.entries[i].id) }
        for k in 0..<3 {
            let new = entry("Nou \(k)", blob: "nou unic\(k)")
            fresh[new.id] = new
            requested.insert(new.id)
        }

        let next = base.applying(fresh: fresh, requested: requested)
        let full = SongIndexState.build(entries: next.entries)

        #expect(next.entries.count == 300 - 8 + 3)
        for key in SongSortKey.allCases {
            #expect(next.orders[key] == full.orders[key], "ordering \(key) drifted from a full sort")
        }
        let nextTokens = try #require(next.tokens as? TokenIndex), fullTokens = try #require(full.tokens as? TokenIndex)
        #expect(nextTokens.tokens == fullTokens.tokens)
        #expect(nextTokens.postings == fullTokens.postings)
        #expect(next.languages == full.languages)
        #expect(next.collectionCounts == full.collectionCounts)
    }

    @Test func aTokenIndexWithEntriesRemovedEqualsOneBuiltWithoutThem() {
        let blobs = (0..<200).map { "a\($0 % 7) b\($0 % 11) shared \($0)" }
        let full = TokenIndex.build(blobs: blobs)
        let removed: [Int32] = [0, 5, 6, 100, 199]
        let pruned = full.removing(entries: removed, blobs: removed.map { blobs[Int($0)] })
        let kept = blobs.enumerated().filter { !removed.contains(Int32($0.offset)) }.map(\.element)
        let rebuilt = TokenIndex.build(blobs: kept)
        #expect(pruned.tokens == rebuilt.tokens)
        #expect(pruned.postings == rebuilt.postings)
    }

    @Test func everyOrderingCoversEveryEntryExactlyOnce() {
        let state = SongIndexState.build(entries: library(120))
        for key in SongSortKey.allCases {
            let order = state.orders[key] ?? []
            #expect(order.count == 120)
            #expect(Set(order).count == 120)
        }
    }
}

// MARK: - Pending changes

@Suite("Search index — pending changes")
struct PendingIndexChangesTests {
    /// "Everything changed" followed by a song edit inside one debounce window
    /// used to narrow the rebuild to that one song.
    @Test func everythingStaysEverything() {
        var p = PendingIndexChanges()
        p.record(kinds: nil, songIDs: nil)
        p.record(kinds: [ImportKind.song.rawValue], songIDs: [UUID()])
        #expect(p.touchesMedia && p.touchesSessions && p.touchesBibles && p.touchesSongs)
        #expect(p.songIDs == nil)
    }

    @Test func namedSongEditsStayIncremental() {
        var p = PendingIndexChanges()
        let a = UUID(), b = UUID()
        p.record(kinds: [ImportKind.song.rawValue], songIDs: [a])
        p.record(kinds: [ImportKind.song.rawValue], songIDs: [b])
        #expect(p.songIDs == [a, b])
        #expect(!p.touchesMedia)
    }

    @Test func anUnnamedSongChangeForcesAFullSongRebuild() {
        var p = PendingIndexChanges()
        p.record(kinds: [ImportKind.song.rawValue], songIDs: [UUID()])
        p.record(kinds: [ImportKind.song.rawValue], songIDs: nil)
        #expect(p.songIDs == nil)
    }

    @Test func aBibleChangeDoesNotTouchSongs() {
        var p = PendingIndexChanges()
        p.record(kinds: [ImportKind.bible.rawValue], songIDs: nil)
        #expect(!p.touchesSongs)
        #expect(p.touchesBibles)
    }

    @Test func nothingRecordedIsEmpty() {
        #expect(PendingIndexChanges().isEmpty)
    }
}

// MARK: - Publishing

@MainActor
@Suite("Search index — publishing", .serialized)
struct SearchIndexPublishTests {
    /// The crash: orderings were cleared AFTER `songs` was published and an
    /// `await` later, so a render in between indexed the new, shorter array
    /// with the old positions.
    @Test func aDeletedSongLeavesTheIndexAndEveryOrderingMatches() async throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let songs = (0..<20).map { SongFactory.create(title: "Cântec \($0)", context: ctx) }
        try ctx.save()
        let index = SearchIndex()
        index.configure(container: container)
        await index.rebuildNow()
        #expect(index.songs.count == 20)

        let gone = songs[3].id
        ctx.delete(songs[3])
        try ctx.save()
        index.scheduleRebuild(after: .zero, changed: [ImportKind.song.rawValue], songIDs: [gone])
        await index.flushPendingChanges()

        #expect(index.songs.count == 19)
        #expect(!index.songs.contains { $0.id == gone })
        for key in SongSortKey.allCases {
            let order = index.sortedOrder(for: key)
            #expect(order.count == index.songs.count)
            #expect(order.allSatisfy { Int($0) < index.songs.count })
        }
    }

    @Test func anEditIsVisibleAfterTheNamedChange() async throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let song = SongFactory.create(title: "Vechi", context: ctx)
        try ctx.save()
        let index = SearchIndex()
        index.configure(container: container)
        await index.rebuildNow()

        song.title = "Nou titlu"
        song.rebuildFlattenedCache(in: ctx)
        try ctx.save()
        index.scheduleRebuild(after: .zero, changed: [ImportKind.song.rawValue], songIDs: [song.id])
        await index.flushPendingChanges()
        #expect(index.songs.first { $0.id == song.id }?.title == "Nou titlu")
        #expect(await index.searchSongs("titlu").contains { $0.id == song.id })
        // And again: the second edit of the same song must not read stale values.
        song.title = "Al treilea"
        song.rebuildFlattenedCache(in: ctx)
        try ctx.save()
        index.scheduleRebuild(after: .zero, changed: [ImportKind.song.rawValue], songIDs: [song.id])
        await index.flushPendingChanges()
        #expect(index.songs.first { $0.id == song.id }?.title == "Al treilea")
    }

}

// MARK: - The flattened cache

@MainActor
@Suite("Song flattened cache")
struct SongFlattenedCacheTests {
    @Test func itIsFlattenedFromTheStarredOriginalNotTheFirstVersion() throws {
        let ctx = ModelContext(try memoryContainer())
        let song = Song(title: "Două")
        ctx.insert(song)
        let v1 = SongVersion(name: "Unu", order: 0)
        ctx.insert(v1)
        v1.song = song
        let s1 = SongSection(sectionKey: "v1", type: "verse", label: "S1", order: 0,
                             lines: [SongLine(text: "din prima")])
        ctx.insert(s1)
        s1.version = v1
        let v2 = SongVersion(name: "Doi", order: 1)
        ctx.insert(v2)
        v2.song = song
        let s2 = SongSection(sectionKey: "v1", type: "verse", label: "S1", order: 0,
                             lines: [SongLine(text: "din a doua")])
        ctx.insert(s2)
        s2.version = v2
        song.originalVersionID = v2.id.uuidString

        song.rebuildFlattenedCache(in: ctx)
        try ctx.save()

        #expect(song.sortedVerses.map(\.text) == ["din a doua"])
        #expect(song.searchText.contains("din prima"), "every version's lyrics are searchable")
        #expect(song.searchText.contains("din a doua"))
    }

    @Test func aSongFromBeforeVersionsKeepsItsCache() throws {
        let ctx = ModelContext(try memoryContainer())
        let song = Song(title: "Vechi")
        ctx.insert(song)
        let verse = SongVerse(label: "Strofa 1", verseType: "verse", text: "Linia unu", order: 0)
        ctx.insert(verse)
        verse.song = song
        try ctx.save()

        song.rebuildFlattenedCache(in: ctx)
        try ctx.save()
        #expect(song.sortedVerses.map(\.text) == ["Linia unu"])
        #expect(song.searchText.contains("linia unu"))
    }
}

// MARK: - Arrangement edits

@Suite("Arrangement follows section edits")
struct SongArrangementEditingTests {
    @Test func anEmptyArrangementStaysEmpty() {
        #expect(SongArrangementEditing.appending("v3", to: []) == [])
        #expect(SongArrangementEditing.inserting("v3", after: "v1", in: []) == [])
    }

    @Test func aNewSectionPlaysLast() {
        #expect(SongArrangementEditing.appending("v3", to: ["v1", "c", "v2", "c"]) == ["v1", "c", "v2", "c", "v3"])
    }

    @Test func aCopyPlaysAfterTheLastPlayOfItsSource() {
        #expect(SongArrangementEditing.inserting("c2", after: "c", in: ["v1", "c", "v2", "c"])
                == ["v1", "c", "v2", "c", "c2"])
        #expect(SongArrangementEditing.inserting("x", after: "missing", in: ["v1"]) == ["v1", "x"])
    }

    @Test func aDeletedSectionLeavesEveryPlay() {
        #expect(SongArrangementEditing.removing("c", from: ["v1", "c", "v2", "c"]) == ["v1", "v2"])
    }

    @Test func aPlainArrangementFollowsAReorderACustomOneDoesNot() {
        #expect(SongArrangementEditing.reordered(["v1", "v2", "c"], from: ["v1", "v2", "c"], to: ["v2", "v1", "c"])
                == ["v2", "v1", "c"])
        #expect(SongArrangementEditing.reordered(["v1", "c", "v2", "c"], from: ["v1", "v2", "c"], to: ["v2", "v1", "c"])
                == ["v1", "c", "v2", "c"])
    }

    @Test func keysNeverCollide() {
        #expect(SongArrangementEditing.uniqueKey("v2", taken: ["v1"]) == "v2")
        #expect(SongArrangementEditing.uniqueKey("v2", taken: ["v2"]) == "v2b")
        #expect(SongArrangementEditing.uniqueKey("v2", taken: ["v2", "v2b"]) == "v2c")
    }
}

// MARK: - Song import identity

@MainActor
@Suite("Song import — identity, chunks, cancel", .serialized)
struct SongImportIdentityTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "songid-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// A .tpsong file written through the app's own exporter.
    private func songFile(_ title: String, lines: [String], ccli: String = "", in dir: URL) throws -> URL {
        let ctx = ModelContext(try memoryContainer())
        let song = SongFactory.create(title: title, context: ctx)
        song.ccliNumber = ccli
        song.activeVersion?.sortedSections.first?.lines = lines.map { SongLine(text: $0) }
        song.rebuildFlattenedCache(in: ctx)
        try ctx.save()
        let url = dir.appending(path: "\(UUID().uuidString).tpsong")
        try ExportService.exportSongToTopPresenterJSON(song).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func songs(in ctx: ModelContext) throws -> [Song] {
        try ctx.fetch(FetchDescriptor<Song>())
    }

    /// Matching on the title alone merged these into ONE song with two
    /// "arrangements" of different lyrics.
    @Test func twoDifferentSongsThatShareATitleAreBothKept() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = try songFile("Isus", lines: ["Isus e Domnul meu", "a doua"], in: dir)
        let b = try songFile("Isus", lines: ["Cu totul alt cântec", "altceva"], in: dir)
        let ctx = ModelContext(try memoryContainer())

        let result = await ImportService.importSongItems(urls: [a, b], collectionName: "Test",
                                                         modelContext: ctx, duplicateResolution: .addAsVersion)
        #expect(result.importedTitles.count == 2)
        #expect(result.mergedTitles.isEmpty)
        #expect(try songs(in: ctx).count == 2)
    }

    @Test func reimportingTheSameFileAddsNothing() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = try songFile("Mare ești", lines: ["Mare ești Tu, Doamne", "refren"], in: dir)
        let ctx = ModelContext(try memoryContainer())

        _ = await ImportService.importSongItems(urls: [a], collectionName: "Test",
                                                modelContext: ctx, duplicateResolution: .addAsVersion)
        let again = await ImportService.importSongItems(urls: [a], collectionName: "Test",
                                                        modelContext: ctx, duplicateResolution: .addAsVersion)
        #expect(again.importedTitles.isEmpty)
        #expect(again.mergedTitles.isEmpty)
        #expect(again.skipped.count == 1)
        let all = try songs(in: ctx)
        #expect(all.count == 1)
        #expect(all.first?.versions.count == 1, "the same arrangement was added a second time")
    }

    @Test func theSameTitleAndFirstLineWithNewLyricsBecomesAnArrangement() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = try songFile("Cântă", lines: ["Prima linie a cântecului", "strofa veche"], in: dir)
        let b = try songFile("Cântă", lines: ["Prima linie a cântecului", "strofa nouă, alt text"], in: dir)
        let ctx = ModelContext(try memoryContainer())

        _ = await ImportService.importSongItems(urls: [a], collectionName: "Test",
                                                modelContext: ctx, duplicateResolution: .addAsVersion)
        let second = await ImportService.importSongItems(urls: [b], collectionName: "Test",
                                                         modelContext: ctx, duplicateResolution: .addAsVersion)
        #expect(second.mergedTitles == ["Cântă"])
        let all = try songs(in: ctx)
        #expect(all.count == 1)
        #expect(all.first?.versions.count == 2)
    }

    @Test func aCCLIMatchIsTheSameSongWhateverTheTitle() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = try songFile("How Great", lines: ["O Lord my God"], ccli: "14181", in: dir)
        let b = try songFile("Cât de mare ești", lines: ["O, Doamne, Dumnezeul meu"], ccli: "14181", in: dir)
        let ctx = ModelContext(try memoryContainer())

        _ = await ImportService.importSongItems(urls: [a], collectionName: "Test",
                                                modelContext: ctx, duplicateResolution: .addAsVersion)
        let second = await ImportService.importSongItems(urls: [b], collectionName: "Test",
                                                         modelContext: ctx, duplicateResolution: .addAsVersion)
        #expect(second.mergedTitles.count == 1)
        #expect(try songs(in: ctx).count == 1)
    }

    /// Cancelling keeps what was saved and SAYS it stopped.
    /// Stop, as soon as something is in the library. Songs are written in
    /// batches, so there have to be more of them than one batch takes.
    @Test func cancellingReportsAPartialImport() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        // One library for all of them: a new one for each took most of the test.
        let written = ModelContext(try memoryContainer())
        let files = try (0..<900).map { n in
            let song = SongFactory.create(title: "Cântec \(n)", context: written), url = dir.appending(path: "\(n).tpsong")
            song.activeVersion?.sortedSections.first?.lines = [SongLine(text: "linia \(n)")]
            try ExportService.exportSongToTopPresenterJSON(song).write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        let container = try memoryContainer()
        let ctx = ModelContext(container)

        let result = await ImportService.importSongItems(
            urls: files, collectionName: "Test", modelContext: ctx, duplicateResolution: .addAsVersion,
            isCancelled: { ((try? ModelContext(container).fetchCount(FetchDescriptor<Song>())) ?? 0) > 0 })
        #expect(result.wasCancelled)
        #expect((1..<900).contains(result.importedTitles.count), "\(result.importedTitles.count) of 900")
        #expect(try songs(in: ctx).count == result.importedTitles.count, "the summary and the store disagree")
        #expect(result.failures.isEmpty, "a file that Stop came before did not fail")
    }

    @Test func aBlankCollectionNameStillGetsAName() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = try songFile("Singur", lines: ["un rând"], in: dir)
        let ctx = ModelContext(try memoryContainer())
        let result = await ImportService.importSongItems(urls: [a], collectionName: "   ",
                                                         modelContext: ctx, duplicateResolution: .addAsVersion)
        #expect(result.collection?.name.trimmingCharacters(in: .whitespaces).isEmpty == false)
    }
}

// MARK: - Export

@MainActor
@Suite("Song export of old songs")
struct LegacySongExportTests {
    /// Songs imported before versions existed exported with no lyrics at all.
    @Test func aSongWithoutVersionsExportsItsLyrics() throws {
        let ctx = ModelContext(try memoryContainer())
        let song = Song(title: "Vechi")
        ctx.insert(song)
        let verse = SongVerse(label: "Strofa 1", verseType: "verse", text: "Linia unu\nLinia doi", order: 0)
        ctx.insert(verse)
        verse.song = song
        try ctx.save()

        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let parsed = try #require(TopPresenterSongImporter.result(fromJSON: json))
        #expect(parsed.verses.map(\.text) == ["Linia unu\nLinia doi"])
    }
}

// MARK: - Store recovery

@MainActor
@Suite("Store recovery keeps the write-ahead log with its store")
struct StoreRecoveryWALTests {
    @Test func aQuarantinedStoreKeepsItsWAL() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "srwal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "broken.store")
        try Data(repeating: 0xAB, count: 64_000).write(to: url)
        try Data(repeating: 0xCD, count: 4096).write(to: URL(fileURLWithPath: url.path + "-wal"))

        let schema = Schema([PresentationSlide.self])
        let outcome = StoreRecovery.open(schema: schema,
                                         configuration: ModelConfiguration(schema: schema, url: url),
                                         label: "test")
        guard case .startedFreshAfterQuarantine(let movedTo, _) = outcome.result else {
            Issue.record("expected a quarantine, got \(outcome.result)")
            return
        }
        #expect(FileManager.default.fileExists(atPath: movedTo.appending(path: "broken.store-wal").path),
                "the quarantined store lost its write-ahead log")
        let strays = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("sidecars") }
        #expect(strays.isEmpty, "a sidecars folder was left behind: \(strays)")
    }
}

// MARK: - Plain-text labels

@Suite("Plain-text song labels")
struct PlainTextLabelTests {
    private func sections(_ text: String) -> [SongImportSection] {
        PlainTextSongImporter.parse(content: text, fallbackTitle: "T").versions.first?.sections ?? []
    }

    /// Matching labels by prefix ate real first lines.
    @Test func aLyricLineThatStartsLikeALabelIsKept() {
        let s = sections("Preamărit să fie Domnul\nCu toată inima\n\nCoroana vieții\nalt rând")
        let lines = s.flatMap { $0.lines.map(\.text) }
        #expect(lines.contains("Preamărit să fie Domnul"))
        #expect(lines.contains("Coroana vieții"))
        #expect(s.allSatisfy { $0.type == "verse" })
    }

    @Test func labelWordsStillMarkSections() {
        let s = sections("Strofa 2\nprima\n\nRefren:\naleluia\n\n[Pre-refren]\nînainte\n\nFinal\namin")
        #expect(s.map(\.type) == ["verse", "chorus", "prechorus", "ending"])
        #expect(!s.flatMap { $0.lines.map(\.text) }.contains("Strofa 2"))
    }
}

// MARK: - Session runner

@MainActor
@Suite("Session runner follows its item")
struct SessionRunnerAnchorTests {
    @Test func deletingAnEarlierItemKeepsTheRunnerOnTheSameItem() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let schedule = ServiceSchedule(name: "Duminică")
        ctx.insert(schedule)
        let items = (0..<4).map { ScheduleItem(title: "Text \($0)", itemType: "text", content: "c\($0)", order: $0) }
        for item in items {
            ctx.insert(item)
            item.schedule = schedule
        }
        try ctx.save()

        let cues = makeCues(ctx), runner = cues.runner
        cues.show(schedule)
        cues.show(schedule, at: 2)
        let current = runner.currentItemID(context: ctx)
        #expect(current == items[2].id)

        let second = items[2].id
        runner.reorder(schedule, moving: [items[0].id], context: ctx) {
            ctx.delete(items[0])
            try? ctx.save()
        }
        #expect(runner.currentItemID(context: ctx) == second,
                "the runner moved to a different item when an earlier one was deleted")
    }

    /// A B C D E with C live: C goes, then A, then D is put before B. What
    /// comes next was one further each time.
    @Test func theGapOfADeletedItemStaysWhereItWas() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let schedule = ServiceSchedule(name: "Duminică")
        ctx.insert(schedule)
        for (order, title) in ["A", "B", "C", "D", "E"].enumerated() {
            let item = ScheduleItem(title: title, itemType: "text", content: title, order: order)
            ctx.insert(item)
            item.schedule = schedule
        }
        try ctx.save()
        func item(_ title: String) throws -> ScheduleItem { try #require(schedule.items.first { $0.title == title }) }
        let cues = makeCues(ctx), runner = cues.runner
        func delete(_ title: String) throws {
            let gone = try item(title)
            runner.reorder(schedule, moving: [gone.id], context: ctx) {
                ctx.delete(gone)
                try? ctx.save()
            }
        }
        cues.show(schedule, at: 2)
        try delete("C")
        #expect(runner.isBetweenItems)
        try delete("A")
        #expect(schedule.sortedItems.map(\.title) == ["B", "D", "E"])
        #expect(runner.itemIndex == 1, "the gap is after B")

        let d = try item("D"), e = try item("E")
        runner.reorder(schedule, moving: [e.id], context: ctx) { (d.order, e.order) = (e.order, d.order) }
        cues.showNext()
        #expect(runner.currentItemID(context: ctx) == e.id, "an item put into the gap is the next one")
        cues.showPreceding()
        #expect(runner.currentItemID(context: ctx) == (try item("B")).id)
    }
}

// MARK: - The strongest duplicate wins

@MainActor
@Suite("Song import — every candidate is compared", .serialized)
struct SongImportBestVerdictTests {
    private func songFile(_ title: String, lines: [String], in dir: URL) throws -> URL {
        let ctx = ModelContext(try memoryContainer())
        let song = SongFactory.create(title: title, context: ctx)
        song.activeVersion?.sortedSections.first?.lines = lines.map { SongLine(text: $0) }
        song.rebuildFlattenedCache(in: ctx)
        try ctx.save()
        let url = dir.appending(path: "\(UUID().uuidString).tpsong")
        try ExportService.exportSongToTopPresenterJSON(song).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Two songs share a title. A file identical to the SECOND must be found
    /// identical — not stop at a title-only match on the first.
    @Test func anIdenticalSecondSongIsFoundBehindATitleOnlyFirst() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "best-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = try songFile("Isus", lines: ["Primul cântec", "a"], in: dir)
        let second = try songFile("Isus", lines: ["Al doilea cântec", "b"], in: dir)
        let ctx = ModelContext(try memoryContainer())

        _ = await ImportService.importSongItems(urls: [first, second], collectionName: "Test",
                                                modelContext: ctx, duplicateResolution: .addAsVersion)
        #expect(try ctx.fetchCount(FetchDescriptor<Song>()) == 2)

        let again = await ImportService.importSongItems(urls: [second], collectionName: "Test",
                                                        modelContext: ctx, duplicateResolution: .addAsVersion)
        #expect(again.skipped.count == 1)
        #expect(again.importedTitles.isEmpty)
        #expect(try ctx.fetchCount(FetchDescriptor<Song>()) == 2)
    }
}

// MARK: - Verse index from columns

@MainActor
@Suite("Verse index from columns")
struct VerseIndexColumnsTests {
    /// The column path replaces the relationship walk for real stores; it must
    /// produce exactly what the walk did — order, counts, folding, tokens.
    @Test func columnsMatchTheWalkOnAStoreOnDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "vcol-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                           configurations: [ModelConfiguration(url: dir.appending(path: "v.store"))])
        let context = ModelContext(container)
        let module = BibleModule(name: "Test", abbreviation: "TST", sourceFormat: "test")
        context.insert(module)
        // Books, chapters and verses deliberately OUT of order.
        for (bookNumber, name) in [(43, "Ioan"), (40, "Matei")] {
            let book = BibleBook(name: name, bookNumber: bookNumber, testament: "NT")
            book.module = module
            context.insert(book)
            for chapterNumber in [2, 1] {
                let chapter = BibleChapter(chapterNumber: chapterNumber)
                chapter.book = book
                context.insert(chapter)
                for verseNumber in [3, 1, 2] {
                    let verse = BibleVerse(verseNumber: verseNumber,
                                           text: "Ăsta e \(name) \(chapterNumber):\(verseNumber)")
                    verse.chapter = chapter
                    context.insert(verse)
                }
            }
        }
        try context.save()

        let walked = try #require(SearchIndexBuilder.buildVerses(moduleID: module.id, in: ModelContext(container)))
        let columns = try #require(try SearchIndexBuilder.buildVersesFromColumns(moduleID: module.id,
                                                                                  container: container))
        #expect(columns.verses.map { "\($0.bookNumber) \($0.chapter):\($0.verse) \($0.folded)" }
                == walked.verses.map { "\($0.bookNumber) \($0.chapter):\($0.verse) \($0.folded)" })
        // Dictionaries print in no fixed order: compare the counts sorted.
        func describe(_ b: BookIndexEntry) -> String {
            let counts = b.verseCounts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }
            return "\(b.bookNumber) \(b.name) \(b.chapterCount) \(counts)"
        }
        #expect(columns.books.map(describe) == walked.books.map(describe))
        #expect(columns.tokens.tokens == walked.tokens.tokens)
        #expect(columns.tokens.postings == walked.tokens.postings)
        #expect(columns.verses.first?.bookNumber == 40)
    }
}
