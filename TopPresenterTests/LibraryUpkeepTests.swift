//
//  LibraryUpkeepTests.swift
//  TopPresenterTests
//
//  What happens to the library around imports and edits: what the windows see
//  of a write made behind them, what is cleaned up, and how a library that does
//  not open comes back.
//

import CoreData
import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@MainActor private func temporaryFolder(_ name: String) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

@MainActor private func library(in folder: URL) throws -> ModelContainer {
    let schema = Schema(versionedSchema: SchemaV2.self)
    return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "library.store")))
}

private func record(_ title: String, _ verses: [String]) -> SongRecord {
    var record = SongRecord(PlainTextSongImporter.parse(content: verses.joined(separator: "\n\n"), fallbackTitle: title))
    record.title = title
    return record
}

@MainActor
@Suite("The windows and a library written behind them", .serialized)
final class LibraryBehindTheWindowsTests {
    /// A model object traps once its container is gone, and nothing below holds
    /// one: the store keeps the coordinator, the window keeps the song.
    private var containers: [ModelContainer] = []

    /// A window has a song open, and holds its arrangement and sections.
    private func openSong(in folder: URL, _ verses: [String]) async throws -> (StoredSongLibrary, LibraryManager, Song) {
        let container = try library(in: folder)
        containers.append(container)
        let main = container.mainContext
        main.insert(SongCollection(name: "Cor", sourceFormat: "mixed"))
        try main.save()
        let store = try await StoredSongLibrary(container: container)
        let id = UUID()
        try store.write([.add(id: id, record("Vechi", verses))], collection: "Cor")
        let song = try #require(main.currentSong(id))
        let window = LibraryManager()
        window.selectSong(song)
        #expect(window.selectedSongVersion?.sortedSections.map(\.plainText) == verses)
        #expect(song.sortedVerses.map(\.text) == verses)
        return (store, window, song)
    }

    @Test func aWindowSeesTheSongAnImportReplaced() async throws {
        let folder = try temporaryFolder("behind")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (store, window, song) = try await openSong(in: folder, ["întâi", "al doilea"])
        let version = try #require(window.selectedSongVersion), revision = window.songRevision

        try store.write([.replace(song: song.id, record("Nou", ["altul"]))], collection: "Cor")
        window.rereadSelectedSong()
        #expect(window.songRevision == revision + 1, "what shows the song is made again")
        #expect(song.title == "Nou")
        #expect(window.selectedSongVersion?.id == version.id, "the arrangement keeps its id")
        #expect(version.sortedSections.map(\.plainText) == ["altul"])
        #expect(song.sortedVerses.map(\.text) == ["altul"])
        #expect(SongSlideCache.slides(for: song, version: version).map(\.text) == ["altul"])

        window.rereadSelectedSong()
        #expect(window.songRevision == revision + 1, "nothing was written since")
    }

    @Test func aWindowSeesTheArrangementAnImportAdded() async throws {
        let folder = try temporaryFolder("behind")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (store, window, song) = try await openSong(in: folder, ["întâi"])
        #expect(song.versions.count == 1)
        try store.write([.append(song: song.id, record("Unu", ["alt text"]).versions, searchText: "alt text")], collection: "Cor")
        window.rereadSelectedSong()
        #expect(song.sortedVersions.map { $0.sortedSections.map(\.plainText) } == [["întâi"], ["alt text"]])
    }

    /// What a window has not saved yet is not taken from it.
    @Test func readingASongAgainKeepsAnUnsavedEdit() async throws {
        let folder = try temporaryFolder("behind")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (store, window, song) = try await openSong(in: folder, ["întâi"])
        song.author = "Nesalvat"
        try store.write([.replace(song: song.id, record("Nou", ["altul"]))], collection: "Cor")
        window.rereadSelectedSong()
        #expect(song.author == "Nesalvat")
        #expect(song.sortedVerses.map(\.text) == ["altul"])
    }

    /// Without its log of changes a library is still read and written by every
    /// context.
    @Test func trimmingTheLogOfChangesKeepsContextsInStep() async throws {
        let folder = try temporaryFolder("trim")
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try library(in: folder)
        let main = container.mainContext
        let song = Song(title: "Unu")
        main.insert(song)
        try main.save()
        for number in 0..<30 {
            main.insert(SongCollection(name: "C\(number)", sourceFormat: "mixed"))
            try main.save()
        }
        func transactions() throws -> Int {
            let store = try SQLiteDatabase(url: folder.appending(path: "library.store"), readOnly: true)
            var count = 0
            try store.each("select count(*) from ATRANSACTION") { count = Int($0.int(0)) }
            return count
        }
        #expect(try transactions() > 30)
        try SwiftDataModelBridge.trimHistory(of: container, before: .now.addingTimeInterval(10))
        #expect(try transactions() < 3)

        let id = song.id
        let other = ModelContext(container)
        try #require(other.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first).title = "Doi"
        try other.save()
        #expect(main.currentSong(id)?.title == "Doi")
        #expect(song.title == "Doi")
        main.insert(Song(title: "Trei"))
        try main.save()
        #expect(try main.fetchCount(FetchDescriptor<Song>()) == 2)
    }
}

