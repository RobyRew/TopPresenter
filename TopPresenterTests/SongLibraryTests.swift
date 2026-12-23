//
//  SongLibraryTests.swift
//  TopPresenterTests
//
//  Importing songs into a library on disk: written with Core Data, compared
//  through the song catalogue. A store in memory goes another way.
//

import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@MainActor private final class DiskLibrary {
    let folder: URL
    let container: ModelContainer

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "songs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                       configurations: ModelConfiguration(url: folder.appending(path: "library.store")))
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// Sections as "v1: line / line"; a line may hold chords: "[G]Primul [D]rând".
    func file(_ title: String, _ sections: [(String, [String])], order: [String]? = nil, more: [String: Any] = [:]) throws -> URL {
        var version: [String: Any] = ["name": "Original", "language": "ro", "sections": sections.enumerated().map { index, section in
            ["id": section.0, "type": section.0.hasPrefix("c") ? "chorus" : "verse", "label": section.0, "order": index,
             "lines": section.1.map(Self.line)] as [String: Any]
        }]
        if let order { version["arrangement"] = order }
        let song = ["title": title, "language": "ro", "versions": [version]].merging(more) { $1 }
        let url = folder.appending(path: "\(UUID().uuidString).tpsong")
        try JSONSerialization.data(withJSONObject: ["format": "TopPresenter Song", "schemaVersion": "1.0.0", "song": song]).write(to: url)
        return url
    }

    private static func line(_ text: String) -> [String: Any] {
        var words = "", chords: [[String: Any]] = []
        for part in text.split(separator: "[", omittingEmptySubsequences: false) {
            let halves = part.split(separator: "]", maxSplits: 1, omittingEmptySubsequences: false)
            if halves.count == 2 { chords.append(["sym": String(halves[0]), "pos": words.count]); words += halves[1] } else { words += part }
        }
        return chords.isEmpty ? ["text": words] : ["text": words, "chords": chords]
    }

    @discardableResult
    func add(_ files: URL..., to collection: String = "Test", policy: SongDuplicateResolution = .addAsVersion) async -> ImportService.SongBatchResult {
        await ImportService.importSongItems(urls: files, collectionName: collection, modelContext: ModelContext(container),
                                            duplicateResolution: policy)
    }

    /// Read by a context that has seen nothing, as the next launch does.
    func songs() throws -> [Song] {
        try ModelContext(container).fetch(FetchDescriptor<Song>(sortBy: [SortDescriptor(\.title)]))
    }
    func count<T: PersistentModel>(_: T.Type) throws -> Int { try ModelContext(container).fetchCount(FetchDescriptor<T>()) }
}

private let verse = ("v1", ["Primul rând al cântecului de probă", "merge pe câmpul verde", "până la marginea satului"])
private let chorus = ("c", ["Refrenul se cântă tare", "și se cântă de două ori"])
private let second = ("v2", ["Al doilea rând pornește iar", "pe drumul dintre dealuri"])

@Suite("Song import — a library on disk", .serialized)
@MainActor struct SongLibraryTests {

    @Test func whatAFileSaysIsInTheLibrary() async throws {
        let library = try DiskLibrary()
        let result = await library.add(try library.file("Cântec", [verse, chorus, second], order: ["v1", "c", "v2", "c"],
            more: ["author": "Ana Probă", "themes": ["Laudă"], "songbook": ["name": "Carte", "number": "12"], "ccliNumber": "CCLI 123456"]))
        #expect(result.importedTitles == ["Cântec"])
        let song = try #require(try library.songs().first)
        #expect(song.author == "Ana Probă")
        #expect(song.ccliNumber == "123456")
        #expect(song.themes == ["Laudă"])
        #expect(song.songbook?.name == "Carte")
        #expect(song.collection?.name == "Test")
        #expect(song.activeVersion?.arrangement == ["v1", "c", "v2", "c"])
        #expect(song.activeVersion?.sortedSections.map { $0.lines.map(\.text) } == [verse.1, chorus.1, second.1])
        #expect(song.verses.count == 3, "the flattened copy the list and the output read")
    }

