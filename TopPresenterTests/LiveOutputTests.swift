//
//  LiveOutputTests.swift
//  TopPresenterTests
//
//  The output hand-over (what a show lets go of), the session runner's start
//  position, the palette's verse snapshot and the reference parser's book
//  choice.
//

import AppKit
import Testing
import Foundation
import SwiftData
import CoreGraphics
import SwiftUI
@testable import TopPresenter

// MARK: - What a show lets go of

@MainActor
@Suite("Live output — a show releases the previous content's state")
struct OutputHandoverTests {
    @Test func aSongReplacesTheBibleAnchor() {
        let pm = makeTestManager()
        let module = UUID()
        pm.showBibleVerse(text: "Fiindcă atât de mult a iubit Dumnezeu lumea", reference: "Ioan 3:16",
                          translationName: "VDC", bookNumber: 43, bookName: "Ioan", chapter: 3,
                          verseStart: 16, verseEnd: 16, translation: "VDC", moduleID: module)
        #expect(pm.bibleLiveAnchor?.moduleID == module)

        pm.showSongVerse(text: "Cât de mare ești", title: "Cât de mare ești", verseLabel: "Verse 1")
        #expect(pm.bibleLiveAnchor == nil,
                "the anchor outlived the passage, so the Bible panel could put verses back over the song")
    }

    @Test func aPassageWithoutCoordinatesDropsTheOldAnchor() {
        let pm = makeTestManager()
        pm.showBibleVerse(text: "a", reference: "Ioan 3:16", bookNumber: 43, chapter: 3,
                          verseStart: 16, verseEnd: 16, translation: "VDC")
        pm.showBibleVerse(text: "b", reference: "Psalmul 23")
        #expect(pm.bibleLiveAnchor == nil)
    }

    @Test func theLiveSongIsKnownUntilSomethingElseShows() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let song = SongFactory.create(title: "Mare ești Tu", context: ctx)
        let pm = makeTestManager()
        let slide = try #require(SongSlideCache.slides(for: song, version: song.activeVersion).first)
        pm.show(slide, of: song, version: song.activeVersion)
        #expect(pm.liveSongID == song.id)
        pm.showCustomText(text: "Anunțuri", title: "Anunțuri")
        #expect(pm.liveSongID == nil)
        #expect(pm.liveCustomSlideID == nil)
    }

    @Test func aReplacedPDFIsNoLongerLive() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 150)
        let pdf = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<3 { pdf.beginPDFPage(nil); pdf.endPDFPage() }
        pdf.closePDF()
        defer { try? FileManager.default.removeItem(at: url) }

        let pm = makeTestManager()
        #expect(pm.showDocument(url: url, page: 1))
        #expect(pm.liveDocument?.page == 1)
        #expect(pm.liveDocument?.count == 3)
        pm.turnDocumentPage(by: 1)
        #expect(pm.liveDocument?.page == 2)
        pm.turnDocumentPage(by: 1)
        #expect(pm.liveDocument?.page == 2, "past the last page it does not begin again")
        pm.showSongVerse(text: "x", title: "t", verseLabel: "Verse 1")
        #expect(pm.liveDocument == nil, "the Media arrows kept paging the PDF back over the song")
        pm.turnDocumentPage(by: 1)
        #expect(pm.liveContent.contentType == .song)
    }

    @Test func clearingForgetsEveryLiveIdentity() {
        let pm = makeTestManager()
        pm.showCustomText(text: "x", title: "t", slideID: UUID())
        #expect(pm.liveCustomSlideID != nil)
        pm.clearOutput()
        #expect(pm.liveCustomSlideID == nil)
        #expect(pm.liveSongID == nil)
        #expect(pm.bibleLiveAnchor == nil)
    }
}

// MARK: - Starting a session at a row

@MainActor
@Suite("Session runner — starting at a clicked row")
struct SessionStartAtTests {
    @Test func startingAtARowPresentsOnlyThatRow() throws {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let schedule = ServiceSchedule(name: "Duminică")
        ctx.insert(schedule)
        for i in 0..<3 {
            let item = ScheduleItem(title: "T\(i)", itemType: "text", content: "c\(i)", order: i)
            ctx.insert(item)
            item.schedule = schedule
        }
        try ctx.save()

        let cues = makeCues(ctx)
        cues.show(schedule, at: 2)
        #expect(cues.runner.itemIndex == 2)
        #expect(cues.pm.liveContent.mainText == "c2")
    }
}

// MARK: - What happens to a session while it runs

@MainActor
@Suite("Session runner — black, corrected words and songs cut another way")
struct SessionWhileRunningTests {
    private func session(_ items: [(type: String, content: String)], in context: ModelContext) throws -> ServiceSchedule {
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        for (order, item) in items.enumerated() {
            let item = ScheduleItem(title: "T\(order)", itemType: item.type, content: item.content, order: order)
            context.insert(item)
            item.schedule = schedule
        }
        try context.save()
        return schedule
    }

    /// The projector lit up seconds after the blank.
    @Test func aBlankStopsWhatIsStillBeingFilledIn() throws {
        let container = try memoryContainer(), context = container.mainContext, index = SearchIndex()
        let schedule = try session([("blank", ""), ("text", "Azi e {{date}}"), ("blank", "")], in: context)
        let cues = makeCues(context, index: index), pm = cues.pm
        cues.show(schedule)
        #expect(pm.isBlackScreen)
        cues.showNext()
        #expect(pm.isResolvingSlide)
        #expect(pm.isBlackScreen)
        cues.showNext()
        #expect(!pm.isResolvingSlide)
        #expect(pm.isBlackScreen)
        #expect(!pm.liveContent.isLive)
        // The runner holds it weakly.
        withExtendedLifetime(index) {}
    }

