//
//  UnsungLineTests.swift
//  TopPresenterTests
//
//  Chords, names of parts, credits and the numbers of a slide that stand among
//  the words of a song: in a file, and in a library that has them already.
//

import Foundation
import SwiftData
import Synchronization
import Testing
@testable import TopPresenter

private typealias Version = SongRecord.Version

private func version(_ parts: [(key: String, label: String, lines: [String])], order: [String] = []) -> Version {
    Version(arrangement: order, sections: parts.map { part in
        SongRecord.Section(key: part.key, type: part.key.hasPrefix("c") ? "chorus" : "verse", label: part.label, repeatCount: 1, lines: part.lines.map { SongLine(text: $0) })
    })
}
/// nil when nothing is taken out.
private func tidied(_ version: Version, title: String = "x", isDeck: Bool = false) -> Version? {
    var version = version
    return version.takeOutWhatIsNotSung(title: title, isDeck: isDeck) ? version : nil
}
/// "G@0 D@8|Words of the line" for each line.
private func shown(_ lines: [SongLine]) -> [String] {
    lines.map { line in (line.chords.isEmpty ? "" : line.chords.map { "\($0.sym)@\($0.pos)" }.joined(separator: " ") + "|") + line.text }
}

@MainActor @Suite("Lines that are not sung")
struct UnsungLineTests {
    private func read(_ lines: String...) -> ChordSheet { ChordSheet([lines.map { SongLine(text: $0) }]) }

    /// The setting for repeats had nothing to say about a song with its marks in
    /// the words, and the number and the name stood behind them.
    @Test func repeatMarksAreCounted() throws {
        let song = try #require(tidied(version([("v1", "1", ["/: 1. Un rând", "alt rând :/"]), ("v2", "2", ["Refren: /: Toți cântă", "mereu :/ x3"]), ("v3", "3", ["2. Alt rând x2", "și încă unul"])])))
        #expect(song.sections.map(\.repeatCount) == [2, 3, 1])
        #expect(song.sections.map { $0.lines.map(\.text) } == [["Un rând", "alt rând"], ["Toți cântă", "mereu"], ["/: Alt rând :/", "și încă unul"]])
        #expect(song.sections[1].type == "chorus")
        var again = song
        let isChanged = again.takeOutWhatIsNotSung(title: "x", isDeck: false)
        #expect(!isChanged)
    }

    /// What the file asks for later is divided by what the marks in the words say.
    @Test func aChorusWithMarksIsNotCountedTwice() throws {
        func song(_ times: String) throws -> SongRecord.Version {
            try #require(tidied(version([("v1", "1", ["Te laud, Isus", "în veci"]), ("v2", "2", ["Refren:", "/: Aleluia, slavă", "Domnul meu :/"]), ("v3", "3", ["Mare ești Tu", "și bun"]), ("v4", "4", ["Refren \(times)"])])))
        }
        for (times, last) in [("x2", 1), ("x4", 2), ("x3", 2)] {
            let song = try song(times), chorus = try #require(song.sections.first { $0.type == "chorus" })
            #expect(chorus.repeatCount == 2 && chorus.lines.map(\.text) == ["Aleluia, slavă", "Domnul meu"])
            #expect(song.arrangement.count(where: { $0 == chorus.key }) == 1 + last, "\(times)")
        }
    }

    /// The count is written in another way as it is read: the second slide of
    /// the same words was another stanza then.
    @Test func aStanzaOnTwoSlidesIsOne() throws {
        let words = ["E viu", "Un rând mare", "/: alt rând mare :/ (3x)", "2", "519"]
        let song = try #require(tidied(version([("v1", "1", ["E viu", "Primul rând", "și altul", "1", "519"]), ("v2", "2", words), ("v3", "3", words)]), title: "519 E viu", isDeck: true))
        #expect(song.sections.map { $0.lines.map(\.text) } == [["Primul rând", "și altul"], ["Un rând mare", "/: alt rând mare :/ x3"]])
        #expect(song.arrangement.isEmpty)
    }

    @Test func repeatMarksWithATranslationStay() {
        var song = version([("v1", "1", ["/: Un rând :/"])])
        song.sections[0].lines[0].translations = ["en": "/: A line :/"]
        let isChanged = song.takeOutWhatIsNotSung(title: "x", isDeck: false)
        #expect(!isChanged)
    }

    @Test func chordsGoOverTheWordsUnderThem() {
        let sheet = read("  G       D", "Mare ești Tu", "Am", "  Doamne", "Fără acorduri")
        #expect(shown(sheet.sections[0]) == ["G@2 D@10|Mare ești Tu", "Am@0|Doamne", "Fără acorduri"])
        #expect(sheet.isChanged && sheet.remarks.isEmpty)
        #expect(shown(read("(Em) (C)", "Sfânt", "[D]", "Slavă").sections[0]) == ["Em@1 C@5|Sfânt", "D@1|Slavă"], "in brackets, and not behind the last letter")
        #expect(shown(read("Do  Sol7", "Cântăm", "Lam  Fa", "iar").sections[0]) == ["C@0 G7@4|Cântăm", "Am@0 F@3|iar"], "as they are sung")
    }

    /// Alone, one letter is a word.
    @Test func wordsStayWords() {
        for lines in [["Amin", "Amin, Amin"], ["A", "E o zi"], ["Do", "you know"], ["A B C D", "Să învățăm literele"], ["Am"], ["La", "la la la"]] {
            let parts = [lines.map { SongLine(text: $0) }], sheet = ChordSheet(parts)
            #expect(!sheet.isChanged, "\(lines)")
        }
        // In a song with chords it is one of them; "Amin" is not.
        #expect(shown(read("G D Em", "Unu", "A", "Doi", "Amin").sections[0]) == ["G@0 D@2 Em@3|Unu", "A@0|Doi", "Amin"])
        let own = SongLine(text: "G", translations: ["en": "G"])
        #expect(!ChordSheet([[own, SongLine(text: "Unu")]]).isChanged, "a line with a translation is a line")
    }

    /// Small letters are minor chords, where the song has others.
    @Test func smallLettersAreMinorChords() {
        #expect(shown(read("G D Em", "Unu", "a", "Doi", "d  g", "Trei").sections[0]) == ["G@0 D@2 Em@3|Unu", "Am@0|Doi", "Dm@0 Gm@3|Trei"])
        #expect(!read("Unu", "a", "Doi").isChanged)
        #expect(shown(read("Do Sol Fa", "Unu doi trei", "Sol La", "Patru cinci", "mim lam", "Șase").sections[0]).map { $0.prefix { $0 != "|" } } == ["C@0 G@3 F@7", "G@0 A@4", "Em@0 Am@4"])
        // "B:" says who sings.
        #expect(read("G D Em", "Unu", "B:", "Doi").sections[0].flatMap(\.chords).map(\.sym) == ["G", "D", "Em"])
        #expect(read("G D Em", "Unu", "| Am / N.C. |", "Doi").sections[0].flatMap(\.chords).map(\.sym) == ["G", "D", "Em", "Am", "N.C."])
    }

    /// A blank line stood between the chords and their words: two parts.
    @Test func chordsAtTheEndGoOverTheNextPart() throws {
        let song = try #require(tidied(version([("v1", "1", ["G D", "Unu", "Em"]), ("v2", "2", ["Doi", "C", "Trei"])])))
        #expect(song.sections.map { shown($0.lines) } == [["G@0 D@2|Unu"], ["Em@0|Doi", "C@0|Trei"]])
        // Chords that are a part by themselves are played, when the next has its own.
        #expect(tidied(version([("v1", "1", ["G D"]), ("v2", "2", ["Em", "Doi"])]))?.sections.count == 2)
    }

    @Test func whatTheHandsDoGoesToTheNotes() {
        let sheet = read("G D", "Unu", "Asus - 002200", "Dsus2: xx0230", "e|--0--2--|", "B-0-  B-3-", "Original +2", "Doi")
        #expect(sheet.remarks == ["Asus - 002200", "Dsus2: xx0230", "e|--0--2--|", "B-0-  B-3-", "Original +2"] && shown(sheet.sections[0]) == ["G@0 D@2|Unu", "Doi"])
        // Names that have a dash are chords.
        #expect(read("D4-3 C7-5 C-7", "Unu doi trei").sections[0][0].chords.map(\.sym) == ["D4-3", "C7-5", "C-7"])
        // The song is in another key than it was.
        let song = Version(key: "Bm", sections: version([("v1", "1", ["Tonalitatea originală: Cm", "Bm Em", "Unu doi"])]).sections)
        #expect(tidied(song)?.key == "Bm" && tidied(song)?.notes == "Tonalitatea originală: Cm")
    }

