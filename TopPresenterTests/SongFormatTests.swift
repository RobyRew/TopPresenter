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

@Suite("PowerPoint — paragraphs and runs") @MainActor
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
        let deck = try OpenXMLDeck.read(PPTXImporterTests().makeZip(entries: [("ppt/slides/slide1.xml", Data(xml.utf8), true)]))
        let slide = try #require(deck.slides.first)
        #expect(slide.shapes.filter { $0.role != .margin }.compactMap { $0.text?.lines } == [["Mare ești Tu, Dumnezeu", "Cântă inima mea"]],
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

    /// KOI8-R has its small letters where Windows-1251 has the capitals.
    @Test(arguments: ["[G]ГОСПОДЬ, [C]ТЫ МОЯ СИЛА", "Бо[G]же, Ты [D]мо[Am]я на[C]де[G]жда и [D]си[G]ла", "Господь пастырь мой",
                      "[C]Бо[G]же", "боже ты мой бог\nтебя ищу я от ранней зари"])
    func cyrillicInItsOwnCodePage(_ text: String) throws {
        let koi8 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(0x0A02))
        for page in [String.Encoding.windowsCP1251, koi8] {
            let data = try #require(text.data(using: page))
            #expect(String(data: data, encoding: TextFileDecoding.ansiEncoding(of: data)) == text)
        }
    }

    /// і ї є ґ are not among the letters of KOI8-R, nor where 1251 has the others.
    @Test func ukrainianInItsCodePage() throws {
        let text = "[G]Ти мій Бог, [C]я Твій, і Ти мій"
        let data = try #require(text.data(using: .windowsCP1251))
        #expect(TextFileDecoding.ansiEncoding(of: data) == .windowsCP1251)
    }

    /// OpenSong files have no extension; what follows the dot is the title.
    @Test func aTitleAfterADotIsNoExtension() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "names-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let song = "<?xml version=\"1.0\"?><song><title>Aleluia</title><lyrics>[V1]\n Aleluia, amin</lyrics></song>"
        for name in ["12.Aleluia", "Nr. 3 Slavă"] { try song.write(to: folder.appending(path: name), atomically: true, encoding: .utf8) }
        try song.write(to: folder.appending(path: "raport.docx"), atomically: true, encoding: .utf8)
        #expect(Set(ImportScanner.scan([folder]).files.map(\.lastPathComponent)) == ["12.Aleluia", "Nr. 3 Slavă"])
        #expect(ImportCatalog.possibleKinds(for: folder.appending(path: "12.Aleluia")).contains(.song))
    }

    @Test func linesOfChordsAsPlayersWriteThemAreNotSung() {
        func symbols(_ line: String) -> String? { ChordLine.read(line)?.map(\.sym).joined(separator: " ") }
        #expect(symbols("F G C /B Am") == "F G C C/B Am", "a bass that goes on under the chord")
        #expect(symbols("/C E /Am") == "C E Am", "a slash that is no bass")
        #expect(symbols("| A \\\\\\ | E/A \\\\\\ |") == "A E/A")
        #expect(symbols("C///C///Bm///G/// x2") == nil, "stuck together")
        #expect(symbols("D, A, F#m, E") == "D A F#m E")
        #expect(symbols("||: G - Em7 / C :|| (x2)") == "G Em7 C")
        #expect(symbols("A") == nil && symbols("Domnul este mare") == nil && symbols("- - -") == nil)
    }

    @Test func aLineOfSpacesSeparatesStanzas() {
        let result = PlainTextSongImporter.parse(content: "Unu\n   \nDoi", fallbackTitle: "x")
        #expect(result.versions.first?.sections.count == 2)
    }

    /// The number of a verse, or the name of a part, before its first chords.
    @Test func chordsBehindTheNameOfAPartAreChords() throws {
        let text = "1. G       D\nPrimul rând nou\nși încă unul\n\nRefren: C  G\nCântăm și azi\n\n2. Em      Am\n   Al doilea rând"
        let sections = try #require(PlainTextSongImporter.parse(content: text, fallbackTitle: "x").versions.first?.sections)
        #expect(sections.map(\.type) == ["verse", "chorus", "verse"])
        #expect(sections.map { $0.lines.map(\.text) } == [["Primul rând nou", "și încă unul"], ["Cântăm și azi"], ["Al doilea rând"]])
        #expect(sections.map { $0.lines[0].chords } == [
            [SongChord(sym: "G", pos: 3), SongChord(sym: "D", pos: 11)], [SongChord(sym: "C", pos: 8), SongChord(sym: "G", pos: 11)],
            [SongChord(sym: "Em", pos: 0), SongChord(sym: "Am", pos: 8)],
        ])
        // Words that happen to be letters stay words.
        #expect(PlainTextSongImporter.parse(content: "1. A venit\n2. E bun", fallbackTitle: "x").versions.first?.sections.first?.lines.first?.text == "A venit")
    }

    /// Written once, and sung after every verse.
    @Test func theChorusOfASongSheet() {
        func order(_ text: String) -> [String] { PlainTextSongImporter.parse(content: text, fallbackTitle: "x").versions.first?.arrangement ?? [] }
        #expect(order("1. Unu\n\nR: Cor\n\n2. Doi\n\n3. Trei") == ["v1", "c", "v2", "c", "v3", "c"])
        #expect(order("Refren:\nCântăm\n\n1. Unu\n\n2. Doi") == ["c", "v1", "c", "v2", "c"])
        #expect(order("1. Unu\n\nR: Cor\n\n2. Doi\n\nR.\n\n3. Trei") == ["v1", "c", "v2", "c", "v3"], "the file gives the order")
        #expect(order("1. Unu\n\n2. Doi\n\nR: Cor\n\n3. Trei").isEmpty)
        #expect(order("1. Unu\n\nR: Cor").isEmpty)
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
        let labels = SongSectionLabeling.names(
            forTypes: ["verse", "chorus", "verse", "chorus", "verse", "chorus"],
            keys: ["v1", "c", "v2", "c", "v3", "c"],
            storedLabels: ["", "", "", "", "", ""]).map { $0.text() }
        let chorus = SongSectionKind.chorus.localizedName
        #expect(labels == ["1/3", chorus, "2/3", chorus, "3/3", chorus],
                "each repeat of the one chorus was numbered as another chorus")
    }

    @Test func aRepriseKeepsItsPositionAndOtherKeepsItsName() {
        let labels = SongSectionLabeling.names(
            forTypes: ["other", "verse", "verse", "verse"],
            keys: ["i", "v1", "v2", "v1"],
            storedLabels: ["Intro", "", "", ""]).map { $0.text() }
        #expect(labels == ["Intro", "1/2", "2/2", "1/2"])
    }
}
