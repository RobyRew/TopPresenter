//
//  ThemeTests.swift
//  TopPresenterTests
//
//  Themes, one for all and one for each presenter; media and clocks in boxes.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - Per-presenter themes (B1)
//
// Off by default so nothing changes for anyone who does not ask for it. On, each
// presenter resolves its own theme and anything unassigned still falls back to the
// global one — turning the switch on is never a cliff.
@MainActor struct PerPresenterThemeTests {

    private func twoThemes(_ pm: PresentationManager) -> (UUID, UUID) {
        pm.setStaticText("look-A", for: .reference, in: "bible")
        pm.setStaticText("look-A", for: .reference, in: "song")
        let a = pm.saveCurrentAsTheme(named: "A").id
        pm.setStaticText("look-B", for: .reference, in: "bible")
        pm.setStaticText("look-B", for: .reference, in: "song")
        let b = pm.saveCurrentAsTheme(named: "B").id
        return (a, b)
    }

    @Test func unifiedIsTheDefaultAndBehavesAsBefore() {
        let pm = makeTestManager()
        #expect(pm.usesPerPresenterThemes == false)
        let (a, _) = twoThemes(pm)

        pm.applyTheme(id: a)

        // One theme dressed every presenter, and it is the global one.
        #expect(pm.activeThemeID == a)
        #expect(pm.staticText(for: .reference, in: "bible") == "look-A")
        #expect(pm.staticText(for: .reference, in: "song") == "look-A")
        #expect(pm.themeAssignments.isEmpty)
    }

    @Test func unassignedPresentersFallBackToTheGlobalTheme() {
        let pm = makeTestManager()
        let (a, b) = twoThemes(pm)
        pm.activeThemeID = a
        pm.themeAssignments["song"] = b
        pm.setUsesPerPresenterThemes(true)

        #expect(pm.resolvedThemeID(for: "song") == b)
        #expect(pm.resolvedThemeID(for: "bible") == a)   // no assignment → global
        #expect(pm.resolvedThemeID(for: "media") == a)
    }

    /// The looks follow the switch, in one step that can be undone, and which
    /// presenter had which theme is kept.
    @Test func theSwitchPutsTheThemesOnAndTakesThemOff() {
        let pm = makeTestManager()
        let (a, b) = twoThemes(pm)
        pm.applyTheme(id: a)
        pm.setUsesPerPresenterThemes(true)
        pm.applyTheme(id: b, toProfileOnly: "song")
        #expect(pm.staticText(for: .reference, in: "song") == "look-B")

        pm.lastUndoRegistration = .distantPast
        pm.setUsesPerPresenterThemes(false)
        #expect(pm.resolvedThemeID(for: "song") == a)
        #expect(pm.staticText(for: .reference, in: "song") == "look-A", "it went on wearing the theme the gallery said nobody wore")
        #expect(pm.themeAssignments["song"] == b)

        pm.undoLayout()
        #expect(pm.usesPerPresenterThemes)
        #expect(pm.staticText(for: .reference, in: "song") == "look-B")

        pm.setUsesPerPresenterThemes(false)
        pm.setUsesPerPresenterThemes(true)
        #expect(pm.staticText(for: .reference, in: "song") == "look-B")
        #expect(pm.staticText(for: .reference, in: "bible") == "look-A")
    }

    // 1a
    @Test func inPerPresenterModeApplyingDressesOnlyTheActivePresenter() {
        let pm = makeTestManager()
        let (a, b) = twoThemes(pm)
        pm.applyTheme(id: a)                 // unified: everyone on A
        pm.setUsesPerPresenterThemes(true)
        pm.activeProfileKey = "song"

        pm.applyTheme(id: b)

        #expect(pm.staticText(for: .reference, in: "song") == "look-B")
        #expect(pm.staticText(for: .reference, in: "bible") == "look-A", "Bible must not move")
        #expect(pm.themeAssignments["song"] == b)
        #expect(pm.themeAssignments["bible"] == nil)
        #expect(pm.activeThemeID == a, "the global theme is unchanged")
    }

    @Test func aMixedLookIsWhatTheFeatureIsFor() {
        let pm = makeTestManager()
        let (a, b) = twoThemes(pm)
        pm.setUsesPerPresenterThemes(true)

        pm.applyTheme(id: a, toProfileOnly: "bible")
        pm.applyTheme(id: b, toProfileOnly: "song")

        #expect(pm.staticText(for: .reference, in: "bible") == "look-A")
        #expect(pm.staticText(for: .reference, in: "song") == "look-B")
    }

    @Test func applyingAThemeThatLacksThePresenterLeavesItAlone() {
        let pm = makeTestManager()
        pm.setStaticText("mine", for: .reference, in: "media")
        var partial = pm.saveCurrentAsTheme(named: "Partial")
        partial.payload.profiles["media"] = nil
        if let i = pm.themes.firstIndex(where: { $0.id == partial.id }) { pm.themes[i] = partial }

        pm.applyTheme(id: partial.id, toProfileOnly: "media")

        #expect(pm.staticText(for: .reference, in: "media") == "mine")
        #expect(pm.themeAssignments["media"] == nil, "a no-op must not claim the pin")
    }

    @Test func clearingAnAssignmentReturnsToTheGlobalTheme() {
        let pm = makeTestManager()
        let (a, b) = twoThemes(pm)
        pm.activeThemeID = a
        pm.setUsesPerPresenterThemes(true)
        pm.themeAssignments["song"] = b

        pm.clearThemeAssignment(for: "song")
        #expect(pm.resolvedThemeID(for: "song") == a)
    }

