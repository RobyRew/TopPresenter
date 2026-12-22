//
//  SongFormatTests.swift
//  TopPresenterTests
//
//  PowerPoint paragraphs, ChordPro line endings and repeats, plain-text
//  encodings, OpenLyrics slides and chords, OpenSong orders and verses.
//

import Testing
import Foundation
@testable import TopPresenter

private func temp(_ data: Data, ext: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ext)")
    try data.write(to: url)
    return url
}

@Suite("PowerPoint — paragraphs and runs")
struct PowerPointParagraphTests {
    @Test func eachParagraphIsALineAndRunsJoinAsStored() throws {
        let xml = """
        <?xml version="1.0"?>
        <p:sld xmlns:p="urn:p" xmlns:a="urn:a"><p:cSld><p:spTree>
        <p:sp><p:nvSpPr><p:nvPr><p:ph type="body"/></p:nvPr></p:nvSpPr>
        <p:txBody><a:p><a:r><a:t>Mare ești Tu, </a:t></a:r><a:r><a:t>Dum</a:t></a:r><a:r><a:t>nezeu</a:t></a:r></a:p>
        <a:p><a:r><a:t>Cântă inima mea</a:t></a:r></a:p></p:txBody></p:sp>
        <p:sp><p:nvSpPr><p:nvPr><p:ph type="sldNum"/></p:nvPr></p:nvSpPr>
        <p:txBody><a:p><a:r><a:t>12</a:t></a:r></a:p></p:txBody></p:sp>
        </p:spTree></p:cSld></p:sld>
        """
        let boxes = try #require(OpenXMLPresentation.SlideReader.boxes(in: Data(xml.utf8)))
        #expect(boxes.map(\.lines) == [["Mare ești Tu, Dumnezeu", "Cântă inima mea"]],
                "a text box came in as one line, words split at formatting runs, slide number included")
    }
}

@Suite("ChordPro — line endings, repeats, notation")
struct ChordProFormatTests {
    @Test func windowsLineEndingsKeepStanzasTogether() {
        let text = "{title: Test}\r\nLine one\r\nLine two\r\n\r\nLine three\r\n"
        let result = ChordProImporter.parse(content: text, fallbackTitle: "x")
        let sections = result.versions.first?.sections ?? []
        #expect(sections.count == 2, "CRLF made one section per line")
        #expect(sections.first?.lines.map(\.text) == ["Line one", "Line two"])
    }

    @Test func chorusDirectiveRepeatsTheChorus() {
        let text = """
        {soc}
        Refren aici
        {eoc}
        Strofa doi

        {chorus}
        # a comment, not a lyric
        {sot}
        e|---0---|
        {eot}
        """
        let version = ChordProImporter.parse(content: text, fallbackTitle: "x").versions.first
        let keys = version?.sections.map(\.sectionKey) ?? []
        #expect(keys == ["c", "v1"])
        #expect(version?.arrangement == ["c", "v1", "c"])
        let allText = version?.sections.flatMap(\.lines).map(\.text).joined(separator: " ") ?? ""
        #expect(!allText.contains("comment"))
        #expect(!allText.contains("---0---"))
    }
}

@Suite("Plain text — encodings and blank lines")
struct PlainTextFormatTests {
    @Test func byteOrderMarksAndUTF16() async throws {
        let text = "Ce bine e\n\nSă fii cu Domnul"
        var bom = Data([0xEF, 0xBB, 0xBF]); bom.append(Data(text.utf8))
        let utf8URL = try temp(bom, ext: "txt")
        defer { try? FileManager.default.removeItem(at: utf8URL) }
        let fromBOM = try await PlainTextSongImporter().parse(fileURL: utf8URL)
        #expect(fromBOM.versions.first?.sections.first?.lines.first?.text == "Ce bine e",
                "the UTF-8 byte-order mark stayed at the start of the first line")

