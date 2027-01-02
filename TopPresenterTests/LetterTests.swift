//
//  LetterTests.swift
//  TopPresenterTests
//
//  ş and ţ, and the letters that stand for Romanian ones.
//

import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@Suite("Romanian letters")
struct RomanianLetterTests {
    @Test func theLettersOfToday() {
        let any = RomanianLetters(language: ""), romanian = RomanianLetters(language: "ro")
        #expect(any("Şi ţara, Ţie; şi cãtre") == "Și țara, Ție; și cãtre")
        #expect(romanian("Şi cãtre viaþa ta, ǎsta") == "Și către viața ta, ăsta")
        // As two characters.
        #expect(any("s\u{326}i s\u{327}i t\u{326}ie") == "și și ție")
        #expect(any("s\u{326}i").count == 2)
        #expect(romanian("Paºii noºtri; ºi oraº, 1º, nº 5, 3ª") == "Pașii noștri; și oraș, 1º, nº 5, 3ª")
        #expect(any("Să fie, ca și până aici — „așa”") == "Să fie, ca și până aici — „așa”")
        #expect(any("") == "" && romanian("ş") == "ș")
    }

    @Test func otherLanguagesKeepTheirs() {
        #expect(RomanianLetters(language: "tr")("şarkı, taş") == "şarkı, taş")
        #expect(RomanianLetters(language: "pt")("Não há irmã como tu") == "Não há irmã como tu")
        #expect(RomanianLetters(language: "ro", sample: "Não há outro")("irmã") == "irmã", "marked as Romanian, as many are")
        #expect(RomanianLetters(language: "ro", sample: "NÃO HÁ OUTRO")("irmã") == "irmã")
        #expect(RomanianLetters(language: "es")("Señor, canción, 1º") == "Señor, canción, 1º")
        #expect(RomanianLetters(language: "aze")("şam") == "şam" && RomanianLetters(language: "tur")("şam") == "şam")
        let bible = RomanianLetters(language: "ro", verses: 900, portuguese: 700), slip = RomanianLetters(language: "ro", verses: 900, portuguese: 2)
        #expect(bible("irmã") == "irmã" && slip("cãtre") == "către")
    }

    @Test func aNameIsNotAWord() {
        let clean = RomanianLetters(language: "ro", sample: "Și cânt către Tine"), mixed = RomanianLetters(language: "ro", sample: "Şi cânt cãtre Tine")
        #expect(clean.name("João Ferreira, Ştefan") == "João Ferreira, Ștefan")
        #expect(clean.name("Þorsteinn, Conceição") == "Þorsteinn, Conceição")
        #expect(mixed.name("Cotãrlã") == "Cotărlă" && mixed.name("João") == "João")
    }

    @Test func eachArrangementByItsOwnWords() {
        func version(_ language: String, _ text: String) -> SongImportVersion {
            SongImportVersion(name: "Şi", songbookName: "Cântãri şi", language: language, source: "https://example.org/Glorie-Ţie",
                              sections: [SongImportSection(sectionKey: "v1", type: "verse", label: "1", order: 0, lines: [SongLine(text: text)])])
        }
        let result = SongImportResult(title: "Mãreţ", author: "", copyright: "", ccliNumber: "", key: "", tempo: "", songNumber: "", tags: "", verses: [], language: "ro",
                                      versions: [version("", "cãtre ţarã"), version("pt", "Não há irmã"), version("ro", "Não, irmã")])
        let record = SongRecord(result)
        #expect(record.versions.map { $0.sections[0].lines[0].text } == ["către țară", "Não há irmã", "Não, irmã"])
        #expect(record.versions.allSatisfy { $0.source == "https://example.org/Glorie-Ţie" }, "an address is not a text")
        #expect(record.versions.allSatisfy { $0.songbookName == "Cântãri și" })
    }

