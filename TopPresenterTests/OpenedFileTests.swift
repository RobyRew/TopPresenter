//
//  OpenedFileTests.swift
//  TopPresenterTests
//
//  Files that are opened and not imported: their first slide is next, the
//  library stays as it is, and the page says what the library has of them.
//

import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@MainActor
@Suite("Opened files", .serialized)
struct OpenedFileTests {
    @MainActor private struct Desk {
        let library: ModelContainer, cues: Cues, opened: OpenedFiles
        var context: ModelContext { library.mainContext }

        init() throws {
            library = try memoryContainer()
            cues = makeCues(library.mainContext)
            opened = OpenedFiles(cues: cues, library: library)
        }

        func open(_ urls: URL...) async {
            let (open, _) = await OpenedFiles.sort(urls)
            await opened.open(open)
        }

        func `import`(_ url: URL) async {
            _ = await ImportService.importSongItems(urls: [url], collectionName: "Cântări", modelContext: ModelContext(library))
        }
    }

    private func write(_ text: String, _ name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private let song = """
    {title: Mare ești Tu}
    {start_of_verse}
    O, Doamne mare, când privesc eu lumea
    Ce Tu ai făcut-o prin Cuvântul Tău
    {end_of_verse}

    {start_of_verse}
    Când văd toată splendoarea ce-ai creat-o
    Și-aud cum tunetul răsună-n ceruri
    {end_of_verse}
    """

    /// It said that the library changed, and what a deletion still had to do was
    /// taken for done.
    @Test func openingAFileIsNoChangeOfTheLibrary() async throws {
        let desk = try Desk(), context = desk.library.mainContext, song = Song(title: "Unu"), id = song.id
        context.insert(song)
        try context.save()
        Notification.Name.postWillDelete(.collections([UUID()]))
        await desk.open(try write(self.song, "Mare esti Tu.chordpro"))
        #expect(desk.opened.files.count == 1)
        #expect(CurrentRows.song(id, in: context)?.title == "Unu")
        let other = ModelContext(desk.library)
        try #require(try other.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first).title = "Doi"
        try other.save()
        #expect(CurrentRows.song(id, in: context)?.title == "Doi")
        Notification.Name.postLibraryChange(.song)
    }

    /// Opened twice while the song editor was in front, it stood there twice.
    @Test func theSameFileTwiceInOneGoIsOpenedOnce() async throws {
        let desk = try Desk(), file = try write(song, "Mare esti Tu.chordpro")
        await desk.open(file, file)
        #expect(desk.opened.files.count == 1)
    }

    @Test func aSongIsNextAndTheLibraryStaysAsItIs() async throws {
        let desk = try Desk(), cues = desk.cues
        await desk.open(try write(song, "Mare esti Tu.chordpro"))
        let file = try #require(desk.opened.current)
        #expect(file.reading == .read && file.songs.map(\.title) == ["Mare ești Tu"])
        #expect(cues.nextCue?.values.mainText.hasPrefix("O, Doamne mare") == true)
        #expect(!cues.pm.nextContent.isLive, "nothing goes to the screen by itself")
        #expect(try desk.context.fetchCount(FetchDescriptor<Song>()) == 0)
        #expect(file.standing == .new)

        cues.showNext()
        #expect(cues.pm.liveContent.slide.mainText.hasPrefix("O, Doamne mare"))
        #expect(cues.nextCue?.values.mainText.hasPrefix("Când văd") == true)

        // Closed while it is on the screen, it can still be sung to the end.
        desk.opened.close(file)
        #expect(desk.opened.files.isEmpty)
        cues.showNext()
        #expect(cues.pm.liveContent.slide.mainText.hasPrefix("Când văd"))
    }

    @Test func whatIsOnTheScreenStays() async throws {
        let desk = try Desk()
        await desk.open(try write(song, "unu.chordpro"))
        desk.cues.showNext()
        let live = desk.cues.pm.liveContent.slide.mainText
        await desk.open(try write("{title: Alt cântec}\nAltă strofă cu totul", "doi.chordpro"))
        #expect(desk.cues.pm.liveContent.slide.mainText == live)
        #expect(desk.cues.nextCue?.values.mainText == "Altă strofă cu totul")
        #expect(desk.opened.files.count == 2 && desk.opened.current?.name == "doi.chordpro")
    }

    /// "Keep mine": the file goes, and what comes next is not of it.
    @Test func aClosedFileIsNotNext() async throws {
        let desk = try Desk()
        await desk.open(try write(song, "unu.chordpro"))
        #expect(desk.cues.next != nil)
        desk.opened.close(try #require(desk.opened.current))
        #expect(desk.cues.next == nil && desk.opened.files.isEmpty)
    }

    @Test func whatTheLibraryHasOfItIsSaid() async throws {
        let desk = try Desk(), url = try write(song, "Mare esti Tu.chordpro")
        await desk.import(url)
        let known = try #require(try desk.context.fetch(FetchDescriptor<Song>()).first?.id)
        await desk.open(url)
        #expect(desk.opened.current?.standing == .same(known))
        await desk.open(try write(song.replacingOccurrences(of: "O, Doamne mare, când privesc eu lumea", with: "O, Doamne sfinte, când mă uit la lume"), "alta.chordpro"))
        #expect(desk.opened.current?.standing == .other(known))

        let many = song + "\n{new_song}\n{title: Cu totul alta}\nUn rând care nu este nicăieri\nși încă un rând nou"
        await desk.open(try write(many, "mai multe.chordpro"))
        #expect(desk.opened.current?.standing == .many(new: 1, same: 1, other: 0))
        #expect(desk.opened.current?.songs.count == 2)
    }

    @Test func theSameFileOpenedAgainIsReadAgain() async throws {
        let desk = try Desk(), url = try write(song, "Mare esti Tu.chordpro")
        await desk.open(url)
        try Data("{title: Mare ești Tu}\nAlt text acum".utf8).write(to: url)
        await desk.open(url)
        #expect(desk.opened.files.count == 1)
        #expect(desk.cues.nextCue?.values.mainText == "Alt text acum")
    }

    @Test func aBibleIsReadFromItsFile() async throws {
        let desk = try Desk(), url = try write(ImportPlanTests.bibleJSON("PRE"), "biblia.tpbible")
        await desk.open(url)
        let file = try #require(desk.opened.current)
        #expect(file.form == .bible && file.reading == .read)
        guard case .verses(let anchor)? = desk.cues.next else { Issue.record("no verse is next"); return }
        #expect(anchor.moduleID == file.library.selectedBibleModule?.id)
        desk.cues.showNext()
        #expect(desk.cues.pm.liveContent.isLive && !desk.cues.pm.liveContent.slide.mainText.isEmpty)
        #expect(file.standing == .new)
        #expect(try desk.context.fetchCount(FetchDescriptor<BibleModule>()) == 0)

        _ = try await ImportService.importBibleDetached(fileURL: url, format: .topPresenter, container: desk.library)
        await file.compare(with: desk.library)
        guard case .same(let known?) = file.standing else { Issue.record("\(file.standing)"); return }
        #expect(desk.context.model(BibleModule.self, id: known) != nil)
    }

    /// As it was made, as slides, or as a song.
    @Test func aPowerPointFileIsShownInThreeWays() async throws {
        let desk = try Desk(), url = try SlideDeckTests().file(slides: 3)
        await desk.open(url)
        let file = try #require(desk.opened.current)
        #expect(file.forms == [.itself, .slides, .songs] && file.form == .itself)
        #expect(desk.cues.next == .media(try #require(file.item?.id), page: 0))

        await desk.opened.show(file, as: .slides)
        #expect(desk.cues.next == .slide(try #require(file.slides.first?.id)), "what comes next was of this file")
        #expect(file.slides.count == 3 && file.standing == .new)
        desk.cues.showNext()
        #expect(desk.cues.pm.liveContent.slide.design != nil)

        // Next is what follows the slide on the screen, and looking at the song
        // does not change that.
        let next = desk.cues.next
        await desk.opened.show(file, as: .songs)
        #expect(file.reading == .read && desk.cues.next == next)
        #expect(desk.opened.show(theFileOf: desk.cues.live) && file.form == .slides, "a click on the picture leads back")

        let deck = try #require(file.slides.first?.deckID)
        #expect(FileManager.default.fileExists(atPath: SlideMedia.folder(of: deck).path))
        desk.cues.forget()
        desk.cues.pm.clearOutput()
        desk.cues.forget()
        desk.opened.close(file)
        SlideDecks.removeUnusedMedia(in: desk.context)
        #expect(!FileManager.default.fileExists(atPath: SlideMedia.folder(of: deck).path), "at the next start")
    }

    /// The pictures of a presentation the library has are not those of the file.
    @Test func closingAFileLeavesTheLibraryItsPictures() async throws {
        let desk = try Desk(), made = try await SlideDecks.importPowerPoint(try SlideDeckTests().file(), context: desk.context)
        let folder = SlideMedia.folder(of: made.deck), pictures = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let deck = SlideDecks.Deck(id: made.deck, name: made.name, slides: made.slides)
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).tpslides")
        try SlideDeckArchiveService.export(made.slides, as: deck).write(to: url)
        await desk.open(url)
        let file = try #require(desk.opened.current)
        #expect(file.standing == .same(made.deck))
        #expect(file.slides.first?.deckID != made.deck)
        made.slides[1].content = "Schimbat"
        try desk.context.save()
        await file.compare(with: desk.library)
        #expect(file.standing == .other(made.deck))
        desk.opened.close(file)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == pictures)
    }