    /// Being the current item was enough, and the corrected text was shown over
    /// a cleared output.
    @Test func correctingATextShowsNothing() async throws {
        let container = try memoryContainer(), context = container.mainContext
        let schedule = try session([("text", "la 6")], in: context), item = try #require(schedule.sortedItems.first)
        let cues = makeCues(context), pm = cues.pm, runner = cues.runner
        cues.show(schedule)
        #expect(pm.liveContent.mainText == "la 6")
        item.content = "la 7"
        runner.textChanged(of: item, context: context)
        for _ in 0..<100 where !pm.isOutOfDate { await Task.yield() }
        #expect(pm.liveContent.mainText == "la 6", "corrected words wait for the operator")
        pm.updateScreen()
        #expect(pm.liveContent.mainText == "la 7")

        pm.clearOutput()
        item.content = "la 8"
        runner.textChanged(of: item, context: context)
        for _ in 0..<100 { await Task.yield() }
        #expect(!pm.liveContent.isLive)
    }

    /// A verse put before the one that is live: → went back to it.
    @Test func theNextSlideIsTheOneAfterTheWordsThatWereSung() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = SongFactory.create(title: "Mare ești Tu", context: context), version = try #require(song.activeVersion)
        let first = try #require(version.sortedSections.first)
        first.lines = [SongLine(text: "întâi")]
        for (order, text) in ["apoi", "la urmă"].enumerated() {
            let section = SongSection(sectionKey: "v\(order + 2)", type: "verse", label: "Verse \(order + 2)", order: order + 1)
            section.lines = [SongLine(text: text)]
            context.insert(section)
            section.version = version
        }
        try context.save()
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        _ = try #require(SessionService.append(.song(song, version: nil), to: schedule, context: context))
        let cues = makeCues(context), pm = cues.pm
        cues.show(schedule)
        cues.showNext()
        #expect(pm.liveContent.mainText == "apoi")

        let new = SongSection(sectionKey: "v4", type: "verse", label: "Verse 4", order: -1)
        new.lines = [SongLine(text: "nou")]
        context.insert(new)
        new.version = version
        try context.save()
        cues.showNext()
        #expect(pm.liveContent.mainText == "la urmă")
        cues.showPreceding()
        #expect(pm.liveContent.mainText == "apoi")
    }

    @Test func aFileThatCouldNotBeReadIsCountedAgain() throws {
        let container = try memoryContainer(), context = container.mainContext
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("nu e PDF".utf8).write(to: file)
        let media = MediaItem(name: "Anunțuri", filePath: file.path, mediaType: MediaKind.document.rawValue)
        context.insert(media)
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        let item = try #require(SessionService.append(.media(media), to: schedule, context: context)), runner = SessionRunner()
        #expect(runner.answering { runner.slideCount(of: item, context: context) } == 1)

        var box = CGRect(x: 0, y: 0, width: 200, height: 150)
        let pdf = try #require(CGContext(file as CFURL, mediaBox: &box, nil))
        for _ in 0..<3 { pdf.beginPDFPage(nil); pdf.endPDFPage() }
        pdf.closePDF()
        #expect(runner.answering { runner.slideCount(of: item, context: context) } == 3)
    }
}

// MARK: - Songs as slides

@MainActor
@Suite("Song slides — parts with nothing to show, and finding a slide again")
struct SongSlidePartTests {
    private func song(_ parts: [(key: String, type: String, lines: [SongLine])], in context: ModelContext) throws -> SongVersion {
        let song = SongFactory.create(title: "Probă", context: context), version = try #require(song.activeVersion)
        for section in version.sections { context.delete(section) }
        for (order, part) in parts.enumerated() {
            let section = SongSection(sectionKey: part.key, type: part.type, label: part.key, order: order)
            section.lines = part.lines
            context.insert(section)
            section.version = version
        }
        try context.save()
        return version
    }

    /// A chart from the internet began with a slide that had nothing on it, and
    /// so did every „Refren” with no words under it.
    @Test func aPartWithoutWordsIsNoSlide() throws {
        let container = try memoryContainer()
        let version = try song([("i", "intro", [SongLine(text: "", chords: [SongChord(sym: "G", pos: 0), SongChord(sym: "D", pos: 1)])]),
                                ("v1", "verse", [SongLine(text: "unu"), SongLine(text: "doi")]),
                                ("c", "chorus", []),
                                ("v2", "verse", [SongLine(text: "trei")])], in: container.mainContext)
        func slides(withChords: Bool) -> [SongSlide] {
            buildSongSlides(version: version, maxLines: 6, bilingual: false, language: nil, withChords: withChords)
        }
        #expect(slides(withChords: false).map(\.sectionKey) == ["v1", "v2"])
        #expect(slides(withChords: false).map(\.index) == [0, 1])
        #expect(slides(withChords: false).map(\.total) == [2, 2])
        // The chords are drawn: the musicians need their intro.
        #expect(slides(withChords: true).map(\.sectionKey) == ["i", "v1", "v2"])
        // Where a slide is in the song does not depend on it.
        #expect(slides(withChords: false).map(\.place.line) == slides(withChords: true).dropFirst().map(\.place.line))
    }

