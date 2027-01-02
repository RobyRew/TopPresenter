//
//  SongLibraryTests.swift
//  TopPresenterTests
//
//  Importing songs into a library on disk: written with Core Data, compared
//  through the song catalogue. A store in memory goes another way.
//

import AppKit
import Foundation
import os
import SwiftData
import Testing
@testable import TopPresenter

@MainActor private final class DiskLibrary {
    let folder: URL
    let container: ModelContainer

    init() throws {
        folder = try libraryFolder("songs")
        container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                       configurations: ModelConfiguration(url: folder.appending(path: "library.store")))
    }

    /// Sections as "v1: line / line"; a line may hold chords: "[G]Primul [D]rând".
    func file(_ title: String, _ sections: [(String, [String])], order: [String]? = nil, more: [String: Any] = [:], named name: String = UUID().uuidString) throws -> URL {
        var version: [String: Any] = ["name": "Original", "language": "ro", "sections": sections.enumerated().map { index, section in
            ["id": section.0, "type": section.0.hasPrefix("c") ? "chorus" : "verse", "label": section.0, "order": index,
             "lines": section.1.map(Self.line)] as [String: Any]
        }]
        if let order { version["arrangement"] = order }
        let song = ["title": title, "language": "ro", "versions": [version]].merging(more) { $1 }
        let url = folder.appending(path: "\(name).tpsong")
        try JSONSerialization.data(withJSONObject: ["format": "TopPresenter Song", "schemaVersion": "1.0.0", "song": song]).write(to: url)
        return url
    }

    static func line(_ text: String) -> [String: Any] {
        var words = "", chords: [[String: Any]] = []
        for part in text.split(separator: "[", omittingEmptySubsequences: false) {
            let halves = part.split(separator: "]", maxSplits: 1, omittingEmptySubsequences: false)
            if halves.count == 2 { chords.append(["sym": String(halves[0]), "pos": words.count]); words += halves[1] } else { words += part }
        }
        return chords.isEmpty ? ["text": words] : ["text": words, "chords": chords]
    }

    @discardableResult
    func add(_ files: URL..., to collection: String = "Test", policy: SongDuplicateResolution = .addAsVersion) async -> ImportService.SongBatchResult {
        await add(files, to: collection, policy: policy)
    }

    @discardableResult
    func add(_ files: [URL], to collection: String = "Test", policy: SongDuplicateResolution = .addAsVersion) async -> ImportService.SongBatchResult {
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

    /// The words without chords were found first every time, and the chords
    /// were added again with every import.
    @Test func chordsOverOtherStanzasAreAddedOnce() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [("v1", verse.1 + chorus.1)]))
        let chords = try library.file("Cântec", [("v1", ["[G]" + verse.1[0]] + verse.1.dropFirst()), chorus])
        #expect(await library.add(chords).mergedTitles == ["Cântec"])
        for _ in 0..<2 { #expect(await library.add(chords).skipped.count == 1) }
        #expect(try library.count(SongVersion.self) == 2)
    }

    /// In a hymn book the title is the first line, a third of a short song.
    @Test func twoShortSongsThatBeginAlikeStayTwo() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Domnul e bun", [("v1", ["Domnul e bun", "El ne iubește mereu", "Slavă numelui Său"])]))
        await library.add(try library.file("Domnul e bun", [("v1", ["Domnul e bun", "Cântați cu bucurie", "Veniți înaintea Lui"])]))
        #expect(try library.count(Song.self) == 2)
        // Two of three lines are the same: another text of one song.
        await library.add(try library.file("Domnul e bun", [("v1", ["Domnul e bun", "El ne iubește mereu", "Aleluia, amin"])]))
        #expect(try library.count(Song.self) == 2)
        #expect(try library.count(SongVersion.self) == 3)
    }

    /// Replacing the song would have taken its other arrangement away, so the
    /// corrected file was skipped.
    @Test func aCorrectedFileChangesItsOwnArrangementOnly() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]), try library.file("Cântec", [verse, chorus, second]))
        let before = try #require(try library.songs().first)
        let ids = before.sortedVersions.map(\.id)
        let result = await library.add(try library.file("Cântec", [("v1", ["[A]" + verse.1[0]] + verse.1.dropFirst()), chorus],
                                                       more: ["author": "Ana Probă"]), policy: .replace)
        #expect(result.importedTitles == ["Cântec"] || result.mergedTitles.isEmpty)
        let song = try #require(try library.songs().first)
        #expect(song.id == before.id)
        #expect(song.sortedVersions.map(\.id) == ids)
        #expect(song.author == "Ana Probă")
        #expect(song.sortedVersions.first?.sortedSections.first?.lines.first?.chords.map(\.sym) == ["A"])
        #expect(song.sortedVersions.last?.sortedSections.count == 3)
        #expect(song.searchText.contains("al doilea rând"), "the other arrangement is still found by its words")
    }

    /// The file has one of the two, with a line corrected: written over the
    /// whole song, it took the other one away.
    @Test func aCorrectedLineLeavesTheOtherArrangement() async throws {
        let library = try DiskLibrary()
        let english = ("v1", ["First line of a song made up", "goes over the green field", "to the edge of the village"])
        let both = [[verse, chorus], [english]].map { sections in
            ["name": "", "language": "ro", "sections": sections.enumerated().map { index, section in
                ["id": section.0, "type": "verse", "label": section.0, "order": index, "lines": section.1.map { ["text": $0] }] as [String: Any]
            }] as [String: Any]
        }
        await library.add(try library.file("Cântec", [], more: ["versions": both]))
        let ids = try #require(try library.songs().first).sortedVersions.map(\.id)
        #expect(ids.count == 2)
        let corrected = ("v1", ["Primul rând corectat al cântecului"] + verse.1.dropFirst())
        await library.add(try library.file("Cântec", [corrected, chorus]), policy: .replace)
        let song = try #require(try library.songs().first)
        #expect(song.sortedVersions.map(\.id) == ids)
        #expect(song.sortedVersions[0].sortedSections[0].lines[0].text == corrected.1[0])
        #expect(song.sortedVersions[1].sortedSections[0].lines[0].text == english.1[0])
        #expect(song.sortedVerses.map(\.text).first?.hasPrefix(corrected.1[0]) == true)
    }

    /// The bar stood at its end while the songs that replace others were written.
    @Test func aSongThatIsPutOffIsHalfDone() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        let corrected = ("v1", ["Primul rând corectat al cântecului"] + verse.1.dropFirst()), told = OSAllocatedUnfairLock(initialState: [Double]())
        _ = await SongImport(collection: "Test", policy: .replace, library: try await StoredSongLibrary(container: library.container))
            .run([.init(url: try library.file("Cântec", [corrected, chorus]))], isCancelled: { false }) { done, _ in told.withLock { $0.append(done) } }
        #expect(told.withLock(\.self) == [0, 0.5, 1])
    }

    /// Two arrangements with the same words, in G and in D: each has its own
    /// place, the third one of the library is neither.
    @Test func eachArrangementIsGivenOnce() {
        // Lines that say something: one word in common is no evidence.
        func version(_ words: String, chords: Int) -> KnownSong.Version {
            .init(sections: [words.split(separator: "\n").map { "\($0) rând de cântec" }.joined(separator: "\n")], chords: chords)
        }
        let words = "unu\ndoi\ntrei", corrected = "unu\ndoi\npatru"
        let song = KnownSong(id: UUID(), title: "", ccli: "", collection: "",
                             versions: [version(words, chords: 0), version(words, chords: 4), version("alt\ntext", chords: 0)])
        // One with chords goes over the one with chords, and a second one, or
        // a bare one over that, is another arrangement.
        #expect(song.places(of: [version(words, chords: 4), version(words, chords: 5)]) == [1, nil])
        // The corrected one is not the one with chords, which would lose them.
        #expect(song.places(of: [version(corrected, chords: 0), version(words, chords: 0)]) == [nil, 0])
        #expect(song.places(of: [version("cu totul\naltceva", chords: 0)]) == [nil])
        #expect(song.places(of: Array(repeating: version(words, chords: 0), count: 3)) == [0, nil, nil])

        // All of the short one is in the long one, corrected or not.
        let long = "unu\ndoi\ntrei\npatru\ncinci\nșase"
        let both = KnownSong(id: UUID(), title: "", ccli: "", collection: "", versions: [version(words, chords: 0), version(long, chords: 0)])
        let longer = version(long.replacingOccurrences(of: "șase", with: "șapte"), chords: 0)
        #expect(both.places(of: [longer]) == [1])
        #expect(both.places(of: [longer, version(corrected, chords: 0)]) == [1, 0])
        // Two with the short words: the second one is not the long one.
        #expect(both.places(of: [version(words, chords: 3), version(words, chords: 5)]) == [0, nil])
        #expect(both.places(of: [version(corrected, chords: 3), version(corrected, chords: 5)]) == [0, nil])
        #expect(song.places(of: [version(corrected, chords: 3), version(corrected, chords: 0)]) == [1, 0])
        let bare = KnownSong(id: UUID(), title: "", ccli: "", collection: "", versions: [version(words, chords: 0), version(words, chords: 0)])
        #expect(bare.places(of: [version(corrected, chords: 3), version(corrected, chords: 5)]) == [0, 1])

        // The same lines in another order: the one sung in that order.
        func sung(_ parts: String...) -> KnownSong.Version { .init(sections: parts, chords: 0) }
        let orders = KnownSong(id: UUID(), title: "", ccli: "", collection: "",
                               versions: [sung("a1\na2", "r1\nr2", "b1\nb2"), sung("a1\na2", "b1\nb2", "r1\nr2")])
        #expect(orders.places(of: [sung("a1\nA0", "b1\nb2", "r1\nr2")]) == [1])
        #expect(orders.places(of: [sung("a1\na2", "r1\nr2", "b1\nb0")]) == [0])

        // From file to file: the first one was written over the short one.
        var after = both
        after.versions[0] = version(corrected, chords: 0)
        let written = [0: version(words, chords: 0)]
        #expect(after.places(of: [longer], written: written) == [1])
        #expect(after.places(of: [version(corrected, chords: 0)], written: written) == [nil])
        #expect(after.places(of: [version(words, chords: 0)], written: written) == [nil])
    }

    /// Two sites have the same words. The file of one was written over the
    /// arrangement of the other, which had the name "Versiunea 1" as the file,
    /// and the one it corrects stayed.
    @Test(arguments: ["https://www.a.ro/cantece/1003/to-you", "http://a.ro/cantece/1003/song/"]) func aFileReplacesTheArrangementOfItsPage(address: String) async throws {
        let library = try DiskLibrary()
        func version(_ name: String, _ source: String, _ first: String? = nil, times: Int = 1) -> [String: Any] {
            ["name": name, "language": "ro", "source": source, "sections": [
                ["id": "v1", "type": "verse", "label": "v1", "order": 0, "repeat": times, "lines": ([first ?? verse.1[0]] + verse.1.dropFirst()).map { ["text": $0] }] as [String: Any],
            ]]
        }
        let both = [version("Original", "https://www.a.ro/cantece/1003/song", times: 2), version("Versiunea 1", "https://b.ro/cantari/Cantec")]
        await library.add(try library.file("Cântec", [], more: ["versions": both]))
        await library.add(try library.file("Cântec", [], more: ["versions": [version("Versiunea 1", address)]]), policy: .replace)
        func parts() throws -> [String] {
            try #require(try library.songs().first).sortedVersions.map { "\($0.source.contains("a.ro")) \($0.sortedSections[0].repeatCount) \($0.sortedSections[0].lines[0].text)" }
        }
        #expect(try parts() == ["true 1 \(verse.1[0])", "false 1 \(verse.1[0])"])
        // Corrected on its page: still that one.
        await library.add(try library.file("Cântec", [], more: ["versions": [version("", address, "Primul rând corectat al cântecului")]]), policy: .replace)
        #expect(try parts() == ["true 1 Primul rând corectat al cântecului", "false 1 \(verse.1[0])"] && library.count(Song.self) == 1)
    }

    @Test(arguments: [("https://www.A.ro/cantece/1003/Song/", "a.ro/cantece/1003"), ("http://a.ro/cantece/1003", "a.ro/cantece/1003"), ("https://b.ro/cantari/Un-cantec#sus", "b.ro/cantari/un-cantec"),
                      ("https://c.ro/2014/05/titlu", "c.ro/2014/05/titlu"), ("https://c.ro/2014/titlu", "c.ro/2014/titlu"), ("https://a.ro/cantece/2044/song", "a.ro/cantece/2044"), ("https://d.ro/?id=7", "d.ro?id=7"), ("https://d.ro/", ""), ("Cartea Roșie", ""), ("", "")])
    func aPageWithoutWhatChangesInItsAddress(_ address: String, _ page: String) {
        #expect(KnownSong.Version.page(of: address) == page)
    }

    /// One arrangement from a web page, in a folder with a file of another song:
    /// of one song alone somebody has looked at it.
    private func page(_ title: String, _ address: String, _ sections: [(String, [String])], of library: DiskLibrary, more: [String: Any] = [:], version: [String: Any] = [:]) throws -> [URL] {
        let one: [String: Any] = ["name": "", "language": "ro", "source": address, "sections": sections.enumerated().map { index, section in
            ["id": section.0, "type": section.0.hasPrefix("c") ? "chorus" : "verse", "label": section.0, "order": index, "lines": section.1.map(DiskLibrary.line)] as [String: Any]
        }]
        return [try library.file(title, [], more: ["versions": [one.merging(version) { $1 }]].merging(more) { $1 }),
                try library.file("Zilele trec", [("v1", ["Zilele trec una câte una", "și nu se mai întorc"])], named: "zile")]
    }

    private func first(_ library: DiskLibrary, _ title: String = "Cântec") throws -> Song { try #require(try library.songs().first { $0.title == title }) }

    /// A site the library has not this song of: the same words, the words with a
    /// mistake, and with other chords.
    @Test func aFileOfAnotherPageWritesOverNone() async throws {
        let library = try DiskLibrary()
        await library.add(try page("Cântec", "https://a.ro/cantece/7/song", [chorded("G", verse), chorus], of: library, more: ["author": "Ana Probă"]))
        func rows() throws -> [String] { try first(library).sortedVersions.map { "\($0.source) \($0.sortedSections[0].lines[0].chords.map(\.sym)) \($0.sortedSections[0].lines[0].text.count)" } }
        let own = "https://a.ro/cantece/7/song [\"G\"] \(verse.1[0].count)"
        #expect(try rows() == [own])
        #expect(await library.add(try page("Cântec", "https://b.ro/Cantec", [verse, chorus], of: library), policy: .replace).replacedTitles == ["Zilele trec"])
        #expect(try rows() == [own] && first(library).author == "Ana Probă")

        for _ in 0..<2 { await library.add(try page("Cântec", "https://b.ro/Cantec", [chorded("D", verse), chorus], of: library), policy: .replace) }
        #expect(try rows() == [own, "https://b.ro/Cantec [\"D\"] \(verse.1[0].count)"])
        for _ in 0..<2 { await library.add(try page("Cântec", "https://c.ro/Cantec", [("v1", ["Primul rând, altfel"] + verse.1.dropFirst()), chorus], of: library), policy: .replace) }
        #expect(try rows() == [own, "https://b.ro/Cantec [\"D\"] \(verse.1[0].count)", "https://c.ro/Cantec [] 19"])
        #expect(try library.count(Song.self) == 2)

        // Of one song that is open, "Replace" was said with both texts in sight.
        let alone = try DiskLibrary()
        await alone.add(try page("Cântec", "https://a.ro/cantece/7/song", [verse, chorus], of: alone)[0])
        await alone.add(try page("Cântec", "https://b.ro/Cantec", [verse, chorus, second], of: alone)[0], policy: .replace)
        #expect(try first(alone).sortedVersions.map(\.source) == ["https://b.ro/Cantec"])
    }

    /// The corrected text has no chords, no author and no name. It took all of
    /// them from the song, and the themes for the name of its folder.
    @Test func whatTheFileDoesNotSayStays() async throws {
        let library = try DiskLibrary(), address = "https://a.ro/cantece/7/song"
        let intro = ("i", ["[G] [D]"]), sung = ("v1", ["[G]Primul rând al [D]cântecului de probă", "merge [C]pe câmpul verde", "până la marginea satului"])
        await library.add(try page("Cântec", address, [intro, sung, ("c", ["Refrenul se [Em]cântă tare", "și se cântă de două ori"])], of: library,
                                   more: ["author": "Ana Probă", "key": "G", "themes": ["Laudă", "Dimineața"], "notes": "Încet"], version: ["name": "Pentru cor", "key": "G", "capo": 2]))
        let folder = library.folder.appending(path: "site"), again = ("v1", ["Primul rând al cântecului nostru de probă", "merge pe câmp verde", "până la marginea satului", "și mai departe"])
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in try page("Cântec", address, [again, chorus, second, chorus], of: library, version: ["key": "A"]) { try FileManager.default.moveItem(at: file, to: folder.appending(path: file.lastPathComponent)) }
        #expect(await library.add(folder, policy: .replace).replacedTitles.contains("Cântec"))

        let song = try first(library), row = try #require(song.activeVersion)
        #expect(song.versions.count == 1 && song.author == "Ana Probă" && song.notes == "Încet" && song.themes == ["Laudă", "Dimineața", "site"])
        #expect(song.key == "G" && row.key == "G" && row.capo == 2 && row.name == "Pentru cor")
        func shown(_ line: SongLine) -> String {
            line.chords.reversed().reduce(into: line.text) { text, chord in text.insert(contentsOf: "[\(chord.sym)]", at: text.index(text.startIndex, offsetBy: chord.pos)) }
        }
        #expect(row.sortedSections.map { $0.lines.map(shown) } == [
            ["[G] [D]"], ["[G]Primul rând al [D]cântecului nostru de probă", "merge [C]pe câmp verde", "până la marginea satului", "și mai departe"],
            ["Refrenul se [Em]cântă tare", "și se cântă de două ori"], second.1, ["Refrenul se [Em]cântă tare", "și se cântă de două ori"]])
    }

    /// The website corrected the title and a word. Looked for by title and words
    /// only, the song of the page was not among those compared; and one with
    /// both texts was passed over for another that has the corrected one.
    @Test func theSongOfThePageIsFoundWithAnotherTitle() async throws {
        let library = try DiskLibrary(), address = "https://a.ro/cantece/7/song", old = ("v1", ["Primul rînd al cîntecului de proba"] + verse.1.dropFirst())
        await library.add(try page("Nici un cântec", address, [old, chorus], of: library))
        await library.add(try page("Niciun cântec", address, [verse, chorus], of: library), policy: .replace)
        #expect(try library.count(Song.self) == 2 && first(library, "Niciun cântec").activeVersion?.sortedSections[0].plainText == verse.1.joined(separator: "\n"))

        for _ in 0..<4 {
            let two = try DiskLibrary()
            await two.add(try page("Cântec", address, [("v1", ["Cu totul alt rând", "și încă unul aici"]), chorus], of: two))
            await two.add(try page("Cântec", "https://b.ro/Cantec", [verse, chorus], of: two))
            await two.add(try page("Altul", "https://c.ro/Altul", [verse, chorus], of: two), to: "B", policy: .keepBoth)
            let context = ModelContext(two.container), songs = try context.fetch(FetchDescriptor<Song>()), target = songs.first { $0.title == "Cântec" }?.collection
            for song in songs { song.collection = target }
            try context.save()
            await two.add(try page("Cântec", address, [verse, chorus], of: two), policy: .replace)
            let all = try two.songs().flatMap(\.sortedVersions)
            #expect(all.filter { $0.source == address }.map { $0.sortedSections[0].plainText } == [verse.1.joined(separator: "\n")])
            #expect(Set(all.map(\.source)).isSuperset(of: [address, "https://b.ro/Cantec", "https://c.ro/Altul"]))
        }
    }

    @Test(arguments: [
        ("[G]Nici un [D]merit", "Niciun merit", "[G]Niciun [D]merit"), ("[G]Un rând [D]aici", "Un rând chiar aici", "[G]Un rând chiar [D]aici"),
        ("Un [G]rând / mai [D]lung", "Un rând mai lung", "Un [G]rând mai [D]lung"), ("[G]Cristos a înviat", "Hristos a înviat", "[G]Hristos a înviat"),
        ("[G]Aleluia", "Alleluia", "[G]Alleluia"), ("Un [G]rând mai lung de tot / Și [D]altul", "Un rând mai lung de tot", "Un [G]rând mai lung de tot"), ("[G]Alt text [D]cu totul", "Nimic din ele aici", "Nimic din ele aici"),
    ])
    func aChordGoesByTheWordThatStayed(_ old: String, _ new: String, _ expected: String) {
        func lines(_ text: String) -> [SongLine] {
            text.components(separatedBy: " / ").map { line in
                let parts = DiskLibrary.line(line), chords = parts["chords"] as? [[String: Any]] ?? []
                return SongLine(text: parts["text"] as? String ?? "", chords: chords.map { SongChord(sym: $0["sym"] as? String ?? "", pos: $0["pos"] as? Int ?? 0) })
            }
        }
        let moved = SongLineEditing.movingChords(of: lines(old), to: lines(new)), wanted = lines(expected)
        #expect(moved == wanted)
    }

    private static let a = "https://a.ro/cantece/7/song", b = "https://b.ro/Cantec"

    /// The words are here from another page, and beside them a longer text of no
    /// page, with chords. The file went over that one: the next best.
    @Test func theNextBestIsNoPlace() async throws {
        let library = try DiskLibrary(), long = [chorded("G", verse), chorus, second, ("v3", ["A treia strofă merge mai departe", "și nu se află în altă parte"])]
        await library.add(try page("Cântec", Self.a, [verse, chorus], of: library))
        await library.add(try page("Cântec", "", long, of: library))
        #expect(try first(library).versions.count == 2)
        let result = await library.add(try page("Cântec", Self.b, [verse, chorus], of: library), policy: .replace)
        let rows = try first(library).sortedVersions
        #expect(result.skipped.map(\.title) == ["Cântec"] && rows.map(\.source) == [Self.a, ""] && rows.map(\.sections.count) == [2, 4])
    }

    /// One song has the words from another page, one from no page: the second is
    /// the one that the file corrects, whichever is asked first.
    @Test func theSongWithAPlaceComesFirst() async throws {
        for _ in 0..<4 {
            let library = try DiskLibrary()
            await library.add(try page("Cântec", Self.a, [verse, chorus], of: library))
            await library.add(try page("Cantec", "", [verse, chorus], of: library), to: "B", policy: .keepBoth)
            let context = ModelContext(library.container), songs = try context.fetch(FetchDescriptor<Song>()), target = songs.first { $0.title == "Cântec" }?.collection
            for song in songs { song.collection = target }
            try context.save()
            await library.add(try page("Cântecul", Self.b, [verse, chorus], of: library), policy: .replace)
            let found = try library.songs().filter { $0.title != "Zilele trec" }
            #expect(Set(found.map { "\($0.title) \($0.activeVersion?.source ?? "")" }) == ["Cântec \(Self.a)", "Cântecul \(Self.b)"])
        }
    }

    /// Two hymns with the same words: the other one got the title of the file.
    @Test func ofTwoWithTheSameWordsTheOneCalledSo() async throws {
        for _ in 0..<4 {
            let library = try DiskLibrary()
            await library.add(try page("Cântec", "", [verse, chorus], of: library))
            await library.add(try page("Altul", "", [verse, chorus], of: library), to: "B", policy: .keepBoth)
            let context = ModelContext(library.container), songs = try context.fetch(FetchDescriptor<Song>()), target = songs.first { $0.title == "Cântec" }?.collection
            for song in songs { song.collection = target }
            try context.save()
            await library.add(try page("Altul", Self.b, [verse, chorus], of: library), policy: .replace)
            let found = try library.songs().filter { $0.title != "Zilele trec" }
            #expect(Set(found.map { "\($0.title) \($0.activeVersion?.source ?? "")" }) == ["Cântec ", "Altul \(Self.b)"])
        }
    }

    /// Chords of one page on the words of another: they are an arrangement of
    /// their own, and the next import finds it.
    @Test func chordsOfAnotherPageAreAnArrangement() async throws {
        let library = try DiskLibrary()
        await library.add(try page("Cântec", Self.a, [verse, chorus], of: library))
        for _ in 0..<3 {
            await library.add(try page("Cântec", Self.b, [chorded("D", verse), chorus], of: library), policy: .replace)
            #expect(try first(library).sortedVersions.map { "\($0.source) \($0.sortedSections[0].lines[0].chords.map(\.sym))" } == ["\(Self.a) []", "\(Self.b) [\"D\"]"])
        }
    }

    /// The file of the page itself is four hundred files further on. The one of
    /// the other site was compared with the text before it was corrected, and
    /// the same import again added it.
    @Test func theSameImportTwiceChangesNothing() async throws {
        let library = try DiskLibrary(), old = ("v1", ["Primul rînd cu o greșală"] + verse.1.dropFirst())
        await library.add(try page("Cântec", Self.a, [old, chorus], of: library))
        let other = try page("Cântec", Self.b, [old, chorus], of: library), own = try page("Cântec", Self.a, [verse, chorus], of: library)
        let files = [other[0]] + Array(repeating: own[1], count: 420) + [own[0]]
        func rows() throws -> [String] { try first(library).sortedVersions.map { "\($0.source) \($0.sortedSections[0].plainText)" } }
        await library.add(files, policy: .replace)
        let once = try rows()
        #expect(once == ["\(Self.a) \(verse.1.joined(separator: "\n"))", "\(Self.b) \(old.1.joined(separator: "\n"))"])
        await library.add(files, policy: .replace)
        #expect(try rows() == once)
    }

    /// Of a folder nobody has looked at the one song in it.
    @Test func aFolderWithOneSongIsAFolder() async throws {
        let library = try DiskLibrary(), folder = library.folder.appending(path: "una")
        await library.add(try page("Cântec", Self.a, [verse, chorus], of: library))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = try page("Cântec", Self.b, [verse, chorus, second], of: library)[0]
        try FileManager.default.moveItem(at: file, to: folder.appending(path: file.lastPathComponent))
        await library.add(folder, policy: .replace)
        #expect(try first(library).sortedVersions.map(\.source) == [Self.a, Self.b])
    }

    /// What the original said of itself hid what the file says of the song: the
    /// corrected book and author were in the library and nobody saw them.
    @Test func whatTheFileSaysOfTheSongIsShown() async throws {
        let library = try DiskLibrary(), address = "https://a.ro/cantece/7/song"
        let own: [String: Any] = ["author": "Ana Probă", "notes": "Încet", "songbookName": "Cartea veche", "songbookNumber": "12", "style": "Imn"]
        await library.add(try page("Cântec", address, [verse, chorus], of: library, more: ["songbook": ["name": "Cartea veche", "number": "12"], "themes": ["Laudă"]], version: own))
        await library.add(try page("Cântec", address, [verse, chorus, second], of: library, more: ["author": "Ana Corectă", "songbook": ["name": "Cartea nouă", "number": "320"]]), policy: .replace)
        let song = try first(library), version = try #require(song.activeVersion), book = song.shownBook(in: version)
        #expect(song.shown(\.author, \.author, in: version) == "Ana Corectă" && song.shown(\.notes, \.notes, in: version) == "Încet" && song.shown(\.style, \.style, in: version) == "Imn")
        #expect(book.name == "Cartea nouă" && book.number == "320" && version.sections.count == 3)
        // The old book is a theme now, and the theme it had is there still.
        #expect(Set(song.themes).isSuperset(of: ["Laudă", "Cartea veche 12"]))
    }

    /// The words of a song with chords, and the same words corrected or written
    /// another way. Chords in "[ ]", parts as "name: line / line".
    @Test(arguments: [
        // The line is cut in two: what stood after it stands after both.
        ("v: [G]Un rând lung de tot și [D]încă ceva / [Am] [C] / [G]Alt rând aici", "", "v: Un rând lung de tot / și încă ceva / Alt rând aici", "",
         "v: [G]Un rând lung de tot / și [D]încă ceva / [Am] [C] / [G]Alt rând aici", ""),
        // One letter in a chorus that was written twice.
        ("c: [G]Lângă Tine stau / [C]Drumul vieții-mi va [D]călăuzi / d: [G]Lângă Tine stau / [C]Drumul vieții-mi va [D]călăuzi / e: [G]Lângă Tine stau / [C]Drumul vieții-mi va [D]călăuzi", "",
         "c: Lângă Tine stau / Drumul vieți-mi va călăuzi", "", "c: [G]Lângă Tine stau / [C]Drumul vieți-mi va [D]călăuzi", ""),
        // Intro, interlude twice and two at the end, in the order of the song too.
        ("i: [Em] [D] / v: [G]Primul rând al meu / j: [C] / c: [D]Refrenul de acum / k: [Am] / l: [Bm]", "i v j c v j c k l", "v: Primul rând al meu / c: Refrenul de acum", "v c v c",
         "i: [Em] [D] / v: [G]Primul rând al meu / j: [C] / c: [D]Refrenul de acum / k: [Am] / l: [Bm]", "i v j c v j c k l"),
        // The stanzas changed places.
        ("i: [Em] / v: [G]Primul rând al meu / j: [C] / w: [D]Al doilea al meu", "", "w: Al doilea al meu / v: Primul rând al meu", "", "j: [C] / w: [D]Al doilea al meu / i: [Em] / v: [G]Primul rând al meu", ""),
        // The new text calls its first stanza as the intro was called.
        ("v1: [Em] / v2: [G]Primul rând al meu", "v1 v2", "v1: Primul rând al meu", "v1", "v1-2: [Em] / v1: [G]Primul rând al meu", "v1-2 v1"),
    ])
    func chordsComeAlong(_ old: String, _ oldOrder: String, _ new: String, _ newOrder: String, _ expected: String, _ order: String) {
        func version(_ text: String, _ order: String) -> SongRecord.Version {
            var version = SongRecord.Version()
            for piece in text.components(separatedBy: " / ") {
                var line = piece
                if let sign = piece.range(of: ": ") {
                    version.sections.append(SongRecord.Section(key: String(piece[..<sign.lowerBound]), type: "verse", label: "", repeatCount: 1, lines: []))
                    line = String(piece[sign.upperBound...])
                }
                let parts = DiskLibrary.line(line), chords = parts["chords"] as? [[String: Any]] ?? []
                version.sections[version.sections.count - 1].lines.append(SongLine(text: parts["text"] as? String ?? "", chords: chords.map { SongChord(sym: $0["sym"] as? String ?? "", pos: $0["pos"] as? Int ?? 0) }))
            }
            version.arrangement = order.split(separator: " ").map(String.init)
            return version
        }
        func shown(_ version: SongRecord.Version) -> [String] { version.sections.map { part in part.key + ": " + part.lines.map { "\($0.text) \($0.chords.map { "\($0.sym)@\($0.pos)" })" }.joined(separator: " / ") } }
        let moved = version(new, newOrder).withChords(of: version(old, oldOrder)), wanted = version(expected, order)
        #expect(shown(moved) == shown(wanted))
        #expect(moved.arrangement == wanted.arrangement)
    }

    private func versions(_ all: [(name: String, sections: [(String, [String])])]) -> [String: Any] {
        ["versions": all.map { version in
            ["name": version.name, "language": "ro", "sections": version.sections.enumerated().map { index, section in
                ["id": section.0, "type": "verse", "label": section.0, "order": index, "lines": section.1.map(DiskLibrary.line)] as [String: Any]
            }] as [String: Any]
        }]
    }

    private func chorded(_ chord: String, _ section: (String, [String])) -> (String, [String]) {
        (section.0, ["[\(chord)]" + section.1[0]] + section.1.dropFirst())
    }

    /// The file has the arrangements in another order, or one more between
    /// them. Written over by their number, a session row for the second one
    /// projected the words of another.
    @Test(arguments: [false, true]) func anArrangementKeepsItsIdWhateverTheOrderInTheFile(oneMore: Bool) async throws {
        let library = try DiskLibrary()
        let short = [verse, chorus], long = [verse, chorus, second], other = [("v1", ["Cu totul alte cuvinte aici", "care nu sunt nicăieri"])]
        await library.add(try library.file("Cântec", [], more: versions([("Scurt", short), ("Lung", long)])))
        let ids = try #require(try library.songs().first).sortedVersions.map(\.id)
        let again = oneMore ? [("Lung", long), ("Alta", other), ("Scurt", short)] : [("Lung", long), ("Scurt", short)]
        await library.add(try library.file("Cântec", [], more: versions(again)), policy: .replace)
        let song = try #require(try library.songs().first), rows = song.sortedVersions
        #expect(Array(rows.map(\.id).prefix(2)) == ids)
        #expect(rows.map(\.sections.count) == (oneMore ? [2, 3, 1] : [2, 3]))
        #expect(rows.map(\.name) == (oneMore ? ["Scurt", "Lung", "Alta"] : ["Scurt", "Lung"]))
        // The first one of the file is the song.
        #expect(song.activeVersion?.id == ids[1])
        #expect(song.verses.count == 3)
    }

    /// The short words twice, in G and in D, written over a song that also has
    /// a long arrangement: that one was gone.
    @Test func twoOfAFileDoNotTakeTheLongerOne() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [], more: versions([("Scurt", [verse, chorus]), ("Lung", [verse, chorus, second])])))
        await library.add(try library.file("Cântec", [], more: versions([("În G", [chorded("G", verse), chorus]), ("În D", [chorded("D", verse), chorus])])),
                          policy: .replace)
        let song = try #require(try library.songs().first)
        #expect(song.sortedVersions.map(\.sections.count) == [2, 3, 2])
        #expect(song.searchText.contains("al doilea rând"))
    }

    /// Chords for two arrangements: the first import gave them to one, the next
    /// to the other, and it was said nowhere.
    @Test func everyArrangementGetsItsChords() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [], more: versions([("Scurt", [verse, chorus]), ("Lung", [verse, chorus, second])])))
        let other = [("v1", ["Cu totul alte cuvinte aici", "care nu sunt nicăieri"])]
        let file = try library.file("Cântec", [], more: versions([
            ("Scurt", [chorded("G", verse), chorus]), ("Lung", [chorded("D", verse), chorus, second]), ("Alta", other)]))
        #expect(await library.add(file).mergedTitles == ["Cântec"])
        let song = try #require(try library.songs().first)
        #expect(song.sortedVersions.map { $0.sortedSections.first?.lines.first?.chords.map(\.sym) } == [["G"], ["D"], []])
        #expect(await library.add(file).skipped.count == 1)
        #expect(try library.count(SongVersion.self) == 3)
    }

    /// A song whose two arrangements came from two files, one of them corrected
    /// since: it was added as a third, for the other file had been first.
    @Test(arguments: [true, false]) func twoFilesOfASongEachReplaceTheirOwn(shortIsFirst: Bool) async throws {
        let library = try DiskLibrary()
        let corrected = (second.0, ["Al doilea rând, corectat"] + second.1.dropFirst())
        func files(_ last: (String, [String])) throws -> [URL] {
            let two = [try library.file("Cântec", [verse, chorus], named: "a"), try library.file("Cântec", [verse, chorus, last], named: "b")]
            return shortIsFirst ? two : two.reversed()
        }
        await library.add(try files(second))
        let ids = try #require(try library.songs().first).sortedVersions.map(\.id)
        #expect(ids.count == 2)
        let report = await library.add(try files(corrected), policy: .replace)
        #expect(report.replacedTitles == ["Cântec", "Cântec"])
        let rows = try #require(try library.songs().first).sortedVersions
        #expect(rows.map(\.id) == ids)
        #expect(rows.contains { $0.sortedSections.last?.plainText.hasPrefix("Al doilea rând, corectat") == true })
        #expect(rows.map(\.sections.count).sorted() == [2, 3])
        // The same file twice in one run: once.
        let twice = [try library.file("Cântec", [verse, chorus], named: "a"), try library.file("Cântec", [verse, chorus], named: "c")]
        await library.add(twice, policy: .replace)
        #expect(try library.count(SongVersion.self) == 2)
    }

    /// "Keep both" into another collection: one copy there, however often.
    @Test func keptBothOnce() async throws {
        let library = try DiskLibrary()
        let files = try (0..<12).map { try library.file("Cântec \($0)", [("v1", ["Rândul \($0) al unui cântec oarecare", "și încă unul după el, \($0)"])], named: "\($0)") }
        await library.add(files, to: "A")
        for _ in 0..<3 { await library.add(files, to: "B", policy: .keepBoth) }
        #expect(try library.count(Song.self) == 24)
    }

    /// Without the key the chords could not be transposed.
    @Test func chordsBringTheirKey() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        await library.add(try library.file("Cântec", [chorded("G", verse), chorus], more: ["key": "G", "tempo": "72"]))
        let song = try #require(try library.songs().first), version = try #require(song.activeVersion)
        #expect(song.key == "G" && version.key == "G" && song.tempo == "72")
        #expect(version.sortedSections.first?.lines.first?.chords.map(\.sym) == ["G"])
    }

    /// The words here have their diacritics, their line breaks and a translation;
    /// a file typed without them brings the chords only.
    @Test func chordsAreTakenWithoutTheSpelling() {
        let here = [SongLine(text: "Și cerul, și pământul", translations: ["en": "Heaven"]), SongLine(text: "Îți cântă")]
        let file = [SongLine(text: "Si cerul si pamantul iti canta", chords: [SongChord(sym: "G", pos: 3), SongChord(sym: "D", pos: 21)])]
        let lines = SongLineEditing.puttingChords(of: file, on: here)
        #expect(lines.map(\.text) == here.map(\.text) && lines[0].translations == ["en": "Heaven"])
        #expect(lines[0].chords == [SongChord(sym: "G", pos: 3)])
        #expect(lines[1].chords == [SongChord(sym: "D", pos: 0)])
        // A turnaround stands after the words it follows.
        let turn = SongLine(text: "", chords: [SongChord(sym: "Em", pos: 0)])
        #expect(SongLineEditing.puttingChords(of: [turn] + file + [turn], on: here).map(\.text) == ["", here[0].text, here[1].text, ""])
        #expect(SongLineEditing.puttingChords(of: [SongLine(text: "Si cerul si pamantul"), turn, SongLine(text: "iti canta")], on: here)[1] == turn)
        // What stands between its chords is no text to project.
        let bars = SongLine(text: "| - |", chords: [SongChord(sym: "Em", pos: 2)])
        #expect(SongLineEditing.puttingChords(of: file + [bars], on: here).last == turn)
        // An intro without words has the chords of the file, or stays.
        #expect(SongLineEditing.puttingChords(of: [bars], on: [SongLine(text: "")]) == [turn])
        #expect(SongLineEditing.puttingChords(of: [SongLine(text: "")], on: [SongLine(text: "-")]) == [SongLine(text: "-")])
    }

    /// One in G and one in D: a file with both, D corrected and first, wrote D
    /// over G and G over D.
    @Test func eachIsWrittenOverTheOneInItsKey() async throws {
        let library = try DiskLibrary()
        func both(_ arrangements: (name: String, key: String, chord: String)...) throws -> URL {
            let versions = arrangements.map { one in
                ["name": one.name, "language": "ro", "key": one.key, "sections": [chorded(one.chord, verse), chorus].enumerated().map { index, section in
                    ["id": section.0, "type": "verse", "label": section.0, "order": index, "lines": section.1.map(DiskLibrary.line)] as [String: Any]
                }] as [String: Any]
            }
            return try library.file("Cântec", [], more: ["versions": versions])
        }
        await library.add(try both(("Original", "G", "G"), ("În Re", "D", "D")))
        let ids = try #require(try library.songs().first).sortedVersions.map(\.id)
        await library.add(try both(("În Re", "D", "D7"), ("Original", "G", "G")), policy: .replace)
        let rows = try #require(try library.songs().first).sortedVersions
        #expect(rows.map(\.id) == ids && rows.map(\.key) == ["G", "D"])
        #expect(rows.map { $0.sortedSections[0].lines[0].chords.map(\.sym) } == [["G"], ["D7"]])
    }

    /// Files are written 400 at a time, and the short one was in an earlier lot
    /// than the one the song came from.
    @Test func aFileWaitsForOneThatFitsBetter() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus, second]))
        let id = try #require(try library.songs().first?.activeVersion?.id)
        let others = try (0..<420).map { try library.file("Altul \($0)", [("v1", ["Rândul \($0) al unui cântec oarecare", "și încă unul după el, \($0)"])]) }
        let short = try library.file("Cântec", [verse, chorus]), long = try library.file("Cântec", [verse, chorus, second], more: ["key": "G"])
        let result = await library.add([short] + others + [long], policy: .replace)
        #expect(result.failures.isEmpty && result.importedTitles.count == 420)
        let song = try #require(try library.songs().first { $0.title == "Cântec" })
        #expect(song.sortedVersions.map(\.sections.count) == [3, 2])
        #expect(song.sortedVersions.first?.id == id && song.key == "G")
    }

    /// All of the short one is in it, but it is not the song that was corrected.
    @Test func theSongItselfComesBeforeAShorterOneElsewhere() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus, second]), to: "A")
        await library.add(try library.file("Cântec", [chorus]), to: "B", policy: .keepBoth)
        #expect(try library.count(Song.self) == 2)
        let corrected = ("v2", ["Al doilea rând, corectat acum", "pe drumul dintre dealuri"])
        await library.add(try library.file("Cântec", [verse, chorus, corrected]), to: "A", policy: .replace)
        let songs = try library.songs()
        #expect(songs.first { $0.collection?.name == "A" }?.activeVersion?.sortedSections.last?.plainText.hasPrefix("Al doilea rând, corectat") == true)
        #expect(songs.first { $0.collection?.name == "B" }?.activeVersion?.sections.count == 1)
        #expect(songs.count == 2)
    }

    /// The words in G and in D, one arrangement each time it is asked.
    private func inKey(_ keys: [(name: String, key: String)], of library: DiskLibrary, _ sections: [(String, [String])]? = nil) throws -> URL {
        try library.file("Cântec", [], more: ["key": keys[0].key, "versions": keys.map { name, key in
            ["name": name, "language": "ro", "key": key, "sections": (sections ?? [verse, chorus]).map { chorded(key, $0) }.enumerated().map { index, section in
                ["id": section.0, "type": "verse", "label": section.0, "order": index, "lines": section.1.map(DiskLibrary.line)] as [String: Any]
            }] as [String: Any]
        }])
    }

    /// The library has the one in D. Given out in the order of the file, the
    /// one in G took its place: D was added a second time and G was lost.
    @Test(arguments: [SongDuplicateResolution.replace, .addAsVersion]) func theOtherKeyIsTheOneThatIsAdded(policy: SongDuplicateResolution) async throws {
        let library = try DiskLibrary()
        await library.add(try inKey([("Original", "D")], of: library))
        let both = try inKey([("Original", "G"), ("În Re", "D")], of: library)
        for _ in 0..<2 {
            await library.add(both, policy: policy)
            let rows = try #require(try library.songs().first).sortedVersions
            #expect(rows.map { $0.sortedSections[0].lines[0].chords.map(\.sym) } == [["D"], ["G"]])
        }
        #expect(try library.count(Song.self) == 1)
    }

    /// Two songs of one collection with the same words, in G and in D: the file
    /// of the first was written over whichever came first, the other skipped.
    @Test func twoSongsWithTheSameWordsEachGetTheirOwnFile() async throws {
        // Which of the two is asked first is by their ids: four times.
        for _ in 0..<4 {
            let library = try DiskLibrary()
            await library.add(try inKey([("Original", "G")], of: library), to: "A")
            await library.add(try inKey([("Original", "D")], of: library), to: "B", policy: .keepBoth)
            let context = ModelContext(library.container)
            let songs = try context.fetch(FetchDescriptor<Song>())
            #expect(songs.count == 2)
            let target = try #require(songs.first { $0.key == "G" }?.collection)
            for song in songs { song.collection = target }
            try context.save()
            await library.add(try inKey([("Original", "G")], of: library), try inKey([("Original", "D")], of: library), to: "A", policy: .replace)
            let after = try library.songs()
            #expect(Set(after.map(\.key)) == ["G", "D"] && after.allSatisfy { $0.versions.count == 1 })
            #expect(after.allSatisfy { $0.activeVersion?.sortedSections[0].lines[0].chords.map(\.sym) == [$0.key] })
        }
    }

    /// The copy elsewhere has the words of the file already; the one in the
    /// collection it names has the mistake.
    @Test func aCorrectionGoesToTheCollectionItIsFor() async throws {
        let library = try DiskLibrary(), wrong = ("v2", ["Al doilea rând porneste gresit", "pe drumul dintre dealuri"])
        await library.add(try library.file("Cântec", [verse, chorus, wrong], more: ["author": "Unu"]), to: "Colinde")
        await library.add(try library.file("Cântec", [verse, chorus, second], more: ["author": "Doi"]), to: "Tineret", policy: .keepBoth)
        await library.add(try library.file("Cântec", [verse, chorus, second], more: ["author": "Trei"]), to: "Colinde", policy: .replace)
        let songs = try library.songs()
        #expect(songs.count == 2 && songs.allSatisfy { $0.activeVersion?.sortedSections.last?.plainText == second.1.joined(separator: "\n") })
        #expect(songs.first { $0.collection?.name == "Colinde" }?.author == "Trei" && songs.first { $0.collection?.name == "Tineret" }?.author == "Doi")
    }

    /// One line in twenty is no reason to go to another collection, and is one
    /// to go to the other song of the same.
    @Test func ofTwoLongOnesTheCloserIsReplaced() {
        func song(_ changed: [Int], in collection: String = "A") -> KnownSong {
            let lines = (0..<24).map { "rândul \($0) al cântecului" + (changed.contains($0) ? " altfel \(changed.count)" : "") }
            return KnownSong(id: UUID(), title: "Lung", ccli: "", collection: collection, versions: [.init(sections: [lines.joined(separator: "\n")], chords: 0)])
        }
        let record = plain("Lung", (0..<24).map { "rândul \($0) al cântecului" + ($0 == 0 ? " corectat" : "") })
        func found(_ songs: [KnownSong]) -> UUID? {
            if case .known(let song, _, _) = SongMatch.find(record, among: songs, target: "A") { song.id } else { nil }
        }
        let close = song([]), far = song([5]), elsewhere = song([], in: "B")
        #expect(found([far, close]) == close.id && found([close, far]) == close.id)
        #expect(found([far, elsewhere]) == far.id)
    }

    private func plain(_ title: String, _ lines: [String]) -> SongRecord {
        var record = SongRecord(PlainTextSongImporter.parse(content: lines.joined(separator: "\n"), fallbackTitle: title))
        record.title = title
        return record
    }

    /// Stop with some songs of a file written and others held back.
    @Test func aFileThatIsNotAllWrittenIsNotShownAsDone() async throws {
        let library = try DiskLibrary()
        func book(_ name: String, corrected: Bool) throws -> URL {
            let songs = (0..<6).map { n in "{new_song}\n{title: Cântarea \(n)}\n\(n < 4 || !corrected ? "Primul rând al cântării" : "Primul rând corectat al cântării") \(n)\nmerge pe câmpul verde \(n)\npână la marginea satului \(n)\n" }
            let url = library.folder.appending(path: name)
            try songs.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        await library.add(try book("vechi.cho", corrected: false))
        #expect(try library.count(Song.self) == 6)
        let file = try book("nou.cho", corrected: true), store = try await StoredSongLibrary(container: library.container)
        // Asked before the files, before the one there is, after it, before the
        // lot and before the rest.
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let report = await SongImport(collection: "Test", policy: .replace, library: store)
            .run([.init(url: file)], isCancelled: { asked.withLock { $0 += 1; return $0 > 4 } }, progress: nil)
        #expect(report.wasCancelled && report.files[0].songs.count == 4 && !report.files[0].reached)
    }

    /// It was among the skipped ones, as "already in the library"; then the whole
    /// file was said not to be imported.
    @Test func aSongThatIsBeingEditedIsNamed() async throws {
        let library = try DiskLibrary()
        func song(_ n: Int, _ word: String) -> String { "{new_song}\n{title: Cântarea \(n)}\n\(word) rând al cântării \(n)\nmerge pe câmpul verde \(n)\npână la marginea satului \(n)\n" }
        func file(_ name: String, _ songs: [String]) throws -> URL {
            let url = library.folder.appending(path: name)
            try songs.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        await library.add(try file("vechi.cho", [song(0, "Primul")]))
        let open = try #require(try ModelContext(library.container).fetch(FetchDescriptor<Song>()).first?.id)
        SongEditing.begin(open)
        defer { SongEditing.end(open) }
        let store = try await StoredSongLibrary(container: library.container)
        let report = await SongImport(collection: "Test", policy: .replace, library: store)
            .run([.init(url: try file("nou.cho", [song(0, "Corectat"), song(1, "Primul")]))], isCancelled: { false }, progress: nil)
        #expect(report.files[0].held == ["Cântarea 0"] && report.importedTitles == ["Cântarea 1"])
        #expect(report.files[0].refusal == nil, "one of its songs was written")
        #expect(report.failures.map(\.file) == ["Cântarea 0"] && report.skipped.isEmpty)
        #expect(SongImportReport.File(name: "eine.cho", songs: [("Eine", .heldByEditor)], reached: true).refusal != nil)
        #expect(SongImportReport.File(name: "eine.cho", songs: [("Eine", .heldByEditor)]).refusal == nil, "stopped before its end")
    }

    /// All of a group of files was read after Stop, before anything looked.
    @Test func afterStopNoFurtherFileIsRead() async throws {
        let library = try DiskLibrary(), store = try await StoredSongLibrary(container: library.container)
        let files = try (0 ..< 32).map { n in
            let url = library.folder.appending(path: "\(n).txt")
            try "Rândul \(n)".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let report = await SongImport(collection: "Test", policy: .skip, library: store)
            .run(files.map { .init(url: $0) }, isCancelled: { asked.withLock { $0 += 1; return $0 > 3 } }, progress: nil)
        #expect(report.wasCancelled && !report.files.contains(where: \.reached))
        #expect(asked.withLock { $0 } < 32, "asked for each of them, it went through them all")
        #expect(try library.count(Song.self) == 0)
    }

    // MARK: Deleting

    /// Taken out of the collection while it is being deleted.
    @Test func aSongMovedInTheMeantimeIsNotDeleted() async throws {
        let library = try DiskLibrary()
        await library.add(try (0..<450).map { try library.file("Unul \($0)", [("v1", ["Rândul \($0) al unui cântec", "și încă unul după el, \($0)"])]) }, to: "A")
        await library.add(try library.file("Altul", [verse]), to: "B")
        let container = library.container, moved = OSAllocatedUnfairLock<UUID?>(initialState: nil)
        let source = try #require(try ModelContext(container).fetch(FetchDescriptor<SongCollection>()).first { $0.name == "A" }?.id)
        let isDone = try await StoredSongLibrary.delete(songsOf: source, in: container) { deleted, _ in
            if deleted == 400 {
                let context = ModelContext(container)
                let song = try? context.fetch(FetchDescriptor<Song>()).first { $0.collection?.name == "A" }
                song?.collection = try? context.fetch(FetchDescriptor<SongCollection>()).first { $0.name == "B" }
                try? context.save()
                let id = song?.id
                moved.withLock { $0 = id }
            }
            return true
        }
        #expect(isDone == true)
        let left = try library.songs()
        #expect(left.count == 2 && left.contains { $0.id == moved.withLock { $0 } } && left.allSatisfy { $0.collection?.name == "B" })
    }

    /// Core Data refuses to delete at one go what is in a songbook.
    @Test func aCollectionFromAHymnBookIsDeleted() async throws {
        let library = try DiskLibrary()
        func files(_ name: String) throws -> [URL] {
            try (0..<450).map { number in
                try library.file("\(name) \(number)", [("v1", ["Rândul \(number) din \(name) al unui cântec", "și încă unul după el, \(number)"])],
                                 more: ["songbook": ["name": "Cartea", "number": "\(number)"]])
            }
        }
        await library.add(try files("Unu"), to: "A")
        await library.add(Array(try files("Doi").prefix(3)), to: "B")
        let ids = try ModelContext(library.container).fetch(FetchDescriptor<SongCollection>(sortBy: [SortDescriptor(\.name)])).map(\.id)
        let actor = LibraryMaintenanceActor(modelContainer: library.container)

        // Stopped after the first lot: what is left is still in its collection.
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let stopped = await actor.deleteSongCollections(ids: [ids[0]], onProgress: { _, _ in }, isCancelled: { asked.withLock { $0 += 1; return $0 > 2 } })
        #expect(stopped.wasCancelled && stopped.deleted == 0 && stopped.failures.isEmpty && stopped.songsOfUnfinished == 400)
        #expect(try library.count(SongCollection.self) == 2 && library.count(Song.self) == 53)

        let outcome = await actor.deleteSongCollections(ids: [ids[0]], onProgress: { _, _ in }, isCancelled: { false })
        #expect(outcome.deleted == 1 && outcome.failures.isEmpty)
        #expect(try library.songs().map(\.title) == ["Doi 0", "Doi 1", "Doi 2"])
        #expect(try library.count(SongVersion.self) == 3 && library.count(SongSection.self) == 3 && library.count(SongVerse.self) == 3)
        #expect(try library.songs().allSatisfy { $0.songbook?.name == "Cartea" })

        let all = await actor.deleteAllSongs(onProgress: { _, _ in })
        #expect(all.deleted == 3 && all.failures.isEmpty)
        #expect(try library.count(Song.self) == 0 && library.count(SongCollection.self) == 0 && library.count(Songbook.self) == 0)
        #expect(try library.count(SongSection.self) == 0 && library.count(SongVerse.self) == 0)
    }

    // MARK: Out and in again

    /// Collections became one, with their names as themes; a title that begins
    /// with dots was a hidden file; an arrangement that leaves its author to the
    /// song came back with none.
    @Test func anExportComesBackAsItWas() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("...și noi", [verse], more: ["author": "Ana Probă"]), to: "Tineret")
        await library.add(try library.file("Cântec", [chorus, second]), to: "...și copii")
        let context = ModelContext(library.container)
        let first = try #require(try context.fetch(FetchDescriptor<Song>()).first { $0.title == "...și noi" })
        let more = SongVersion(name: "În Re", order: 1, key: "D")
        context.insert(more)
        more.song = first
        try context.save()

        let folder = library.folder.appending(path: "export"), actor = LibraryMaintenanceActor(modelContainer: library.container)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ids = try context.fetch(FetchDescriptor<SongCollection>()).map(\.id)
        let outcome = await actor.exportSongs(collectionIDs: ids, toFolder: folder, onProgress: { _, _ in }, isCancelled: { false })
        #expect(outcome.exported == 2 && outcome.failures.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == ["Tineret", "și copii"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "Tineret").path) == ["și noi.tpsong"])

        for keeps in [true, false] {
            let other = try DiskLibrary()
            _ = await ImportService.importSongItems(urls: [folder], collectionName: "Test", keepsCollections: keeps, modelContext: ModelContext(other.container))
            let songs = try other.songs()
            #expect(songs.map(\.title).sorted() == ["...și noi", "Cântec"])
            #expect(Set(songs.compactMap(\.collection?.name)) == (keeps ? ["Tineret", "...și copii"] : ["Test"]))
            #expect(songs.allSatisfy { $0.themes.isEmpty && $0.tags.isEmpty })
            let version = try #require(songs.first { $0.title == "...și noi" }?.sortedVersions.last)
            #expect(version.key == "D" && !version.overridesMetadata)
        }
    }

    /// The file has the licence number of the song and none of its words. The
    /// only arrangement there was went for the translation.
    @Test func aTranslationDoesNotReplaceTheSong() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus], more: ["ccliNumber": "14181"]))
        let english = ("v1", ["First line of a song made up", "goes over the green field"])
        let file = try library.file("Song", [english], more: ["ccliNumber": "14181"])
        for _ in 0..<2 { await library.add(file, policy: .replace) }
        let song = try #require(try library.songs().first)
        #expect(song.title == "Cântec" && song.sortedVersions.map(\.sections.count) == [2, 1])
    }

    /// The long one's own file is in the folder too, after a shorter one.
    @Test func aShorterFileDoesNotTakeThePlaceOfAnother() async throws {
        let library = try DiskLibrary()
        let long = try library.file("Cântec", [verse, chorus, second], named: "b")
        await library.add(long)
        let id = try #require(try library.songs().first?.activeVersion).id
        await library.add([try library.file("Cântec", [verse, chorus], named: "a"), long], policy: .replace)
        let song = try #require(try library.songs().first)
        #expect(song.activeVersion?.id == id)
        #expect(song.sortedVersions.map(\.sections.count) == [3, 2])
    }

    /// One song in G and in D, over the same words here without chords.
    @Test func twoOfAFileInTwoKeysAreBothTaken() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        let file = try library.file("Cântec", [], more: versions([("În G", [chorded("G", verse), chorus]), ("În D", [chorded("D", verse), chorus])]))
        for _ in 0..<2 {
            await library.add(file)
            let song = try #require(try library.songs().first)
            #expect(song.sortedVersions.map { $0.sortedSections.first?.lines.first?.chords.map(\.sym) } == [["G"], ["D"]])
        }
    }

    /// The file's own first arrangement is not here, and its second is the one
    /// that is the song here: the list went on showing the words from before.
    @Test func aCorrectedFirstLineIsTheOneTheListShows() async throws {
        let library = try DiskLibrary()
        let english = ("v1", ["First line of a song made up", "goes over the green field", "to the edge of the village"])
        let spanish = ("v1", ["Primera línea de una canción", "va por el campo verde", "hasta el borde del pueblo"])
        await library.add(try library.file("Cântec", [], more: versions([("RO", [verse, chorus]), ("EN", [english])])))
        let before = try #require(try library.songs().first)
        let corrected = ("v1", ["Primul rând corectat al cântecului"] + verse.1.dropFirst())
        await library.add(try library.file("Cântec", [], more: versions([("ES", [spanish]), ("RO", [corrected, chorus])]).merging(["author": "Altcineva"]) { $1 }),
                          policy: .replace)
        let song = try #require(try library.songs().first)
        #expect(song.sortedVersions.map(\.name) == ["RO", "EN", "ES"])
        #expect(song.activeVersion?.id == before.activeVersion?.id && song.author.isEmpty)
        #expect(song.sortedVerses.first?.text.hasPrefix(corrected.1[0]) == true)
    }

    /// Edited once, the original has themes of its own, and the next edit gives
    /// the song those.
    @Test func aSecondBookOutlivesAnEdit() async throws {
        let library = try DiskLibrary()
        func book(_ name: String, _ number: String) -> [String: Any] { ["songbook": ["name": name, "number": number], "songbookNumber": number] }
        await library.add(try library.file("Cântec", [verse, chorus], more: book("Cântări", "7").merging(["themes": ["Laudă"]]) { $1 }))
        func edit() throws {
            let context = ModelContext(library.container)
            let song = try #require(try context.fetch(FetchDescriptor<Song>()).first)
            SongFacts.fillOriginal(of: song)
            SongFacts.copyOriginal(to: song, in: context)
            song.rebuildFlattenedCache(in: context)
            try context.save()
        }
        try edit()
        await library.add(try library.file("Cântec", [verse, chorus], more: book("Imnuri", "682")))
        try edit()
        let song = try #require(try library.songs().first)
        #expect(song.themes == ["Laudă", "Imnuri 682"])
        #expect(searchTokens(song.searchText).contains("682"))
    }

    /// The same book without a number, and a file that has one in its name.
    @Test func aNumberIsNotLostToAFileThatHasNone() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus], more: ["songbook": ["name": "Imnuri", "number": "5"], "songbookNumber": "5"]))
        for more in [["songbook": ["name": "Imnuri"]], ["songNumber": "682"]] as [[String: Any]] {
            await library.add(try library.file("Cântec", [verse, chorus], more: more), policy: .replace)
            let song = try #require(try library.songs().first)
            #expect(song.songbook?.name == "Imnuri" && song.songbookNumber == "5")
            #expect(song.songNumber != "682")
        }
    }

    /// Two arrangements, the second one with a line corrected in what both
    /// have: it was written over the first, and found by its old words.
    @Test func aCorrectedArrangementIsWrittenInItsPlaceAndFoundByItsWords() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]), try library.file("Cântec", [verse, chorus, second]))
        let ids = try #require(try library.songs().first).sortedVersions.map(\.id)
        #expect(ids.count == 2)
        let corrected = ("v2", ["Al doilea rând răsună iar"] + second.1.dropFirst())
        await library.add(try library.file("Cântec", [verse, chorus, corrected]), policy: .replace)
        let song = try #require(try library.songs().first)
        #expect(song.sortedVersions.map(\.id) == ids)
        #expect(song.sortedVersions.map(\.sections.count) == [2, 3])
        #expect(song.sortedVersions[1].sortedSections[2].lines[0].text == corrected.1[0])
        #expect(song.searchText.contains("răsună") && !song.searchText.contains("pornește"))
        #expect(song.searchText.contains("refrenul se cântă tare"))
        // As the app itself would make it.
        let written = song.searchText
        song.rebuildFlattenedCache(in: try #require(song.modelContext))
        #expect(Set(searchTokens(song.searchText)) == Set(searchTokens(written)))
    }

    /// The same words in another book: skipped as a whole, the song was found
    /// by the number of the first one only.
    @Test func aSongInTwoBooksIsFoundByBothNumbers() async throws {
        let library = try DiskLibrary()
        func file(_ book: String, _ number: String) throws -> URL {
            try library.file("Cântec", [verse, chorus], more: ["songbook": ["name": book, "number": number], "songbookNumber": number])
        }
        await library.add(try library.file("Cântec", [verse, chorus]))
        for _ in 0..<2 {
            await library.add(try file("Cartea Roșie", "12"), try file("Imnuri", "682"))
            let song = try #require(try library.songs().first)
            #expect(try library.count(Song.self) == 1)
            #expect(song.songbook?.name == "Cartea Roșie")
            #expect(song.songbookNumber == "12")
            #expect(song.themes == ["Imnuri 682"])
            #expect(searchTokens(song.searchText).contains("682"))
            #expect(searchTokens(song.searchText).contains("12"))
        }
        let again = await library.add(try file("Imnuri", "682"))
        #expect(again.mergedTitles.isEmpty && again.skipped.count == 1)
        #expect(await library.add(try file("Altă carte", "7"), policy: .skip).skipped.count == 1)
        #expect(try library.songs().first?.themes.count == 1)
        // Written over by the file of one book, it stays in the other.
        await library.add(try file("Cartea Roșie", "12"), policy: .replace)
        #expect(try library.songs().first?.themes == ["Imnuri 682"])
        await library.add(try file("Imnuri", "682"), policy: .replace)
        let last = try #require(try library.songs().first)
        #expect(last.songbook?.name == "Imnuri" && last.songbookNumber == "682")
        #expect(last.themes == ["Cartea Roșie 12"])
        // A file that names no book does not take it out of the one it is in.
        await library.add(try library.file("Cântec", [verse, chorus, second]), policy: .replace)
        let bare = try #require(try library.songs().first)
        #expect(bare.activeVersion?.sections.count == 3)
        #expect(bare.songbook?.name == "Imnuri" && bare.songbookNumber == "682" && bare.themes == ["Cartea Roșie 12"])
    }

    /// Written over by the file of another book, and then met again by its own.
    @Test(arguments: [1, 2]) func theFirstBookIsKeptWhenTheSecondIsWrittenOver(arrangements: Int) async throws {
        let library = try DiskLibrary()
        func file(_ book: String, _ number: String) throws -> URL {
            try library.file("Cântec", [verse, chorus], more: ["songbook": ["name": book, "number": number], "songbookNumber": number])
        }
        await library.add(try file("Imnuri", "5"))
        if arrangements == 2 { await library.add(try library.file("Cântec", [verse, chorus, second])) }
        await library.add(try file("Cântări", "7"), try file("Imnuri", "5"), policy: .replace)
        let song = try #require(try library.songs().first)
        #expect(song.versions.count == arrangements)
        #expect(song.songbook?.name == "Cântări" && song.songbookNumber == "7" && song.themes == ["Imnuri 5"])
        #expect(Set(searchTokens(song.searchText)).isSuperset(of: ["5", "7"]))
    }

    /// Its chords were taken, or its other words, and its number was not.
    @Test func aBookIsKeptWithWhatItsFileAdds() async throws {
        let library = try DiskLibrary()
        func book(_ name: String, _ number: String) -> [String: Any] { ["songbook": ["name": name, "number": number], "songbookNumber": number] }
        await library.add(try library.file("Cântec", [verse, chorus], more: book("Imnuri", "5")))
        let chords = try library.file("Cântec", [("v1", ["[G]" + verse.1[0]] + verse.1.dropFirst()), chorus], more: book("Cântări", "7"))
        await library.add(chords)
        var song = try #require(try library.songs().first)
        #expect(song.versions.count == 1 && song.themes == ["Cântări 7"])
        #expect(searchTokens(song.searchText).contains("7"))
        let longer = try library.file("Cântec", [verse, chorus, second], more: book("Laude", "9"))
        await library.add(longer)
        song = try #require(try library.songs().first)
        #expect(song.versions.count == 2 && song.songbook?.name == "Imnuri" && song.themes == ["Cântări 7", "Laude 9"])
        #expect(searchTokens(song.searchText).contains("9"))
        for file in [chords, longer] { #expect(await library.add(file).skipped.count == 1) }
    }

    /// A number somebody gave a song that is in no book.
    @Test func aNumberWithoutABookStays() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus], more: ["songbookNumber": "5"]))
        await library.add(try library.file("Cântec", [verse, chorus], more: ["songbook": ["name": "Imnuri", "number": "682"], "songbookNumber": "682"]))
        let song = try #require(try library.songs().first)
        #expect(try library.count(Song.self) == 1)
        #expect(song.songbookNumber == "5" && song.songbook == nil)
        #expect(song.themes == ["Imnuri 682"])
    }

    /// "Diverse" is on half the library, and is no word of any song.
    @Test func aListOfWhatHasTheSame() {
        func song(_ title: String, book: String = "", themes: [String] = []) -> SongIndexEntry {
            SongIndexEntry(id: UUID(), title: title, author: "", language: "ro", songNumber: "", songbookName: book, collectionID: nil,
                           collectionName: "", versionCount: 1, hasMedia: false, verified: false, modifiedDate: .now, firstLine: "",
                           blob: searchFold(title), songKey: title, sourceFormat: "", webHost: "", foldedTitle: searchFold(title), themes: themes)
        }
        let songs = [song("Unu", book: "Carte"), song("Doi", themes: ["Colinde", "Tineret"]), song("Trei", themes: ["Colinde de iarnă"])]
        func titles(_ trait: SongTrait?, query: String = "") -> [String] {
            let input = SongSweepInput(songs: songs, tokens: TokenIndex.build(blobs: songs.map(\.blob)), order: [0, 1, 2], presentCounts: [:],
                                       priority: SongPriorityRules(isEnabled: false), ranks: [], query: query, sortKey: .recent, language: "",
                                       collection: nil, onlyWithMedia: false, onlyVerified: false, trait: trait, pinned: [], noSongbookLabel: "")
            return SongSweep.run(input) { false }?.groups.flatMap(\.songs).map(\.title) ?? []
        }
        #expect(titles(nil).count == 3)
        #expect(titles(.songbook("Carte")) == ["Unu"])
        #expect(titles(.theme("Colinde")) == ["Doi"])
        #expect(titles(.language("ro")).count == 3)
        #expect(titles(.theme("Colinde"), query: "unu").isEmpty)
    }

    @Test func windowsAreToldAroundTheReplacing() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [verse, chorus]))
        let id = try #require(try library.songs().first).id
        let told = Told()
        let observers = [Notification.Name.songsWillBeReplaced, .songsWereReplaced].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                let ids = note.userInfo?["songs"] as? Set<UUID> ?? []
                MainActor.assumeIsolated { if ids.contains(id) { told.names.append(name) } }
            }
        }
        defer { observers.forEach(NotificationCenter.default.removeObserver) }
        await library.add(try library.file("Cântec", [verse, chorus, second]), policy: .replace)
        #expect(told.names == [.songsWillBeReplaced, .songsWereReplaced])
    }

    @MainActor private final class Told { var names: [Notification.Name] = [] }

    @Test func filesOfTheSameNameAreToldApart() async throws {
        let library = try DiskLibrary()
        var files: [URL] = []
        for (folder, text) in [("Cor", "Un vers\n\nal doilea"), ("Tineret", "")] {
            let directory = library.folder.appending(path: folder)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            files.append(directory.appending(path: "001.txt"))
            try text.write(to: files[files.count - 1], atomically: true, encoding: .utf8)
        }
        let result = await library.add(files[0], files[1])
        #expect(result.report.files.map(\.name) == ["Cor/001.txt", "Tineret/001.txt"])
        let deep = ["/a/Cor/Vechi/1.txt", "/a/Tineret/Vechi/1.txt", "/a/2.txt"].map { URL(filePath: $0) }
        #expect(SongImport.names(of: deep) == ["Cor/Vechi/1.txt", "Tineret/Vechi/1.txt", "2.txt"])
    }

    @Test func aCollectionIsMovedInTheStore() async throws {
        let library = try DiskLibrary()
        let songs = try (0..<3).map { try library.file("Cântec \($0)", [("v1", ["rândul \($0) al cântecului", "și încă unul \($0)"])]) }
        await library.add(songs[0], songs[1], songs[2], to: "A")
        await library.add(try library.file("Altul", [second]), to: "B")
        let collections = try ModelContext(library.container).fetch(FetchDescriptor<SongCollection>())
        let from = try #require(collections.first { $0.name == "A" }).id, to = try #require(collections.first { $0.name == "B" }).id
        #expect(try StoredSongLibrary.move(from: from, to: to, in: library.container) == 3)
        #expect(try library.songs().map { $0.collection?.name } == Array(repeating: "B", count: 4))
        #expect(try library.count(SongCollection.self) == 2)
        #expect(try StoredSongLibrary.move(from: from, to: UUID(), in: library.container) == 0)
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

    /// Of a chorus of two lines, the one that stayed was one line in common,
    /// and that counted for nothing: the corrected file was a second song. In
    /// a hymn book it is the title.
    @Test func aShortSongIsKnownByALineThatIsNotItsTitle() async throws {
        let library = try DiskLibrary()
        await library.add(try library.file("Cântec", [("c1", ["Slavă Ție, Domn al păcii", "acum și-n veci de veci"])]))
        await library.add(try library.file("Cântec", [("c1", ["Slavă Ție, Domn al păcii", "acum și-n veci"])]), policy: .replace)
        #expect(try library.count(Song.self) == 1 && library.count(SongVersion.self) == 1)
        #expect(try library.songs().first?.sortedVerses.first?.text.hasSuffix("acum și-n veci") == true)

        await library.add(try library.file("Vino la El", [("v1", ["Vino la El", "cât este azi"])]))
        await library.add(try library.file("Vino la El", [("v1", ["Vino la El", "nu mai sta în prag"])]), policy: .replace)
        #expect(try library.count(Song.self) == 3)
        // Nor when a second line is one that many have.
        await library.add(try library.file("Isus e Domnul meu", [("v1", ["Isus e Domnul meu", "Aleluia, aleluia", "Pentru mine a murit", "El e lumina mea"])]))
        await library.add(try library.file("Isus e Domnul meu", [("v1", ["Isus e Domnul meu", "Aleluia, aleluia", "Numai Lui mă închin", "Doar pe El Îl cânt"])]), policy: .replace)
        #expect(try library.count(Song.self) == 5)

        // Two songs called the same, and what they share is in many.
        await library.add(try library.file("Aleluia", [("v1", ["Aleluia, aleluia", "Domnul a înviat azi"])]))
        await library.add(try library.file("Aleluia", [("v1", ["Aleluia, aleluia", "Pacea Lui e cu noi"])]), policy: .replace)
        await library.add(try library.file("Sfânt", [("v1", ["Sfânt, sfânt, sfânt", "Sfânt", "Tu ești Domnul oștirii"])]))
        await library.add(try library.file("Sfânt", [("v1", ["Sfânt, sfânt, sfânt", "Sfânt", "Cerul e plin de slavă"])]), policy: .replace)
        #expect(try library.count(Song.self) == 9)
        // Nor is a line that is all of one the whole of the other.
        await library.add(try library.file("Aleluia", [("v1", ["Aleluia, aleluia"])]), policy: .replace)
        #expect(try library.count(Song.self) == 10)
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

    /// As they stand in charts from the internet.
    @Test func aHeadingWithSomethingDrawnAroundIt() {
        #expect(["-CHORUS-", "* Refren *", "» STROFA 2", "» REFREN ↻", "Pod:"].map { SongHeading($0)?.kind } == [.chorus, .chorus, .verse, .chorus, .bridge])
        #expect(SongHeading("» STROFA 2")?.number == 2)
        for line in ["- Domnul e-nălțat", "- Refren: și mai cântăm", "• 2", "--", "Pod peste ape"] { #expect(SongHeading(line) == nil, "\(line)") }
    }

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
                var parts = [record(0xF00A, instance: 202, bytes(top, 4) + bytes(0xA00, 4)), record(0xF010, bytes(top, 2) + bytes(0, 2) + bytes(100, 2) + bytes(top + 50, 2))]
                if let placeholder { parts.append(container(0xF011, [record(0x0BC3, bytes(0, 4) + [UInt8(placeholder), 0, 0, 0])])) }
                parts.append(container(0xF00D, [record(0x0F9F, bytes(4, 4)), text(words)]))
                return container(0xF004, parts)
            }
            let shapes = boxes.map { shape($0.0, $0.1) } + (footer.map { [shape(900, $0, placeholder: 9)] } ?? [])
            return container(0x03EE, [container(0x040C, [container(0xF002, [container(0xF003, shapes)])])])
        }

        /// A shape with its properties; `words`: those of WordArt.
        static func shape(_ kind: Int, id: Int, _ frame: (left: Int, top: Int, right: Int, bottom: Int), _ properties: [(Int, Int)], words: String? = nil) -> [UInt8] {
            let letters = words.map { ($0 + "\0").utf16.flatMap { bytes(Int($0), 2) } } ?? []
            let all = properties + (words == nil ? [] : [(0x80C0, letters.count)])
            return container(0xF004, [record(0xF00A, instance: kind, bytes(id, 4) + bytes(0xA00, 4)), record(0xF00B, instance: all.count, all.flatMap { bytes($0.0, 2) + bytes($0.1, 4) } + letters),
                                      record(0xF010, bytes(frame.top, 2) + bytes(frame.left, 2) + bytes(frame.right, 2) + bytes(frame.bottom, 2))])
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

    /// The colours along the middle of a slide, 80 dots wide, from the left.
    private func painted(_ shapes: [[UInt8]]) throws -> [(red: Double, green: Double, blue: Double)] {
        var deck = Deck()
        deck.add(1, Deck.document([10]))
        deck.add(90, Deck.slide([]))
        deck.add(10, Deck.container(0x03EE, [Deck.container(0x040C, [Deck.container(0xF002, [Deck.container(0xF003, shapes)])])]))
        let edit = deck.save(after: 0), read = try BinaryDeck.read(file(deck, edit: edit))
        let slide = try #require(read.slides.first)
        let image = try #require(DeckPainter.image(of: slide, size: read.size, pixels: 80))
        // Read as it is: `colorAt` goes through the profile of the display.
        var dots = [UInt8](repeating: 0, count: 80 * image.height * 4)
        try dots.withUnsafeMutableBytes { room in
            let context = try #require(CGContext(data: room.baseAddress, width: 80, height: image.height, bitsPerComponent: 8, bytesPerRow: 320, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 80, height: image.height))
        }
        let row = image.height / 2 * 320
        return (0..<80).map { x in (Double(dots[row + x * 4]) / 255, Double(dots[row + x * 4 + 1]) / 255, Double(dots[row + x * 4 + 2]) / 255) }
    }

    /// The slide is 960 by 540 points, 8 units each.
    private static let whole = (left: 0, top: 0, right: 7680, bottom: 4320)

    /// "The first colour, 46 % as light" is how PowerPoint writes the second one
    /// of a gradient; it was read as white.
    @Test func aColourMadeOfAnotherOne() throws {
        let row = try painted([Deck.shape(1, id: 2, Self.whole, [(0x0180, 7), (0x0181, 0xC11F51), (0x0183, 0x107601F0), (0x018B, -90 << 16), (0x01BF, 0x100010), (0x01FF, 0x80000)])])
        let lightest = try #require(row.max { $0.blue < $1.blue }), darkest = try #require(row.min { $0.blue < $1.blue })
        #expect(abs(lightest.blue - 0.757) < 0.03 && abs(lightest.red - 0.318) < 0.03)
        #expect(abs(darkest.blue - 0.35) < 0.03 && darkest.green < 0.1)
    }

    /// WordArt without a colour of its own is white, whatever new shapes of the
    /// file would get, and reaches from edge to edge of its box.
    @Test func wordArtFillsItsBox() throws {
        let row = try painted([Deck.shape(1, id: 2, Self.whole, [(0x0181, 0), (0x01BF, 0x100010), (0x01FF, 0x80000)]),
                               Deck.shape(136, id: 3, (left: 1920, top: 1440, right: 5760, bottom: 2880), [(0x01BF, 0x100010), (0x01FF, 0x80000)], words: "HH")])
        let light = row.indices.filter { row[$0].red > 0.6 }
        #expect(abs(try #require(light.first) - 20) <= 1)
        #expect(abs(try #require(light.last) - 59) <= 1)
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

    /// The boxes of each slide from the top, line by line.
    private func words(_ data: Data) throws -> [[[String]]] {
        try BinaryDeck.read(data).slides.map { slide in
            slide.shapes.filter { $0.role != .margin }.sorted { $0.frame.minY < $1.frame.minY }.compactMap { $0.text?.lines }
        }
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

        #expect(try words(file(deck, edit: last)) == [
            [["Boxa de sus", "al doilea rând"], ["Refrenul de jos", "pe două rânduri"]],
            [["1. Versiunea nouă", "și rândul ei"]],
        ])
    }

    @Test func aFileWithoutItsCurrentUserIsReadFromTheLastEdit() throws {
        var deck = Deck()
        deck.add(1, Deck.document([10]))
        deck.add(10, Deck.slide([(10, "Un rând")]))
        _ = deck.save(after: 0)
        #expect(try words(compound([("PowerPoint Document", deck.stream)])) == [[["Un rând"]]])
    }

    @Test func aPasswordIsSaid() {
        let user = Deck.record(0x0FF6, Deck.bytes(20, 4) + Deck.bytes(0xF3D1_C4DF, 4) + Deck.bytes(0, 16))
        #expect(throws: BinaryPowerPoint.ReadError.encrypted) {
            try BinaryDeck.read(compound([("Current User", user), ("PowerPoint Document", [1, 2, 3])]))
        }
    }

    @Test func whatIsNotAPresentationIsRefused() {
        #expect(throws: CompoundFile.ReadError.notACompoundFile) { try BinaryDeck.read(Data("un text".utf8)) }
        #expect(throws: BinaryPowerPoint.ReadError.noDocumentStream) { try BinaryDeck.read(compound([("WordDocument", [1, 2, 3])])) }
        #expect(throws: BinaryPowerPoint.ReadError.encrypted) { try BinaryDeck.read(compound([("EncryptedPackage", [1, 2, 3])])) }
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
            _ = try? BinaryDeck.read(Data(bytes))
            _ = try? BinaryDeck.read(Data(whole.prefix(Int.random(in: 0..<whole.count, using: &random))))
        }
    }
}
