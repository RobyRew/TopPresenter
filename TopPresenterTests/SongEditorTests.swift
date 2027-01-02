//
//  SongEditorTests.swift
//  TopPresenterTests
//
//  The song editor without its window: what Done stores, what Cancel puts back,
//  and how arrangements and sections are edited.
//

import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@MainActor
@Suite("Song editor", .serialized)
final class SongEditorTests {
    private let container: ModelContainer
    private let library = LibraryManager()
    private var context: ModelContext { container.mainContext }

    init() throws {
        let schema = Schema(versionedSchema: SchemaV2.self)
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    /// v1, c, v2 — sung v1 c v2 c.
    private func storedSong() throws -> Song {
        let song = Song(title: "Mare ești Tu")
        song.author = "Carl Boberg"
        song.modifiedDate = Date(timeIntervalSince1970: 1_000_000)
        context.insert(song)
        let version = SongVersion(name: "Original")
        version.song = song
        for (index, (key, type, text)) in [("v1", "verse", "Când lumea"), ("c", "chorus", "Atunci cântă"), ("v2", "verse", "Prin codri")].enumerated() {
            SongSection(sectionKey: key, type: type, label: key, order: index, lines: [SongLine(text: text, chords: [SongChord(sym: "G", pos: 0)])]).version = version
        }
        version.arrangement = ["v1", "c", "v2", "c"]
        song.rebuildFlattenedCache(in: context)
        try context.save()
        return song
    }

    private func words(_ song: Song) -> [String] { song.activeVersion?.sortedSections.map(\.plainText) ?? [] }

    /// The song as another context reads it: what is really stored.
    private func stored(_ id: UUID) throws -> Song { try #require(ModelContext(container).currentSong(id)) }
    private func open(_ song: Song) throws -> SongEditSession {
        try #require(SongEditSession(SongEditRequest(song: song.id), main: context))
    }

    /// Cancel is letting go of the session, whatever was done in it.
    @Test func nothingReachesTheLibraryBeforeDone() throws {
        let song = try storedSong(), ids = song.activeVersion?.sortedSections.map(\.id)
        let session = try open(song)
        // Other suites edit songs at the same time.
        #expect(SongEditing.open.contains(song.id))
        #expect(!session.isChanged)
        session.song.title = "Altul"
        session.song.verified = true
        session.section?.lines = [SongLine(text: "Alte cuvinte")]
        session.addSection(.bridge)
        session.remove(try #require(session.version?.sections.first { $0.sectionKey == "c" }))
        session.addVersion()
        session.makeOriginal()
        #expect(session.isChanged)
        session.end()

        for song in [song, try #require(context.currentSong(song.id))] {
            #expect(song.title == "Mare ești Tu")
            #expect(!song.verified)
            #expect(song.versions.count == 1)
            #expect(words(song) == ["Când lumea", "Atunci cântă", "Prin codri"])
            #expect(song.activeVersion?.sortedSections.map(\.id) == ids)
            #expect(song.activeVersion?.arrangement == ["v1", "c", "v2", "c"])
        }
        #expect(!context.hasChanges)
        #expect(!SongEditing.open.contains(song.id))
    }

    @Test func doneShowsInTheObjectsAWindowHolds() throws {
        let song = try storedSong()
        _ = words(song)
        let session = try open(song)
        session.section?.lines = [SongLine(text: "Alte cuvinte")]
        session.remove(try #require(session.version?.sections.first { $0.sectionKey == "c" }))
        #expect(session.save(in: context)?.id == song.id)
        session.end()
        #expect(words(song) == ["Alte cuvinte", "Prin codri"])
        #expect(words(try stored(song.id)) == ["Alte cuvinte", "Prin codri"])
    }

    /// The windows share the song: the second one to look saw no difference.
    @Test func everyWindowReadsTheSongAgain() throws {
        let song = try storedSong(), other = LibraryManager()
        library.selectSong(song)
        other.selectSong(song)
        let session = try open(song)
        session.song.title = "Altul"
        _ = session.save(in: context)
        session.end()
        library.rereadSelectedSong()
        other.rereadSelectedSong()
        #expect(library.songRevision == 1)
        #expect(other.songRevision == 1)
    }

    /// The comparison carried the time of the export, so no two were alike.
    @Test func doneWithoutAChangeLeavesTheDate() throws {
        let song = try storedSong(), date = song.modifiedDate
        let session = try open(song)
        #expect(session.save(in: context) != nil)
        session.end()
        #expect(song.modifiedDate == date)
        #expect(song.editLog.isEmpty)
    }

    @Test func doneStoresTheFactsForTheLibraryToo() throws {
        let song = try storedSong()
        var session = try open(song)
        let facts = try #require(session.factsVersion)
        #expect(facts.author == "Carl Boberg")
        facts.author = "C. Boberg"
        facts.songbookName = "Cântările"
        session.song.title = "Mare ești Tu, Doamne"
        #expect(session.save(in: context) != nil)
        session.end()
        #expect(song.author == "C. Boberg")
        #expect(song.songbook?.name == "Cântările")
        #expect(song.activeVersion?.displayTitle.isEmpty == true, "a second title would stay on the output")
        #expect(song.searchText.contains("doamne"))
        #expect(!song.editLog.isEmpty)
        #expect(song.modifiedDate > Date(timeIntervalSince1970: 1_000_000))

        session = try open(song)
        session.factsVersion?.songbookName = ""
        #expect(session.save(in: context) != nil)
        session.end()
        #expect(song.songbook == nil)
    }

    @Test func aTitleThatIsOnlyForTheScreenIsKept() throws {
        let song = try storedSong()
        song.activeVersion?.displayTitle = "Mare ești Tu (Live)"
        let session = try open(song)
        session.song.title = "How Great Thou Art"
        #expect(session.save(in: context) != nil)
        session.end()
        #expect(song.title == "How Great Thou Art")
        #expect(song.activeVersion?.displayTitle == "Mare ești Tu (Live)")
    }

    @Test func aNewSongIsInTheLibraryFromDoneOn() throws {
        let session = try #require(SongEditSession(SongEditRequest(), main: context))
        #expect(session.isNew)
        #expect(try context.fetchCount(FetchDescriptor<Song>()) == 0)
        session.song.title = "Cântec nou"
        let saved = try #require(session.save(in: context))
        session.end()
        #expect(saved.title == "Cântec nou")
        #expect(saved.collection != nil)
        #expect(try context.fetchCount(FetchDescriptor<Song>()) == 1)
    }

    @Test func aSongIsEditedInOnePlaceAtATime() throws {
        let song = try storedSong()
        let session = try open(song)
        library.editSong(song)
        #expect(library.songEditor == SongEditRequest(song: song.id), "the window that has it comes to the front")
        session.end()
        let again = try #require(SongEditSession(SongEditRequest(song: song.id), main: context))
        again.end()
        #expect(SongEditSession(SongEditRequest(song: UUID()), main: context) == nil)
    }

    @Test func anotherOriginalTakesTheFactsAlong() throws {
        let song = try storedSong()
        let session = try open(song)
        let first = try #require(session.version)
        session.addVersion()
        let second = try #require(session.version)
        #expect(second.id != first.id)
        #expect(session.factsVersion?.id == first.id, "without facts of its own it shows the original's")
        #expect(second.sortedSections.map(\.plainText) == words(song))
        #expect(second.arrangement == first.arrangement)

        session.makeOriginal()
        #expect(session.isOriginal)
        #expect(second.author == "Carl Boberg")
        second.author = "Altcineva"
        #expect(first.author == "Carl Boberg")
        #expect(first.overridesMetadata, "or it would show the facts of the new original")

        session.removeVersion()
        #expect(session.song.versions.count == 2, "the original stays")
        session.show(first)
        session.removeVersion()
        #expect(session.song.versions.map(\.id) == [second.id])
        #expect(session.version?.id == second.id)
        #expect(session.save(in: context) != nil)
        session.end()
        #expect(song.versions.map(\.id) == [second.id])
        #expect(try stored(song.id).activeVersion?.author == "Altcineva")
    }

    @Test func aCopyHasItsFactsFromWhereTheyAreRead() throws {
        let session = try open(try storedSong())
        let first = try #require(session.version)
        first.key = "G"
        first.repeatStyle = "none"
        session.addVersion()
        let second = try #require(session.version)
        #expect(second.key.isEmpty, "a key of the original stored here stays behind when that is corrected")
        #expect(second.repeatStyle == "none")

        // One with facts of its own is copied with them.
        session.setOwnFacts(true)
        second.author = "Altcineva"
        second.displayTitle = "How Great Thou Art"
        session.addVersion()
        let third = try #require(session.version)
        #expect(third.overridesMetadata)
        #expect(third.author == "Altcineva")
        #expect(third.displayTitle == "How Great Thou Art")
        session.end()
    }

    @Test func aNewOriginalHasTheFactsThatWereShown() throws {
        let session = try open(try storedSong())
        let first = try #require(session.version)
        session.addVersion()
        let second = try #require(session.version)
        // Left over from when its facts were its own.
        second.key = "G"
        first.key = "A"
        first.author = ""
        session.makeOriginal()
        #expect(second.key == "A")
        #expect(second.author.isEmpty, "an author that was cleared came back from the song")
        #expect(first.author.isEmpty)
        session.end()
    }

    @Test func noTwoArrangementsAreCalledTheSame() throws {
        let session = try open(try storedSong())
        session.addVersion()
        session.addVersion()
        let names = session.song.sortedVersions.map(\.shownName)
        #expect(names.dropFirst() == [SongVersion.defaultName(2), SongVersion.defaultName(3)])
        session.show(session.song.sortedVersions[1])
        session.removeVersion()
        session.addVersion()
        #expect(Set(session.song.versions.map(\.shownName)).count == 3)
        // A service finds them by what is stored.
        #expect(Set(session.song.versions.map(\.name)).count == 3)
        let last = try #require(session.version), stored = last.name
        session.rename(last, to: "Acustic")
        #expect(last.isNamed && last.shownName == "Acustic")
        session.rename(last, to: "")
        #expect(last.name == stored && !last.isNamed)
        // As files number them, each from one.
        let second = session.song.sortedVersions[1]
        second.name = "Versiunea 1"
        for name in ["A", "Ac", "A", ""] { session.rename(second, to: name) }
        #expect(second.name == "Versiunea 1")
        session.end()
    }

    /// Another window deletes the song that is selected in this one.
    @Test func lettingGoOfTheSelectedSongLeavesTheEditorOpen() throws {
        let song = try storedSong()
        library.selectSong(song)
        library.songEditor = SongEditRequest()
        library.clearSongSelection()
        #expect(library.selectedSong == nil)
        #expect(library.songEditor != nil)
    }

    // MARK: Sections

    @Test func sectionsAreNumberedAmongTheirKind() throws {
        let version = try #require(try storedSong().activeVersion)
        let verse = version.addSection(.verse), chorus = version.addSection(.chorus), bridge = version.addSection(.bridge)
        #expect([verse.sectionKey, chorus.sectionKey, bridge.sectionKey] == ["v3", "c2", "b"])
        #expect(verse.label == "\(SongSectionKind.verse.localizedName) 3")
        #expect(bridge.label == SongSectionKind.bridge.localizedName)
        #expect(version.arrangement == ["v1", "c", "v2", "c", "v3", "c2", "b"])

        version.setKind(.tag, of: bridge)
        #expect(bridge.type == "tag")
        #expect(bridge.label == SongSectionKind.tag.localizedName)
        chorus.label = "Toți"
        version.setKind(.verse, of: chorus)
        #expect(chorus.label == "Toți", "a name somebody gave stays")
    }

    @Test func movingASectionMovesItInTheOrderToo() throws {
        let version = try #require(try storedSong().activeVersion)
        version.arrangement = []
        let sections = version.sortedSections
        version.move(sections[2], to: sections[0])
        #expect(version.sortedSections.map(\.sectionKey) == ["v2", "v1", "c"])
        version.move(sections[2], to: sections[1])
        #expect(version.sortedSections.map(\.sectionKey) == ["v1", "c", "v2"])
        #expect(version.sortedSections.map(\.order) == [0, 1, 2])
        #expect(version.playOrder == ["v1", "c", "v2"])
    }

    @Test func theOrderIsOnlyStoredWhenItSaysSomething() throws {
        let version = try #require(try storedSong().activeVersion)
        #expect(version.playOrder == ["v1", "c", "v2", "c"])
        version.playOrder = ["v1", "c", "v2"]
        #expect(version.arrangement.isEmpty)
        version.playOrder = ["c", "v1"]
        #expect(version.arrangement == ["c", "v1"])
    }

    @Test func emptyBracketsStayWhileAChordIsTyped() {
        #expect(songLinesToChordPro(songChordProToLines("Ma[]re")) == "Ma[]re")
        #expect(songLinesToChordPro(songChordProToLines("Ma[G]re [D7]ești")) == "Ma[G]re [D7]ești")
    }

    @Test func arrangementsAreCalledInTheAppsLanguage() throws {
        let song = try storedSong()
        let second = SongVersion(name: "Versiunea 2", order: 1), third = SongVersion(order: 2), named = SongVersion(name: "Acustic", order: 3)
        for version in [second, third, named] { version.song = song }
        #expect(song.activeVersion?.shownName == String(localized: "Original", comment: "Version"))
        #expect(second.shownName == SongVersion.defaultName(2))
        #expect(third.shownName == SongVersion.defaultName(3))
        #expect(named.shownName == "Acustic")
        // Two files that each call theirs the first, and the key they are in.
        (third.name, third.overridesMetadata, third.key) = ("Versiunea 2", true, "D")
        #expect(named.isNamed && !second.isNamed && !third.isNamed && song.activeVersion?.isNamed == false)
        #expect(second.shownName != third.shownName && third.listName == "\(SongVersion.defaultName(3)) (D)" && named.listName == "Acustic")
    }
}

@Suite("⌘K — a result and the same thing among the recents")
@MainActor struct PaletteTargetTests {
    @Test func bothLeadToOnePlace() {
        let match = BibleReferenceMatch(bookNumber: 43, bookName: "Ioan", chapter: 3, verses: VerseNumbers("16,18"))
        let result = PaletteResult.reference(match)
        let recent = PaletteResult.recent(result.recent(subtitle: "", reference: { _ in "Ioan 3:16,18" }))
        #expect(result.target == .passage(PalettePassage(book: 43, chapter: 3, verses: VerseNumbers([16...16, 18...18]))))
        #expect(recent.target == result.target)
        #expect(recent.kindName == "reference")
        #expect(recent.canJoinSession)
    }

    @Test func aChapterHasNoVerses() {
        let chapter = PaletteResult.reference(BibleReferenceMatch(bookNumber: 19, bookName: "Psalmii", chapter: 119, verses: nil))
        let recent = PaletteResult.recent(chapter.recent(subtitle: "", reference: { _ in "Psalmii 119" }))
        #expect(recent.target == .passage(PalettePassage(book: 19, chapter: 119, verses: nil)))
    }

    /// Kept by a version without `verses` and `canon`.
    @Test func anOlderRecentIsRead() throws {
        let stored = #"{"kind":"reference","bookNumber":43,"chapter":3,"verseStart":16,"verseEnd":18,"title":"Ioan 3:16-18","subtitle":""}"#
        let recent = try JSONDecoder().decode(PaletteRecent.self, from: Data(stored.utf8))
        #expect(PaletteResult.recent(recent).target == .passage(PalettePassage(book: 43, chapter: 3, verses: VerseNumbers([16...18]))))
    }

    @Test func aKindFromALaterVersionLeadsNowhere() {
        #expect(PaletteResult.recent(PaletteRecent(kind: "hologram", uuid: UUID(), title: "", subtitle: "")).target == nil)
    }
}
