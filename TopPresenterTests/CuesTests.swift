//
//  CuesTests.swift
//  TopPresenterTests
//
//  What comes next, and what the keys and buttons do with it.
//

import AppKit
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import TopPresenter

/// A song with one line in each of its parts.
@MainActor private func makeSong(_ title: String, _ parts: [(type: String, text: String)], in context: ModelContext) throws -> Song {
    let song = SongFactory.create(title: title, context: context), version = try #require(song.activeVersion)
    version.sortedSections.forEach(context.delete)
    var counts: [String: Int] = [:]
    for (order, part) in parts.enumerated() {
        counts[part.type, default: 0] += 1
        let section = SongSection(sectionKey: "\(part.type)\(counts[part.type]!)", type: part.type, label: "\(part.type) \(counts[part.type]!)", order: order)
        section.lines = [SongLine(text: part.text)]
        context.insert(section)
        section.version = version
    }
    try context.save()
    return song
}

@MainActor private func makeService(_ drafts: [SessionItemDraft], in context: ModelContext) throws -> ServiceSchedule {
    let schedule = ServiceSchedule(name: "Duminică")
    context.insert(schedule)
    for draft in drafts { _ = try #require(SessionService.append(draft, to: schedule, context: context)) }
    try context.save()
    return schedule
}

@MainActor
@Suite("What comes next")
struct CuesTests {
    private let hymn = [("verse", "întâi"), ("chorus", "refren"), ("verse", "a doua")]

    @Test func aPageOffersItsFirstSlideAndTakesNothingAway() throws {
        let container = try memoryContainer(), context = container.mainContext
        let one = try makeSong("Unu", hymn, in: context), two = try makeSong("Doi", hymn, in: context)
        let cues = makeCues(context)
        #expect(cues.next == nil)
        cues.offer(.song(one.id, version: nil, slide: 0))
        #expect(cues.next == .song(one.id, version: one.activeVersion?.id, slide: 0), "the arrangement by its name")
        cues.offer(.song(two.id, version: nil, slide: 0))
        #expect(cues.next == .song(two.id, version: two.activeVersion?.id, slide: 0), "another page, another first slide")

        cues.choose(.song(one.id, version: nil, slide: 2))
        cues.offer(.song(two.id, version: nil, slide: 0))
        #expect(cues.next == .song(one.id, version: one.activeVersion?.id, slide: 2), "what was chosen by hand stays")

        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "a doua")
        #expect(cues.next == nil, "that was the last one")
        cues.offer(.song(two.id, version: nil, slide: 0))
        #expect(cues.next == nil, "looking around changes nothing while something is on the screen")
    }

    /// What a page begins with was imported or edited. It offers that, and takes
    /// nothing from another page, from the user or from what is on the screen.
    @Test func aPageOffersAgainWhatItBeginsWithNow() throws {
        let container = try memoryContainer(), context = container.mainContext
        let one = try makeSong("Unu", hymn, in: context), two = try makeSong("Doi", hymn, in: context)
        let service = try makeService([.song(one, version: nil), .text(title: "Anunț", content: "La ora 18")], in: context)
        let items = service.sortedItems.map(\.id), cues = makeCues(context)
        func again(_ song: Song) { cues.offerAgain(song.id, version: nil, slide: SongSlideCache.slides(for: song, version: song.activeVersion)[0]) }

        // It began at the second item, as the song of the first was missing.
        cues.offer(.service(service.id, .init(item: items[1])))
        cues.offerAgain(service)
        #expect(cues.next == .service(service.id, .init(item: items[0])))
        again(two)
        #expect(cues.next?.service?.schedule == service.id, "what the page of a service offered stays")
        cues.offer(.song(two.id, version: nil, slide: 1))
        cues.offerAgain(service)
        #expect(cues.next == .song(two.id, version: two.activeVersion?.id, slide: 1), "and the other way round")
        again(two)
        #expect(cues.next == .song(two.id, version: two.activeVersion?.id, slide: 0))
        cues.choose(.service(service.id, .init(item: items[1])))
        cues.offerAgain(service)
        #expect(cues.next == .service(service.id, .init(item: items[1])), "chosen by hand")

        cues.offerNothing()
        #expect(cues.next == .service(service.id, .init(item: items[1])))

        // A service whose songs are all missing, after a song was open.
        let abroad = try makeService([.song(one, version: nil)], in: context), missing = abroad.sortedItems[0], payload = missing.payloadJSON
        cues.choose(nil)
        cues.offer(.song(two.id, version: nil, slide: 0))
        (missing.payloadJSON, missing.content) = ("{}", "")
        cues.offer(abroad)
        #expect(cues.next == nil)
        missing.payloadJSON = payload
        cues.offerAgain(abroad)
        #expect(cues.next == .service(abroad.id, .init(item: missing.id)))

        // Another service was ended, and its picture is still there.
        let before = try makeService([.text(title: "Bun venit", content: "Bun venit")], in: context)
        cues.show(before)
        cues.endService()
        #expect(cues.pm.liveContent.isLive && cues.next == nil)
        cues.offerAgain(service)
        again(two)
        #expect(cues.next == nil)
    }

    /// The button to the next item, and the one back.
    @Test func theJumpSaysTheNameOfAFile() {
        let film = MediaItem(name: "Valuri.mov", filePath: "/nowhere/Valuri.mov", mediaType: MediaKind.video.rawValue)
        let cue = Cue(CueSource.media(film.id, page: 0), film)
        func said(_ cue: Cue, isBack: Bool, next: Cue? = nil) -> String {
            let name = JumpButton.name(cue, isBack: isBack, next: next)
            return name.whole + "|" + name.part
        }
        #expect(cue.title == "Valuri" && cue.origin == film.kindName)
        #expect(said(cue, isBack: false) == "Valuri|")
        #expect(said(cue, isBack: true) == "Valuri|")
        var part = cue
        (part.isWhole, part.origin) = (false, "Un cântec")
        #expect(said(part, isBack: false) == "Un cântec|")
        #expect(said(part, isBack: true) == "Un cântec|Valuri")
        #expect(said(part, isBack: true, next: part) == "Valuri|", "the song stands over it already")
    }

    /// The buttons at the foot of the page have as much room as `RightSide.Room`
    /// leaves them, whatever stands there. In a narrower row they stood over the
    /// edges of the window.
    @Test func theBarFitsInTheLeastItIsLeft() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Un nume lung care nu are loc nicăieri în rândul acesta", hymn, in: context), cues = makeCues(context), pm = cues.pm
        let studio = StreamStudio(pm: pm, video: cues.video, audio: cues.audio, defaults: makeTestDefaults(), keys: StreamKeys(read: { _ in "" }, write: { _, _ in true }, isThere: { _ in false }), folder: try libraryFolder("places"))
        // The least it can be made.
        func needed(_ width: CGFloat) -> CGFloat {
            let row = OutputRow(page: .stream, width: width).environment(pm).environment(cues).environment(studio).environment(AppState())
                .environment(cues.video).environment(cues.audio).environment(LibraryManager()).environment(SearchIndex())
            return NSHostingController(rootView: row).sizeThatFits(in: CGSize(width: 1, height: 300)).width
        }
        // The widths at which it shows more.
        let widths: [CGFloat] = [RightSide.Room.bar, 880, 1080, 1300]
        for width in widths { #expect(needed(width) <= width, "nothing on the screen, \(width)") }
        cues.show(.song(song.id, version: nil, slide: 0))
        for width in widths { #expect(needed(width) <= width, "a slide, \(width)") }
        pm.toggleBlack()
        for width in widths { #expect(needed(width) <= width, "black, \(width)") }
        pm.toggleBlack()
        cues.toggleHidden()
        for width in widths { #expect(needed(width) <= width, "the words are off, \(width)") }
        pm.hideOutputNow()
        for width in widths { #expect(needed(width) <= width, "off the screen, \(width)") }
    }

    @Test func afterAChosenSlideItGoesOnFromThere() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), version = song.activeVersion?.id
        let cues = makeCues(context)
        cues.show(.song(song.id, version: nil, slide: 0))
        #expect(cues.next == .song(song.id, version: version, slide: 1))
        #expect(cues.jump == nil)

        cues.choose(.song(song.id, version: nil, slide: 1))
        #expect(cues.chosen == nil, "what follows anyway is not a choice")
        cues.choose(.song(song.id, version: nil, slide: 2))
        guard case .back(.song(_, _, 1))? = cues.jump else { Issue.record("no way back to what follows"); return }
        cues.choose(cues.jump?.source)
        #expect(cues.next == .song(song.id, version: version, slide: 1))

        cues.choose(.song(song.id, version: nil, slide: 2))
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "a doua")
        cues.showPreceding()
        #expect(cues.pm.liveContent.mainText == "refren")
        #expect(cues.next == .song(song.id, version: version, slide: 2))
    }

    /// Whoever prepares does not put it on the projector.
    @Test func withNothingOnTheScreenTheArrowsOnlyChoose() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), cues = makeCues(context)
        cues.offer(.song(song.id, version: nil, slide: 0))
        #expect(!cues.canGoBack)
        cues.moveChoice(by: 1)
        #expect(cues.next == .song(song.id, version: song.activeVersion?.id, slide: 1))
        cues.moveChoice(by: -1)
        cues.moveChoice(by: -1)
        #expect(cues.next == .song(song.id, version: song.activeVersion?.id, slide: 0))
        cues.showPreceding()
        #expect(!cues.pm.liveContent.isLive)
    }

    @Test func aChosenSongThatIsDeletedIsNotNextAnyMore() throws {
        let container = try memoryContainer(), context = container.mainContext
        let one = try makeSong("Unu", hymn, in: context), two = try makeSong("Doi", hymn, in: context)
        let cues = makeCues(context)
        cues.show(.song(one.id, version: nil, slide: 0))
        cues.choose(.song(two.id, version: nil, slide: 1))
        #expect(cues.next == .song(two.id, version: two.activeVersion?.id, slide: 1))
        context.delete(two)
        try context.save()
        #expect(cues.next == .song(one.id, version: one.activeVersion?.id, slide: 1))
    }

    /// The operator chose the chorus; then a verse was put before it.
    @Test func aChosenSlideIsFoundAgainByItsWords() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), version = try #require(song.activeVersion)
        let cues = makeCues(context), slides = SongSlideCache.slides(for: song, version: version)
        cues.choose(.song(song.id, version: version.id, slide: 1), slide: slides[1])
        let new = SongSection(sectionKey: "verse9", type: "verse", label: "verse 9", order: -1)
        new.lines = [SongLine(text: "nou")]
        context.insert(new)
        new.version = version
        song.modifiedDate = .now.addingTimeInterval(5)
        try context.save()
        #expect(cues.next == .song(song.id, version: version.id, slide: 2))
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "refren")
    }

    // MARK: A service

    @Test func aServiceGoesFromItemToItemAndEnds() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context)
        let service = try makeService([.song(song, version: nil), .text(title: "Anunț", content: "La ora 18")], in: context)
        let items = service.sortedItems.map(\.id), cues = makeCues(context)
        cues.show(service)
        #expect(cues.next == .service(service.id, .init(item: items[0], slide: 1)))
        guard case .on(.service(_, let place))? = cues.jump else { Issue.record("no way on to the next item"); return }
        #expect(place == .init(item: items[1]))

        cues.showNext()
        cues.showNext()
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "La ora 18")
        #expect(cues.next == nil)
        cues.endService()
        #expect(cues.pm.liveContent.isLive, "the picture stays")
        #expect(cues.next == nil)
        #expect(!cues.canGoBack, "nothing follows from a service that is over")
        // Its page is told of a change, or an item of it is moved.
        cues.offer(service)
        #expect(cues.next == nil)
        cues.pm.clearOutput()
        cues.offer(service)
        #expect(cues.next == .service(service.id, .init(item: items[0])))
    }

    /// A song that somebody asked for, in the middle of the service.
    @Test func afterSomethingElseTheServiceGoesOn() throws {
        let container = try memoryContainer(), context = container.mainContext
        let planned = try makeSong("Unu", hymn, in: context), asked = try makeSong("Doi", [("verse", "cerut")], in: context)
        let service = try makeService([.song(planned, version: nil), .text(title: "Anunț", content: "La ora 18")], in: context)
        let first = service.sortedItems[0].id, cues = makeCues(context)
        cues.show(service)
        let due = CueSource.service(service.id, .init(item: first, slide: 1))
        cues.choose(.song(asked.id, version: nil, slide: 0))
        guard case .back(let back)? = cues.jump else { Issue.record("no way back to the service"); return }
        #expect(back == due)
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "cerut")
        #expect(cues.next == due)
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "refren")
    }

    /// The button said "Next", over the slide the service had stopped at.
    @Test func fromSomethingElseTheServiceIsResumed() throws {
        let container = try memoryContainer(), context = container.mainContext
        let planned = try makeSong("Unu", hymn, in: context), asked = try makeSong("Doi", [("verse", "cerut"), ("verse", "cerut și el")], in: context)
        let service = try makeService([.song(planned, version: nil)], in: context), cues = makeCues(context)
        cues.show(service)
        cues.show(.song(asked.id, version: nil, slide: 0))
        #expect(cues.next == .song(asked.id, version: asked.activeVersion?.id, slide: 1))
        guard case .resume(let place)? = cues.jump else { Issue.record("no way back to the service"); return }
        #expect(place == .service(service.id, .init(item: service.sortedItems[0].id, slide: 1)))
    }

    // MARK: Black, freeze, hidden words

    @Test func showingEndsWhatHeldTheScreen() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), cues = makeCues(context), pm = cues.pm
        cues.show(.song(song.id, version: nil, slide: 0))
        pm.setFrozen(true)
        cues.showNext()
        #expect(!pm.isFrozen)
        #expect(pm.liveContent.mainText == "refren")
        pm.setBlack(true)
        cues.showNext()
        #expect(!pm.isBlackScreen)
        #expect(pm.liveContent.mainText == "a doua")
    }

    /// Music under a frozen picture: it is heard, and nothing changes to look at.
    @Test func aSoundLeavesTheScreenAsItIs() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), cues = makeCues(context), pm = cues.pm
        let sound = MediaItem(name: "clopot.mp3", filePath: "/nowhere/\(UUID().uuidString).mp3", mediaType: MediaKind.audio.rawValue)
        context.insert(sound)
        try context.save()
        cues.show(.song(song.id, version: nil, slide: 0))
        pm.setFrozen(true)
        cues.show(.media(sound.id, page: 0))
        #expect(pm.isFrozen)
        #expect(pm.liveContent.mainText == "întâi")
    }

    @Test func hiddenWordsComeBackAndWhatFollowsIsCountedFromThem() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), cues = makeCues(context), pm = cues.pm
        cues.show(.song(song.id, version: nil, slide: 1))
        cues.toggleHidden()
        #expect(!pm.liveContent.isLive)
        #expect(cues.live == nil)
        #expect(cues.next == .song(song.id, version: song.activeVersion?.id, slide: 2))
        cues.toggleHidden()
        #expect(pm.liveContent.mainText == "refren")
        cues.toggleHidden()
        cues.showNext()
        #expect(pm.liveContent.mainText == "a doua")
    }

    @Test func forgottenNothingFollows() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), cues = makeCues(context)
        cues.show(.song(song.id, version: nil, slide: 0))
        cues.toggleHidden()
        cues.forget()
        #expect(cues.next == nil)
        #expect(!cues.canGoBack)
    }

    // MARK: One's own slides

    @Test func amongSlidesComesTheOneBeside() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        let slides = ["a", "b", "c"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        // As they are listed, which is not the order they were made in.
        let row = [slides[2].id, slides[0].id, slides[1].id]
        cues.show(.slide(slides[2].id), among: row)
        #expect(cues.next == .slide(slides[0].id))
        cues.showNext()
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "text b")
        #expect(cues.next == nil)
    }

    /// The one after it was deleted while it was on the screen: the row ended
    /// there.
    @Test func deletedSlidesArePassedOver() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        let slides = ["a", "b", "c", "d"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        let ids = slides.map(\.id)
        cues.show(.slide(ids[1]), among: ids)
        context.delete(slides[2])
        try context.save()
        #expect(cues.next == .slide(ids[3]))
        // The one on the screen, too.
        context.delete(slides[1])
        try context.save()
        #expect(cues.next == .slide(ids[3]))
        cues.showPreceding()
        #expect(cues.pm.liveContent.mainText == "text a")
    }

    /// Moved on its page while one of them was on the screen.
    @Test func whatFollowsIsInTheOrderOfThePage() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        let slides = ["a", "b", "c", "d"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        let ids = slides.map(\.id)
        cues.show(.slide(ids[0]), among: Array(ids.prefix(3)))
        cues.reorder([ids[0], ids[3], ids[2], ids[1]], was: Array(ids.prefix(3)))
        #expect(cues.next == .slide(ids[3]))
        cues.reorder([UUID(), UUID()], was: [UUID()])
        #expect(cues.next == .slide(ids[3]), "the page of something else")
    }

    /// A screen that goes round by itself: a new slide joined it only when it was
    /// put on again, and with the one it began with deleted it stood still.
    @Test func aScreenGoesOnInTheOrderOfThePage() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context), screens = cues.pm.screens
        let slides = ["a", "b", "c", "d", "e"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        let ids = slides.map(\.id), foyer = screens.add(.foyer).id
        func shown() -> UUID? { screens.own[foyer]?.cue.source.ownID }
        func delete(_ place: Int, from page: [UUID]) throws -> [UUID] {
            context.delete(slides[place])
            try context.save()
            let left = page.filter { $0 != ids[place] }
            cues.reorder(left, was: page)
            return left
        }
        var page = Array(ids.prefix(4))
        screens.show(try #require(cues.cue(.slide(ids[1]))), among: page, on: foyer)
        cues.reorder(ids, was: page)
        page = ids
        screens.turn(foyer)
        #expect(shown() == ids[2])
        // The one it began with.
        page = try delete(1, from: page)
        for place in [3, 4, 2, 3] {
            screens.turn(foyer)
            #expect(shown() == ids[place])
        }
        // The one that is on it.
        page = try delete(3, from: page)
        screens.turn(foyer)
        #expect(shown() == ids[4])
        #expect(page == [ids[0], ids[2], ids[4]])
    }

    /// Shown among those the filter had left, or alone from the search: opening
    /// the page of all of them made another one next.
    @Test func lookingAtAllOfThemChangesNothing() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        let slides = ["a", "b", "c", "d"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        let ids = slides.map(\.id)
        cues.show(.slide(ids[0]), among: [ids[0], ids[2], ids[3]])
        cues.reorder(ids, was: ids)
        #expect(cues.next == .slide(ids[2]))
        // Moved on the page: also in the row of the filtered ones.
        cues.reorder([ids[0], ids[3], ids[1], ids[2]], was: ids)
        #expect(cues.next == .slide(ids[3]))
        cues.show(.slide(ids[1]), among: [ids[1]])
        cues.reorder(ids, was: ids)
        #expect(cues.next == nil)
    }

    /// A sound was what followed the picture, again and again; and a double
    /// click on one took the slide on the screen its neighbours.
    @Test func soundsAreNoSteps() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        let files = [("a.png", MediaKind.image), ("b.mp3", .audio), ("c.png", .image)].map { MediaItem(name: $0.0, filePath: "/nowhere/\($0.0)", mediaType: $0.1.rawValue) }
        files.forEach(context.insert)
        let slides = ["a", "b"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        let ids = files.map(\.id)
        cues.choose(.media(ids[0], page: 0), among: ids)
        cues.moveChoice(by: 1)
        #expect(cues.next == .media(ids[2], page: 0))
        cues.show(.slide(slides[0].id), among: slides.map(\.id))
        cues.show(.media(ids[1], page: 0), among: ids)
        #expect(cues.next == .slide(slides[1].id), "a sound")
        cues.show(.media(ids[0], page: 0), among: ids)
        #expect(cues.next == .slide(slides[1].id), "a file that is not there")
    }

    /// The chosen picture was deleted: the slide that follows was shown among
    /// the pictures, and was the last one there.
    @Test func whatFollowsAfterAChosenOneIsGoneKeepsItsRow() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        let slides = ["a", "b", "c", "x"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        let ids = slides.map(\.id), row = Array(ids.prefix(3))
        cues.show(.slide(ids[0]), among: row)
        cues.choose(.slide(ids[3]), among: [ids[3]])
        context.delete(slides[3])
        try context.save()
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "text b")
        #expect(cues.next == .slide(ids[2]))
        #expect(cues.canGoBack)
    }

    /// A slide of another page was made next: the one on the screen lost those
    /// before and after it.
    @Test func whatIsChosenElsewhereTakesNothingFromTheRow() throws {
        let container = try memoryContainer(), context = container.mainContext, cues = makeCues(context)
        let slides = ["a", "b", "c", "x", "y"].enumerated().map { PresentationSlide(title: $1, content: "text \($1)", order: $0) }
        slides.forEach(context.insert)
        try context.save()
        let ids = slides.map(\.id)
        cues.show(.slide(ids[1]), among: Array(ids.prefix(3)))
        cues.choose(.slide(ids[3]), among: Array(ids.suffix(2)))
        #expect(cues.next == .slide(ids[3]))
        #expect(cues.canGoBack)
        guard case .back(.slide(ids[2]))? = cues.jump else { Issue.record("no way back to what follows"); return }
        cues.moveChoice(by: 1)
        #expect(cues.next == .slide(ids[4]), "among those it was chosen from")
        cues.showNext()
        cues.showPreceding()
        #expect(cues.pm.liveContent.mainText == "text x")
    }

    // MARK: A service

    /// Black of a service over a verse from the page of the Bible: the next
    /// verse followed.
    @Test func afterTheBlackOfAServiceTheServiceGoesOn() throws {
        let container = try memoryContainer(), context = container.mainContext
        let own = PresentationSlide(title: "a", content: "text a", order: 0), other = PresentationSlide(title: "b", content: "text b", order: 1)
        [own, other].forEach(context.insert)
        let schedule = try makeService([.blank, .text(title: "Anunț", content: "la 6", subtitle: "")], in: context), items = schedule.sortedItems.map(\.id)
        let cues = makeCues(context), row = [own.id, other.id]
        cues.show(.slide(own.id), among: row)
        #expect(cues.next == .slide(other.id))
        cues.show(schedule)
        #expect(cues.pm.isBlackScreen)
        #expect(cues.next == .service(schedule.id, .init(item: items[1])))
        #expect(cues.live == .service(schedule.id, .init(item: items[0])))
        // The slide is seen again; what follows is still the service.
        cues.pm.toggleBlack()
        #expect(cues.live == .slide(own.id))
        #expect(cues.next == .service(schedule.id, .init(item: items[1])))
        // Hidden and back: the black is over, and the service goes on after it.
        cues.toggleHidden()
        cues.toggleHidden()
        #expect(cues.pm.liveContent.mainText == "text a")
        #expect(cues.live == .slide(own.id))
        #expect(cues.next == .service(schedule.id, .init(item: items[1])))
        cues.show(.slide(own.id), among: row)
        #expect(cues.next == .slide(other.id))
    }

    /// The song of an item was deleted: "Show now" moved the service there and
    /// changed nothing on the screen.
    @Test func anItemWhoseContentIsGoneIsNotShown() throws {
        let container = try memoryContainer(), context = container.mainContext
        let one = try makeSong("Unu", hymn, in: context), two = try makeSong("Doi", hymn, in: context)
        let schedule = try makeService([.song(one, version: nil), .song(two, version: nil)], in: context), items = schedule.sortedItems.map(\.id)
        let cues = makeCues(context)
        cues.show(schedule)
        context.delete(two)
        try context.save()
        #expect(!cues.show(schedule, at: 1))
        #expect(cues.current == .service(schedule.id, .init(item: items[0])))
        #expect(cues.next == .service(schedule.id, .init(item: items[0], slide: 1)))
    }

    /// Chosen by its number, it was other words once a verse stood before it.
    @Test func aSlideChosenInAServiceIsFoundAgain() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = try makeSong("Unu", hymn, in: context), version = try #require(song.activeVersion)
        let schedule = try makeService([.song(song, version: nil)], in: context), item = schedule.sortedItems[0].id, cues = makeCues(context)
        cues.choose(.service(schedule.id, .init(item: item, slide: 1)))
        let new = SongSection(sectionKey: "verse9", type: "verse", label: "verse 9", order: -1)
        new.lines = [SongLine(text: "nou")]
        context.insert(new)
        new.version = version
        song.modifiedDate = .now.addingTimeInterval(5)
        try context.save()
        #expect(cues.next == .service(schedule.id, .init(item: item, slide: 2)))
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "refren")
    }

    /// The same service from a file while it runs: it went on from the number of
    /// the item.
    @Test func aServiceThatIsReplacedGoesOnFromItsItem() throws {
        let container = try memoryContainer(), context = container.mainContext
        let schedule = try makeService(["a", "b", "c"].map { .text(title: $0, content: "text \($0)", subtitle: "") }, in: context), cues = makeCues(context)
        let short = try SessionArchiveService.export(schedule)
        let first = ScheduleItem(title: "nou", itemType: "text", content: "text nou", order: -1)
        context.insert(first)
        first.schedule = schedule
        try context.save()
        cues.show(schedule, at: 2)
        #expect(cues.pm.liveContent.mainText == "text b")
        let result = try SessionArchiveService.importSession(short, context: context, policy: .replace)
        #expect(result.schedule.id == schedule.id)
        #expect(schedule.sortedItems.map(\.title) == ["a", "b", "c"])
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "text c")
    }

    /// The file has not the item that is on the screen: one that was shown came
    /// again.
    @Test func aServiceThatLostItsItemGoesOnAfterTheOnesBefore() throws {
        let container = try memoryContainer(), context = container.mainContext
        let schedule = try makeService(["a", "b", "c", "d"].map { .text(title: $0, content: "text \($0)", subtitle: "") }, in: context), cues = makeCues(context)
        cues.show(schedule, at: 2)
        #expect(cues.pm.liveContent.mainText == "text c")
        let gone = schedule.sortedItems[2], first = ScheduleItem(title: "x", itemType: "text", content: "text x", order: -1)
        context.insert(first)
        first.schedule = schedule
        try context.save()
        // Not by the runner: as a file does it.
        cues.runner.reorder(schedule, moving: [gone.id], context: context) { context.delete(gone); try? context.save() }
        #expect(cues.nextCue?.values.mainText == "text d")
        let left = schedule.sortedItems
        #expect(left.map(\.title) == ["x", "a", "b", "d"])
        context.delete(left[2])
        try context.save()
        #expect(cues.nextCue?.values.mainText == "text d")
    }

    @Test func aServiceThatWasEndedHasNoPlace() throws {
        let container = try memoryContainer(), context = container.mainContext
        let schedule = try makeService([.text(title: "a", content: "text a", subtitle: "")], in: context), cues = makeCues(context)
        cues.show(schedule)
        cues.runner.stop()
        #expect(cues.runner.place(in: schedule, context: context) == nil)
        #expect(cues.next == nil)
    }
}

