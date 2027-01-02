//
//  DeckSongTests.swift
//  TopPresenterTests
//
//  What is read as a song from the slides of a presentation, and the marks
//  songbooks write for what is sung again.
//

import CoreGraphics
import Foundation
import Testing
@testable import TopPresenter

@Suite("PowerPoint files — read as a song")
struct DeckSongTests {
    /// Each slide: its boxes from the top, each with its lines.
    private func deck(_ slides: [[[String]]], title: String = "") -> Deck {
        Deck(slides: slides.map { boxes in
            DeckSlide(shapes: boxes.enumerated().map { place, lines in
                var text = DeckText()
                text.paragraphs = lines.map { DeckParagraph(runs: [DeckRun(text: $0)]) }
                return DeckShape(id: place + 1, role: .words, frame: CGRect(x: 40, y: 20 + 120 * Double(place), width: 880, height: 100), text: text)
            })
        }, title: title)
    }

    private func song(_ slides: [[[String]]], file: String = "Cântec") throws -> SongImportResult {
        try #require(SlideDeckSong.result(fileName: file, deck: deck(slides)))
    }

    private func parts(_ song: SongImportResult) -> [String] { song.versions.first?.sections.map(\.sectionKey) ?? [] }
    private func words(_ song: SongImportResult) -> [String] { song.versions.first?.sections.map { $0.lines.map(\.text).joined(separator: "|") } ?? [] }

    @Test func blankLinesStandBetweenVerses() throws {
        let read = try song([[["1. Prima strofă", "are două rânduri", "", "2. A doua strofă", "tot două rânduri"]]])
        #expect(parts(read) == ["v1", "v2"])
        #expect(words(read) == ["Prima strofă|are două rânduri", "A doua strofă|tot două rânduri"])
    }

    /// Where every line has a blank one after it, those are only space.
    @Test func aBlankLineAfterEveryLineIsOnlySpace() throws {
        let read = try song([[["Rândul unu", "", "Rândul doi", "", "Rândul trei"]]])
        #expect(words(read) == ["Rândul unu|Rândul doi|Rândul trei"])
    }

    @Test func aChorusMayStartInTheMiddleOfABox() throws {
        let read = try song([[["1. Prima strofă", "are două rânduri", "R: Acesta-i refrenul", "și se cântă des"]], [["2. A doua strofă", "tot două rânduri"]]])
        #expect(parts(read) == ["v1", "c", "v2"])
        #expect(words(read)[1] == "Acesta-i refrenul|și se cântă des")
    }

    @Test func halvesOfAVerseKeepItsNumber() throws {
        let read = try song([
            [["Prima strofă", "începe aici"], ["1A/2"]], [["și se termină", "pe alt slide"], ["1B/2"]],
            [["A doua strofă", "începe aici"], ["2A/2"]], [["și ea se termină", "pe alt slide"], ["2B/2"]],
        ])
        #expect(parts(read) == ["v1", "v1b", "v2", "v2b"])
    }

    /// More than one slide of it: a part of its own beside the first.
    @Test func whatFollowsAVerseOnSeveralSlidesIsItsSecondPart() throws {
        let read = try song([
            [["1. Prima strofă", "începe aici"]], [["merge mai departe", "pe al doilea slide"]], [["și se termină", "pe al treilea"]],
            [["2. A doua strofă", "este scurtă"]],
        ])
        #expect(parts(read) == ["v1", "v1b", "v1c", "v2"])
    }

    @Test func aSlideThatSaysRefrainAsksForItAgain() throws {
        let read = try song([[["1. Prima strofă", "are două rânduri"]], [["Refren:", "Acesta-i refrenul", "și se cântă des"]], [["2. A doua strofă", "tot două rânduri"]], [["Refren"]]])
        #expect(parts(read) == ["v1", "c", "v2"])
        #expect(read.versions.first?.arrangement == ["v1", "c", "v2", "c"])
    }

    @Test func theNumberInTheBookIsNoVerse() throws {
        let read = try song([[["Nr. 84"], ["1. Prima strofă", "are două rânduri"]], [["Nr. 84"], ["2. A doua strofă", "tot două rânduri"]]])
        #expect(read.songNumber == "84")
        #expect(parts(read) == ["v1", "v2"])
        #expect(!words(read).joined().contains("84"))

        let named = try song([[["251"], ["Prima strofă", "are două rânduri"]], [["251"], ["A doua strofă", "tot două rânduri"]]], file: "251 Unde, Doamne")
        #expect(named.title == "Unde, Doamne" && named.songNumber == "251")
        #expect(parts(named) == ["v1", "v2"])
    }

