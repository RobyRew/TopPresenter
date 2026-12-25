//
//  DeckTests.swift
//  TopPresenterTests
//
//  Presentations of PowerPoint as they are read, drawn and stepped through.
//

import AppKit
import SwiftData
import Testing
@testable import TopPresenter

/// The colour at a place, 0 to 1 from the top left.
private func colour(_ image: NSImage?, _ x: Double, _ y: Double) throws -> (red: Double, green: Double, blue: Double) {
    let bitmap = NSBitmapImageRep(cgImage: try #require(image?.cgImage(forProposedRect: nil, context: nil, hints: nil)))
    let dot = try #require(bitmap.colorAt(x: Int(x * Double(bitmap.pixelsWide - 1)), y: Int(y * Double(bitmap.pixelsHigh - 1)))?.usingColorSpace(.sRGB))
    return (dot.redComponent, dot.greenComponent, dot.blueComponent)
}

@MainActor
@Suite("PowerPoint files — read, drawn, and stepped through")
struct DeckTests {
    private static let names = #"xmlns:a="a" xmlns:p="p" xmlns:r="r""#

    private static func box(_ id: Int, _ x: Int, _ y: Int, _ width: Int, _ height: Int, fill: String? = nil, paragraphs: [String] = [], font: String = "Arial") -> String {
        let words = paragraphs.map { "<a:p><a:r><a:rPr sz=\"2400\"><a:latin typeface=\"\(font)\"/></a:rPr><a:t>\($0)</a:t></a:r></a:p>" }.joined()
        return """
        <p:sp><p:nvSpPr><p:cNvPr id="\(id)" name="b\(id)"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="\(x * 12_700)" y="\(y * 12_700)"/><a:ext cx="\(width * 12_700)" cy="\(height * 12_700)"/></a:xfrm>\
        <a:prstGeom prst="rect"/>\(fill.map { "<a:solidFill><a:srgbClr val=\"\($0)\"/></a:solidFill>" } ?? "")</p:spPr>\(words.isEmpty ? "" : "<p:txBody><a:bodyPr/>\(words)</p:txBody>")</p:sp>
        """
    }

    private static func slide(_ shapes: String, background: String = "FF0000", show: Bool = true, clicks: [Int] = []) -> String {
        let timing = clicks.map { """
        <p:par><p:cTn presetClass="entr" nodeType="clickEffect"><p:childTnLst><p:set><p:cBhvr><p:tgtEl><p:spTgt spid="\($0)"/></p:tgtEl></p:cBhvr></p:set></p:childTnLst></p:cTn></p:par>
        """ }.joined()
        return """
        <p:sld \(names)\(show ? "" : " show=\"0\"")><p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="\(background)"/></a:solidFill></p:bgPr></p:bg><p:spTree>\(shapes)</p:spTree></p:cSld>\
        \(clicks.isEmpty ? "" : "<p:timing><p:tnLst><p:par><p:cTn><p:childTnLst><p:seq><p:cTn nodeType=\"mainSeq\"><p:childTnLst>\(timing)</p:childTnLst></p:cTn></p:seq></p:childTnLst></p:cTn></p:par></p:tnLst></p:timing>")</p:sld>
        """
    }

    /// 400 by 300 points; the second slide is left out of the show, the third
    /// has two lines that come with a click each.
    private func file(_ body: (URL) throws -> Void) throws {
        func relations(_ all: [(String, String, String)]) -> Data {
            Data("<Relationships>\(all.map { "<Relationship Id=\"\($0.0)\" Type=\"http://x/\($0.1)\" Target=\"\($0.2)\"/>" }.joined())</Relationships>".utf8)
        }
        let slides = [Self.slide(Self.box(2, 20, 20, 300, 100, paragraphs: ["Bună dimineața"], font: "Font Care Nu Există")),
                      Self.slide("", show: false),
                      Self.slide(Self.box(2, 0, 0, 200, 300, fill: "00FF00") + Self.box(3, 200, 0, 200, 300, fill: "0000FF"), background: "FFFFFF", clicks: [2, 3])]
        let notes = "<p:notes \(Self.names)><p:cSld><p:spTree><p:sp><p:nvSpPr><p:nvPr><p:ph type=\"body\"/></p:nvPr></p:nvSpPr><p:txBody><a:p><a:r><a:t>Spune bun venit</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:notes>"
        var entries: [(name: String, data: Data, deflate: Bool)] = [
            ("ppt/presentation.xml", Data("<p:presentation \(Self.names)><p:sldIdLst>\((1...3).map { "<p:sldId id=\"\($0)\" r:id=\"r\($0)\"/>" }.joined())</p:sldIdLst><p:sldSz cx=\"5080000\" cy=\"3810000\"/></p:presentation>".utf8), true),
            ("ppt/_rels/presentation.xml.rels", relations((1...3).map { ("r\($0)", "slide", "slides/slide\($0).xml") }), true),
            ("ppt/slides/_rels/slide3.xml.rels", relations([("n", "notesSlide", "../notesSlides/notesSlide1.xml"), ("c", "chart", "../charts/chart1.xml")]), true),
            ("ppt/notesSlides/notesSlide1.xml", Data(notes.utf8), true),
        ]
        for (index, slide) in slides.enumerated() { entries.append(("ppt/slides/slide\(index + 1).xml", Data(slide.utf8), true)) }
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pptx")
        try PPTXImporterTests().makeZip(entries: entries).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try body(url)
    }

    @Test func aClickIsAPageOfItsOwn() throws {
        try file { url in
            let contents = DocumentPages.contents(of: url)
            #expect(contents.isPresentation)
            #expect(contents.sheets.map(\.pages) == [0..<1, 1..<4])
            #expect(contents.pageCount == 4)
            #expect(contents.position(of: 3) == Cue.position(1, of: 2), "the slide that is left out of the show is not counted")
            #expect(contents.title(of: 0) != contents.title(of: 1))
            #expect(contents.title(of: 1) != contents.title(of: 2), "the operator sees which click it is")
            #expect(contents.sheets[1].notes == "Spune bun venit")
            #expect(contents.missingFonts == ["Font Care Nu Există"])
            #expect(contents.leftOut == [.charts])
        }
    }

    @Test func whatAClickBringsIsNotThereBefore() throws {
        try file { url in
            #expect(try colour(DocumentPages.render(url: url, page: 0, maxPixels: 400), 0.95, 0.95).red > 0.9)
            let before = try colour(DocumentPages.render(url: url, page: 1, maxPixels: 400), 0.25, 0.5)
            #expect(before.red > 0.9 && before.green > 0.9 && before.blue > 0.9)
            let one = DocumentPages.render(url: url, page: 2, maxPixels: 400)
            #expect(try colour(one, 0.25, 0.5).red < 0.1)
            #expect(try colour(one, 0.75, 0.5).red > 0.9, "the second line came with the first click")
            #expect(try colour(DocumentPages.render(url: url, page: 3, maxPixels: 400), 0.75, 0.5).red < 0.1)
            #expect(DocumentPages.render(url: url, page: 4) == nil)
        }
    }

    @Test func aPresentationIsShownAndTurned() throws {
        try file { url in
            let pm = makeTestManager(makeTestDefaults())
            #expect(pm.showDocument(url: url, page: 0))
            #expect(pm.liveContent.slideNumberText == "1 / 2")
            pm.turnDocumentPage(by: 1)
            #expect(pm.liveDocument?.count == 4)
            #expect(pm.liveContent.slide.text(source: "notes") == "Spune bun venit")
            pm.turnDocumentPage(by: 2)
            #expect(pm.liveContent.slideNumberText == "2 / 2", "a click is not a slide more")
            pm.turnDocumentPage(by: 1)
            #expect(pm.liveDocument?.page == 3)
        }
    }

    /// Imported from the presentations a .pptx is one; among the songs it is a
    /// song, and it can be made of slides.
    @Test func whatAPowerPointFileIsDependsOnWhereItIsAdded() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try file { try FileManager.default.copyItem(at: $0, to: folder.appending(path: "Anunțuri.pptx")) }
        for (kinds, expected) in [(Set([ImportKind.media]), ImportKind.media), ([.slides], .slides), ([.song], .song), ([], .song)] {
            let plan = ImportPlanModel()
            plan.preselectedKinds = kinds
            await plan.load([folder])
            #expect(plan.rows.map(\.kind) == [expected])
            #expect(plan.selectedCount == 1)
            #expect(plan.hasPowerPoint)
            for (use, kind) in [(ImportPlanModel.PowerPointUse.itself, ImportKind.media), (.slides, .slides), (.song, .song)] {
                plan.powerPointUse = use
                #expect(plan.rows.first?.kind == kind)
                #expect(plan.shares.map(\.kind) == [kind])
            }
        }
    }

    @Test func aFileThatIsNoPresentationIsSaidToBeUnreadable() throws {
        for ending in ["pptx", "ppt"] {
            let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ending)")
            try Data("nu e o prezentare".utf8).write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            #expect(DocumentPages.contents(of: url) == DocumentPages.Contents())
            #expect(DocumentPages.thumbnail(url: url) == nil)
        }
    }
}