// MARK: - The parts of a song

@MainActor
@Suite("The parts of a song and their keys")
struct SongPartTests {
    private func slides(_ parts: [(type: String, text: String)]) throws -> [SongSlide] {
        let container = try memoryContainer()
        let song = try makeSong("Unu", parts, in: container.mainContext)
        return withExtendedLifetime(container) { SongSlideCache.slides(for: song, version: song.activeVersion) }
    }

    @Test func eachPartIsThereOnceWithItsKey() throws {
        let slides = try slides([("verse", "a"), ("prechorus", "p"), ("chorus", "r"), ("verse", "b"), ("bridge", "g"), ("ending", "z")])
        #expect(slides.parts.map(\.key) == ["1", "P", "C", "2", "G", ""])
        #expect(slides.parts.count == Set(slides.parts.map(\.id)).count)
    }

    @Test func aKeyFindsWhereThePartIsSungNext() throws {
        let slides = try slides([("verse", "a"), ("chorus", "r"), ("verse", "b"), ("chorus", "s"), ("verse", "c")])
        #expect(slides.next(forKey: "c", after: nil) == 1)
        #expect(slides.next(forKey: "c", after: 1) == 3)
        #expect(slides.next(forKey: "c", after: 3) == 1, "it does not come any more: from the start")
        #expect(slides.next(forKey: "2", after: 4) == 2)
        #expect(slides.next(forKey: "9", after: nil) == nil)
        #expect(slides.next(forKey: "g", after: nil) == nil)
        #expect(slides.parts.filter { $0.key == "C" }.count == 2, "each chorus says the letter that goes through all of them")
    }
}

