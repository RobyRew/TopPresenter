//
//  LayoutTests.swift
//  TopPresenterTests
//
//  Observation of the layout, fonts, boxes.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - Granular Layout Observation
//
// `PresentationManager.profiles` is @ObservationIgnored; every read path
// declares which tier it depends on and every write path declares which tier it
// dirties. That classification is by hand, so it gets tested by hand: a wrong
// tier means a view that never refreshes, which no behavioural test would catch.
@MainActor struct LayoutObservationTests {

    private func ticks(_ pm: PresentationManager, _ key: String) -> (UInt32, UInt32, UInt32) {
        (pm.observationTick(profile: key),
         pm.observationTick(structureIn: key),
         pm.observationTick(chromeIn: key))
    }

    @Test func movingOneBoxLeavesItsSiblingsAlone() {
        let pm = makeTestManager()
        let verse = PresentationManager.sectionToken(.verseContent)
        let reference = PresentationManager.sectionToken(.reference)

        let siblingBefore = pm.observationTick(box: reference, in: "bible")
        let selfBefore = pm.observationTick(box: verse, in: "bible")
        let (profileBefore, structureBefore, chromeBefore) = ticks(pm, "bible")

        pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.2, y: 0.2, width: 0.3, height: 0.3),
                       for: .verseContent, in: "bible")

        // The whole point: the dragged box invalidates, the one next to it does not.
        #expect(pm.observationTick(box: verse, in: "bible") != selfBefore)
        #expect(pm.observationTick(box: reference, in: "bible") == siblingBefore)
        // Nor does the stacking order or the background change underneath.
        #expect(pm.observationTick(structureIn: "bible") == structureBefore)
        #expect(pm.observationTick(chromeIn: "bible") == chromeBefore)
        // The coarse tier still fires, so anything reading profile() stays correct.
        #expect(pm.observationTick(profile: "bible") != profileBefore)
    }

    @Test func editingOneProfileLeavesTheOthersAlone() {
        let pm = makeTestManager()
        let before = ticks(pm, "song")

        pm.setStaticText("hello", for: .reference, in: "bible")

        #expect(ticks(pm, "song") == before)
    }

    @Test func backgroundEditsDoNotInvalidateBoxes() {
        let pm = makeTestManager()
        let verse = PresentationManager.sectionToken(.verseContent)
        let boxBefore = pm.observationTick(box: verse, in: "bible")
        let structureBefore = pm.observationTick(structureIn: "bible")

        var config = pm.backgroundConfig(for: "bible")
        config.colorHex = "#123456"
        pm.setBackgroundConfig(config, for: "bible")

        #expect(pm.backgroundConfig(for: "bible").colorHex == "#123456")
        #expect(pm.observationTick(box: verse, in: "bible") == boxBefore)
        #expect(pm.observationTick(structureIn: "bible") == structureBefore)
    }

    @Test func addingABoxIsAStructuralChange() {
        let pm = makeTestManager()
        let before = pm.observationTick(structureIn: "bible")

        let box = pm.addCustomTextBox(in: "bible")

        // The container reading orderedBoxTokens has to hear about this one.
        #expect(pm.observationTick(structureIn: "bible") != before)
        #expect(pm.orderedBoxTokens(in: "bible").contains(PresentationManager.customToken(box.id)))

        // Editing that box afterwards is box-scoped again, not structural.
        let structureAfterAdd = pm.observationTick(structureIn: "bible")
        var edited = box
        edited.text = "changed"
        pm.updateCustomTextBox(edited, in: "bible")
        #expect(pm.customTextBox(id: box.id, in: "bible")?.text == "changed")
        #expect(pm.observationTick(structureIn: "bible") == structureAfterAdd)

        // ...and removing it is structural, and wakes the box's own readers so a
        // view still holding that token stops rendering a box that is gone.
        let boxTick = pm.observationTick(box: PresentationManager.customToken(box.id), in: "bible")
        pm.removeCustomTextBox(id: box.id, in: "bible")
        #expect(pm.observationTick(structureIn: "bible") != structureAfterAdd)
        #expect(pm.observationTick(box: PresentationManager.customToken(box.id), in: "bible") != boxTick)
    }

    @Test func reorderingIsAStructuralChange() {
        let pm = makeTestManager()
        let before = pm.observationTick(structureIn: "bible")
        let token = pm.orderedBoxTokens(in: "bible").first ?? ""

        pm.moveBoxTokenToEdge(token, front: true, in: "bible")

        #expect(pm.observationTick(structureIn: "bible") != before)
        #expect(pm.orderedBoxTokens(in: "bible").last == token)
    }

    @Test func undoInvalidatesEverything() {
        let pm = makeTestManager()
        let verse = PresentationManager.sectionToken(.verseContent)
        let original = pm.boxFrame(for: .verseContent, in: "bible")

        // registerLayoutUndo coalesces bursts, but a fresh manager has never
        // registered, so this first mutation always captures a snapshot.
        pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.5, y: 0.5, width: 0.2, height: 0.2),
                       for: .verseContent, in: "bible")
        #expect(pm.canUndoLayout)

        let boxBefore = pm.observationTick(box: verse, in: "bible")
        let structureBefore = pm.observationTick(structureIn: "bible")
        let chromeBefore = pm.observationTick(chromeIn: "bible")

        pm.undoLayout()

        // A snapshot restore can move anything, so every tier has to fire.
        #expect(pm.observationTick(box: verse, in: "bible") != boxBefore)
        #expect(pm.observationTick(structureIn: "bible") != structureBefore)
        #expect(pm.observationTick(chromeIn: "bible") != chromeBefore)
        #expect(pm.boxFrame(for: .verseContent, in: "bible") == original)
    }

    @Test func narrowReadsStillSeeWholesaleReplacement() {
        let pm = makeTestManager()
        let source = "bible"
        let target = "song"
        let marker = "copied"
        pm.setStaticText(marker, for: .reference, in: source)

        pm.copyProfile(from: source, to: target)

        // The box-scoped getter must not serve a stale value after the profile
        // was replaced out from under it.
        #expect(pm.staticText(for: .reference, in: target) == marker)
    }
}