    /// Files are named without the signs over letters.
    @Test func theTitleIsWrittenAsTheWordsHaveIt() throws {
        let read = try song([[["Cât de scurtă e viața", "pe acest pământ"]]], file: "Cat De scurta e viata_v2")
        #expect(read.title == "Cât De scurtă e viața")
    }

    @Test func addressesAndPlacesOfASlideAreNoLyrics() throws {
        let read = try song([[["Prima strofă", "are două rânduri"], ["www.exemplu.ro"], ["1 / 2"]], [["A doua strofă", "tot două rânduri"], ["www.exemplu.ro"], ["2 / 2"]]])
        #expect(words(read) == ["Prima strofă|are două rânduri", "A doua strofă|tot două rânduri"])
    }

    @Test func aStanzaBetweenMarksIsSungAsOftenAsTheySay() throws {
        let read = try song([[["/: Prima strofă", "se cântă de trei ori :/ x3"]], [["A doua strofă", "o singură dată"]]])
        #expect(words(read)[0] == "Prima strofă|se cântă de trei ori")
        #expect(read.versions.first?.sections.map(\.repeatCount) == [3, 1])
    }

    // MARK: "/: … :/"

    /// "words|words ×2"
    private func repeats(_ lines: String...) -> String {
        let read = SongRepeats.read(lines.flatMap { $0.split(separator: "|", omittingEmptySubsequences: false) }.map { SongLine(text: String($0)) })
        return read.lines.map(\.text).joined(separator: "|") + " ×\(read.times)"
    }

    @Test func marksAroundAllOfAStanzaAreItsCount() {
        #expect(repeats("/: Slavă Lui", "în veci :/") == "Slavă Lui|în veci ×2")
        #expect(SongRepeats.read([SongLine(text: "|: Slavă Lui"), SongLine(text: "în veci :| (4x)")]).times == 4)
        #expect(repeats("Slavă Lui", "în veci : /") == "Slavă Lui|în veci :/ ×1", "closed and opened nowhere: nobody knows from where")
        #expect(repeats("Slavă Lui :/") == "Slavă Lui ×2")
        #expect(repeats("/: Slavă Lui", "în veci") == "Slavă Lui|în veci ×2", "opened and never closed: to the end")
        #expect(repeats("Slavă Lui", "în veci", "bis") == "Slavă Lui|în veci ×2")
    }

    /// As a repeat of the whole stanza the rest would be sung twice too.
    @Test func marksAroundSomeLinesStayInTheWords() {
        #expect(repeats("Primul rând", "//: Slavă Lui ://") == "Primul rând|/: Slavă Lui :/ ×1")
        #expect(repeats("Primul rând", "Slavă Lui") == "Primul rând|Slavă Lui ×1")
    }

    /// As in scrapers/test/rules.test.mjs.
    @Test(arguments: ["/ Un rând|alt rând /", "/Un rând|alt rând /:", "/: Un rând|alt rând:  /", ". /: Un rând|alt rând :/", "//: Un rând|alt rând ://", "/; Un rând|alt rând ;/",
                      "%Un rând|alt rând%", "\\: Un rând|alt rând :\\", ":/ Un rând|alt rând /:", "[: Un rând|alt rând :]", "/:|Un rând|alt rând|:/", "/: Un rând|alt rând / :/", "Un rând|alt rând   x2"])
    func marksAsPeopleWriteThem(_ written: String) {
        #expect(repeats(written) == "Un rând|alt rând ×2")
    }