    @Test func whatIsOnlyPlayedKeepsItsChords() {
        let sheet = read("Intro: G D Em", "| G / / / | D / / / |", "Domnul e bun")
        #expect(sheet.sections[0].last?.text == "Domnul e bun" && sheet.sections[0].last?.chords.isEmpty == true)
        #expect(sheet.sections[0].flatMap(\.chords).map(\.sym) == ["Intro:", "G", "D", "Em", "G", "D"])
        #expect(sheet.sections[0].dropLast().allSatisfy { ChordLine.isPlayed($0.text) })
    }

    @Test func remarksGoWhereTheyBelong() {
        let sheet = read("Capo 2", "Key: D", "G D", "Domnul e bun", "-----------", "Words and Music by John Doe", "© 1998 Some House (ASCAP)", "CCLI Song ID #123")
        #expect(sheet.capo == 2 && sheet.key == "D" && sheet.copyright == "© 1998 Some House (ASCAP)")
        #expect(sheet.remarks == ["Words and Music by John Doe", "CCLI Song ID #123"])
        #expect(shown(sheet.sections[0]) == ["G@0 D@2|Domnul e bun"])
        // In the middle of a long song it is sung.
        let words = (1...20).map { "Rândul \($0)" }
        #expect(ChordSheet([(words + ["Music by the river"] + words).map { SongLine(text: $0) }]).remarks.isEmpty)
    }

    @Test func aNameBeginsAPart() throws {
        let song = try #require(tidied(version([("v1", "Strofa 1", ["Unu", "Refren:", "Slavă", "Strofa 2", "Doi"])])))
        #expect(song.sections.map(\.type) == ["verse", "chorus", "verse"] && song.sections.map(\.plainText) == ["Unu", "Slavă", "Doi"])
        #expect(song.arrangement.map { key in song.sections.first { $0.key == key }?.plainText ?? "" } == ["Unu", "Slavă", "Doi", "Slavă"])
        #expect(tidied(song) == nil, "once")
    }

    @Test func aNameAfterTheWordsIsOfTheNextPart() throws {
        let song = try #require(tidied(version([("v1", "Strofa 1", ["Unu", "Refren"]), ("v2", "Strofa 2", ["Slavă"]), ("v3", "Strofa 3", ["Doi"])])))
        #expect(song.sections.map { "\($0.type) \($0.plainText)" } == ["verse Unu", "chorus Slavă", "verse Doi"])
    }

    /// The parts as they are sung, by their words.
    private func sung(_ version: Version?) -> [String] {
        guard let version else { return [] }
        return (version.arrangement.isEmpty ? version.sections.map(\.key) : version.arrangement).map { key in version.sections.first { $0.key == key }?.plainText ?? "" }
    }

    @Test func whatIsSungAgainIsAskedFor() {
        let parts = [("v1", "1", ["Unu"]), ("c1", "Refren", ["Slavă"])]
        #expect(sung(tidied(version(parts + [("v2", "2", ["Doi", "REPITEN CORO X2"])]))) == ["Unu", "Slavă", "Doi", "Slavă", "Slavă"])
        #expect(sung(tidied(version(parts + [("v2", "2", ["Doi", "Repeat Verse 1"]), ("v3", "3", ["Trei"])]))) == ["Unu", "Slavă", "Doi", "Unu", "Trei"])
        #expect(sung(tidied(version(parts + [("v2", "2", ["STR 2:"]), ("v3", "3", ["Doi"])], order: ["v1", "c1", "v2", "c1", "v3", "c1"]))) == ["Unu", "Slavă", "Doi", "Slavă"], "one that was not sung yet")
        #expect(sung(tidied(version(parts + [("v2", "2", ["|2x|"])]))) == ["Unu", "Slavă"])
        #expect(tidied(version(parts + [("v2", "2", ["|2x|"])]))?.sections.last?.repeatCount == 2)
        #expect(sung(tidied(version(parts + [("v2", "2", ["Doi"]), ("c2", "Refren 2", ["x2", "Trei"])]))) == ["Unu", "Slavă", "Doi", "Slavă", "Slavă", "Trei"])
    }

    @Test func aWordBeforeTheName() {
        for (line, kind) in [("Half-Chorus", "chorus"), ("Pre - Coro", "prechorus"), ("Alt. Chorus", "chorus"), ("Post-Chorus", "tag"), ("LAST CHORUS", "chorus"), ("<b>Coro 2</b>", "chorus")] {
            #expect(tidied(version([("v1", "1", ["Unu", line, "Slavă"])]))?.sections.last?.type == kind, "\(line)")
        }
        for words in ["Repeat after me", "Half of my heart", "Down by the river", "Build my life", "Final"] {
            #expect(tidied(version([("v1", "1", ["Unu", words, "Doi"])])) == nil, "\(words)")
        }
    }

    /// "R:" and the next stanza under it, with its number.
    @Test func aNumberedStanzaIsNotTheChorus() {
        let song = tidied(version([("v1", "1", ["1. Unu", "R: Slavă", "2. Doi", "R:", "3. Trei"])]))
        #expect(sung(song) == ["1. Unu", "Slavă", "Doi", "Slavă", "Trei"] || sung(song) == ["Unu", "Slavă", "Doi", "Slavă", "Trei"])
        #expect(song?.sections.count(where: { $0.type == "chorus" }) == 1)
    }

    /// The same words a step higher are a part of their own, with their chords.
    @Test func anotherKeyIsAnotherPart() {
        let low = ["C G", "Slavă Lui", "F C", "în veci"], high = ["D A", "Slavă Lui", "G D", "în veci"]
        #expect(tidied(version([("v1", "1", ["Unu", "Refren:"] + low), ("v2", "2", ["Doi", "Refren:"] + high)]))?.sections.count(where: { $0.type == "chorus" }) == 2)
        #expect(tidied(version([("v1", "1", ["Unu", "Refren:"] + low), ("v2", "2", ["Doi", "Refren:"] + low)]))?.sections.count(where: { $0.type == "chorus" }) == 1)
    }

    /// The chorus stood after each, and would follow itself.
    @Test func creditsGoWithTheChorusAfterThem() {
        let song = tidied(version([("v1", "1", ["Unu"]), ("c1", "Refren", ["Slavă"]), ("v2", "2", ["Doi"]), ("v3", "3", ["Autor: Ion Pop"])], order: ["v1", "c1", "v2", "c1", "v3", "c1"]))
        #expect(sung(song) == ["Unu", "Slavă", "Doi", "Slavă"] && song?.notes == "Autor: Ion Pop")
    }

    @Test func wordsThatSoundLikeANameStay() {
        for words in ["Tag und Nacht", "Cor meu", "Final de drum", "Refrenul meu e sfânt", "Sfârșit"] {
            #expect(tidied(version([("v1", "Strofa 1", ["Unu", words, "Doi"])])) == nil, "\(words)")
        }
    }

    @Test func aTitleOverARuleIsNotTheFirstLine() {
        #expect(tidied(version([("v1", "Strofa 1", ["Don't You Know", "-------------", "Unu", "Doi"])]), title: "Dont you know")?.sections.map(\.plainText) == ["Unu\nDoi"])
        #expect(tidied(version([("v1", "Strofa 1", ["Unu", "-------------", "Doi"])]), title: "Altul")?.sections.map(\.plainText) == ["Unu\nDoi"])
    }

    @Test func repeatIsHowOften() throws {
        let part = try #require(tidied(version([("v1", "Strofa 1", ["Unu", "Doi", "(repeat)"])]))?.sections.first)
        #expect(part.repeatCount == 2 && part.plainText == "Unu\nDoi")
    }