// MARK: - Observation Dependencies (the real contract)
//
// The tick tests above check the bookkeeping. These check what actually matters:
// given a read, does a given edit invalidate it? `withObservationTracking` sees
// exactly what SwiftUI sees, so a getter filed under the wrong tier fails here
// even if every tick is bumped correctly.
@MainActor struct LayoutObservationDependencyTests {

    /// `onChange` is a non-isolated @Sendable closure, so the flag needs a box.
    /// It fires synchronously on whichever thread mutates — here always the main
    /// actor — so a bare Bool behind @unchecked is honest.
    private final class Flag: @unchecked Sendable { var fired = false }

    /// Runs `read`, then `edit`, and reports whether the read was invalidated.
    private func invalidates(read: () -> Void, edit: () -> Void) -> Bool {
        let flag = Flag()
        withObservationTracking { read() } onChange: { flag.fired = true }
        edit()
        return flag.fired
    }

    @Test func movingABoxDoesNotInvalidateItsSiblingsStyle() {
        let pm = makeTestManager()
        let fired = invalidates {
            _ = pm.resolvedStyle(for: .reference, in: "bible")
        } edit: {
            pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.3, y: 0.3, width: 0.2, height: 0.2),
                           for: .verseContent, in: "bible")
        }
        // resolvedStyle inherits the profile's transform. While that inheritance
        // read the whole profile, every box's style re-resolved on every drag
        // delta — the entire canvas, tens of times a second.
        #expect(fired == false)
    }

    @Test func movingABoxDoesNotInvalidateTheStackingOrder() {
        let pm = makeTestManager()
        let fired = invalidates {
            _ = pm.orderedBoxTokens(in: "bible")
        } edit: {
            pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.4, y: 0.4, width: 0.2, height: 0.2),
                           for: .verseContent, in: "bible")
        }
        // The overlay that draws every handle reads this. If it invalidates, the
        // whole box list rebuilds mid-drag and per-box granularity buys nothing.
        #expect(fired == false)
    }

    @Test func movingABoxDoesNotInvalidateTheBackground() {
        let pm = makeTestManager()
        let fired = invalidates {
            _ = pm.backgroundConfig(for: "bible")
        } edit: {
            pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.1, y: 0.1, width: 0.2, height: 0.2),
                           for: .verseContent, in: "bible")
        }
        #expect(fired == false)
    }

    /// Over the common background a 4:3 page of a PowerPoint file had blue sides.
    @Test func aPageOfAFileStandsOnBlackUnlessMediaHaveABackgroundOfTheirOwn() {
        let pm = makeTestManager(), file = URL(filePath: "/a.pptx")
        let page = PresentationManager.SlideValues(mediaKind: .document, url: file), photo = PresentationManager.SlideValues(mediaKind: .image, url: file)
        var blue = PresentationManager.BackgroundConfig()
        (blue.showColor, blue.colorHex) = (true, "0000FF")
        pm.setBackgroundConfig(blue, for: PresentationManager.commonBackground)
        let look = pm.previewLook(in: "media")
        #expect(look.background(behind: page).config.colorHex == "000000")
        #expect(look.background(behind: page).isTransparent == false)
        #expect(look.background(behind: photo).config.colorHex == "0000FF")
        #expect(look.background(behind: nil).config.colorHex == "0000FF")

        (blue.enabled, blue.colorHex) = (true, "00FF00")
        pm.setBackgroundConfig(blue, for: "media")
        #expect(look.background(behind: page).config.colorHex == "00FF00")
    }

    @Test func aBoxStillHearsAboutItsOwnEdits() {
        let pm = makeTestManager()

        // Without this, every expectation above would pass by simply never
        // observing anything.
        let ownFrame = invalidates {
            _ = pm.boxFrame(for: .verseContent, in: "bible")
        } edit: {
            pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.6, y: 0.6, width: 0.2, height: 0.2),
                           for: .verseContent, in: "bible")
        }
        #expect(ownFrame)

        let ownStyle = invalidates {
            _ = pm.resolvedStyle(for: .verseContent, in: "bible")
        } edit: {
            var style = pm.boxStyle(for: .verseContent, in: "bible")
            style.fontSize = style.fontSize + 3
            pm.setBoxStyle(style, for: .verseContent, in: "bible")
        }
        #expect(ownStyle)
    }

    @Test func chromeEditsStillReachTheBoxesThatInheritThem() {
        let pm = makeTestManager()

        // Boxes inherit the profile transform, so a chrome change MUST reach a
        // box's resolved style — the mirror image of the first test, and the
        // half that a too-narrow classification would break.
        let fired = invalidates {
            _ = pm.resolvedStyle(for: .reference, in: "bible")
        } edit: {
            var options = pm.contentOptions(for: "bible")
            options.referenceUppercase = !options.referenceUppercase
            pm.setContentOptions(options, for: "bible")
        }
        #expect(fired)
    }

    @Test func addingABoxInvalidatesTheStackingOrder() {
        let pm = makeTestManager()
        let fired = invalidates {
            _ = pm.orderedBoxTokens(in: "bible")
        } edit: {
            _ = pm.addCustomTextBox(in: "bible")
        }
        #expect(fired)
    }
}

// MARK: - Test isolation
@MainActor struct TestIsolationTests {

