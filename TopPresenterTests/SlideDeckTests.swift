//
//  SlideDeckTests.swift
//  TopPresenterTests
//
//  Presentations made of slides of this app: out of a PowerPoint file, into the
//  library and out of it, in a service, and with their look changed.
//

import AppKit
import SwiftData
import Testing
@testable import TopPresenter

private func picture(_ width: Int = 40, _ height: Int = 30, _ colour: NSColor = .orange) throws -> Data {
    let dots = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: dots)
    colour.setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    NSGraphicsContext.restoreGraphicsState()
    return try #require(dots.representation(using: .png, properties: [:]))
}

@Suite("PowerPoint files — made into slides")
struct DeckSlidesTests {
    private func box(_ lines: [String], _ frame: CGRect, role: DeckShape.Role = .other, id: Int = 2, size: Double = 24, fill: DeckFill = .none) -> DeckShape {
        var shape = DeckShape()
        (shape.id, shape.role, shape.frame, shape.fill) = (id, role, frame, fill)
        var letters = DeckLetters()
        letters.size = size
        shape.text = DeckText(paragraphs: lines.map { DeckParagraph(runs: [DeckRun(text: $0, style: letters)]) })
        return shape
    }

    private func draft(_ shapes: [DeckShape], background: DeckFill = .color(.black), size: CGSize = .init(width: 720, height: 540)) -> (slide: DeckSlideDraft, files: [String]) {
        var files: [String] = []
        let slide = DeckSlides.draft(of: DeckSlide(background: background, shapes: shapes), in: size) { files.append("\(files.count).\($1)\($0.isEmpty ? "?" : "")"); return files[files.count - 1] }
        return (slide, files)
    }

    private func texts(_ slide: DeckSlideDraft) -> [String] {
        slide.parts.map { part in
            switch part {
            case .title(let words): "T " + words.text
            case .words(let words): "W " + words.text
            case .text(let words): "t " + words.text
            case .picture: "P"
            }
        }
    }

    /// A slide of 4:3 stands in the middle of a wall of 16:9.
    @Test func placesAreThoseOfTheWall() throws {
        let made = draft([box(["Titlu"], CGRect(x: 0, y: 0, width: 720, height: 100), role: .title), box(["Un rând", "alt rând"], CGRect(x: 180, y: 270, width: 360, height: 135), role: .words, id: 3)])
        #expect(texts(made.slide) == ["T Titlu", "W Un rând\nalt rând"])
        #expect(made.files.isEmpty, "a colour needs no picture")
        #expect(made.slide.color == "000000")
        guard case .words(let words)? = made.slide.parts.last else { Issue.record("no words"); return }
        // 720 of 960 points: 120 at each side.
        #expect(words.frame.minX > 0.29 && words.frame.minX < 0.33, "\(words.frame)")
        #expect(words.frame.minY > 0.49 && words.frame.minY < 0.52 && words.frame.maxY < 0.77, "\(words.frame)")
        #expect(abs(words.size - 48) < 0.5, "of 1080 lines, not of 540: \(words.size)")
    }

    /// The whole verse is often in the place of the title.
    @Test func aLongTitleIsTheText() {
        #expect(texts(draft([box(["Un rând", "al doilea", "al treilea"], CGRect(x: 0, y: 0, width: 720, height: 540), role: .title)]).slide) == ["W Un rând\nal doilea\nal treilea"])
        #expect(texts(draft([box(["Doar un titlu"], CGRect(x: 0, y: 0, width: 720, height: 100), role: .title)]).slide) == ["T Doar un titlu"])
    }

    /// The template's title behind the box that people see.
    @Test func whatIsCoveredIsNoText() {
        let made = draft([box(["581. Titlul șablonului"], CGRect(x: 40, y: 40, width: 600, height: 60), role: .title), box(["Versul care se vede"], CGRect(x: 0, y: 0, width: 720, height: 540), id: 3, fill: .color(.white))])
        #expect(texts(made.slide) == ["W Versul care se vede"])
        #expect(made.slide.paintedTitle.isEmpty)
        #expect(made.files.count == 1, "the white box is painted")
    }