        var utf16 = Data([0xFF, 0xFE]); utf16.append(text.data(using: .utf16LittleEndian)!)
        let utf16URL = try temp(utf16, ext: "txt")
        defer { try? FileManager.default.removeItem(at: utf16URL) }
        let fromUTF16 = try await PlainTextSongImporter().parse(fileURL: utf16URL)
        #expect(fromUTF16.versions.first?.sections.last?.lines.first?.text == "Să fii cu Domnul")
    }

    @Test func aLineOfSpacesSeparatesStanzas() {
        let result = PlainTextSongImporter.parse(content: "Unu\n   \nDoi", fallbackTitle: "x")
        #expect(result.versions.first?.sections.count == 2)
    }
}

@Suite("OpenLyrics — slides, part letters, chords")
struct OpenLyricsFormatTests {
    @Test func everyLinesBlockIsKeptAndPartsStayApart() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <song xmlns="http://openlyrics.info/namespace/2009/song" version="0.9">
          <properties><titles><title>Test</title></titles></properties>
          <lyrics>
            <verse name="v1a"><lines>First slide</lines><lines>Second slide</lines></verse>
            <verse name="v1b"><lines>
              <chord name="G"/>Part b</lines></verse>
          </lyrics>
        </song>
        """
        let url = try temp(Data(xml.utf8), ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await OpenLyricsImporter().parse(fileURL: url)
        let sections = result.versions.first?.sections ?? []
        #expect(sections.map(\.sectionKey) == ["v1a", "v1b"], "v1a and v1b shared key v1")
        #expect(sections.first?.lines.map(\.text) == ["First slide", "Second slide"],
                "a second <lines> replaced the first")
        #expect(sections.last?.lines.first?.chords.first?.pos == 0, "the chord moved by the indentation")
    }
}

@Suite("OpenSong — presentation order and multi-verse lines")
struct OpenSongFormatTests {
    @Test func numberedChorusesAndCustomTagsAreInTheOrder() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <song><title>Test</title><presentation>V1 C2 C1 Coda C2</presentation>
        <lyrics>[V1]
         Verse one
        [C1]
         Chorus one
        [C2]
         Chorus two
        [Coda]
         The end
        </lyrics></song>
        """
        let url = try temp(Data(xml.utf8), ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await OpenSongImporter().parse(fileURL: url)
        let version = try #require(result.versions.first)
        let byKey = Dictionary(uniqueKeysWithValues: version.sections.map { ($0.sectionKey, $0) })
        let sung = version.arrangement.compactMap { byKey[$0]?.lines.first?.text }
        #expect(sung == ["Verse one", "Chorus two", "Chorus one", "The end", "Chorus two"], "C2 played the first chorus again")
    }

    @Test func numberedLinesBecomeTheirOwnVerses() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <song><title>Test</title>
        <lyrics>[V]
        1Amazing grace how sweet
        2'Twas grace that taught
        </lyrics></song>
        """
        let url = try temp(Data(xml.utf8), ext: "xml")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await OpenSongImporter().parse(fileURL: url)
        let sections = result.versions.first?.sections ?? []
        #expect(sections.map(\.sectionKey) == ["v1", "v2"])
        #expect(sections.first?.lines.first?.text == "Amazing grace how sweet")
    }
}

@MainActor
@Suite("Section labels — repeats reuse their label")
struct SectionLabelRepeatTests {
    @Test func aRepeatedChorusIsOneChorus() {
        let labels = SongSectionLabeling.labels(
            forTypes: ["verse", "chorus", "verse", "chorus", "verse", "chorus"],
            keys: ["v1", "c", "v2", "c", "v3", "c"],
            storedLabels: ["", "", "", "", "", ""])
        let chorus = SongSectionKind.chorus.localizedName
        #expect(labels == ["1/3", chorus, "2/3", chorus, "3/3", chorus],
                "each repeat of the one chorus was numbered as another chorus")
    }

    @Test func aRepriseKeepsItsPositionAndOtherKeepsItsName() {
        let labels = SongSectionLabeling.labels(
            forTypes: ["other", "verse", "verse", "verse"],
            keys: ["i", "v1", "v2", "v1"],
            storedLabels: ["Intro", "", "", ""])
        #expect(labels == ["Intro", "1/2", "2/2", "1/2"])
    }
}
