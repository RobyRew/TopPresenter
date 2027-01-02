//
//  OutputTests.swift
//  TopPresenterTests
//
//  The output: its display, black, freeze and clear, what is asked of it
//  meanwhile, and the themes that come from somebody else.
//

import AppKit
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import TopPresenter

// MARK: - The display

@MainActor
@Suite("Output — displays that come and go")
struct OutputDisplayTests {
    /// Something on the output, on a projector beside the operator's laptop.
    /// Slides are cut and drawn for the screen people look at. Without one they
    /// were made for the laptop, and stood differently on the projector.
    @Test func withoutAScreenTheSlidesAreForTheLastOne() {
        let displays = TestDisplays("laptop"), store = makeTestDefaults()
        #expect(makeTestManager(store, displays: displays).displays.picture.frame.size == CGSize(width: 1920, height: 1080))
        displays.all.append(OutputDisplay(id: "projector", frame: CGRect(x: 0, y: 0, width: 1024, height: 768)))
        let pm = makeTestManager(store, displays: displays)
        pm.displaysChanged()
        #expect(pm.displays.picture.frame.size == CGSize(width: 1024, height: 768))
        displays.unplug("projector")
        pm.displaysChanged()
        #expect(pm.displays.picture.frame.size == CGSize(width: 1024, height: 768))
        #expect(!pm.isSeen)
        #expect(makeTestManager(store, displays: displays).displays.picture.aspectRatio == 1024.0 / 768)
        pm.chosenDisplay = "laptop"
        #expect(pm.displays.picture.frame.size == CGSize(width: 320, height: 180), "it is the screen now")
        #expect(pm.isSeen)
    }

    /// macOS kept a sidebar of 140 points, and sets it again whatever the
    /// narrowest one is.
    @Test func aSidebarThatIsTooNarrowIsForgotten() {
        let store = makeTestDefaults()
        func name(_ window: Int) -> String { "NSSplitView Subview Frames main-control-AppWindow-\(window), SidebarNavigationSplitView" }
        store.set(["0.000000, 0.000000, 140.000000, 900.000000, NO, NO", "141.000000, 0.000000, 1259.000000, 900.000000, NO, NO"], forKey: name(1))
        store.set(["0.000000, 0.000000, 240.000000, 900.000000, NO, NO", "241.000000, 0.000000, 1159.000000, 900.000000, NO, NO"], forKey: name(2))
        SavedSidebar.dropNarrow(in: store)
        #expect(store.object(forKey: name(1)) == nil)
        #expect(store.object(forKey: name(2)) != nil)
    }

    private func live(_ action: OutputDisplays.ChangeAction) -> (PresentationManager, TestDisplays) {
        let displays = TestDisplays("laptop", "projector"), pm = makeTestManager(displays: displays)
        pm.displays.onChange = action
        pm.showBibleVerse(text: "La început", reference: "Geneza 1:1")
        return (pm, displays)
    }

    private func change(_ pm: PresentationManager, _ displays: TestDisplays, _ edit: (TestDisplays) -> Void) {
        edit(displays)
        pm.displaysChanged()
        // One change is announced several times.
        pm.displaysChanged()
    }

    /// Return shows the next slide, and the question comes by itself: a Return
    /// meant for the slide must not move the output.
    @Test func returnMovesNothingInTheQuestionAboutADisplay() async throws {
        func answer(_ pm: PresentationManager) async throws -> String {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.alphaValue = 0
            window.contentView = NSHostingView(rootView: Color.clear.frame(width: 500, height: 400).modifier(ScreenChangeAlert()).environment(pm))
            window.orderBack(nil)
            defer { window.close() }
            // On a busy Mac the keys came after more than five seconds.
            let end = Date.now.addingTimeInterval(20)
            while window.attachedSheet == nil, Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
            func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
            let sheet = try #require(window.attachedSheet)
            // The keys come a moment after the sheet is there, to these buttons
            // or to others in their place.
            var all = buttons(try #require(sheet.contentView))
            while !all.contains(where: { $0.keyEquivalent == "\r" }), Date.now < end {
                try await Task.sleep(for: .milliseconds(20))
                all = sheet.contentView.map(buttons) ?? []
            }
            let pressed = all.first { $0.keyEquivalent == "\r" }?.title
            pm.displays.prompt = nil
            while window.attachedSheet != nil, Date.now < end { try await Task.sleep(for: .milliseconds(20)) }
            return try #require(pressed, "\(all.map(\.title))")
        }
        let leave = String(localized: "Lasă cum e", comment: "Alert button"), stayHidden = String(localized: "Lasă ascuns", comment: "Alert button")
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.plug("television") }
        #expect(try await answer(pm) == leave)
        let (other, some) = live(.ask)
        change(other, some) { $0.unplug("projector") }
        #expect(try await answer(other) == stayHidden)
        change(other, some) { $0.plug("projector") }
        #expect(other.displays.isNowhere)
        #expect(try await answer(other) == String(localized: "Mută prezentarea acolo", comment: "Alert button"), "back on its display")
    }

    @Test func itIsTheExternalOneUnlessAnotherIsChosen() {
        let displays = TestDisplays("laptop", "projector"), store = makeTestDefaults(), pm = makeTestManager(store, displays: displays)
        #expect(pm.displays.target.id == "projector")
        #expect(!pm.displays.targetIsOperators)
        pm.chosenDisplay = "laptop"
        #expect(pm.displays.target.id == "laptop")
        #expect(pm.displays.targetIsOperators)

        // Kept over a start, and while the display is away.
        pm.chosenDisplay = "projector"
        let later = makeTestManager(store, displays: TestDisplays("laptop"))
        #expect(later.chosenDisplay == "projector")
        #expect(later.displays.target.id == "laptop")
        #expect(later.displays.targetIsOperators, "one display is always the operator's own")
    }

    @Test func whatToDoIsKept() {
        let store = makeTestDefaults()
        makeTestManager(store).displays.onChange = .goBlack
        #expect(makeTestManager(store).displays.onChange == .goBlack)
        makeTestManager(store).displays.onChange = .moveToAvailable
        #expect(makeTestManager(store).displays.onChange == .moveToAvailable)
    }