    /// The stanza and the hymn stood in the corners of each slide, and the title
    /// over it.
    @Test func theNumbersOfASlide() throws {
        let slides: [(key: String, label: String, lines: [String])] = [
            ("v1", "1", ["E viu", "Primul rând", "1", "519"]), ("v2", "2", ["E viu", "Cântăm", "R", "519"]),
            ("v3", "3", ["E viu", "Al doilea rând", "2", "519"]), ("v4", "4", ["E viu", "Cântăm", "R", "519"]),
        ]
        let deck = try #require(tidied(version(slides), title: "519 E viu", isDeck: true))
        #expect(deck.sections.map { "\($0.type) \($0.plainText)" } == ["verse Primul rând", "chorus Cântăm", "verse Al doilea rând"])
        #expect(deck.arrangement.count == 4)
        // Of another file, a number may be counted aloud.
        #expect(tidied(version([("v1", "1", ["1", "2", "3", "Cu Isus"]), ("v2", "2", ["Altceva"])]), title: "519 E viu") == nil)
    }

    /// Everything that is changed is found by its lines alone, or the library's
    /// correction would not read the song.
    @Test func oneLookFindsThem() {
        for line in ["G D", "Am", "(Em)", "Do Sol", "Intro: G D", "Refren:", "[Chorus]", "R", "Capo 2", "-------", "© 1998 House", "(x2)", "e|--0--2--|", "G = 320003", "» REFREN", " Strofa 2", "|2x|", "REPITEN PRE - CORO", "<b>Coro</b>", "Dsus2 - xx0230", "a", "Original -2",
                     "B: Podul cântării", "C:", "O: 1 R 2 R", "Ordinea: 1 R 2 R", "I: Versuri: Ion Pop", "S2: Doi", "[C4]", "[S]", "By: Andy Park", "From: name@example.com", "Tabbed by: Ana", "Capo II", "Capo: I/II", "Gama Mi major", "Bm7 D Esus4 (stop)", "Acorduri folosite:", "Turn", "1. Când vine ziua", "2: Doi", "3 Trei"] {
            #expect(Version.maySayMore("Unu\n\(line)\nDoi", isDeck: false), "\(line)")
        }
        #expect(Version.maySayMore("Unu\n519", isDeck: true) && !Version.maySayMore("Unu\n519", isDeck: false))
        #expect(!Version.maySayMore("Mare ești Tu, Doamne\nCând văd lumina dimineții\nȘi cerul, și pământul", isDeck: false))
    }

    /// Romanian sheets have a letter and a colon before a part.
    @Test func oneLetterSaysWhatAPartIs() throws {
        let song = try #require(tidied(version([("v1", "1", ["Unu"]), ("c1", "Refren", ["Slavă"]), ("v2", "2", ["B: Podul cântării mele"]), ("v3", "3", ["C: Sfârșitul cântării"])])))
        #expect(song.sections.map { "\($0.type) \($0.plainText)" } == ["verse Unu", "chorus Slavă", "bridge Podul cântării mele", "ending Sfârșitul cântării"])
        #expect(tidied(version([("v1", "1", ["Unu"]), ("v2", "2", ["C: Slavă Lui"])]))?.sections.last?.type == "chorus", "where nothing else is the chorus")
        // Who sings, and a list.
        #expect(tidied(version([("v1", "1", ["S: Unu", "B: Doi"])])) == nil)
        #expect(tidied(version([("v1", "1", ["A. Unu doi trei patru cinci", "B. Unu doi trei patru cinci", "C. Unu doi trei patru cinci"])])) == nil)
    }

    @Test func aLineSaysInWhichOrderItIsSung() {
        let parts = [("v1", "1", ["Unu"]), ("c1", "Refren", ["Slavă"]), ("v2", "2", ["Doi"])]
        let song = tidied(version(parts + [("v3", "3", ["O: 1 R 2 R R"])]))
        #expect(sung(song) == ["Unu", "Slavă", "Doi", "Slavă", "Slavă"] && song?.notes == "")
        // It asks for a part that the file does not have.
        let other = tidied(version(parts + [("v3", "3", ["O: 1 R 2 R 3 R"])]))
        #expect(sung(other) == ["Unu", "Slavă", "Doi"] && other?.notes == "O: 1 R 2 R 3 R")
        #expect(tidied(version([("v1", "1", ["Unu", "Ordine: fiecare lucru la locul lui"])])) == nil)
    }

    @Test func whatASheetSaysAboutTheSongGoesToTheNotes() {
        let song = tidied(version([("v1", "1", ["I: Versuri: Ion Pop", "Muzica: Ana", "Unu doi", "Trei patru"]), ("v2", "2", ["Cinci"])]))
        #expect(song?.notes == "Versuri: Ion Pop\nMuzica: Ana" && song?.sections.map(\.plainText) == ["Unu doi\nTrei patru", "Cinci"], "the words may begin right under it")
        #expect(tidied(version([("v1", "1", ["I: Versuri: Ion Pop", "Unu doi", "Trei patru"])]))?.sections.map(\.plainText) == ["Unu doi\nTrei patru"])
        let words = ["I: Ce minunat ești Tu", "Ce bun ești Tu"]
        #expect(tidied(version([("v1", "1", words), ("v2", "2", ["Doi"])]))?.notes ?? "" == "", "the words of an introduction")
    }

    @Test func tagsInBracketsAreNames() throws {
        let song = try #require(tidied(version([("v1", "Strofa 1", ["Unu"]), ("v2", "Strofa 2", ["[C4]", "Slavă"]), ("v3", "Strofa 3", ["[T]", "Aleluia"]), ("v4", "Strofa 4", ["[S]", "Tatăl vă iubește. (Ioan 16: 27)"]), ("v5", "Strofa 5", ["[S]", "Doi trei"])])))
        #expect(song.sections.map { "\($0.type) \($0.plainText)" } == ["verse Unu", "chorus Slavă", "tag Aleluia", "other Tatăl vă iubește. (Ioan 16: 27)", "verse Doi trei"])
        #expect(song.sections[3].label == "Text biblic" && song.sections.allSatisfy { $0.lines.allSatisfy(\.chords.isEmpty) })
    }

    @Test func aRequestIsNoPartOfTheStanzaUnderIt() {
        let parts = [("v1", "1", ["Unu"]), ("c1", "Refren", ["Slavă"])]
        #expect(sung(tidied(version(parts + [("v2", "2", ["Doi", "Refren x 1", "Trei"])]))) == ["Unu", "Slavă", "Doi", "Slavă", "Trei"])
        #expect(sung(tidied(version(parts + [("v2", "2", ["Doi"]), ("v3", "3", ["(Chorus)"]), ("v4", "4", ["(Repeat Chorus)"])]))) == ["Unu", "Slavă", "Doi", "Slavă", "Slavă"], "asked for twice")
        #expect(sung(tidied(version([("v1", "1", ["Unu", "Refren:", "Slavă", "----------", "Doi", "Trei"])]))) == ["Unu", "Slavă", "Doi\nTrei", "Slavă"], "a rule ends the chorus")
    }

    /// Without a blank line between them the chorus had the next stanza in it.
    @Test func aStanzaInsideTheChorusIsAPart() {
        let verse = ["Când cerul se deschide", "și vine dimineața"], other = ["2. Când seara se coboară", "și umbra e pe cale"], chorus = ["R: Slavă Lui în veci", "și pace pe pământ"]
        let once = ["1. " + verse[0], verse[1]] + chorus + other + chorus
        let song = tidied(version([("v1", "1", once), ("v2", "2", once)]))
        #expect(song?.sections.count == 3)
        #expect(sung(song).map { $0.contains("Slavă") } == [false, true, false, true, false, true, false, true], "written out again, it is sung again")
        #expect(sung(song).filter { $0.contains("seara") }.count == 2)
    }

    /// Some files have two parts of one key: only the one that is empty goes.
    @Test func twoPartsOfOneKey() {
        #expect(tidied(version([("v1", "1", ["Capo 3"]), ("v1", "1", ["Când vine ziua"]), ("v2", "2", ["Altă strofă"])]))?.sections.map(\.plainText) == ["Când vine ziua", "Altă strofă"])
        let song = tidied(version([("v1", "1", ["I: Ion Pop", "Vocals by Dan"]), ("v1", "1", ["Când vine ziua"]), ("c1", "Refren", ["Slavă"])]))
        #expect(song?.sections.map(\.plainText) == ["Când vine ziua", "Slavă"] && song?.notes == "Ion Pop\nVocals by Dan")
        #expect(tidied(version([("v1", "1", ["Unu"]), ("v1", "1", ["Doi"])])) == nil)
    }