    // 4b
    @Test func aThemeAPresenterIsPinnedToCannotBeDeleted() {
        let pm = makeTestManager()
        let (a, b) = twoThemes(pm)
        pm.setUsesPerPresenterThemes(true)
        pm.themeAssignments["song"] = b
        pm.themeAssignments["text"] = b

        let blockers = pm.deleteTheme(id: b)

        #expect(blockers == ["song", "text"], "must name who is using it")
        #expect(pm.themes.contains { $0.id == b }, "and must not delete it")

        // An unpinned one still deletes.
        #expect(pm.deleteTheme(id: a).isEmpty)
        #expect(!pm.themes.contains { $0.id == a })
    }

    /// A theme that says nothing about a presenter leaves it as it is.
    @Test func aPresenterTheThemeDoesNotHaveKeepsItsLook() async throws {
        let source = makeTestManager()
        var saved = source.saveCurrentAsTheme(named: "Partial")
        saved.payload.profiles["media"] = nil
        saved.payload.profiles["text"] = nil
        source.themes = [saved]

        let package = FileManager.default.temporaryDirectory
            .appendingPathComponent("tp-partial-\(UUID().uuidString).tptheme")
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        let target = makeTestManager()
        target.setStaticText("mine", for: .reference, in: "media")
        let imported = try await target.importTheme(from: package)
        #expect(imported.payload.profiles.keys.sorted() == ["bible", "song"], "a theme of two presenters stays one")
        target.applyTheme(id: imported.id)
        #expect(target.staticText(for: .reference, in: "media") == "mine")
        #expect(target.profile("media").hasLiveMediaBox)
        #expect(!target.orderedBoxTokens(in: "text").isEmpty)
    }
}

// MARK: - Combining themes
//
// A combination IS a theme — a plain, full-fledged one. It COPIES the chosen
// profiles, so editing a source afterwards leaves it alone, and it exports,
// imports, applies and deletes like any other. There is no separate pack entity
// and no second file extension.
@MainActor struct CombinedThemeTests {

    private func sourceThemes(_ pm: PresentationManager) -> (UUID, UUID) {
        for key in PresentationManager.profileKeys {
            pm.setStaticText("galaxie-\(key)", for: .reference, in: key)
        }
        let galaxie = pm.saveCurrentAsTheme(named: "Galaxie").id
        for key in PresentationManager.profileKeys {
            pm.setStaticText("default-\(key)", for: .reference, in: key)
        }
        let standard = pm.saveCurrentAsTheme(named: "Default").id
        return (galaxie, standard)
    }

    @Test func itTakesEachPresenterFromItsChosenSource() throws {
        let pm = makeTestManager()
        let (galaxie, standard) = sourceThemes(pm)

        let combined = try #require(pm.combineThemes(picks: ["bible": galaxie, "song": standard]))

        #expect(combined.payload.profiles["bible"]?.staticTexts[TextBoxSection.reference.rawValue] == "galaxie-bible")
        #expect(combined.payload.profiles["song"]?.staticTexts[TextBoxSection.reference.rawValue] == "default-song")
    }

    @Test func itIsANormalThemeInTheLibrary() throws {
        let pm = makeTestManager()
        let (galaxie, standard) = sourceThemes(pm)
        let combined = try #require(pm.combineThemes(picks: ["bible": galaxie, "song": standard]))

        #expect(pm.themes.contains { $0.id == combined.id })
        #expect(combined.id != galaxie && combined.id != standard, "a new theme gets a new id")
        // Applies and deletes like any other.
        pm.applyTheme(id: combined.id)
        #expect(pm.activeThemeID == combined.id)
        #expect(pm.deleteTheme(id: combined.id).isEmpty)
    }

    @Test func itCopiesRatherThanReferences() throws {
        let pm = makeTestManager()
        let (galaxie, standard) = sourceThemes(pm)
        let combined = try #require(pm.combineThemes(picks: ["bible": galaxie, "song": standard]))

        // Edit the SOURCE afterwards. A reference would follow; a copy must not.
        let i = try #require(pm.themes.firstIndex(where: { $0.id == galaxie }))
        pm.themes[i].payload.profiles["bible"]?.staticTexts[TextBoxSection.reference.rawValue] = "edited"

        let stored = try #require(pm.themes.first(where: { $0.id == combined.id }))
        #expect(stored.payload.profiles["bible"]?.staticTexts[TextBoxSection.reference.rawValue] == "galaxie-bible")
    }

    @Test func theNameIsBuiltFromItsSourcesAndStaysUnique() throws {
        let pm = makeTestManager()
        let (galaxie, standard) = sourceThemes(pm)

        let first = try #require(pm.combineThemes(picks: ["bible": galaxie, "song": standard]))
        #expect(first.name == "Galaxie + Default")

        // Combining the same pair again must not leave two identical cards.
        let second = try #require(pm.combineThemes(picks: ["bible": galaxie, "song": standard]))
        #expect(second.name == "Galaxie + Default 2")

        // And it can be renamed like any theme.
        pm.renameTheme(id: second.id, to: "Duminică")
        #expect(pm.themes.first(where: { $0.id == second.id })?.name == "Duminică")
    }

    @Test func presentersNotChosenKeepTheirCurrentLook() throws {
        let pm = makeTestManager()
        let (galaxie, _) = sourceThemes(pm)
        pm.setStaticText("live-media", for: .reference, in: "media")

        let combined = try #require(pm.combineThemes(picks: ["bible": galaxie]))

        // Combining two presenters must not silently reset the other two.
        #expect(combined.payload.profiles["media"]?.staticTexts[TextBoxSection.reference.rawValue] == "live-media")
    }