    /// Moved to the laptop before asking, the output covered the app and the
    /// question itself.
    @Test func askedWhenItsDisplayGoesAndHiddenUntilThen() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.unplug("projector") }
        #expect(pm.displays.prompt == .lost)
        #expect(pm.isPutAway)
        #expect(pm.liveContent.mainText == "La început")

        pm.answer(.move)
        #expect(pm.displays.prompt == nil)
        #expect(!pm.isPutAway)
        #expect(pm.displays.isPlaced)
    }

    @Test func theOtherAnswers() {
        let (left, laptop) = live(.ask)
        change(left, laptop) { $0.unplug("projector") }
        left.answer(.leave)
        #expect(left.isPutAway)
        #expect(left.liveContent.isLive)

        let (black, one) = live(.ask)
        change(black, one) { $0.unplug("projector") }
        black.answer(.black)
        #expect(black.isBlackScreen)
        #expect(black.isPutAway, "black on the only display left covers the app")
    }

    /// In the menu bar of macOS it stands beside the picture while the question
    /// is in a window behind another program: it filled the laptop.
    @Test func showAgainIsNoAnswerToWhere() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.unplug("projector") }
        #expect(!pm.showAgain())
        #expect(pm.displays.prompt == .lost && pm.isPutAway && pm.displays.hasNone)
        pm.answer(.leave)
        #expect(pm.showAgain())
        #expect(pm.displays.hasNone && OutputState(pm) == .noScreen)
    }

    /// Into a window and back, and the display the app is on was taken for the
    /// one the slides had been on.
    @Test func aDetourOverAWindowKeepsTheProjector() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.unplug("projector") }
        pm.answer(.leave)
        pm.position = .window
        pm.position = .alwaysOnTop
        change(pm, displays) { $0.plug("projector") }
        #expect(pm.displays.prompt == .found("projector") && pm.displays.isNowhere)
        #expect(OutputState(pm) == .putAway, "nobody sees it until that is answered")
        pm.answer(.leave)
        #expect(pm.displays.target.id == "projector")
        #expect(pm.showAgain() && pm.isSeen && pm.displays.isPlaced)
    }

    @Test func anotherProjectorInItsPlaceIsAskedAbout() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.unplug("projector") }
        pm.answer(.leave)
        change(pm, displays) { $0.plug("beamer") }
        #expect(pm.displays.prompt == .found("beamer"))
        pm.answer(.move)
        #expect(pm.displays.target.id == "beamer" && pm.isSeen)
    }

    /// "Black is on" stood there, and nothing to bring it back.
    @Test func blackThatWasTakenOffComesBack() {
        let (pm, _) = live(.ask)
        pm.toggleBlack()
        #expect(OutputState(pm) == .black)
        pm.hideOutputNow()
        #expect(OutputState(pm) == .putAway)
        #expect(pm.showAgain() && OutputState(pm) == .black)
    }

    /// The background alone, or an empty window: it is to be had again too.
    @Test func takenOffWithNothingOnIt() {
        let pm = makeTestManager(displays: TestDisplays("laptop", "projector"))
        pm.hideOutputNow()
        #expect(pm.isAway && !pm.isPutAway)
        #expect(pm.showAgain() && !pm.isAway)
        pm.hideOutputNow()
        pm.showCustomText(text: "Unu", title: "Unu")
        #expect(!pm.isAway)
    }

    @Test func withoutAsking() {
        let (moved, one) = live(.moveToAvailable)
        change(moved, one) { $0.unplug("projector") }
        #expect(moved.displays.prompt == nil)
        #expect(!moved.isPutAway)
        #expect(moved.displays.target.id == "laptop")

        let (black, two) = live(.goBlack)
        change(black, two) { $0.unplug("projector") }
        #expect(black.isBlackScreen)
        #expect(black.isPutAway)
        #expect(black.displays.prompt == nil)
    }

    @Test func withNothingOnTheOutputNobodyIsAsked() {
        let displays = TestDisplays("laptop", "projector"), pm = makeTestManager(displays: displays)
        pm.displays.onChange = .ask
        change(pm, displays) { $0.unplug("projector") }
        #expect(pm.displays.prompt == nil)
        change(pm, displays) { $0.plug("projector") }
        #expect(pm.displays.prompt == nil)
        #expect(pm.displays.target.id == "projector")
    }

    @Test func anotherDisplayDoesNotTakeTheOutputAway() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.plug("television") }
        #expect(pm.displays.prompt == .found("television"))
        #expect(pm.displays.target.id == "projector")
        pm.answer(.leave)
        change(pm, displays) { _ in }
        #expect(pm.displays.prompt == nil, "asked once")
        #expect(pm.displays.target.id == "projector")
    }

    @Test func itGoesToTheNewDisplayWhenToldTo() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.plug("television") }
        pm.answer(.move)
        #expect(pm.displays.target.id == "television")
        #expect(pm.displays.isPlaced)
    }

    @Test func theQuestionGoesWithTheDisplayItIsAbout() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.plug("television") }
        change(pm, displays) { $0.unplug("television") }
        #expect(pm.displays.prompt == nil)
        #expect(pm.displays.target.id == "projector")
    }

    /// A projector that lost its cable for a moment.
    @Test func itsOwnDisplayTakesItBack() {
        let (pm, displays) = live(.goBlack)
        change(pm, displays) { $0.unplug("projector") }
        change(pm, displays) { $0.plug("projector") }
        #expect(pm.displays.target.id == "projector")
        #expect(!pm.isPutAway)
        #expect(pm.isBlackScreen)
    }

    /// The service went to a second screen that was connected, and the desktop
    /// was on the first one.
    @Test func aSecondProjectorDoesNotTakeTheOutputFromTheFirst() {
        let (pm, displays) = live(.moveToAvailable)
        change(pm, displays) { $0.plug("television") }
        #expect(pm.displays.target.id == "projector")
        #expect(pm.displays.prompt == nil)

        // From the operator's own display any projector takes it.
        change(pm, displays) { $0.unplug("projector") }
        #expect(pm.displays.target.id == "television")
        change(pm, displays) { $0.unplug("television") }
        #expect(pm.displays.target.id == "laptop")
        change(pm, displays) { $0.plug("beamer") }
        #expect(pm.displays.target.id == "beamer")
        #expect(!pm.isPutAway)
    }

    /// macOS says that displays changed for their order too.
    @Test func anotherOrderIsNoNewDisplay() {
        let displays = TestDisplays("laptop", "projector", "television"), pm = makeTestManager(displays: displays)
        pm.displays.onChange = .ask
        pm.showCustomText(text: "Unu", title: "Unu")
        #expect(pm.displays.target.id == "television")
        change(pm, displays) { $0.all.swapAt(1, 2) }
        #expect(pm.displays.prompt == nil)
        #expect(pm.displays.target.id == "television")
        #expect(pm.displays.isPlaced)
    }

    /// Hidden with ⌘⎋, it came back over the app with the next cable.
    @Test func whatTheOperatorHidStaysHidden() {
        let (pm, displays) = live(.moveToAvailable)
        pm.hideOutputNow()
        #expect(pm.isPutAway)
        change(pm, displays) { $0.unplug("projector") }
        #expect(pm.isPutAway)
        change(pm, displays) { $0.plug("projector") }
        #expect(pm.isPutAway)
        #expect(pm.liveContent.isLive)
        pm.showCustomText(text: "Doi", title: "Doi")
        #expect(!pm.isPutAway)
    }

    /// "Move" was pressed, and the output stayed away.
    @Test func sayingWhereShowsWhatWasHidden() {
        let (pm, displays) = live(.ask)
        pm.hideOutputNow()
        pm.chosenDisplay = "projector"
        #expect(!pm.isPutAway)
        change(pm, displays) { $0.unplug("projector") }
        pm.hideOutputNow()
        pm.answer(.move)
        #expect(!pm.isPutAway)
        pm.hideOutputNow()
        pm.chosenDisplay = "laptop"
        #expect(pm.isPutAway, "over the app it comes when something is shown")
    }

    /// The projector was switched on after the first song, or while nothing was
    /// shown: the output stayed on the laptop.
    @Test func aProjectorThatComesLaterTakesItFromTheLaptop() {
        let displays = TestDisplays("laptop"), pm = makeTestManager(displays: displays)
        pm.displays.onChange = .moveToAvailable
        pm.showCustomText(text: "Unu", title: "Unu")
        change(pm, displays) { $0.plug("projector") }
        #expect(pm.displays.target.id == "projector")
        #expect(!pm.isPutAway)

        change(pm, displays) { $0.unplug("projector") }
        pm.clearOutput()
        pm.showCustomText(text: "Doi", title: "Doi")
        #expect(pm.displays.target.id == "laptop")
        change(pm, displays) { $0.plug("beamer") }
        #expect(pm.displays.target.id == "beamer")
    }

    /// A slide was shown on the laptop alone, then the projector was connected:
    /// held on the display of the app, the next one covered that.
    @Test func theFirstProjectorIsForTheOutputWithoutAsking() {
        for action in OutputDisplays.ChangeAction.allCases {
            let displays = TestDisplays("laptop"), pm = makeTestManager(displays: displays)
            pm.displays.onChange = action
            pm.showCustomText(text: "Unu", title: "Unu")
            #expect(!pm.isSeen)
            change(pm, displays) { $0.plug("projector") }
            #expect(pm.displays.prompt == nil)
            #expect(pm.displays.target.id == "projector")
            #expect(pm.displays.isPlaced)
            #expect(pm.isSeen)
        }
    }

    /// Hiding the words moved the background to the other display, and the words
    /// came back there.
    @Test func hidingTheWordsKeepsTheDisplay() {
        let (pm, displays) = live(.ask)
        change(pm, displays) { $0.plug("television") }
        pm.answer(.leave)
        pm.clearOutput()
        #expect(pm.displays.target.id == "projector")
        #expect(pm.showHidden())
        #expect(pm.displays.target.id == "projector")
        pm.clearOutput()
        change(pm, displays) { $0.unplug("projector") }
        #expect(pm.displays.target.id == "television")
        pm.chosenDisplay = "laptop"
        #expect(pm.displays.target.id == "laptop")
    }

    /// ⇧⌘P on a laptop alone allowed the output to cover the app from then on.
    @Test func showingAgainWithoutAProjectorCoversNothing() {
        let displays = TestDisplays("laptop"), pm = makeTestManager(displays: displays)
        pm.answer(.move)
        pm.showCustomText(text: "Unu", title: "Unu")
        #expect(pm.displays.hasNone)
        pm.hideOutputNow()
        #expect(pm.isPutAway)
        pm.answer(.move)
        #expect(!pm.isPutAway)
        #expect(pm.displays.hasNone)
        change(pm, displays) { $0.plug("projector") }
        #expect(pm.isSeen)
        #expect(pm.displays.target.id == "projector")
    }

    /// Held on the laptop since the cable came out, the next slides covered the
    /// app, with another projector connected.
    @Test func withTheWordsHiddenTheLaptopLetsGo() {
        let (pm, displays) = live(.doNothing)
        change(pm, displays) { $0.unplug("projector") }
        change(pm, displays) { $0.plug("beamer") }
        #expect(pm.displays.target.id == "laptop")
        pm.clearOutput()
        #expect(pm.displays.target.id == "beamer")
    }

    /// A television was connected while the words were hidden: the background
    /// went there, and the words after it.
    @Test func withTheWordsHiddenItStaysOnItsProjector() {
        let (pm, displays) = live(.ask)
        pm.clearOutput()
        change(pm, displays) { $0.plug("television") }
        #expect(pm.displays.target.id == "projector")
        #expect(pm.displays.prompt == nil)
        #expect(pm.showHidden())
        #expect(pm.displays.target.id == "projector")
        pm.chosenDisplay = "television"
        #expect(pm.displays.target.id == "television")
    }

    /// "Show again" with the projector there said for good that the app may be
    /// covered.
    @Test func showingAgainDoesNotAllowCoveringTheApp() {
        let (pm, displays) = live(.ask)
        pm.hideOutputNow()
        pm.answer(.move)
        #expect(!pm.isPutAway)
        change(pm, displays) { $0.unplug("projector") }
        pm.answer(.leave)
        pm.showCustomText(text: "Doi", title: "Doi")
        #expect(pm.displays.hasNone)
        #expect(!pm.isSeen)
    }

    /// Its text came from the internet seconds later, over the app and the
    /// question what to do.
    @Test func aSlideStillBeingFilledInDoesNotComeAfterItsDisplayWent() async throws {
        let (pm, displays) = live(.ask)
        let task = try #require(pm.presentCustomSlide(title: "Azi", content: "{{date}}", context: SlideTokenContext(index: SearchIndex(), modelContext: nil)))
        change(pm, displays) { $0.unplug("projector") }
        await task.value
        #expect(pm.isPutAway)
        #expect(pm.liveContent.mainText == "La început")
        #expect(pm.displays.prompt == .lost)
    }
}