    /// The guard on the whole arrangement. The test host runs inside the real app
    /// bundle, so a manager built on `.standard` writes the operator's actual
    /// settings — running the suite used to overwrite real saved layouts. If
    /// someone reintroduces `UserDefaults.standard` inside PresentationManager,
    /// or builds one with `PresentationManager()` in a test, this fails.
    @Test func aTestManagerNeverWritesTheRealDefaults() {
        let key = "pm_fontSize"
        let real = UserDefaults.standard
        let before = real.object(forKey: key) as? Double

        let pm = makeTestManager()
        pm.fontSize = 123.456
        pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.5, y: 0.5, width: 0.2, height: 0.2),
                       for: .verseContent, in: "bible")
        pm.storeLookNow()

        #expect(real.object(forKey: key) as? Double == before)
        #expect(pm.defaults.double(forKey: key) == 123.456)
        #expect(pm.defaults.data(forKey: "pm_layoutProfiles") != nil)
    }

    /// Two managers must not see each other — that independence is what makes the
    /// suite order-insensitive.
    @Test func separateTestManagersDoNotShareState() {
        let a = makeTestManager()
        let b = makeTestManager()

        a.setStaticText("only-in-a", for: .reference, in: "bible")

        #expect(a.staticText(for: .reference, in: "bible") == "only-in-a")
        #expect(b.staticText(for: .reference, in: "bible") != "only-in-a")
    }
}

// MARK: - Font picker laziness
//
// There are ~200 installed font families and the Text tab holds two pickers over
// them. A SwiftUI Picker builds every item the moment it appears, which is what
// made switching to that tab lag. These lock the deferral in: if someone swaps
// the control back for an eager Picker, or stops collapsing after close, the
// item counts here change.
@MainActor struct FontFamilyPickerTests {

    private final class Box: @unchecked Sendable { var value: String; init(_ v: String) { value = v } }

    private func makePicker(_ box: Box) -> FontFamilyPicker {
        FontFamilyPicker(
            leading: [("", "Global"), ("System", "System")],
            selection: Binding(get: { box.value }, set: { box.value = $0 })
        )
    }

    private func attached(_ picker: FontFamilyPicker) -> (FontFamilyPicker.Coordinator, NSPopUpButton, NSMenu) {
        let coordinator = picker.makeCoordinator()
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        let menu = NSMenu()
        menu.delegate = coordinator
        button.menu = menu
        coordinator.attach(button)
        return (coordinator, button, menu)
    }

    @Test func theMenuHoldsOnlyTheVisibleItemUntilItIsOpened() {
        let box = Box("Helvetica")
        let (coordinator, button, menu) = attached(makePicker(box))

        // Closed: exactly the one item the control shows. This is the whole
        // point — enumerating the families costs ~268 ms on first call, so it
        // must not happen just because the Text tab appeared.
        #expect(menu.numberOfItems == 1)
        #expect(menu.item(at: 0)?.title == "Helvetica")

        // Opening builds the lot: the 2 leading options + every family.
        coordinator.menuWillOpen(menu)
        coordinator.menuNeedsUpdate(menu)
        #expect(menu.numberOfItems == 2 + FontFamilies.all.count)
        #expect(button.indexOfSelectedItem >= 0)
    }

    @Test func pickingAFamilyWritesThroughTheBinding() throws {
        let box = Box("Helvetica")
        let (coordinator, button, menu) = attached(makePicker(box))

        coordinator.menuWillOpen(menu)
        coordinator.menuNeedsUpdate(menu)
        let family = try #require(FontFamilies.all.first)
        button.selectItem(at: 2)          // the first real family
        coordinator.selectionChanged(button)

        #expect(box.value == family)
    }

    @Test func anInheritedSelectionShowsItsLeadingTitle() {
        // "" is the inherit sentinel — the closed control must read "Global",
        // not an empty button.
        let box = Box("")
        let (_, _, menu) = attached(makePicker(box))

        #expect(menu.numberOfItems == 1)
        #expect(menu.item(at: 0)?.title == "Global")
    }
}

// MARK: - Font family enumeration
@MainActor struct FontFamiliesTests {

    /// ~268 ms on the first call, 0.1 ms after — so it must be computed once and
    /// never from a view initialiser. This asserts the shape, not the timing.
    @Test func theListIsNonEmptyStableAndSorted() {
        let first = FontFamilies.all
        #expect(!first.isEmpty)
        #expect(first == first.sorted())
        // System-internal families (".AppleSystemUIFont") are hidden, matching
        // what NSFontManager.availableFontFamilies used to return.
        #expect(first.allSatisfy { !$0.hasPrefix(".") })
        // Same array object semantics on a second read: computed once.
        #expect(FontFamilies.all == first)
    }

    @Test func warmingIsSafeToCallRepeatedly() {
        FontFamilies.warm()
        FontFamilies.warm()
        #expect(!FontFamilies.all.isEmpty)
    }
}

// MARK: - Slider snapping
//
// `Slider(value:in:step:)` renders an NSSlider with one tick mark PER STEP, and
// that dominated the Theme Editor: eight sliders cost ~2400 ms with `step:` and
// ~60 ms with the value snapped in the binding instead. A `0...1 step: 0.01`
// slider asks AppKit for a hundred tick marks. These lock the replacement's
// behaviour, since the whole point is that it snaps exactly like `step:` did.
@MainActor struct SnappedBindingTests {

    private final class Box: @unchecked Sendable { var v: Double; init(_ x: Double) { v = x } }

    private func binding(_ box: Box) -> Binding<Double> {
        Binding(get: { box.v }, set: { box.v = $0 })
    }

    @Test func itRoundsToTheNearestMultiple() {
        let box = Box(0)
        let b = binding(box).snapped(2)

        b.wrappedValue = 31.4
        #expect(box.v == 32)
        b.wrappedValue = 30.9
        #expect(box.v == 30)
        b.wrappedValue = 61
        #expect(box.v == 62)
    }