// MARK: - Verses on slides

@MainActor
@Suite("Bible — how a chapter is cut")
struct VerseCutTests {
    private func gospel(_ words: (Int) -> String = { "textul \($0)" }, in context: ModelContext) throws -> BibleChapter {
        let module = BibleModule(name: "Probă", abbreviation: "PRB" + UUID().uuidString.prefix(4), language: "ro", sourceFormat: "test")
        let book = BibleBook(name: "Luca", bookNumber: 42, testament: "NT", abbreviation: "Lc"), chapter = BibleChapter(chapterNumber: 2)
        context.insert(module)
        context.insert(book)
        book.module = module
        context.insert(chapter)
        chapter.book = book
        for number in 1...12 {
            let verse = BibleVerse(verseNumber: number, text: words(number))
            context.insert(verse)
            verse.chapter = chapter
        }
        try context.save()
        return chapter
    }

    private func anchor(_ source: CueSource?) throws -> BibleLiveAnchor {
        guard case .verses(let anchor)? = source else { throw CancellationError() }
        return anchor
    }

    @Test func aReadingEndsWhereItWasAskedTo() throws {
        let container = try memoryContainer(), context = container.mainContext, pm = makeTestManager()
        let chapter = try gospel(in: context)
        var slide = try anchor(pm.reading(from: 8, until: 12, in: chapter, block: 2)), seen = [slide.verseStart...slide.verseEnd]
        while let next = pm.verses(beside: slide, by: 1, in: context) {
            slide = next
            seen.append(slide.verseStart...slide.verseEnd)
        }
        #expect(seen == [8...9, 10...11, 12...12])
        #expect(pm.verses(beside: try anchor(pm.reading(from: 8, until: 9, in: chapter, block: 2)), by: 1, in: context) == nil)
    }