// MARK: - Black, freeze, clear

@MainActor
@Suite("Output — black, freeze, clear")
struct OutputStateTests {
    private func live(_ text: String = "Unu") -> PresentationManager {
        let pm = makeTestManager()
        pm.showCustomText(text: text, title: text)
        return pm
    }

    @Test func clearingToBlackLeavesNothingBehindIt() {
        let pm = live()
        pm.clearOutput(thenBlack: true)
        #expect(pm.isBlackScreen)
        #expect(!pm.liveContent.isLive)
        #expect(pm.isShowing)
        pm.setBlack(false)
        #expect(!pm.isShowing)
    }

    /// What is shown during black comes onto a dark screen; it does not replace
    /// anything.
    @Test func aSlideShownDuringBlackAppears() {
        let pm = live()
        pm.setBlack(true)
        pm.showCustomText(text: "Doi", title: "Doi")
        #expect(!pm.isBlackScreen)
        #expect(pm.lastChange == .appear)
        pm.showCustomText(text: "Trei", title: "Trei")
        #expect(pm.lastChange == .change)
    }

    /// Everything the output draws, and not the text settings alone.
    @Test func aFrozenOutputKeepsItsWholeLook() {
        let pm = live()
        pm.setText(for: "text") { $0.fontSize = 60 }
        pm.setTransition(\.transitionChangeRaw, to: "blur", in: "text")
        pm.background.colorHex = "102030"
        pm.updateScreen()
        pm.setFrozen(true)

        pm.setText(for: "text") { $0.fontSize = 20 }
        pm.setSectionVisible(false, for: .verseContent, in: "text")
        pm.background.colorHex = "FFFFFF"
        let box = pm.addCustomTextBox(in: "text")
        #expect(pm.outputLook.text.fontSize == 60)
        #expect(pm.outputLook.isVisible(.verseContent))
        #expect(pm.outputLook.background.config.colorHex == "102030")
        #expect(!pm.outputLook.tokens.contains(PresentationManager.customToken(box.id)))
        #expect(pm.look(in: "text").text.fontSize == 20, "the operator goes on working")

        pm.setFrozen(false)
        #expect(pm.outputLook.text.fontSize == 60, "the slide that is there keeps the look it was shown with")
        #expect(pm.isOutOfDate)
        pm.updateScreen()
        #expect(!pm.isOutOfDate)
        #expect(pm.outputLook.text.fontSize == 20)
        #expect(!pm.outputLook.isVisible(.verseContent))
        #expect(pm.outputLook.background.config.colorHex == "FFFFFF")
    }

    @Test func nothingIsShownOnAFrozenOutput() {
        let pm = live()
        pm.setFrozen(true)
        pm.showCustomText(text: "Doi", title: "Doi")
        #expect(pm.showMedia(.video, url: URL(filePath: "/tmp/a.mp4")))
        #expect(pm.liveContent.mainText == "Unu")
        pm.clearOutput()
        #expect(!pm.isFrozen)
        #expect(!pm.liveContent.isLive)
    }