    @Test func aSongWithoutAnyWordsStaysAsItIs() throws {
        let container = try memoryContainer()
        let version = try song([("v1", "verse", []), ("v2", "verse", [SongLine(text: " ")])], in: container.mainContext)
        #expect(buildSongSlides(version: version, maxLines: 6, bilingual: false, language: nil).count == 2)
    }

    @Test func theLookOfTheSongsSaysWhetherChordsAreDrawn() {
        let pm = makeTestManager()
        #expect(!pm.look(in: "song").showsChords)
        pm.setSectionVisible(true, for: .chords, in: "song")
        #expect(pm.look(in: "song").showsChords)
        pm.removeSection(.chords, in: "song")
        #expect(!pm.look(in: "song").showsChords)
        #expect(!pm.look(in: "bible").showsChords)
    }

    /// The number of lines was changed while a slide was on the screen: → had
    /// what was just sung, or left lines out.
    @Test func whatFollowsIsWhatWasNotSungYet() throws {
        let container = try memoryContainer()
        func lines(_ words: String) -> [SongLine] { words.split(separator: " ").map { SongLine(text: String($0)) } }
        let version = try song([("v1", "verse", lines("a b c d e f g h i j k l")), ("c", "chorus", lines("x y"))], in: container.mainContext)
        func cut(_ maxLines: Int) -> [SongSlide] { buildSongSlides(version: version, maxLines: maxLines, bilingual: false, language: nil) }
        let sixes = cut(6), fours = cut(4), whole = cut(0)
        // a to f, then e f g h: the first with a line that is new.
        #expect(fours.following(sixes[0]) == 1)
        #expect(sixes.following(fours[1]) == 1)
        #expect(fours.following(whole[0]) == 3, "all of the verse was sung")
        #expect(whole.following(fours[0]) == 0, "eight of its lines were not")
        #expect(fours.following(sixes[1]) == 3)
        // Fives and back: it stands where most of it was.
        let fives = cut(5), there = try #require(fives.place(of: sixes[1]))
        #expect(there == 1)
        #expect(sixes.place(of: fives[there]) == 1)
        // A line was added to the verse: it was sung.
        version.sortedSections.first?.lines = lines("a b c d e f g h i j k l m")
        #expect(cut(0).following(whole[0]) == 1)
    }

    /// Two lines on a slide, then four: by its number the third slide was past
    /// the end, or another verse.
    @Test func aSlideIsFoundInAnotherCut() throws {
        let container = try memoryContainer()
        func lines(_ words: String) -> [SongLine] { words.split(separator: " ").map { SongLine(text: String($0)) } }
        let version = try song([("v1", "verse", lines("a b c d")), ("c", "chorus", lines("e f")), ("v2", "verse", lines("g h i j"))],
                               in: container.mainContext)
        func cut(_ maxLines: Int) -> [SongSlide] { buildSongSlides(version: version, maxLines: maxLines, bilingual: false, language: nil) }
        let twos = cut(2), fours = cut(4)
        #expect(twos.count == 5)
        #expect(fours.count == 3)
        #expect(fours.place(of: twos[2]) == 1)
        #expect(fours.place(of: twos[4]) == 2)
        #expect(twos.place(of: fours[1]) == 2)
        #expect(twos.place(of: fours[2]) == 3)
        #expect([SongSlide]().place(of: fours[0]) == nil)
        #expect(twos.following(twos[1]) == 2)
        #expect(twos.following(twos[4]) == nil)

        // Every word of it corrected: the one that has its label.
        let old = twos[4]
        let corrected = SongSlide(label: old.label, type: old.type, text: "cu totul alt text", index: 0, total: old.total, place: old.place)
        #expect(twos[twos.place(of: corrected) ?? 0].label == corrected.label)
    }

    /// One part each: "v1: a / b / c".
    private func slides(_ parts: String..., order: [String] = [], maxLines: Int = 6, in container: ModelContainer) throws -> [SongSlide] {
        let version = try song(parts.map { part in
            let halves = part.components(separatedBy: ": ")
            return (key: halves[0], type: halves[0].hasPrefix("c") ? "chorus" : "verse",
                    lines: halves[1].components(separatedBy: " / ").map { SongLine(text: $0) })
        }, in: container.mainContext)
        version.arrangement = order
        return buildSongSlides(version: version, maxLines: maxLines, bilingual: false, language: nil)
    }

    /// Verses begin and end alike. With such a line corrected in the live one,
    /// or the verses in another order, the output went to another verse.
    @Test func aVerseIsNotTakenForOneThatBeginsOrEndsAlike() throws {
        let container = try memoryContainer()
        let live = try slides("v1: Aleluia / unu / Amin", "v2: Aleluia / doi / Amin", "v3: Aleluia / trei / Amin", in: container)[1]
        func key(_ parts: String...) throws -> String? {
            let new = try slides(parts[0], parts[1], parts[2], in: container)
            return new.place(of: live).map { new[$0].sectionKey }
        }
        #expect(try key("v1: Aleluia / unu / Amin", "v2: Aleluia! / doi / Amin", "v3: Aleluia / trei / Amin") == "v2")
        #expect(try key("v1: Aleluia / unu / Amin", "v2: cu totul / altceva", "v3: Aleluia / trei / Amin") == "v2")
        #expect(try key("v2: Aleluia / doi / Amin", "v1: Aleluia / unu / Amin", "v3: Aleluia / trei / Amin") == "v2", "moved")
        // Another file calls its parts something else.
        #expect(try key("a: Aleluia / unu / Amin", "b: altceva", "d: Aleluia / doi / Amin") == "d")
    }