    /// The order of the file has the chorus once more after a part that is
    /// named for it: it is left out only where that part was the same one.
    @Test func theWholeChorusIsSungAfterHalfOfIt() {
        func song(_ last: [String]) -> [String] {
            sung(tidied(version([("v1", "1", ["Unu"]), ("c1", "Refren", ["Slavă", "Lui", "în veci"]), ("v2", "2", ["Doi"]), ("v3", "3", last)], order: ["v1", "c1", "v2", "c1", "v3", "c1"])))
        }
        let chorus = "Slavă\nLui\nîn veci", start = ["Unu", chorus, "Doi", chorus]
        #expect(song(["Half-Chorus", "Slavă", "Lui"]) == start + ["Slavă\nLui", chorus])
        #expect(song(["Last Chorus", "Aleluia"]) == start + ["Aleluia", chorus])
        #expect(song(["Trei", "Chorus"]) == start + ["Trei", chorus])
    }

    /// Nothing but a stanza is cut off a chorus.
    @Test func aChorusStaysWhole() {
        let chorus = ["cor a", "cor b", "cor c", "cor d", "cor e"], whole = chorus.joined(separator: "\n")
        let parts = [("v1", "1", ["unu a", "unu b"]), ("v2", "2", ["Refren:"] + chorus), ("v3", "3", ["doi a", "doi b"])]
        #expect(sung(tidied(version(parts + [("v4", "4", ["Refren"]), ("v5", "5", ["cor d", "cor e"])]))) == ["unu a\nunu b", whole, "doi a\ndoi b", whole, "cor d\ncor e"], "its end once more")
        #expect(sung(tidied(version(parts + [("v4", "4", ["Half-Chorus:", "cor a", "cor b"]), ("v5", "5", ["Refren"])]))) == ["unu a\nunu b", whole, "doi a\ndoi b", "cor a\ncor b", whole])
        #expect(sung(tidied(version([("v1", "1", ["unu a", "unu b"]), ("v2", "2", ["Refren:", "cor a", "cor b", "-----------", "© 1999 Casa X"])]))) == ["unu a\nunu b", "cor a\ncor b"], "no stanza under the rule")
    }

    /// Where a stanza in the chorus begins: after a copy of the chorus that ends
    /// otherwise, and at its number.
    @Test func aCopyOfTheChorusSaysWhereItEnds() {
        let chorus = ["Mare ești Tu Doamne", "Mare ești în ceruri", "Mare e iubirea"], stanza = ["Vântul bate peste mare", "Marea Te ascultă", "Cerul se deschide"]
        func song(_ last: String, _ copy: String) -> Version? {
            tidied(version([("v1", "1", ["Unu este Domnul", "Chorus"] + chorus + [last] + stanza), ("v2", "2", ["Chorus"] + chorus + [copy])]))
        }
        for (last, copy) in [("Slavă Ție azi", "Slavă Ție azi x2"), ("Slavă Ție azi și mâine", "Slavă Ție azi și iar")] {
            #expect(song(last, copy)?.sections.last { $0.type == "verse" }?.lines.map(\.text) == stanza)
        }
        let numbered = tidied(version([("v1", "1", ["Unu este Domnul", "Chorus"] + chorus + ["2. Doi erau pe cale", "Trei erau la masă"])]))
        #expect(numbered?.sections.map { $0.lines.map(\.text) } == [["Unu este Domnul"], chorus, ["Doi erau pe cale", "Trei erau la masă"]])
    }

    /// The number of a stanza, in front of its words.
    @Test func theNumberOfAStanzaIsNotSung() {
        func words(_ parts: [[String]], isDeck: Bool) -> [String]? {
            tidied(version(parts.enumerated().map { ("v\($0 + 1)", "\($0 + 1)", $1) }), isDeck: isDeck)?.sections.map { $0.lines.map(\.text).joined(separator: "/") }
        }
        for sign in [". ", ": ", ") "] {
            let song = [["1\(sign)Când vine ziua", "cântăm"], ["2\(sign)Când vine seara", "cântăm iar"]]
            for isDeck in [true, false] { #expect(words(song, isDeck: isDeck) == ["Când vine ziua/cântăm", "Când vine seara/cântăm iar"], "\(sign)") }
        }
        // One alone: of a slide any, elsewhere the one that is its own.
        let one = [["Când vine ziua", "cântăm"], ["5. Când vine seara", "cântăm iar"]]
        #expect(words(one, isDeck: true) == ["Când vine ziua/cântăm", "Când vine seara/cântăm iar"] && words(one, isDeck: false) == nil)
        #expect(words([["1 Mai e puțin din noapte", "și vine"], ["Când vine seara", "cântăm iar"]], isDeck: false) == ["Mai e puțin din noapte/și vine", "Când vine seara/cântăm iar"])
        for lines in [["40 de ani am mers", "pe cale"], ["(1.) My heart desires", "more"], ["1 R 2 R C", "cântăm"], ["2:4 este locul", "citit"]] {
            for isDeck in [true, false] { #expect(words([lines, ["Când vine seara", "cântăm iar"]], isDeck: isDeck) == nil, "\(lines)") }
        }
    }

    /// "v1: a line; another & c1: the chorus", and what is made of it: nil for
    /// nothing else.
    private func words(_ song: String, isDeck: Bool = false, order: [String] = []) -> String? {
        let parts = song.components(separatedBy: " & ").map { part -> (String, String, [String]) in
            let key = String(part.prefix(2)), lines = part.dropFirst(4).components(separatedBy: "; ")
            return (key, key.hasPrefix("c") ? "Refren" : String(key.dropFirst()), lines)
        }
        var read = version(parts)
        read.arrangement = order
        return tidied(read, isDeck: isDeck)?.sections.map { part in part.key.prefix(1) + ": " + part.lines.map(\.text).joined(separator: "; ") }.joined(separator: " & ")
    }

    /// A number that is sung has no sign behind it, and none beside it counts on.
    @Test func aNumberThatIsSungStays() {
        for song in ["v1: 7 ZILE A FĂCUT; a & v2: 12 UCENICI A CHEMAT; b", "v1: Unu; a & v2: Doi; b & v3: 3 ZILE A STAT; c", "v1: 1 Corinteni 13; a & v2: Dragostea e bună; b",
                     "v1: 1 Ioan 4:8; a & v2: 2 Ioan 5; b", "v1: 2X/Aleluia; a & v2: 3 A.M. and you; b", "v1: 2Nd time; a & v2: 3Rd time; b", "v1: 1| C D |; a & v2: 2| G |; b"] {
            #expect(words(song) == nil, "\(song)")
        }
        // In a chorus: a later stanza has that number.
        #expect(words("v1: Un om mergea; spre cetate & c1: Domnul e bun; Domnul e mare; 2 Pești și 5 pâini avea; și i-a dat Lui & v2: 2. Mulțimea a venit; la mal")
            == "v: Un om mergea; spre cetate & c: Domnul e bun; Domnul e mare; 2 Pești și 5 pâini avea; și i-a dat Lui & v: Mulțimea a venit; la mal")
    }

    /// An earlier import kept the first 160 letters of it, and the words all.
    @Test func aCopyrightThatWasCutIsMadeWhole() {
        let whole = "Copyright © 2008 Thankyou Music (PRS) (adm. worldwide by EMI CMG Publishing) / West Lodge Music (BMI) / Here's To Jo () All rights reserved. Used by permission."
        for cut in ["Copyright © 2008 Thankyou Music (PRS) (adm. worldwide by EMI CMG", "Copyright © 2008 Thankyou Music (PRS) (adm. worldwide by EMI CMG Publishing) / West Lodge Music (BMI) / Here&#x"] {
            var song = version([("v1", "1", ["Unu a", "unu b", whole])])
            song.copyright = cut
            let read = tidied(song)
            #expect(read?.copyright == whole && read?.notes.isEmpty == true, "\(cut)")
        }
        // A line that is open takes in what stands under it, and here it is sung.
        let open = "© 2008 Thankyou Music (adm. worldwide by EMI CMG Publishing"
        var sung = version([("v1", "1", ["Unu a", "unu b", "unu c", "unu d"]), ("v2", "2", [open, "Isus e viața mea", "El mă călăuzește"])])
        sung.copyright = open
        #expect((tidied(sung) ?? sung).copyright == open)
        // Of somebody else.
        var song = version([("v1", "1", ["Unu a", "unu b", whole])])
        song.copyright = "© 2004 Sound Of The New Breed"
        #expect(tidied(song)?.copyright == song.copyright && tidied(song)?.notes == whole)
    }

    /// The others have a sign, and this one none: it is a word.
    @Test func aNumberThatIsSungAmongNumberedStanzasStays() {
        #expect(words("v1: 1. Steaua; a & v2: 2. Steaua; b & c1: 3 Crai; c") == "v: Steaua; a & v: Steaua; b & c: 3 Crai; c")
        #expect(words("v1: 1. Steaua; a & c1: 2 Pești; b & v2: Mulțimea; c") == "v: Steaua; a & c: 2 Pești; b & v: Mulțimea; c")
        #expect(words("v1: 1. Unu & v2: 2. Doi & v3: 12 Ucenici") == "v: Unu & v: Doi & v: 12 Ucenici")
        #expect(words("v1: 1. Steaua; a; R: Slavă; b; 2. Steaua; c; 3 Crai; d") == "v: Steaua; a & c: Slavă; b & v: Steaua; c; 3 Crai; d")
    }

    /// No blank line stood between two stanzas, and one has no name.
    @Test func theNextStanzaUnderAStanza() {
        let all = "v: Unu a; unu b & c: Ref a; ref b & v: Doi a; doi b & v: Trei a; trei b"
        #expect(words("v1: Unu a; unu b & c1: Ref a; ref b & v2: Doi a; doi b; 3. Trei a; trei b") == all)
        // The file counts its parts, and has two stanzas in each.
        #expect(words("v1: Unu a; unu b; 2. Doi a; doi b & v2: Trei a; trei b; 4. Patru a; patru b")
            == "v: Unu a; unu b & v: Doi a; doi b & v: Trei a; trei b & v: Patru a; patru b")
        // What is sung twice is both of them, and each time it comes.
        var song = version([("v1", "1", ["Unu a", "unu b", "2. Doi a", "doi b"]), ("c1", "Refren", ["Ref a", "ref b"]), ("v2", "2", ["Trei a", "trei b", "4. Patru a", "patru b"])])
        song.sections[0].repeatCount = 2
        song.arrangement = ["v1", "c1", "v2", "c1", "v2"]
        let read = tidied(song)
        #expect(read?.sections.map(\.repeatCount) == [2, 2, 1, 1, 1])
        // The name of one stanza says it of that one.
        let named = tidied(version([("v1", "1", ["Strofa 1 x2", "Unu a", "unu b", "2. Doi a", "doi b"]), ("c1", "Refren", ["Ref a", "ref b"])]))
        #expect(named?.sections.map(\.repeatCount) == [2, 1, 1])
        #expect(read?.arrangement == ["v1", "v2", "c", "v3", "v4", "c", "v3", "v4"])
        // Another number, one that is sung, and a psalm.
        for song in ["v1: Unu a; unu b; 5. Cinci a; cinci b", "v1: Unu a; unu b; 2 Pești a; și pâini", "v1: ¹ Unu a; unu b; 2. Doi a; doi b", "v1: Unu a; 2. Doi a; 3. Trei a; trei b"] {
            #expect(words(song) == nil, "\(song)")
        }
    }