    @Test func anEditOfTheLiveSongWaitsForTheOperator() throws {
        let context = ModelContext(try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                                      configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        let song = SongFactory.create(title: "Mare ești Tu", context: context)
        song.activeVersion?.sortedSections.first?.lines = [SongLine(text: "întâi")]
        let pm = makeTestManager()
        pm.show(try #require(SongSlideCache.slides(for: song, version: song.activeVersion).first), of: song, version: song.activeVersion)
        #expect(pm.liveContent.mainText == "întâi")

        pm.setFrozen(true)
        song.activeVersion?.sortedSections.first?.lines = [SongLine(text: "apoi")]
        song.modifiedDate = .now.addingTimeInterval(5)
        pm.refreshLiveSong(song)
        #expect(pm.liveContent.mainText == "întâi")
        pm.setFrozen(false)
        #expect(pm.liveContent.mainText == "întâi")
        #expect(pm.isOutOfDate)
        let shownAt = pm.liveContent.shownAt
        pm.updateScreen()
        #expect(pm.liveContent.mainText == "apoi")
        #expect(pm.liveContent.shownAt == shownAt, "nothing new was shown")
        #expect(!pm.isOutOfDate)
        #expect(pm.liveSongID == song.id)
    }

    /// The verse was "changed since it was shown" when the chorus after it was
    /// corrected, or had a slide more.
    @Test func anEditOfAnotherPartLeavesTheLiveSlideAsItIs() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = SongFactory.create(title: "Mare ești Tu", context: context), version = try #require(song.activeVersion)
        version.sortedSections.first?.lines = [SongLine(text: "întâi")]
        let chorus = version.addSection(.chorus)
        chorus.lines = [SongLine(text: "cor")]
        func edit(_ change: () -> Void) {
            change()
            song.modifiedDate = song.modifiedDate.addingTimeInterval(5)
        }
        edit {}
        let pm = makeTestManager()
        pm.show(try #require(SongSlideCache.slides(for: song, version: version).first), of: song, version: version)
        let place = pm.liveContent.slide.place

        edit { chorus.lines = [SongLine(text: "cor nou")] }
        pm.refreshLiveSong(song)
        #expect(!pm.isOutOfDate)
        #expect(pm.liveContent.slide.place != place, "it is found by the words that follow it now")

        edit { version.addSection(.bridge).lines = [SongLine(text: "pod")] }
        pm.refreshLiveSong(song)
        #expect(!pm.isOutOfDate)
        #expect(pm.liveContent.slide.slideCount == 3)

        // A box with the number of the slide: "1 / 3" is on the screen.
        var box = pm.addCustomTextBox(in: "song")
        box.sourceRaw = "slideNumber"
        pm.updateCustomTextBox(box, in: "song")
        pm.updateScreen()
        #expect(!pm.isOutOfDate)
        // Not a verse: with one more, this one is called "1/2".
        edit { version.addSection(.bridge).lines = [SongLine(text: "încă unul")] }
        pm.refreshLiveSong(song)
        #expect(pm.isOutOfDate)
        #expect(pm.liveContent.slide.slideCount == 3)
        pm.updateScreen()
        #expect(pm.liveContent.slide.slideCount == 4)

        // The same box as a layer: not in the look any more.
        let layer = pm.layers.add(try #require(pm.layer(from: .custom(box.id), in: "song")))
        pm.removeCustomTextBox(id: box.id, in: "song")
        pm.updateScreen()
        pm.layers.set(layer.id, true, on: Layers.room)
        #expect(!pm.isOutOfDate)
        edit { version.addSection(.bridge).lines = [SongLine(text: "ultimul")] }
        pm.refreshLiveSong(song)
        #expect(pm.isOutOfDate)
        #expect(pm.liveContent.slide.slideCount == 4)
        // Nobody sees the number any more, and then again.
        pm.layers.set(layer.id, false, on: Layers.room)
        #expect(!pm.isOutOfDate)
        pm.layers.set(layer.id, true, on: Layers.room)
        #expect(pm.isOutOfDate)
        pm.layers.set(layer.id, false, on: Layers.room)
        pm.refreshLiveSong(song)
        #expect(pm.liveContent.slide.slideCount == 5)
    }

    /// Before anything was shown, the background on the projector was that of
    /// whatever module was open.
    @Test func whoseLookItHasDoesNotDependOnTheModuleThatIsOpen() {
        let pm = makeTestManager()
        let first = pm.outputProfileKey
        pm.activeProfileKey = "song"
        #expect(pm.outputProfileKey == first)
        pm.showCustomText(text: "Unu", title: "Unu")
        #expect(pm.outputProfileKey == "text")
        pm.clearOutput()
        #expect(pm.outputProfileKey == "text", "what goes, goes with its own effect")
    }

    /// Words corrected while their slide is live, black or frozen. Under black
    /// nobody sees them change, so they are there when it is taken away.
    @Test func aCorrectedSlideChangesWhereItIs() async {
        let pm = makeTestManager(), id = UUID()
        func correct(_ text: String) async {
            pm.refreshLiveSlide(id, title: "Anunț", subtitle: "", content: text, context: nil)
            for _ in 0..<100 { await Task.yield() }
        }
        pm.presentCustomSlide(title: "Anunț", content: "la 6", slideID: id, context: nil)
        let shownAt = pm.liveContent.shownAt
        await correct("la 6½")
        #expect(pm.liveContent.mainText == "la 6")
        #expect(pm.isOutOfDate)
        pm.setBlack(true)
        await correct("la 7")
        #expect(pm.liveContent.mainText == "la 7")
        #expect(pm.liveContent.shownAt == shownAt)
        #expect(pm.isBlackScreen)
        pm.setBlack(false)

        pm.setFrozen(true)
        await correct("la 8")
        #expect(pm.liveContent.mainText == "la 7")
        pm.setFrozen(false)
        #expect(pm.liveContent.mainText == "la 7")
        pm.updateScreen()
        #expect(pm.liveContent.mainText == "la 8")

        // Hidden to correct it, it comes back corrected.
        await correct("la 8½")
        pm.clearOutput()
        #expect(pm.showHidden())
        #expect(pm.liveContent.mainText == "la 8½")
        pm.clearOutput()
        await correct("la 8¾")
        #expect(!pm.liveContent.isLive)
        #expect(pm.showHidden())
        #expect(pm.liveContent.mainText == "la 8¾")

        // Not live any more: nothing is shown.
        pm.showCustomText(text: "Altul", title: "Altul")
        await correct("la 9")
        #expect(pm.liveContent.mainText == "Altul")
        pm.clearOutput()
        await correct("la 10")
        #expect(!pm.liveContent.isLive)
    }

    /// Black was pressed to hide the mistake, and the mistake stayed.
    @Test func aCorrectionArrivesUnderBlackAndNeverOverALaterSlide() async {
        let pm = makeTestManager(), id = UUID()
        pm.presentCustomSlide(title: "Anunț", content: "la 6", slideID: id, context: nil)
        pm.refreshLiveSlide(id, title: "Anunț", subtitle: "", content: "la 7", context: nil)
        pm.setBlack(true)
        for _ in 0..<1_000 where pm.liveContent.mainText != "la 7" { await Task.yield() }
        #expect(pm.liveContent.mainText == "la 7")
        pm.setBlack(false)

        pm.refreshLiveSlide(id, title: "Anunț", subtitle: "", content: "la 8", context: nil)
        pm.presentCustomSlide(title: "Anunț", content: "la 9", slideID: id, context: nil)
        for _ in 0..<1_000 { await Task.yield() }
        #expect(pm.liveContent.mainText == "la 9")
    }

    /// Frozen while its text was on the way, a slide counted as on its way for
    /// good.
    @Test func aSlideThatComesToAFrozenOutputIsDoneWith() async throws {
        let pm = live(), context = SlideTokenContext(index: SearchIndex(), modelContext: nil), id = UUID()
        let task = try #require(pm.presentCustomSlide(title: "Azi", content: "Azi e {{date}}", slideID: id, context: context))
        pm.setFrozen(true)
        await task.value
        #expect(!pm.isResolvingSlide)
        pm.setFrozen(false)
        pm.refreshLiveSlide(id, title: "Azi", subtitle: "", content: "altceva", context: nil)
        for _ in 0..<1_000 { await Task.yield() }
        #expect(pm.liveContent.mainText == "Unu")
    }

    /// Every effect is one and the same modifier: what leaves keeps the type of
    /// transition it came with.
    @Test func everyEffectIsOneType() throws {
        let pm = makeTestManager(), token = PresentationManager.sectionToken(.verseContent)
        func type(_ effect: AnyTransition) throws -> String {
            let inside = try #require(Mirror(reflecting: effect).children.first?.value)
            return String(reflecting: Swift.type(of: inside))
        }
        var types: Set<String> = []
        for (raw, _) in PresentationManager.transitionOptions {
            for path in [\PresentationManager.LayoutProfile.transitionInRaw, \.transitionChangeRaw, \.transitionOutRaw] {
                pm.setTransition(path, to: raw, in: "text")
            }
            for change in [PresentationManager.SlideChange.appear, .change, .clear] {
                types.insert(try type(pm.look(in: "text").transition(of: token, for: change)))
            }
        }
        #expect(types.count == 1, "\(types)")
        // Another kind is told apart, so that the line above says something.
        #expect(try type(.opacity) != type(.asymmetric(insertion: .opacity, removal: .identity)))
        #expect(!types.contains(try type(.opacity)))
    }

    /// The slide of a clear that came meanwhile appeared over the empty screen.
    @Test func whatIsStillBeingFilledInComesToNothingAfterAClear() async throws {
        let pm = live(), context = SlideTokenContext(index: SearchIndex(), modelContext: nil)
        let task = try #require(pm.presentCustomSlide(title: "Azi", content: "Azi e {{date}}", context: context))
        #expect(pm.isResolvingSlide)
        pm.clearOutput()
        #expect(!pm.isResolvingSlide)
        await task.value
        #expect(!pm.liveContent.isLive)
    }

    @Test func theLastSlideAskedForIsTheOneThatStays() async throws {
        let pm = makeTestManager(), context = SlideTokenContext(index: SearchIndex(), modelContext: nil)
        let task = try #require(pm.presentCustomSlide(title: "Întâi", content: "{{date}}", context: context))
        #expect(pm.presentCustomSlide(title: "Apoi", content: "fără nimic de completat", context: context) == nil)
        await task.value
        #expect(pm.liveContent.reference == "Apoi")
        #expect(!pm.isResolvingSlide)

        let filled = try #require(pm.presentCustomSlide(title: "Azi", content: "Azi e {{date}}", context: context))
        await filled.value
        #expect(pm.liveContent.reference == "Azi")
        #expect(!pm.liveContent.mainText.contains("{{"))
    }

    /// Nothing is shown anew, so there is no transition and no second entry in
    /// the history.
    @Test func versesFollowTheThemeInPlace() throws {
        let context = ModelContext(try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                                      configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
        let module = BibleModule(name: "Probă", abbreviation: "PRB", language: "ro", sourceFormat: "test")
        let book = BibleBook(name: "Ioan", bookNumber: 43, testament: "NT", abbreviation: "In"), chapter = BibleChapter(chapterNumber: 3)
        context.insert(module)
        book.module = module
        chapter.book = book
        for number in 1...2 {
            let verse = BibleVerse(verseNumber: number, text: "textul \(number)")
            context.insert(verse)
            verse.chapter = chapter
        }
        let pm = makeTestManager()
        pm.show(try #require(BiblePassage(module: module, book: book, chapter: chapter, verses: chapter.verses)))
        let shownAt = pm.liveContent.shownAt, before = pm.liveContent.mainText

        var options = pm.contentOptions(for: "bible")
        options.multiVerseShowNumbers.toggle()
        pm.setContentOptions(options, for: "bible")
        #expect(pm.liveContent.mainText == before)
        pm.updateScreen()
        #expect(pm.liveContent.mainText != before)
        #expect(pm.liveContent.shownAt == shownAt)
        #expect(pm.bibleLiveAnchor?.verseEnd == 2)

        pm.toggleBlack()
        options.multiVerseShowNumbers.toggle()
        pm.setContentOptions(options, for: "bible")
        pm.updateScreen()
        #expect(pm.liveContent.mainText == before)
        #expect(pm.isBlackScreen, "a change of the look took the black away")
    }

    /// What was there for a moment only was passed over, and is not said to
    /// have been shown.
    @Test func theHistoryHasWhatStayed() {
        let recorder = PresentationHistoryRecorder(), store = HistoryStore(inMemory: true), start = Date(timeIntervalSince1970: 1_000_000)
        recorder.store = store
        func song(_ title: String) -> PresentationHistoryRecorder.Item { .init(contentType: "song", sessionKey: title, songKey: title, songTitle: title) }
        recorder.begin(song("Trecut"), at: start)
        recorder.begin(song("Cântat"), at: start.addingTimeInterval(2))
        recorder.end(at: start.addingTimeInterval(62))
        recorder.end(at: start.addingTimeInterval(80))
        #expect(store.reader.songSummary(of: "Trecut") == nil)
        #expect(store.reader.songSummary(of: "Cântat")?.verseShows == 1)
    }
}

// MARK: - The size of the main text

@MainActor
@Suite("Output — the size of the main text")
struct MainTextSizeTests {
    /// ⌘+ changed every text of every presenter, or this box alone, by whether
    /// it had a size of its own already.
    @Test func itIsThatOfItsBoxAlone() {
        let pm = makeTestManager(), size = pm.mainTextSize(in: "bible"), common = pm.fontSize
        size.wrappedValue += 2
        size.wrappedValue += 2
        #expect(pm.resolvedStyle(for: .verseContent, in: "bible").fontSize == common + 4)
        #expect(pm.fontSize == common)
        #expect(pm.resolvedStyle(for: .verseContent, in: "song").fontSize == common)

        pm.reset(.size, of: .box(.section(.verseContent)), in: "bible")
        #expect(size.wrappedValue == common)
        #expect(!pm.boxStyle(for: .verseContent, in: "bible").isCustomized)
    }

    @Test func itStaysWithinItsBounds() {
        let size = makeTestManager().mainTextSize(in: "bible")
        size.wrappedValue = 10_000
        #expect(size.wrappedValue == PresentationDefaults.maxFontSize)
        size.wrappedValue = 0
        #expect(size.wrappedValue == PresentationDefaults.minFontSize)
    }

    /// ⌘+ changed the presenter being edited while another one was live.
    @Test func theKeysChangeWhatIsOnTheOutput() {
        let pm = makeTestManager(), common = pm.fontSize
        func size(_ key: String) -> Double { Double(pm.resolvedStyle(for: .verseContent, in: key).fontSize) }
        pm.activeProfileKey = "bible"
        pm.stepMainTextSize(by: 2)
        #expect(size("bible") == Double(common) + 2, "nothing is live: what is being prepared")
        pm.showSongVerse(text: "Cât de mare ești", title: "Cât de mare ești", verseLabel: "Strofa 1")
        pm.stepMainTextSize(by: 2)
        #expect(size("song") == Double(common) + 2)
        #expect(size("bible") == Double(common) + 2)
        pm.stepMainTextSize(by: nil)
        #expect(size("song") == Double(common))

        // A frozen output stays as it is.
        pm.setFrozen(true)
        pm.stepMainTextSize(by: 2)
        #expect(size("song") == Double(common))
        #expect(size("bible") == Double(common) + 4)
    }

    /// Under a photo, or with its words hidden, the keys changed a box that
    /// nobody saw.
    @Test func withoutWordsOnTheOutputTheyChangeWhatIsPrepared() {
        let pm = makeTestManager()
        func size(_ key: String) -> Double { Double(pm.resolvedStyle(for: .verseContent, in: key).fontSize) }
        pm.setSectionVisible(false, for: .verseContent, in: "song")
        pm.activeProfileKey = "bible"
        pm.showSongVerse(text: "Cât de mare ești", title: "Cât de mare ești", verseLabel: "Strofa 1")
        let song = size("song"), bible = size("bible")
        pm.stepMainTextSize(by: 2)
        #expect(size("song") == song)
        #expect(size("bible") == bible + 2)
    }

    /// It stands in for the words: in a look with large ones at the left, chords
    /// were shown over small ones in the middle.
    @Test func aChartLooksLikeTheWordsItReplaces() {
        let pm = makeTestManager(), box = TextTarget.box(.section(.verseContent))
        pm.setSectionVisible(true, for: .chords, in: "song")
        pm.change(.size, of: box, in: "song") { $0.fontSize = 100 }
        pm.change(.color, of: box, in: "song") { $0.color = .green }
        pm.change(.alignment, of: box, in: "song") { $0.hAlign = .leading }
        pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.1, y: 0.2, width: 0.7, height: 0.7), for: .verseContent, in: "song")
        func chart() -> PresentationManager.ResolvedBoxStyle { pm.resolvedStyle(for: .chords, in: "song") }
        #expect(chart().fontSize == 100 && chart().hAlign == .leading && chart().color.toHex() == Color.green.toHex())
        #expect(pm.resolvedChordRowStyle(in: "song").fontSize == 66 && pm.resolvedChordRowStyle(in: "song").color.toHex() == Color.green.toHex())
        #expect(pm.boxFrame(for: .chords, in: "song") == pm.boxFrame(for: .verseContent, in: "song"))
        #expect(!pm.isOwn(.size, of: .box(.section(.chords)), in: "song"))
        // What is its own stays when the words change.
        pm.change(.size, of: .box(.section(.chords)), in: "song") { $0.fontSize = 60 }
        pm.change(.size, of: box, in: "song") { $0.fontSize = 120 }
        let own = PresentationManager.TextBoxFrame(x: 0, y: 0, width: 0.5, height: 0.5)
        pm.setBoxFrame(own, for: .chords, in: "song")
        #expect(chart().fontSize == 60 && chart().hAlign == .leading && pm.boxFrame(for: .chords, in: "song") == own)
        pm.resetBoxFrame(for: .chords, in: "song")
        #expect(pm.boxFrame(for: .chords, in: "song") == pm.boxFrame(for: .verseContent, in: "song"))
    }

    /// The usual frame says that nobody moved it: put there, it jumped back.
    @Test func aChartStaysWhereItIsPut() {
        let pm = makeTestManager(), words = PresentationManager.TextBoxFrame(x: 0.05, y: 0.15, width: 0.9, height: 0.8)
        pm.setBoxFrame(words, for: .verseContent, in: "song")
        pm.setBoxFrame(.defaultChords, for: .chords, in: "song")
        let frame = pm.boxFrame(for: .chords, in: "song")
        #expect(abs(frame.height - 0.55) < 0.001 && frame.width == 0.9)
        pm.resetAllBoxFrames(in: "song")
        pm.setBoxFrame(words, for: .verseContent, in: "song")
        #expect(pm.boxFrame(for: .chords, in: "song") == words)
    }

    @Test func theLettersOfAChartKeepTheCommonOpacity() {
        let pm = makeTestManager(), box = TextTarget.box(.section(.verseContent))
        pm.setText(for: "song") { $0.globalTextOpacity = 0.6 }
        func letters() -> Double { pm.resolvedChordRowStyle(in: "song").opacity }
        #expect(abs(letters() - 0.6) < 0.001)
        pm.change(.size, of: box, in: "song") { $0.fontSize = 100 }
        #expect(abs(letters() - 0.6) < 0.001)
        // Dimmed words let the chords stand out.
        pm.change(.opacity, of: box, in: "song") { $0.opacity = 0.3 }
        #expect(abs(letters() - 0.6) < 0.001 && !pm.isOwn(.opacity, of: .chordLetters, in: "song"))
    }

    /// ⌘+ on a slide without chords, and ⌘0 on the next one with them.
    @Test func theSizeOfAChartThatFollowsGoesBackWithTheWords() {
        let pm = makeTestManager()
        pm.setSectionVisible(true, for: .chords, in: "song")
        let size = pm.resolvedStyle(for: .chords, in: "song").fontSize
        pm.change(.size, of: .box(.section(.verseContent)), in: "song") { $0.fontSize = size + 30 }
        pm.showSongVerse(text: "Ce mare ești", title: "Ce mare ești", verseLabel: "Strofa 1",
                         lines: [SongLine(text: "Ce mare ești", chords: [SongChord(sym: "G", pos: 0)])])
        #expect(pm.resolvedStyle(for: .chords, in: "song").fontSize == size + 30)
        pm.stepMainTextSize(by: nil)
        #expect(pm.resolvedStyle(for: .chords, in: "song").fontSize == size)
    }

    @Test func aChartHasItsOwn() {
        let pm = makeTestManager()
        pm.setSectionVisible(true, for: .chords, in: "song")
        let words = pm.resolvedStyle(for: .verseContent, in: "song").fontSize, chart = pm.resolvedStyle(for: .chords, in: "song").fontSize
        let letters = pm.resolvedChordRowStyle(in: "song").fontSize
        pm.showSongVerse(text: "Ce mare ești", title: "Ce mare ești", verseLabel: "Strofa 1",
                         lines: [SongLine(text: "Ce mare ești", chords: [SongChord(sym: "G", pos: 0)])])
        pm.stepMainTextSize(by: 4)
        #expect(pm.resolvedStyle(for: .chords, in: "song").fontSize == chart + 4)
        #expect(pm.resolvedChordRowStyle(in: "song").fontSize > letters)
        #expect(pm.resolvedStyle(for: .verseContent, in: "song").fontSize == words)
        pm.stepMainTextSize(by: nil)
        #expect(pm.resolvedStyle(for: .chords, in: "song").fontSize == chart)
        #expect(pm.resolvedChordRowStyle(in: "song").fontSize == letters)
    }
}

// MARK: - Backgrounds

@MainActor
@Suite("Output — backgrounds")
struct BackgroundTests {
    private func picture(in folder: URL, _ name: String) throws -> URL {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let url = folder.appending(path: name)
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    /// The picture of the theme before it stayed up.
    @Test func aFileThatIsGoneLeavesNoPicture() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bg-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pm = makeTestManager()
        #expect(!pm.setBackgroundMedia(from: folder.appending(path: "lipsă.png")))
        #expect(!pm.background.useImage)

        let first = try picture(in: folder, "a.png"), second = try picture(in: folder, "b.png")
        #expect(pm.setBackgroundMedia(from: second))
        var gone = pm.background
        #expect(pm.setBackgroundMedia(from: first))
        #expect(pm.look(in: "song").background.media != nil)
        try FileManager.default.removeItem(at: second)
        gone.imageName = "b.png"
        pm.setBackgroundConfig(gone, for: PresentationManager.commonBackground)
        #expect(pm.look(in: "song").background.media == nil)
        #expect(pm.background.imageName == "b.png", "and it is still known which one it was")
    }

    @Test func thePresentersOwnIsBeforeTheCommonOne() throws {
        let pm = makeTestManager()
        pm.background.colorHex = "111111"
        var own = pm.backgroundConfig(for: "song")
        own.enabled = true
        own.showColor = true
        own.colorHex = "222222"
        pm.setBackgroundConfig(own, for: "song")
        #expect(pm.look(in: "song").background.config.colorHex == "222222")
        #expect(pm.look(in: "bible").background.config.colorHex == "111111")
    }

    /// Themes of the first versions say "image" of a video.
    @Test func whatItIsTheFileSays() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "bg-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "cer.mp4")
        try Data("video".utf8).write(to: file)
        let pm = makeTestManager()
        #expect(pm.setBackgroundMedia(from: file))
        var config = pm.background
        config.mediaTypeRaw = "image"
        pm.setBackgroundConfig(config, for: PresentationManager.commonBackground)
        #expect(pm.look(in: "song").background.mediaType == "video")
    }
}

// MARK: - The boxes media are drawn in

@MainActor
@Suite("Output — the box of photos and videos")
struct LiveMediaBoxEditingTests {
    /// With its box hidden or removed only the background was on the output, and
    /// nothing said why.
    @Test func itCanBeBroughtBack() throws {
        let pm = makeTestManager()
        #expect(pm.showsLiveMedia)
        pm.mutateProfile("media") { layout in
            for place in layout.mediaBoxes.indices where layout.mediaBoxes[place].isLive { layout.mediaBoxes[place].isVisible = false }
        }
        #expect(!pm.showsLiveMedia)
        pm.showLiveMediaBox()
        #expect(pm.showsLiveMedia)
        let boxes = pm.profile("media").mediaBoxes
        let box = try #require(boxes.first { $0.isLive })
        pm.removeMediaBox(id: box.id, in: "media")
        #expect(!pm.showsLiveMedia)
        pm.showLiveMediaBox()
        #expect(pm.showsLiveMedia)
        #expect(pm.profile("media").mediaBoxes.filter(\.isLive).count == 1)
    }
}

// MARK: - Themes and who wears them

@MainActor
@Suite("Themes — each presenter has what it is said to wear")
struct ThemeWearingTests {
    private func size(_ pm: PresentationManager, _ key: String) -> Double { Double(pm.look(in: key).text.fontSize) }

    /// A theme for the Bible alone changed the songs: text and background are
    /// common to a look.
    @Test func aThemeForOnePresenterLeavesTheOthers() {
        let pm = makeTestManager()
        pm.setText(for: "bible") { $0.fontSize = 30 }
        pm.background.colorHex = "101010"
        let theme = pm.saveCurrentAsTheme(named: "Numai Biblia", onlyProfile: "bible")
        pm.setText(for: "bible") { $0.fontSize = 70 }
        pm.background.colorHex = "707070"
        #expect(pm.applyTheme(id: theme.id))
        #expect(size(pm, "bible") == 30)
        #expect(size(pm, "song") == 70)
        #expect(pm.look(in: "bible").background.config.colorHex == "101010")
        #expect(pm.look(in: "song").background.config.colorHex == "707070")
    }

    /// Saved as a theme and worn, it went on changing with the others.
    @Test func aPresenterThatWearsItsOwnIsLeftAlone() {
        let pm = makeTestManager()
        pm.setUsesPerPresenterThemes(true)
        pm.setText(for: "bible") { $0.fontSize = 40 }
        let theme = pm.saveCurrentAsTheme(named: "Cântece", onlyProfile: "song")
        #expect(pm.themeAssignments["song"] == theme.id)
        pm.setText(for: "bible") { $0.fontSize = 60 }
        #expect(size(pm, "song") == 40)
        #expect(size(pm, "bible") == 60)

        // One for all again: with nothing left that keeps it apart.
        pm.setUsesPerPresenterThemes(false)
        #expect(size(pm, "song") == size(pm, "bible"))
        pm.setText(for: "bible") { $0.fontSize = 55 }
        #expect(size(pm, "song") == 55)
    }

    /// Text of its own came along with the layout and kept the other presenter
    /// apart from the common ones for good.
    @Test func aCopiedLayoutLeavesTheText() {
        let pm = makeTestManager()
        pm.setUsesPerPresenterThemes(true)
        _ = pm.saveCurrentAsTheme(named: "Biblie", onlyProfile: "bible")
        pm.setText(for: "bible") { $0.fontSize = 33 }
        pm.setSectionVisible(false, for: .reference, in: "bible")
        pm.copyProfile(from: "bible", to: "song")
        #expect(!pm.isSectionVisible(.reference, in: "song"))
        #expect(!pm.hasOwnLook("song"))
        #expect(size(pm, "song") != 33)
    }

    /// With one theme for all, who had which is only remembered, and it kept a
    /// theme from being deleted that nobody wore.
    @Test func aThemeNobodyWearsCanBeDeleted() {
        let pm = makeTestManager()
        pm.setUsesPerPresenterThemes(true)
        let theme = pm.saveCurrentAsTheme(named: "Cântece", onlyProfile: "song")
        #expect(pm.deleteTheme(id: theme.id) == ["song"])
        pm.setUsesPerPresenterThemes(false)
        #expect(pm.presentersUsing(themeID: theme.id).isEmpty)
        #expect(pm.deleteTheme(id: theme.id).isEmpty)
        #expect(pm.themeAssignments.isEmpty)
        // It is not remembered as worn when the switch goes on again.
        pm.setUsesPerPresenterThemes(true)
        #expect(!pm.hasOwnLook("song"))
    }

    /// Undone to a time when a theme was worn that has been deleted since.
    @Test func undoingDoesNotBringADeletedThemeBack() {
        let pm = makeTestManager()
        let theme = pm.saveCurrentAsTheme(named: "Veche")
        #expect(pm.activeThemeID == theme.id)
        pm.registerLayoutUndo()
        pm.setSectionVisible(false, for: .reference, in: "bible")
        pm.deleteTheme(id: theme.id)
        pm.undoLayout()
        #expect(pm.activeThemeID == nil)
        #expect(pm.isSectionVisible(.reference, in: "bible"))
    }

    @Test func aCombinedThemeHasItsCommonPartsFromTheOneThatWasChosen() throws {
        let pm = makeTestManager()
        pm.setText(for: "bible") { $0.fontSize = 31 }
        let one = pm.saveCurrentAsTheme(named: "Unu")
        pm.setText(for: "bible") { $0.fontSize = 32 }
        let two = pm.saveCurrentAsTheme(named: "Doi")
        let both = try #require(pm.combineThemes(picks: ["bible": one.id, "song": two.id], base: two.id))
        #expect(both.payload.text.fontSize == 32)
        #expect(both.name == "Unu + Doi")
        pm.applyTheme(id: both.id)
        #expect(size(pm, "bible") == 31)
        #expect(size(pm, "song") == 32)
        #expect(!pm.hasOwnLook("bible"), "the common theme says so, and is all it has")
        pm.setText(for: "bible") { $0.fontSize = 36 }
        #expect(pm.hasOwnLook("bible") == (size(pm, "song") != 36))
        #expect(pm.combineThemes(picks: ["bible": one.id, "song": two.id])?.name == "Unu + Doi 2")
        #expect(pm.combineThemes(picks: [:]) == nil)
    }
}

// MARK: - A box with a file of its own

@MainActor
@Suite("Output — a logo beside the text")
struct OwnFileBoxTests {
    /// It has nothing to show until its file is read, and the task that reads it
    /// did not run on a view with nothing in it: no logo was ever on the output.
    @Test func itsFileIsReadInFrontOfPeople() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "logo-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let pixels = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        for x in 0..<8 { for y in 0..<8 { pixels.setColor(NSColor(deviceRed: 1, green: 0, blue: 0, alpha: 1), atX: x, y: y) } }
        try #require(pixels.representation(using: .png, properties: [:])).write(to: file)

        var box = PresentationManager.MediaBox()
        box.frame = PresentationManager.TextBoxFrame(x: 0, y: 0, width: 1, height: 1)
        box.fileName = file.lastPathComponent
        box.bookmarkData = PresentationManager.makeBookmark(for: file)
        box.contentModeRaw = "fill"
        let size = CGSize(width: 64, height: 64)
        let view = NSHostingView(rootView: MediaBoxContent(box: box, slide: nil, canvas: BoxCanvas(size: size, screen: size), surface: .output, framing: .init())
            .frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: size.width, height: size.height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderBack(nil)
        defer { window.close() }
        func middle() -> NSColor? {
            guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: picture)
            return picture.colorAt(x: picture.pixelsWide / 2, y: picture.pixelsHigh / 2)
        }
        var color: NSColor?
        for _ in 0..<150 {
            try await Task.sleep(for: .milliseconds(20))
            color = middle()
            if (color?.alphaComponent ?? 0) > 0.9 { break }
        }
        #expect((color?.alphaComponent ?? 0) > 0.9 && (color?.redComponent ?? 0) > 0.8, "\(String(describing: color))")
    }
}

// MARK: - Packages from somebody else

@MainActor
@Suite("Theme packages — nothing outside the package and the app's own folder")
struct ThemePackageSafetyTests {
    /// The folder the media of the themes are copied into, and beside it a file
    /// that is none of theirs.
    private struct Place {
        let root = FileManager.default.temporaryDirectory.appending(path: "pkg-" + UUID().uuidString)
        var media: URL { root.appending(path: "ThemeMedia") }
        var library: URL { root.appending(path: "default.store") }
        var package: URL { root.appending(path: "Rea.tptheme") }