    /// The number of verses was changed while a slide waited.
    @Test func aWaitingSlideIsCutAnew() throws {
        let container = try memoryContainer(), context = container.mainContext, pm = makeTestManager()
        let chapter = try gospel(in: context), one = try anchor(pm.reading(from: 4, until: nil, in: chapter, block: 1))
        #expect(one.verseStart == 4 && one.verseEnd == 4)
        let three = try #require(pm.cutAnew(one, block: 3, in: context))
        #expect(three.verseStart == 4 && three.verseEnd == 6)
        let back = try #require(pm.cutAnew(three, block: 1, in: context))
        #expect(back.verseStart == 4 && back.verseEnd == 4)
    }

    /// Two readings of one chapter in a service, equally long.
    @Test func passagesOfTheSameLengthAreNotTakenForEachOther() throws {
        let container = try memoryContainer(), context = container.mainContext, pm = makeTestManager()
        let chapter = try gospel({ "\($0) " + String(repeating: "și s-a făcut seară și s-a făcut dimineață ", count: 30) }, in: context)
        func passage(_ numbers: ClosedRange<Int>) throws -> BiblePassage {
            try #require(BiblePassage(module: chapter.book?.module, book: chapter.book, chapter: chapter, verses: chapter.sortedVerses.filter { numbers.contains($0.verseNumber) }))
        }
        #expect(pm.slides(of: try passage(1...4)).map(\.firstNumber).first == 1)
        #expect(pm.slides(of: try passage(5...8)).map(\.firstNumber).first == 5)
        #expect(pm.slides(of: try passage(5...8)).map(\.lastNumber).last == 8)
    }