    @Test func theNumberOfAStanzaInOtherSpellings() {
        #expect(words("v1: 1 /: Unu & v2: 2 //: Doi") == "v: Unu & v: Doi")
        for song in ["v1: 1| Unu & v2: 2 | Doi", "v1: 1  Unu & v2: 2  Doi", "v1: 1} Unu & v2: 2} Doi", "v1: 1Unu & v2: 2Doi", "v1: 1A. Unu & v2: 1B. Doi"] { #expect(words(song) == "v: Unu & v: Doi", "\(song)") }
        #expect(words("v1: 1A. Unu; a; 1B. Doi; b & v2: 2A. Trei; 2B. Patru") == "v: Unu; a; Doi; b & v: Trei; Patru")
        // Several in a part are a psalm, but not on a slide.
        let psalm = "v1: 1. Unu; 2. Doi & v2: 3. Trei; 4. Patru"
        #expect(words(psalm) == nil)
        #expect(words(psalm, isDeck: true) == "v: Unu; Doi & v: Trei; Patru")
        // A chorus that counts with the stanzas, or among the choruses.
        #expect(words("v1: Unu & c1: 1. Ref; a & v2: 2. Doi", isDeck: true) == "v: Unu & c: Ref; a & v: Doi")
        #expect(words("v1: Unu & c1: 1: Ref; a & c2: 2: Ref; b") == "v: Unu & c: Ref; a & c: Ref; b")
        #expect(words("v1: Unu & c1: 1: Ref; a") == nil)
    }

    /// The stanza before the chorus holds two, and those that follow are in it.
    @Test func theStanzasGoOnInTheChorus() {
        #expect(words("v1: 1 Unu a; unu b; 2 Doi a; doi b & c1: Ref a; ref b; 3 Trei a; trei b") == "v: Unu a; unu b & v: Doi a; doi b & c: Ref a; ref b & v: Trei a; trei b")
        // The order sings the chorus once more: it ends at the same line.
        let whole = "v: Unu a; unu b & c: Ref a; ref b & v: Doi a; doi b"
        #expect(words("v1: Unu a; unu b & c1: Ref a; ref b; 2. Doi a; doi b", order: ["v1", "c1", "c1"]) == whole)
        #expect(words("v1: Unu a; unu b & c1: R:; Ref a; ref b; 2. Doi a; doi b") == whole)
        // Named in a stanza, and two after it.
        #expect(words("v1: Unu a; R: Ref a; ref b; 2Te ba; doi b; 3Ra ba; trei b") == "v: Unu a & c: Ref a; ref b & v: Te ba; doi b & v: Ra ba; trei b")
    }

    /// Of a song that names none of its parts among its words.
    @Test func aStanzaUnderTheChorusWithoutANameOfAPart() {
        let chorus = ["Mare ești Tu Doamne", "Mare ești în ceruri", "Mare e iubirea"], first = ["Vântul bate peste mare", "Marea Te ascultă"], second = ["Cerul se deschide", "Soarele răsare"]
        func words(_ choruses: [[String]]) -> [[String]]? {
            tidied(version([("v1", "1", first)] + choruses.enumerated().map { ("c\($0 + 1)", "Refren", $1) }))?.sections.map { $0.lines.map(\.text) }
        }
        for sign in ["2. ", "2: ", "2 "] { #expect(words([chorus + [sign + second[0], second[1]]]) == [first, chorus, second], "\(sign)") }
        #expect(words([chorus + second, chorus]) == [first, chorus, second], "the chorus once more says where it ends")
        // A longer end, a beginning once more, and the order it is sung in.
        #expect(words([chorus + chorus.prefix(2), chorus]) == nil)
        #expect(words([chorus + second, chorus + second, chorus]) == nil)
        #expect(words([chorus + ["1 R 2 R C"]]) == nil)
    }

    @Test func keysAndCaposInWords() {
        func song(_ lines: String...) -> Version? { tidied(version([("v1", "1", lines + ["Unu"])])) }
        #expect(song("Gama Mi major", "Capo II").map { [$0.key, "\($0.capo)"] } == ["E", "2"])
        #expect(song("Capo pe al treilea fret")?.capo == 3)
        // It sounds in F and is played in another.
        #expect(song("Key: F (Capo 1)").map { [$0.key, "\($0.capo)", $0.notes] } == ["", "1", "Key: F (Capo 1)"])
        #expect(song("Capo: I/II/III").map { ["\($0.capo)", $0.notes] } == ["0", "Capo: I/II/III"])
        #expect(song("Originalul este in Dm").map { [$0.key, $0.notes] } == ["", "Originalul este in Dm"])
        for words in ["Capodopera Ta", "Ton la Dumnezeu", "Key to my heart"] { #expect(song(words) == nil, "\(words)") }
    }

    /// A word in brackets behind chords does not make them words.
    @Test func chordsWithARemark() {
        #expect(shown(read("Bm7 D Esus4 (stop)", "Unu doi trei").sections[0]) == ["Bm7@0 D@4 Esus4@6 (stop)@12|Unu doi trei"])
        #expect(!read("Amin (ps. 135)", "Unu").isChanged)
    }

    /// A row of chords had been put over what the hands do.
    @Test func chordsOverARuleOrAString() {
        let chords = ["C#m", "B", "A"].enumerated().map { SongChord(sym: $1, pos: $0 * 4) }
        let sheet = ChordSheet([[SongLine(text: "E:----------|", chords: chords), SongLine(text: "---------", chords: chords), SongLine(text: "G|--0--2--|", chords: [SongChord(sym: "B", pos: 0)]), SongLine(text: "Unu")]])
        #expect(sheet.sections[0].map(\.text) == ["", "", "Unu"] && sheet.sections[0].map(\.chords.count) == [3, 3, 0])
        #expect(sheet.remarks == ["E:----------|", "G|--0--2--|"])
        #expect(tidied(version([("v1", "1", ["e|--0--2--|", "B|--1--3--|"])])) == nil, "a song that is nothing else stays")
    }

    @Test func whoWroteItIsNotTheFirstPart() {
        func song(_ lines: String...) -> Version? { tidied(version([("v1", "1", lines), ("v2", "2", ["Unu"])]), title: "We Will Dance") }
        #expect(song("We Will Dance", "By: Andy Park").map { [$0.notes, $0.sections.first?.plainText] } == ["By: Andy Park", "Unu"])
        #expect(song("Title: We Will Dance", "John Doe", "From: name@example.com (John Doe)")?.sections.count == 1)
        for words in [["WE WILL DANCE", "AND I AM MAKING A SONG", "BY MY SPIRIT"], ["We will dance", "By the power of Your hand"], ["We will dance", "By Your side"]] {
            #expect(tidied(version([("v1", "1", words), ("v2", "2", ["Unu"])]), title: "We Will Dance") == nil, "\(words)")
        }
        // An address is in no song, wherever it stands.
        let lines = (1...20).map { "Rândul \($0)" }
        #expect(ChordSheet([(lines + ["Tabbed by: name@example.com"] + lines).map { SongLine(text: $0) }]).remarks == ["Tabbed by: name@example.com"])
    }

    /// The template of a hymnal had the slides of the hymn before.
    @Test func anotherHymnInFrontOfADeck() {
        func slide(_ key: String, _ words: String, _ stanza: String, _ hymn: String) -> (key: String, label: String, lines: [String]) { (key, key, [words, hymn, stanza]) }
        let deck = tidied(version([slide("v1", "Alt cântec", "1", "518"), slide("v2", "tot altul", "2", "518"), slide("v3", "Primul rând", "1", "519"), slide("v4", "Al doilea rând", "2", "519")]), title: "519 E viu", isDeck: true)
        #expect(deck?.sections.map(\.plainText) == ["Primul rând", "Al doilea rând"])
        // Both hymns in turns: that is how it was made.
        let both = tidied(version([slide("v1", "Alt cântec", "1", "518"), slide("v2", "Primul rând", "1", "519"), slide("v3", "tot altul", "2", "518"), slide("v4", "Al doilea rând", "2", "519")]), title: "519 E viu", isDeck: true)
        #expect(both?.sections.contains { $0.plainText.contains("Alt cântec") } != false)
    }

    @Test func theOriginalSpeaksForItsSong() {
        var result = SongImportResult(title: "Cântec", author: "", copyright: "", ccliNumber: "", key: "", tempo: "", songNumber: "", tags: "", verses: [], notes: "A mea")
        func lines(_ texts: [String]) -> [SongImportSection] { [SongImportSection(sectionKey: "v1", type: "verse", label: "1", order: 0, lines: texts.map { SongLine(text: $0) })] }
        result.versions = [SongImportVersion(name: "A", sections: lines(["Key: D", "G D", "Unu", "© 1998 House"])), SongImportVersion(name: "B", sections: lines(["Key: E", "A E", "One"]))]
        let record = SongRecord(result)
        #expect(record.copyright == "© 1998 House" && record.key == "D" && record.notes == "A mea")
        #expect(record.versions[0].notes == "A mea", "an edit copies the original's notes to the song")
        #expect(record.versions.map(\.overridesMetadata) == [false, true], "another key than the song's is its own")
        #expect(record.versions[1].key == "E" && record.versions[1].copyright == "© 1998 House" && record.versions[1].notes == "A mea", "and it has the other facts of the song")
        #expect(record.asWritten.count <= 2)
    }

    @Test func aNameOverTheWordsIsNotTransposed() {
        for name in ["Intro:", "Final Chord", "Bridge", "x2", "(only the first time)"] { #expect(ChordTransposer.transpose(name, by: 2, preferFlats: false) == name) }
        for (chord, moved) in [("Cmajor7", "Dmajor7"), ("F#m7b5", "G#m7b5"), ("Gsus4/B", "Asus4/C#"), ("Dadd9", "Eadd9")] { #expect(ChordTransposer.transpose(chord, by: 2, preferFlats: false) == moved) }
    }
}

@MainActor @Suite("What a web page left in a song")
struct WebCodeTests {
    @Test func aFieldLosesTheEndOfALink() {
        #expect(WebCode.name("copyright/\">Copyright").isEmpty && WebCode.name("copyright\">").isEmpty && WebCode.name("Link\">").isEmpty)
        #expect(WebCode.name("writer/\">Matt Redman") == "Matt Redman" && WebCode.name("Ana &amp; Dan") == "Ana & Dan")
        for name in ["Copyright © 1998 Some House", "Ana & Dan", "Copyright", "A > B", "Theme Park House"] { #expect(WebCode.name(name) == name) }
        // The name of the next field of the page.
        for rest in [" Theme(s):", " Theme(s): <p", " Tempo:", " Original Key(s): Theme(s", ", Scripture References:", " <p class=\"x"] { #expect(WebCode.name("Ana Pop" + rest) == "Ana Pop", "\(rest)") }
        // Cut before the whole of it: only where the list is long.
        let list = Array(repeating: "Ana Pop", count: 11).joined(separator: ", ")
        for rest in [" T", " Th", " The", " Them"] { #expect(WebCode.name(list + rest) == list && WebCode.name("Ana, Dan" + rest) == "Ana, Dan" + rest) }
        #expect(WebCode.name(list + " Thea") == list + " Thea")
    }

    @Test func wordsLoseTagsAndSigns() {
        #expect(WebCode.words("Dumnezeu e <b>mare</b><br />") == "Dumnezeu e mare ")
        #expect(WebCode.words("&lt;br /&gt;Sfânt&nbsp;ești &#259; &#x103;") == " Sfânt ești ă ă")
        #expect(WebCode.words("United < Strong>We< /strong> Stand") == "United We Stand")
        #expect(WebCode.words("I know that<b>N.C. </b> it’s good") == "I know that it’s good")
        for words in ["Sfânt < se repetă x2 >", "<Ana@example.com>", "Tu & eu; noi", "R&B", "&nume;", "<3", "< I love You >", "< a doua oară >"] { #expect(WebCode.words(words) == words) }
        #expect(WebCode.words("Te iube& #351; te") == "Te iubește", "a reader that put spaces round the signs")
        #expect(WebCode.words("Aleluia ~&,\"~azi") == "Aleluia azi")
    }

    @Test func aTagBetweenTwoChords() {
        func names(_ sym: String) -> [String] { WebCode.chords(SongChord(sym: sym, pos: 4)).map(\.sym) }
        #expect(names("G]<div class=\"chord\">D/F#") == ["G", "D/F#"] && names("<div class=\"chord\">C") == ["C"] && names("[Am7") == ["Am7"])
        #expect(names("As<div class=\"chord\">D/B") == ["Asus", "D/B"], "cut off by it")
        #expect(names("As") == ["As"] && names("(de 2 ori -> E)") == ["(de 2 ori -> E)"])
        #expect(WebCode.chords(SongChord(sym: "C<div>F", pos: 4)).map(\.pos) == [4, 4])
    }

    /// The other half of a chord stood behind the last word of its line.
    @Test func aChordCutInTwoIsOne() {
        func line(_ text: String, _ chords: String...) -> String? {
            var song = version([("v1", "1", [""])])
            song.sections[0].lines = [SongLine(text: text, chords: chords.map { SongChord(sym: $0, pos: 5) })]
            return tidied(song).map { shown($0.sections[0].lines)[0] }
        }
        let tag = "<div class=\"chord\">"
        #expect(line("Sfântus4", "As\(tag)D/B") == "Asus4@5 D/B@5|Sfânt")
        #expect(line("Sfânt/F#", "D\(tag)A") == "D/F#@5 A@5|Sfânt")
        #expect(line("Sfânt[D", "[Em") == "Em@5 D@5|Sfânt")
        #expect(line("Sfântule", "[Am7") == "Am7@5|Sfântule" && line("Sfânt mare", "G\(tag)C") == "G@5 C@5|Sfânt mare", "words stay")
        // A word that reads like a chord, and the end of one.
        #expect(line("Mare Amin", "[G") == "G@5|Mare Amin" && line("Mare sus", "D\(tag)G") == "D@5 G@5|Mare sus")
        #expect(line("Tu, Isus", "D\(tag)G") == "D@5 G@5|Tu, Isus")
    }

    /// Behind a line break, what is sung twice.
    @Test func aLineSungTwiceStays() {
        let song = tidied(version([("v1", "1", ["Mare ești\u{2028}Mare ești"]), ("v2", "2", ["Altă strofă", "Mare ești"])]))
        #expect(song?.sections.map { $0.lines.map(\.text) } == [["Mare ești", "Mare ești"], ["Altă strofă", "Mare ești"]])
    }

    /// The other stanzas once more, and the programs of the page.
    @Test func thePageBehindAStanza() throws {
        let page = "Dumnezeu e mare\n      \nA doua strofă\nși sfârșitul ei\n document.addEventListener('x', function() { go(); });"
        let song = try #require(tidied(version([("v1", "1", ["Prima strofă", page, "A doua strofă"]), ("v2", "2", ["A doua strofă", "și sfârșitul ei"])])))
        #expect(song.sections.map { $0.lines.map(\.text) } == [["Prima strofă", "Dumnezeu e mare"], ["A doua strofă", "și sfârșitul ei"]])
        // Another stanza of that song, and one that ends like a part of one line.
        let apart = try #require(tidied(version([("v1", "1", ["Prima strofă", page]), ("v2", "2", ["Mare ești\nDoamne Sfânt", "Te laud mereu"])])))
        #expect(apart.sections[1].lines.map(\.text) == ["Mare ești", "Doamne Sfânt", "Te laud mereu"])
        let short = try #require(tidied(version([("v1", "1", ["Cântăm Domnului", "Mare ești\u{2028}Slavă Ție"]), ("c1", "Refren", ["Slavă Ție"]), ("v2", "2", ["A doua strofă"])])))
        #expect(short.sections[0].lines.map(\.text) == ["Cântăm Domnului", "Mare ești", "Slavă Ție"])
        // What is nowhere else stays, each line with its chords.
        var other = version([("v1", "1", ["Unu"])])
        other.sections[0].lines = [SongLine(text: "Doamne mare\n  Te iubesc", chords: [SongChord(sym: "G", pos: 7), SongChord(sym: "D", pos: 17)])]
        #expect(shown(tidied(other)?.sections[0].lines ?? []) == ["G@7|Doamne mare", "D@3|Te iubesc"])
    }

    /// A tag round the name of a part is what tells that it is one.
    @Test func aNameInTagsIsAName() {
        let song = tidied(version([("v1", "1", ["<b>Verso 1</b>", "Grande es", "<b>Final</b>", "Siempre <i>es</i>"])]))
        #expect(song?.sections.map { $0.lines.map(\.text) } == [["Grande es"], ["Siempre es"]] && song?.sections.last?.type == "ending")
    }

    @Test func addressesGoToTheNotes() {
        for line in ["https: /www. youtube. com/watch? v=rFd0T8", "httpswww.youtube.com/watch?v=aM", "L: https: /youtu. be/P_47", "Www. Exemplu. ro", "exemplu.ro", "Resursă preluată de pe youtube", "Partitura o cereți la [email protected]", "(Versuri de la: http://www.exemplu.ro/)"] {
            let song = tidied(version([("v1", "1", ["Unu este Domnul", line])]))
            #expect(song?.sections[0].lines.map(\.text) == ["Unu este Domnul"] && song?.notes == line && Version.maySayMore(line, isDeck: false), "\(line)")
        }
        #expect(tidied(version([("v1", "1", ["Unu este Domnul", "Puteți asculta aici:", "http://exemplu.ro/a"])]))?.notes == "Puteți asculta aici:\nhttp://exemplu.ro/a")
        #expect(tidied(version([("v1", "1", ["Youth of the world", "Ce minune.Romania"])])) == nil)
        let owned = tidied(version([("v1", "1", ["Unu este Domnul", "© 2005 Some House (adm. at www.example.com) excluding"])]))
        #expect(owned?.copyright == "© 2005 Some House (adm. at www.example.com) excluding" && owned?.notes == "")
        #expect(tidied(version([("v1", "1", ["Unu", "From: [email\u{A0}protected] (Ana)"])]))?.sections[0].lines.map(\.text) == ["Unu"])
    }

    /// The song says it with other spaces.
    @Test func theSameCopyrightIsNoNote() {
        var song = version([("v1", "1", ["Unu este Domnul", "© 2005 Some House"])])
        song.copyright = "©2005 Some House. All rights reserved"
        #expect(tidied(song)?.notes == "" && tidied(song)?.copyright == song.copyright)
    }
}

@MainActor @Suite("Lines that are not sung, in a library", .serialized)
struct UnsungLibraryTests {
    private static let before: [(key: String, label: String, lines: [String])] = [
        ("v1", "Strofa 1", ["Capo 2", "G        D", "Primul rând al cântecului de probă", "merge pe câmpul verde", "Refren:", "C", "Cântăm cu toții laolaltă", "© 1998 Some House"])]
    private static let after = ["Primul rând al cântecului de probă\nmerge pe câmpul verde", "Cântăm cu toții laolaltă"]

    private func library(_ name: String) throws -> (container: ModelContainer, folder: URL, song: UUID) {
        let folder = try libraryFolder(name), schema = Schema(versionedSchema: SchemaV2.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "library.store")))
        let context = ModelContext(container), song = Song(title: "Cântec de probă"), version = SongVersion(name: "Original", order: 0, language: "ro")
        context.insert(song)
        version.song = song
        (song.language, song.notes) = ("ro", "A mea")
        for (index, part) in Self.before.enumerated() {
            SongSection(sectionKey: part.key, type: "verse", label: part.label, order: index, lines: part.lines.map { SongLine(text: $0) }).version = version
        }
        song.originalVersionID = version.id.uuidString
        song.rebuildFlattenedCache(in: context)
        try context.save()
        return (container, folder, song.id)
    }

    private func file(in folder: URL, title: String = "Cântec de probă", chords: Bool = true) throws -> URL {
        let lines = Self.before[0].lines.filter { chords || !["G        D", "C"].contains($0) }.map { ["text": $0] }
        let song: [String: Any] = ["title": title, "language": "ro", "versions": [["name": "Original", "sections": [["id": "v1", "type": "verse", "label": "Strofa 1", "order": 0, "lines": lines]]]]]
        let url = folder.appending(path: "\(UUID().uuidString).tpsong")
        try JSONSerialization.data(withJSONObject: ["format": "TopPresenter Song", "schemaVersion": "1.0.0", "song": song]).write(to: url)
        return url
    }

    @Test func theyAreTakenOutOfTheLibraryOnce() async throws {
        let (container, _, id) = try library("unsung")
        let actor = LibraryMaintenanceActor(modelContainer: container)
        func correct() async throws -> LetterCorrection.Outcome { try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false }) }
        #expect(try await correct().songs == 1)
        #expect(try await correct() == .init())
        let song = try #require(ModelContext(container).fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first), version = try #require(song.activeVersion)
        #expect(version.sortedSections.map(\.plainText) == Self.after && version.sortedSections.map(\.type) == ["verse", "chorus"])
        #expect(version.sortedSections.map { $0.lines[0].chords.map(\.sym) } == [["G", "D"], ["C"]])
        #expect(song.sortedVerses.map(\.text) == Self.after && version.capo == 2)
        #expect(song.copyright == "© 1998 Some House" && version.copyright == song.copyright && song.notes == "A mea")
        #expect(!song.searchText.contains("capo") && song.searchText.contains("laolalt"))
        #expect(buildSongSlides(version: version, maxLines: 6, bilingual: false, language: nil).map(\.text) == Self.after)
    }

    /// "Eº" stays in an English arrangement, and the search text of a Romanian
    /// song has its words too: that alone is no song that was corrected.
    @Test func aSongWithAnArrangementInEnglishIsCorrectedOnce() async throws {
        let (container, _, id) = try library("unsung-english"), context = ModelContext(container)
        let song = try #require(context.fetch(FetchDescriptor<Song>()).first), version = SongVersion(name: "English", order: 1)
        song.language = "ro"
        version.language = "en"
        version.song = song
        SongSection(sectionKey: "v1", type: "verse", label: "1", order: 0, lines: [SongLine(text: "Friends are friends Eº forever")]).version = version
        song.rebuildFlattenedCache(in: context)
        try context.save()
        let actor = LibraryMaintenanceActor(modelContainer: container)
        func correct() async throws -> LetterCorrection.Outcome { try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false }) }
        #expect(try await correct().songs == 1)
        #expect(try await correct() == .init())
        let after = try #require(ModelContext(container).fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first)
        #expect(after.sortedVersions.last?.sections.first?.plainText == "Friends are friends Eº forever")
    }

    /// The text of the template and the numbers of the slides, in one go: the
    /// rows deleted for the first stood among those read for the second.
    @Test func aDeckLosesItsTemplateAndItsNumbers() async throws {
        let (container, _, id) = try library("unsung-deck"), context = ModelContext(container)
        let song = try #require(context.fetch(FetchDescriptor<Song>()).first), version = try #require(song.activeVersion)
        for section in version.sections { context.delete(section) }
        let slides = [["Click to edit Master title style"], ["Primul rând al cântecului", "1", "519"], ["Cântăm cu toții", "R", "519"], ["Al doilea rând al cântecului", "2", "519"], ["Cântăm cu toții", "R", "519"]]
        for (index, lines) in slides.enumerated() { SongSection(sectionKey: "v\(index + 1)", type: "verse", label: "\(index + 1)", order: index, lines: lines.map { SongLine(text: $0) }).version = version }
        song.sourceFile = "519 Cântec de probă.ppt"
        try context.save()
        let told = Mutex<[Set<UUID>]>([])
        let watch = NotificationCenter.default.addObserver(forName: .songsWereReplaced, object: nil, queue: nil) { note in
            let songs = note.userInfo?["songs"] as? Set<UUID> ?? []
            told.withLock { $0.append(songs) }
        }
        defer { NotificationCenter.default.removeObserver(watch) }
        _ = try await LibraryMaintenanceActor(modelContainer: container).correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false })
        let after = try #require(ModelContext(container).fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first)
        #expect(after.activeVersion?.sortedSections.map(\.plainText) == ["Primul rând al cântecului", "Cântăm cu toții", "Al doilea rând al cântecului"])
        #expect(after.sortedVerses.map(\.text) == ["Primul rând al cântecului", "Cântăm cu toții", "Al doilea rând al cântecului"])
        #expect(told.withLock { $0.contains([id]) }, "a window that shows it is told")
    }

    /// The song of a library that was not corrected is the one in the file.
    @Test func theSameFileIsTheSameSong() async throws {
        let (container, folder, id) = try library("unsung-again")
        func add(_ file: URL) async -> ImportService.SongBatchResult {
            await ImportService.importSongItems(urls: [file], collectionName: "Test", modelContext: ModelContext(container), duplicateResolution: .addAsVersion)
        }
        #expect(await add(try file(in: folder)).skipped.count == 1)
        // By the words that are in the library, chords and all.
        #expect(await add(try file(in: folder, title: "Alt nume")).skipped.count == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Song>()).map(\.id) == [id])
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<SongVersion>()) == 1)
    }

    /// Its fields, its words and the names of its chords, and the search with them.
    @Test func whatAPageLeftGoesFromALibrary() async throws {
        let (container, _, id) = try library("unsung-web"), context = ModelContext(container)
        let song = try #require(context.fetch(FetchDescriptor<Song>()).first), version = try #require(song.activeVersion), section = try #require(version.sections.first)
        (song.title, song.copyright, song.author) = ("C&#226;ntec", "copyright/\">Copyright", "writer/\">Ana Pop")
        (version.copyright, version.authorWords) = ("copyright\">", "Link\">")
        section.lines = [SongLine(text: "Doamne sfânt", chords: [SongChord(sym: "G]<div class=\"chord\">D", pos: 0)])]
        song.rebuildFlattenedCache(in: context)
        try context.save()
        let actor = LibraryMaintenanceActor(modelContainer: container)
        func correct() async throws -> LetterCorrection.Outcome { try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false }) }
        #expect(try await correct().songs == 1)
        #expect(try await correct() == .init())
        let after = try #require(ModelContext(container).fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first)
        #expect(after.title == "Cântec" && after.copyright.isEmpty && after.author == "Ana Pop" && after.activeVersion?.copyright == "" && after.activeVersion?.authorWords == "")
        #expect(after.activeVersion?.sections.first?.lines == [SongLine(text: "Doamne sfânt", chords: [SongChord(sym: "G", pos: 0), SongChord(sym: "D", pos: 0)])])
        #expect(after.searchText.contains("cântec") && !after.searchText.contains("writer"))
    }

    /// No line of it says so: its choruses have to be looked at together.
    @Test func aStanzaInAChorusIsFoundInALibrary() async throws {
        let (container, _, id) = try library("unsung-chorus"), context = ModelContext(container)
        let song = try #require(context.fetch(FetchDescriptor<Song>()).first), version = try #require(song.activeVersion)
        for section in version.sections { context.delete(section) }
        let chorus = ["Cântăm cu toții laolaltă", "și azi și mâine", "și în veci"], stanza = ["Al doilea rând al cântecului", "merge pe câmpul verde"], first = ["Primul rând al cântecului", "merge pe munte"]
        for (index, lines) in [first, chorus + stanza, chorus].enumerated() { SongSection(sectionKey: "p\(index + 1)", type: index == 0 ? "verse" : "chorus", label: index == 0 ? "1" : "Refren", order: index, lines: lines.map { SongLine(text: $0) }).version = version }
        try context.save()
        let actor = LibraryMaintenanceActor(modelContainer: container)
        func correct() async throws -> LetterCorrection.Outcome { try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false }) }
        #expect(try await correct().songs == 1)
        #expect(try await correct() == .init())
        let after = try #require(ModelContext(container).fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first)
        #expect(after.activeVersion?.sortedSections.map { $0.lines.map(\.text) } == [first, chorus, stanza])
    }

    /// Chords for a song whose parts are not cut yet.
    @Test func chordsFindThePartsTheyAreFor() async throws {
        let (container, folder, id) = try library("unsung-chords")
        let context = ModelContext(container), section = try #require(context.fetch(FetchDescriptor<SongSection>()).first)
        section.lines = section.lines.filter { !["G        D", "C"].contains($0.text) }
        try context.save()
        _ = await ImportService.importSongItems(urls: [try file(in: folder)], collectionName: "Test", modelContext: ModelContext(container), duplicateResolution: .addAsVersion)
        let song = try #require(ModelContext(container).fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first)
        #expect(song.versions.count == 1 && song.sortedVerses.map(\.text) == Self.after)
        #expect(song.activeVersion?.sortedSections.map { $0.lines[0].chords.map(\.sym) } == [["G", "D"], ["C"]])
    }
}