    @Test func itHandlesFractionalStepsAndNegatives() {
        let box = Box(0)
        #expect(binding(box).snapped(0.5).wrappedValue == 0)

        binding(box).snapped(0.5).wrappedValue = -1.7
        #expect(box.v == -1.5)

        // The per-box styles use -1 as the "inherit" sentinel; snapping must not
        // drift it, or a customised box would silently stop inheriting.
        binding(box).snapped(0.1).wrappedValue = -1.0
        #expect(box.v == -1.0)
    }

    @Test func aZeroStepIsAPassthroughRatherThanADivideByZero() {
        let box = Box(0)
        binding(box).snapped(0).wrappedValue = 3.7
        #expect(box.v == 3.7)
    }

    @Test func anUnchangedValueIsNotWrittenBack() {
        // These bindings sit on properties that persist in didSet, so a redundant
        // write is a redundant UserDefaults hit on every drag frame.
        let box = Box(10)
        var writes = 0
        let counting = Binding<Double>(get: { box.v }, set: { box.v = $0; writes += 1 })

        counting.snapped(2).wrappedValue = 10.4   // snaps to 10, already 10
        #expect(writes == 0)

        counting.snapped(2).wrappedValue = 11.4   // snaps to 12
        #expect(writes == 1)
        #expect(box.v == 12)
    }
}

// MARK: - Auto-fit cache
//
// The fit key quantises geometry so a gesture's worth of near-identical requests
// collapses onto one entry: measured 4.4 ms per delta while resizing a box before,
// 1.6 ms after, and a whole resize drag from 177 ms to 65 ms. Quantisation is only
// sound because it rounds in the SAFE direction — box and cap DOWN, padding and
// line spacing UP — so a reused fit always belongs to a box at least as tight as
// the real one. These tests hold that property.
@MainActor struct AutoFitCacheTests {

    private let verse = """
    Fiindcă atât de mult a iubit Dumnezeu lumea, că a dat pe singurul Lui Fiu, \
    pentru ca oricine crede în El să nu piară, ci să aibă viața veșnică.
    """

    private func fit(_ pm: PresentationManager, w: Double, h: Double,
                     max: CGFloat = 60, padding: CGFloat = 20) -> CGFloat {
        pm.fitter.size(text: verse, boxSize: CGSize(width: w, height: h), maxSize: max, padding: padding, fontName: "System", lineSpacing: 1.2)
    }

    @Test func itIsDeterministic() {
        let pm = makeTestManager()
        pm.autoFitVerseFont = true
        let a = fit(pm, w: 900, h: 240)

        // A second manager has a cold cache: the answer must come from the inputs,
        // not from whichever real size happened to populate the entry first.
        let other = makeTestManager()
        other.autoFitVerseFont = true
        #expect(fit(other, w: 900, h: 240) == a)
        #expect(fit(pm, w: 900, h: 240) == a)
    }

    @Test func subPointDifferencesShareOneAnswer() {
        let pm = makeTestManager()
        pm.autoFitVerseFont = true
        let base = fit(pm, w: 900, h: 240)

        // Within one point of box: the same entry, which is what makes a resize
        // gesture cheap.
        #expect(fit(pm, w: 900, h: 240.4) == base)
        #expect(fit(pm, w: 900.9, h: 240.9) == base)
    }

    @Test func aTighterBoxNeverYieldsALargerFont() {
        let pm = makeTestManager()
        pm.autoFitVerseFont = true

        // Monotonic in height, which is what "safe direction" means in practice:
        // rounding the box down can only ever shrink the answer.
        var previous = fit(pm, w: 900, h: 120)
        for h in stride(from: 140.0, through: 400.0, by: 20.0) {
            let current = fit(pm, w: 900, h: h)
            #expect(current >= previous)
            previous = current
        }
    }

    @Test func theResultStaysWithinItsBounds() {
        let pm = makeTestManager()
        pm.autoFitVerseFont = true

        // Never above the cap, never below the 10 pt floor.
        #expect(fit(pm, w: 900, h: 240, max: 60) <= 60)
        #expect(fit(pm, w: 200, h: 30, max: 60) >= 10)
        // A box with room to spare returns the cap untouched.
        #expect(fit(pm, w: 3000, h: 2000, max: 40) == 40)
    }

    /// Whether a box fits is the caller's decision (its resolved style); the
    /// global switch is only the default for boxes that do not say. A box set
    /// to fit must shrink with the global switch off.
    @Test func theGlobalSwitchDoesNotOverrideABoxSetToFit() {
        let pm = makeTestManager()
        pm.autoFitVerseFont = false
        #expect(fit(pm, w: 100, h: 20, max: 72) < 72)
    }

    @Test func aHotEntrySurvivesAFloodOfNewOnes() {
        let pm = makeTestManager()
        pm.autoFitVerseFont = true
        let hot = fit(pm, w: 900, h: 240)

        // Eviction used to be removeAll, so one resize gesture's junk keys threw
        // away the entries the live output was using. Oldest-first keeps this one.
        for i in 0..<600 { _ = fit(pm, w: 900, h: 300 + Double(i)) }

        #expect(fit(pm, w: 900, h: 240) == hot)
    }
}

// MARK: - Module → layout profile
//
// Media became a layout profile long after the two switches that mapped module to
// profile were written, and neither picked it up — so opening the Theme Editor
// from Media edited whichever profile happened to be last touched. The mapping now
// lives on SidebarItem, and these hold it exhaustively so the next module added
// cannot slip through the same way.
@MainActor struct SidebarProfileMappingTests {