    /// What has no equal here is painted, and is still called what it says.
    @Test func turnedLettersArePainted() {
        var title = box(["Ceresc"], CGRect(x: 100, y: 100, width: 500, height: 100), role: .title)
        title.rotation = 20
        let made = draft([title])
        #expect(made.slide.parts.isEmpty)
        #expect(made.slide.paintedTitle == "Ceresc")
        #expect(made.files.count == 1)
    }

    @Test func aPictureIsABoxUnlessItIsTheBackground() throws {
        var one = DeckShape(), wall = DeckShape()
        (one.id, one.frame, one.picture) = (5, CGRect(x: 100, y: 100, width: 200, height: 150), DeckPicture(data: try picture()))
        (wall.id, wall.frame, wall.picture) = (6, CGRect(x: 0, y: 0, width: 720, height: 540), DeckPicture(data: try picture()))
        let small = draft([one])
        #expect(texts(small.slide) == ["P"])
        #expect(small.files == ["0.png"] && small.slide.background == nil)
        let large = draft([wall])
        #expect(large.slide.parts.isEmpty && large.slide.background != nil)
        // A drawing over it would be behind it otherwise.
        var line = DeckShape()
        (line.id, line.frame, line.line) = (7, CGRect(x: 150, y: 120, width: 50, height: 50), DeckLine())
        let under = draft([one, line])
        #expect(under.slide.parts.isEmpty && under.slide.background != nil)
    }

    @Test func aGradientStaysOne() {
        let made = draft([], background: .gradient([.init(color: .white, at: 0), .init(color: .black, at: 1)], angle: 90))
        #expect(made.slide.color == "FFFFFF" && made.slide.endColor == "000000" && made.files.isEmpty)
        #expect(draft([], background: .gradient([.init(color: .white, at: 0), .init(color: .black, at: 1)], angle: 0)).files.count == 1)
    }
}

@MainActor
@Suite("Presentations made of slides", .serialized)
struct SlideDeckTests {
    private func context() throws -> ModelContext { ModelContext(try memoryContainer()) }