    @Test(arguments: [("Un rând|/ alt rând / x3", "Un rând|/: alt rând :/ x3 ×1"), ("El zice: /: Vino :/", "El zice: /: Vino :/ ×1"), ("Un rând|alt rând. /X3", "Un rând|alt rând. ×3"),
                      ("Un rând :/|alt rând", "Un rând :/|alt rând ×1"), ("3x /: cu tine :/ Isuse|mereu", "/: cu tine :/ x3 Isuse|mereu ×1"), ("/: Unu :/: doi :/|trei", "/: Unu :/ /: doi :/|trei ×1"),
                      ("Unu|/: doi|/: trei :/:/", "Unu|/: doi|/: trei :/ :/ ×1"), ("Un rând (de 3x)|alt rând", "/: Un rând :/ x3|alt rând ×1"), ("Un rând (bis × 4)", "Un rând ×4"), ("Unu. - x2|doi", "/: Unu. :/|doi ×1"),
                      ("/: Un rând x3|alt rând :/", "/: Un rând :/ x3|alt rând ×2"), ("/: Un rând :/ x2|alt rând", "/: Un rând :/|alt rând ×1"), ("Un rând x3|alt rând|x2", "/: Un rând :/ x3|alt rând ×2"),
                      ("Un rând|alt rând:  /", "Un rând|alt rând:/ ×1"), ("/: Un rând|/: alt rând ://", "/: Un rând|/: alt rând :/ ×1"), ("(Un rând|alt rând) x3|Amin", "/: Un rând|alt rând :/ x3|Amin ×1"), ("(Un rând|/: alt rând!) :/ x3", "Un rând|alt rând! ×3"), ("Un rând|alt rând|(Repeat x 5)", "Un rând|alt rând ×5"),
                      ("Un rând|alt rând|/: (Repeat :/ x5", "Un rând|alt rând ×5"), ("/: Un rând (bis :/ x3|alt rând", "/: Un rând :/ x3|alt rând ×1"), ("/: Un rând (o, da) :/|alt rând", "/: Un rând (o, da) :/|alt rând ×1"),
                      // The count at both ends.
                      ("Unu|X2/ Un rând,|alt rând. /x2", "Unu|/: Un rând,|alt rând. :/ ×1"), ("Unu|x2/ Un rând|alt rând. /", "Unu|/: Un rând|alt rând. :/ ×1"), ("X3/ Un rând|alt rând/X3", "Un rând|alt rând ×3"),
                      ("/4X/ Un rând|alt rând!/4x/", "Un rând|alt rând! ×4"), ("Unu|R; /Un rând|alt rând / X2", "Unu|R; /Un rând|alt rând / X2 ×1"), ("Unu|un rând/2|Alt rând, alt rând / x2", "Unu|un rând/2|/: Alt rând, alt rând :/ ×1"),
                      // Round brackets as marks.
                      ("(: Un rând, doi!:)|(: Alt rând|trei!:)", "/: Un rând, doi! :/|/: Alt rând|trei! :/ ×1"), ("Unu|(: Un rând|alt rând: ) x2", "Unu|/: Un rând|alt rând :/ ×1"), ("(: Un rând|/: alt rând: ) :/", "Un rând|alt rând ×2"),
                      ("Unu|/: Un rând.:) :/", "Unu|/: Un rând. :/ ×1"), ("(: Un rând,)|(: Alt rând:)", "/: Un rând, :/|/: Alt rând :/ ×1"), ("/: Un rând|(alt rând,|alt rând) :/|trei", "/: Un rând|(alt rând,|alt rând) :/|trei ×1"),
                      ("Unu|/: Un rând|alt rând:)|trei", "Unu|/: Un rând|alt rând :/|trei ×1"), ("x3/ Un rând|alt rând x3/|trei", "/: Un rând|alt rând :/ x3|trei ×1"),
                      ("Unu|×2/ Un rând,|/: alt rând. / :/", "Unu|/: Un rând,|alt rând. :/ ×1"),
                      // The same two lines a stanza further on: the count is of its line.
                      ("Unu|doi x3|trei|Unu|doi x3|trei", "Unu|/: doi :/ x3|trei|Unu|/: doi :/ x3|trei ×1"), ("Unu|doi 3x|Unu|doi|trei", "Unu|/: doi :/ x3|Unu|doi|trei ×1"),
                      // Beside other marks.
                      ("Zid înalt|la oraș 3x|/: Zid înalt|la oraș,|a căzut. :/", "Zid înalt|la oraș 3x|/: Zid înalt|la oraș,|a căzut. :/ ×1"), ("/: Un rând :/|alt rând, toți      x2|trei", "/: Un rând :/|alt rând, toți      x2|trei ×1"),
                      ("Un rând  x 2|Alt rând  x 2: /", "/: Un rând :/|/: Alt rând :/ ×1"), ("(Un rând|alt rând) x3|Trei patru! x2", "/: Un rând|alt rând :/ x3|/: Trei patru! :/ ×1")])
    func howOftenSomeLinesAreSung(_ written: String, _ expected: String) {
        #expect(repeats(written) == expected)
    }

    /// Bars, chords, an address, a slash between words, and counts of a word.
    @Test(arguments: ["/ Un rând|alt rând", "Un rând / alt rând", "Un rând /|alt rând", "Un rând 1/2|alt rând", "/: G D Bm A :/", "https://a.ro/b: /c|Un rând", "Ava 3x Tu ești Tatăl 8x", "N-a putut (nu x3),|cuiul", "/: :/", "R: \\", "Lasă o notă :)|alt rând", "(: Un rând|alt rând"])
    func whatIsNoRepeatStays(_ written: String) {
        #expect(repeats(written) == written + " ×1")
    }