    /// A song came in between, and the letters were made larger: it goes on after
    /// the verses that were read, on whichever slide those are now.
    @Test func aReadingOfAServiceIsFoundAgainByItsVerses() throws {
        let container = try memoryContainer(), context = container.mainContext
        let chapter = try gospel({ "\($0) " + String(repeating: "și s-a făcut seară și s-a făcut dimineață ", count: 5) }, in: context)
        let passage = try #require(BiblePassage(module: chapter.book?.module, book: chapter.book, chapter: chapter, verses: chapter.sortedVerses))
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        let draft = try #require(SessionItemDraft.bible(passage)), reading = try #require(SessionService.append(draft, to: schedule, context: context))
        let song = try makeSong("Unu", [("verse", "unu")], in: context), cues = makeCues(context), pm = cues.pm
        try context.save()

        let before = pm.slides(of: passage)
        try #require(before.count > 2)
        cues.show(.service(schedule.id, .init(item: reading.id, slide: 1)))
        let read = before[1].lastNumber
        cues.show(.song(song.id, version: nil, slide: 0))
        pm.mainTextSize(in: "bible").wrappedValue *= 1.5
        let after = pm.slides(of: passage)
        #expect(after.count > before.count)
        let expected = try #require(after.firstIndex { $0.lastNumber > read })
        #expect(expected != 2, "or it could have been counted")
        #expect(cues.runner.following(in: schedule, context: context) == .init(item: reading.id, slide: expected))
    }