    /// The file has a verse less, and its "v2" is the one that was "v3": the
    /// slide after the live one was left out.
    @Test func afterAnImportASlideIsFoundByItsWords() throws {
        let container = try memoryContainer()
        var live = try slides("v1: unu / Amin", "v2: doi / Amin", "v3: trei / Amin", in: container)[1]
        let new = try slides("v1: doi / Amin", "v2: trei / Amin", in: container)
        #expect(new.place(of: live) == 1, "by its key")
        live.place.forgetPart()
        #expect(new.place(of: live) == 0)
        // A chorus: the one with the same verse after it.
        let whole = ["v1: a / b", "c: r / s", "v2: d / e", "v3: f / g"], order = ["v1", "c", "v2", "c", "v3", "c"]
        var chorus = try slides(whole[0], whole[1], whole[2], whole[3], order: order, in: container)[3]
        chorus.place.forgetPart()
        #expect(try slides("v1: d / e", "c: r / s", "v2: f / g", order: ["v1", "c", "v2", "c"], in: container).place(of: chorus) == 1)
        #expect(try slides("v1: a / b", "c: r / s", "v2: f / g", order: ["v1", "c", "v2", "c"], in: container).place(of: chorus) == 1)
        #expect(try slides("v1: a / b", "c: r / s", "v2: d / e", order: ["v1", "c", "v2", "c"], in: container).place(of: chorus) == 3)
        // Corrected too: the most lines in common.
        let corrected = try slides("v1: zero / Amin", "v2: unu / Amin", "v3: doi! / Amin / Domnul", in: container)
        var three = try slides("v1: unu / Amin", "v2: doi / Amin / Domnul", in: container)[1]
        three.place.forgetPart()
        #expect(corrected.place(of: three) == 2)
    }

    /// The live verse deleted: what follows it, not a verse with a line of it.
    @Test func whereAVerseWasDeletedTheNextOneIs() throws {
        let container = try memoryContainer()
        let old = try slides("v1: a / Amin / b / d", "v2: e / f / g / Amin", "v3: h / i / j / k", maxLines: 2, in: container)
        let new = try slides("v1: a / Amin / b / d", "v3: h / i / j / k", maxLines: 2, in: container)
        #expect(new.place(of: old[2]) == 2)
        #expect(new.place(of: old[3]) == 2)
        // The first one, with a line that another verse has.
        let first = try slides("v1: a / Amin", "c: r / s", "v2: b / Amin", order: ["v1", "c", "v2", "c"], in: container)[0]
        #expect(try slides("c: r / s", "v2: b / Amin", order: ["c", "v2", "c"], in: container).place(of: first) == 0)
        // The chorus, wherever it is sung: the verse after the one before it.
        let verses = ["v1: a / b", "v2: d / e", "v3: f / g", "v4: h / i"], sung = ["v1", "c", "v2", "c", "v3", "c", "v4", "c"]
        let chorus = try slides(verses[0], verses[1], verses[2], verses[3], "c: r / s", order: sung, in: container)[3]
        #expect(try slides(verses[0], verses[1], verses[2], verses[3], in: container).place(of: chorus) == 2)
        // The ending, after the last chorus: what came after the first one is
        // the second verse, which was sung.
        let ending = try slides("v1: a / b", "c: r / s", "v2: d / e", "e: x / y", order: ["v1", "c", "v2", "c", "e"], in: container)[4]
        #expect(try slides("v1: a / b", "c: r / s", "v2: d / e", order: ["v1", "c", "v2", "c"], in: container).place(of: ending) == 3)
        // An earlier play of the chorus taken out in the same edit: what
        // followed the bridge, and not the last chorus.
        let four = ["v1: a1 / a2 / a3 / a4", "c: r1 / r2 / r3 / r4", "v2: b1 / b2 / b3 / b4", "b: x1 / x2 / x3 / x4", "v3: d1 / d2 / d3 / d4"]
        let bridge = try slides(four[0], four[1], four[2], four[3], four[4], order: ["v1", "c", "v2", "c", "b", "v3", "c"], in: container)[4]
        #expect(try slides(four[0], four[1], four[2], four[4], order: ["v1", "v2", "c", "v3", "c"], in: container).place(of: bridge) == 3)
        // And with the part before it gone as well.
        #expect(try slides(four[0], four[2], four[4], order: ["v1", "v2", "v3"], in: container).place(of: bridge) == 2)
    }

    /// An interlude of chords is not shown, and is what stands before the live
    /// part: with that one deleted the output went back to a chorus that has a
    /// line of it.
    @Test func afterAHiddenPartTheNextOneIsFound() throws {
        let container = try memoryContainer(), bars = [SongLine(text: "- | -", chords: [SongChord(sym: "G", pos: 0)])]
        func slides(_ keys: String...) throws -> [SongSlide] {
            let words = ["v1": "a / b", "c": "Aleluia / r", "b": "Aleluia / x", "v2": "d / e"]
            let version = try song(keys.map { key in
                (key: key, type: "verse", lines: words[key].map { $0.components(separatedBy: " / ").map { SongLine(text: $0) } } ?? bars)
            }, in: container.mainContext)
            return buildSongSlides(version: version, maxLines: 6, bilingual: false, language: nil)
        }
        let live = try slides("v1", "c", "i", "b", "v2")[2]
        #expect(live.sectionKey == "b")
        let new = try slides("v1", "c", "i", "v2")
        #expect(new.place(of: live).map { new[$0].sectionKey } == "v2")
    }

