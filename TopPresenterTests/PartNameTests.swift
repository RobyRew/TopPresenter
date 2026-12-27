//
//  PartNameTests.swift
//  TopPresenterTests
//
//  What the slides call the parts of a song, and the books of the Bible: in the
//  language of what is shown.
//

import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@Suite("Parts of a song — named in its language", .serialized)
@MainActor
struct PartNameTests {
    private let types = ["verse", "chorus", "verse", "chorus", "bridge"]

    private func texts(_ language: String?, _ style: SongPartName.Style = .place, _ types: [String]? = nil) -> [String] {
        SongSectionLabeling.names(forTypes: types ?? self.types, storedLabels: ["Verse 1", "Chorus", "Verse 2", "Chorus", "Bridge"], language: language).map { $0.text(style) }
    }

    /// Settings of the test, and what was there before afterwards.
    private func with(_ words: String?, switchedOff: Bool = false, _ body: () throws -> Void) rethrows {
        let defaults = TextSettings.defaults, before = (defaults.object(forKey: TextSettings.partWords), defaults.object(forKey: TextSettings.labelsInAppLanguage))
        defer {
            defaults.set(before.0, forKey: TextSettings.partWords)
            defaults.set(before.1, forKey: TextSettings.labelsInAppLanguage)
        }
        defaults.set(words, forKey: TextSettings.partWords)
        defaults.set(switchedOff ? false : nil, forKey: TextSettings.labelsInAppLanguage)
        try body()
    }

    @Test func aVerseSaysItsPlaceAndAChorusItsName() {
        #expect(texts("ro", .place, ["verse", "chorus", "verse"]) == ["1/2", "Refren", "2/2"])
        #expect(texts("en") == ["1/2", "Chorus 1", "2/2", "Chorus 2", "Bridge"])
        #expect(texts("ro") == ["1/2", "Refren 1", "2/2", "Refren 2", "Punte"])
        #expect(texts("es", .place, ["chorus"]) == ["Estribillo"])
        #expect(texts("de", .place, ["chorus"]) == ["Refrain"])
        #expect(texts("ru", .place, ["chorus"]) == ["Припев"])
    }

    @Test func aBoxWritesThemInItsOwnWay() {
        #expect(texts("ro", .placeColon) == ["1/2", "Refren 1:", "2/2", "Refren 2:", "Punte:"])
        #expect(texts("ro", .name) == ["Strofa 1", "Refren 1", "Strofa 2", "Refren 2", "Punte"])
        #expect(texts("ro", .nameColon) == ["Strofa 1:", "Refren 1:", "Strofa 2:", "Refren 2:", "Punte:"])
        #expect(texts("ro", .full) == ["Strofa 1/2", "Refren 1", "Strofa 2/2", "Refren 2", "Punte"])
        // One verse alone has no place to tell.
        #expect(texts("ro", .place, ["verse"]) == ["Strofă"])
        #expect(texts("ro", .placeColon, ["verse"]) == ["Strofă:"])
        #expect(texts(nil, .nameColon) == ["Verse 1", "Chorus", "Verse 2", "Chorus", "Bridge"], "as the song says it, whatever the box")
    }

