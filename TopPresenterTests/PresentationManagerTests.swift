//
//  PresentationManagerTests.swift
//  TopPresenterTests
//
//  What the presentation manager keeps, resolves and takes over from older builds.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - PresentationManager Tests

// MainActor: PresentationManager drives NSWindow/NSScreen (AppKit is main-thread-only),
// and Swift Testing otherwise runs test functions on background threads.
@MainActor
struct PresentationManagerTests {
    @Test func freezeSnapshotsCurrentValues() {
        let pm = makeTestManager()
        pm.fontSize = 72.0
        pm.fontName = "Helvetica"

        pm.toggleFreeze()

        #expect(pm.isFrozen == true)
        #expect(pm.outputLook.text.fontSize == 72)
        #expect(pm.outputLook.text.fontName == "Helvetica")

        // Changing live values shouldn't affect output while frozen
        pm.fontSize = 48.0
        #expect(pm.outputLook.text.fontSize == 72)
    }

    @Test func unfreezeRestoresLiveValues() {
        let pm = makeTestManager()
        pm.fontSize = 72.0
        pm.toggleFreeze()
        pm.fontSize = 48.0

        pm.toggleFreeze() // unfreeze

        #expect(pm.isFrozen == false)
        #expect(pm.outputLook.text.fontSize == 48)
    }

    @Test func clearOutputResetsFreezeAndBlack() {
        let pm = makeTestManager()
        pm.showBibleVerse(text: "Test", reference: "Gen 1:1")
        pm.toggleFreeze()
        pm.toggleBlack()

        pm.clearOutput()

        #expect(pm.isFrozen == false)
        #expect(pm.isBlackScreen == false)
        #expect(pm.liveContent.isLive == false)
        #expect(pm.liveContent.mainText == "")
    }

    // MARK: - Language