    @Test func theGlobalsComeFromAnExplicitBase() throws {
        let pm = makeTestManager()
        pm.fontSize = 40
        let a = pm.saveCurrentAsTheme(named: "Big").id
        pm.fontSize = 18
        let b = pm.saveCurrentAsTheme(named: "Small").id

        // Shared text globals can only come from one source, so it is stated
        // rather than left to dictionary ordering.
        let fromA = try #require(pm.combineThemes(picks: ["bible": a, "song": b], base: a))
        #expect(fromA.payload.fontSize == 40)
        let fromB = try #require(pm.combineThemes(picks: ["bible": a, "song": b], base: b))
        #expect(fromB.payload.fontSize == 18)
    }

    @Test func itSurvivesExportAndImportLikeAnyTheme() async throws {
        let pm = makeTestManager()
        let (galaxie, standard) = sourceThemes(pm)
        let combined = try #require(pm.combineThemes(picks: ["bible": galaxie, "song": standard]))

        let package = FileManager.default.temporaryDirectory
            .appendingPathComponent("tp-combined-\(UUID().uuidString).tptheme")
        defer { try? FileManager.default.removeItem(at: package) }
        try await pm.exportTheme(id: combined.id, to: package)

        let target = makeTestManager()
        let imported = try await target.importTheme(from: package)
        #expect(imported.payload.profiles["bible"]?.staticTexts[TextBoxSection.reference.rawValue] == "galaxie-bible")
        #expect(imported.payload.profiles["song"]?.staticTexts[TextBoxSection.reference.rawValue] == "default-song")
    }

    @Test func nonsensicalInputIsRefusedRatherThanGuessed() {
        let pm = makeTestManager()
        #expect(pm.combineThemes(picks: [:]) == nil)
        #expect(pm.combineThemes(picks: ["bible": UUID()]) == nil, "unknown source theme")
        #expect(pm.combineThemes(picks: ["nope": UUID()]) == nil, "unknown profile key")
    }
}

// MARK: - Media sources
//
// Media used to fall through to `default` in sourceOptions and offer the Bible's
// entire list — verse text, Strong's numbers, cross-references — none of which a
// media caption can ever resolve.
@MainActor struct MediaSourceTests {

    @Test func mediaNoLongerOffersBibleOnlySources() {
        let raws = Set(PresentationManager.sourceOptions(for: "media").map(\.raw))
        // mainText/reference/subtitle are COMMON now — every presenter carries
        // them. What must stay out is what only a Bible can supply.
        for bibleOnly in ["translation", "strongs", "crossReference", "gloss", "heading"] {
            #expect(!raws.contains(bibleOnly), "media must not offer '\(bibleOnly)'")
        }
    }

    @Test func mediaOffersItsOwnAndTheGenericOnes() {
        let raws = Set(PresentationManager.sourceOptions(for: "media").map(\.raw))
        for own in ["mediaFile", "mediaName", "mediaKind", "mediaExtension"] {
            #expect(raws.contains(own), "media should offer '\(own)'")
        }
        for generic in ["static", "date", "time", "slideNumber"] {
            #expect(raws.contains(generic), "every presenter keeps '\(generic)'")
        }
    }

    @Test func theOtherPresentersAreUnchanged() {
        let bible = Set(PresentationManager.sourceOptions(for: "bible").map(\.raw))
        #expect(bible.contains("mainText") && bible.contains("strongs"))
        #expect(!bible.contains("mediaFile"), "media specifics stay out of Bible")

        let song = Set(PresentationManager.sourceOptions(for: "song").map(\.raw))
        #expect(song.contains("songKey") && !song.contains("translation"))
    }

    @Test func mediaSourcesResolveFromTheLiveFile() {
        let url = URL(fileURLWithPath: "/tmp/Worship Loop.MP4")
        func resolve(_ raw: String) -> String {
            PresentationManager.SlideValues(mediaKind: .video, url: url).text(source: raw)
        }
        #expect(resolve("mediaFile") == "Worship Loop.MP4")
        #expect(resolve("mediaName") == "Worship Loop")
        #expect(resolve("mediaExtension") == "MP4")
        #expect(resolve("mediaKind") == "Video")
    }

    @Test func mediaSourcesAreEmptyWithNothingLiveRatherThanWrong() {
        func resolve(_ raw: String) -> String {
            PresentationManager.SlideValues().text(source: raw, auto: "fallback")
        }
        // Empty, not the auto fallback: a caption bound to the file name must go
        // blank when nothing is playing, not show unrelated content.
        #expect(resolve("mediaFile").isEmpty)
        #expect(resolve("mediaKind").isEmpty)
    }
}

// MARK: - The media presenter's own casete
//
// Every source the media presenter offers was reachable in the editor and dead on
// the projector: `setMedia` blanked the text fields the common sources read from,
// and the output refused to draw text boxes at all while media was live. An
// operator could configure a title, a countdown or a slide timer over a clip, see
// it in the box list, and never see it on screen.
@MainActor struct MediaPresenterSourceTests {

    @Test func goingLiveWithMediaCarriesItsTitle() {
        let pm = makeTestManager()
        pm.showMedia(.video, url: URL(fileURLWithPath: "/tmp/Worship Loop.MP4"))

        // „Titlu media (live)" reads `reference`. It used to be blanked, so every
        // box bound to it resolved empty and never mounted.
        #expect(pm.liveContent.reference == "Worship Loop")
        #expect(pm.liveContent.contentType == .media)
    }