    @Test func everyContentModuleMapsToAProfile() throws {
        for item in AppState.SidebarItem.library {
            let key = try #require(item.layoutProfileKey)
            #expect(PresentationManager.profileKeys.contains(key),
                    "\(item.rawValue) maps to '\(key)', which is not a profile")
        }
    }

    @Test func mediaEditsTheMediaProfile() {
        #expect(AppState.SidebarItem.media.layoutProfileKey == "media")
        #expect(AppState.SidebarItem.bible.layoutProfileKey == "bible")
        #expect(AppState.SidebarItem.songs.layoutProfileKey == "song")
        #expect(AppState.SidebarItem.customSlides.layoutProfileKey == "text")
    }

    @Test func theServiceAndTheHistoryOwnNoProfile() {
        // Schedule mixes content types — each item renders with its own profile, so
        // entering it must NOT repoint the editor.
        #expect(AppState.SidebarItem.schedule.layoutProfileKey == nil)
        #expect(AppState.SidebarItem.history.layoutProfileKey == nil)
    }

    @Test func everyProfileIsReachableFromSomeModule() {
        // The other direction: a profile no module opens would be unreachable in
        // the editor except through the header picker.
        let reachable = Set(AppState.SidebarItem.allCases.compactMap(\.layoutProfileKey))
        for key in PresentationManager.profileKeys {
            #expect(reachable.contains(key), "no module opens the '\(key)' profile")
        }
    }

    @Test func theMediaProfileShipsItsTextBoxesHidden() {
        // The media is the content, so every built-in TEXT box starts hidden —
        // they are overlays. It does carry one media casetă: the live one, full
        // bleed, which is what the module's media renders into.
        let profile = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        for section in TextBoxSection.allCases {
            #expect(profile.visibility[section.rawValue] != true,
                    "\(section.rawValue) should start hidden in the media profile")
        }
        #expect(profile.mediaBoxes.count == 1)
        #expect(profile.mediaBoxes.first?.sourceRaw == "live")
        #expect(PresentationManager.relevantSections(for: "media") == [.verseContent, .reference, .subtitle])
    }
}

/// What a presenter LOOKS like, read off the manager rather than off a payload.
///
/// Deliberately a second, independent listing of the same fields
/// `captureThemePayload` reads. That duplication is the point: comparing two
/// payloads only proves the file survived the trip, while comparing two managers
/// proves capture and apply are BOTH complete. A field that capture writes and
/// apply forgets is invisible to the first and caught by the second.
@MainActor struct ThemeLookSnapshot: Equatable {
    var fontSize = 0.0, fontName = "", textColorHex = "", textAlignmentRaw = ""
    var lineSpacing = 0.0, padding = 0.0
    var shadowEnabled = false, shadowRadius = 0.0, shadowColorHex = ""
    var letterTracking = 0.0
    var wocStyleEnabled = false, wocColorHex = ""
    var autoFitVerseFont = false
    var globalWeightRaw = "", globalVAlignRaw = "", globalTextOpacity = 0.0
    var backgroundEnabled = false, backgroundStaysOnHide = false
    var backgroundColorHex = "", backgroundOpacity = 0.0
    var useBackgroundImage = false, backgroundMediaTypeRaw = ""
    var profiles: [String: PresentationManager.LayoutProfile] = [:]

    init(_ pm: PresentationManager) {
        fontSize = pm.fontSize; fontName = pm.fontName
        textColorHex = pm.textColorHex
        textAlignmentRaw = pm.textAlignmentRaw
        lineSpacing = pm.lineSpacing; padding = pm.padding
        shadowEnabled = pm.shadowEnabled; shadowRadius = pm.shadowRadius
        shadowColorHex = pm.shadowColorHex
        letterTracking = pm.letterTracking
        wocStyleEnabled = pm.wocStyleEnabled; wocColorHex = pm.wocColorHex
        autoFitVerseFont = pm.autoFitVerseFont
        globalWeightRaw = pm.globalWeightRaw; globalVAlignRaw = pm.globalVAlignRaw
        globalTextOpacity = pm.globalTextOpacity
        backgroundEnabled = pm.background.showColor
        backgroundStaysOnHide = pm.backgroundStaysOnHide
        backgroundColorHex = pm.background.colorHex
        backgroundOpacity = pm.background.opacity
        useBackgroundImage = pm.background.useImage
        backgroundMediaTypeRaw = pm.background.mediaTypeRaw
        // Bookmarks legitimately differ: export strips them and import rebuilds
        // them against the copied files, so a bookmark comparison would fail on
        // a difference that is the format working correctly.
        profiles = pm.profiles.mapValues { profile in
            var stripped = profile
            stripped.background.imageBookmark = nil
            for index in stripped.mediaBoxes.indices { stripped.mediaBoxes[index].bookmarkData = nil }
            return stripped
        }
    }
}

// MARK: - Theme export / import round trip
//
// "Exports fully and imports fully" is a claim that has to be demonstrated, not
// asserted: a theme carries all four presenters' profiles, every box, every style,
// backgrounds, transitions, colours and scopes. A field added to LayoutProfile and
// forgotten in ThemePayload would vanish silently on export.
@MainActor struct ThemeRoundTripTests {

