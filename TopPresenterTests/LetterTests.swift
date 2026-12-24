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
        #expect(RomanianLetters(language: "es")("Señor, canción, 1º") == "Señor, canción, 1º")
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
    @Test func theLibraryIsCorrectedOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "letters-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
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
        func correct() async throws -> LetterCorrection.Outcome {
            try await actor.correctLetters(onPlanned: { _ in }, onProgress: { _ in }, onFraction: { _ in }, isCancelled: { false })
        }
        #expect(try await correct() == .init(songs: 1, bibles: 1))
        #expect(try await correct() == .init(), "nothing is left to do")

        let after = ModelContext(container)
        func read(_ song: Song) throws -> Song {
            let id = song.id
            return try #require(try after.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })).first)
        }
        let first = try read(one), line = try #require(first.versions.first?.sections.first?.lines.first)
        #expect(first.title == "Și cânt" && line.text == "către țara mea" && line.chords.map(\.pos) == [6] && line.translations == ["tr": "şarkı"])
        #expect(first.verses.map(\.text) == ["către țara mea"] && first.searchText.contains("către țara mea"))
        #expect(try read(two).title == "Irmã" && read(three).versions.first?.sections.first?.plainText == "şarkı" && read(four).title == "Curat")
        #expect(try after.fetch(FetchDescriptor<Songbook>()).map(\.name) == ["Cartea creștină"], "one book under two spellings")
        #expect(try read(one).songbook?.name == "Cartea creștină" && read(two).songbook?.name == "Cartea creștină")
        #expect(try after.fetch(FetchDescriptor<SongCollection>()).map(\.name) == ["Cântãri și imnuri"])

        let module = try #require(try after.fetch(FetchDescriptor<BibleModule>()).first { $0.abbreviation == "PRB" })
        let book = try #require(module.books.first), chapter = try #require(book.chapters.first)
        #expect(module.name == "Probă" && book.name == "Nașterea" && chapter.headings.map(\.text) == ["Facerea lumii și"])
        #expect(chapter.sortedVerses.map(\.text) == ["La început, și 1", "Pământul era pustiu", "La început, și 3"])
        #expect(chapter.sortedVerses.map { $0.runs.map(\.text).joined() } == chapter.sortedVerses.map(\.text))
        #expect(module.importDate > before, "its verse index is made again")
        #expect(try after.fetch(FetchDescriptor<BibleModule>()).first { $0.abbreviation == "KJV" }?.importDate == other.importDate)
    }
}