    @Test func theTitleCaseteResolvesAgainstTheLiveClip() {
        let pm = makeTestManager()
        pm.showMedia(.video, url: URL(fileURLWithPath: "/tmp/Anunț.mov"))
        pm.setSourceRaw("reference", for: .reference, in: "media")
        pm.updateScreen()
        #expect(pm.outputLook.text(of: .reference, pm.liveContent.slide) == "Anunț")
    }

    @Test func aPreviewResolvesMediaSourcesBeforeTheClipGoesLive() {
        let pm = makeTestManager()
        pm.setSourceRaw("mediaName", for: .reference, in: "media")
        let pending = PresentationManager.SlideValues(mediaKind: .video, url: URL(fileURLWithPath: "/tmp/Intro Bumper.mov"))
        #expect(pm.previewLook(in: "media").text(of: .reference, pending) == "Intro Bumper")
        #expect(pm.outputLook.text(of: .reference, pm.liveContent.slide).isEmpty)
    }

    @Test func theGenericSourcesAllHaveSomewhereToLiveInMedia() {
        // The common core is main text / title / subtitle. Every one of them needs
        // a built-in casetă to be bound to, or the presenter is not "like the
        // others" no matter what the source picker offers.
        let sections = PresentationManager.relevantSections(for: "media")
        #expect(sections.contains(.verseContent))
        #expect(sections.contains(.reference))
        #expect(sections.contains(.subtitle))

        let sources = PresentationManager.sourceOptions(for: "media").map(\.raw)
        for generic in ["static", "date", "time", "slideNumber", "countdown", "elapsed", "slideTimer"] {
            #expect(sources.contains(generic), "media lost the generic '\(generic)' source")
        }
        for common in ["mainText", "reference", "subtitle"] {
            #expect(sources.contains(common), "media lost the common '\(common)' source")
        }
    }

    @Test func mediaSourcesNeverResolveToBibleContent() {
        // The editor canvas and the right panel both fed these boxes the
        // operator's BIBLE selection, because "media" fell into the `default:`
        // arm of their sample switches. The Media theme showed a verse in its
        // main box and "Geneza 1:1" in its title — text the media presenter can
        // never actually produce. Nothing in the media presenter's own resolution
        // may read a Bible field.
        let pm = makeTestManager()
        let slide = PresentationManager.SlideValues(mediaKind: .video, url: URL(fileURLWithPath: "/tmp/Intro Bumper.mov"))

        for raw in ["mainText", "reference", "subtitle", "translation"] {
            pm.setSourceRaw(raw, for: .verseContent, in: "media")
            let text = pm.look(in: "media").text(of: .verseContent, slide)
            // The name of the file is its title; the rest it does not have.
            #expect(text == (raw == "reference" ? "Intro Bumper" : ""), "'\(raw)' invented content for a media box")
        }

        // The media-specific ones DO resolve — against the file, not the Bible.
        pm.setSourceRaw("mediaName", for: .verseContent, in: "media")
        #expect(pm.look(in: "media").text(of: .verseContent, slide) == "Intro Bumper")
    }

    @Test func withNoMediaSelectedTheBoxesAreEmpty() {
        // "…or nothing if no file is selected" — an empty box does not mount, so
        // an idle media presenter projects a clean screen rather than stale text.
        let pm = makeTestManager()
        for raw in ["mediaFile", "mediaName", "mediaKind", "mediaExtension", "reference"] {
            pm.setSourceRaw(raw, for: .reference, in: "media")
            let text = pm.look(in: "media").text(of: .reference, PresentationManager.SlideValues())
            #expect(text.isEmpty, "'\(raw)' showed something with no media selected")
        }
    }

    @Test func theMediaProfileStillOptsOutOfBibleOnlyBoxes() {
        // Widening the list must not hand media a translation-name box: nothing
        // ever fills it, so it would be a permanently empty casetă in the list.
        #expect(!PresentationManager.relevantSections(for: "media").contains(.translationName))
        #expect(!PresentationManager.relevantSections(for: "media").contains(.chords))
    }
}

// MARK: - Live media as a casetă
//
// Full-screen media used to be two hard-coded layers in the output that bypassed
// the box system, so it could not be moved, resized, reordered, hidden or given a
// transition. It is an ordinary media casetă now, shipped full-bleed.
@MainActor struct LiveMediaBoxTests {

    @Test func theMediaProfileShipsAFullBleedLiveBox() {
        let profile = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        let live = profile.mediaBoxes.first { $0.sourceRaw == "live" }
        let box = live
        #expect(box != nil, "media should ship a live casetă")
        #expect(box?.frame.x == 0 && box?.frame.y == 0)
        #expect(box?.frame.width == 1 && box?.frame.height == 1, "full bleed to start")
        #expect(profile.boxOrder.contains("media:" + (box?.id.uuidString ?? "")))
    }

    @Test func itIsAnOrdinaryCaseteInEveryWay() throws {
        let pm = makeTestManager()
        let box = try #require(pm.profile("media").mediaBoxes.first { $0.sourceRaw == "live" })
        let token = PresentationManager.mediaToken(box.id)

        // Listed, so it appears in the casete list and on the canvas.
        #expect(pm.orderedBoxTokens(in: "media").contains(token))

        // Movable and resizable like anything else.
        var moved = box
        moved.frame = PresentationManager.TextBoxFrame(x: 0.1, y: 0.1, width: 0.5, height: 0.4)
        pm.updateMediaBox(moved, in: "media")
        #expect(pm.mediaBox(id: box.id, in: "media")?.frame.width == 0.5)

        // Hideable, and colourable — both keyed by the same token as any box.
        pm.setBoxColorHex("#123456", forToken: token, in: "media")
        #expect(pm.boxColorHex(forToken: token, in: "media") == "#123456")
    }