// MARK: - A library that does not open

@MainActor
@Suite("A library that does not open")
struct PutAsideLibraryTests {
    private let schema = Schema([PresentationSlide.self])
    private struct FullDisk: LocalizedError { var errorDescription: String? { "No space left" } }

    private func open(_ url: URL, label: String, failing: Bool = false) -> StoreRecovery.Outcome {
        let configuration = ModelConfiguration(schema: schema, url: url)
        guard failing else { return StoreRecovery.open(schema: schema, configuration: configuration, label: label) }
        return StoreRecovery.open(schema: schema, configuration: configuration, label: label) { _, _ in
            // What SQLite leaves when it cannot write: the start of a log,
            // where there was none.
            let log = url.path + "-wal"
            if !FileManager.default.fileExists(atPath: log) { try? Data([1]).write(to: URL(fileURLWithPath: log)) }
            throw FullDisk()
        }
    }

    private func titles(_ container: ModelContainer) throws -> [String] {
        try ModelContext(container).fetch(FetchDescriptor<PresentationSlide>()).map(\.title).sorted()
    }

    /// A library at `url` as a crash leaves it: the slide is in its log and not
    /// yet in the store. Copied from one that is still open, so that no
    /// connection to the copy closes while a test moves it.
    private func leave(_ title: String, at url: URL) throws {
        let fm = FileManager.default
        let folder = try temporaryFolder("source")
        defer { try? fm.removeItem(at: folder) }
        let source = folder.appending(path: url.lastPathComponent)
        let container = open(source, label: "source").container
        try withExtendedLifetime(container) {
            let context = ModelContext(container)
            context.insert(PresentationSlide(title: title, content: "", subtitle: "", slideType: "text", order: 0))
            try context.save()
            for part in ["", "-wal"] {
                try fm.copyItem(atPath: source.path + part, toPath: url.path + part)
            }
        }
    }

    /// The disk was full: the library was moved aside, no new one could be
    /// made, and the next start opened an empty one and said nothing.
    @Test func withAFullDiskTheLibraryStaysInItsPlace() throws {
        let folder = try temporaryFolder("full")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.store")
        try leave("Păstrat", at: url)

        let refused = open(url, label: "full", failing: true)
        #expect(refused.result == .inMemoryFallback(reason: "No space left"))
        #expect(StoreRecovery.putAside(beside: url, label: "full").isEmpty)

        let next = open(url, label: "full")
        #expect(next.result == .opened)
        #expect(try titles(next.container) == ["Păstrat"])
    }

    @Test func aNewLibraryBesideOneThatWasPutAsideIsSaid() throws {
        let folder = try temporaryFolder("beside")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "library.store")
        try Data(repeating: 7, count: 64_000).write(to: url)
        guard case .startedFreshAfterQuarantine(let aside, _) = open(url, label: "beside").result else {
            Issue.record("the damaged library was opened")
            return
        }
        // Whoever cleans up the new, empty one: the old one is still to be named.
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasPrefix("library.store") {
            try FileManager.default.removeItem(at: folder.appending(path: name))
        }
        #expect(open(url, label: "beside").result.recoveredFolder?.lastPathComponent == aside.lastPathComponent)
        #expect(open(url, label: "beside").result == .opened)
    }

    @Test func aLibraryPutAsideComesBackAtTheNextStart() throws {
        let folder = try temporaryFolder("return")
        let label = "return\(UUID().uuidString.prefix(6))"
        defer { try? FileManager.default.removeItem(at: folder); StoreRecovery.cancelReturn(label: label) }
        let url = folder.appending(path: "library.store")
        try leave("Prima", at: url)

        // Put aside the way the ladder does it.
        let aside = folder.appending(path: "Recovered-\(label)-store-20260101T000000")
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasPrefix("library.store") {
            try FileManager.default.moveItem(at: folder.appending(path: name), to: aside.appending(path: name))
        }
        try leave("A doua", at: url)
        #expect(StoreRecovery.putAside(beside: url, label: label).map(\.lastPathComponent) == [aside.lastPathComponent])

        StoreRecovery.requestReturn(of: aside, label: label)
        let back = open(url, label: label)
        #expect(try titles(back.container) == ["Prima"])
        #expect(StoreRecovery.requestedReturn(label: label) == nil)
        // The one in use until now has changed places with it.
        let other = try #require(StoreRecovery.putAside(beside: url, label: label).first)
        #expect(other.lastPathComponent != aside.lastPathComponent)
        StoreRecovery.requestReturn(of: other, label: label)
        #expect(try titles(open(url, label: label).container) == ["A doua"])
    }
}

