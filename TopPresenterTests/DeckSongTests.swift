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
        let read = SongRepeats.read(lines.map { SongLine(text: $0) })
        return read.lines.map(\.text).joined(separator: "|") + " ×\(read.times)"
    }

    @Test func marksAroundAllOfAStanzaAreItsCount() {
        #expect(repeats("/: Slavă Lui", "în veci :/") == "Slavă Lui|în veci ×2")
        #expect(repeats("|: Slavă Lui", "în veci :| (4x)") == "Slavă Lui|în veci ×4")
        #expect(repeats("Slavă Lui", "în veci :/") == "Slavă Lui|în veci ×2", "closed and opened nowhere: from the beginning")
        #expect(repeats("/: Slavă Lui", "în veci") == "Slavă Lui|în veci ×2", "opened and never closed: to the end")
        #expect(repeats("Slavă Lui", "în veci", "bis") == "Slavă Lui|în veci ×2")
    }

    /// As a repeat of the whole stanza the rest would be sung twice too.
    @Test func marksAroundSomeLinesStayInTheWords() {
        #expect(repeats("Primul rând", "//: Slavă Lui ://") == "Primul rând|/: Slavă Lui :/ ×1")
        #expect(repeats("Primul rând", "Slavă Lui") == "Primul rând|Slavă Lui ×1")
    }

    /// The chords stay over their letters when a mark before them goes.
    @Test func chordsKeepTheirLetters() {
        let read = SongRepeats.read([SongLine(text: "/: Slavă Lui :/", chords: [.init(sym: "G", pos: 3), .init(sym: "D", pos: 9)])])
        #expect(read.lines.map(\.text) == ["Slavă Lui"] && read.times == 2)
        #expect(read.lines.first?.chords.map(\.pos) == [0, 6])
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