    @Test func aFileBackedBoxIsUnaffected() {
        let pm = makeTestManager()
        var file = PresentationManager.MediaBox()
        file.fileName = "logo.png"
        #expect(file.sourceRaw == "file", "existing boxes keep their own file")
        pm.mutateProfile("bible") { $0.mediaBoxes = [file] }
        #expect(!pm.profile("bible").hasLiveMediaBox)
    }

    @Test func theLiveBoxSurvivesAThemeRoundTrip() async throws {
        let source = makeTestManager()
        _ = source.saveCurrentAsTheme(named: "WithLive")
        let saved = try #require(source.themes.first(where: { $0.name == "WithLive" }))
        let package = FileManager.default.temporaryDirectory
            .appendingPathComponent("tp-live-\(UUID().uuidString).tptheme")
        defer { try? FileManager.default.removeItem(at: package) }
        try await source.exportTheme(id: saved.id, to: package)

        let target = makeTestManager()
        let imported = try await target.importTheme(from: package)
        let live = imported.payload.profiles["media"]?.mediaBoxes.first { $0.sourceRaw == "live" }
        #expect(live != nil, "the live casetă must survive export/import")
    }
}

// MARK: - Dynamic casetes: clock, countdown, elapsed (G2)
//
// Configuration rides in the box's EXISTING sourceFormat slot rather than new
// LayoutProfile fields — that slot exists to configure a source, and it already
// flows through themes, export/import and undo, so a countdown survives all of
// that with no schema change.
@MainActor struct ClockOptionsTests {

    typealias Options = PresentationManager.ClockOptions

    @Test func theEncodingRoundTrips() {
        let target = ISO8601DateFormatter().date(from: "2026-12-25T10:30:00Z")!
        let original = Options(style: "hms", timeZoneID: "Europe/Madrid", target: target)
        let decoded = Options(raw: original.raw)
        #expect(decoded == original)
    }

    @Test func aBareStyleStillParses() {
        // Every format string written before this existed is just a style, and has
        // to keep meaning exactly what it meant.
        #expect(Options(raw: "hms").style == "hms")
        #expect(Options(raw: "hms").timeZoneID.isEmpty)
        #expect(Options(raw: "hms").target == nil)
        #expect(Options(raw: "").style.isEmpty)
    }

    @Test func unknownSegmentsAreIgnoredRatherThanBreaking() {
        // So a theme written by a newer build degrades to its style here instead
        // of failing to parse.
        let o = Options(raw: "hms|tz=UTC|somethingNew=42")
        #expect(o.style == "hms")
        #expect(o.timeZoneID == "UTC")
    }

    @Test func anUnknownTimeZoneFallsBackToTheCurrentOne() {
        #expect(Options(raw: "hm|tz=Not/AZone").timeZone == .current)
    }

    @Test func theClockHonoursItsTimeZone() {
        let noon = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!
        let utc = PresentationManager.formattedClock(source: "time", format: "hm|tz=UTC", now: noon)
        let tokyo = PresentationManager.formattedClock(source: "time", format: "hm|tz=Asia/Tokyo", now: noon)

        #expect(utc != tokyo, "a zone must actually change the reading")

        // Derive the expected hour instead of hard-coding it: on a 12-hour locale
        // 21:00 renders as "09", so an assertion on "21" passes locally and fails
        // on a US-locale CI runner. This asserts the CONTRACT — the reading matches
        // that zone's wall clock — in whatever form the locale writes it.
        func hour(_ zone: String) -> Int {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: zone)!
            return cal.component(.hour, from: noon)
        }
        #expect(hour("Asia/Tokyo") - hour("UTC") == 9, "sanity: the zones differ by nine hours")
        #expect(utc.contains(String(format: "%02d", hour("UTC"))) || utc.contains("\(hour("UTC"))"))
    }

    @Test func countdownCountsTowardsItsTarget() {
        // A whole second: the encoding is second-precision on purpose — a
        // countdown has no use for milliseconds — so a fractional `now` would
        // shift the difference by that fraction.
        let now = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!
        let raw = Options(style: "", timeZoneID: "", target: now.addingTimeInterval(3661)).raw
        #expect(PresentationManager.formattedClock(source: "countdown", format: raw, now: now) == "1:01:01")

        let soon = Options(style: "", timeZoneID: "", target: now.addingTimeInterval(65)).raw
        #expect(PresentationManager.formattedClock(source: "countdown", format: soon, now: now) == "1:05")
    }

    @Test func aPassedTargetClampsToZeroRatherThanGoingNegative() {
        let now = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!
        let raw = Options(style: "", timeZoneID: "", target: now.addingTimeInterval(-90)).raw
        // "-1:30" on a projector is worse than "0:00".
        #expect(PresentationManager.formattedClock(source: "countdown", format: raw, now: now) == "0:00")
    }

    @Test func elapsedCountsAwayFromItsTarget() {
        let now = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!
        let raw = Options(style: "", timeZoneID: "", target: now.addingTimeInterval(-125)).raw
        #expect(PresentationManager.formattedClock(source: "elapsed", format: raw, now: now) == "2:05")
    }

    @Test func anUnconfiguredCountdownReadsAsZero() {
        // Not a stale or absurd number: an unconfigured box should read "not
        // started", not "wrong".
        #expect(PresentationManager.formattedClock(source: "countdown", format: "", now: Date()) == "0:00")
    }

    @Test func spanStylesKeepAStableWidth() {
        #expect(PresentationManager.formattedSpan(59, style: "") == "0:59")
        #expect(PresentationManager.formattedSpan(3600, style: "") == "1:00:00")
        #expect(PresentationManager.formattedSpan(3661, style: "mmss") == "61:01")
        #expect(PresentationManager.formattedSpan(3661, style: "hm") == "1:01")
    }

    @Test func everyPresenterOffersTheNewSources() {
        for key in PresentationManager.profileKeys {
            let raws = Set(PresentationManager.sourceOptions(for: key).map(\.raw))
            #expect(raws.contains("countdown"), "\(key) should offer a countdown")
            #expect(raws.contains("elapsed"), "\(key) should offer elapsed time")
        }
    }
}