    /// Three verses were on the screen when it was set to one.
    @Test func behindALargerSlideNoVerseIsLeftOut() throws {
        let container = try memoryContainer(), context = container.mainContext, pm = makeTestManager()
        let chapter = try gospel(in: context)
        var live = try anchor(pm.reading(from: 1, until: nil, in: chapter, block: 3))
        #expect(live.verseEnd == 3)
        live.block = 2
        let next = try #require(pm.verses(beside: live, by: 1, in: context))
        #expect(next.verseStart == 4 && next.verseEnd == 5)
    }

    @Test func wordsThatDoNotFitAreSaidSo() throws {
        let container = try memoryContainer(), context = container.mainContext, pm = makeTestManager()
        let short = try gospel(in: context), long = try gospel({ _ in String(repeating: "și s-a făcut seară și s-a făcut dimineață ", count: 60) }, in: context)
        #expect(!pm.isTooLong(pm.reading(from: 1, until: nil, in: short, block: 1), in: context))
        let source = pm.reading(from: 1, until: nil, in: long, block: 0)
        #expect(pm.isTooLong(source, in: context))
        #expect(pm.holdsOneVerse(source, in: context))
        #expect(!pm.isTooLong(nil, in: context))
    }
}

// MARK: - Small parts of the pages

@MainActor
@Suite("Pages — rows, looks and windows")
struct PagePartTests {
    @Test func oneEditorWindowForASong() {
        let song = UUID()
        #expect(SongEditRequest(song: song) == SongEditRequest(song: song, section: "c1"))
        #expect(SongEditRequest(song: song).hashValue == SongEditRequest(song: song, section: "c1").hashValue)
        #expect(SongEditRequest(song: song) != SongEditRequest(song: UUID()))
        #expect(SongEditRequest() != SongEditRequest(), "two new songs are two")
    }