    @Test func everyLanguageHasAWordForEveryKind() {
        for language in SongLanguage.all {
            for kind in SongSectionKind.allCases { #expect(!kind.word(in: language).isEmpty, "\(language) \(kind)") }
            #expect(SongLanguage.amen(language).hasSuffix("."))
        }
        #expect(SongLanguage.code("ro-RO") == "ro")
        #expect(SongLanguage.code("ron") == "ro")
        #expect(SongLanguage.code("RUM") == "ro" || SongLanguage.code("RUM") == nil)
        #expect(SongLanguage.code("") == nil)
        #expect(SongLanguage.code("xx") == nil)
        #expect(SongLanguage.amen("ro") == "Amin.")
        #expect(SongLanguage.amen("en-GB") == "Amen.")
    }

    private func slides(_ language: String, _ words: [String] = ["Mare ești Tu", "Aleluia", "Bun ești Tu"]) throws -> (ModelContainer, [SongSlide]) {
        let container = try memoryContainer(), song = Song(title: "Proba")
        container.mainContext.insert(song)
        let version = SongVersion(name: "Original", order: 0, language: language)
        version.song = song
        for (place, (key, type)) in [("v1", "verse"), ("c", "chorus"), ("v2", "verse")].enumerated() {
            SongSection(sectionKey: key, type: type, label: "(\(key))", order: place, lines: [SongLine(text: words[place])]).version = version
        }
        return (container, buildSongSlides(song: song, version: version, maxLines: 6, bilingual: false, language: nil, bracket: "none", countStyle: "times"))
    }

    @Test func theSongsLanguageIsWhatCounts() throws {
        try with(nil) { () throws in
            #expect(try slides("ro").1.map(\.label) == ["1/2", "Refren", "2/2"])
            #expect(try slides("en").1.map(\.label) == ["1/2", "Chorus", "2/2"])
            #expect(try slides("ron").1.map(\.label)[1] == "Refren")
            // It does not say: its words do.
            let words = ["Tot ce am și tot ce sunt Îți aduc Ție, Doamne, în fiecare zi", "Cântați Domnului o cântare nouă, toți locuitorii pământului", "Pentru că bun este Domnul și îndurarea Lui ține în veci"]
            #expect(try slides("", words).1.map(\.label)[1] == "Refren")
        }
    }

    /// Arrangement 2 of an English song, with Romanian words, was sung with "Chorus".
    @Test func aTranslationIsNamedInItsOwnLanguage() throws {
        try with(nil) {
            let words = ["Tot ce am și tot ce sunt Îți aduc Ție, Doamne, în fiecare zi", "Cântați Domnului o cântare nouă, toți locuitorii pământului", "Pentru că bun este Domnul și îndurarea Lui ține în veci"]
            let (container, _) = try slides("en"), context = container.mainContext
            let song = try #require(try context.fetch(FetchDescriptor<Song>()).first)
            song.language = "en"
            let second = SongVersion(name: "Română", order: 1)
            second.song = song
            for (place, (key, type)) in [("v1", "verse"), ("c", "chorus"), ("v2", "verse")].enumerated() {
                SongSection(sectionKey: key, type: type, label: key, order: place, lines: [SongLine(text: words[place])]).version = second
            }
            @MainActor func labels() -> [String] { buildSongSlides(version: second, maxLines: 6, bilingual: false, language: nil).map(\.label) }
            #expect(song.activeVersion?.id != second.id)
            #expect(labels()[1] == "Refren")
            // What it still holds from an import, corrected in the original since.
            second.language = "de"
            #expect(labels()[1] == "Refren")
            second.overridesMetadata = true
            #expect(labels()[1] == "Refrain")
        }
    }

    @Test func theHistoryCountsInTheWordsOfTheApp() {
        let german = SongPartName(kind: .chorus, number: 2, count: 2, language: "de")
        #expect(german.text() == "Refrain 2")
        #expect(german.recorded == SongPartName(kind: .chorus, number: 2, count: 2).text())
        #expect(SongPartName(kind: .verse, number: 1, count: 3, language: "de").recorded == "1/3")
        #expect(SongPartName(kind: .chorus, written: "Cor", language: nil).recorded == "Cor")
    }

    @Test func theSettingSaysInWhoseWords() throws {
        try with("app") { () throws in #expect(try slides("de").1[1].label == SongSectionKind.chorus.localizedName) }
        try with("file") { () throws in #expect(try slides("de").1.map(\.label) == ["(v1)", "(c)", "(v2)"]) }
        try with("song") { () throws in #expect(try slides("de").1[1].label == "Refrain") }
        // Somebody who had the switch off until now wanted the words of the file.
        try with(nil, switchedOff: true) { () throws in #expect(try slides("de").1[1].label == "(c)") }
        try with("song", switchedOff: true) { () throws in #expect(try slides("de").1[1].label == "Refrain") }
    }
}

@Suite("Books of the Bible — short names")
struct ShortBookNameTests {
    @Test(arguments: ["en", "ro", "es", "fr", "de", "ru"])
    func eachBookHasOneOfItsOwn(_ language: String) {
        let names = (1...66).compactMap { BibleBookLocalization.name(number: $0, language: language) }
        let short = names.compactMap { BibleBookLocalization.shortName(of: $0, language: language) }
        #expect(short.count == 66)
        #expect(Set(short).count == 66, "two books would be one button")
        #expect(short.allSatisfy { !$0.isEmpty && $0.count <= 6 })
    }

    /// Beside a Romanian translation the buttons were English.
    @Test @MainActor func theButtonIsInTheLanguageOfTheNameBesideIt() {
        for (name, english, short) in [("Geneza", "Genesis", "Gen"), ("1 Împărați", "1 Kings", "1Împ"), ("Iacov", "James", "Iac")] {
            let book = BibleBook(name: name, bookNumber: 1, testament: "OT", nameEnglish: english)
            #expect(book.displayAbbreviation(language: "ro") == short)
            #expect(book.displayAbbreviation(language: "en") == BibleBookLocalization.shortName(of: english, language: "en"))
        }
        // Typed, it opens that one: "Jud" is Judges.
        for language in ["en", "ro", "es", "fr", "de", "ru"] {
            let books = (1...66).compactMap { number in
                BibleBookLocalization.name(number: number, language: language).map { name in
                    BookIndexEntry(moduleID: UUID(), bookNumber: number, name: name, folded: searchFold(name), abbreviationFolded: "", chapterCount: 150)
                }
            }
            for book in books {
                let short = BibleBookLocalization.shortName(of: book.name, language: language) ?? ""
                #expect(BibleReferenceParser.parse("\(short) 1", books: books)?.bookNumber == book.bookNumber, "\(language) \(short)")
            }
        }
        // The file abbreviates in English what it names in Romanian.
        let kings = BibleBook(name: "1 Împărați", bookNumber: 11, testament: "OT", abbreviation: "1Kgs")
        #expect(kings.displayAbbreviation(language: "ro") == "1Împ")
    }
}