    private func tempPackage() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("tp-roundtrip-\(UUID().uuidString).tptheme")
    }

    /// Every payload-level global set away from its default.
    ///
    /// `decorate` only ever touched the per-presenter profiles, which left all
    /// twenty-four globals sitting at their defaults on BOTH sides of the
    /// comparison — the payload test passed them for free. `assertFullyCustomized`
    /// in `theFixtureLeavesNothingAtItsDefault` now keeps this honest.
    private func decorateGlobals(_ pm: PresentationManager) {
        pm.fontSize = 96
        pm.fontName = "Georgia"
        pm.textColorHex = "FFEEDD"
        pm.textAlignmentRaw = "leading"
        pm.lineSpacing = 14
        pm.padding = 72
        pm.shadowEnabled = false
        pm.shadowRadius = 9
        pm.shadowColorHex = "112233"
        pm.letterTracking = 1.5
        pm.wocStyleEnabled = false
        pm.wocColorHex = "CC2200"
        pm.autoFitVerseFont = true
        pm.globalWeightRaw = "bold"
        pm.globalVAlignRaw = "top"
        pm.globalTextOpacity = 0.85
        pm.backgroundStaysOnHide = false
        pm.background.showColor = false
        pm.background.colorHex = "0A0B0C"
        pm.background.opacity = 0.55   // NOT 0.7 — that is PresentationDefaults.backgroundOpacity
        pm.background.useImage = true
        pm.background.mediaTypeRaw = "video"
    }

    /// Marks every profile distinctly so a cross-profile mix-up cannot pass.
    private func decorate(_ pm: PresentationManager) {
        for (i, key) in PresentationManager.profileKeys.enumerated() {
            pm.mutateProfile(key) { p in
                p.frames[TextBoxSection.verseContent.rawValue] =
                    PresentationManager.TextBoxFrame(x: 0.1 + Double(i) / 20.0, y: 0.2,
                                                     width: 0.5, height: 0.3)
                p.staticTexts[TextBoxSection.reference.rawValue] = "static-\(key)"
                p.sources[TextBoxSection.reference.rawValue] = "static"
                p.displayOn[TextBoxSection.reference.rawValue] = "first"
                p.boxColors["section:" + TextBoxSection.reference.rawValue] = "#A1B2C\(i)"
                p.transitionInRaw = "zoomIn"
                p.transitionChangeRaw = "blur"
                p.transitionOutRaw = "fall"
                p.transitionInDuration = 0.4 + Double(i) / 10.0
                p.background.enabled = true
                p.background.showColor = true
                p.background.colorHex = "11223\(i)"
                p.background.opacity = 0.5
                p.options.textTransformRaw = "upper"

                var custom = PresentationManager.CustomTextBox()
                custom.text = "custom-\(key)"
                custom.frame = PresentationManager.TextBoxFrame(x: 0.3, y: 0.4, width: 0.2, height: 0.1)
                custom.style.isCustomized = true
                custom.style.fontSize = 44
                p.customTextBoxes = [custom]

                var media = PresentationManager.MediaBox()
                media.fileName = "clip-\(key).mp4"
                media.mediaTypeRaw = "video"
                media.frame = PresentationManager.TextBoxFrame(x: 0.05, y: 0.05, width: 0.3, height: 0.2)
                media.opacity = 0.8
                p.mediaBoxes = [media]

                p.boxOrder = ["media:" + media.id.uuidString,
                              "section:" + TextBoxSection.reference.rawValue,
                              "custom:" + custom.id.uuidString]

                // The remaining LayoutProfile fields, which nothing set before.
                p.visibility[TextBoxSection.subtitle.rawValue] = false
                var style = PresentationManager.BoxTextStyle()
                style.isCustomized = true
                style.fontSize = 30 + Double(i)
                p.styles[TextBoxSection.verseContent.rawValue] = style
                p.sourceFormats[TextBoxSection.reference.rawValue] = "short"
                p.transitionDurationOverride = 0.7
                p.transitionChangeDuration = 0.25 + Double(i) / 10.0
                p.transitionOutDuration = 0.9
                var boxTransition = PresentationManager.BoxTransition()
                boxTransition.isCustomized = true
                boxTransition.inRaw = "slideUp"
                boxTransition.changeRaw = "fade"
                boxTransition.outRaw = "fall"
                boxTransition.delay = 0.2
                boxTransition.duration = 0.6
                p.boxTransitionOverrides["section:" + TextBoxSection.reference.rawValue] = boxTransition
                p.removedSections = [TextBoxSection.chords.rawValue]
                // Deliberately removed, which is the ONLY thing that stops
                // the casetă from being given back when the theme is
                // applied. Without it the media profile legitimately gains a box
                // on apply and the comparison would be about healing, not about
                // whether the flag itself survived.
                p.liveMediaRemoved = true
                var text = PresentationManager.CommonText()
                text.fontSize = 61 + Double(i)
                text.fontName = "Georgia"
                p.text = text
            }
        }
    }

    @Test func everyProfileSurvivesExportAndImport() async throws {
        let source = makeTestManager()
        decorate(source)
        _ = source.saveCurrentAsTheme(named: "RoundTrip")
        let saved = try #require(source.themes.first(where: { $0.name == "RoundTrip" }))

        let package = tempPackage()
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        // A DIFFERENT manager, so nothing can leak through shared state.
        let target = makeTestManager()
        let imported = try await target.importTheme(from: package)

        #expect(imported.name == "RoundTrip")
        for key in PresentationManager.profileKeys {
            let a = try #require(saved.payload.profiles[key], "exported \(key)")
            let b = try #require(imported.payload.profiles[key], "imported \(key)")

            #expect(a.frames == b.frames, "frames differ for \(key)")
            #expect(a.staticTexts == b.staticTexts, "static texts differ for \(key)")
            #expect(a.sources == b.sources, "sources differ for \(key)")
            #expect(a.displayOn == b.displayOn, "slide scopes differ for \(key)")
            #expect(a.boxColors == b.boxColors, "box colours differ for \(key)")
            #expect(a.boxOrder == b.boxOrder, "stacking order differs for \(key)")
            #expect(a.options == b.options, "content options differ for \(key)")
            #expect(a.transitionInRaw == b.transitionInRaw, "in transition differs for \(key)")
            #expect(a.transitionChangeRaw == b.transitionChangeRaw)
            #expect(a.transitionOutRaw == b.transitionOutRaw)
            #expect(a.transitionInDuration == b.transitionInDuration)

            // Backgrounds: everything but the bookmark, which is re-made on import
            // against the file copied into the container.
            #expect(a.background.enabled == b.background.enabled)
            #expect(a.background.showColor == b.background.showColor)
            #expect(a.background.colorHex == b.background.colorHex, "bg colour differs for \(key)")
            #expect(a.background.opacity == b.background.opacity)

            #expect(a.customTextBoxes.count == b.customTextBoxes.count, "custom box count for \(key)")
            let ca = try #require(a.customTextBoxes.first), cb = try #require(b.customTextBoxes.first)
            #expect(ca.id == cb.id, "custom box identity must survive — boxOrder refers to it")
            #expect(ca.text == cb.text)
            #expect(ca.frame == cb.frame)
            #expect(ca.style.fontSize == cb.style.fontSize)

            #expect(a.mediaBoxes.count == b.mediaBoxes.count, "media box count for \(key)")
            let ma = try #require(a.mediaBoxes.first), mb = try #require(b.mediaBoxes.first)
            #expect(ma.id == mb.id, "media box identity must survive")
            #expect(ma.fileName == mb.fileName)
            #expect(ma.mediaTypeRaw == mb.mediaTypeRaw)
            #expect(ma.frame == mb.frame)
            #expect(ma.opacity == mb.opacity)
        }
    }

    /// What a theme actually promises: the presenter ends up LOOKING the same on
    /// the other machine.
    ///
    /// `theWholePayloadIsPreserved` stops one step short of that — it compares
    /// the saved payload with the imported payload and never applies either, so
    /// putting it on is not under test at all. A field that is saved and then
    /// forgotten when the theme is put on passes it every time.
    /// Going manager → capture → export → import → apply → manager closes both
    /// halves at once.
    @Test func applyingAnImportedThemeRestoresTheManagerItCameFrom() async throws {
        let source = makeTestManager()
        decorateGlobals(source)
        decorate(source)
        _ = source.saveCurrentAsTheme(named: "Exact")
        let saved = try #require(source.themes.first(where: { $0.name == "Exact" }))
        let before = ThemeLookSnapshot(source)

        let package = tempPackage()
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        let target = makeTestManager()
        let imported = try await target.importTheme(from: package)
        target.applyTheme(id: imported.id)

        #expect(ThemeLookSnapshot(target) == before)
    }

    /// G3 — the fixture itself. Without this, the two tests above keep passing as
    /// `ThemePayload` and `LayoutProfile` grow fields nobody decorates.
    @Test func theFixtureLeavesNothingAtItsDefault() throws {
        let pm = makeTestManager()
        decorateGlobals(pm)
        decorate(pm)
        _ = pm.saveCurrentAsTheme(named: "Fixture")
        let payload = try #require(pm.themes.first(where: { $0.name == "Fixture" })).payload

        assertFullyCustomized(
            payload, comparedTo: PresentationManager.ThemePayload(),
            // The bookmark is UserDefaults state, not a look; the theme tests
            // deliberately reference no image, and `importReportsAssetsItCouldNotFind`
            // covers the asset path.
            exempt: ["backgroundImageBookmark"],
            label: "ThemePayload")

        for key in PresentationManager.profileKeys {
            let profile = try #require(payload.profiles[key], "profile \(key)")
            assertFullyCustomized(
                profile, comparedTo: PresentationManager.LayoutProfile(),
                label: "LayoutProfile[\(key)]")
        }
    }

    /// G4 — plan §4.4. `importTheme` has no identity check at all, so the same
    /// package opened twice is two themes. §4.2 settles what it should do: the
    /// payload already carries a stable theme `id`, so same id means Replace —
    /// re-importing a package IS updating it.
    @Test
    func importingTheSameThemeTwiceIsANoOp() async throws {
        let source = makeTestManager()
        decorate(source)
        _ = source.saveCurrentAsTheme(named: "Galaxie")
        let saved = try #require(source.themes.first(where: { $0.name == "Galaxie" }))
        let package = tempPackage()
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        let target = makeTestManager()
        let baseline = target.themes.count
        _ = try await target.importTheme(from: package)
        _ = try await target.importTheme(from: package)

        #expect(target.themes.count == baseline + 1,
                "the same package imported twice produced \(target.themes.map(\.name).suffix(3))")
    }

    @Test func theWholePayloadIsPreserved() async throws {
        // The blunt instrument, and the one that catches a NEW LayoutProfile field
        // nobody wired into the archive: compare the encoded payloads outright.
        let source = makeTestManager()
        decorate(source)
        _ = source.saveCurrentAsTheme(named: "Exact")
        let saved = try #require(source.themes.first(where: { $0.name == "Exact" }))

        let package = tempPackage()
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        let target = makeTestManager()
        let imported = try await target.importTheme(from: package)

        // Bookmarks legitimately differ: export strips them, import re-creates them
        // against the copied files. Clear them and everything else must match.
        func normalised(_ p: PresentationManager.ThemePayload) -> Data? {
            var payload = p
            payload.background.imageBookmark = nil
            for (key, var prof) in payload.profiles {
                prof.background.imageBookmark = nil
                for i in prof.mediaBoxes.indices { prof.mediaBoxes[i].bookmarkData = nil }
                payload.profiles[key] = prof
            }
            let enc = JSONEncoder()
            enc.outputFormatting = [.sortedKeys]
            return try? enc.encode(payload)
        }

        let a = try #require(normalised(saved.payload))
        let b = try #require(normalised(imported.payload))
        #expect(a == b, "payload changed across export/import")
    }

    @Test func importReportsAssetsItCouldNotFind() async throws {
        let source = makeTestManager()
        _ = source.saveCurrentAsTheme(named: "NoAssets")
        let saved = try #require(source.themes.first(where: { $0.name == "NoAssets" }))
        let package = tempPackage()
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        let target = makeTestManager()
        _ = try await target.importTheme(from: package)
        // Nothing was referenced, so nothing may be reported missing — the list
        // must not accumulate stale entries from an earlier import either.
        #expect(target.lastThemeImportSkippedAssets.isEmpty)
    }
}