    @Test func barsAreNoRepeat() {
        let bars = SongLine(text: "| / / / | / / / |"), read = SongRepeats.read([bars, SongLine(text: "|: D / / / :|")])
        #expect(read.lines.map(\.text) == ["| / / / | / / / |", "|: D / / / :|"] && read.times == 1)
    }

    /// Opened in one part and closed in the next: each was sung twice before
    /// the other began.
    @Test func aRepeatOverTwoPartsStaysInTheWords() {
        let read = SongRepeats.read([["//: Aleluia"], ["în veci: //"], ["/: Amin :/"]].map { $0.map { SongLine(text: $0) } })
        #expect(read.map { $0.lines.map(\.text) } == [["/: Aleluia"], ["în veci:/"], ["Amin"]])
        #expect(read.map(\.times) == [1, 1, 2])
        // One in between says nothing of it.
        let over = SongRepeats.read([["/: Aleluia"], ["Amin"], ["în veci :/"]].map { $0.map { SongLine(text: $0) } })
        #expect(over.map { $0.lines.map(\.text) } == [["/: Aleluia"], ["Amin"], ["în veci :/"]])
        #expect(over.map(\.times) == [1, 1, 1])
    }

    /// The part has its count from somewhere else, and its last line says it again.
    @Test func aCountThatIsThereAlreadyIsNotSaidTwice() {
        func read(_ lines: [String], _ count: Int) -> String {
            let read = SongRepeats.read([lines.map { SongLine(text: $0) }], counts: [count])[0]
            return read.lines.map(\.text).joined(separator: "|") + " ×\(read.times)"
        }
        #expect(read(["Un rând", "alt rând x2"], 2) == "Un rând|alt rând ×2")
        #expect(read(["Un rând", "alt rând x2"], 1) == "Un rând|/: alt rând :/ ×1")
        #expect(read(["Un rând", "alt rând   x2"], 1) == "Un rând|alt rând ×2")
        #expect(read(["Un rând", "alt rând   x3"], 2) == "Un rând|alt rând   x3 ×2", "of the stanza or of its last line")
        #expect(read(["/: Un rând", "alt rând :/"], 3) == "Un rând|alt rând ×3")
        #expect(read(["Un rând", "alt rând"], 4) == "Un rând|alt rând ×4")
    }

    /// The chords stay over their letters when a mark before them goes.
    @Test func chordsKeepTheirLetters() {
        let read = SongRepeats.read([SongLine(text: "/: Slavă Lui :/", chords: [.init(sym: "G", pos: 3), .init(sym: "D", pos: 9)])])
        #expect(read.lines.map(\.text) == ["Slavă Lui"] && read.times == 2)
        #expect(read.lines.first?.chords.map(\.pos) == [0, 6])
        // And when one behind them is written another way.
        let closed = SongRepeats.read([SongLine(text: "/: Te laud"), SongLine(text: "Mântuitor:\\", chords: [.init(sym: "D", pos: 4)]), SongLine(text: "Amin")])
        #expect(closed.lines.map(\.text) == ["/: Te laud", "Mântuitor :/", "Amin"] && closed.lines[1].chords.map(\.pos) == [4])
        // Slashes are paired over words with chords too.
        let bare = SongRepeats.read([SongLine(text: "// Te laud", chords: [.init(sym: "G", pos: 3)]), SongLine(text: "Mântuitor // x3", chords: [.init(sym: "D", pos: 4)])])
        #expect(bare.lines.map(\.text) == ["Te laud", "Mântuitor"] && bare.times == 3 && bare.lines.map { $0.chords.map(\.pos) } == [[0], [4]])
    }
}

@MainActor
@Suite("PowerPoint files — without their list of slides")
struct LooseSlideTests {
    /// Written by a program that left it out: the slides are taken by their names.
    @Test func slidesAreReadInTheOrderOfTheirNumbers() throws {
        func slide(_ words: String) -> Data {
            Data(#"<p:sld xmlns:a="a" xmlns:p="p"><p:cSld><p:spTree><p:sp><p:nvSpPr><p:cNvPr id="2" name="x"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr/><p:txBody><a:bodyPr/><a:p><a:r><a:t>\#(words)</a:t></a:r></a:p></p:txBody></p:sp></p:spTree></p:cSld></p:sld>"#.utf8)
        }
        let zip = PPTXImporterTests().makeZip(entries: [
            ("ppt/slides/slide10.xml", slide("zece"), false), ("ppt/slides/slide2.xml", slide("doi"), true), ("ppt/slides/slide1.xml", slide("unu"), true),
        ])
        let deck = try OpenXMLDeck.read(zip)
        #expect(deck.slides.map { $0.shapes.compactMap(\.text).flatMap(\.lines).joined() } == ["unu", "doi", "zece"])
    }
}