    @Test func languageOverrideWritesApplePreferredLanguages() {
        let d = UserDefaults.standard
        let savedSetting = d.string(forKey: AppLanguage.settingKey)
        let savedApple = d.array(forKey: AppLanguage.overrideKey)
        defer {
            if let s = savedSetting { d.set(s, forKey: AppLanguage.settingKey) }
            else { d.removeObject(forKey: AppLanguage.settingKey) }
            if let a = savedApple { d.set(a, forKey: AppLanguage.overrideKey) }
            else { d.removeObject(forKey: AppLanguage.overrideKey) }
        }

        AppLanguage.apply(.system)
        AppLanguage.apply(.fr)
        #expect(AppLanguage.current == .fr)
        // AppleLanguages is a GLOBAL key: reading it back returns the resolved
        // preferred-language list, not the array verbatim. What matters is that
        // our override sits at the front of it.
        let preferred = d.array(forKey: AppLanguage.overrideKey) as? [String] ?? []
        #expect(preferred.first?.hasPrefix("fr") == true)

        AppLanguage.apply(.system)                      // back to following macOS
        #expect(AppLanguage.current == .system)
        #expect(d.object(forKey: AppLanguage.overrideKey) == nil ||
                (d.array(forKey: AppLanguage.overrideKey) as? [String])?.first?.hasPrefix("fr") == false)
    }

    /// The regression that shipped: the Settings picker is bound to `settingKey`
    /// through `@AppStorage`, which writes it BEFORE `.onChange` runs. `apply`
    /// used to bail when the requested language already matched the stored one,
    /// so in the real UI it matched every single time and macOS was never told
    /// anything. The setting looked applied and nothing changed, restart or not.
    @Test func applyWritesEvenWhenTheStoredSettingIsAlreadyUpToDate() {
        let d = UserDefaults.standard
        let savedSetting = d.string(forKey: AppLanguage.settingKey)
        let savedApple = d.array(forKey: AppLanguage.overrideKey)
        defer {
            if let s = savedSetting { d.set(s, forKey: AppLanguage.settingKey) }
            else { d.removeObject(forKey: AppLanguage.settingKey) }
            if let a = savedApple { d.set(a, forKey: AppLanguage.overrideKey) }
            else { d.removeObject(forKey: AppLanguage.overrideKey) }
        }

        d.removeObject(forKey: AppLanguage.overrideKey)
        // Exactly what @AppStorage does the instant the picker changes:
        d.set(AppLanguage.de.rawValue, forKey: AppLanguage.settingKey)
        #expect(AppLanguage.current == .de)   // stored setting already agrees

        AppLanguage.apply(.de)                // …and apply must STILL write through

        let preferred = d.array(forKey: AppLanguage.overrideKey) as? [String] ?? []
        #expect(preferred.first?.hasPrefix("de") == true)
    }

    /// Anyone who used the broken build has a stored language and no
    /// AppleLanguages entry. Re-picking the same value in the picker fires no
    /// change event, so launching must repair it or they stay stuck forever.
    @Test func launchRepairsAChoiceThatNeverReachedMacOS() {
        let d = UserDefaults.standard
        let savedSetting = d.string(forKey: AppLanguage.settingKey)
        let savedApple = d.array(forKey: AppLanguage.overrideKey)
        defer {
            if let s = savedSetting { d.set(s, forKey: AppLanguage.settingKey) }
            else { d.removeObject(forKey: AppLanguage.settingKey) }
            if let a = savedApple { d.set(a, forKey: AppLanguage.overrideKey) }
            else { d.removeObject(forKey: AppLanguage.overrideKey) }
        }

        // Exactly the state found on the reporter's machine.
        d.set(AppLanguage.de.rawValue, forKey: AppLanguage.settingKey)
        d.removeObject(forKey: AppLanguage.overrideKey)

        AppLanguage.captureLaunchState()

        let preferred = d.array(forKey: AppLanguage.overrideKey) as? [String] ?? []
        #expect(preferred.first?.hasPrefix("de") == true)
    }

    /// Proves the catalog actually SHIPS usable resources: an unmatched or empty
    /// catalog emits no .lproj at all and every build stays green regardless.
    @Test func translatedResourcesResolveAtRuntime() throws {
        for (code, key, expected) in [
            ("es", "Hide text", "Sin texto"),
            ("fr", "Hide text", "Sans texte"),
            ("de", "Black", "Schwarz"),
            ("ru", "Delete", "Удалить"),
            ("ro", "Freeze", "Îngheață"),
            ("en", "Editează", "Edit"),   // Romanian key, English override
            // The regression this guards against: adding an English override to a
            // Romanian-authored key must NOT make Romanian fall through to it. With
            // no `ro` entry the lookup has to return the key itself — the Romanian
            // source — not the English translation.
            ("ro", "Editează", "Editează"),
        ] {
            let path = try #require(Bundle.main.path(forResource: code, ofType: "lproj"),
                                    "missing \(code).lproj")
            let bundle = try #require(Bundle(path: path))
            #expect(bundle.localizedString(forKey: key, value: nil, table: nil) == expected)
        }
    }

    /// A number takes its own form of the word: Romanian says "de" from twenty
    /// on, and English drops the s.
    @Test func numbersTakeTheirOwnForms() throws {
        for (code, number, expected) in [("ro", 3, "3 capitole"), ("ro", 21, "21 de capitole"), ("en", 1, "1 chapter"), ("en", 3, "3 chapters")] {
            let bundle = try #require(Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:)))
            #expect(String(format: bundle.localizedString(forKey: "%lld capitole", value: nil, table: nil), locale: Locale(identifier: code), number) == expected)
        }
    }

    // MARK: - A staged show must never overwrite a newer one

    /// `orderFront` makes the window visible synchronously, so a second Show right
    /// after a staged one takes the immediate path and lands FIRST. Without a
    /// generation token the staged apply then overwrites the projector with stale
    /// content 60 ms after the operator already moved on.
    /// The whole suite leans on this. A test manager that can see the host app's
    /// output window has its shows wait whenever that window
    /// happens to be hidden, applying content 60 ms LATE — so any test asserting
    /// right after a show reads stale content, intermittently, depending on what
    /// else is running in parallel. That is exactly how
    /// `liveContentCarriesVerseRuns` failed about one run in five.
    @Test func atestManagerIsHeadlessSoEveryShowAppliesImmediately() {
        let pm = makeTestManager()
        #expect(!pm.window.exists, "makeTestManager is seeing a real window, and shows will land 60 ms late")
        pm.showBibleVerse(text: "Imediat", reference: "Gen 1:1")
        #expect(pm.hasStagedShow == false)
        #expect(pm.liveContent.mainText == "Imediat",
                "the show was deferred instead of applied")
    }

    @Test func newerShowSupersedesAStagedOne() async {
        // This one is ABOUT staging, so it owns a window instead of borrowing the
        // host's — which is what used to leak the staged path into every test
        // running alongside it. With a hidden window a show waits.
        let (pm, window) = makeStagingTestManager()
        defer { window.orderOut(nil); window.close() }
        #expect(pm.window.exists, "a show only waits for a window")

        pm.showBibleVerse(text: "Verset A", reference: "Gen 1:1")
        #expect(pm.hasStagedShow)
        pm.showBibleVerse(text: "Verset B", reference: "Gen 1:2")

        try? await Task.sleep(for: .milliseconds(200))
        #expect(pm.liveContent.mainText == "Verset B")   // A must not come back

        pm.clearOutput()
    }

    /// Same hazard in the other direction: Show while hidden, then Escape.
    @Test func clearCancelsAStagedShow() async {
        let (pm, window) = makeStagingTestManager()
        defer { window.orderOut(nil); window.close() }
        #expect(pm.window.exists, "a show only waits for a window")

        pm.showBibleVerse(text: "Verset A", reference: "Gen 1:1")
        #expect(pm.hasStagedShow)
        pm.clearOutput()
        #expect(pm.hasStagedShow == false)   // dropped outright, not left to no-op

        try? await Task.sleep(for: .milliseconds(200))
        #expect(pm.liveContent.isLive == false)
        #expect(pm.liveContent.mainText == "")
    }

    @Test func hideOutputNowKeepsLiveContentIntact() {
        let pm = makeTestManager()
        pm.showBibleVerse(text: "Test", reference: "Gen 1:1")

        pm.hideOutputNow()

        // The panic hatch gives the screen back; it does not end the presentation,
        // so the next Show resumes exactly where the operator left off.
        #expect(pm.liveContent.isLive == true)
        #expect(pm.liveContent.mainText == "Test")

    }

    @Test func showBibleVerseBlockedWhenFrozen() {
        let pm = makeTestManager()
        pm.showBibleVerse(text: "First verse", reference: "Gen 1:1")
        pm.toggleFreeze()

        pm.showBibleVerse(text: "Second verse", reference: "Gen 1:2")

        // Should still show the first verse since it's frozen
        #expect(pm.liveContent.mainText == "First verse")
    }

    @Test func toggleBlack() {
        let pm = makeTestManager()
        #expect(pm.isBlackScreen == false)

        pm.toggleBlack()
        #expect(pm.isBlackScreen == true)

        pm.toggleBlack()
        #expect(pm.isBlackScreen == false)
    }

    // MARK: Fixed Text Boxes

    @Test func boxFrameClampsToScreen() {
        let frame = PresentationManager.TextBoxFrame(x: 0.9, y: -0.2, width: 0.5, height: 0.01)
        let clamped = frame.clamped()

        #expect(clamped.height == PresentationManager.TextBoxFrame.minSize)
        #expect(clamped.y == 0)
        #expect(clamped.x + clamped.width <= 1.0)
        #expect(clamped.width == 0.5)
    }

    @Test func boxFrameRectScalesToCanvas() {
        let frame = PresentationManager.TextBoxFrame(x: 0.1, y: 0.2, width: 0.5, height: 0.25)
        let rect = frame.rect(in: CGSize(width: 1000, height: 800))

        #expect(rect.origin.x == 100)
        #expect(rect.origin.y == 160)
        #expect(rect.width == 500)
        #expect(rect.height == 200)
    }

    @Test func setBoxFrameClampsAndPersistsRoundTrip() throws {
        let pm = makeTestManager()
        let original = pm.boxFrame(for: .verseContent, in: "bible")
        pm.setBoxFrame(.init(x: 0.95, y: 0.1, width: 0.3, height: 0.2), for: .verseContent, in: "bible")
        defer { pm.setBoxFrame(original, for: .verseContent, in: "bible") }

        // x clamped so the box stays fully on screen
        let frame = pm.boxFrame(for: .verseContent, in: "bible")
        #expect(frame.x + frame.width <= 1.0)

        // Profiles persist as ONE blob, written debounced — flush first, exactly as
        // the editor does at the end of a drag.
        pm.storeLookNow()
        let data = try #require(pm.defaults.data(forKey: "pm_layoutProfiles"))
        let profiles = try JSONDecoder().decode(
            [String: PresentationManager.LayoutProfile].self, from: data
        )
        #expect(profiles["bible"]?.frames[TextBoxSection.verseContent.rawValue] == frame)
    }

    /// The debounce must never cost an edit: the write is deferred, but a flush
    /// point (gesture end, app quit/deactivate) commits it immediately.
    @Test func debouncedProfileWriteIsFlushedOnDemand() throws {
        let pm = makeTestManager()
        let original = pm.boxFrame(for: .verseContent, in: "song")
        defer { pm.setBoxFrame(original, for: .verseContent, in: "song"); pm.storeLookNow() }

        pm.setBoxFrame(.init(x: 0.11, y: 0.22, width: 0.33, height: 0.15), for: .verseContent, in: "song")
        pm.storeLookNow()

        let data = try #require(pm.defaults.data(forKey: "pm_layoutProfiles"))
        let profiles = try JSONDecoder().decode(
            [String: PresentationManager.LayoutProfile].self, from: data
        )
        #expect(profiles["song"]?.frames[TextBoxSection.verseContent.rawValue]
                == pm.boxFrame(for: .verseContent, in: "song"))
    }

    /// Two auto-fit boxes on screen must both stay cached. As a single slot the
    /// cache thrashed: each call missed and overwrote the other's entry.
    @Test func autoFitCacheServesSeveralBoxesAtOnce() {
        let fitter = VerseFitter()
        let long = String(repeating: "Cuvântul Domnului rămâne în veac. ", count: 12), short = "Ioan 3:16"
        func big() -> CGFloat {
            fitter.size(text: long, boxSize: CGSize(width: 900, height: 300), maxSize: 96, padding: 12, fontName: "Helvetica", lineSpacing: 1)
        }
        func small() -> CGFloat {
            fitter.size(text: short, boxSize: CGSize(width: 300, height: 90), maxSize: 48, padding: 8, fontName: "Helvetica", lineSpacing: 1)
        }
        let first = (big(), small())
        // Interleave again — with a one-slot cache these would both be recomputed.
        #expect(big() == first.0)
        #expect(small() == first.1)
        #expect(first.0 != first.1)
    }

    @Test func profilesAreIndependentPerPresenter() {
        let pm = makeTestManager()
        let originalSong = pm.boxFrame(for: .verseContent, in: "song")
        let originalBible = pm.boxFrame(for: .verseContent, in: "bible")
        defer {
            pm.setBoxFrame(originalSong, for: .verseContent, in: "song")
            pm.setBoxFrame(originalBible, for: .verseContent, in: "bible")
        }

        let frame = PresentationManager.TextBoxFrame(x: 0.11, y: 0.12, width: 0.5, height: 0.3)
        pm.setBoxFrame(frame, for: .verseContent, in: "song")
        #expect(pm.boxFrame(for: .verseContent, in: "song") == frame)
        // The Bible layout is untouched by a Songs edit
        #expect(pm.boxFrame(for: .verseContent, in: "bible") == originalBible)
    }

    @Test func relevantSectionsFilterPerPresenter() {
        // Songs have no Bible translation box but DO have the chord chart;
        // slides have neither; chords are song-only.
        #expect(!PresentationManager.relevantSections(for: "song").contains(.translationName))
        #expect(PresentationManager.relevantSections(for: "song").contains(.chords))
        #expect(PresentationManager.relevantSections(for: "text") == [.verseContent, .reference, .subtitle])
        #expect(!PresentationManager.relevantSections(for: "bible").contains(.chords))
        #expect(PresentationManager.relevantSections(for: "bible") == TextBoxSection.allCases.filter { $0 != .chords })

        // The unified z-order only offers a profile's relevant boxes
        let pm = makeTestManager()
        #expect(!pm.orderedBoxTokens(in: "song").contains("section:translationName"))
        #expect(pm.orderedBoxTokens(in: "song").contains("section:chords"))
        #expect(pm.orderedBoxTokens(in: "bible").contains("section:translationName"))
        #expect(!pm.orderedBoxTokens(in: "bible").contains("section:chords"))
    }

    @Test func transitionCatalogResolvesEveryOption() {
        #expect(PresentationManager.transitionOptions.count >= 14)
        for option in PresentationManager.transitionOptions {
            _ = PresentationManager.transition(in: option.raw, out: option.raw) // must not crash
            #expect(!option.label.isEmpty)
        }
    }

    @Test func copyProfileClonesLayoutBetweenPresenters() {
        let pm = makeTestManager()
        let originalSong = pm.profile("song")
        let originalBibleRef = pm.boxFrame(for: .reference, in: "bible")
        defer {
            pm.mutateProfile("song") { $0 = originalSong }
            pm.setBoxFrame(originalBibleRef, for: .reference, in: "bible")
        }

        let frame = PresentationManager.TextBoxFrame(x: 0.2, y: 0.25, width: 0.4, height: 0.2)
        pm.setBoxFrame(frame, for: .reference, in: "bible")
        pm.copyProfile(from: "bible", to: "song")
        #expect(pm.boxFrame(for: .reference, in: "song") == frame)
    }

    @Test func slideScopeMatchesFirstAndLast() {
        func slide(_ index: Int, of count: Int) -> PresentationManager.SlideValues { .init(slideIndex: index, slideCount: count) }
        #expect(slide(0, of: 3).matches(scope: "all"))
        #expect(slide(0, of: 3).matches(scope: "first"))
        #expect(!slide(0, of: 3).matches(scope: "last"))
        #expect(!slide(2, of: 3).matches(scope: "first"))
        #expect(slide(2, of: 3).matches(scope: "last"))
        // Single slide counts as both first AND last
        #expect(slide(0, of: 1).matches(scope: "first"))
        #expect(slide(0, of: 1).matches(scope: "last"))
    }

    @Test func sourceOptionsArePerPresenter() {
        let songRaws = PresentationManager.sourceOptions(for: "song").map(\.raw)
        #expect(!songRaws.contains("translation")) // songs have no Bible translation
        #expect(songRaws.contains("slideNumber"))
        let bibleRaws = PresentationManager.sourceOptions(for: "bible").map(\.raw)
        #expect(bibleRaws.contains("translation"))
        #expect(PresentationManager.sourceOptionLabel("reference", for: "song")
                != PresentationManager.sourceOptionLabel("reference", for: "bible"))
    }

    @Test func slideNumberSourceResolves() {
        #expect(PresentationManager.SlideValues(slideIndex: 1, slideCount: 7).text(source: "slideNumber") == "2 / 7")
    }

    @Test func boxColorPersistsPerToken() {
        let pm = makeTestManager()
        let token = "section:reference"
        defer { pm.setBoxColorHex(nil, forToken: token, in: "song") }

        #expect(pm.boxColorHex(forToken: token, in: "song") == nil)
        pm.setBoxColorHex("FF8800", forToken: token, in: "song")
        #expect(pm.boxColorHex(forToken: token, in: "song") == "FF8800")
        #expect(pm.boxColorHex(forToken: token, in: "bible") == nil) // per profile

        pm.setBoxColorHex(nil, forToken: token, in: "song") // reset drops the entry
        #expect(pm.boxColorHex(forToken: token, in: "song") == nil)
    }

    @Test func outputKeepsLastLiveProfileAfterClear() {
        let pm = makeTestManager()
        pm.activeProfileKey = "bible"
        pm.showSongVerse(text: "v", title: "T", verseLabel: "S1")
        #expect(pm.outputProfileKey == "song")

        // After Hide/Clear/ESC the EXIT transition must still use the song
        // profile, not whatever the operator is editing.
        pm.clearOutput()
        #expect(pm.outputProfileKey == "song")
        #expect(pm.lastChange == .clear)
    }

    @Test func contentChangeKindTracksAppearChangeClear() {
        let pm = makeTestManager()
        pm.clearOutput()
        pm.showSongVerse(text: "v1", title: "T", verseLabel: "S1", slideIndex: 0, slideCount: 2)
        #expect(pm.lastChange == .appear)
        pm.showSongVerse(text: "v2", title: "T", verseLabel: "S2", slideIndex: 1, slideCount: 2)
        #expect(pm.lastChange == .change)
        pm.clearOutput()
        #expect(pm.lastChange == .clear)
    }

    @Test func boxTransitionOverrideIsPerTokenAndProfile() {
        let pm = makeTestManager()
        let token = "section:verseContent"
        let original = pm.boxTransitionOverride(forToken: token, in: "song")
        defer { pm.setBoxTransitionOverride(original, forToken: token, in: "song") }

        var override = PresentationManager.BoxTransition()
        override.isCustomized = true
        override.inRaw = "blurZoom"
        override.delay = 0.3
        override.duration = 0.8
        pm.setBoxTransitionOverride(override, forToken: token, in: "song")

        let stored = pm.boxTransitionOverride(forToken: token, in: "song")
        #expect(stored.inRaw == "blurZoom")
        #expect(abs(stored.delay - 0.3) < 0.001)
        // Independent per profile
        #expect(!pm.boxTransitionOverride(forToken: token, in: "bible").isCustomized)
        _ = pm.look(in: "song").transition(of: token, for: .appear) // builds without crashing

        // Resetting to a pristine override drops the stored entry
        pm.setBoxTransitionOverride(PresentationManager.BoxTransition(), forToken: token, in: "song")
        #expect(pm.boxTransitionOverride(forToken: token, in: "song") == PresentationManager.BoxTransition())
    }

    @Test func phaseDurationOverridesResolveInOrder() {
        let pm = makeTestManager()
        func seconds(_ change: PresentationManager.SlideChange) -> Double { pm.look(in: "song").duration(of: change) }
        #expect(seconds(.change) == PresentationDefaults.transitionDuration)

        pm.setTransition(\.transitionDurationOverride, to: 0.9, in: "song")
        #expect(seconds(.change) == 0.9)
        pm.setTransition(\.transitionChangeDuration, to: 0.2, in: "song")
        #expect(seconds(.change) == 0.2)
        // The others keep the general one.
        #expect(seconds(.appear) == 0.9)
        #expect(pm.look(in: "bible").duration(of: .change) == PresentationDefaults.transitionDuration)
    }

    /// The operator sees the theme the pointer rests on; the look itself and the
    /// output have nothing of it.
    @Test func themeHoverPreviewIsOnlyForTheOperator() {
        let pm = makeTestManager()
        pm.fontSize = 99
        let theme = pm.saveCurrentAsTheme(named: "Hover Test")
        pm.fontSize = 50
        pm.showCustomText(text: "x", title: "t")

        pm.beginThemeHoverPreview(id: theme.id)
        #expect(pm.isHoverPreviewingTheme)
        #expect(pm.previewLook(in: "text").text.fontSize == 99)
        #expect(pm.fontSize == 50)
        #expect(pm.outputLook.text.fontSize == 50)
        // Quitting in that moment must not make it the look.
        pm.storeLookNow()
        #expect(pm.defaults.double(forKey: "pm_fontSize") == 50)

        pm.endThemeHoverPreview()
        #expect(!pm.isHoverPreviewingTheme)
        #expect(pm.previewLook(in: "text").text.fontSize == 50)
    }

    @Test func themePayloadCarriesPerProfileTransitions() {
        let pm = makeTestManager()
        pm.setTransition(\.transitionInRaw, to: "blurZoom", in: "song")
        let theme = pm.saveCurrentAsTheme(named: "Trans Test", formatRaw: "song")
        pm.setTransition(\.transitionInRaw, to: "fade", in: "song")
        pm.applyTheme(id: theme.id)
        #expect(pm.profile("song").transitionInRaw == "blurZoom")
    }

    @Test func resetAllBoxFramesRestoresDefaults() {
        let pm = makeTestManager()
        pm.setBoxFrame(.init(x: 0.2, y: 0.2, width: 0.4, height: 0.3), for: .reference)

        pm.resetAllBoxFrames()

        #expect(pm.boxFrame(for: .reference) == .defaultReference)
        #expect(pm.boxFrame(for: .verseContent) == .defaultVerse)
    }

    @Test func fittedFontSizeNeverExceedsConfiguredSize() {
        let fitted = VerseFitter().size(text: String(repeating: "For God so loved the world. ", count: 40), boxSize: CGSize(width: 800, height: 300),
                                        maxSize: 80, padding: 40, fontName: "", lineSpacing: 1)
        #expect(fitted <= 80)
        #expect(fitted >= 10)
    }

    @Test func customTextBoxLifecycle() {
        let pm = makeTestManager()
        let initialCount = pm.profile().customTextBoxes.count

        var box = pm.addCustomTextBox()
        #expect(pm.profile().customTextBoxes.count == initialCount + 1)

        box.text = "CCLI #123456"
        box.style.isCustomized = true
        box.style.fontSize = 24
        pm.updateCustomTextBox(box)
        #expect(pm.customTextBox(id: box.id)?.text == "CCLI #123456")
        #expect(pm.customTextBox(id: box.id)?.style.fontSize == 24)

        pm.removeCustomTextBox(id: box.id)
        #expect(pm.customTextBox(id: box.id) == nil)
        #expect(pm.profile().customTextBoxes.count == initialCount)
    }

    @Test func quickAlignCentersBox() {
        let pm = makeTestManager()
        pm.setBoxFrame(.init(x: 0.0, y: 0.0, width: 0.4, height: 0.2), for: .verseContent)

        pm.centerBoxHorizontally(.section(.verseContent))
        pm.centerBoxVertically(.section(.verseContent))

        let frame = pm.boxFrame(for: .verseContent)
        #expect(abs(frame.x - 0.3) < 0.0001)
        #expect(abs(frame.y - 0.4) < 0.0001)
    }

    @Test func fontScaleUsesReferenceHeight() {
        #expect(PresentationManager.fontScale(forHeight: 1080) == 1.0)
        #expect(PresentationManager.fontScale(forHeight: 2160) == 2.0)
        #expect(PresentationManager.fontScale(forHeight: 540) == 0.5)
        #expect(PresentationManager.fontScale(forHeight: 0) == 1.0)
    }

    @Test func aBoxShowsWhatItsSourceSays() {
        let slide = PresentationManager.SlideValues(mainText: "Verse body", reference: "Ioan 3:16", translationName: "VDC")
        #expect(slide.text(source: "static", staticText: "Static text") == "Static text")
        #expect(slide.text(source: "reference") == "Ioan 3:16")
        #expect(slide.text(source: "translation") == "VDC")
        #expect(slide.text(source: "auto", auto: "by itself") == "by itself")
    }

    @Test func sectionSourceOverrideResolvesText() {
        let pm = makeTestManager()
        let slide = PresentationManager.SlideValues(mainText: "M", reference: "R", subtitle: "S", translationName: "T")
        // Default "auto" → the box's natural field
        #expect(pm.look().text(of: .reference, slide) == "R")
        pm.setSourceRaw("translation", for: .reference)
        #expect(pm.look().text(of: .reference, slide) == "T")
        pm.setSourceRaw("static", for: .reference)
        pm.setStaticText("Biserica Sion", for: .reference)
        #expect(pm.look().text(of: .reference, slide) == "Biserica Sion")
    }

    @Test func sectionVisibilityToggles() {
        let pm = makeTestManager()
        pm.setSectionVisible(false, for: .reference)
        #expect(pm.isSectionVisible(.reference) == false)

        pm.toggleBoxVisibility(.section(.reference))
        #expect(pm.isSectionVisible(.reference) == true)
    }

    @Test func mediaBoxShowsForContentFilters() {
        var box = PresentationManager.MediaBox()

        box.showOnRaw = "always"
        #expect(box.isShown(with: nil) && box.isShown(with: "song"))

        box.showOnRaw = "bible"
        #expect(box.isShown(with: "bible"))
        #expect(!box.isShown(with: "song"))
        #expect(!box.isShown(with: nil))
    }

    @Test func duplicateCustomBoxOffsetsFrame() {
        let pm = makeTestManager()
        var original = pm.addCustomTextBox()
        original.text = "Original"
        pm.updateCustomTextBox(original)

        let copy = pm.duplicateCustomTextBox(id: original.id)
        #expect(copy != nil)
        #expect(copy?.id != original.id)
        #expect(copy?.text == "Original")
        #expect(copy!.frame.x > original.frame.x || copy!.frame.y > original.frame.y)

        pm.removeCustomTextBox(id: original.id)
        if let copy { pm.removeCustomTextBox(id: copy.id) }
    }

    @Test func boxStyleResolvesGlobalsWhenNotCustomized() {
        let pm = makeTestManager()
        let resolved = pm.resolvedStyle(for: .reference)
        // Inherits globals + the section defaults (55% size, semibold)
        #expect(abs(resolved.fontSize - pm.fontSize * 0.55) < 0.001)
        #expect(resolved.weight == .semibold)
        #expect(resolved.hAlign == pm.commonText.alignment)
    }

    /// A box that differs in one thing keeps following the theme in the rest.
    @Test func changingOnePropertyLeavesTheOthersToTheTheme() {
        let pm = makeTestManager()
        let section = TextBoxSection.reference
        let original = pm.boxStyle(for: section), size = pm.fontSize, spacing = pm.lineSpacing
        defer { pm.setBoxStyle(original, for: section); pm.fontSize = size; pm.lineSpacing = spacing }
        let target = TextTarget.box(.section(section))
        pm.resetLook(of: target)
        #expect(!TextProperty.allCases.contains { pm.isOwn($0, of: target) })

        pm.change(.lineSpacing, of: target) { $0.lineSpacing = 21 }
        #expect(TextProperty.allCases.filter { pm.isOwn($0, of: target) } == [.lineSpacing])
        pm.fontSize = size + 10
        pm.lineSpacing = 3
        #expect(pm.look(of: target).lineSpacing == 21)
        #expect(pm.look(of: target).fontSize == pm.look(of: target, inherited: true).fontSize)

        pm.reset(.lineSpacing, of: target)
        #expect(pm.look(of: target).lineSpacing == 3)
        #expect(!pm.boxStyle(for: section).isCustomized)
    }

    @Test func clockFormatsProduceOutput() {
        let now = Date.now
        #expect(!PresentationManager.formattedClock(source: "date", format: "", now: now).isEmpty)
        #expect(!PresentationManager.formattedClock(source: "date", format: "short", now: now).isEmpty)
        #expect(!PresentationManager.formattedClock(source: "time", format: "", now: now).isEmpty)
        let hms = PresentationManager.formattedClock(source: "time", format: "hms", now: now)
        #expect(hms.split(separator: ":").count == 3)
    }

    @Test func resilientPayloadDecodesPartialJSON() throws {
        // Imported/old themes may carry only a subset of fields
        let json = """
        {"fontSize": 72, "backgroundMediaTypeRaw": "video",
         "frames": {"verseContent": {"x": 0.1, "y": 0.2, "width": 0.8, "height": 0.5}},
         "visibility": {"translationName": true}}
        """
        let payload = try JSONDecoder().decode(
            PresentationManager.ThemePayload.self,
            from: json.data(using: .utf8)!
        )
        #expect(payload.fontSize == 72)
        #expect(payload.background.mediaTypeRaw == "video")
        // Legacy flat layout fields are rebuilt as per-presenter profiles
        #expect(payload.profiles["bible"]?.frames["verseContent"]?.width == 0.8)
        #expect(payload.profiles["song"]?.frames["verseContent"]?.width == 0.8)
        #expect(payload.fontName == PresentationDefaults.fontName) // default filled in
        #expect(payload.profiles["bible"]?.customTextBoxes.isEmpty == true)
    }

    @Test func themeImportExportRoundTrip() async throws {
        let pm = makeTestManager()
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("tptheme-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmp) }

        // Build a package like the generator does (subset JSON + media file)
        let pkg = tmp.appendingPathComponent("Test.tptheme")
        let mediaDir = pkg.appendingPathComponent("media")
        try fm.createDirectory(at: mediaDir, withIntermediateDirectories: true)
        let fakeMedia = mediaDir.appendingPathComponent("bg.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xE0]).write(to: fakeMedia)
        let archiveJSON = """
        {"version": 1, "name": "Temă Test", "format": "bible",
         "payload": {"fontSize": 64, "useBackgroundImage": true, "backgroundMediaTypeRaw": "image"},
         "assets": [{"slot": "background", "file": "bg.jpg", "mediaType": "image"}]}
        """
        try archiveJSON.data(using: .utf8)!.write(to: pkg.appendingPathComponent("theme.json"))

        // Import: media lands in the container, bookmark resolves
        let imported = try await pm.importTheme(from: pkg)
        defer {
            pm.deleteTheme(id: imported.id)
            #expect(!fm.fileExists(atPath: pm.themeMediaFolder(of: imported.id).path), "its files go with it")
        }
        #expect(imported.name == "Temă Test")
        #expect(imported.formatRaw == "bible")
        #expect(imported.payload.fontSize == 64)
        #expect(imported.payload.background.imageBookmark != nil)
        let resolved = PresentationManager.resolveBookmark(imported.payload.background.imageBookmark!)
        #expect(resolved != nil)

        // Export it back out: package contains theme.json + the media file
        let exportPkg = tmp.appendingPathComponent("Exported.tptheme")
        try await pm.exportTheme(id: imported.id, to: exportPkg)
        #expect(fm.fileExists(atPath: exportPkg.appendingPathComponent("theme.json").path))
        #expect(fm.fileExists(atPath: exportPkg.appendingPathComponent("media/bg.jpg").path))

        let exportedData = try Data(contentsOf: exportPkg.appendingPathComponent("theme.json"))
        let archive = try JSONDecoder().decode(PresentationManager.ThemeArchive.self, from: exportedData)
        #expect(archive.name == "Temă Test")
        #expect(archive.format == "bible")
        #expect(archive.assets.count == 1)
        #expect(archive.payload.background.imageBookmark == nil) // stripped, file embedded
    }

    @Test func mediaTypeDetection() {
        #expect(PresentationManager.mediaType(forExtension: "jpg") == "image")
        #expect(PresentationManager.mediaType(forExtension: "GIF") == "gif")
        #expect(PresentationManager.mediaType(forExtension: "mp4") == "video")
        #expect(PresentationManager.mediaType(forExtension: "MOV") == "video")
    }

    @Test func verticalAlignFollowsGlobalWhenNotCustomized() {
        let pm = makeTestManager()
        let originalStyle = pm.boxStyle(for: .reference, in: "bible")
        let originalVAlign = pm.globalVAlignRaw
        defer {
            pm.setBoxStyle(originalStyle, for: .reference, in: "bible")
            pm.globalVAlignRaw = originalVAlign
        }

        // Customize, then un-customize — the stale value must NOT stick; the
        // box follows the global again.
        pm.globalVAlignRaw = "top"
        var style = pm.boxStyle(for: .reference, in: "bible")
        style.isCustomized = true
        style.vAlignRaw = "bottom"
        pm.setBoxStyle(style, for: .reference, in: "bible")
        #expect(pm.resolvedStyle(for: .reference, in: "bible").vAlignRaw == "bottom")

        style.isCustomized = false
        pm.setBoxStyle(style, for: .reference, in: "bible")
        pm.globalVAlignRaw = "center"
        #expect(pm.resolvedStyle(for: .reference, in: "bible").vAlignRaw == "center")
    }

    @Test func trackingAndShadowColorResolve() {
        let pm = makeTestManager()
        let originalStyle = pm.boxStyle(for: .verseContent, in: "bible")
        let originalTracking = pm.letterTracking
        let originalShadowHex = pm.shadowColorHex
        defer {
            pm.setBoxStyle(originalStyle, for: .verseContent, in: "bible")
            pm.letterTracking = originalTracking
            pm.shadowColorHex = originalShadowHex
        }

        pm.letterTracking = 4
        var inherited = pm.resolvedStyle(for: .verseContent, in: "bible")
        #expect(inherited.tracking == 4)

        var style = pm.boxStyle(for: .verseContent, in: "bible")
        style.isCustomized = true
        style.tracking = 10
        style.shadowColorHex = "FF0000FF"
        pm.setBoxStyle(style, for: .verseContent, in: "bible")
        let overridden = pm.resolvedStyle(for: .verseContent, in: "bible")
        #expect(overridden.tracking == 10)

        // Un-set per-box tracking → back to global
        style.tracking = nil
        pm.setBoxStyle(style, for: .verseContent, in: "bible")
        inherited = pm.resolvedStyle(for: .verseContent, in: "bible")
        #expect(inherited.tracking == 4)
    }

    @Test func chorusScopeMatchesRefrenLabels() {
        func slide(_ label: String) -> PresentationManager.SlideValues { .init(subtitle: label) }
        #expect(slide("Refren 2").matches(scope: "chorus"))
        #expect(!slide("Refren 2").matches(scope: "verses"))
        #expect(!slide("Strofa 1").matches(scope: "chorus"))
        #expect(slide("Strofa 1").matches(scope: "verses"))
        #expect(slide("CHORUS").matches(scope: "chorus"))

        // Song-only options exist just for the song profile
        let songRaws = PresentationManager.displayScopeOptions(for: "song").map(\.raw)
        #expect(songRaws.contains("chorus") && songRaws.contains("verses"))
        #expect(!PresentationManager.displayScopeOptions(for: "bible").map(\.raw).contains("chorus"))
    }

    @Test func payloadRoundTripsTrackingAndShadowColor() throws {
        var payload = PresentationManager.ThemePayload()
        payload.letterTracking = 7.5
        payload.shadowColorHex = "112233CC"
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(PresentationManager.ThemePayload.self, from: data)
        #expect(decoded.letterTracking == 7.5)
        #expect(decoded.shadowColorHex == "112233CC")

        // Legacy payloads without the fields fall back to defaults
        let legacy = try JSONDecoder().decode(
            PresentationManager.ThemePayload.self,
            from: #"{"fontSize": 60}"#.data(using: .utf8)!
        )
        #expect(legacy.letterTracking == 0)
        #expect(legacy.shadowColorHex == "000000B3")
        #expect(legacy.wocStyleEnabled == true)
        #expect(legacy.wocColorHex == "C0392B")
    }

    @Test func redLetterThemeTravelsWithThemes() {
        let pm = makeTestManager()
        let originalEnabled = pm.wocStyleEnabled
        let originalColor = pm.wocColorHex
        defer { pm.wocStyleEnabled = originalEnabled; pm.wocColorHex = originalColor }

        pm.wocStyleEnabled = true
        pm.wocColorHex = "FF3300"
        let theme = pm.saveCurrentAsTheme(named: "WOC Test", formatRaw: "all")
        defer { pm.deleteTheme(id: theme.id) }

        pm.wocStyleEnabled = false
        pm.wocColorHex = "000000"
        pm.applyTheme(id: theme.id)
        #expect(pm.wocStyleEnabled)
        #expect(pm.wocColorHex == "FF3300")
    }

    @Test func interlinearColumnsMapRunsToWordStacks() {
        let runs = [
            VerseRun(text: "In the", kind: "plain"),
            VerseRun(text: "beginning", kind: "plain", strong: "G746", morph: "N-DSF", gloss: "început"),
        ]
        let cols = interlinearColumns(from: runs)
        #expect(cols.count == 3)                                   // 2 bare + 1 annotated
        #expect(cols[0].word == "In" && cols[0].strong == nil)
        #expect(cols[1].word == "the")
        let last = cols[2]
        #expect(last.word == "beginning")
        #expect(last.strong == "G746")
        #expect(last.morph == "N-DSF")
        #expect(last.gloss == "început")
    }

    @Test func interlinearEngagesOnlyWithContentAndMode() {
        let annotated = [VerseRun(text: "λόγος", strong: "G3056", morph: "N-NSM", gloss: "Cuvântul")]
        var off = PresentationManager.ContentOptions(); off.interlinearModeRaw = "off"
        #expect(!interlinearHasContent(annotated, options: off))

        var gloss = PresentationManager.ContentOptions(); gloss.interlinearModeRaw = "gloss"
        #expect(interlinearHasContent(annotated, options: gloss))

        var fullNoGloss = PresentationManager.ContentOptions()
        fullNoGloss.interlinearModeRaw = "full"; fullNoGloss.interlinearShowGloss = false
        #expect(interlinearHasContent(annotated, options: fullNoGloss))   // strong/morph in full

        var full = PresentationManager.ContentOptions(); full.interlinearModeRaw = "full"
        #expect(!interlinearHasContent([VerseRun(text: "word", kind: "plain")], options: full))  // nothing to show
    }

    @Test func interlinearOptionsTravelWithThemes() {
        let pm = makeTestManager()
        let original = pm.contentOptions(for: "bible")
        defer { pm.setContentOptions(original, for: "bible") }

        var o = original
        o.interlinearModeRaw = "full"
        o.interlinearShowMorph = false
        o.interlinearStrongColorHex = "D9A441"
        o.interlinearGlossScale = 0.6
        pm.setContentOptions(o, for: "bible")
        let theme = pm.saveCurrentAsTheme(named: "IL Test", formatRaw: "all")
        defer { pm.deleteTheme(id: theme.id) }

        var reset = pm.contentOptions(for: "bible")
        reset.interlinearModeRaw = "off"; reset.interlinearShowMorph = true
        reset.interlinearStrongColorHex = ""; reset.interlinearGlossScale = 0.55
        pm.setContentOptions(reset, for: "bible")

        pm.applyTheme(id: theme.id)
        let back = pm.contentOptions(for: "bible")
        #expect(back.interlinearModeRaw == "full")
        #expect(back.interlinearShowMorph == false)
        #expect(back.interlinearStrongColorHex == "D9A441")
        #expect(abs(back.interlinearGlossScale - 0.6) < 0.001)
    }

    @Test func duplicateImportMergeFillsMissingChapters() async throws {
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let ctx = container.mainContext

        func write(_ j: [String: Any], _ name: String) throws -> URL {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try JSONSerialization.data(withJSONObject: j).write(to: u)
            return u
        }
        // First import: Daniel with chapters 6 and 8 only (7 missing).
        let v1: [String: Any] = ["format": "TopPresenter Bible", "translation": ["code": "DUP", "name": "Dup"],
            "books": [["number": 27, "name": "Daniel", "testament": "OT", "chapters": [
                ["number": 6, "verses": [["number": 1, "text": "six"]]],
                ["number": 8, "verses": [["number": 1, "text": "eight"]]]]]]]
        let m1 = try await ImportService.importBible(fileURL: try write(v1, "dup1.json"), format: .topPresenter, modelContext: ctx, resolution: .keepBoth).module
        #expect(m1.books.first?.chapters.count == 2)
        let firstID = m1.id                      // before the merge deletes this row

        // Second import (same code) supplying the missing chapter 7 → MERGE.
        let v2: [String: Any] = ["format": "TopPresenter Bible", "translation": ["code": "DUP", "name": "Dup"],
            "books": [["number": 27, "name": "Daniel", "testament": "OT", "chapters": [
                ["number": 6, "verses": [["number": 1, "text": "SIX-overwrite-attempt"]]],
                ["number": 7, "verses": [["number": 1, "text": "seven"]]]]]]]
        let merged = try await ImportService.importBible(fileURL: try write(v2, "dup2.json"), format: .topPresenter, modelContext: ctx, resolution: .merge).module

        #expect(merged.id == firstID)                                        // sessions find it by this id
        let daniel = try #require(merged.books.first)
        #expect(Set(daniel.chapters.map { $0.chapterNumber }) == [6, 7, 8])  // 7 filled in
        let ch6 = try #require(daniel.chapters.first { $0.chapterNumber == 6 })
        #expect(ch6.verses.first?.text == "six")                             // existing verse kept
        let mods = try ctx.fetch(FetchDescriptor<BibleModule>())
        #expect(mods.filter { $0.abbreviation == "DUP" }.count == 1)         // no duplicate module
    }

    /// A conflict is "you have something else under this name", not "you have
    /// this". Re-importing the identical file used to raise the dialog too,
    /// which is a question with no useful answer: every option does nothing.
    @Test func duplicateImportAskThrowsConflictOnlyWhenTheContentDiffers() async throws {
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let ctx = container.mainContext
        func write(_ j: [String: Any], _ name: String) throws -> URL {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try JSONSerialization.data(withJSONObject: j).write(to: u)
            return u
        }
        let original: [String: Any] = ["format": "TopPresenter Bible", "translation": ["code": "ASK", "name": "Ask"],
            "books": [["number": 1, "name": "Genesis", "testament": "OT",
                       "chapters": [["number": 1, "verses": [["number": 1, "text": "x"]]]]]]]
        let u = try write(original, "ask.json")
        _ = try await ImportService.importBible(fileURL: u, format: .topPresenter, modelContext: ctx, resolution: .keepBoth)

        // The SAME file again: not a conflict, and not a second module.
        let again = try await ImportService.importBible(fileURL: u, format: .topPresenter,
                                                        modelContext: ctx, resolution: .ask)
        #expect(again.action == .skippedDuplicate(matchedOn: "abbreviation ASK and language en"))
        #expect(try ctx.fetch(FetchDescriptor<BibleModule>()).count == 1)

        // A DIFFERENT edition under the same code is what the dialog is for.
        let revised: [String: Any] = ["format": "TopPresenter Bible", "translation": ["code": "ASK", "name": "Ask"],
            "books": [["number": 1, "name": "Genesis", "testament": "OT",
                       "chapters": [["number": 1, "verses": [["number": 1, "text": "x"],
                                                             ["number": 2, "text": "y"]]]]]]]
        await #expect(throws: ImportService.BibleConflict.self) {
            _ = try await ImportService.importBible(fileURL: try write(revised, "ask2.json"),
                                                    format: .topPresenter, modelContext: ctx, resolution: .ask)
        }
    }

    @Test func liveContentCarriesVerseRuns() {
        let pm = makeTestManager()
        pm.showBibleVerse(text: "I am the light.", reference: "John 8:12",
                          runs: [VerseRun(text: "I am the light.", kind: "woc")])
        #expect(pm.liveContent.mainRuns.contains { $0.kind == "woc" })
        // A song clears the runs.
        pm.showSongVerse(text: "la la", title: "T", verseLabel: "S1")
        #expect(pm.liveContent.mainRuns.isEmpty)
        pm.clearOutput()
    }

    @Test func perBoxPaddingShadowAutoFitResolve() {
        let pm = makeTestManager()
        let original = pm.boxStyle(for: .reference, in: "song")
        defer { pm.setBoxStyle(original, for: .reference, in: "song") }

        // Not customized → inherits the globals
        var style = PresentationManager.BoxTextStyle()
        pm.setBoxStyle(style, for: .reference, in: "song")
        let inherited = pm.resolvedStyle(for: .reference, in: "song")
        #expect(inherited.padding == pm.padding)
        #expect(inherited.shadowEnabled == pm.shadowEnabled)
        #expect(inherited.autoFit == false) // global auto-fit only targets the verse box

        // Customized overrides win
        style.isCustomized = true
        style.padding = 5
        style.shadowMode = "off"
        style.autoFitMode = "on"
        pm.setBoxStyle(style, for: .reference, in: "song")
        let overridden = pm.resolvedStyle(for: .reference, in: "song")
        #expect(overridden.padding == 5)
        #expect(overridden.shadowEnabled == false)
        #expect(overridden.autoFit == true)
    }

    @Test func transformResolvesGlobalAndPerBox() {
        let pm = makeTestManager()
        let originalOptions = pm.contentOptions(for: "song")
        let originalStyle = pm.boxStyle(for: .verseContent, in: "song")
        defer {
            pm.setContentOptions(originalOptions, for: "song")
            pm.setBoxStyle(originalStyle, for: .verseContent, in: "song")
        }

        // Profile-global transform → every non-customized box inherits it
        var options = PresentationManager.ContentOptions()
        options.textTransformRaw = "upper"
        pm.setContentOptions(options, for: "song")
        let inherited = pm.resolvedStyle(for: .verseContent, in: "song")
        #expect(inherited.transformRaw == "upper")
        #expect(inherited.display("la la la") == "LA LA LA")

        // A per-box override beats the global default
        var style = pm.boxStyle(for: .verseContent, in: "song")
        style.isCustomized = true
        style.transformRaw = "lower"
        pm.setBoxStyle(style, for: .verseContent, in: "song")
        let overridden = pm.resolvedStyle(for: .verseContent, in: "song")
        #expect(overridden.transformRaw == "lower")
        #expect(overridden.display("La La") == "la la")

        // Other presenters are unaffected
        #expect(pm.resolvedStyle(for: .verseContent, in: "bible").transformRaw
                == pm.contentOptions(for: "bible").textTransformRaw)
    }

    @Test func contentOptionsTravelWithThemes() {
        let pm = makeTestManager()
        var options = PresentationManager.ContentOptions()
        options.textTransformRaw = "upper"
        pm.setContentOptions(options, for: "song")
        let theme = pm.saveCurrentAsTheme(named: "Opt Test", formatRaw: "song")

        pm.setContentOptions(PresentationManager.ContentOptions(), for: "song")
        pm.applyTheme(id: theme.id)
        #expect(pm.contentOptions(for: "song").textTransformRaw == "upper")

        pm.deleteTheme(id: theme.id)    }

    @Test func themeRoundTripRestoresLook() {
        let pm = makeTestManager()
        let originalThemes = pm.themes
        let originalFrame = pm.boxFrame(for: .verseContent)
        let originalFontSize = pm.fontSize

        pm.fontSize = 72
        pm.setBoxFrame(.init(x: 0.1, y: 0.1, width: 0.5, height: 0.3), for: .verseContent)
        let theme = pm.saveCurrentAsTheme(named: "Test")

        // Change things, then apply the theme back
        pm.fontSize = 48
        pm.setBoxFrame(.defaultVerse, for: .verseContent)
        pm.applyTheme(id: theme.id)

        #expect(pm.fontSize == 72)
        #expect(pm.boxFrame(for: .verseContent) == PresentationManager.TextBoxFrame(x: 0.1, y: 0.1, width: 0.5, height: 0.3))
        #expect(pm.activeThemeID == theme.id)

        pm.deleteTheme(id: theme.id)
        pm.themes = originalThemes
        pm.setBoxFrame(originalFrame, for: .verseContent)
        pm.fontSize = originalFontSize
    }

    @Test func layoutUndoRedoRestoresBoxState() async throws {
        let pm = makeTestManager()
        let originalFrame = pm.boxFrame(for: .verseContent)

        let moved = PresentationManager.TextBoxFrame(x: 0.1, y: 0.1, width: 0.5, height: 0.3)
        pm.setBoxFrame(moved, for: .verseContent)
        #expect(pm.canUndoLayout)

        pm.undoLayout()
        #expect(pm.boxFrame(for: .verseContent) == originalFrame)
        #expect(pm.canRedoLayout)

        pm.redoLayout()
        #expect(pm.boxFrame(for: .verseContent) == moved)

        // Restoring must not pollute the undo stack (suppression flag)
        pm.undoLayout()
        #expect(pm.boxFrame(for: .verseContent) == originalFrame)

        // Cleanup: put the frame back without leaving coalesced state behind
        try await Task.sleep(for: .milliseconds(900))
        pm.setBoxFrame(originalFrame, for: .verseContent)
    }

    @Test func layoutUndoCoalescesRapidChanges() {
        let pm = makeTestManager()
        let originalFrame = pm.boxFrame(for: .verseContent)
        let stackBefore = pm.undoSteps.count

        // Simulates a drag: many rapid frame updates → ONE undo step
        for i in 1...20 {
            pm.setBoxFrame(.init(x: Double(i) * 0.01, y: 0.2, width: 0.4, height: 0.3), for: .verseContent)
        }
        #expect(pm.undoSteps.count == stackBefore + 1)

        pm.undoLayout()
        #expect(pm.boxFrame(for: .verseContent) == originalFrame)
    }

    @Test func unifiedZOrderReordersAnyBox() {
        let pm = makeTestManager()
        // Every box appears exactly once in the reconciled order
        let tokens = pm.orderedBoxTokens()
        #expect(tokens.contains("section:verseContent"))
        #expect(tokens.contains("section:reference"))
        #expect(Set(tokens).count == tokens.count)

        // Built-in sections can be sent to front/back too
        pm.moveBoxTokenToEdge("section:reference", front: true)
        #expect(pm.orderedBoxTokens().last == "section:reference")

        pm.moveBoxTokenToEdge("section:reference", front: false)
        #expect(pm.orderedBoxTokens().first == "section:reference")

        // The order the list of boxes writes when one is dragged.
        let dragged = pm.orderedBoxTokens().filter { $0 != "section:reference" }
        let place = dragged.firstIndex(of: "section:verseContent")! + 1
        pm.mutateProfile { $0.boxOrder = Array(dragged[..<place]) + ["section:reference"] + Array(dragged[place...]) }
        let after = pm.orderedBoxTokens()
        #expect(after.firstIndex(of: "section:reference") == after.firstIndex(of: "section:verseContent")! + 1)
    }

    @Test func freezeSnapshotsBoxFrames() {
        let pm = makeTestManager()
        let custom = PresentationManager.TextBoxFrame(x: 0.1, y: 0.1, width: 0.5, height: 0.3)
        // The presenter on the output, which is not always the one being edited.
        let key = pm.outputProfileKey
        pm.setBoxFrame(custom, for: .verseContent, in: key)

        pm.toggleFreeze()
        pm.setBoxFrame(.defaultVerse, for: .verseContent, in: key)

        // Output keeps the frozen frame while live edits continue underneath
        #expect(pm.outputLook.frame(of: .verseContent) == custom)
        #expect(pm.boxFrame(for: .verseContent, in: key) == .defaultVerse)

        pm.toggleFreeze()
        #expect(pm.outputLook.frame(of: .verseContent) == .defaultVerse)
    }
}