// MARK: - Copy layout between presenters
@MainActor struct CopyProfileTests {

    @Test func sectionsTheTargetCannotShowAreDropped() {
        let pm = makeTestManager()
        // Bible has a translation box; Songs does not.
        pm.setStaticText("translation", for: .translationName, in: "bible")
        pm.setBoxFrame(PresentationManager.TextBoxFrame(x: 0.4, y: 0.4, width: 0.2, height: 0.1),
                       for: .translationName, in: "bible")

        pm.copyProfile(from: "bible", to: "song")

        // Carried across, it would sit in the theme and reappear if that layout
        // were copied onward to a presenter that DOES have the section.
        let song = pm.profile("song")
        #expect(song.staticTexts[TextBoxSection.translationName.rawValue] == nil)
        #expect(song.frames[TextBoxSection.translationName.rawValue] == nil)
        #expect(!song.boxOrder.contains("section:" + TextBoxSection.translationName.rawValue))
    }

    @Test func sectionsTheTargetDoesHaveComeAcross() {
        let pm = makeTestManager()
        pm.setStaticText("carried", for: .reference, in: "bible")
        pm.copyProfile(from: "bible", to: "song")
        #expect(pm.staticText(for: .reference, in: "song") == "carried")
    }

    @Test func customAndMediaBoxesAlwaysCarry() {
        let pm = makeTestManager()
        let custom = pm.addCustomTextBox(in: "bible")
        pm.copyProfile(from: "bible", to: "media")
        // They belong to no fixed slot, so no presenter can reject them.
        #expect(pm.customTextBox(id: custom.id, in: "media") != nil)
    }

