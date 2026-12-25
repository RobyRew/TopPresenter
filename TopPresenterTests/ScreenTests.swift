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

    @Test func theRoomKeepsOffTheDisplaysOfOthers() {
        let displays = TestDisplays("laptop", "projector"), store = makeTestDefaults(), pm = makeTestManager(store, displays: displays)
        pm.displays.onChange = .ask
        pm.showBibleVerse(text: "La început", reference: "Geneza 1:1")
        let first = pm.screens.add(.stage)
        #expect(first.place == .window, "the projector is that of the Room")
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

    /// Ids of the window list: one that is gone closes, and the red button says
    /// that it is nowhere now.
    @Test func windowsFollowTheList() throws {
        var closed: [OutputScreen.ID] = []
        let windows = ScreenWindows { _ in NSView() } closed: { closed.append($0) }
        func open(_ screen: OutputScreen) -> NSWindow? { NSApplication.shared.windows.first { $0.identifier?.rawValue == "screen-\(screen.id.uuidString)" && $0.isVisible } }
        var screen = OutputScreen(name: "Stage", place: .window)
        windows.arrange([screen], on: [], level: .normal)
        let window = try #require(open(screen))
        #expect(!window.isKeyWindow)
        #expect(window.delegate?.windowShouldClose?(window) == true)
        #expect(closed == [screen.id])
        window.close()
        screen.place = .display("away")
        windows.arrange([screen], on: [], level: .normal)
        #expect(open(screen) == nil)
        windows.arrange([], on: [], level: .normal)
    }

    /// A hosting view takes the smallest size away from the window whose content
    /// it is. One was dragged to two points, and that was kept for the next start.
    @Test func aWindowIsNeverTooSmallToBeFound() async throws {
        let screen = OutputScreen(name: "Foyer", place: .window), name = "NSWindow Frame screen-\(screen.id.uuidString)"
        UserDefaults.standard.set("420 500 2 57 0 0 2048 1255 ", forKey: name)
        defer { UserDefaults.standard.removeObject(forKey: name) }
        let windows = ScreenWindows { _ in
            let view = NSHostingView(rootView: Color.black)
            view.sizingOptions = []
            return view
        } closed: { _ in }
        windows.arrange([screen], on: [], level: .normal)
        let window = try #require(NSApplication.shared.windows.first { $0.identifier?.rawValue == "screen-\(screen.id.uuidString)" })
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.contentMinSize == NSSize(width: 320, height: 180))
        let size = try #require(window.contentView?.frame.size)
        #expect(size.width >= 320 && size.height >= 180)
        #expect(window.contentView?.subviews.first?.frame == window.contentView?.bounds, "the picture fills it")
        windows.arrange([], on: [], level: .normal)
    }
}