        init() throws {
            try FileManager.default.createDirectory(at: package.appending(path: "media"), withIntermediateDirectories: true)
            try Data("biblioteca".utf8).write(to: library)
        }

        func write(file: String) throws {
            let archive: [String: Any] = ["version": 1, "themeID": UUID().uuidString, "name": "Rea", "format": "all", "payload": ["fontSize": 50],
                                          "assets": [["slot": "background", "file": file, "mediaType": "image"]]]
            try JSONSerialization.data(withJSONObject: archive).write(to: package.appending(path: "theme.json"))
        }

        @MainActor func manager() -> PresentationManager {
            PresentationManager(defaults: makeTestDefaults(), displays: TestDisplays("laptop").source, themeMediaRoot: media, windows: { [] })
        }
    }

    /// The name of the file was put behind the folder as it was, and what lay
    /// there was deleted before the copy.
    @Test(arguments: ["../../default.store", "../default.store", "/etc/hosts", "..", ".", "", "a/b.png"])
    func aNameThatLeadsElsewhereIsNotFollowed(name: String) async throws {
        let place = try Place()
        defer { try? FileManager.default.removeItem(at: place.root) }
        // Even with a file at the end of that way.
        try Data("rău".utf8).write(to: place.package.appending(path: "default.store"))
        try place.write(file: name)
        let pm = place.manager(), theme = try await pm.importTheme(from: place.package)
        #expect(try String(contentsOf: place.library, encoding: .utf8) == "biblioteca")
        #expect(theme.payload.background.imageBookmark == nil)
        #expect(pm.lastThemeImportSkippedAssets == [name])
        #expect(pm.themes.count == 1, "the rest of the theme is taken")
    }