    /// Reading takes seconds sometimes.
    @Test func whatWasChosenWhileAFileIsReadStaysNext() async throws {
        let desk = try Desk()
        await desk.open(try SlideDeckTests().file(slides: 3))
        let file = try #require(desk.opened.current)
        let reading = Task { await desk.opened.show(file, as: .slides) }
        while file.form != .slides { await Task.yield() }
        let chosen = CueSource.media(try #require(file.item?.id), page: 2)
        desk.cues.choose(chosen)
        await reading.value
        #expect(file.reading == .read && desk.cues.next == chosen)
    }

    /// A screen that shows it by itself goes through all of it.
    @Test func aScreenKeepsAFileThatWasClosed() async throws {
        let desk = try Desk(), screens = desk.cues.pm.screens
        await desk.open(try SlideDeckTests().file(slides: 3))
        let file = try #require(desk.opened.current)
        await desk.opened.show(file, as: .slides)
        let foyer = screens.add(.foyer).id, row = file.slides.map(\.id)
        screens.show(try #require(desk.cues.cue(.slide(row[0]))), among: row, on: foyer)
        desk.opened.close(file)
        screens.turn(foyer)
        #expect(screens.own[foyer]?.cue.source == .slide(row[1]))
    }

    /// Back to the verse from another chapter of the same file.
    @Test func aClickOnTheVerseLeadsToItsChapter() async throws {
        let desk = try Desk(), verse = #""verses":[{"number":1,"text":"un verset"}]"#
        await desk.open(try write(#"{"format":"TopPresenter Bible","translation":{"code":"DOI","name":"Doi"},"books":[{"number":1,"name":"Genesis","testament":"OT","chapters":[{"number":1,\#(verse)},{"number":2,\#(verse)}]}]}"#, "doi.tpbible"))
        let file = try #require(desk.opened.current), live = desk.cues.next, first = file.library.selectedChapter?.id
        #expect(live != nil && first != nil)
        file.library.openChapter(1)
        #expect(file.library.selectedChapter?.id != first)
        #expect(desk.opened.show(theFileOf: live))
        #expect(file.library.selectedChapter?.id == first)
    }

    @Test func aFileThatCannotBeReadSaysWhy() async throws {
        let desk = try Desk(), url = try write("nimic", "stricat.pptx")
        await desk.open(url)
        let file = try #require(desk.opened.current)
        await desk.opened.show(file, as: .slides)
        guard case .failed(let reason) = file.reading else { Issue.record("\(file.reading)"); return }
        #expect(!reason.isEmpty)
    }

    /// Looks, services, pictures and folders are for the import.
    @Test func onlyWhatCanBeShownIsOpened() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let song = try write(song, "a.chordpro"), look = try write("x", "b.tptheme"), picture = try write("x", "c.jpg"), pdf = try write("x", "d.pdf")
        let sorted = await OpenedFiles.sort([song, look, picture, pdf, folder])
        #expect(sorted.open.map(\.url) == [song, pdf])
        #expect(sorted.rest == [look, picture, folder])
        let crowd = Array(repeating: song, count: OpenedFiles.most + 1)
        #expect(await OpenedFiles.sort(crowd).open.isEmpty)
    }
}