    @Test func aSongAsItIsImported() throws {
        let line = SongLine(text: "Şi ţie-ţi cânt", chords: [SongChord(sym: "G", pos: 3)], translations: ["en": "And to you", "tr": "şarkı"])
        let result = SongImportResult(title: "Laudã Ţie", author: "Ştefan", copyright: "", ccliNumber: "", key: "", tempo: "", songNumber: "", tags: "",
                                      verses: [], language: "ro", themes: ["Cântări creştine 12"],
                                      versions: [SongImportVersion(name: "Original", arrangement: ["ş1", "ş1"], sections: [
                                          SongImportSection(sectionKey: "ş1", type: "verse", label: "Strofã", order: 0, lines: [line]),
                                      ])])
        let record = SongRecord(result), version = try #require(record.versions.first), section = try #require(version.sections.first)
        #expect(record.title == "Laudă Ție" && record.author == "Ștefan" && record.themes == ["Cântări creștine 12"])
        #expect(section.label == "Strofă" && section.lines[0].text == "Și ție-ți cânt" && section.lines[0].chords == line.chords)
        #expect(section.lines[0].translations == ["en": "And to you", "tr": "şarkı"])
        #expect(version.arrangement == [section.key, section.key], "the order names the section still")
        // Found as the same song as one with the old letters.
        #expect(SongText.digest("Şi ţie-ţi cânt cu toată inima mea şi acum") == SongText.digest("Și ție-ți cânt cu toată inima mea și acum"))
    }

    @Test func aBibleAsItIsImported() {
        var verse = BibleImportVerse(verseNumber: 1, text: "La început era Cuvântul, şi Cuvântul", runs: [VerseRun(text: "La început era Cuvântul, şi "), VerseRun(text: "Cuvântul", kind: "woc")])
        verse.footnotes = [BibleFootnote(marker: "a", text: "Ebr. rãšîţ")]
        var bible = BibleImportResult(moduleName: "Sfânta Scripturã", abbreviation: "SS", language: "ro", description: "", books: [
            BibleImportBook(name: "Faptele Apostolilor şi", bookNumber: 44, testament: "NT", chapters: [
                BibleImportChapter(chapterNumber: 1, verses: [verse], headings: [BibleHeading(beforeVerse: 1, text: "Naşterea")]),
            ]),
        ])
        bible.useTodaysLetters()
        let read = bible.books[0].chapters[0]
        #expect(bible.moduleName == "Sfânta Scriptură" && bible.books[0].name == "Faptele Apostolilor și")
        #expect(read.verses[0].text == "La început era Cuvântul, și Cuvântul" && read.verses[0].runs?.map(\.text).joined() == read.verses[0].text)
        #expect(read.headings?.first?.text == "Nașterea" && read.verses[0].footnotes?.first?.text == "Ebr. rãšîț", "ã is another language's in a note")
    }
}