    /// Stopped between two of its files: no half theme, and nothing of it left.
    @Test func aThemeThatWasStoppedIsNotTaken() async throws {
        let place = try Place()
        defer { try? FileManager.default.removeItem(at: place.root) }
        try Data("poză".utf8).write(to: place.package.appending(path: "media/fundal.png"))
        try place.write(file: "fundal.png")
        let pm = place.manager()
        await #expect(throws: CancellationError.self) { try await pm.importTheme(from: place.package, isCancelled: { true }) }
        #expect(pm.themes.isEmpty)
        try await pm.importTheme(from: place.package)
        #expect(pm.themes.count == 1)
    }

    /// A link in the package would have copied a file of this computer into the
    /// theme, and with the next export out of it.
    @Test func aLinkIsNotAFile() async throws {
        let place = try Place()
        defer { try? FileManager.default.removeItem(at: place.root) }
        try FileManager.default.createSymbolicLink(at: place.package.appending(path: "media/fundal.png"), withDestinationURL: place.library)
        try place.write(file: "fundal.png")
        let pm = place.manager()
        try await pm.importTheme(from: place.package)
        #expect(pm.lastThemeImportSkippedAssets == ["fundal.png"])
        #expect(!FileManager.default.fileExists(atPath: place.media.path))
    }