    @Test func theSameFilesAgainAddNothing() async throws {
        let library = try DiskLibrary()
        let files = [try library.file("Unu", [verse, chorus]), try library.file("Doi", [second])]
        await library.add(files[0], files[1])
        let again = await library.add(files[0], files[1])
        #expect(again.importedTitles.isEmpty && again.mergedTitles.isEmpty)
        #expect(again.skipped.count == 2)
        #expect(try library.count(Song.self) == 2)
        #expect(try library.count(SongVersion.self) == 2)
    }

    /// One digest for a whole song equalled neither of its files, so each
    /// import of the same two folders added both arrangements again.
    @Test func aSongWithTwoArrangementsTakesNeitherOfThemASecondTime() async throws {
        let library = try DiskLibrary()
        let short = try library.file("Cântec", [verse, chorus]), long = try library.file("Cântec", [verse, chorus, second])
        await library.add(short, long)
        #expect(try library.songs().first?.versions.count == 2)
        for _ in 0..<2 { await library.add(short, long) }
        #expect(try library.count(Song.self) == 1)
        #expect(try library.count(SongVersion.self) == 2)
    }

    @Test func chordsArePutOnTheSongThatHasNone() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        let before = try #require(try library.songs().first).id
        let result = await library.add(try library.file("Cântec", [("v1", ["[G]Primul rând al [D]cântecului de probă"] + verse.1.dropFirst()), chorus]))
        #expect(result.mergedTitles == ["Cântec"])
        let song = try #require(try library.songs().first)
        #expect(try library.count(Song.self) == 1)
        #expect(song.id == before)
        #expect(song.versions.count == 1)
        #expect(song.activeVersion?.sortedSections.first?.lines.first?.chords.map(\.sym) == ["G", "D"])
    }

    @Test func aReplacedSongKeepsItsIdAndLeavesNothingBehind() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        let before = try #require(try library.songs().first).id
        await library.add(try library.file("Cântec", [verse, chorus, second], more: ["author": "Ana Probă"]), policy: .replace)
        let songs = try library.songs()
        #expect(songs.map(\.id) == [before], "a schedule item finds its song by id")
        #expect(songs.first?.author == "Ana Probă")
        #expect(songs.first?.activeVersion?.sortedSections.count == 3)
        #expect(try library.count(SongVersion.self) == 1)
        #expect(try library.count(SongSection.self) == 3)
        #expect(try library.count(SongVerse.self) == 3)
    }

    @Test func aTitleSharedByTwoSongsIsNotOneSong() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        await library.add(try library.file("Cântec", [("v1", ["Alt text cu totul", "despre altceva"])]), policy: .replace)
        #expect(try library.count(Song.self) == 2)
    }

    @Test func skipLeavesTheLibraryAsItIsAndKeepBothAddsACopy() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        let other = try library.file("Cântec", [verse, chorus, second])
        #expect(await library.add(other, policy: .skip).skipped.count == 1)
        #expect(try library.count(SongVersion.self) == 1)
        await library.add(other, policy: .keepBoth)
        #expect(try library.count(Song.self) == 2)
    }

    @Test func aFileThatCannotBeReadIsNamedAndTheOthersArrive() async throws {
        let library = try DiskLibrary()
        let bad = library.folder.appending(path: "stricat.tpsong")
        try Data("{ nu e".utf8).write(to: bad)
        let result = await library.add(bad, try library.file("Bun", [verse]))
        #expect(result.importedTitles == ["Bun"])
        #expect(result.failures.map(\.file) == ["stricat.tpsong"])
    }

    // MARK: The catalogue

    @Test func theCatalogueSaysWhatWalkingTheLibrarySays() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Țară", [verse, chorus], more: ["author": "Ana Probă"]), try library.file("Câmp", [second]))
        let catalog = try #require(SongCatalog(container: library.container))
        let first = try #require(try await catalog.sync()).state
        let walked = await SearchIndexBuilder(modelContainer: library.container).songEntriesByWalking()
        func byID(_ entries: [SongIndexEntry]) -> [SongIndexEntry] { entries.sorted { $0.id.uuidString < $1.id.uuidString } }
        #expect(byID(first.entries).map(\.title) == byID(walked).map(\.title))
        #expect(byID(first.entries).map(\.author) == byID(walked).map(\.author))
        #expect(byID(first.entries).map(\.firstLine) == byID(walked).map(\.firstLine))
        #expect(byID(first.entries).map(\.versionCount) == byID(walked).map(\.versionCount))
        #expect(byID(first.entries).map(\.collectionID) == byID(walked).map(\.collectionID))
        #expect(first.tokens.candidates(for: "margin").count == 1, "the start of a word in the lyrics")
        #expect(first.tokens.candidates(for: "nimic").isEmpty)
    }

    @Test func theCatalogueReadsOnlyWhatChanged() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Unu", [verse]), try library.file("Doi", [second]))
        let catalog = try #require(SongCatalog(container: library.container))
        _ = try await catalog.sync()
        #expect(try await catalog.sync() == nil, "nothing has changed")

        let context = ModelContext(library.container)
        let songs = try context.fetch(FetchDescriptor<Song>(sortBy: [SortDescriptor(\.title)]))
        songs[0].title = "Zece"
        try context.save()
        let edited = try #require(try await catalog.sync())
        #expect(Set(edited.state.entries.map(\.title)) == ["Unu", "Zece"])
        let byTitle = try #require(edited.state.orders[.title])
        #expect(byTitle.map { edited.state.entries[Int($0)].title } == ["Unu", "Zece"])

        context.delete(songs[1])
        try context.save()
        #expect(try await catalog.sync()?.state.entries.map(\.title) == ["Zece"])
    }

    @Test func aCatalogueThatIsNotOneIsMadeAgain() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Unu", [verse]))
        let store = try #require(library.container.configurations.first?.url)
        let file = SongCatalog.fileURL(forStoreAt: store)
        SongCatalog.deleteFile(at: file)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a database, and long enough to be looked at as one".utf8).write(to: file)
        let catalog = try #require(SongCatalog(container: library.container))
        #expect(try await catalog.sync()?.state.entries.map(\.title) == ["Unu"])
    }
}