    /// Words in the second language alone.
    @Test func aPartWithItsTranslationOnlyIsShown() throws {
        let container = try memoryContainer()
        let version = try song([("v1", "verse", [SongLine(text: "Sfânt", translations: ["en": "Holy"])]), ("b", "bridge", [SongLine(text: "", translations: ["en": "Holy, holy"])])],
                               in: container.mainContext)
        #expect(buildSongSlides(version: version, maxLines: 6, bilingual: true, language: "en").count == 2)
        #expect(buildSongSlides(version: version, maxLines: 6, bilingual: false, language: nil).count == 1)
    }

    /// Another file of the song goes on after its first chorus. That chorus was
    /// the last thing there was, and so is the last one now.
    @Test func aSongThatGotLongerStaysWhereItWas() throws {
        let container = try memoryContainer()
        var last = try slides("v1: a / b", "c: r / s", in: container)[1]
        last.place.forgetPart()
        #expect(try slides("v1: a / b", "c: r / s", "v2: d / e", order: ["v1", "c", "v2", "c"], in: container).place(of: last) == 1)
        // With a line of it corrected: the one with the same verse after it,
        // though the other is as near.
        var first = try slides("v1: a / b", "c: r / s", "v2: d / e", order: ["v1", "c", "v2", "c"], in: container)[1]
        first.place.forgetPart()
        #expect(try slides("v0: m / n", "c: r / S!!", "v1: a / b", "v2: d / e", order: ["c", "v0", "v1", "c", "v2"], in: container).place(of: first) == 3)
    }

    /// Songs from before there were arrangements have their verses only, and the
    /// chorus written out after each under one name.
    @Test func aChorusWrittenOutUnderOneNameIsFoundWhereItIs() throws {
        let container = try memoryContainer(), song = Song(title: "Vechi")
        container.mainContext.insert(song)
        for (order, verse) in [("Verse 1", "a"), ("Chorus", "r"), ("Verse 2", "b"), ("Chorus", "r"), ("Verse 3", "d"), ("Chorus", "r")].enumerated() {
            SongVerse(label: verse.0, verseType: verse.0.hasPrefix("C") ? "chorus" : "verse", text: verse.1, order: order).song = song
        }
        let slides = buildSongSlides(song: song, version: nil, maxLines: 6, bilingual: false, language: nil)
        #expect(slides.count == 6)
        #expect(slides.map { slides.place(of: $0) } == Array(0..<6))
    }

    /// Where the chords are not drawn, a line of chords alone was an empty line.
    @Test func aLineOfChordsAloneIsNoLineWithoutThem() throws {
        let container = try memoryContainer(), chord = [SongChord(sym: "G", pos: 0)]
        let version = try song([("v1", "verse", [SongLine(text: "unu", chords: chord), SongLine(text: "", chords: chord), SongLine(text: "doi"), SongLine(text: "")])],
                               in: container.mainContext)
        func text(_ withChords: Bool) -> [String] {
            buildSongSlides(version: version, maxLines: 6, bilingual: false, language: nil, withChords: withChords).map(\.text)
        }
        #expect(text(false) == ["unu\ndoi\n"])
        #expect(text(true) == ["unu\n\ndoi\n"])
        // Nor is one with bars and dashes between them.
        let bars = try song([("i", "intro", [SongLine(text: "| - | -", chords: chord)]), ("v1", "verse", [SongLine(text: "unu"), SongLine(text: " - ", chords: chord)])],
                            in: container.mainContext)
        #expect(buildSongSlides(version: bars, maxLines: 6, bilingual: false, language: nil).map(\.text) == ["unu"])
        #expect(buildSongSlides(version: bars, maxLines: 6, bilingual: false, language: nil, withChords: true).count == 2)
    }

    /// Both slides of a verse hold the line that is corrected in the first.
    @Test func aSlideIsNotTakenForAnotherOfItsVerse() throws {
        let container = try memoryContainer()
        let old = try slides("v1: Aleluia / unu / Aleluia / doi", maxLines: 2, in: container)
        #expect(try slides("v1: Aleluia! / unu / Aleluia / doi", maxLines: 2, in: container).place(of: old[0]) == 0)
        #expect(try slides("v1: Aleluia / unu / Aleluia! / doi", maxLines: 2, in: container).place(of: old[1]) == 1)
        // Two lines put before it: its own are on the next one.
        let plain = try slides("v1: a / b / d / e", maxLines: 2, in: container)
        #expect(try slides("v1: zero / nimic / a / b / d / e", maxLines: 2, in: container).place(of: plain[1]) == 2)
    }