    @Test func theTargetKeepsItsOwnDefaultsForWhatItDidNotReceive() {
        let pm = makeTestManager()
        pm.copyProfile(from: "bible", to: "media")
        // Media ships every text box hidden; copying a Bible layout onto it must not
        // silently un-hide boxes by leaving their visibility unset.
        for section in PresentationManager.relevantSections(for: "media") {
            #expect(pm.profile("media").visibility[section.rawValue] != nil,
                    "\(section.rawValue) lost its visibility entry")
        }
    }

    @Test func copyingOntoItselfIsANoOp() {
        let pm = makeTestManager()
        pm.setStaticText("keep", for: .reference, in: "bible")
        pm.copyProfile(from: "bible", to: "bible")
        #expect(pm.staticText(for: .reference, in: "bible") == "keep")
    }
}

// MARK: - Deleting and restoring built-in casetes
//
// Built-ins used to only ever hide, so the trash on them was a lie. They delete
// now, which is only safe because they come back with their layout intact — these
// hold both halves of that bargain.
@MainActor struct RemovableSectionTests {

    @Test func aDeletedSectionLeavesThePresentersList() {
        let pm = makeTestManager()
        let token = PresentationManager.sectionToken(.reference)
        #expect(pm.orderedBoxTokens(in: "bible").contains(token))

        pm.removeSection(.reference, in: "bible")

        #expect(!pm.orderedBoxTokens(in: "bible").contains(token))
        #expect(pm.isSectionRemoved(.reference, in: "bible"))
    }

    @Test func deletedIsNotTheSameAsHidden() {
        let pm = makeTestManager()
        pm.setSectionVisible(false, for: .reference, in: "bible")

        // Hidden: still a casetă, still listed, the eye brings it back.
        #expect(pm.orderedBoxTokens(in: "bible").contains(PresentationManager.sectionToken(.reference)))
        #expect(!pm.isSectionRemoved(.reference, in: "bible"))
        #expect(pm.restorableSections(in: "bible").isEmpty)
    }

    @Test func restoringBringsTheLayoutBackRatherThanResettingIt() {
        let pm = makeTestManager()
        let frame = PresentationManager.TextBoxFrame(x: 0.33, y: 0.44, width: 0.2, height: 0.1)
        pm.setBoxFrame(frame, for: .reference, in: "bible")
        pm.setStaticText("keep me", for: .reference, in: "bible")

        pm.removeSection(.reference, in: "bible")
        pm.restoreSection(.reference, in: "bible")

        #expect(pm.boxFrame(for: .reference, in: "bible") == frame)
        #expect(pm.staticText(for: .reference, in: "bible") == "keep me")
        // And visible, or it would return looking broken.
        #expect(pm.isSectionVisible(.reference, in: "bible"))
    }

    @Test func onlyDeletedSectionsAreOfferedBack() {
        let pm = makeTestManager()
        #expect(pm.restorableSections(in: "bible").isEmpty)

        pm.removeSection(.subtitle, in: "bible")
        #expect(pm.restorableSections(in: "bible") == [.subtitle])

        pm.restoreSection(.subtitle, in: "bible")
        #expect(pm.restorableSections(in: "bible").isEmpty)
    }

    @Test func aPresenterNeverOffersASectionItDoesNotHave() {
        let pm = makeTestManager()
        // Songs has no Bible translation box, so removing it must not make it
        // appear in Songs' restore menu.
        pm.removeSection(.translationName, in: "song")
        #expect(!pm.restorableSections(in: "song").contains(.translationName))
    }

    @Test func removalIsPerPresenter() {
        let pm = makeTestManager()
        pm.removeSection(.reference, in: "bible")
        #expect(pm.orderedBoxTokens(in: "song")
            .contains(PresentationManager.sectionToken(.reference)))
    }

    @Test func removalSurvivesAThemeRoundTrip() async throws {
        let source = makeTestManager()
        source.removeSection(.subtitle, in: "bible")
        _ = source.saveCurrentAsTheme(named: "Removed")
        let saved = try #require(source.themes.first(where: { $0.name == "Removed" }))

        let package = FileManager.default.temporaryDirectory
            .appendingPathComponent("tp-removed-\(UUID().uuidString).tptheme")
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        let target = makeTestManager()
        let imported = try await target.importTheme(from: package)
        #expect(imported.payload.profiles["bible"]?.removedSections == [TextBoxSection.subtitle.rawValue])
    }
}