// MARK: - Headings

@Suite("Song headings — a label or a lyric")
struct SongHeadingTests {
    @Test(arguments: [
        ("[Chorus 2]", SongSectionKind.chorus, 2, 1, ""), ("Refren x2", .chorus, nil, 2, ""), ("Refren 2x", .chorus, nil, 2, ""),
        ("Strofa 3.", .verse, 3, 1, ""), ("R: Text aici", .chorus, nil, 1, "Text aici"), ("Pre-Chorus", .prechorus, nil, 1, ""),
        ("Refren (bis):", .chorus, nil, 2, ""), ("Припев:", .chorus, nil, 1, ""), ("V1a", .verse, 1, 1, ""), ("Coda", .ending, nil, 1, ""),
    ] as [(String, SongSectionKind, Int?, Int, String)])
    func isALabel(line: String, kind: SongSectionKind, number: Int?, repeats: Int, rest: String) throws {
        let heading = try #require(SongHeading(line))
        #expect(heading.kind == kind)
        #expect(heading.number == number)
        #expect(heading.repeats == repeats)
        #expect(heading.rest == rest)
    }

    @Test(arguments: ["Preamărit să fie Domnul", "Corul îngerilor cântă", "E", "C. S. Lewis", "10.000 de motive", "Versul acesta nu e etichetă",
                      "Refren" + String(repeating: " ", count: 200) + "x", "", "   ", "1945 a fost un an"])
    func isALyric(line: String) { #expect(SongHeading(line) == nil) }

    @Test func aNumberAloneNamesAVerseOnlyByItsNumber() throws {
        let heading = try #require(SongHeading("2. Al doilea"))
        #expect(heading.kind == nil && heading.number == 2 && heading.rest == "Al doilea")
    }
}

// MARK: - PowerPoint 97–2003

@Suite("PowerPoint 97–2003 — what the presentation shows")
struct BinaryPowerPointTests {
    /// Little-endian records, as [MS-PPT] lays them out.
    private struct Deck {
        var stream: [UInt8] = []
        private var objects: [(id: UInt32, offset: Int)] = []