    @Test func theLooksOfTheAppAreThereAndCannotBeTakenForOnesOwn() {
        let pm = makeTestManager()
        #expect(pm.looks.count == PresentationManager.builtInLooks.count)
        #expect(Set(pm.looks.map(\.id)).count == pm.looks.count)
        let own = pm.saveCurrentAsTheme(named: "Al meu")
        #expect(pm.looks.first?.id == own.id)
        #expect(!pm.isBuiltIn(own.id))
        #expect(PresentationManager.builtInLooks.allSatisfy { pm.isBuiltIn($0.id) })
        #expect(!pm.themes.contains { pm.isBuiltIn($0.id) })
    }

    @Test func theNextServiceIsTheOneThatOpens() throws {
        let container = try memoryContainer(), context = container.mainContext
        #expect(SessionService.upcoming(in: context) == nil)
        func add(_ name: String, days: Double) { context.insert(ServiceSchedule(name: name, date: .now.addingTimeInterval(days * 86_400))) }
        add("trecut", days: -7)
        add("și mai demult", days: -14)
        try context.save()
        #expect(SessionService.upcoming(in: context)?.name == "trecut")
        add("peste două", days: 14)
        add("peste una", days: 7)
        try context.save()
        #expect(SessionService.upcoming(in: context)?.name == "peste una")
    }

