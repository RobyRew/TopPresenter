//
//  OpenPageTests.swift
//  TopPresenterTests
//
//  What a page that is open is told when something behind it changes: an import,
//  "Correct", another window, a setting.
//

import AppKit
import Foundation
import Observation
import SwiftData
import SwiftUI
import Testing
@testable import TopPresenter

@MainActor
@Suite("Open pages — what they are told", .serialized)
struct OpenPageTests {
    @MainActor private final class Told { var isTold = false }

    private func watch(_ read: () -> Void) -> Told {
        let told = Told()
        withObservationTracking(read) { Task { @MainActor in told.isTold = true } }
        return told
    }

    private func wait(for isDone: () -> Bool) async {
        for _ in 0 ..< 100 where !isDone() { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func store(_ name: String) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV2.self)
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: libraryFolder(name).appending(path: "library.store")))
    }

    // MARK: - A query

    @MainActor private final class Seen { var names: [String] = [] }

    private struct Collections: View {
        let seen: Seen
        @Query(sort: \SongCollection.name) private var collections: [SongCollection]

        var body: some View {
            let _ = seen.names = collections.map(\.name)
            Color.clear.frame(width: 10, height: 10)
        }
    }

    /// The songs are written through Core Data, and nothing is saved by SwiftData
    /// afterwards: the store announces it.
    @Test func aPageOfSongsHearsOfAnImport() async throws {
        let container = try store("query"), seen = Seen()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 40, height: 40), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Collections(seen: seen).modelContainer(container))
        window.contentView?.layoutSubtreeIfNeeded()
        defer { window.contentView = nil }
        #expect(seen.names.isEmpty)

        let file = try libraryFolder("query-files").appending(path: "One.chordpro")
        try Data("{title: Mare ești Tu}\n{start_of_verse}\nO, Doamne mare\n{end_of_verse}\n".utf8).write(to: file)
        let report = await BackgroundImportActor(modelContainer: container).importSongs(urls: [file], collectionName: "Cântări", resolution: .addAsVersion)
        #expect(report.files.count == 1)
        await wait { window.contentView?.layoutSubtreeIfNeeded(); return seen.names == ["Cântări"] }
        #expect(seen.names == ["Cântări"])
    }

    // MARK: - What is open

    @Test func theOpenChapterAndSongAreReadAgain() async throws {
        let container = try store("correct"), context = container.mainContext
        let song = Song(title: "Ştii Tu"), version = SongVersion(name: "Original", order: 0, language: "ro")
        context.insert(song)
        version.song = song
        SongSection(sectionKey: "v1", type: "verse", label: "1", order: 0, lines: [SongLine(text: "Şi ţie-ţi cânt cu toată inima")]).version = version
        song.originalVersionID = version.id.uuidString
        song.rebuildFlattenedCache(in: context)
        let module = BibleModule(name: "Biblia", abbreviation: "B", language: "ro", sourceFormat: "test"), book = BibleBook(name: "Ţefania", bookNumber: 36, testament: "OT")
        let chapter = BibleChapter(chapterNumber: 1)
        chapter.verses = [BibleVerse(verseNumber: 1, text: "Cuvântul Domnului spus lui Ţefania şi")]
        (book.chapters, module.books) = ([chapter], [book])
        context.insert(module)
        try context.save()

        // Two windows: they share the objects.
        let windows = [LibraryManager(), LibraryManager()]
        for window in windows {
            window.selectSong(song)
            (window.selectedBibleModule, window.selectedBook, window.selectedChapter) = (module, book, chapter)
        }
        _ = VerseRunsCache.shared.runs(for: chapter.verses[0])
        let actor = LibraryMaintenanceActor(modelContainer: container)
        let outcome = try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false })
        #expect(outcome.songs == 1 && outcome.bibles == 1)

        for window in windows {
            let before = (window.songRevision, window.bibleRevision)
            window.rereadSelectedSong()
            window.rereadSelectedBible()
            #expect(window.songRevision == before.0 + 1 && window.bibleRevision == before.1 + 1)
            #expect(window.selectedSong?.title == "Știi Tu")
            #expect(window.selectedSongVersion?.sections.first?.lines.first?.text == "Și ție-ți cânt cu toată inima")
            #expect(window.cachedSortedVerses.map(\.text) == ["Cuvântul Domnului spus lui Țefania și"])
            #expect(window.selectedBook?.name == "Țefania")
            // A change of something else is none of theirs.
            window.rereadSelectedSong()
            window.rereadSelectedBible()
            #expect(window.songRevision == before.0 + 1 && window.bibleRevision == before.1 + 1)
        }
    }

    /// With no file open a verse read no row, and so heard of no change.
    @Test func aVerseThatIsNextHearsOfTheLibrary() async throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        cues.startWatching()
        let module = BibleModule(name: "Biblia", abbreviation: "B", language: "ro", sourceFormat: "test"), book = BibleBook(name: "Ioan", bookNumber: 43, testament: "NT")
        let chapter = BibleChapter(chapterNumber: 3)
        chapter.verses = [BibleVerse(verseNumber: 16, text: "Fiindcă atât de mult")]
        (book.chapters, module.books) = ([chapter], [book])
        context.insert(module)
        try context.save()
        cues.choose(.verses(BibleLiveAnchor(translation: "B", moduleID: module.id, bookNumber: 43, chapter: 3, verseStart: 16, verseEnd: 16)))
        #expect(cues.next != nil)
        let told = watch { _ = cues.nextCue }
        Notification.Name.postLibraryChange(.bible)
        await wait { told.isTold }
        #expect(told.isTold)
    }

    // MARK: - Settings

    @Test func slidesAndNamesTellOfTheSettingsTheyAreMadeWith() async throws {
        let defaults = UserDefaults.standard, container = try memoryContainer(), context = container.mainContext
        let song = Song(title: "One"), version = SongVersion(name: "Original", order: 0, language: "ro")
        context.insert(song)
        version.song = song
        SongSection(sectionKey: "c", type: "chorus", label: "Refren", order: 0, lines: (1...6).map { SongLine(text: "Rândul \($0)") }).version = version
        let book = BibleBook(name: "Geneza", bookNumber: 1, testament: "OT", nameEnglish: "Genesis")
        for (key, value) in [(TextSettings.linesPerSlide, 2), (TextSettings.partWords, "file"), (TextSettings.repeatCount, "none"), (TextSettings.bookNames, "app")] as [(String, Any)] {
            let before = defaults.object(forKey: key)
            defer { defaults.set(before, forKey: key) }
            let told = watch { if key == TextSettings.bookNames { _ = book.displayName } else { _ = SongSlideCache.slides(for: song, version: version) } }
            defaults.set(value, forKey: key)
            await wait { told.isTold }
            #expect(told.isTold, "\(key)")
        }
        let quiet = watch { _ = SongSlideCache.settings }
        defaults.set(7, forKey: "of no concern")
        defer { defaults.removeObject(forKey: "of no concern") }
        try await Task.sleep(for: .milliseconds(200))
        #expect(!quiet.isTold)
    }

    // MARK: - A service

    /// Each of its songs was read again for every row, slide and menu, and the
    /// page stood still. Once for each change of the library is enough.
    @Test func theSongsOfAServiceAreReadOncePerChange() throws {
        let container = try store("rows"), context = container.mainContext, other = ModelContext(container)
        let song = Song(title: "Unu"), id = song.id
        context.insert(song)
        try context.save()
        let service = SessionService.createSession(name: "Duminică", context: context)
        let item = try #require(SessionService.append(.song(song, version: nil), to: service, context: context))
        func title() -> String? { if case .song(let song, _) = SessionService.resolve(item, context: context) { song.title } else { nil } }
        /// As an import writes, in a context of its own.
        func write(_ title: String) throws {
            try #require(try other.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first).title = title
            try other.save()
        }
        // Another test may have begun a job and not ended it.
        Notification.Name.postLibraryChange(.song)
        #expect(title() == "Unu")
        try write("Doi")
        #expect(title() == "Unu", "nobody said that it changed")
        Notification.Name.postSongChange([id])
        #expect(title() == "Doi")

        // While a job is at its work each question is asked of the library, also
        // when a song is edited meanwhile.
        Notification.Name.postWillDelete(.collections([UUID()]))
        #expect(title() == "Doi")
        try write("Trei")
        #expect(title() == "Trei")
        Notification.Name.postSongChange([UUID()])
        try write("Patru")
        #expect(title() == "Patru")
        Notification.Name.postLibraryChange(.song)
        #expect(title() == "Patru")
        try write("Cinci")
        #expect(title() == "Patru")
        // "Correct" names no rows.
        CurrentRows.startsWriting(.song, .bible)
        #expect(title() == "Cinci")
        try write("Șase")
        #expect(title() == "Șase")
        Notification.Name.postLibraryChange(.song, .bible)
        #expect(title() == "Șase")

        // The library of an opened file has the same songs.
        let file = try store("rows of a file"), guest = file.mainContext, same = Song(title: "Altul")
        same.id = id
        guest.insert(same)
        try guest.save()
        // Without its container a context ends the process at the next insert.
        withExtendedLifetime(file) { #expect(CurrentRows.song(id, in: guest)?.title == "Altul") }
        Notification.Name.postLibraryChange(.song)
        #expect(title() == "Șase")
        context.delete(song)
        #expect(title() == nil)
    }

    /// Live under its own name, the text kept the look and the notes that the
    /// slide it was made from had when it was shown.
    @Test func aTextMadeFromASlideFollowsTheSlide() async throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context), pm = cues.pm
        let slide = PresentationSlide(title: "Bun venit", content: "la noi", order: 0), other = PresentationSlide(title: "Altul", content: "", order: 1)
        context.insert(slide)
        context.insert(other)
        let service = SessionService.createSession(name: "Duminică", context: context)
        _ = SessionService.append(.text(title: "Bun venit", content: "la noi", subtitle: "", slide: slide.id), to: service, context: context)
        cues.show(service)
        #expect(pm.liveContent.mainText == "la noi" && !pm.isOutOfDate)
        other.notes = "Nu aici"
        cues.wordsChanged(of: other)
        for _ in 0 ..< 50 { await Task.yield() }
        #expect(!pm.isOutOfDate)
        slide.notes = "Vorbește rar"
        cues.wordsChanged(of: slide)
        await wait { pm.isOutOfDate }
        #expect(pm.isOutOfDate)
        pm.updateScreen()
        #expect(pm.liveContent.slide.notes == "Vorbește rar" && pm.liveContent.mainText == "la noi")
    }

    /// The words of the slide are not those of the service. Filled in again, the
    /// time in them was another one, and the screen "had changed".
    @Test func otherWordsInTheSlideAreNoneOfTheService() async throws {
        let container = try memoryContainer(), context = container.mainContext, index = SearchIndex(), cues = makeCues(context, index: index), pm = cues.pm
        let slide = PresentationSlide(title: "Începem", content: "E ora {{time:HH:mm:ss}}", order: 0)
        context.insert(slide)
        let service = SessionService.createSession(name: "Duminică", context: context)
        _ = SessionService.append(.text(title: "Începem", content: slide.content, subtitle: "", slide: slide.id), to: service, context: context)
        cues.show(service)
        await wait { pm.liveContent.isLive && !pm.isResolvingSlide }
        let shown = pm.liveContent.mainText
        #expect(shown.hasPrefix("E ora ") && !shown.contains("{"))
        try await Task.sleep(for: .milliseconds(1100))
        slide.title = "Încheiem"
        cues.wordsChanged(of: slide)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!pm.isOutOfDate)
        #expect(pm.liveContent.mainText == shown)

        // Its data is asked for once more, and meanwhile the slide gets notes:
        // it appears with them, and not with those it had.
        cues.show(service)
        #expect(pm.isResolvingSlide)
        slide.notes = "Vorbește rar"
        cues.wordsChanged(of: slide)
        await wait { !pm.isResolvingSlide }
        #expect(pm.liveContent.slide.notes == "Vorbește rar" && !pm.isOutOfDate)

        // The words of the service are written meanwhile: it is still its slide.
        let item = try #require(service.sortedItems.first)
        cues.show(service)
        #expect(pm.isResolvingSlide)
        pm.refreshLiveSlide(item.id, title: "Începem", subtitle: "", content: "Ora {{time:HH:mm}}", brought: slide.extras,
                            context: SlideTokenContext(index: index, modelContext: context))
        await wait { !pm.isResolvingSlide }
        #expect(pm.liveContent.mainText.hasPrefix("Ora "))
        #expect(pm.liveContent.cue?.service?.schedule == service.id)

        // Another slide is on the screen, and the look of both is switched while
        // the text of the service is on its way.
        let other = PresentationSlide(title: "Bun venit", content: "Bun venit", order: 1)
        context.insert(other)
        try context.save()
        cues.show(.slide(other.id))
        await wait { pm.liveContent.mainText == "Bun venit" }
        cues.show(service)
        #expect(pm.isResolvingSlide)
        slide.notes = "Vorbește tare"
        [slide, other].forEach(cues.wordsChanged)
        await wait { !pm.isResolvingSlide }
        #expect(pm.liveContent.slide.notes == "Vorbește tare")
        withExtendedLifetime(index) {}
    }
}