        static func bytes(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
        static func record(_ kind: Int, instance: Int = 0, _ body: [UInt8]) -> [UInt8] { bytes(instance << 4, 2) + bytes(kind, 2) + bytes(body.count, 4) + body }
        static func container(_ kind: Int, instance: Int = 0, _ parts: [[UInt8]]) -> [UInt8] {
            let body = parts.flatMap(\.self)
            return bytes(instance << 4 | 0xF, 2) + bytes(kind, 2) + bytes(body.count, 4) + body
        }
        static func text(_ text: String) -> [UInt8] { record(0x0FA0, text.utf16.flatMap { bytes(Int($0), 2) }) }

        /// Boxes as (distance from the top, text), drawn in this order.
        static func slide(_ boxes: [(Int, String)], footer: String? = nil) -> [UInt8] {
            func shape(_ top: Int, _ words: String, placeholder: Int? = nil) -> [UInt8] {
                var parts = [record(0xF010, bytes(top, 2) + bytes(0, 2) + bytes(100, 2) + bytes(top + 50, 2))]
                if let placeholder { parts.append(container(0xF011, [record(0x0BC3, bytes(0, 4) + [UInt8(placeholder), 0, 0, 0])])) }
                parts.append(container(0xF00D, [record(0x0F9F, bytes(4, 4)), text(words)]))
                return container(0xF004, parts)
            }
            let shapes = boxes.map { shape($0.0, $0.1) } + (footer.map { [shape(900, $0, placeholder: 9)] } ?? [])
            return container(0x03EE, [container(0x040C, [container(0xF002, [container(0xF003, shapes)])])])
        }

        mutating func add(_ id: UInt32, _ record: [UInt8]) { objects.append((id, stream.count)); stream += record }

        /// A save: the table of the objects written since the last one, and the edit.
        mutating func save(after previous: Int) -> Int {
            let table = stream.count
            stream += Self.record(0x1772, objects.flatMap { Self.bytes(Int($0.id) | 1 << 20, 4) + Self.bytes($0.offset, 4) })
            objects = []
            let edit = stream.count
            stream += Self.record(0x0FF5, Self.bytes(0, 8) + Self.bytes(previous, 4) + Self.bytes(table, 4) + Self.bytes(1, 4) + Self.bytes(0, 8))
            return edit
        }

        static func document(_ slides: [Int]) -> [UInt8] {
            container(0x03E8, [container(0x0FF0, instance: 1, [record(0x03F3, bytes(90, 4) + bytes(0, 16))]),
                               container(0x0FF0, slides.map { record(0x03F3, bytes($0, 4) + bytes(0, 16)) })])
        }
    }

    /// An OLE file with these streams, each a chain of 512-byte sectors in
    /// reverse order: a reader that ignores the chain gets them wrong.
    private func compound(_ streams: [(String, [UInt8])]) -> Data {
        let bytes = Deck.bytes
        let free = 0xFFFF_FFFF, end = 0xFFFF_FFFE
        var sectors: [[UInt8]] = [[], []], table = [0xFFFF_FFFD, end]        // the table, the directory
        var directory = [("Root Entry", 5, end, 0)]
        for (name, content) in streams {
            let padded = content + [UInt8](repeating: 0, count: max(0, 4096 - content.count))
            let parts = stride(from: 0, to: padded.count, by: 512).map { Array(padded[$0..<min($0 + 512, padded.count)]) }
            let first = sectors.count
            for (index, part) in parts.reversed().enumerated() {
                sectors.append(part + [UInt8](repeating: 0, count: 512 - part.count))
                table.append(index == 0 ? end : first + index - 1)
            }
            directory.append((name, 2, sectors.count - 1, padded.count))
        }
        sectors[0] = (0..<128).flatMap { bytes($0 < table.count ? table[$0] : free, 4) }
        sectors[1] = directory.flatMap { name, kind, start, size -> [UInt8] in
            var entry: [UInt8] = name.utf16.flatMap { bytes(Int($0), 2) }
            let length = bytes(entry.count + 2, 2)
            entry += [UInt8](repeating: 0, count: 64 - entry.count)
            entry += length
            entry += [UInt8(kind), 1]
            entry += [UInt8](repeating: 0xFF, count: 12)
            entry += [UInt8](repeating: 0, count: 36)
            entry += bytes(start, 4)
            entry += bytes(size, 8)
            return entry
        }
        sectors[1] += [UInt8](repeating: 0, count: 512 - sectors[1].count)
        var header: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] + [UInt8](repeating: 0, count: 16)
        header += bytes(0x3E, 2) + bytes(3, 2) + bytes(0xFFFE, 2) + bytes(9, 2) + bytes(6, 2) + [UInt8](repeating: 0, count: 10)
        header += bytes(1, 4) + bytes(1, 4) + bytes(0, 4) + bytes(4096, 4) + bytes(end, 4) + bytes(0, 4) + bytes(end, 4) + bytes(0, 4)
        header += bytes(0, 4) + (1..<109).flatMap { _ in bytes(free, 4) }
        return Data(header + sectors.flatMap(\.self))
    }

