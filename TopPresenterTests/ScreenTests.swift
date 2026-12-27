//
//  ScreenTests.swift
//  TopPresenterTests
//
//  The screens besides the Room: what a linked one draws, one that goes on by
//  itself, and who has which display.
//

import AppKit
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import TopPresenter

@MainActor
@Suite("Several screens")
struct ScreenTests {
    private func song(_ title: String = "Cântec", in context: ModelContext) -> Song {
        let song = Song(title: title)
        context.insert(song)
        song.verses = [SongVerse(label: "1", verseType: "verse", text: "Întâi", order: 0), SongVerse(label: "2", verseType: "verse", text: "Apoi", order: 1)]
        try? context.save()
        return song
    }

    @Test func aLinkedScreenShowsWhatTheRoomShowsInItsOwnLook() throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm, song = song(in: context)
        let stage = pm.screens.add(.stage), second = pm.screens.add(.room)
        cues.show(.song(song.id, version: nil, slide: 0))
        let shown = try #require(pm.screens.shown(on: stage))
        #expect(shown.slide?.mainText == "Întâi")
        #expect(shown.look.text.textAlignmentRaw == "leading")
        #expect(shown.look.showsChords)
        #expect(shown.look.withNext(shown.slide)?.nextText == "Apoi")
        #expect(pm.screens.shown(on: second)?.look.text == pm.outputLook.text)
        #expect(!pm.outputLook.showsChords, "the Room has the look it had")
    }

    /// It took the words of the slide once, before the verse or the date in them
    /// was read, and kept them.
    @Test func aSlideForOneScreenComesWithItsLiveData() async throws {
        let container = try memoryContainer(), context = container.mainContext, index = SearchIndex(), cues = makeCues(context, index: index), pm = cues.pm
        let slide = PresentationSlide(title: "", content: "Anul {{date:yyyy}}, ora {{time:HH}} \(UUID().uuidString)"), year = Date.now.formatted(.dateTime.year())
        context.insert(slide)
        try context.save()
        let screen = pm.screens.add(.foyer), foyer = screen.id
        cues.show(.slide(slide.id), on: foyer)
        #expect(pm.screens.own[foyer] == nil, "its words are on their way")
        for _ in 0 ..< 200 where pm.screens.own[foyer] == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(pm.screens.shown(on: screen)?.slide?.mainText.hasPrefix("Anul \(year), ora ") == true)

        // Taken back while it is on its way.
        let other = PresentationSlide(title: "", content: "{{date:yyyy}} \(UUID().uuidString)")
        context.insert(other)
        try context.save()
        cues.show(.slide(other.id), on: foyer)
        pm.screens.link(foyer)
        try await Task.sleep(for: .milliseconds(200))
        #expect(pm.screens.own[foyer] == nil)
        withExtendedLifetime(index) {}
    }

    /// The timer of the slide before it, and "Black" pressed meanwhile.
    @Test func whatIsOnItsWayToAScreen() async throws {
        let container = try memoryContainer(), context = container.mainContext, index = SearchIndex(), cues = makeCues(context, index: index), pm = cues.pm
        let slides = ["Unu", "Doi", "Azi {{date:yyyy}} \(UUID().uuidString)", "Mâine {{date:yyyy}} \(UUID().uuidString)"].map { PresentationSlide(title: "", content: $0) }
        slides.forEach(context.insert)
        try context.save()
        let screen = pm.screens.add(.foyer), foyer = screen.id, row = slides.prefix(2).map(\.id)
        cues.show(.slide(slides[0].id), on: foyer, among: row)
        #expect(pm.screens.own[foyer] != nil && !pm.screens.isWaiting(foyer))
        cues.show(.slide(slides[2].id), on: foyer)
        #expect(pm.screens.isWaiting(foyer))
        pm.screens.turn(foyer, isByItself: true)
        #expect(pm.screens.isWaiting(foyer), "the one that was chosen still comes")
        for _ in 0 ..< 200 where pm.screens.isWaiting(foyer) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(pm.screens.own[foyer]?.cue.source == .slide(slides[2].id))

        cues.show(.slide(slides[3].id), on: foyer)
        pm.screens.toggleBlack(foyer)
        #expect(!pm.screens.isWaiting(foyer))
        try await Task.sleep(for: .milliseconds(200))
        #expect(pm.screens.shown(on: screen)?.isBlack == true)
        #expect(pm.screens.own[foyer]?.cue.source == .slide(slides[2].id))
        withExtendedLifetime(index) {}
    }

    /// The next slide came by itself, and with it the light.
    @Test func aBlackScreenThatGoesOnByItselfStaysBlack() throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm
        let slides = ["Unu", "Doi"].map { PresentationSlide(title: "", content: $0) }
        slides.forEach(context.insert)
        try context.save()
        let screen = pm.screens.add(.foyer), foyer = screen.id
        cues.show(.slide(slides[0].id), on: foyer, among: slides.map(\.id))
        pm.screens.toggleBlack(foyer)
        pm.screens.toggleWords(foyer)
        pm.screens.turn(foyer, isByItself: true)
        #expect(pm.screens.own[foyer]?.slide.mainText == "Doi")
        #expect(pm.screens.shown(on: screen)?.isBlack == true && pm.screens.withoutWords.contains(foyer))
        pm.screens.turn(foyer)
        #expect(pm.screens.shown(on: screen)?.isBlack == false && !pm.screens.withoutWords.contains(foyer), "somebody pressed for this one")
        #expect(pm.screens.own[foyer]?.slide.mainText == "Unu", "after the last one it begins again")
    }

    /// It stood still at the end of its row when the first slide was gone.
    @Test func aRowWhoseFirstSlideWasDeletedGoesOn() throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm
        let slides = ["Unu", "Doi", "Trei"].map { PresentationSlide(title: "", content: $0) }
        slides.forEach(context.insert)
        try context.save()
        let foyer = pm.screens.add(.foyer).id
        cues.show(.slide(slides[0].id), on: foyer, among: slides.map(\.id))
        pm.screens.turn(foyer)
        pm.screens.turn(foyer)
        #expect(pm.screens.own[foyer]?.slide.mainText == "Trei")
        context.delete(slides[0])
        try context.save()
        pm.screens.turn(foyer, isByItself: true)
        #expect(pm.screens.own[foyer]?.slide.mainText == "Doi")
    }

    @Test func aSlideOfLiveDataAloneIsCalledByWhatWasRead() async throws {
        let index = SearchIndex(), context = SlideTokenContext(index: index, modelContext: nil), year = Date.now.formatted(.dateTime.year())
        let raw = FilledSlides.Words(title: "", subtitle: "", content: "{{date:yyyy}}"), titled = FilledSlides.Words(title: "Anul {{date:yyyy}}", subtitle: "", content: "Azi")
        #expect(FilledSlides.shared.name(titled, context: context) == "Anul", "until it was read")
        _ = FilledSlides.shared.name(raw, context: context)
        for _ in 0 ..< 200 where FilledSlides.shared.name(raw, context: context).isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(FilledSlides.shared.name(raw, context: context) == year)
        #expect(FilledSlides.shared.name(titled, context: context) == "Anul \(year)")
        #expect(FilledSlides.shared.name(.init(title: "", subtitle: "", content: "Azi: {{bible:Ioan 3:16}}"), context: context) == "Azi: Ioan 3:16")
        let line = FilledSlides.Words(title: "", subtitle: "", content: "Astăzi, {{date:yyyy}}\nAmin")
        #expect(FilledSlides.shared.name(line, context: context) == "Astăzi")
        for _ in 0 ..< 200 where FilledSlides.shared.name(line, context: context) == "Astăzi" { try await Task.sleep(for: .milliseconds(10)) }
        #expect(FilledSlides.shared.name(line, context: context) == "Astăzi, \(year)")
        #expect(FilledSlides.shared.name(line, context: nil) == "Astăzi")
        #expect(FilledSlides.shared.name(.init(title: "{{ora 10}}", subtitle: "", content: ""), context: context) == "{{ora 10}}", "as it is typed")
    }

    /// Drawn, and not only asked: opening the page read a slide that was not
    /// there.
    @Test func thePageOfTheScreensIsDrawn() throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm, song = song(in: context)
        func draw() {
            let page = ScreensPage().environment(pm).environment(cues).environment(AppState())
            let view = NSHostingView(rootView: page.frame(width: 900, height: 800))
            view.frame = NSRect(x: 0, y: 0, width: 900, height: 800)
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
        }
        draw()
        pm.screens.add(.stage)
        pm.screens.add(.foyer)
        let layer = pm.layers.add(Layer(.clock))
        pm.layers.set(layer.id, true, on: Layers.room)
        draw()
        cues.show(.song(song.id, version: nil, slide: 0))
        draw()
    }

    @Test func theStageKeepsItsWordsWhileTheRoomIsBlack() throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm, song = song(in: context)
        let stage = pm.screens.add(.stage), second = pm.screens.add(.room)
        cues.show(.song(song.id, version: nil, slide: 0))
        pm.toggleBlack()
        #expect(pm.screens.shown(on: stage)?.isBlack == false)
        #expect(pm.screens.shown(on: second)?.isBlack == true)
        pm.toggleBlack()
        cues.toggleHidden()
        #expect(pm.screens.shown(on: stage)?.slide?.mainText == "Întâi")
        #expect(pm.screens.shown(on: second)?.slide == nil)
        pm.screens.toggleBlack(stage.id)
        #expect(pm.screens.shown(on: stage)?.isBlack == true)
    }

    @Test func aScreenOnItsOwnLeavesTheServiceAlone() throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm
        let first = song(in: context), other = song("Altul", in: context), foyer = pm.screens.add(.foyer)
        cues.show(.song(first.id, version: nil, slide: 0))
        let next = cues.next
        cues.show(.song(other.id, version: nil, slide: 0), on: foyer.id)
        #expect(!pm.screens.isLinked(foyer.id))
        #expect(pm.screens.shown(on: foyer)?.slide?.reference == "Altul")
        #expect(pm.liveContent.reference == "Cântec")
        #expect(cues.next == next)
        pm.screens.turn(foyer.id)
        #expect(pm.screens.shown(on: foyer)?.slide?.mainText == "Apoi")
        pm.screens.turn(foyer.id)
        #expect(pm.screens.shown(on: foyer)?.slide?.mainText == "Întâi", "after the last one it begins again")
        pm.toggleBlack()
        #expect(pm.screens.shown(on: foyer)?.isBlack == false)
        pm.screens.link(foyer.id)
        #expect(pm.screens.shown(on: foyer)?.slide?.reference == "Cântec")
    }

    /// The look of a screen reaches people with the next slide, as that of the
    /// Room does.
    @Test func anotherLookWaitsForTheNextSlide() throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm, song = song(in: context)
        let screen = pm.screens.add(.room)
        cues.show(.song(song.id, version: nil, slide: 0))
        #expect(!pm.isOutOfDate)
        pm.screens.setLook(PresentationManager.stageLookID, for: "song", on: screen.id)
        #expect(pm.isOutOfDate)
        #expect(pm.screens.shown(on: screen)?.look.showsChords == false)
        pm.updateScreen()
        #expect(!pm.isOutOfDate)
        #expect(pm.screens.shown(on: screen)?.look.showsChords == true)
    }

    /// "Not connected" stood there with the cable in the display.
    @Test func aDisplayTheAppIsOnIsNotCalledUnplugged() {
        let displays = TestDisplays("laptop", "projector", "monitor"), pm = makeTestManager(displays: displays)
        let screen = pm.screens.add(.stage)
        pm.screens.change(screen.id) { $0.place = .display("monitor") }
        #expect(!pm.screens.isCovered(pm.screens.all[0]))
        // The window of the app was moved there.
        var isTold = false
        withObservationTracking { _ = pm.screens.isCovered(pm.screens.all[0]) } onChange: { MainActor.assumeIsolated { isTold = true } }
        displays.all = ["monitor", "laptop", "projector"].map(TestDisplays.display)
        pm.appWindowMoved()
        #expect(isTold, "the sign stayed when the window was moved away")
        #expect(pm.screens.isMissing(pm.screens.all[0]) && pm.screens.isCovered(pm.screens.all[0]))
        displays.unplug("monitor")
        pm.displaysChanged()
        #expect(pm.screens.isMissing(pm.screens.all[0]) && !pm.screens.isCovered(pm.screens.all[0]))
    }

    @Test func theRoomKeepsOffTheDisplaysOfOthers() {
        let displays = TestDisplays("laptop", "projector"), store = makeTestDefaults(), pm = makeTestManager(store, displays: displays)
        pm.displays.onChange = .ask
        pm.showBibleVerse(text: "La început", reference: "Geneza 1:1")
        let first = pm.screens.add(.stage)
        #expect(first.place == .nowhere && pm.screens.isInWindow(first.id), "the projector is that of the Room")
        displays.plug("monitor")
        pm.displaysChanged()
        pm.displays.prompt = nil
        pm.screens.change(first.id) { $0.place = .display("monitor") }
        #expect(pm.displays.target.id == "projector")
        #expect(pm.displays.all.map(\.id) == ["laptop", "projector"])
        // Unplugged and plugged in again it is the stage's: nobody is asked.
        displays.unplug("monitor")
        pm.displaysChanged()
        #expect(pm.screens.isMissing(pm.screens.all[0]))
        displays.plug("monitor")
        pm.displaysChanged()
        #expect(pm.displays.prompt == nil)
        #expect(!pm.screens.isMissing(pm.screens.all[0]))
        // Another screen takes it; the first gives it up.
        let second = pm.screens.add(.room)
        pm.screens.change(second.id) { $0.place = .display("monitor") }
        #expect(pm.screens.all.map(\.place) == [.nowhere, .display("monitor")])
        pm.screens.remove(second.id)
        #expect(pm.displays.target.id == "projector", "a display that is given back is not a new one")
        #expect(pm.displays.prompt == nil)
        // Kept over a start.
        #expect(makeTestManager(store, displays: displays).screens.all.map(\.name) == [first.name])
    }

    @Test func aSecondOneOfAKindHasAnotherName() {
        let pm = makeTestManager()
        #expect(Set([pm.screens.add(.stage), pm.screens.add(.stage), pm.screens.add(.stage)].map(\.name)).count == 3)
    }

    // MARK: - In windows of their own

    private func pictures(closed: @escaping (UUID) -> Void = { _ in }, content: @escaping (UUID, PicturePointer?) -> NSView = { _, _ in NSView() }) -> ScreenWindows {
        ScreenWindows(content: content, closed: closed, desk: { .main })
    }
    private func panel(of id: UUID) -> PicturePanel? {
        NSApplication.shared.windows.lazy.compactMap { $0 as? PicturePanel }.first { $0.identifier?.rawValue == "picture-\(id.uuidString)" && $0.isVisible }
    }
    private func forget(_ id: UUID) { UserDefaults.standard.removeObject(forKey: "NSWindow Frame picture-\(id.uuidString)") }

    /// One that is gone closes, and by its own button it is not opened again.
    @Test func windowsFollowTheList() throws {
        var closed: [UUID] = []
        let windows = pictures(closed: { closed.append($0) }), id = UUID()
        defer { windows.arrange([]); forget(id) }
        windows.arrange([.init(id: id, name: "Stage", size: CGSize(width: 1920, height: 1080), staysOnTop: true)])
        let window = try #require(panel(of: id))
        #expect(!window.isKeyWindow)
        #expect(window.level.rawValue > OutputWindow.Level.alwaysOnTop.windowLevel.rawValue, "over the output too")
        windows.arrange([.init(id: id, name: "Stage", size: CGSize(width: 1920, height: 1080), staysOnTop: false)])
        #expect(window.level == .normal)
        #expect(window.delegate?.windowShouldClose?(window) == true)
        #expect(closed == [id])
        window.close()
        windows.arrange([])
        #expect(panel(of: id) == nil)
        #expect(closed == [id], "one that is taken away was not closed by anybody")
    }

    /// A hosting view takes the smallest size away from the window whose content
    /// it is. One was dragged to two points, and that was kept for the next start.
    @Test(arguments: [CGSize(width: 1920, height: 1080), CGSize(width: 1080, height: 1920)])
    func aWindowKeepsTheShapeOfItsPicture(size: CGSize) async throws {
        let id = UUID(), key = "NSWindow Frame picture-\(id.uuidString)"
        UserDefaults.standard.set("420 500 2 57 0 0 2048 1255 ", forKey: key)
        let windows = pictures(content: { _, _ in
            let view = NSHostingView(rootView: Color.black)
            view.sizingOptions = []
            return view
        })
        defer { windows.arrange([]); forget(id) }
        windows.arrange([.init(id: id, name: "Foyer", size: size, staysOnTop: true)])
        let window = try #require(panel(of: id))
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        #expect(min(window.contentMinSize.width, window.contentMinSize.height) == 120)
        let shown = try #require(window.contentView?.frame.size)
        #expect(min(shown.width, shown.height) >= 119)
        #expect(abs(shown.width / shown.height - size.width / size.height) < 0.02)
        #expect(window.contentView?.subviews.first?.frame == window.contentView?.bounds, "the picture fills it")
        // The projector was changed for one of another shape.
        windows.arrange([.init(id: id, name: "Foyer", size: CGSize(width: 1024, height: 768), staysOnTop: true)])
        #expect(abs(window.frame.width / window.frame.height - 4.0 / 3) < 0.02)
    }

    /// Side by side, and not one over the other.
    @Test func newOnesDoNotCoverEachOther() throws {
        let ids = [UUID(), UUID()], windows = pictures()
        defer { windows.arrange([]); ids.forEach(forget) }
        windows.arrange([.init(id: ids[0], name: "Wide", size: CGSize(width: 1920, height: 1080), staysOnTop: true),
                         .init(id: ids[1], name: "Upright", size: CGSize(width: 1080, height: 1920), staysOnTop: true)])
        let frames = try ids.map { try #require(panel(of: $0)).frame }
        #expect(!frames[0].intersects(frames[1]))
        #expect(frames[0].height == frames[1].height)
    }

    /// A screen "in a window" of an earlier version is one that is on no display
    /// and has a window, as it had: not over everything.
    @Test func screensOfEarlierVersionsKeepTheirWindow() throws {
        let store = makeTestDefaults(), old = OutputScreen(name: "Foyer", place: .window)
        store.set(try JSONEncoder().encode([old]), forKey: "pm_screens")
        let screens = makeTestManager(store).screens
        #expect(screens.all.map(\.place) == [.nowhere])
        #expect(screens.isInWindow(old.id) && !screens.staysOnTop(old.id))
        #expect(screens.isShowing(screens.all[0]) == false, "nothing is live")
        // And over the next start.
        screens.setInWindow(old.id, false)
        #expect(!makeTestManager(store).screens.isInWindow(old.id))
    }

    /// Any of them has a window besides its display, the Room and the stream too.
    @Test func everyPictureCanHaveAWindow() {
        let pm = makeTestManager(), stream = pm.screens.addStream(.tall)
        #expect(pm.screens.pictures == [Layers.room, stream.id])
        pm.screens.setInWindow(Layers.room, true)
        pm.screens.setInWindow(stream.id, true)
        #expect(pm.screens.staysOnTop(stream.id))
        pm.screens.setStaysOnTop(stream.id, false)
        #expect(pm.screens.staysOnTop(Layers.room) && !pm.screens.staysOnTop(stream.id))
        pm.screens.windowWasClosed(stream.id)
        #expect(!pm.screens.isInWindow(stream.id) && pm.screens.isInWindow(Layers.room))
        // As it was left, when it is opened again.
        pm.screens.setInWindow(stream.id, true)
        #expect(!pm.screens.staysOnTop(stream.id))
        pm.screens.remove(stream.id)
        #expect(!pm.screens.isInWindow(stream.id))
    }

    // MARK: - Where the slides lie

    @Test func inAWindowNoDisplayIsCovered() {
        let pm = makeTestManager(displays: TestDisplays("laptop"))
        #expect(!pm.hasScreen, "there is only the display the app is on")
        pm.position = .window
        #expect(pm.hasScreen && pm.screens.isInWindow(Layers.room))
        #expect(!pm.screens.staysOnTop(Layers.room), "a window like others, to be shared in a call")
        pm.showBibleVerse(text: "La început", reference: "Geneza 1:1")
        #expect(pm.isSeen && !pm.isPutAway)
        // Its own button takes the slides off, and they come back into it.
        pm.screens.windowWasClosed(Layers.room)
        #expect(!pm.isSeen && !pm.screens.isInWindow(Layers.room))
        pm.answer(.move)
        #expect(pm.isSeen && pm.screens.isInWindow(Layers.room))
        pm.position = .alwaysOnTop
        #expect(!pm.screens.isInWindow(Layers.room))
    }

    /// The slides are on none of the displays: nobody is asked where to put them.
    @Test func inAWindowAProjectorCanGo() {
        let displays = TestDisplays("laptop", "projector"), pm = makeTestManager(displays: displays)
        pm.displays.onChange = .ask
        pm.position = .window
        pm.showBibleVerse(text: "La început", reference: "Geneza 1:1")
        displays.unplug("projector")
        pm.displaysChanged()
        #expect(pm.displays.prompt == nil)
        #expect(pm.isSeen && pm.screens.isInWindow(Layers.room))
        displays.plug("another")
        pm.displaysChanged()
        #expect(pm.displays.prompt == nil)
        // From there onto the display that is there now.
        pm.position = .alwaysOnTop
        #expect(pm.displays.target.id == "another" && pm.isSeen)
    }

    /// Closed with nothing on it, it is there again when it is asked for, and the
    /// other positions are not left empty either.
    @Test func aWindowThatWasClosedComesBack() {
        let store = makeTestDefaults(), displays = TestDisplays("laptop", "projector"), pm = makeTestManager(store, displays: displays)
        pm.position = .window
        #expect(pm.screens.isInWindow(Layers.room), "before the first slide")
        pm.screens.windowWasClosed(Layers.room)
        #expect(!pm.screens.isInWindow(Layers.room))
        pm.position = .window
        #expect(pm.screens.isInWindow(Layers.room), "chosen again")
        pm.hideOutputNow()
        #expect(!pm.screens.isInWindow(Layers.room))
        pm.answer(.move)
        #expect(pm.screens.isInWindow(Layers.room), "put on the screen")
        // What the operator took off stays off, whatever is chosen meanwhile.
        pm.showBibleVerse(text: "La început", reference: "Geneza 1:1")
        pm.hideOutputNow()
        pm.position = .alwaysOnTop
        pm.position = .window
        #expect(pm.isPutAway && !pm.screens.isInWindow(Layers.room))
        // Nor is it seen in the window it had besides.
        pm.position = .alwaysOnTop
        pm.screens.setInWindow(Layers.room, true)
        pm.position = .window
        #expect(pm.isPutAway && !pm.screens.isInWindow(Layers.room))
    }

    /// The Room goes into a window: a screen that lay under the slides of
    /// PowerPoint jumped in front of them.
    @Test func inAWindowTheOtherScreensStayAsTheyLay() {
        let store = makeTestDefaults(), pm = makeTestManager(store, displays: TestDisplays("laptop", "projector")), window = NSWindow()
        window.isReleasedWhenClosed = false
        pm.position = .behindDesktop
        pm.window.lay(window)
        let level = window.level
        #expect(level.rawValue < 0)
        pm.position = .window
        pm.window.lay(window)
        #expect(window.level == level)
        // After a start too.
        window.level = .normal
        makeTestManager(store).window.lay(window)
        #expect(window.level == level)
    }

    /// Every display has a menu bar of its own, and it lay over the slides.
    @Test func overTheMenuBar() {
        for level in [OutputWindow.Level.alwaysOnTop, .floating] { #expect(level.windowLevel > .mainMenu) }
    }

    /// The projector went, and the slides are to go on without it.
    @Test func inAWindowTheSlidesGoOnWithoutTheProjector() {
        let displays = TestDisplays("laptop", "projector"), pm = makeTestManager(displays: displays)
        pm.displays.onChange = .ask
        pm.showBibleVerse(text: "La început", reference: "Geneza 1:1")
        displays.unplug("projector")
        pm.displaysChanged()
        pm.answer(.leave)
        #expect(pm.isPutAway)
        pm.position = .window
        #expect(!pm.isPutAway && pm.isSeen && pm.screens.isInWindow(Layers.room))
    }

    /// The Room covers no display then, and its window is not one of those that
    /// are closed without a word.
    @Test func inAWindowTheProjectorIsFree() {
        let pm = makeTestManager(displays: TestDisplays("laptop", "projector"))
        #expect(pm.displays.free.isEmpty)
        #expect(pm.screens.picturesToChoose.first == Layers.room)
        pm.position = .window
        #expect(pm.displays.free.map(\.id) == ["projector"])
        #expect(!pm.screens.picturesToChoose.contains(Layers.room))
        #expect(pm.screens.add(.stage).display == "projector")
        #expect(pm.screens.isInWindow(Layers.room))
    }

    @Test func thePositionIsKept() {
        let store = makeTestDefaults(), pm = makeTestManager(store)
        for position in OutputWindow.Level.allCases {
            pm.position = position
            #expect(makeTestManager(store).position == position)
        }
        pm.position = .alwaysOnTop
    }

    /// The window of its slides, not the one it is worked in, which leaves the
    /// menu bar free.
    @Test func onlySlidesOnTheWholeDisplayAreInFront() {
        let display = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
        let work = SlideShows.Show(window: 1, level: 0, frame: CGRect(x: 1440, y: 25, width: 1920, height: 1055)), elsewhere = SlideShows.Show(window: 2, level: 0, frame: CGRect(x: 0, y: 0, width: 1440, height: 900))
        let slides = SlideShows.Show(window: 3, level: 0, frame: display)
        #expect(SlideShows.over(display, among: [work, elsewhere]) == nil)
        #expect(SlideShows.over(display, among: [work, elsewhere, slides]) == slides)
        #expect(SlideShows.over(.zero, among: [slides]) == nil)
    }
}