    /// Two slides, the first with a picture; `words` are on the second.
    func file(named name: String = "Anunțuri", words: String = "Bine ați venit", slides count: Int = 2) throws -> URL {
        let names = #"xmlns:a="a" xmlns:p="p" xmlns:r="r""#
        func box(_ id: Int, _ kind: String, _ text: String, _ y: Int) -> String {
            """
            <p:sp><p:nvSpPr><p:cNvPr id="\(id)" name="b"/><p:nvPr><p:ph type="\(kind)"/></p:nvPr></p:nvSpPr><p:spPr><a:xfrm><a:off x="1270000" y="\(y * 12_700)"/><a:ext cx="7620000" cy="1270000"/></a:xfrm></p:spPr>\
            <p:txBody><a:bodyPr/><a:p><a:r><a:rPr sz="3200"/><a:t>\(text)</a:t></a:r></a:p></p:txBody></p:sp>
            """
        }
        func relations(_ all: [(String, String, String)]) -> Data {
            Data("<Relationships>\(all.map { "<Relationship Id=\"\($0.0)\" Type=\"http://x/\($0.1)\" Target=\"\($0.2)\"/>" }.joined())</Relationships>".utf8)
        }
        let image = """
        <p:pic><p:nvPicPr><p:cNvPr id="9" name="p"/><p:nvPr/></p:nvPicPr><p:blipFill><a:blip r:embed="i"/><a:stretch><a:fillRect/></a:stretch></p:blipFill><p:spPr><a:xfrm><a:off x="1270000" y="3810000"/><a:ext cx="2540000" cy="1905000"/></a:xfrm>\
        <a:prstGeom prst="rect"/></p:spPr></p:pic>
        """
        var entries: [(name: String, data: Data, deflate: Bool)] = [
            ("ppt/presentation.xml", Data("<p:presentation \(names)><p:sldIdLst>\((1...count).map { "<p:sldId id=\"\($0)\" r:id=\"r\($0)\"/>" }.joined())</p:sldIdLst><p:sldSz cx=\"12192000\" cy=\"6858000\"/></p:presentation>".utf8), true),
            ("ppt/_rels/presentation.xml.rels", relations((1...count).map { ("r\($0)", "slide", "slides/slide\($0).xml") }), true),
            ("ppt/slides/_rels/slide1.xml.rels", relations([("i", "image", "../media/image1.png")]), true),
            ("ppt/media/image1.png", try picture(), false),
        ]
        for place in 1...count {
            let shapes = box(2, "title", "Titlul \(place)", 40) + box(3, "body", place == 2 ? words : "Textul \(place)", 200) + (place == 1 ? image : "")
            entries.append(("ppt/slides/slide\(place).xml", Data("<p:sld \(names)><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"102030\"/></a:solidFill></p:bgPr></p:bg><p:spTree>\(shapes)</p:spTree></p:cSld></p:sld>".utf8), true))
        }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name + ".pptx")
        try PPTXImporterTests().makeZip(entries: entries).write(to: url)
        return url
    }

    private func files(of deck: UUID) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: SlideMedia.folder(of: deck).path)) ?? []).sorted() }

    @Test func aFileBecomesSlidesThatLookLikeIt() async throws {
        let context = try context(), made = try await SlideDecks.importPowerPoint(try file(), context: context)
        #expect(made.outcome == .imported && made.name == "Anunțuri")
        #expect(made.slides.map(\.title) == ["Titlul 1", "Titlul 2"])
        #expect(made.slides.map(\.content) == ["Textul 1", "Bine ați venit"])
        #expect(made.slides.map(\.order) == [0, 1])
        let design = try #require(made.slides[0].extras.design)
        #expect(design.layout.background.colorHex == "102030" && design.layout.background.showColor)
        let box = try #require(design.layout.mediaBoxes.first { !$0.isLive })
        #expect(files(of: made.deck) == [box.fileName] && box.resolvedURL() != nil)
        #expect(abs(box.frame.x - 100.0 / 960) < 0.01 && abs(box.frame.width - 200.0 / 960) < 0.01)
        made.slides[0].wearsDesign = false
        #expect(made.slides[0].extras.design == nil)
    }

    /// A box of ours has one edge: the points under a point stood in one row with it.
    @Test func thePointsUnderAPointStandFurtherIn() {
        func point(_ words: String, _ margin: Double) -> DeckParagraph {
            var paragraph = DeckParagraph(), letters = DeckLetters()
            letters.size = 20
            (paragraph.margin, paragraph.indent, paragraph.bullet) = (margin, -20, .sign("•"))
            paragraph.runs = [DeckRun(text: words, style: letters)]
            return paragraph
        }
        var text = DeckText()
        text.paragraphs = [point("Unu", 20), point("Doi", 60), point("Trei", 20)]
        var shape = DeckShape()
        (shape.frame, shape.text) = (CGRect(x: 100, y: 100, width: 600, height: 300), text)
        let draft = DeckSlides.draft(of: DeckSlide(shapes: [shape]), in: CGSize(width: 960, height: 540)) { _, _ in "a" }
        let words = draft.parts.compactMap { if case .words(let words) = $0 { words.text } else { nil } }
        #expect(words == ["• Unu\n\u{2003}\u{2003}• Doi\n• Trei"])
        #expect("\n  • Unu\n• Doi".firstLine == "Unu" && " \n".firstLine.isEmpty && "- Cine e?".firstLine == "- Cine e?")
    }

    @Test func theSameFileComesInOnceAndAnotherOneTakesItsPlaceWhenAsked() async throws {
        let context = try context(), first = try await SlideDecks.importPowerPoint(try file(slides: 3), context: context)
        #expect(try await SlideDecks.importPowerPoint(try file(slides: 3), context: context).outcome == .skipped)
        #expect(try context.fetchCount(FetchDescriptor<PresentationSlide>()) == 3)

        let ids = first.slides.map(\.id), new = try await SlideDecks.importPowerPoint(try file(words: "Alt text"), context: context, policy: .replace)
        #expect(new.outcome == .replaced && new.deck == first.deck)
        #expect(new.slides.map(\.id) == Array(ids.prefix(2)), "services and the screen know them by these")
        #expect(SlideDecks.slides(of: first.deck, in: context).map(\.content) == ["Textul 1", "Alt text"])
        SlideDecks.removeUnusedMedia(in: context)
        #expect(files(of: first.deck).count == 1)

        let beside = try await SlideDecks.importPowerPoint(try file(words: "Al treilea"), context: context, policy: .keepBoth)
        #expect(beside.outcome == .imported && beside.deck != first.deck)
        #expect(SlideDecks.all(in: try context.fetch(FetchDescriptor<PresentationSlide>())).map(\.slides.count) == [2, 2])
        SlideDecks.delete(.init(id: beside.deck, name: beside.name, slides: beside.slides))
        #expect(files(of: beside.deck).count == 1, "it may still be on the screen")
        SlideDecks.removeUnusedMedia(in: context)
        #expect(files(of: beside.deck).isEmpty && files(of: first.deck).count == 1)
    }

    @Test func aFileWithoutSlidesLeavesNothing() async throws {
        let context = try context(), url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pptx")
        try Data("nimic".utf8).write(to: url)
        await #expect(throws: (any Error).self) { try await SlideDecks.importPowerPoint(url, context: context) }
        #expect(try context.fetchCount(FetchDescriptor<PresentationSlide>()) == 0)
    }

    @Test func aPresentationTravelsWithItsPictures() async throws {
        let source = try context(), made = try await SlideDecks.importPowerPoint(try file(), context: source)
        made.slides[1].notes = "Spune bun venit"
        made.slides[1].wearsDesign = false
        try source.save()
        let deck = SlideDecks.Deck(id: made.deck, name: made.name, slides: made.slides), data = try SlideDeckArchiveService.export(made.slides, as: deck)
        let before = made.slides.map(PresentationSlideSnapshot.init), pictures = files(of: made.deck)
        // Another Mac does not have them.
        SlideMedia.remove(made.deck)

        let target = try context(), result = try SlideDeckArchiveService.importDeck(data, context: target)
        #expect(result.deck?.outcome == .imported && result.deck?.deck == made.deck)
        #expect(SlideDecks.slides(of: made.deck, in: target).map(PresentationSlideSnapshot.init) == before)
        #expect(files(of: made.deck) == pictures && !pictures.isEmpty)
        #expect(try SlideDeckArchiveService.importDeck(data, context: target).deck?.outcome == .skipped)
        #expect(try target.fetchCount(FetchDescriptor<PresentationSlide>()) == 2)
    }

    /// A slide put in at the front: the others are still themselves.
    @Test func aSlideStaysItselfWhereverItStandsInTheNewFile() throws {
        func page(_ title: String, _ words: String) -> SlideDeckArchive.Slide {
            var page = SlideDeckArchive.Slide()
            (page.title, page.content) = (title, words)
            return page
        }
        let context = try context()
        var deck = SlideDeckArchive.Deck()
        (deck.id, deck.name) = (UUID().uuidString, "Program")
        let first = try SlideDecks.importDeck(deck, slides: [page("Cântarea", "Unu"), page("Cântarea", "Doi"), page("", "Fără titlu")], pictures: [:], context: context), ids = first.slides.map(\.id)
        let second = try SlideDecks.importDeck(deck, slides: [page("Bine ați venit", "!"), page("Cântarea", "Unu"), page("Cântarea", "Doi, altfel"), page("", "Fără titlu")], pictures: [:], context: context, policy: .replace)
        #expect(second.outcome == .replaced)
        #expect(Array(second.slides.map(\.id).dropFirst()) == ids && !ids.contains(second.slides[0].id))
        let third = try SlideDecks.importDeck(deck, slides: [page("Cântarea", "Doi, altfel")], pictures: [:], context: context, policy: .replace)
        #expect(third.slides.map(\.id) == [ids[1]])
        #expect(try context.fetchCount(FetchDescriptor<PresentationSlide>()) == 1)
    }

    /// Services name a slide by its id.
    @Test func aSlideKeepsItsIdInAnotherLibraryUnlessItIsTaken() throws {
        let source = try context(), slide = SlideDecks.add(to: nil, after: [], in: source)
        slide.content = "Anunț"
        let data = try SlideDeckArchiveService.export([slide]), target = try context()
        #expect(try SlideDeckArchiveService.importDeck(data, context: target).imported.map(\.id) == [slide.id])
        let again = try SlideDeckArchiveService.importDeck(data, context: target, policy: .keepBoth).imported
        #expect(again.count == 1 && again[0].id != slide.id)
        #expect(try target.fetchCount(FetchDescriptor<PresentationSlide>()) == 2)
        let guest = try SlideDeckArchiveService.importDeck(data, context: try context(), policy: .keepBoth, isNew: true).imported
        #expect(guest[0].id != slide.id, "a file that is only open is not taken for the library's")
    }

    /// A box counts the space between its lines in tenths of its letters.
    @Test func theSpaceBetweenLinesIsThatOfTheFile() {
        var draft = DeckSlideDraft(), words = DeckSlideDraft.Words()
        (words.text, words.size, words.lineSpacing) = ("Unu\nDoi", 80, 20)
        draft.parts = [.words(words)]
        var texts = (title: "", words: "")
        let style = SlideDecks.layout(of: draft, &texts).styles[TextBoxSection.verseContent.rawValue]
        #expect(style?.lineSpacing == 2.5)
    }

    @Test func numbersThatAreNoSizesAreLimited() throws {
        var layout = PresentationManager.LayoutProfile.defaultProfile(for: "text")
        layout.frames[TextBoxSection.verseContent.rawValue] = .init(x: 0, y: 0, width: 1e300, height: 1)
        var style = PresentationManager.BoxTextStyle()
        (style.isCustomized, style.fontSize, style.lineSpacing, style.padding) = (true, 1e300, 1e300, -1)
        layout.styles[TextBoxSection.verseContent.rawValue] = style
        var slide = SlideDeckArchive.Slide()
        slide.design = String(decoding: try #require(SlideDesign.data(of: layout)), as: UTF8.self)
        let read = try #require(slide.readDesign.flatMap { SlideDesign($0, deck: nil) }).layout, key = TextBoxSection.verseContent.rawValue
        #expect(read.frames[key]?.width == 5)
        #expect(read.styles[key]?.fontSize == 2000 && read.styles[key]?.padding == -1)
        let usual = PresentationManager.LayoutProfile.defaultProfile(for: "text")
        #expect(usual.limited() == usual)
    }

    @Test func twoFilesOfOneNameAreTwoPresentations() async throws {
        let context = try context(), run = ImportRun()
        let first = try await SlideDecks.importPowerPoint(try file(named: "Program"), context: context, run: run, policy: .replace)
        let second = try await SlideDecks.importPowerPoint(try file(named: "Program", words: "Alt an"), context: context, run: run, policy: .replace)
        #expect(first.outcome == .imported && second.outcome == .imported && first.deck != second.deck)
        #expect(try await SlideDecks.importPowerPoint(try file(named: "Program", words: "Al treilea"), context: context, policy: .replace).outcome == .replaced)
    }

    @Test func aFileIsUnderItsNameOnlyWhenItIsWhole() async throws {
        let deck = UUID(), file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
        defer { SlideMedia.remove(deck); try? FileManager.default.removeItem(at: file) }
        try Data((0 ..< 200_000).map { UInt8(truncatingIfNeeded: $0) }).write(to: file)
        async let one = SlideMedia.bring(file, into: deck), other = SlideMedia.bring(file, into: deck)
        let names = try await [one, other]
        #expect(names[0] == names[1])
        #expect(files(of: deck) == [names[0]], "no part of a copy is left")
        #expect(FileManager.default.contentsEqual(atPath: SlideMedia.folder(of: deck).appending(path: names[0]).path, andPath: file.path))
    }

    /// A file can come from anybody.
    @Test func onlyPicturesUnderTheirOwnNamesAreTaken() throws {
        let deck = UUID(), good = try picture()
        defer { SlideMedia.remove(deck) }
        try SlideMedia.store(["../../afara.png": good, "ceva.png": good, "script.sh": Data("rm".utf8)], in: deck)
        #expect(files(of: deck).isEmpty)
        let name = String(ContentFingerprint.digest(of: good).prefix(24)) + ".png"
        try SlideMedia.store([name: good], in: deck)
        #expect(files(of: deck) == [name])
        let drawing = Data("<svg/>".utf8), logo = String(ContentFingerprint.digest(of: drawing).prefix(24)) + ".svg"
        try SlideMedia.store([logo: drawing], in: deck)
        #expect(files(of: deck) == [name, logo].sorted())
        #expect(SlideMedia.file("../" + deck.uuidString + "/" + name, in: deck) == nil)
    }

    @Test func slidesAreNumberedWithoutGaps() async throws {
        let context = try context(), made = try await SlideDecks.importPowerPoint(try file(slides: 3), context: context)
        SlideDecks.duplicate(made.slides[1], among: made.slides)
        var all = SlideDecks.slides(of: made.deck, in: context)
        #expect(all.map(\.title) == ["Titlul 1", "Titlul 2", "Titlul 2", "Titlul 3"] && all.map(\.order) == [0, 1, 2, 3])
        // The list finds a presentation by the slide at 0.
        SlideDecks.delete(all[0], among: all)
        all = SlideDecks.slides(of: made.deck, in: context)
        #expect(all.map(\.title) == ["Titlul 2", "Titlul 2", "Titlul 3"] && all.map(\.order) == [0, 1, 2])
        SlideDecks.removeUnusedMedia(in: context)
        #expect(files(of: made.deck).isEmpty, "the picture was only on the first")
        #expect(SlideDecks.add(to: .init(id: made.deck, name: made.name, slides: all), after: all, in: context).order == 3)
    }

    // MARK: In a service

    @Test func aServiceShowsAllItsSlides() async throws {
        let context = try context(), made = try await SlideDecks.importPowerPoint(try file(slides: 3), context: context), cues = makeCues(context)
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        let item = try #require(SessionService.append(.slides(.init(id: made.deck, name: made.name, slides: made.slides)), to: schedule, context: context))
        try context.save()
        #expect(cues.runner.slideCount(of: item, context: context) == 3)
        #expect(cues.show(schedule))
        #expect(cues.pm.liveContent.slide.mainText == "Textul 1" && cues.pm.liveContent.slide.design != nil)
        cues.showNext()
        cues.showNext()
        #expect(cues.pm.liveContent.slide.mainText == "Textul 3")
        for slide in made.slides { context.delete(slide) }
        try context.save()
        #expect(SessionService.resolve(item, context: context).isMissing)
    }

    @Test func afterADeletedSlideComesTheOneThatWasBehindIt() async throws {
        let context = try context(), made = try await SlideDecks.importPowerPoint(try file(slides: 4), context: context), cues = makeCues(context)
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        _ = SessionService.append(.slides(.init(id: made.deck, name: made.name, slides: made.slides)), to: schedule, context: context)
        try context.save()
        #expect(cues.show(schedule))
        cues.showNext()
        SlideDecks.delete(made.slides[1], among: made.slides)
        cues.showNext()
        #expect(cues.pm.liveContent.slide.mainText == "Textul 3")
        // The first one goes while a slide from elsewhere is on the screen.
        let other = PresentationSlide(title: "", content: "Altceva")
        context.insert(other)
        try context.save()
        #expect(cues.show(.slide(other.id)))
        SlideDecks.delete(made.slides[0], among: SlideDecks.slides(of: made.deck, in: context))
        cues.showNext()
        #expect(cues.pm.liveContent.slide.mainText == "Textul 4")
    }

    /// The words are the item's own; the look is that of the slide.
    @Test func oneSlideInAServiceKeepsItsLook() async throws {
        let context = try context(), made = try await SlideDecks.importPowerPoint(try file(), context: context), cues = makeCues(context), slide = made.slides[1]
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        _ = SessionService.append(.text(title: slide.title, content: slide.content, subtitle: slide.subtitle, slide: slide.id), to: schedule, context: context)
        try context.save()
        #expect(cues.show(schedule))
        #expect(cues.pm.liveContent.slide.mainText == "Bine ați venit")
        #expect(cues.pm.liveContent.slide.design == slide.extras.design)
    }

    // MARK: Its look

    @Test func whatIsMovedInTheEditorIsMovedOnTheSlide() async throws {
        let context = try context(), made = try await SlideDecks.importPowerPoint(try file(), context: context), slide = made.slides[0], app = makeTestManager()
        let session = SlideLookSession(slide, look: app.currentLook, screen: TestDisplays.display("sala"))
        #expect(await session.write() == false, "nothing was changed yet")
        session.pm.setBoxFrame(.init(x: 0.5, y: 0.5, width: 0.4, height: 0.4), for: .verseContent)
        #expect(await session.write())
        #expect(slide.extras.design?.layout.frames[TextBoxSection.verseContent.rawValue]?.x == 0.5)
        #expect(app.currentLook == makeTestManager().currentLook, "the look of the app is another one")

        // A picture from elsewhere is copied: the file may be moved later.
        let other = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try picture(20, 20, .blue).write(to: other)
        #expect(session.pm.addMediaBox(url: other) != nil)
        #expect(await session.write())
        try FileManager.default.removeItem(at: other)
        #expect(files(of: made.deck).count == 2)
        let boxes = try #require(slide.extras.design).layout.mediaBoxes.filter { !$0.isLive }
        #expect(boxes.count == 2 && boxes.allSatisfy { $0.resolvedURL() != nil })

        // A text that was changed on the page of the slide.
        slide.changeDesign { $0.visibility[TextBoxSection.reference.rawValue] = false }
        session.slideChanged()
        #expect(session.pm.isSectionVisible(.reference) == false)
        #expect(await session.write() == false)
    }

    @Test func aSlideWithoutALookBeginsWithTheOneOfTheApp() async throws {
        let context = try context(), slide = SlideDecks.add(to: nil, after: [], in: context), app = makeTestManager()
        let session = SlideLookSession(slide, look: app.currentLook, screen: TestDisplays.display("sala"))
        #expect(await session.write() == false)
        #expect(slide.designData == nil, "opened and closed, it still follows the look of the app")
        session.pm.setText { $0.fontSize = 33 }
        #expect(await session.write())
        #expect(slide.extras.design?.layout.text?.fontSize == 33)
        session.pm.undoLayout()
        #expect(await session.write())
        #expect(slide.designData == nil, "with the change taken back it follows the look of the app again")
    }

    /// Its background is a file of the app, which a slide with a look copies.
    @Test func aBackgroundPictureOfTheAppIsNoChange() async throws {
        let context = try context(), slide = SlideDecks.add(to: nil, after: [], in: context), app = makeTestManager()
        let wall = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try picture().write(to: wall)
        var look = app.currentLook
        look.background.useImage = true
        (look.background.imageName, look.background.imageBookmark) = (wall.lastPathComponent, PresentationManager.makeBookmark(for: wall))
        let session = SlideLookSession(slide, look: look, screen: TestDisplays.display("sala"))
        await session.end()
        #expect(slide.designData == nil)
    }

    /// Words typed on the page of the slide are not a step of the editor.
    @Test func aStepBackLeavesWhatWasTypedElsewhere() async throws {
        let context = try context(), made = try await SlideDecks.importPowerPoint(try file(), context: context), slide = made.slides[0]
        let session = SlideLookSession(slide, look: makeTestManager().currentLook, screen: TestDisplays.display("sala"))
        session.pm.setBoxFrame(.init(x: 0.5, y: 0.5, width: 0.4, height: 0.4), for: .verseContent)
        #expect(await session.write())
        slide.changeDesign { $0.background.colorHex = "445566" }
        session.slideChanged()
        #expect(!session.pm.canUndoLayout)
        session.pm.undoLayout()
        #expect(await session.write() == false)
        #expect(slide.extras.design?.layout.background.colorHex == "445566")
    }
}
