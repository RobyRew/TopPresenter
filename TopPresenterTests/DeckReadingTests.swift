//
//  DeckReadingTests.swift
//  TopPresenterTests
//
//  What decks of songs hardly have: tables, pasted screenshots, pictures in the
//  colours of the theme, signs of other fonts, all shapes.
//

import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import TopPresenter

@MainActor
@Suite("PowerPoint files — tables, screenshots, recoloured pictures")
struct DeckReadingTests {
    private static let names = #"xmlns:a="a" xmlns:p="p" xmlns:r="r""#

    /// One slide of 720 by 540 points.
    private func deck(_ shapes: String, defaults: String = "", tables: String = "", width: String = "9144000", more: String = "") throws -> Deck {
        func relations(_ all: [(String, String, String)]) -> Data {
            Data("<Relationships>\(all.map { "<Relationship Id=\"\($0.0)\" Type=\"http://x/\($0.1)\" Target=\"\($0.2)\"/>" }.joined())</Relationships>".utf8)
        }
        let colours = [("dk1", "000000"), ("lt1", "FFFFFF"), ("dk2", "202020"), ("lt2", "E0E0E0"), ("accent1", "204080")].map { "<a:\($0.0)><a:srgbClr val=\"\($0.1)\"/></a:\($0.0)>" }.joined()
        let entries: [(name: String, data: Data, deflate: Bool)] = [
            ("ppt/presentation.xml", Data("<p:presentation \(Self.names)><p:sldIdLst><p:sldId id=\"1\" r:id=\"r1\"/></p:sldIdLst><p:sldSz cx=\"\(width)\" cy=\"6858000\"/><p:defaultTextStyle>\(defaults)</p:defaultTextStyle></p:presentation>".utf8), true),
            ("ppt/_rels/presentation.xml.rels", relations([("r1", "slide", "slides/slide1.xml"), ("t", "tableStyles", "tableStyles.xml")]), true),
            ("ppt/tableStyles.xml", Data("<a:tblStyleLst \(Self.names)>\(tables)</a:tblStyleLst>".utf8), true),
            ("ppt/slides/_rels/slide1.xml.rels", relations([("l", "slideLayout", "../slideLayouts/slideLayout1.xml")]), true),
            ("ppt/slideLayouts/slideLayout1.xml", Data("<p:sldLayout \(Self.names)/>".utf8), true),
            ("ppt/slideLayouts/_rels/slideLayout1.xml.rels", relations([("m", "slideMaster", "../slideMasters/slideMaster1.xml")]), true),
            ("ppt/slideMasters/slideMaster1.xml", Data("<p:sldMaster \(Self.names)/>".utf8), true),
            ("ppt/slideMasters/_rels/slideMaster1.xml.rels", relations([("t", "theme", "../theme/theme1.xml")]), true),
            ("ppt/theme/theme1.xml", Data("<a:theme \(Self.names)><a:themeElements><a:clrScheme>\(colours)</a:clrScheme></a:themeElements></a:theme>".utf8), true),
            ("ppt/slides/slide1.xml", Data("<p:sld \(Self.names)><p:cSld><p:spTree>\(shapes)</p:spTree></p:cSld>\(more)</p:sld>".utf8), true),
        ]
        return try OpenXMLDeck.read(try PPTXImporterTests().makeZip(entries: entries))
    }

    /// Red, green, blue and alpha of each dot, from the top.
    private func dots(_ image: CGImage) throws -> [[UInt8]] {
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let bytes = try #require(context.data?.bindMemory(to: UInt8.self, capacity: image.width * image.height * 4))
        return (0 ..< image.width * image.height).map { place in (0 ..< 4).map { bytes[place * 4 + $0] } }
    }

    private func bytes(_ values: [Int]) -> Data {
        var out = Data()
        for value in values { withUnsafeBytes(of: UInt32(truncatingIfNeeded: value).littleEndian) { out.append(contentsOf: $0) } }
        return out
    }

    // MARK: Damaged files

    /// 97 of 270 files whose numbers had been replaced by such as these ended the
    /// program: a number that no whole number holds, or none at all.
    @Test(arguments: ["9223372036854775807", "-9223372036854775808", "1e308", "nan", "inf", "-inf", "-1", "0", "", "x"])
    func aNumberThatIsNoneEndsNothing(_ odd: String) throws {
        let shape = """
        <p:sp><p:nvSpPr><p:cNvPr id="2" name="b"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm rot="\(odd)"><a:off x="\(odd)" y="0"/><a:ext cx="2540000" cy="\(odd)"/></a:xfrm><a:custGeom><a:pathLst><a:path w="\(odd)" h="100"><a:moveTo><a:pt x="0" y="0"/></a:moveTo>\
        <a:arcTo wR="\(odd)" hR="50" stAng="0" swAng="\(odd)"/><a:close/></a:path></a:pathLst></a:custGeom><a:ln w="\(odd)"><a:solidFill><a:srgbClr val="FF0000"><a:lumMod val="\(odd)"/></a:srgbClr></a:solidFill></a:ln></p:spPr>\
        <p:txBody><a:bodyPr lIns="\(odd)"><a:normAutofit fontScale="\(odd)"/></a:bodyPr><a:p><a:pPr lvl="\(odd)" marL="\(odd)"><a:lnSpc><a:spcPct val="\(odd)"/></a:lnSpc><a:buAutoNum type="alphaLcPeriod" startAt="\(odd)"/></a:pPr>\
        <a:r><a:rPr sz="\(odd)" baseline="\(odd)" spc="\(odd)"/><a:t>Aleluia</a:t></a:r></a:p></p:txBody></p:sp>
        """
        let clicks = """
        <p:timing><p:cTn nodeType="mainSeq"><p:cTn presetClass="entr" nodeType="clickEffect"><p:spTgt spid="\(odd)"><p:txEl><p:pRg st="\(odd)" end="\(odd)"/></p:txEl></p:spTgt></p:cTn></p:cTn></p:timing>
        """
        let deck = try deck(shape + table([["A"]], height: 0, facts: "", id: "").replacingOccurrences(of: "<a:tc>", with: "<a:tc gridSpan=\"\(odd)\" rowSpan=\"\(odd)\">"), width: odd, more: clicks)
        #expect(deck.slides.count == 1)
        #expect(deck.size.width >= 24 && deck.size.width <= 8_064)
        _ = DeckPainter.image(of: deck.slides[0], size: deck.size, pixels: 320)
        #expect(deck.slides[0].shapes.contains { $0.text?.lines.joined().contains("Aleluia") == true })
    }

    // MARK: Words

    /// A line of no length was drawn with all that came after it.
    @Test func anEmptyLineIsEmpty() throws {
        var shape = DeckShape(), text = DeckText()
        var style = DeckLetters()
        style.size = 40
        text.paragraphs = [DeckParagraph(runs: [DeckRun(text: "\u{2028}", style: style), DeckRun(text: "MMMM", style: style)])]
        (shape.frame, shape.text) = (CGRect(x: 0, y: 0, width: 400, height: 200), text)
        let image = try #require(DeckPainter.image(of: DeckSlide(shapes: [shape]), size: CGSize(width: 400, height: 200), pixels: 400)), dots = try dots(image)
        func isWritten(_ rows: Range<Int>) -> Bool { rows.contains { row in (0 ..< 400).contains { dots[row * 400 + $0][0] < 100 } } }
        #expect(!isWritten(0 ..< 46), "the empty line")
        #expect(isWritten(50 ..< 100), "the line behind it")
    }

    @Test func theStyleOfAShapeCountsMoreThanWhatIsUsual() throws {
        let usual = "<a:lvl1pPr><a:defRPr sz=\"1800\"><a:solidFill><a:schemeClr val=\"tx1\"/></a:solidFill></a:defRPr></a:lvl1pPr>"
        let shape = """
        <p:sp><p:nvSpPr><p:cNvPr id="2" name="b"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="2540000" cy="1270000"/></a:xfrm></p:spPr>\
        <p:style><a:fontRef idx="minor"><a:schemeClr val="lt1"/></a:fontRef></p:style><p:txBody><a:bodyPr/><a:p><a:r><a:rPr/><a:t>Alb</a:t></a:r></a:p></p:txBody></p:sp>
        """
        let letters = try #require(deck(shape, defaults: usual).slides[0].shapes.first?.text?.paragraphs.first?.runs.first?.style)
        #expect(letters.color == .white)
        #expect(letters.size == 18)
    }

    /// An arrow somebody typed as "-->" stands as U+F0E0, a sign of Wingdings.
    @Test func signsOfAnotherFontKeepIt() throws {
        let shape = """
        <p:sp><p:nvSpPr><p:cNvPr id="2" name="b"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="2540000" cy="1270000"/></a:xfrm></p:spPr><p:txBody><a:bodyPr/>\
        <a:p><a:r><a:rPr><a:latin typeface="Arial"/><a:sym typeface="Wingdings"/></a:rPr><a:t>Fapta \u{F0E0} urmare</a:t></a:r></a:p>\
        <a:p><a:r><a:rPr><a:latin typeface="Symbol"/></a:rPr><a:t>a</a:t></a:r></a:p><a:p><a:r><a:rPr><a:latin typeface="Wingdings"/></a:rPr><a:t>Aleluia</a:t></a:r></a:p></p:txBody></p:sp>
        """
        let text = try #require(deck(shape).slides[0].shapes.first?.text), runs = text.paragraphs[0].runs
        #expect(runs.map(\.text) == ["Fapta ", "\u{F0E0}", " urmare"])
        #expect(runs.map(\.style.font) == ["Arial", "Wingdings", "Arial"])
        // Words that somebody set in the wrong font are still words.
        #expect(text.lines == ["Fapta → urmare", "α", "Aleluia"])
        #expect(DeckFonts.drawn("à", in: "Wingdings") == "\u{F0E0}")
        #expect(DeckFonts.drawn("\u{F0B7}", in: "Symbol") == "•")
        #expect(DeckFonts.drawn("à", in: "Arial") == "à")
        #expect(DeckFonts.sign("§", in: "Wingdings") == "▪")
        // The small dot is written as the letter Windows has at its place.
        #expect(DeckFonts.drawn("Ÿ", in: "Wingdings") == "\u{F09F}")
        #expect(DeckFonts.sign("Ÿ", in: "Wingdings") == "•")
        #expect(DeckFonts.drawn("Ÿ", in: "Arial") == "Ÿ")
        #expect(DeckFonts.sign("\u{F0E3}", in: "Symbol") == "©")
    }

    // MARK: Tables

    private func table(_ rows: [[String]], height: Int, facts: String, id: String) -> String {
        let cells = rows.map { row in
            "<a:tr h=\"\(height)\">" + row.map { "<a:tc><a:txBody><a:bodyPr/><a:p><a:r><a:rPr sz=\"2000\"/><a:t>\($0)</a:t></a:r></a:p></a:txBody><a:tcPr/></a:tc>" }.joined() + "</a:tr>"
        }.joined()
        return """
        <p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="7" name="t"/></p:nvGraphicFramePr><p:xfrm><a:off x="1270000" y="1270000"/><a:ext cx="5080000" cy="1270000"/></p:xfrm><a:graphic><a:graphicData>\
        <a:tbl><a:tblPr \(facts)><a:tableStyleId>\(id)</a:tableStyleId></a:tblPr><a:tblGrid><a:gridCol w="2540000"/><a:gridCol w="2540000"/></a:tblGrid>\(cells)</a:tbl></a:graphicData></a:graphic></p:graphicFrame>
        """
    }

    /// The rows of a file can have no height: they lay on top of each other.
    @Test func aRowIsAsHighAsWhatIsWrittenInIt() throws {
        let cells = try deck(table([["A", "B"], ["C", "D"], ["E", "F"]], height: 0, facts: "", id: "{1}")).slides[0].shapes.filter { $0.text != nil }
        #expect(cells.count == 6)
        #expect(cells.allSatisfy { $0.frame.height > 24 && $0.frame.height < 40 })
        #expect(abs(cells[2].frame.minY - cells[0].frame.maxY) < 0.01)
        #expect(abs(cells[4].frame.minY - cells[2].frame.maxY) < 0.01)
        // One that has room enough stays as it is.
        #expect(try deck(table([["A", "B"]], height: 1_270_000, facts: "", id: "{1}")).slides[0].shapes.first?.frame.height == 100)
    }

    @Test func aTableWearsTheStyleOfItsFile() throws {
        let style = """
        <a:tblStyle styleId="{1}"><a:wholeTbl><a:tcTxStyle><a:schemeClr val="dk1"/></a:tcTxStyle><a:tcStyle><a:tcBdr><a:insideH><a:ln w="12700"><a:solidFill><a:srgbClr val="00FF00"/></a:solidFill></a:ln></a:insideH></a:tcBdr>\
        <a:fill><a:noFill/></a:fill></a:tcStyle></a:wholeTbl><a:band1H><a:tcStyle><a:fill><a:solidFill><a:srgbClr val="FFFF00"/></a:solidFill></a:fill></a:tcStyle></a:band1H>\
        <a:firstRow><a:tcTxStyle b="on"><a:schemeClr val="lt1"/></a:tcTxStyle><a:tcStyle><a:fill><a:solidFill><a:schemeClr val="accent1"/></a:solidFill></a:fill></a:tcStyle></a:firstRow></a:tblStyle>
        """
        let shapes = try deck(table([["Cap", "Cap"], ["A", "B"], ["C", "D"]], height: 381_000, facts: "firstRow=\"1\" bandRow=\"1\"", id: "{1}"), tables: style).slides[0].shapes, cells = shapes.filter { $0.text != nil }
        let head = try #require(cells.first?.text?.paragraphs.first?.runs.first?.style), body = try #require(cells.last?.text?.paragraphs.first?.runs.first?.style)
        #expect(head.isBold && head.color == .white)
        #expect(!body.isBold && body.color == .black)
        #expect(cells.first?.fill == DeckColor(hex: "204080").map(DeckFill.color))
        #expect(cells[2].fill == DeckColor(hex: "FFFF00").map(DeckFill.color))
        #expect(cells[4].fill == DeckFill.none)
        // Only between the rows, and nothing around the table.
        let lines = shapes.filter { $0.text == nil }
        #expect(!lines.isEmpty && lines.allSatisfy { $0.frame.height == 0 && $0.line?.color == DeckColor(hex: "00FF00") && $0.frame.minY > 105 && $0.frame.minY < 185 })
    }

    /// Tints of a theme are mixed as light is: by the numbers the rows were too
    /// dark, and the edges of shapes nearly black.
    @Test func tintsAreThoseOfPowerPoint() throws {
        func colour(_ change: String) throws -> DeckColor {
            let shape = "<p:sp><p:nvSpPr><p:cNvPr id=\"2\" name=\"b\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"2540000\" cy=\"1270000\"/></a:xfrm><a:solidFill><a:srgbClr val=\"4472C4\">\(change)</a:srgbClr></a:solidFill></p:spPr></p:sp>"
            guard case .color(let colour) = try #require(deck(shape).slides[0].shapes.first).fill else { throw CocoaError(.featureUnsupported) }
            return colour
        }
        func isNear(_ colour: DeckColor, _ hex: String) -> Bool { DeckColor(hex: hex).map { abs($0.red - colour.red) < 0.005 && abs($0.green - colour.green) < 0.005 && abs($0.blue - colour.blue) < 0.005 } == true }
        #expect(isNear(try colour("<a:tint val=\"20000\"/>"), "E9EBF5"))
        #expect(isNear(try colour("<a:tint val=\"40000\"/>"), "CFD5EA"))
        #expect(isNear(try colour("<a:shade val=\"50000\"/>"), "2F528F"))
        // Between these two it is meant by the numbers.
        #expect(isNear(try colour("<a:gamma/><a:shade val=\"50000\"/><a:invGamma/>"), "223962"))
        // Ten thousand times the difference, five times: the number of a dot was
        // larger than a whole number holds.
        let odd = try colour(String(repeating: "<a:tint val=\"1000000000\"/><a:lumOff val=\"900000\"/>", count: 5))
        #expect((0 ... 1).contains(odd.red) && (0 ... 1).contains(odd.green) && (0 ... 1).contains(odd.blue))
    }

    @Test func aCellCanBeTurnedAndATableRunFromTheRight() throws {
        let words = "Un cuvânt destul de lung pentru o coloană"
        let plain = table([[words, "B"]], height: 381_000, facts: "", id: "{1}"), turned = plain.replacingOccurrences(of: "\(words)</a:t></a:r></a:p></a:txBody><a:tcPr/>", with: "\(words)</a:t></a:r></a:p></a:txBody><a:tcPr vert=\"vert270\" marL=\"127000\"/>")
        let first = try #require(deck(turned).slides[0].shapes.first)
        #expect(first.text?.turn == .counterclockwise)
        #expect(first.text?.insets.top == 10, "the left side of the cell is above the turned words")
        #expect(first.frame.height == 30, "turned words do not make their row higher")
        #expect(try #require(deck(plain).slides[0].shapes.first).frame.height > 60)
        let fromRight = try deck(table([["A", "B"]], height: 381_000, facts: "rtl=\"1\"", id: "{1}")).slides[0].shapes.filter { $0.text != nil }
        #expect(fromRight.map(\.frame.minX) == [300, 100])
    }

    @Test func whatWasHiddenIsNotDrawn() throws {
        let box = "<p:sp><p:nvSpPr><p:cNvPr id=\"3\" name=\"b\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"2540000\" cy=\"1270000\"/></a:xfrm></p:spPr></p:sp>"
        let group = "<p:grpSp><p:nvGrpSpPr><p:cNvPr id=\"9\" name=\"g\"/></p:nvGrpSpPr><p:grpSpPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"100\" cy=\"100\"/></a:xfrm></p:grpSpPr>\(box)</p:grpSp>", own = table([["A", "B"]], height: 381_000, facts: "", id: "{1}")
        #expect(try deck(group + own).slides[0].shapes.count == 3)
        #expect(try deck((group + own).replacingOccurrences(of: "name=\"g\"", with: "name=\"g\" hidden=\"1\"").replacingOccurrences(of: "name=\"t\"", with: "name=\"t\" hidden=\"1\"")).slides[0].shapes.isEmpty)
    }

    /// Their ids go up to four billion, and above one billion all were the same.
    @Test func shapesWithLargeIdsAreTold() throws {
        func box(_ id: String) -> String { "<p:sp><p:nvSpPr><p:cNvPr id=\"\(id)\" name=\"b\"/><p:nvPr/></p:nvSpPr><p:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"2540000\" cy=\"1270000\"/></a:xfrm></p:spPr></p:sp>" }
        let clicks = "<p:timing><p:cTn nodeType=\"mainSeq\"><p:cTn presetClass=\"entr\" nodeType=\"clickEffect\"><p:spTgt spid=\"3817249213\"/></p:cTn></p:cTn></p:timing>"
        let slide = try deck(box("1407936785") + box("3817249213"), more: clicks).slides[0]
        #expect(slide.shapes.map(\.id) == [1_407_936_785, 3_817_249_213])
        #expect(slide.builds.first?.first?.shape == 3_817_249_213)
    }

    // MARK: Pictures

    /// Two by two dots: red, green, blue, white, from the bottom left.
    private var bitmap: Data { bytes([40, 2, 2, 1 | 32 << 16, 0, 16, 0, 0, 0, 0]) + bytes([0xFF0000, 0x00FF00, 0x0000FF, 0xFFFFFF]) }

    private func enhanced(says width: Int = 2, and more: Data = Data()) -> Data {
        var head = bytes([1, 88] + Array(repeating: 0, count: 20))
        head.replaceSubrange(40 ..< 44, with: bytes([0x464D_4520]))
        let picture = bytes([81, 136, 0, 0, 1, 1, 0, 0, 0, 0, width, 2, 80, 40, 120, 16, 0, 0x00CC_0020, 2, 2]) + bitmap
        return head + picture + more + bytes([14, 20, 0, 0, 20])
    }

    @Test func aPastedScreenshotIsTakenOutOfItsDrawing() throws {
        let file = try #require(MetafilePicture.bitmap(in: enhanced())), (image, _) = try #require(DeckImages.image(DeckPicture(data: file))), dots = try dots(image)
        #expect(image.width == 2 && image.height == 2)
        #expect(dots[0].prefix(3) == [0, 0, 255], "the lowest row comes first in the file")
        #expect(dots[2].prefix(3) == [255, 0, 0])
        #expect(MetafilePicture.bitmap(in: enhanced(says: 5)) != nil, "up to three dots more than there are")
        #expect(MetafilePicture.bitmap(in: enhanced(says: 40)) == nil, "a part of it only")
        #expect(MetafilePicture.bitmap(in: enhanced(and: bytes([3, 12, 0]))) == nil, "something is drawn over it")
        #expect(MetafilePicture.bitmap(in: enhanced(and: bytes([37, 12, 1]))) != nil)
        #expect(MetafilePicture.bitmap(in: enhanced(and: bytes([48, 12, 1]))) != nil, "a palette draws nothing")
        // Every length a cut off file can have.
        let whole = enhanced()
        for length in 0 ..< whole.count { _ = MetafilePicture.bitmap(in: whole.prefix(length)) }
    }

    @Test func theOldKindOfDrawingToo() throws {
        func words(_ values: [Int]) -> Data { values.reduce(into: Data()) { out, value in withUnsafeBytes(of: UInt16(truncatingIfNeeded: value).littleEndian) { out.append(contentsOf: $0) } } }
        let size = (28 + bitmap.count) / 2
        let head = words([1, 9, 0x0300, 0, 0, 0, size, 0, 0]), picture = words([size, 0, 0x0F43, 0x0020, 0x00CC, 0, 2, 2, 0, 0, 2, 2, 0, 0]) + bitmap, end = words([3, 0, 0])
        let file = try #require(MetafilePicture.bitmap(in: head + picture + end))
        #expect(try #require(DeckImages.image(DeckPicture(data: file))).0.width == 2)
        // A rectangle beside it.
        #expect(MetafilePicture.bitmap(in: head + picture + words([7, 0, 0x041B, 1, 1, 0, 0]) + end) == nil)
    }

    @Test func aPictureWearsTheColoursOfTheTheme() throws {
        let context = try #require(CGContext(data: nil, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 1, y: 0, width: 1, height: 1))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        let file = try #require(context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) })
        func changed(_ change: DeckPicture.Change) throws -> [[UInt8]] {
            var picture = DeckPicture(data: file)
            picture.changes = [change]
            return try dots(try #require(DeckImages.image(picture)).0)
        }
        let blue = try #require(DeckColor(hex: "102040")), light = try #require(DeckColor(hex: "80C0FF"))
        #expect(try changed(.between(blue, light)) == [[0x10, 0x20, 0x40, 255], [0x80, 0xC0, 0xFF, 255]])
        #expect(try changed(.without(.white)) == [[0, 0, 0, 255], [0, 0, 0, 0]])
        // What PowerPoint calls washed out: 70 % brighter, 70 % less contrast.
        #expect(try changed(.light(brighter: 0.35, contrast: -0.7)) == [[179, 179, 179, 255], [255, 255, 255, 255]])
        #expect(try changed(.split(0.5)) == [[0, 0, 0, 255], [255, 255, 255, 255]])
    }

    // MARK: Shapes

    private static let shapes = """
        line straightConnector1 bentConnector3 bentConnector2 ellipse flowChartConnector roundRect flowChartAlternateProcess flowChartTerminator round2SameRect triangle flowChartExtract rtTriangle
        diamond flowChartDecision parallelogram flowChartInputOutput trapezoid pentagon hexagon octagon star4 star5 star6 star8 homePlate chevron plus mathPlus rightArrow leftArrow downArrow upArrow
        leftRightArrow heart donut frame wedgeRectCallout wedgeRoundRectCallout wedgeEllipseCallout leftBrace rightBrace leftBracket rightBracket bracketPair bracePair arc curvedConnector2
        curvedConnector3 curvedConnector4 curvedConnector5 bentConnector4 bentConnector5 round1Rect round2DiagRect snip1Rect flowChartPunchedCard snip2SameRect snip2DiagRect snipRoundRect plaque
        foldedCorner bevel halfFrame corner diagStripe blockArc pie chord teardrop moon sun noSmoking smileyFace cloud cloudCallout can flowChartMagneticDisk cube upDownArrow notchedRightArrow
        stripedRightArrow quadArrow leftRightUpArrow bentUpArrow leftUpArrow bentArrow uturnArrow curvedRightArrow curvedLeftArrow curvedUpArrow curvedDownArrow circularArrow leftCircularArrow
        lightningBolt mathMinus mathEqual mathDivide mathMultiply star7 star10 star12 star16 star24 star32 irregularSeal1 irregularSeal2 heptagon decagon dodecagon wave doubleWave ribbon ribbon2
        ellipseRibbon ellipseRibbon2 flowChartPredefinedProcess flowChartInternalStorage flowChartDocument flowChartMultidocument flowChartPreparation flowChartManualInput flowChartManualOperation
        flowChartOffpageConnector flowChartMerge flowChartCollate flowChartSort flowChartSummingJunction flowChartOr flowChartDelay flowChartOnlineStorage flowChartDisplay flowChartMagneticDrum
        flowChartMagneticTape borderCallout1 borderCallout2 borderCallout3 callout1 callout2 callout3 accentCallout1 accentBorderCallout1
        accentCallout2 accentCallout3 accentBorderCallout2 accentBorderCallout3 lineInv mathNotEqual pieWedge swooshArrow rightArrowCallout leftArrowCallout downArrowCallout upArrowCallout
        leftRightArrowCallout upDownArrowCallout quadArrowCallout gear6 gear9 funnel chartPlus chartX chartStar cornerTabs squareTabs plaqueTabs horizontalScroll verticalScroll
        flowChartPunchedTape flowChartOfflineStorage nonIsoscelesTrapezoid actionButtonForwardNext actionButtonHome actionButtonBlank
        """.split(whereSeparator: \.isWhitespace).map(String.init)

    /// A box without a height, and handles no program writes: Core Graphics ends
    /// the app over a number that is none.
    @Test func everyShapeCanBeDrawnWithAnyHandles() {
        for name in Self.shapes {
            for size in [CGSize(width: 200, height: 100), CGSize(width: 30, height: 400), CGSize(width: 0.5, height: 80), CGSize(width: 100, height: 0)] {
                for value in [nil, 0, 0.5, 1, -3, 40, 1e12, -1e12] as [Double?] {
                    let handles = value.map { value in Dictionary(uniqueKeysWithValues: (1 ... 8).map { ("adj\($0)", value) }) } ?? [:]
                    let frame = CGRect(origin: CGPoint(x: 10, y: 10), size: size), drawing = DeckOutlines.path(.preset(name, handles), in: frame), box = drawing.path.boundingBox
                    let words = DeckOutlines.textArea(.preset(name, handles), in: frame)
                    #expect(words.width >= 0 && words.height >= 0 && frame.insetBy(dx: -0.01, dy: -0.01).contains(words), "\(name) \(size) \(value ?? .nan)")
                    #expect((drawing.lines + drawing.tones.map(\.path)).allSatisfy { $0.boundingBox.isNull || $0.boundingBox.width.isFinite })
                    #expect(box.isNull || (box.width.isFinite && box.height.isFinite && box.minX.isFinite && box.minY.isFinite), "\(name) \(size) \(value ?? .nan)")
                }
            }
            let usual = DeckOutlines.path(.preset(name, [:]), in: CGRect(x: 0, y: 0, width: 200, height: 100)).path.boundingBox
            #expect(usual.width > 30 && usual.height > 10, "\(name)")
        }
        #expect(Self.shapes.count > 170)
    }

    /// Points PowerPoint's own definitions give, in a box of 200 by 100.
    @Test func shapesTouchTheSidesOfTheirBox() {
        let box = CGRect(x: 0, y: 0, width: 200, height: 100)
        for name in ["pentagon", "star5", "star6", "star7", "heptagon", "star10", "decagon", "dodecagon"] {
            let own = DeckOutlines.path(.preset(name, [:]), in: box).path.boundingBox
            #expect(abs(own.minX) < 0.2 && abs(own.minY) < 0.2 && abs(own.maxX - 200) < 0.2 && abs(own.maxY - 100) < 0.2, "\(name)")
        }
        // The tail of a speech bubble is as wide as a quarter of its side.
        let bubble = DeckOutlines.path(.preset("wedgeRectCallout", [:]), in: box).path
        #expect(bubble.contains(CGPoint(x: 40, y: 101)) && bubble.contains(CGPoint(x: 75, y: 101)) && !bubble.contains(CGPoint(x: 95, y: 101)))
        // 45 degrees is a line from the middle of the box, and not of a circle.
        #expect(DeckOutlines.path(.preset("chord", [:]), in: box).path.contains(CGPoint(x: 142, y: 93)))
        // What leads to it is not filled.
        let note = DeckOutlines.path(.preset("callout2", [:]), in: box)
        #expect(note.path.boundingBox == box && !note.isFramed && note.lines.count == 1)
        // A narrow connector that turns far beside its box.
        let narrow = DeckOutlines.path(.preset("curvedConnector3", ["adj1": 143.95]), in: CGRect(x: 0, y: 0, width: 0.125, height: 100)).path
        #expect(abs(narrow.boundingBoxOfPath.maxX - 18) < 0.1)
    }
}