// MARK: - Clock refresh cadence
//
// A box ticks only when it shows a time, and only as fast as that needs.
@MainActor struct ClockTickTests {
    private func tick(_ source: String, _ format: String = "") -> TimeInterval? { PresentationManager.clockTick(source: source, format: format) }

    @Test func noTimeBoxMeansNoTicking() {
        #expect(tick("static") == nil)
        #expect(tick("reference", "hms") == nil)
    }

    @Test func minutePrecisionTicksEveryMinute() { #expect(tick("time", "hm") == 60) }
    @Test func secondsForceTheFastTick() { #expect(tick("time", "hms") == 1) }

    @Test(arguments: ["countdown", "elapsed", "slideTimer"]) func aSpanTicksEverySecond(source: String) {
        #expect(tick(source) == 1)
        // Asking for 1 s here would wake the output sixty times a minute to
        // redraw a number that cannot have changed.
        #expect(tick(source, "hm") == 60)
    }
}

// MARK: - Saving a theme for one presenter (3c)
//
// In per-presenter mode the four may be wearing four different themes, so "save
// the current look" is ambiguous — a full snapshot would bottle the mix, which is
// rarely what someone editing one presenter means. The editor asks; these hold
// what each answer does.
@MainActor struct SingleProfileThemeTests {

    @Test func savingOnePresenterKeepsOnlyThatProfile() {
        let pm = makeTestManager()
        for key in PresentationManager.profileKeys {
            pm.setStaticText("look-\(key)", for: .reference, in: key)
        }

        let theme = pm.saveCurrentAsTheme(named: "Just songs", onlyProfile: "song")

        #expect(theme.payload.profiles.keys.sorted() == ["song"])
        #expect(theme.payload.profiles["song"]?.staticTexts[TextBoxSection.reference.rawValue] == "look-song")
    }

    @Test func itIsTaggedWithThePresenterItCameFrom() {
        let pm = makeTestManager()
        let theme = pm.saveCurrentAsTheme(named: "Only bible", onlyProfile: "bible")
        #expect(theme.formatRaw == "bible", "so the gallery can badge it")
    }

    @Test func savingEverythingStillDoes() {
        let pm = makeTestManager()
        let theme = pm.saveCurrentAsTheme(named: "All four")
        #expect(theme.payload.profiles.count == PresentationManager.profileKeys.count)
        #expect(theme.formatRaw == "all")
    }

    /// It is still a theme of that one presenter on the other computer.
    @Test func theOthersStayOutOfItsPackage() async throws {
        let pm = makeTestManager()
        pm.setStaticText("mine", for: .reference, in: "bible")
        let theme = pm.saveCurrentAsTheme(named: "Bible only", onlyProfile: "bible")

        let package = FileManager.default.temporaryDirectory
            .appendingPathComponent("tp-single-\(UUID().uuidString).tptheme")
        defer { try? FileManager.default.removeItem(at: package) }
        try await pm.exportTheme(id: theme.id, to: package)

        let target = makeTestManager()
        target.setStaticText("theirs", for: .reference, in: "song")
        let imported = try await target.importTheme(from: package)
        #expect(Array(imported.payload.profiles.keys) == ["bible"])
        target.applyTheme(id: imported.id)
        #expect(target.staticText(for: .reference, in: "bible") == "mine")
        #expect(target.staticText(for: .reference, in: "song") == "theirs", "a theme for the Bible reset the songs")
        #expect(target.profile("media").hasLiveMediaBox, "and media had nothing left to be drawn in")
    }

    @Test func applyingItInPerPresenterModeTouchesOnlyThatPresenter() {
        let pm = makeTestManager()
        pm.setStaticText("bible-look", for: .reference, in: "bible")
        pm.setStaticText("song-look", for: .reference, in: "song")
        let theme = pm.saveCurrentAsTheme(named: "Bible only", onlyProfile: "bible")

        pm.setUsesPerPresenterThemes(true)
        pm.applyTheme(id: PresentationManager.plainLookID, toProfileOnly: "bible")
        #expect(pm.staticText(for: .reference, in: "bible") != "bible-look")
        pm.applyTheme(id: theme.id, toProfileOnly: "bible")

        #expect(pm.staticText(for: .reference, in: "bible") == "bible-look")
        #expect(pm.staticText(for: .reference, in: "song") == "song-look", "untouched")
    }
}

// MARK: - Clock legibility
@MainActor struct ClockAmPmTests {

    @Test func aTwelveHourLocaleKeepsAmPm() {
        // Dropping it rendered 21:00 as a bare "09" — indistinguishable from nine
        // in the morning on a projector. Found because a CI runner on a US locale
        // failed a test that passed on a 24-hour machine.
        let evening = ISO8601DateFormatter().date(from: "2026-06-15T21:00:00Z")!
        let text = PresentationManager.formattedClock(source: "time", format: "hm|tz=UTC", now: evening)

        if PresentationManager.usesTwentyFourHourClock {
            #expect(text.contains("21"), "a 24-hour locale writes the hour plainly")
        } else {
            // Either the marker is present, or the hour is unambiguous on its own.
            let marked = text.uppercased().contains("PM") || text.uppercased().contains("P.M")
            #expect(marked, "a 12-hour locale must not drop the marker: \(text)")
        }
    }

    @Test func middayAndMidnightStayDistinct() {
        let noon = ISO8601DateFormatter().date(from: "2026-06-15T12:00:00Z")!
        let midnight = ISO8601DateFormatter().date(from: "2026-06-15T00:00:00Z")!
        let a = PresentationManager.formattedClock(source: "time", format: "hm|tz=UTC", now: noon)
        let b = PresentationManager.formattedClock(source: "time", format: "hm|tz=UTC", now: midnight)
        #expect(a != b, "12:00 and 00:00 must not render identically")
    }
}

// MARK: - Slide timer
@MainActor struct SlideTimerTests {

    @Test func itCountsFromWhenTheContentWentLive() {
        let shown = Date().addingTimeInterval(-95)
        #expect(PresentationManager.SlideValues(shownAt: shown).text(source: "slideTimer") == "1:35")
    }

    @Test func itResetsOnEverySlide() throws {
        let pm = makeTestManager()
        pm.showBibleVerse(text: "one", reference: "Gen 1:1")
        let first = try #require(pm.liveContent.shownAt)
        pm.showBibleVerse(text: "two", reference: "Gen 1:2")
        // Unlike `elapsed`, which needs a target, this restarts by itself.
        #expect(try #require(pm.liveContent.shownAt) > first)
    }

    @Test func withNothingLiveItReadsZero() {
        #expect(PresentationManager.SlideValues().text(source: "slideTimer") == "0:00")
    }

    @Test func everyPresenterOffersIt() {
        for key in PresentationManager.profileKeys {
            let raws = Set(PresentationManager.sourceOptions(for: key).map(\.raw))
            #expect(raws.contains("slideTimer"), "\(key) should offer the slide timer")
        }
    }

}

// MARK: - The common source core
//
// A casetă used to behave differently depending on which presenter you happened
// to be editing: four disjoint source lists, so a media caption could not show
// the main text and a slide could not show a subtitle, for no reason the operator
// could see. The choices are shared now; only the LABELS follow the presenter.
@MainActor struct CommonSourceCoreTests {

    @Test func everyPresenterCarriesTheSameCore() {
        for key in PresentationManager.profileKeys {
            let raws = Set(PresentationManager.sourceOptions(for: key).map(\.raw))
            for core in ["mainText", "reference", "subtitle"] {
                #expect(raws.contains(core), "\(key) is missing the common '\(core)'")
            }
        }
    }

    @Test func everyPresenterCarriesTheSameGenerics() {
        let generic = Set(PresentationManager.genericSourceOptions().map(\.raw))
        #expect(generic == ["static", "date", "time", "slideNumber",
                            "countdown", "elapsed", "slideTimer", "next", "notes"])
        for key in PresentationManager.profileKeys {
            let raws = Set(PresentationManager.sourceOptions(for: key).map(\.raw))
            #expect(generic.isSubset(of: raws), "\(key) is missing a generic source")
        }
    }