    /// The second chorus, with a line more in the verse before it: the first
    /// one was as near, and → projected the second verse again.
    @Test func aChorusThatComesBackIsFoundWhereItWas() throws {
        let container = try memoryContainer()
        let sung = ["v1", "c", "v2", "c"]
        let live = try slides("v1: a / b / d / e", "c: r / s / t / u", "v2: f / g / h / i", order: sung, in: container)[3]
        #expect(try slides("v1: a / b / b2 / d / e", "c: r / s / t / u", "v2: f / g / h / i", order: sung, in: container).place(of: live) == 3)
        // Sung once more, after the first verse.
        let first = try slides("v1: a / b", "v2: d / e", "c: r / s", "v3: f / g", order: ["v1", "v2", "c", "v3", "c"], in: container)[2]
        #expect(try slides("v1: a / b", "v2: d / e", "c: r / s", "v3: f / g", order: ["v1", "c", "v2", "c", "v3", "c"], in: container)
            .place(of: first) == 3)
        // The second verse deleted: the second chorus is live, not the last.
        let parts = ["v1: a / b / d / e", "c: r / s", "v2: f / g / h / i", "v3: j / k / l / m"]
        let chorus = try slides(parts[0], parts[1], parts[2], parts[3], order: ["v1", "c", "v2", "c", "v3", "c"], in: container)[3]
        #expect(try slides(parts[0], parts[1], parts[3], order: ["v1", "c", "c", "v3", "c"], in: container).place(of: chorus) == 2)
        // Written out three times, and the first copy deleted.
        let second = try slides("v1: a", "c1: r", "v2: b", "c2: r", "v3: d", "c3: r", in: container)[3]
        #expect(try slides("v1: a", "v2: b", "c2: r", "v3: d", "c3: r", in: container).place(of: second) == 2)
    }
}

// MARK: - → and ← through a chapter

@MainActor
@Suite("Bible — the verses after and before those on the output")
struct BibleStepTests {
    private func gospel(in context: ModelContext) throws -> (module: BibleModule, book: BibleBook, chapter: BibleChapter) {
        let module = BibleModule(name: "Probă", abbreviation: "PRB" + UUID().uuidString.prefix(4), language: "ro", sourceFormat: "test")
        let book = BibleBook(name: "Ioan", bookNumber: 43, testament: "NT", abbreviation: "In"), chapter = BibleChapter(chapterNumber: 3)
        context.insert(module)
        context.insert(book)
        book.module = module
        context.insert(chapter)
        chapter.book = book
        for number in 1...10 {
            let verse = BibleVerse(verseNumber: number, text: "textul \(number)")
            context.insert(verse)
            verse.chapter = chapter
        }
        try context.save()
        return (module, book, chapter)
    }