    @Test func asCardsTheSameSongsStandUnderTheSameHeadings() async throws {
        let container = try memoryContainer(), context = container.mainContext
        for title in ["Aleluia", "Amin", "Azi", "Binecuvântat"] { _ = SongFactory.create(title: title, context: context) }
        try context.save()
        let index = SearchIndex(), list = SongListRows()
        index.configure(container: container)
        await index.rebuildNow()
        await list.update(.init(query: SongListQuery(), generation: 1, pinned: [], priority: SongPriorityRules()), index: index, presentCounts: [:], open: nil)
        func shape(_ columns: Int) -> [String] {
            list.cards(in: columns).map { row in
                switch row {
                case .header(let key): "# " + key
                case .songs(let songs): songs.map(\.title).joined(separator: ", ")
                }
            }
        }
        #expect(shape(2) == ["# A", "Aleluia, Amin", "Azi", "# B", "Binecuvântat"])
        #expect(shape(3) == ["# A", "Aleluia, Amin, Azi", "# B", "Binecuvântat"])
        #expect(list.count == 4)
    }

    /// "Open in Songs" takes away what hides the song. Words typed while the list
    /// was still being made were taken for that, and were gone again.
    @Test func wordsTypedAfterASongWasAskedForStay() async throws {
        let container = try memoryContainer(), context = container.mainContext
        let asked = SongFactory.create(title: "Aleluia", context: context)
        _ = SongFactory.create(title: "Binecuvântat", context: context)
        try context.save()
        let index = SearchIndex()
        index.configure(container: container)
        await index.rebuildNow()
        func inputs(_ text: String, by order: SongSortKey = .title) -> SongListRows.Inputs {
            var query = SongListQuery(text: text)
            query.sortKey = order
            return .init(query: query, generation: 1, pinned: [], priority: SongPriorityRules())
        }

        // Typed before: it goes.
        let before = SongListRows()
        before.reveal(asked.id, isAsked: true, in: SongListQuery(text: "binecuvantat"), index: index)
        await before.update(inputs("binecuvantat"), index: index, presentCounts: [:], open: asked.id)
        #expect(before.count == 1 && before.hiddenSerial == 1)
        await before.update(inputs(""), index: index, presentCounts: [:], open: asked.id)
        #expect(before.count == 2 && before.hiddenSerial == 1 && before.revealSerial == 1)

        // Typed since: it stays.
        let since = SongListRows()
        since.reveal(asked.id, isAsked: true, in: SongListQuery(), index: index)
        await since.update(inputs("binecuvantat"), index: index, presentCounts: [:], open: asked.id)
        #expect(since.count == 1 && since.hiddenSerial == 0)
        // The next one finds that song too, and begins with what it found first.
        await since.update(inputs("a"), index: index, presentCounts: [:], open: asked.id)
        #expect(since.place[asked.id] != nil && since.revealSerial == 0)
        // Another order is no search: the open song is brought back.
        await since.update(inputs("a", by: .author), index: index, presentCounts: [:], open: asked.id)
        #expect(since.revealSerial == 1)
    }

    /// Back to a song after a verse of the sermon is the same song. Each has a
    /// session of its own there: every song was an entry by itself.
    @Test func theHistoryOfADayHasEachThingOnce() throws {
        let container = try ModelContainer(for: PresentationEvent.self, SearchEvent.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container), start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        func song(_ key: String, _ minute: Double) {
            context.insert(PresentationEvent(timestamp: start + minute * 60, sessionID: UUID(), dwellSeconds: 9, contentType: "song", songKey: key, songTitle: key))
        }
        func verse(_ number: Int, _ minute: Double) {
            context.insert(PresentationEvent(timestamp: start + minute * 60, sessionID: UUID(), dwellSeconds: 9, contentType: "bible", translation: "VDC",
                                             bookNumber: 42, bookName: "Luca", chapter: 2, verseStart: number, verseEnd: number))
        }
        // A sermon of 50 minutes before the last song.
        song("a", 0); song("a", 1); verse(9, 2); verse(8, 3); song("a", 4); song("b", 54)
        song("c", 600)
        context.insert(PresentationEvent(timestamp: start + 90, sessionID: UUID(), dwellSeconds: 9, contentType: "custom", songTitle: "Anunț"))
        try context.save()
        let days = HistoryReader(context: context).occasions()
        #expect(days.map(\.start) == [start + 36_000, start])
        let items = try #require(days.last).items
        #expect(items.map(\.title) == ["a", "Anunț", "Luca 2", "b"])
        #expect(items.map(\.kind) == [.song, .text, .verses, .song])
        #expect(items.map(\.slides) == [3, 1, 2, 1])
        #expect(items[2].verses == 8...9)
    }
}