@MainActor
@Suite("Romanian letters — what is in the library", .serialized)
struct LetterCorrectionTests {
    /// Earlier versions read a stanza of a PowerPoint file as one line, with the
    /// file's own sign for a line break left in it.
    @Test func linesThatRunTogetherAreSeparated() async throws {
        let folder = try libraryFolder("lines")
        let schema = Schema(versionedSchema: SchemaV2.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "library.store")))
        let context = container.mainContext, song = Song(title: "O, ce veste"), version = SongVersion(name: "Original", order: 0, language: "en")
        context.insert(song)
        version.song = song
        let section = SongSection(sectionKey: "v1", type: "verse", label: "1", order: 0,
                                  lines: [SongLine(text: "O, ce veste minunată\u{0B}În Betleem \u{0B}ni se-arată"), SongLine(text: "Că a născut", chords: [SongChord(sym: "G", pos: 0)])])
        section.version = version
        song.originalVersionID = version.id.uuidString
        song.rebuildFlattenedCache(in: context)
        section.plainText = "O, ce veste minunată\u{0B}În Betleem"
        try context.save()

        let apart = ["O, ce veste minunată", "În Betleem", "ni se-arată", "Că a născut"]
        #expect(section.lines.map(\.text) == apart, "read so before anything is written")
        #expect(section.linesJSON.contains("\\u000b"))
        #expect(SongText.opening("O, ce veste\u{0B}În Betleem") == "O, ce veste\nÎn Betleem")

        let actor = LibraryMaintenanceActor(modelContainer: container)
        let outcome = try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false })
        #expect(outcome.songs == 1)
        let after = try #require(try ModelContext(container).fetch(FetchDescriptor<SongSection>()).first)
        #expect(!after.linesJSON.contains("\\u000b") && after.plainText == "O, ce veste minunată\nÎn Betleem")
        #expect(after.lines.map(\.text) == apart && after.lines.last?.chords.map(\.sym) == ["G"])
        let again = try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false })
        #expect(again == .init())
    }

    /// Earlier versions read what PowerPoint writes in the empty boxes of a
    /// template as the first verse of the song.
    @Test func whatPowerPointWritesInAnEmptyBoxIsTakenOut() async throws {
        let folder = try libraryFolder("template")
        let schema = Schema(versionedSchema: SchemaV2.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "library.store")))
        let context = container.mainContext
        func song(_ title: String, _ parts: [(key: String, label: String, lines: [String])], order: [String] = []) -> UUID {
            let song = Song(title: title), version = SongVersion(name: "Original", order: 0, language: "en")
            context.insert(song)
            version.song = song
            version.arrangement = order
            for (index, part) in parts.enumerated() {
                SongSection(sectionKey: part.key, type: part.key.hasPrefix("c") ? "chorus" : "verse", label: part.label, order: index,
                            lines: part.lines.map { SongLine(text: $0) }).version = version
            }
            song.originalVersionID = version.id.uuidString
            song.rebuildFlattenedCache(in: context)
            return song.id
        }
        let template = ["O, ce valuri, de-ndurare", "O, ce valuri, de-ndurare", "Click to edit Master title style", "Click to edit Master text styles", "Second level", "Third level", "*"]
        let first = song("One", [("v1", "Verse 1", template), ("v2", "Verse 2", ["Holy"]), ("c", "Chorus", ["Glory"]), ("v3", "Verse 3", ["Worthy"])], order: ["v1", "v2", "c", "v3", "c"])
        let mixed = song("Two", [("v1", "Verse 1", ["Amen", "Click to edit Master title style", "www.example.org"]), ("v2", "Verse 2", ["Second level", "*"])])
        let bare = song("Three", [("v1", "Verse 1", ["Click to edit Master title style"])])
        let others = song("Four", [("v1", "Verse 1", ["Clic pentru editare stil titlu", "www.example.org"]),
                                   ("v2", "Verse 2", ["Click to edit the title text format", "Second Outline Level", "Ninth Outline Level", "example.org"]),
                                   ("v3", "Verse 3", ["Titelmasterformat durch Klicken bearbeiten", "Fünfte Ebene"]), ("v4", "Verse 4", ["Holy.", "Al treilea nivel"])])
        try context.save()

        let actor = LibraryMaintenanceActor(modelContainer: container)
        func correct() async throws -> LetterCorrection.Outcome {
            try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false })
        }
        #expect(try await correct().songs == 4)
        #expect(try await correct() == .init(), "nothing is left to do")

        let after = ModelContext(container)
        func read(_ id: UUID) throws -> Song { try #require(after.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first) }
        let one = try read(first), version = try #require(one.versions.first)
        #expect(version.sortedSections.map(\.label) == ["Verse 1", "Chorus", "Verse 2"])
        #expect(version.sortedSections.map(\.plainText) == ["Holy", "Glory", "Worthy"] && version.arrangement == ["v2", "c", "v3", "c"])
        #expect(one.sortedVerses.map(\.text) == ["Holy", "Glory", "Worthy"] && one.sortedVerses.map(\.label) == ["Verse 1", "Chorus", "Verse 2"])
        #expect(version.sortedSections.map(\.order) == [0, 1, 2] && one.sortedVerses.map(\.order) == [0, 1, 2], "what is left begins at 0")
        #expect(!one.searchText.contains("click to edit") && one.searchText.contains("worthy"))
        #expect(try read(mixed).versions.first?.sortedSections.map(\.plainText) == ["Amen", "Second level\n*"], "without the first line of a template the others stay")
        #expect(try read(bare).versions.first?.sortedSections.map(\.lines.count) == [0], "a song keeps one part")
        #expect(try read(others).versions.first?.sortedSections.map { "\($0.label): \($0.plainText)" } == ["Verse 1: Holy.\nAl treilea nivel"])
    }

    /// "1. …", "2. …" below each other in one part, as earlier versions read
    /// many PowerPoint files.
    @Test func stanzasThatStandInOnePartAreSeparated() async throws {
        let folder = try libraryFolder("stanzas")
        let schema = Schema(versionedSchema: SchemaV2.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "library.store")))
        let context = container.mainContext
        func song(_ title: String, _ parts: [String]) -> UUID {
            let song = Song(title: title), version = SongVersion(name: "Original", order: 0, language: "ro")
            context.insert(song)
            version.song = song
            for (index, part) in parts.enumerated() {
                SongSection(sectionKey: "v\(index + 1)", type: "verse", label: "Verse \(index + 1)", order: index,
                            lines: part.split(separator: "\n").map { SongLine(text: String($0)) }).version = version
            }
            song.originalVersionID = version.id.uuidString
            song.rebuildFlattenedCache(in: context)
            return song.id
        }
        let end = "\nDoamne, ce mult dorim\nCa acasă să fim\nLângă Domnul Isus"
        let sung = song("Casa noastră", ["1. Casa noastră e sus\nPregătită de Domnul" + end + "\n2. Sus e loc minunat\nPentru cei iertați" + end])
        let plain = song("Lucrarea", ["1. Lucrarea e a Ta\nTu ne-ai adus\n2. Tu mers-ai cel dintâi\nPrin suferinți"])
        let year = song("Psalm", ["⁶ Domnului cântați\n7. El este-mpăratul"]), two = song("Două", ["1. Una\n2. Alta", "Refren aici"])
        try context.save()

        let actor = LibraryMaintenanceActor(modelContainer: container)
        func correct() async throws -> LetterCorrection.Outcome {
            try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _, _ in }, onFraction: { _ in }, isCancelled: { false })
        }
        #expect(try await correct().songs == 2)
        #expect(try await correct() == .init(), "nothing is left to do")

        let after = ModelContext(container)
        func read(_ id: UUID) throws -> Song { try #require(after.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first) }
        let one = try read(sung), version = try #require(one.versions.first)
        #expect(version.sortedSections.map(\.sectionKey) == ["v1", "c", "v2"] && version.arrangement == ["v1", "c", "v2", "c"])
        #expect(version.sortedSections.map(\.plainText) == ["Casa noastră e sus\nPregătită de Domnul", String(end.dropFirst()), "Sus e loc minunat\nPentru cei iertați"])
        #expect(one.sortedVerses.map(\.text) == version.sortedSections.map(\.plainText) && one.sortedVerses.map(\.verseType) == ["verse", "chorus", "verse"])
        #expect(try read(plain).versions.first?.sortedSections.map(\.plainText) == ["Lucrarea e a Ta\nTu ne-ai adus", "Tu mers-ai cel dintâi\nPrin suferinți"])
        #expect(try read(year).versions.first?.sections.count == 1 && read(two).versions.first?.sections.count == 2, "left as they are")
    }

    @Test func onlyStanzasNumberedInTheirOrderAreSeparated() throws {
        func parts(_ text: String) -> [String]? {
            StanzaSplit.read(text.split(separator: "\n").map { SongLine(text: String($0)) }).map { outline in
                outline.sections.map { "\($0.sectionKey)×\($0.repeatCount): " + $0.lines.map(\.text).joined(separator: " | ") }
            }
        }
        #expect(parts("Una\nDoi\n2. Alta\nTrei") == ["v1×1: Una | Doi", "v2×1: Alta | Trei"], "the first without its number")
        #expect(parts("Una\nCor: Slavă\n2. Alta\nCor: Slavă") == ["v1×1: Una", "c×1: Slavă", "v2×1: Alta"])
        #expect(parts("Israel!\n1. Una\n2. Alta") == ["c×1: Israel!", "v1×1: Una", "v2×1: Alta"], "what stands above the first is the chorus")
        #expect(parts("1. Una\nR: Slavă\n2. Alta\nR:") == ["v1×1: Una", "c×1: Slavă", "v2×1: Alta"])
        #expect(parts("1. //: Una\nDoi ://\n2. Alta") == ["v1×2: Una | Doi", "v2×1: Alta"], "sung twice")
        #expect(parts("1. Una\n3. Alta") == nil && parts("1. Una\nDoi") == nil && parts("Una\n7. Alta") == nil && parts("10.000 de motive\nUna") == nil)
        #expect(parts("1. A\nB\nO, vino\nIar\n2. C\nD\nO, vino\nIar")?.count == 2, "two lines that come back are a rhyme")
        let chords = try #require(StanzaSplit.read([SongLine(text: "1. Una", chords: [SongChord(sym: "G", pos: 3)]), SongLine(text: "2. Alta")]))
        #expect(chords.sections.first?.lines.first?.chords.map(\.pos) == [0], "the chord stays over its word")
    }

    @Test func theLibraryIsCorrectedOnce() async throws {
        let folder = try libraryFolder("letters")
        let schema = Schema(versionedSchema: SchemaV2.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "library.store")))
        let context = container.mainContext

        let collection = SongCollection(name: "Cântãri şi imnuri", sourceFormat: "mixed"), old = Songbook(name: "Cartea creştină"), new = Songbook(name: "Cartea creștină")
        context.insert(collection); context.insert(old); context.insert(new)
        func song(_ title: String, _ language: String, _ lines: [SongLine], book: Songbook? = nil) -> Song {
            let song = Song(title: title), version = SongVersion(name: "Original", order: 0, language: language)
            context.insert(song)
            song.language = language
            song.collection = collection
            song.songbook = book
            version.song = song
            SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: lines).version = version
            song.originalVersionID = version.id.uuidString
            song.rebuildFlattenedCache(in: context)
            return song
        }
        // "Ş" as two characters: to Swift the same name as the corrected one.
        let apart = Songbook(name: "Imnuri s\u{326}i psalmi"), turkish = Songbook(name: "Şarkılar")
        context.insert(apart); context.insert(turkish)
        _ = song("Trei", "ro", [SongLine(text: "Trei")], book: apart)
        _ = song("Bir", "tr", [SongLine(text: "Bir")], book: turkish)
        let five = song("Viaþa mea", "ro", [SongLine(text: "viaþa mea")]), six = song("My life", "en", [SongLine(text: "My life")])
        let romanian = SongVersion(name: "Română", order: 1, language: "ro")
        context.insert(romanian)
        romanian.song = six
        SongSection(sectionKey: "v1", type: "verse", label: "1", order: 0, lines: [SongLine(text: "cãtre")]).version = romanian
        let one = song("Şi cânt", "ro", [SongLine(text: "cãtre ţara mea", chords: [SongChord(sym: "D", pos: 6)], translations: ["tr": "şarkı"])], book: old)
        let two = song("Irmã", "ro", [SongLine(text: "Não há outro, irmã")], book: new)
        let three = song("Șarkı", "tr", [SongLine(text: "şarkı")]), four = song("Curat", "ro", [SongLine(text: "Și ție")])
        let bible = BibleModule(name: "Probã", abbreviation: "PRB", language: "ro", sourceFormat: "test"), other = BibleModule(name: "KJV", abbreviation: "KJV", language: "en", sourceFormat: "test")
        for module in [bible, other] {
            context.insert(module)
            let book = BibleBook(name: "Naşterea", bookNumber: 1, testament: "OT"), chapter = BibleChapter(chapterNumber: 1, headingsJSON: BibleRichData.encode([BibleHeading(beforeVerse: 1, text: "Facerea lumii şi")]))
            book.module = module
            chapter.book = book
            for number in 1...3 {
                let text = module === bible ? (number == 2 ? "Pământul era pustiu" : "La început, şi \(number)") : "In the beginning"
                BibleVerse(verseNumber: number, text: text, runsJSON: BibleRichData.encode([VerseRun(text: text)])).chapter = chapter
            }
        }
        other.books.first?.name = "Genesis"
        other.books.first?.chapters.first?.headingsJSON = nil
        try context.save()
        let before = bible.importDate

        let actor = LibraryMaintenanceActor(modelContainer: container)
        final class Heard { var renamed: [String: String] = [:], bibles = 0 }
        let heard = Heard()
        func correct() async throws -> LetterCorrection.Outcome {
            try await actor.correctLetters(onPlanned: { _ in }, onProgress: { name, _ in if name == bible.name { heard.bibles += heard.renamed.count } }, onFraction: { _ in },
                                           onRenamed: { heard.renamed.merge($0) { $1 } }, isCancelled: { false })
        }
        let outcome = try await correct()
        #expect(outcome.songs == 3 && outcome.bibles == 1)
        #expect(heard.renamed == ["title:via-a-mea|mixed": "title:viata-mea|mixed"])
        #expect(heard.bibles == 1, "the history knew it before the Bibles began")
        #expect(try await correct() == .init(), "nothing is left to do")

        let after = ModelContext(container)
        func read(_ song: Song) throws -> Song {
            let id = song.id
            return try #require(after.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first)
        }
        #expect(try read(five).title == "Viața mea")
        #expect(try read(six).versions.first { $0.language == "ro" }?.sections.first?.plainText == "către")
        let first = try read(one), line = try #require(first.versions.first?.sections.first?.lines.first)
        #expect(first.title == "Și cânt" && line.text == "către țara mea" && line.chords.map(\.pos) == [6] && line.translations == ["tr": "şarkı"])
        #expect(first.verses.map(\.text) == ["către țara mea"] && first.searchText.contains("către țara mea"))
        #expect(try read(two).title == "Irmã" && read(three).versions.first?.sections.first?.plainText == "şarkı" && read(four).title == "Curat")
        #expect(try after.fetch(FetchDescriptor<Songbook>()).map(\.name).sorted() == ["Cartea creștină", "Imnuri și psalmi", "Şarkılar"], "one book under two spellings")
        #expect(try read(one).songbook?.name == "Cartea creștină" && read(two).songbook?.name == "Cartea creștină")
        #expect(try after.fetch(FetchDescriptor<SongCollection>()).map(\.name) == ["Cântãri și imnuri"])

        let module = try #require(after.fetch(FetchDescriptor<BibleModule>()).first { $0.abbreviation == "PRB" })
        let book = try #require(module.books.first), chapter = try #require(book.chapters.first)
        #expect(module.name == "Probă" && book.name == "Nașterea" && chapter.headings.map(\.text) == ["Facerea lumii și"])
        #expect(chapter.sortedVerses.map(\.text) == ["La început, și 1", "Pământul era pustiu", "La început, și 3"])
        #expect(chapter.sortedVerses.map { $0.runs.map(\.text).joined() } == chapter.sortedVerses.map(\.text))
        #expect(module.importDate > before, "its verse index is made again")
        #expect(try after.fetch(FetchDescriptor<BibleModule>()).first { $0.abbreviation == "KJV" }?.importDate == other.importDate)
    }
}