    /// 1, 2 and 5 are shown: → went through 3, 4 and 5.
    @Test func afterASelectionWithAGapComesWhatFollowsIt() throws {
        let container = try memoryContainer(), context = container.mainContext
        let (module, book, chapter) = try gospel(in: context), cues = makeCues(context), pm = cues.pm
        cues.block = 3
        let chosen = chapter.verses.filter { [1, 2, 5].contains($0.verseNumber) }
        let passage = try #require(BiblePassage(module: module, book: book, chapter: chapter, verses: chosen))
        cues.show(try #require(pm.reading(of: passage, block: 3)))
        #expect(pm.liveContent.mainText.contains("textul 5"))
        #expect(!pm.liveContent.mainText.contains("textul 3"))
        cues.showNext()
        #expect(pm.bibleLiveAnchor?.verseStart == 6)
        #expect(pm.bibleLiveAnchor?.verseEnd == 8)
        cues.showNext()
        #expect(pm.bibleLiveAnchor?.verseStart == 9)
        #expect(pm.bibleLiveAnchor?.verseEnd == 10)
        #expect(cues.next == nil, "nothing after the last chapter")
        cues.showNext()
        #expect(pm.bibleLiveAnchor?.verseStart == 9)
    }

    @Test func backFromTheThirdVerseAreTheFirstOnes() throws {
        let container = try memoryContainer(), context = container.mainContext
        let (module, book, chapter) = try gospel(in: context), cues = makeCues(context), pm = cues.pm
        cues.block = 4
        let chosen = chapter.verses.filter { (3...6).contains($0.verseNumber) }
        let passage = try #require(BiblePassage(module: module, book: book, chapter: chapter, verses: chosen))
        cues.show(try #require(pm.reading(of: passage, block: 4)))
        #expect(cues.next == nil, "3 to 6 was asked for, and 7 does not follow")
        cues.showPreceding()
        #expect(pm.bibleLiveAnchor?.verseStart == 1)
        #expect(pm.bibleLiveAnchor?.verseEnd == 2)
        #expect(!cues.canGoBack)
    }
}

// MARK: - The palette's verses belong to the shown translation

@MainActor
@Suite("Palette snapshot — verses only from the translation shown")
struct PaletteSnapshotModuleTests {
    @Test func anotherModulesVersesAreNotServed() {
        let index = SearchIndex()
        let snapshot = index.snapshot(verseModule: UUID())
        #expect(snapshot.verses.isEmpty)
        #expect(snapshot.books.isEmpty)
        #expect(index.publishedVerseModuleID == nil)
    }
}

// MARK: - Reference parser: which book a reference names

@Suite("Reference parser — the chapter decides between books")
struct ReferenceParserBookChoiceTests {
    private func book(_ number: Int, _ name: String, chapters: Int,
                      counts: [Int: Int] = [:]) -> BookIndexEntry {
        BookIndexEntry(moduleID: UUID(), bookNumber: number, name: name, folded: searchFold(name),
                       abbreviationFolded: "", chapterCount: chapters, verseCounts: counts)
    }

    /// Names as an OSIS or USFM import has them: no abbreviations at all.
    private var english: [BookIndexEntry] {
        [book(7, "Judges", chapters: 21), book(11, "1 Kings", chapters: 22),
         book(27, "Daniel", chapters: 2, counts: [6: 28, 8: 27]),
         book(40, "Matthew", chapters: 28, counts: [5: 48, 7: 29]),
         book(41, "Mark", chapters: 16), book(42, "Luke", chapters: 24),
         book(43, "John", chapters: 21), book(50, "Philippians", chapters: 4),
         book(54, "1 Timothy", chapters: 6), book(55, "2 Timothy", chapters: 4),
         book(57, "Philemon", chapters: 1), book(62, "1 John", chapters: 5),
         book(65, "Jude", chapters: 1)]
    }

    private func parse(_ query: String) -> BibleReferenceMatch? {
        BibleReferenceParser.parse(query, books: english)
    }

    @Test func booksThatShareAPrefix() {
        #expect(parse("Phil 4:13")?.bookNumber == 50, "Philemon has one chapter; this was nil")
        #expect(parse("Phil 1:6")?.bookNumber == 50, "this opened Philemon 1:6")
        #expect(parse("Phlm 1:6")?.bookNumber == 57)
        #expect(parse("Jud 6:1")?.bookNumber == 7)
    }

    @Test func aChapterPastTheEndDoesNotOpenAnotherBook() {
        let books = [book(43, "Ioan", chapters: 21), book(63, "2 Ioan", chapters: 1, counts: [1: 13]),
                     book(64, "3 Ioan", chapters: 1, counts: [1: 15]), book(65, "Iuda", chapters: 1, counts: [1: 25])]
        #expect(BibleReferenceParser.parse("Ioan 22", books: books) == nil, "this opened 2 Ioan 1")
        let jude = BibleReferenceParser.parse("Iuda 3", books: books)
        #expect(jude?.bookNumber == 65)
        #expect(jude?.chapter == 1)
        #expect(jude?.verses?.first == 3)
        #expect(BibleReferenceParser.parse("2 Ioan 5", books: books)?.bookNumber == 63)
    }

    @Test func ordinalsAsRomanNumeralsOrWords() {
        #expect(parse("II Timothy 3:16")?.bookNumber == 55, "this opened 1 Timothy")
        #expect(parse("I John 4:8")?.bookNumber == 62, "this opened the Gospel of John")
        #expect(parse("first john 1:9")?.bookNumber == 62)
        #expect(parse("1 Jn 1:9")?.bookNumber == 62)
    }

    @Test func separatorsAndRanges() {
        let comma = parse("John 3,16")
        #expect(comma?.chapter == 3)
        #expect(comma?.verses?.first == 16)
        #expect(parse("John 3.16")?.verses?.first == 16)
        let dash = parse("John 3:16–18")
        #expect(dash?.verses?.first == 16)
        #expect(dash?.verses?.last == 18)
        let cross = parse("Matthew 5:1-7:29")
        #expect(cross?.chapter == 5)
        #expect(cross?.verses?.first == 1)
        #expect(cross?.verses?.last == 48, "a range into the next chapter reads to the end of this one")
    }

    /// How the app itself writes a selection with a gap. The comma made a
    /// chapter of 18, and everything from 16 to the end was projected.
    @Test(arguments: [
        ("John 3:16-18,20", "16-18,20"), ("John 3,16-18.20", "16-18,20"), ("John 3:16,18", "16,18"), ("John 3:20;16-17", "16-17,20"),
        ("John 3 16-17,20-22", "16-17,20-22"), ("John 3:16-18, 19", "16-19"), ("John 3,16-3,18", "16-18"), ("John 3:16-3:18", "16-18"),
        ("John 3:16-1", "16"), ("John 3:16,99999999999999999999", "16"),
    ])
    func listsOfVerses(query: String, verses: String) {
        let found = parse(query)
        #expect(found?.chapter == 3)
        #expect(found?.verses?.text == verses)
    }

    @Test func aRangeOfChaptersOpensTheFirst() {
        #expect(parse("John 3-4")?.chapter == 3)
        #expect(parse("John 3-4")?.verses == nil)
        #expect(parse("Jude 3-5")?.verses?.text == "3-5")
    }

    @Test func oneChapterBooksAndPartialModules() {
        let jude = parse("Jude 3")
        #expect(jude?.bookNumber == 65)
        #expect(jude?.chapter == 1)
        #expect(jude?.verses?.first == 3)
        let daniel = parse("Daniel 8:1")
        #expect(daniel?.chapter == 8, "chapter 8 exists although the module holds only two chapters")
        #expect(parse("Daniel 7:1") == nil)
    }

    @Test func standardAbbreviations() {
        #expect(parse("Jn 3:16")?.bookNumber == 43)
        #expect(parse("Mk 1:1")?.bookNumber == 41)
        #expect(parse("Lk 2:1")?.bookNumber == 42)
        #expect(parse("1 Kgs 18:21")?.bookNumber == 11)
    }
}

// MARK: - Re-importing an edited session

@MainActor
@Suite("Session import — an edited session and the duplicate policy")
struct SessionReimportTests {
    @Test func theSameServiceAtAnotherHourIsAnotherContent() throws {
        let (container, schedule, _) = try setUp()
        let archive = try SessionArchiveService.export(schedule)
        let same = try SessionArchiveService.importSession(archive, context: container.mainContext, policy: .replace)
        #expect(same.outcome == .skipped)
        let there = schedule.date
        schedule.date = there.addingTimeInterval(7200)
        try container.mainContext.save()
        let moved = try SessionArchiveService.importSession(archive, context: container.mainContext, policy: .replace)
        #expect(moved.outcome == .replaced)
        #expect(abs(schedule.date.timeIntervalSince(there)) < 1)
    }

    /// A library holding session S with text "A", and an archive of S with "B".
    private func setUp() throws -> (ModelContainer, ServiceSchedule, Data) {
        let container = try memoryContainer()
        let ctx = container.mainContext
        let schedule = SessionService.createSession(name: "Duminică", context: ctx)
        let item = try #require(SessionService.append(.text(title: "Anunț", content: "B"), to: schedule, context: ctx))
        let archive = try SessionArchiveService.export(schedule)
        item.content = "A"
        try ctx.save()
        return (container, schedule, archive)
    }

    @Test func replaceRewritesTheItems() throws {
        let (container, schedule, archive) = try setUp()
        let ctx = container.mainContext
        let result = try SessionArchiveService.importSession(archive, context: ctx, policy: .replace)
        #expect(result.outcome == .replaced, "an edited session counted as one already imported")
        #expect(result.schedule.id == schedule.id)
        #expect(schedule.sortedItems.map(\.content) == ["B"])
        #expect(try ctx.fetch(FetchDescriptor<ServiceSchedule>()).count == 1)
    }

    @Test func skipKeepsTheLocalSession() throws {
        let (container, schedule, archive) = try setUp()
        let result = try SessionArchiveService.importSession(archive, context: container.mainContext, policy: .skip)
        #expect(result.outcome == .skipped)
        #expect(schedule.sortedItems.map(\.content) == ["A"])
    }

    @Test func keepBothAddsACopyWithItsOwnIdentity() throws {
        let (container, schedule, archive) = try setUp()
        let ctx = container.mainContext
        let result = try SessionArchiveService.importSession(archive, context: ctx, policy: .keepBoth)
        #expect(result.outcome == .imported)
        #expect(try ctx.fetch(FetchDescriptor<ServiceSchedule>()).count == 2)
        #expect(result.schedule.portableID != schedule.portableID)
    }
}

// MARK: - Auto-fit measures what is drawn

@MainActor
@Suite("Auto-fit — weight, letter spacing, the box's own switch")
struct AutoFitMeasurementTests {
    private let text = String(repeating: "Mare ești Tu, Doamne, cântă inima mea ", count: 12)
    private let box = CGSize(width: 900, height: 320)

    @Test func aBoxSetToFitShrinksWithTheGlobalSwitchOff() {
        let size = VerseFitter().size(text: text, boxSize: box, maxSize: 96, padding: 10, fontName: "", lineSpacing: 1)
        #expect(size < 96, "the global switch made a box set to fit truncate instead")
    }

    @Test func boldAndLetterSpacedTextIsMeasuredAsDrawn() {
        let fitter = VerseFitter()
        func size(_ font: String = "", weight: Font.Weight = .regular, tracking: CGFloat = 0) -> CGFloat {
            fitter.size(text: text, boxSize: box, maxSize: 96, padding: 10, fontName: font, lineSpacing: 1, weight: weight, tracking: tracking)
        }
        #expect(size(weight: .heavy) < size(), "bold text was measured at regular weight and overflowed")
        #expect(size("Georgia", weight: .bold) < size("Georgia"), "of another typeface the regular face was measured")
        #expect(size(tracking: 6) < size(), "letter spacing was not measured")
    }

    /// Apple's typefaces are wider in small sizes: a small picture of a slide
    /// broke its lines where the screen did not.
    @Test func aSmallPictureIsAsWideAsTheScreenForItsSize() {
        for name in ["", "New York", "Georgia"] {
            for weight in [NSFont.Weight.regular, .bold] {
                func width(_ size: CGFloat) -> CGFloat {
                    (text as NSString).size(withAttributes: [.font: SlideFont.make(name, size: size, cut: 72, weight: weight)]).width / size
                }
                #expect(abs(width(7.2) / width(72) - 1) < 0.002, "\(name)")
            }
        }
        let own = NSFont.systemFont(ofSize: 72, weight: .bold), slide = SlideFont.make("", size: 72, cut: 72, weight: .bold)
        #expect((text as NSString).size(withAttributes: [.font: own]).width == (text as NSString).size(withAttributes: [.font: slide]).width, "the screen shows what it did")
    }

    @Test func aDeletedChordBoxNoLongerHidesTheLyrics() {
        let pm = makeTestManager()
        var line = SongLine(text: "Mare ești Tu")
        line.chords = [SongChord(sym: "G", pos: 0)]
        let slide = PresentationManager.SlideValues(mainText: "Mare ești Tu", songLines: [line])
        pm.setSectionVisible(true, for: .chords, in: "song")
        #expect(pm.look(in: "song").chordsReplaceVerse(slide))
        pm.removeSection(.chords, in: "song")
        #expect(!pm.look(in: "song").chordsReplaceVerse(slide), "deleting the chord box hid the lyrics of every song with chords")
    }
}