    /// The package that was there is replaced once the new one is whole.
    @Test func anExportThatFailsLeavesTheOldPackage() async throws {
        let place = try Place()
        defer { try? FileManager.default.removeItem(at: place.root) }
        try place.write(file: "x.png")
        let before = try Data(contentsOf: place.package.appending(path: "theme.json"))
        // Begun, and not finished.
        let file = try #require(PresentationManager.makeBookmark(for: place.library))
        #expect(try await ThemePackage.draft(of: place.package, with: [("a.png", file), ("b.png", Data())]).names == ["a.png", nil])
        #expect(try Data(contentsOf: place.package.appending(path: "theme.json")) == before)
        #expect(!FileManager.default.fileExists(atPath: place.package.appending(path: "media/a.png").path))
    }

    @Test func filesOfTheSameNameGoSideBySide() async throws {
        let place = try Place()
        defer { try? FileManager.default.removeItem(at: place.root) }
        let pm = place.manager()
        for (index, folder) in ["unu", "doi"].enumerated() {
            let file = place.root.appending(path: folder).appending(path: index == 0 ? "Logo.png" : "logo.png")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(folder.utf8).write(to: file)
            _ = try #require(pm.addMediaBox(url: file, in: "bible"))
        }
        let theme = pm.saveCurrentAsTheme(named: "Două"), out = place.root.appending(path: "Out.tptheme")
        #expect(try await pm.exportTheme(id: theme.id, to: out).isEmpty)
        let target = PresentationManager(defaults: makeTestDefaults(), displays: TestDisplays("laptop").source,
                                         themeMediaRoot: place.root.appending(path: "Alt"), windows: { [] })
        let boxes = try #require(try await target.importTheme(from: out).payload.profiles["bible"]).mediaBoxes
        #expect(boxes.map(\.fileName) == ["Logo.png", "logo.png"])
        let contents = boxes.compactMap { box in box.bookmarkData.flatMap { PresentationManager.withScopedBookmark($0) { try? String(contentsOf: $0, encoding: .utf8) } ?? nil } }
        #expect(contents == ["unu", "doi"])
    }
}