    @Test func theLabelsStillFollowThePresenter() {
        func label(_ key: String, _ raw: String) -> String? {
            PresentationManager.sourceOptions(for: key).first { $0.raw == raw }?.label
        }
        // Same field, different meaning: the choice is shared, the wording is not.
        #expect(label("song", "mainText") != label("bible", "mainText"))
        #expect(label("text", "reference") != label("bible", "reference"))
    }

    @Test func specificsStayWithTheirPresenter() {
        func raws(_ key: String) -> Set<String> {
            Set(PresentationManager.sourceOptions(for: key).map(\.raw))
        }
        #expect(raws("song").contains("ccli") && !raws("bible").contains("ccli"))
        #expect(raws("bible").contains("strongs") && !raws("song").contains("strongs"))
        #expect(raws("media").contains("mediaFile") && !raws("text").contains("mediaFile"))
    }

    @Test func nothingIsListedTwice() {
        for key in PresentationManager.profileKeys {
            let all = PresentationManager.sourceOptions(for: key).map(\.raw)
            #expect(all.count == Set(all).count, "\(key) lists a source twice")
        }
    }

    /// A source in the menu that resolves to nothing would be a dead choice.
    @Test func everyOfferedSourceResolves() {
        let full = PresentationManager.SlideValues(
            mainText: "M", reference: "R", subtitle: "S", translationName: "T", footnote: "F", crossReference: "X", heading: "H", gloss: "G",
            strongs: "N", songAuthor: "A", songCopyright: "C", songCCLI: "CC", songbook: "B", songStyle: "ST", songKey: "K", songTempo: "TE",
            mediaKind: "video", mediaURL: URL(fileURLWithPath: "/tmp/a.mp4"), nextText: "NEXT", notes: "NOTES", shownAt: .now)
        for key in PresentationManager.profileKeys {
            for option in PresentationManager.sourceOptions(for: key) {
                let text = full.text(source: option.raw, auto: "AUTO", staticText: "STATIC")
                #expect(!text.isEmpty && text != "AUTO", "'\(option.raw)' in \(key) resolved to nothing")
            }
        }
    }
}

// MARK: - Seeding the live media casetă into an existing profile
@MainActor struct LiveMediaMigrationTests {

