//
//  FormatImporterTests.swift
//  TopPresenterTests
//
//  The Bible and song importers, format by format.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - TopPresenter JSON Importer Tests

@MainActor struct TopPresenterImporterTests {
    let importer = TopPresenterBibleImporter()

    @Test func parsesValidJSON() async throws {
        let json: [String: Any] = [
            "format": "TopPresenter Bible",
            "translation": [
                "code": "KJV",
                "name": "King James Version",
                "language": "en"
            ],
            "books": [
                [
                    "number": 1,
                    "name": "Genesis",
                    "testament": "OT",
                    "chapters": [
                        [
                            "number": 1,
                            "verses": [
                                ["number": 1, "text": "In the beginning God created the heaven and the earth."],
                                ["number": 2, "text": "And the earth was without form, and void."],
                                ["number": 3, "text": "And God said, Let there be light: and there was light."]
                            ]
                        ],
                        [
                            "number": 2,
                            "verses": [
                                ["number": 1, "text": "Thus the heavens and the earth were finished."]
                            ]
                        ]
                    ]
                ],
                [
                    "number": 40,
                    "name": "Matthew",
                    "testament": "NT",
                    "chapters": [
                        [
                            "number": 1,
                            "verses": [
                                ["number": 1, "text": "The book of the generation of Jesus Christ."]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let url = try writeJSON(json, filename: "test_kjv.json")
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await importer.parse(fileURL: url)

        #expect(result.moduleName == "King James Version")
        #expect(result.abbreviation == "KJV")
        #expect(result.language == "en")
        #expect(result.books.count == 2)

        let genesis = result.books[0]
        #expect(genesis.name == "Genesis")
        #expect(genesis.bookNumber == 1)
        #expect(genesis.testament == "OT")
        #expect(genesis.chapters.count == 2)
        #expect(genesis.chapters[0].verses.count == 3)
        #expect(genesis.chapters[0].verses[0].text == "In the beginning God created the heaven and the earth.")
        #expect(genesis.chapters[1].chapterNumber == 2)
        #expect(genesis.chapters[1].verses.count == 1)

        let matthew = result.books[1]
        #expect(matthew.testament == "NT")
        #expect(matthew.bookNumber == 40)
    }

    @Test func rejectsEmptyBooksArray() async throws {
        let json: [String: Any] = [
            "format": "TopPresenter Bible",
            "translation": ["code": "TEST"],
            "books": [] as [[String: Any]]
        ]

        let url = try writeJSON(json, filename: "test_empty.json")
        defer { try? FileManager.default.removeItem(at: url) }

        await #expect(throws: BibleImportError.self) {
            try await importer.parse(fileURL: url)
        }
    }

    @Test func handlesMissingTranslationMetadata() async throws {
        let json: [String: Any] = [
            "books": [
                [
                    "number": 1,
                    "name": "Genesis",
                    "chapters": [
                        [
                            "number": 1,
                            "verses": [
                                ["number": 1, "text": "In the beginning."]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let url = try writeJSON(json, filename: "test_no_meta.json")
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await importer.parse(fileURL: url)

        // Should fall back to filename
        #expect(result.moduleName == "test_no_meta")
        #expect(result.abbreviation == "")
        #expect(result.books.count == 1)
    }

    @Test func skipsVersesWithEmptyText() async throws {
        let json: [String: Any] = [
            "format": "TopPresenter Bible",
            "translation": ["code": "TEST"],
            "books": [
                [
                    "number": 1,
                    "name": "Genesis",
                    "chapters": [
                        [
                            "number": 1,
                            "verses": [
                                ["number": 1, "text": "Valid verse."],
                                ["number": 2, "text": "   "],
                                ["number": 3, "text": "Another valid verse."]
                            ]
                        ]
                    ]
                ]
            ]
        ]

        let url = try writeJSON(json, filename: "test_empty_verses.json")
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await importer.parse(fileURL: url)
        #expect(result.books[0].chapters[0].verses.count == 2)
    }

    @Test func parsesGoatV2RichFields() async throws {
        let json: [String: Any] = [
            "schemaVersion": "2.0.0",
            "format": "TopPresenter Bible",
            "translation": ["code": "TEST", "name": "Test", "versification": "kjv", "canon": "protestant"],
            "books": [[
                "number": 40, "name": "Matthew", "testament": "NT",
                "chapters": [[
                    "number": 5,
                    "headings": [["beforeVerse": 3, "level": 1, "text": "The Beatitudes"]],
                    "verses": [[
                        "number": 3, "text": "Blessed are the poor in spirit.",
                        "runs": [["text": "Blessed are the poor in spirit.", "kind": "woc", "strong": "G3107"]],
                        "footnotes": [["marker": "a", "text": "Or happy"]],
                        "crossReferences": [["targets": ["Luke 6:20"]]]
                    ]]
                ]]
            ]]
        ]
        let url = try writeJSON(json, filename: "test_goat_v2.json")
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await importer.parse(fileURL: url)
        #expect(result.versification == "kjv")
        #expect(result.canon == "protestant")
        let ch = result.books[0].chapters[0]
        #expect(ch.headings?.first?.text == "The Beatitudes")
        let v = ch.verses[0]
        #expect(v.hasWordsOfChrist)                       // inferred from run kind
        #expect(v.runs?.first?.kind == "woc")
        #expect(v.runs?.first?.strong == "G3107")
        #expect(v.footnotes?.first?.text == "Or happy")
        #expect(v.crossReferences?.first?.targets == ["Luke 6:20"])
    }

    @Test func parsesInterlinearRunsWithOriginalGlossStrongMorph() async throws {
        // A true interlinear verse (ENINT shape): each run = original word + gloss + Strong's + morph.
        let json: [String: Any] = [
            "format": "TopPresenter Bible",
            "translation": ["code": "ENINT", "hasStrongs": true],
            "books": [["number": 64, "name": "3 John", "chapters": [[
                "number": 1,
                "verses": [["number": 1, "text": "Ὁ πρεσβύτερος",
                            "runs": [
                                ["text": "Ὁ", "strong": "3588", "morph": "T-NSM", "gloss": "The"],
                                ["text": "πρεσβύτερος", "strong": "4245", "morph": "A-NSM", "gloss": "elder"],
                            ]]]
            ]]]],
        ]
        let url = try writeJSON(json, filename: "test_interlinear.json")
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await importer.parse(fileURL: url)
        #expect(result.hasStrongs)
        let runs = try #require(result.books[0].chapters[0].verses[0].runs)
        #expect(runs.count == 2)
        #expect(runs[0].text == "Ὁ" && runs[0].strong == "3588" && runs[0].morph == "T-NSM" && runs[0].gloss == "The")
        #expect(runs[1].text == "πρεσβύτερος" && runs[1].gloss == "elder")
    }

    @Test func acceptsLegacyCrossRefShape() async throws {
        // eBiblia v1 used {references:[…]} — must still decode into targets.
        let json: [String: Any] = [
            "format": "TopPresenter Bible",
            "translation": ["code": "T"],
            "books": [["number": 1, "name": "Genesis", "chapters": [[
                "number": 1,
                "verses": [["number": 1, "text": "In the beginning.",
                            "crossReferences": [["references": ["John 1:1"]]]]]
            ]]]]
        ]
        let url = try writeJSON(json, filename: "test_legacy_xref.json")
        defer { try? FileManager.default.removeItem(at: url) }
        let result = try await importer.parse(fileURL: url)
        #expect(result.books[0].chapters[0].verses[0].crossReferences?.first?.targets == ["John 1:1"])
    }

    // MARK: - Helpers

    private func writeJSON(_ json: [String: Any], filename: String) throws -> URL {
        let data = try JSONSerialization.data(withJSONObject: json, options: .prettyPrinted)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url)
        return url
    }
}

// MARK: - Recursive folder import

@MainActor struct BibleFolderImportTests {
    private func writeBible(_ url: URL) throws {
        let json: [String: Any] = ["format": "TopPresenter Bible", "translation": ["code": "T"], "books": []]
        try JSONSerialization.data(withJSONObject: json).write(to: url)
    }

    @Test func recursivelyFindsBiblesInFolderAndSubfolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("tp_bibfolder_\(UUID().uuidString)")
        let lang1 = root.appendingPathComponent("Romana")
        let lang2deep = root.appendingPathComponent("English/extra")   // two levels deep
        try fm.createDirectory(at: lang1, withIntermediateDirectories: true)
        try fm.createDirectory(at: lang2deep, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try writeBible(lang1.appendingPathComponent("A.tpbible"))
        try writeBible(lang1.appendingPathComponent("B.tpbible"))
        try writeBible(lang2deep.appendingPathComponent("C.tpbible"))  // nested subfolder
        try "not a bible".data(using: .utf8)!.write(to: root.appendingPathComponent("readme.txt"))
        // Four levels down. This used to be silently ignored: the walk stopped
        // at three, which any real library tree exceeds. It is found now, and
        // what stops a runaway scan is the budget — which SAYS that it stopped.
        let deeper = root.appendingPathComponent("English/extra/way")
        try fm.createDirectory(at: deeper, withIntermediateDirectories: true)
        try writeBible(deeper.appendingPathComponent("D.tpbible"))

        let scan = ImportScanner.scan([root])
        #expect(scan.files.filter { $0.pathExtension == "tpbible" }.count == 4)
        #expect(scan.files.contains { $0.lastPathComponent == "D.tpbible" })
        #expect(!scan.wasTruncated, "nothing here comes close to the budget")

        let pending = DragDropImportHandler.classify(scan.files)
        let bibles = pending.filter { if case .bible = $0.category { return true }; return false }
        #expect(bibles.count == 4)
    }

    /// The budget replaces the depth cap, and the difference that matters is
    /// that it reports itself. A scan that quietly returns half a folder is how
    /// "I imported it and songs are missing" happens.
    @Test func exceedingTheDepthBudgetIsReportedRatherThanSilent() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("tp_deep_\(UUID().uuidString)")
        let deep = root.appendingPathComponent(Array(repeating: "n", count: 10).joined(separator: "/"))
        try fm.createDirectory(at: deep, withIntermediateDirectories: true)
        try writeBible(deep.appendingPathComponent("TooDeep.tpbible"))
        defer { try? fm.removeItem(at: root) }

        let scan = ImportScanner.scan([root])
        #expect(scan.files.isEmpty)
        #expect(scan.truncations.contains(.depth(8)))
        #expect(scan.truncations.first?.message.isEmpty == false,
                "the truncation has to be sayable to the operator, not just detectable")
    }

    @Test func theCandidateBudgetStopsAndSaysSo() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("tp_many_\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        for index in 0..<25 { try writeBible(root.appendingPathComponent("b\(index).tpbible")) }

        var budget = ImportScanner.Budget.default
        budget.maxCandidates = 10
        let scan = ImportScanner.scan([root], budget: budget)
        #expect(scan.files.count == 10)
        #expect(scan.truncations.contains(.candidates(10)))
    }
}

// MARK: - Zefania XML Importer Tests

@MainActor struct ZefaniaImporterTests {
    let importer = ZefaniaBibleImporter()

    @Test func parsesValidZefaniaXML() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <XMLBIBLE biblename="Test Bible">
          <INFORMATION>
            <title>Test Bible Module</title>
            <language>en</language>
            <identifier>TB</identifier>
            <description>A test Bible module</description>
          </INFORMATION>
          <BIBLEBOOK bnumber="1">
            <CHAPTER cnumber="1">
              <VERS vnumber="1">In the beginning God created the heaven and the earth.</VERS>
              <VERS vnumber="2">And the earth was without form, and void.</VERS>
            </CHAPTER>
            <CHAPTER cnumber="2">
              <VERS vnumber="1">Thus the heavens and the earth were finished.</VERS>
            </CHAPTER>
          </BIBLEBOOK>
          <BIBLEBOOK bnumber="40">
            <CHAPTER cnumber="1">
              <VERS vnumber="1">The book of the generation of Jesus Christ.</VERS>
            </CHAPTER>
          </BIBLEBOOK>
        </XMLBIBLE>
        """

        let url = try writeXML(xml, filename: "test_zefania.xml")
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await importer.parse(fileURL: url)

        #expect(result.moduleName == "Test Bible Module")
        #expect(result.abbreviation == "TB")
        #expect(result.language == "en")
        #expect(result.books.count == 2)

        let genesis = result.books[0]
        #expect(genesis.bookNumber == 1)
        #expect(genesis.testament == "OT")
        #expect(genesis.chapters.count == 2)
        #expect(genesis.chapters[0].verses.count == 2)
        #expect(genesis.chapters[0].verses[0].text == "In the beginning God created the heaven and the earth.")

        let matthew = result.books[1]
        #expect(matthew.bookNumber == 40)
        #expect(matthew.testament == "NT")
    }

    @Test func rejectsEmptyZefaniaXML() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <XMLBIBLE biblename="Empty Bible">
          <INFORMATION>
            <title>Empty</title>
          </INFORMATION>
        </XMLBIBLE>
        """

        let url = try writeXML(xml, filename: "test_empty_zefania.xml")
        defer { try? FileManager.default.removeItem(at: url) }

        await #expect(throws: BibleImportError.self) {
            try await importer.parse(fileURL: url)
        }
    }

    // MARK: - Helpers

    private func writeXML(_ xml: String, filename: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try xml.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

// MARK: - Rich-field extraction (lean Bible formats → GOAT superset)

/// Every lean Bible importer must map its format's full markup (headings, footnotes,
/// cross-refs, red-letter, Strong's, morphology) into the GOAT model so exports are rich.
@MainActor struct RichBibleExtractionTests {

    // MARK: OSIS

    @Test func osisExtractsHeadingsFootnotesCrossRefsStrongsAndWoc() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <osis xmlns="http://www.bibletechnologies.net/2003/OSIS/namespace">
          <osisText osisIDWork="KJV" xml:lang="en">
            <header><work osisWork="KJV">
              <title>King James Version</title>
              <identifier type="OSIS">Bible.en.KJV</identifier>
              <rights>Public Domain</rights>
              <language>en</language>
            </work></header>
            <div type="book" osisID="John">
              <chapter osisID="John.3">
                <title>God's Love</title>
                <verse osisID="John.3.16">For God so loved <q who="Jesus">the <w lemma="strong:G2889" morph="robinson:N-ASM">world</w></q><note type="crossReference"><reference osisRef="Rom.5.8">Rom 5:8</reference></note><note>A clarifying footnote.</note></verse>
              </chapter>
            </div>
          </osisText>
        </osis>
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rt_osis.xml")
        try xml.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await OSISBibleImporter().parse(fileURL: url)
        #expect(result.copyright == "Public Domain")
        #expect(result.hasWordsOfChrist)
        #expect(result.hasStrongs)

        let chapter = result.books[0].chapters[0]
        #expect(chapter.headings?.first?.text == "God's Love")

        let verse = chapter.verses[0]
        #expect(verse.hasWordsOfChrist)
        let runs = try #require(verse.runs)
        #expect(runs.contains { $0.kind == "woc" })
        #expect(runs.contains { $0.strong == "G2889" && $0.morph == "N-ASM" })
        #expect(verse.footnotes?.first?.text == "A clarifying footnote.")
        #expect(verse.crossReferences?.first?.targets == ["Rom.5.8"])
    }

    // MARK: USFM

    @Test func usfmFullVerseRoundTripsThroughImporter() async throws {
        let usfm = """
        \\id JHN John
        \\h John
        \\c 3
        \\s The Love of God
        \\v 16 For God so loved \\wj the world\\wj*,\\f + \\fr 3.16 \\ft kosmos\\f*\\x + \\xt Rom 5:8\\x* \\w that|strong="G3754"\\w* he gave.
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rt_john.usfm")
        try usfm.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await USFMBibleImporter().parse(fileURL: url)
        #expect(result.hasWordsOfChrist)
        #expect(result.hasStrongs)
        let chapter = result.books[0].chapters[0]
        #expect(chapter.headings?.contains { $0.text == "The Love of God" } == true)
        let verse = chapter.verses[0]
        #expect(verse.hasWordsOfChrist)
        #expect(verse.runs?.contains { $0.kind == "woc" } == true)
        #expect(verse.runs?.contains { $0.strong == "G3754" } == true)
        #expect(verse.footnotes?.first?.text.contains("kosmos") == true)
        #expect(verse.crossReferences?.first?.targets == ["Rom 5:8"])
    }

    // MARK: MySword (GBF)

    @Test func mySwordGBFExtractsEverything() {
        let raw = "<TS>The Creation<Ts>In the beginning <FR>God<Fr> created<WG1254><WTHeb> the heaven.<RF>A footnote.<Rf><RX>Gen 1:1<Rx>"
        let p = MySwordGBF.parse(raw)
        #expect(p.text == "In the beginning God created the heaven.")
        #expect(p.headings.first == "The Creation")
        #expect(p.woc)
        let runs = try! #require(p.runs)
        #expect(runs.contains { $0.kind == "woc" && $0.text.contains("God") })
        let created = runs.first { $0.strong == "G1254" }
        #expect(created != nil)
        #expect(created?.morph == "Heb")
        #expect(p.footnotes.first?.text == "A footnote.")
        #expect(p.crossRefs.first?.targets == ["Gen 1:1"])
    }

    @Test func mySwordPlainTextHasNoRuns() {
        let p = MySwordGBF.parse("In the beginning God created the heaven and the earth.")
        #expect(p.text == "In the beginning God created the heaven and the earth.")
        #expect(p.runs == nil)
        #expect(!p.woc)
    }
}

// MARK: - Rich-field extraction (song formats → GOAT superset)

@MainActor struct RichSongExtractionTests {

    @Test func openLyricsExtractsSongbookVerseOrderCommentsAndTypedAuthors() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <song xmlns="http://openlyrics.info/namespace/2009/song" version="0.9">
          <properties>
            <titles><title>Amazing Grace</title><title>Grace</title></titles>
            <authors>
              <author type="words">John Newton</author>
              <author type="music">Traditional</author>
            </authors>
            <songbooks><songbook name="Hymns Ancient" entry="42"/></songbooks>
            <verseOrder>v1 c v1</verseOrder>
            <comments><comment>A beloved hymn.</comment></comments>
            <themes><theme>Grace</theme></themes>
          </properties>
          <lyrics>
            <verse name="v1"><lines>Amazing grace how sweet the sound</lines></verse>
            <verse name="c"><lines>How precious did that grace appear</lines></verse>
          </lyrics>
        </song>
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rt_amazing.xml")
        try xml.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await OpenLyricsImporter().parse(fileURL: url)
        #expect(result.title == "Amazing Grace")
        #expect(result.titles == ["Grace"])
        #expect(result.authorWords == "John Newton")
        #expect(result.authorMusic == "Traditional")
        #expect(result.notes == "A beloved hymn.")
        #expect(result.themes == ["Grace"])
        let version = try #require(result.versions.first)
        #expect(version.songbookName == "Hymns Ancient")
        #expect(version.songbookNumber == "42")
        #expect(version.arrangement == ["v1", "c", "v1"])
    }

    @Test func chordProExtractsTimeAlbumYearAndCapo() {
        let content = """
        {title: Test Song}
        {composer: J. Composer}
        {lyricist: L. Lyric}
        {time: 6/8}
        {capo: 2}
        {album: Hymns Vol 1}
        {year: 1779}

        [C]Amazing [G]grace how [Am]sweet
        """
        let result = ChordProImporter.parse(content: content, fallbackTitle: "x")
        #expect(result.authorMusic == "J. Composer")
        #expect(result.authorWords == "L. Lyric")
        let version = try! #require(result.versions.first)
        #expect(version.timeSignature == "6/8")
        #expect(version.capo == 2)
        #expect(version.notes.contains("Album: Hymns Vol 1"))
        #expect(version.notes.contains("Year: 1779"))
    }

    @Test func openSongExtractsCapoAkaAndTimeSignature() async throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <song>
          <title>Test Song</title>
          <author>Someone</author>
          <aka>Alternate Name</aka>
          <capo print="false">3</capo>
          <time_sig>3/4</time_sig>
          <user1>A production note</user1>
          <lyrics>
        [V1]
         Line one of the verse
        </lyrics>
        </song>
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rt_opensong")
        try xml.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await OpenSongImporter().parse(fileURL: url)
        #expect(result.titles == ["Alternate Name"])
        let version = try #require(result.versions.first)
        #expect(version.capo == 3)
        #expect(version.timeSignature == "3/4")
        #expect(version.notes.contains("A production note"))
    }
}

// MARK: - Bible Import Result Validation Tests

@MainActor struct BibleImportResultTests {
    @Test func verseRangeFormatting() {
        let result = BibleImportResult(
            moduleName: "Test",
            abbreviation: "TST",
            language: "en",
            description: "",
            books: [
                BibleImportBook(
                    name: "John",
                    bookNumber: 43,
                    testament: "NT",
                    chapters: [
                        BibleImportChapter(
                            chapterNumber: 3,
                            verses: [
                                BibleImportVerse(verseNumber: 16, text: "For God so loved the world.")
                            ]
                        )
                    ]
                )
            ]
        )

        #expect(result.books[0].chapters[0].verses[0].verseNumber == 16)
        #expect(result.books[0].chapters[0].verses[0].text.contains("loved"))
    }
}

// MARK: - Color Extension Tests

@MainActor struct ColorExtensionTests {
    @Test func hexToColor6Digit() {
        let color = Color(hex: "FF0000")
        #expect(color != nil)
    }

    @Test func hexToColor8Digit() {
        let color = Color(hex: "FF000080")
        #expect(color != nil)
    }

    @Test func hexToColorWithHash() {
        let color = Color(hex: "#00FF00")
        #expect(color != nil)
    }

    @Test func invalidHex() {
        let color = Color(hex: "XYZ")
        #expect(color == nil)
    }

    @Test func colorRoundTrip() {
        let original = Color(hex: "FF8040")!
        let hex = original.toHex()
        #expect(hex.count == 6)
    }
}

// MARK: - LiveContent Tests

@MainActor struct LiveContentTests {
    @Test func itSaysWhatItIsAndWhatItSays() {
        let slide = PresentationManager.SlideValues(mainText: "Amazing grace", reference: "Amazing Grace", subtitle: "Verse 1")
        let content = LiveContent(.song(id: nil, version: nil), slide)
        #expect(content.contentType == .song)
        #expect(content.isLive)
        #expect(content.mainText == "Amazing grace")
        #expect(content.reference == "Amazing Grace")
        #expect(content.subtitle == "Verse 1")
        #expect(LiveContent(.document(URL(filePath: "/tmp/a.pdf"), page: 0, count: 2), slide).contentType == .media)
    }

    @Test func withoutASourceNothingIsLive() {
        #expect(!LiveContent().isLive)
        #expect(LiveContent().contentType == .blank)
        #expect(LiveContent().mainText.isEmpty)
    }
}

// MARK: - ZIP / PPTX Importer Tests

@MainActor struct PPTXImporterTests {
    /// Builds a minimal valid ZIP in memory (stored or deflated entries).
    private func makeZip(entries: [(name: String, data: Data, deflate: Bool)]) -> Data {
        var out = Data()
        var central = Data()
        var offsets: [Int] = []

        func u16(_ v: Int) -> Data { Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]) }
        func u32(_ v: Int) -> Data {
            Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)])
        }

        for entry in entries {
            offsets.append(out.count)
            let nameData = entry.name.data(using: .utf8)!
            let payload: Data
            let method: Int
            if entry.deflate {
                payload = rawDeflate(entry.data)
                method = 8
            } else {
                payload = entry.data
                method = 0
            }
            // Local header
            out.append(u32(0x04034b50))
            out.append(u16(20)); out.append(u16(0)); out.append(u16(method))
            out.append(u16(0)); out.append(u16(0))      // time, date
            out.append(u32(0))                           // crc (unchecked by reader)
            out.append(u32(payload.count))
            out.append(u32(entry.data.count))
            out.append(u16(nameData.count)); out.append(u16(0))
            out.append(nameData)
            out.append(payload)
        }
        let cdStart = out.count
        for (i, entry) in entries.enumerated() {
            let nameData = entry.name.data(using: .utf8)!
            let payload = entry.deflate ? rawDeflate(entry.data) : entry.data
            central.append(u32(0x02014b50))
            central.append(u16(20)); central.append(u16(20)); central.append(u16(0))
            central.append(u16(entry.deflate ? 8 : 0))
            central.append(u16(0)); central.append(u16(0))   // time, date
            central.append(u32(0))                            // crc
            central.append(u32(payload.count))
            central.append(u32(entry.data.count))
            central.append(u16(nameData.count)); central.append(u16(0)); central.append(u16(0))
            central.append(u16(0)); central.append(u16(0))   // disk, internal attrs
            central.append(u32(0))                            // external attrs
            central.append(u32(offsets[i]))
            central.append(nameData)
        }
        out.append(central)
        // EOCD
        out.append(u32(0x06054b50))
        out.append(u16(0)); out.append(u16(0))
        out.append(u16(entries.count)); out.append(u16(entries.count))
        out.append(u32(out.count - cdStart - 4 - 12)) // cd size (not validated by reader)
        out.append(u32(cdStart))
        out.append(u16(0))
        return out
    }

    private func rawDeflate(_ data: Data) -> Data {
        var output = Data(count: data.count + 256)
        let written = output.withUnsafeMutableBytes { dst -> Int in
            data.withUnsafeBytes { src -> Int in
                compression_encode_buffer(
                    dst.bindMemory(to: UInt8.self).baseAddress!, data.count + 256,
                    src.bindMemory(to: UInt8.self).baseAddress!, data.count,
                    nil, COMPRESSION_ZLIB
                )
            }
        }
        return output.prefix(written)
    }

    private func slideXML(title: String?, body: String) -> String {
        let titleShape = title.map {
            """
            <p:sp><p:nvSpPr><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
            <p:txBody><a:p><a:r><a:t>\($0)</a:t></a:r></a:p></p:txBody></p:sp>
            """
        } ?? ""
        return """
        <?xml version="1.0"?>
        <p:sld xmlns:p="urn:p" xmlns:a="urn:a"><p:cSld><p:spTree>
        \(titleShape)
        <p:sp><p:nvSpPr><p:nvPr><p:ph type="body"/></p:nvPr></p:nvSpPr>
        <p:txBody><a:p><a:r><a:t>\(body)</a:t></a:r></a:p></p:txBody></p:sp>
        </p:spTree></p:cSld></p:sld>
        """
    }

    @Test func zipReaderExtractsStoredAndDeflated() throws {
        let storedContent = Data("hello stored".utf8)
        let deflatedContent = Data(String(repeating: "verse text ", count: 50).utf8)
        let zip = makeZip(entries: [
            ("a.txt", storedContent, false),
            ("b.txt", deflatedContent, true),
        ])

        let reader = try ZipArchiveReader(data: zip)
        #expect(reader.entries.count == 2)
        #expect(try reader.extract(reader.entry(named: "a.txt")!) == storedContent)
        #expect(try reader.extract(reader.entry(named: "b.txt")!) == deflatedContent)
    }

    @Test func importsPPTXWithoutSpawningProcesses() async throws {
        // A real (minimal) pptx: deflated slide XMLs + core metadata
        let zip = makeZip(entries: [
            // A Title property left over from the template the deck was copied
            // from: the file name names the song.
            ("docProps/core.xml", Data("<cp><dc:title>Model săptămâna trecută</dc:title></cp>".utf8), true),
            ("ppt/slides/slide1.xml", Data(slideXML(title: "Chorus", body: "La la la").utf8), true),
            ("ppt/slides/slide2.xml", Data(slideXML(title: nil, body: "Strofa a doua").utf8), false),
            ("ppt/slides/_rels/slide1.xml.rels", Data("<rels/>".utf8), false),
        ])

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("Cântec Test.pptx")
        try zip.write(to: url)
        defer { try? FileManager.default.removeItem(at: dir) }

        let result = try await PowerPointSongImporter().parse(fileURL: url)
        #expect(result.title == "Cântec Test")
        #expect(result.verses.count == 2)
        #expect(result.verses[0].verseType == "chorus")
        #expect(result.verses[0].text.contains("La la la"))
        #expect(result.verses[1].text.contains("Strofa a doua"))

        // The number of the song left out, its dash kept.
        let dashed = dir.appendingPathComponent("- Rămâi cu noi.pptx")
        try zip.write(to: dashed)
        #expect(try await PowerPointSongImporter().parse(fileURL: dashed).title == "Rămâi cu noi")
    }

    @Test func powerPointDedupsRepeatedChorusIntoArrangement() async throws {
        // V1, Chorus, V2, Chorus(identical) → 3 unique sections, 4-step arrangement.
        let chorus = "Slăvit să fie Domnul"
        let zip = makeZip(entries: [
            ("docProps/core.xml", Data("<cp><dc:title>Test Dedup</dc:title></cp>".utf8), true),
            ("ppt/slides/slide1.xml", Data(slideXML(title: nil, body: "Strofa unu aici").utf8), true),
            ("ppt/slides/slide2.xml", Data(slideXML(title: nil, body: chorus).utf8), true),
            ("ppt/slides/slide3.xml", Data(slideXML(title: nil, body: "Strofa doi aici").utf8), true),
            ("ppt/slides/slide4.xml", Data(slideXML(title: nil, body: chorus).utf8), true),
        ])
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dedup-\(UUID().uuidString).pptx")
        try zip.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = try await PowerPointSongImporter().parse(fileURL: url)
        let version = try #require(result.versions.first)
        #expect(version.sections.count == 3)                 // chorus stored once
        #expect(version.arrangement.count == 4)              // but played 4 times
        #expect(version.sections.contains { $0.type == "chorus" })  // repeated slide → chorus
    }
}

// MARK: - Batch Song Import Tests

@MainActor struct SongBatchImportTests {
    private func makeInMemoryContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    @Test func importsMixOfFilesAndReportsFailures() async throws {
        let context = try makeInMemoryContext()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("songs-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        // A valid OpenSong file
        let openSong = dir.appendingPathComponent("Cantec.xml")
        try """
        <song><title>Cântec Bun</title><lyrics>[V1]
        Prima strofă</lyrics></song>
        """.data(using: .utf8)!.write(to: openSong)

        // An unknown file type
        let junk = dir.appendingPathComponent("nota.rtf")
        try Data("junk".utf8).write(to: junk)

        let result = await ImportService.importSongItems(
            urls: [openSong, junk],
            collectionName: "Test Batch",
            modelContext: context
        )

        #expect(result.importedTitles.count == 1)
        #expect(result.importedTitles.first == "Cântec Bun")
        #expect(result.failures.count == 1)
        #expect(result.failures.first?.file == "nota.rtf")
        #expect(result.collection?.songs.count == 1)
    }

    @Test func importsDirectoryWithAutoDetection() async throws {
        let context = try makeInMemoryContext()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("songdir-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        try """
        <song><title>Unu</title><lyrics>[V1]
        La la</lyrics></song>
        """.data(using: .utf8)!.write(to: dir.appendingPathComponent("a.xml"))
        try """
        <song><title>Doi</title><lyrics>[V1]
        Lo lo</lyrics></song>
        """.data(using: .utf8)!.write(to: dir.appendingPathComponent("b.xml"))

        // Pass the DIRECTORY itself — files are discovered + auto-detected
        let result = await ImportService.importSongItems(
            urls: [dir],
            collectionName: "Director",
            modelContext: context
        )

        #expect(result.importedTitles.sorted() == ["Doi", "Unu"])
        #expect(result.failures.isEmpty)
    }

    @Test func importsMultiSongBundleAsSeparateSongs() async throws {
        let context = try makeInMemoryContext()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("bundle-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        func song(_ title: String, _ line: String) -> [String: Any] {
            ["title": title, "language": "ro", "versions": [[
                "name": "Original",
                "sections": [["id": "v1", "type": "verse", "label": "Strofă 1", "order": 0,
                              "lines": [["text": line]]]]
            ]]]
        }

        // A per-letter bundle: one file, many songs (ResurseCrestine userscript shape).
        let bundle: [String: Any] = [
            "schemaVersion": "1.0.0", "format": "TopPresenter Song",
            "songs": [song("Cântec Unu", "Linia unu"),
                      song("Cântec Doi", "Linia doi"),
                      song("Cântec Trei", "Linia trei")]
        ]
        let bundleURL = dir.appendingPathComponent("litera-c.tpsongcollection")
        try JSONSerialization.data(withJSONObject: bundle, options: .prettyPrinted).write(to: bundleURL)

        // A single-song doc still yields exactly one song.
        let single: [String: Any] = [
            "schemaVersion": "1.0.0", "format": "TopPresenter Song",
            "song": song("Singur", "O linie")
        ]
        let singleURL = dir.appendingPathComponent("singur.tpsong")
        try JSONSerialization.data(withJSONObject: single, options: .prettyPrinted).write(to: singleURL)

        let result = await ImportService.importSongItems(
            urls: [bundleURL, singleURL],
            collectionName: "Bundle Test",
            modelContext: context,
            duplicateResolution: .keepBoth
        )

        #expect(result.failures.isEmpty)
        #expect(result.importedTitles.sorted() == ["Cântec Doi", "Cântec Trei", "Cântec Unu", "Singur"])
        #expect(result.collection?.songs.count == 4)
    }
}