    private func file(_ deck: Deck, edit: Int) -> Data {
        compound([("Current User", Deck.record(0x0FF6, Deck.bytes(20, 4) + Deck.bytes(0xE391_C05F, 4) + Deck.bytes(edit, 4) + Deck.bytes(0, 12))),
                  ("PowerPoint Document", deck.stream)])
    }

    @Test func onlyWhatIsShownIsRead() throws {
        var deck = Deck()
        deck.add(1, Deck.document([10, 11]))
        deck.add(90, Deck.slide([(10, "Click to edit Master title style")]))
        deck.add(10, Deck.slide([(10, "1. O versiune veche")]))
        deck.add(11, Deck.slide([(10, "Un diapozitiv șters")]))
        let first = deck.save(after: 0)
        deck.add(12, Deck.slide([(400, "Refrenul de jos\u{0B}pe două rânduri"), (100, "Boxa de sus\ral doilea rând")], footer: "biserica.example"))
        deck.add(10, Deck.slide([(10, "1. Versiunea nouă\rși rândul ei")]))
        deck.add(1, Deck.document([12, 10]))
        let last = deck.save(after: first)

        let slides = try BinaryPowerPoint.slides(in: file(deck, edit: last))
        #expect(slides.map { $0.map(\.lines) } == [
            [["Boxa de sus", "al doilea rând"], ["Refrenul de jos", "pe două rânduri"]],
            [["1. Versiunea nouă", "și rândul ei"]],
        ])
    }

    @Test func aFileWithoutItsCurrentUserIsReadFromTheLastEdit() throws {
        var deck = Deck()
        deck.add(1, Deck.document([10]))
        deck.add(10, Deck.slide([(10, "Un rând")]))
        _ = deck.save(after: 0)
        #expect(try BinaryPowerPoint.slides(in: compound([("PowerPoint Document", deck.stream)])).map { $0.map(\.lines) } == [[["Un rând"]]])
    }

    @Test func aPasswordIsSaid() {
        let user = Deck.record(0x0FF6, Deck.bytes(20, 4) + Deck.bytes(0xF3D1_C4DF, 4) + Deck.bytes(0, 16))
        #expect(throws: BinaryPowerPoint.ReadError.encrypted) {
            try BinaryPowerPoint.slides(in: compound([("Current User", user), ("PowerPoint Document", [1, 2, 3])]))
        }
    }

    @Test func whatIsNotAPresentationIsRefused() {
        #expect(throws: CompoundFile.ReadError.notACompoundFile) { try BinaryPowerPoint.slides(in: Data("un text".utf8)) }
        #expect(throws: BinaryPowerPoint.ReadError.noDocumentStream) { try BinaryPowerPoint.slides(in: compound([("WordDocument", [1, 2, 3])])) }
        #expect(throws: BinaryPowerPoint.ReadError.encrypted) { try BinaryPowerPoint.slides(in: compound([("EncryptedPackage", [1, 2, 3])])) }
    }

    /// The same numbers in every run, so what fails once fails again.
    private struct Steady: RandomNumberGenerator {
        var state: UInt64 = 2_026
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// Damaged files come from old disks. Any answer will do but a crash.
    @Test func aDamagedFileDoesNotStopTheApp() throws {
        var deck = Deck()
        deck.add(1, Deck.document([10]))
        deck.add(10, Deck.slide([(10, "Un rând"), (20, "Alt rând")]))
        let edit = deck.save(after: 0)
        let whole = [UInt8](file(deck, edit: edit))
        var random = Steady()
        for _ in 0..<400 {
            var bytes = whole
            for _ in 0..<6 { bytes[Int.random(in: 8..<bytes.count, using: &random)] = UInt8.random(in: 0...255, using: &random) }
            _ = try? BinaryPowerPoint.slides(in: Data(bytes))
            _ = try? BinaryPowerPoint.slides(in: Data(whole.prefix(Int.random(in: 0..<whole.count, using: &random))))
        }
    }
}