    @Test func anOldProfileWithoutTheCaseteGetsOne() throws {
        let store = makeTestDefaults()
        // A media profile as it looked before the casetă existed.
        var old = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        old.mediaBoxes = []
        old.boxOrder = []
        let blob = try JSONEncoder().encode(["media": old])
        store.set(blob, forKey: "pm_layoutProfiles")

        let pm = makeTestManager(store)

        // Without it a photo or a video has nothing to be drawn in.
        #expect(pm.profile("media").hasLiveMediaBox)
        let live = try #require(pm.profile("media").mediaBoxes.first { $0.sourceRaw == "live" })
        #expect(live.frame.width == 1 && live.frame.height == 1)
        #expect(pm.orderedBoxTokens(in: "media").first == PresentationManager.mediaToken(live.id))
    }

    @Test func aDeliberateDeleteSticksAcrossRelaunch() throws {
        let store = makeTestDefaults()
        var old = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        old.mediaBoxes = []
        store.set(try JSONEncoder().encode(["media": old]), forKey: "pm_layoutProfiles")

        let first = makeTestManager(store)
        let live = try #require(first.profile("media").mediaBoxes.first { $0.sourceRaw == "live" })
        first.removeMediaBox(id: live.id, in: "media")
        #expect(first.profile("media").liveMediaRemoved, "the delete must be recorded, not inferred")
        first.storeLookNow()

        // Relaunch: it must NOT come back, or removing it would be impossible.
        // The intent lives on the PROFILE now — a one-shot UserDefaults flag could
        // only say "seeding already happened", which is a different claim, and it
        // left a theme that predates the casetă unable to ever get one.
        let second = makeTestManager(store)
        #expect(!second.profile("media").hasLiveMediaBox)
    }

    @Test func addingItBackClearsTheDelete() throws {
        let pm = makeTestManager()
        let live = try #require(pm.profile("media").mediaBoxes.first { $0.sourceRaw == "live" })
        pm.removeMediaBox(id: live.id, in: "media")
        #expect(pm.canAddLiveMediaBox(in: "media"))

        pm.addLiveMediaBox(in: "media")
        let added = try #require(pm.profile("media").mediaBoxes.first { $0.isLive })
        #expect(!pm.profile("media").liveMediaRemoved, "asking for it back is consent")
        #expect(pm.orderedBoxTokens(in: "media").contains(PresentationManager.mediaToken(added.id)))
        // Twice would give the module two surfaces fighting over one clip.
        #expect(!pm.canAddLiveMediaBox(in: "media"))
        pm.addLiveMediaBox(in: "media")
        #expect(pm.profile("media").mediaBoxes.filter(\.isLive).count == 1)
    }

    @Test func aProfileThatAlreadyHasOneIsLeftAlone() throws {
        let store = makeTestDefaults()
        let seeded = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        store.set(try JSONEncoder().encode(["media": seeded]), forKey: "pm_layoutProfiles")

        let pm = makeTestManager(store)
        #expect(pm.profile("media").mediaBoxes.filter { $0.sourceRaw == "live" }.count == 1,
                "must not end up with two")
    }

    @Test func existingOverlaysStayOnTop() throws {
        let store = makeTestDefaults()
        var old = PresentationManager.LayoutProfile.defaultProfile(for: "media")
        old.mediaBoxes = []
        var logo = PresentationManager.CustomTextBox()
        logo.text = "logo"
        old.customTextBoxes = [logo]
        old.boxOrder = ["custom:" + logo.id.uuidString]
        store.set(try JSONEncoder().encode(["media": old]), forKey: "pm_layoutProfiles")

        let pm = makeTestManager(store)
        let order = pm.orderedBoxTokens(in: "media")
        let liveIdx = try #require(order.firstIndex { $0.hasPrefix("media:") })
        let logoIdx = try #require(order.firstIndex(of: "custom:" + logo.id.uuidString))
        // Earlier in the list = further back, so the media must sit behind.
        #expect(liveIdx < logoIdx)
    }

    // The failure the operator actually hit: the box list showed four text casete
    // and no media at all, with no way to get one back. Seeding was a one-shot
    // launch migration, so anything that REPLACED the media profile afterwards —
    // applying a theme, importing one, copying another presenter's layout — left
    // the presenter unable to show media, permanently.

    @Test func applyingAThemeThatPredatesTheCaseteStillLeavesOne() throws {
        let pm = makeTestManager()
        // A theme saved before the casetă existed: its media profile has none.
        let theme = pm.saveCurrentAsTheme(named: "Legacy")
        let idx = try #require(pm.themes.firstIndex { $0.id == theme.id })
        pm.themes[idx].payload.profiles["media"]?.mediaBoxes = []
        pm.themes[idx].payload.profiles["media"]?.boxOrder = []

        pm.applyTheme(id: theme.id)
        #expect(pm.profile("media").hasLiveMediaBox, "the media presenter must never end up unable to show media")
    }

    @Test func copyingAnotherPresentersLayoutKeepsTheMediaCasete() {
        let pm = makeTestManager()
        // Bible has no live casetă, and copyProfile replaces the target wholesale.
        pm.copyProfile(from: "bible", to: "media")
        #expect(pm.profile("media").hasLiveMediaBox)
    }

    @Test func healingRespectsADeliberateDeleteEvenAcrossAThemeApply() throws {
        let pm = makeTestManager()
        let live = try #require(pm.profile("media").mediaBoxes.first { $0.sourceRaw == "live" })
        pm.removeMediaBox(id: live.id, in: "media")

        // The intent rides along in the saved profile, so re-applying the theme
        // the operator saved WITHOUT the casetă must not hand it back.
        let theme = pm.saveCurrentAsTheme(named: "NoLiveOnPurpose")
        pm.applyTheme(id: theme.id)
        #expect(!pm.profile("media").hasLiveMediaBox)
    }
}