// MARK: - Songs being edited, songbooks, sessions

@MainActor
@Suite("Library upkeep", .serialized)
struct LibraryUpkeepTests {

    @Test func songbooksWithoutSongsGo() async throws {
        let folder = try temporaryFolder("books")
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try library(in: folder)
        let main = container.mainContext
        let used = Songbook(name: "Folosită"), song = Song(title: "Unu")
        main.insert(used); main.insert(song); main.insert(Songbook(name: "Goală"))
        song.songbook = used
        try main.save()
        await LibraryMaintenanceActor(modelContainer: container).tidyUp()
        #expect(try ModelContext(container).fetch(FetchDescriptor<Songbook>()).map(\.name) == ["Folosită"])
    }

    @Test func anImportLeavesASongThatIsBeingEdited() async throws {
        let folder = try temporaryFolder("edited")
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try library(in: folder)
        let main = container.mainContext
        main.insert(SongCollection(name: "Cor", sourceFormat: "mixed"))
        try main.save()
        let store = try await StoredSongLibrary(container: container)
        let id = UUID()
        try store.write([.add(id: id, record("Mare ești", ["unu", "doi"]))], collection: "Cor")

        let file = folder.appending(path: "Mare ești.txt")
        try "unu\n\ndoi\n\nun alt vers\n".write(to: file, atomically: true, encoding: .utf8)
        SongEditing.begin(id, in: main)
        let run = SongImport(collection: "Cor", policy: .replace, library: store)
        let first = await run.run([.init(url: file)], isCancelled: { false }, progress: nil)
        SongEditing.end(id, in: main)
        #expect(first.replacedTitles.isEmpty && first.skipped.count == 1)
        #expect(SongEditing.open.isEmpty)
        let second = await run.run([.init(url: file)], isCancelled: { false }, progress: nil)
        #expect(second.replacedTitles == ["Mare ești"])
    }

    /// By its longest word alone, and among the first 500 rows only, the song
    /// was not found.
    @Test func aSessionFindsItsSongAmongManyWithTheSameWord() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        for number in 0..<600 { context.insert(Song(title: "Domnul \(number)")) }
        let wanted = Song(title: "Domnul meu, Isus")
        context.insert(wanted)
        try context.save()
        let session = SessionService.createSession(name: "S", context: context)
        let item = SessionService.append(.song(wanted, version: nil), to: session, context: context)
        var payload = SessionService.payload(for: item)
        payload.songID = ""
        payload.songTitle = "DOMNUL MEU ISUS"
        payload.songKey = HistoryStore.songKey(ccli: "", title: payload.songTitle, source: "other")
        item.payloadJSON = payload.encodedJSON()
        guard case .song(let found, _) = SessionService.resolve(item, context: context) else {
            Issue.record("the song was not found")
            return
        }
        #expect(found.id == wanted.id)
    }

    /// One size and the same first 64 KB, another last byte.
    @Test func filesThatDifferAfterTheirFirst64KilobytesAreTwo() throws {
        let folder = try temporaryFolder("bytes")
        defer { try? FileManager.default.removeItem(at: folder) }
        let one = Data(repeating: 1, count: 70_000) + [1], other = Data(repeating: 1, count: 70_000) + [2]
        let files = try [("a", one), ("b", other), ("c", one), ("d", Data([1]))].map { name, data in
            let url = folder.appending(path: name)
            try data.write(to: url)
            return url
        }
        #expect(DuplicateResolver.identicalFiles(files) == [2: 0])
    }

    /// Two folders with a file of the same name, one of them damaged: each row
    /// says what became of ITS file.
    @Test func theResultOfAFileIsItsOwn() async throws {
        let folder = try temporaryFolder("rows")
        defer { try? FileManager.default.removeItem(at: folder) }
        let container = try library(in: folder)
        var files: [PendingImportFile] = []
        for (name, text) in [("Cor", "Un vers\n\nal doilea\n"), ("Tineret", "")] {
            let sub = folder.appending(path: name)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            let url = sub.appending(path: "001.txt")
            try text.write(to: url, atomically: true, encoding: .utf8)
            files.append(PendingImportFile(url: url, category: .song(.plainText), id: UUID(), fromFolder: true))
        }
        var statuses: [UUID: ImportFileStatus] = [:]
        let coordinator = ImportCoordinator(modelContext: container.mainContext, background: BackgroundImportActor(modelContainer: container))
        let summary = await coordinator.run(files, songCollectionName: "Test") { statuses[$0] = $1 }
        #expect(statuses[files[0].id] == .success("001.txt"))
        guard case .failed = statuses[files[1].id] else {
            Issue.record("the empty file reads \(String(describing: statuses[files[1].id]))")
            return
        }
        #expect((summary.imported, summary.failed, summary.notReached) == (1, 1, 0))
    }
}
