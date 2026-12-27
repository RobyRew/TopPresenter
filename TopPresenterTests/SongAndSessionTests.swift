//
//  SongAndSessionTests.swift
//  TopPresenterTests
//
//  Song files, chords, the history and sessions.
//

import Testing
import Foundation
import AVFoundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - GOAT Song JSON round-trip + new importers

@MainActor struct SongGoatFormatTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    @Test func roundTripsRichSongThroughGoatJSON() throws {
        let ctx = try makeContext()
        let collection = SongCollection(name: "T", sourceFormat: "test")
        ctx.insert(collection)
        let song = Song(title: "Mare ești Tu", author: "Anon", copyright: "©", ccliNumber: "123", songNumber: "7")
        ctx.insert(song)
        song.collection = collection
        song.titles = ["How Great Thou Art"]
        song.language = "ro"
        song.themes = ["worship", "easter"]
        song.style = "imn"
        song.songbookNumber = "42"
        let book = Songbook(name: "Cântările Evangheliei", publisher: "X", language: "ro", year: "1990")
        ctx.insert(book)
        song.songbook = book

        let v = SongVersion(name: "Clasică", order: 0, language: "ro", key: "G", capo: 2, tempo: "72", timeSignature: "4/4")
        v.arrangement = ["v1", "c", "v1", "c"]
        v.song = song
        let s1 = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: [
            SongLine(text: "Mare ești Tu", chords: [SongChord(sym: "G", pos: 0)], translations: ["en": "How great Thou art"])
        ])
        s1.version = v
        let s2 = SongSection(sectionKey: "c", type: "chorus", label: "Refren", order: 1, lines: [
            SongLine(text: "Atunci cânt eu", chords: [SongChord(sym: "D", pos: 6)])
        ])
        s2.version = v
        try ctx.save()

        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let results = try TopPresenterSongImporter.allResults(from: Data(json.utf8))
        // Use plain `guard let` (not #require/#expect) to unwrap the rich structs — the
        // Swift Testing macros segfault copying a large optional struct here.
        guard let r = results.first else { #expect(Bool(false), "no song parsed"); return }

        #expect(r.title == "Mare ești Tu")
        #expect(r.titles.contains("How Great Thou Art"))
        #expect(r.language == "ro")
        #expect(r.themes.contains("easter"))
        #expect(r.style == "imn")
        let bookName = r.songbook?.name
        let bookNumber = r.songbook?.number
        #expect(bookName == "Cântările Evangheliei")
        #expect(bookNumber == "42")

        guard let rv = r.versions.first else { #expect(Bool(false), "no version parsed"); return }
        let key = rv.key
        let capo = rv.capo
        let arrangement = rv.arrangement
        let secCount = rv.sections.count
        let v1Sym = rv.sections.first { $0.sectionKey == "v1" }?.lines.first?.chords.first?.sym
        let v1Trans = rv.sections.first { $0.sectionKey == "v1" }?.lines.first?.translations["en"]
        #expect(key == "G")
        #expect(capo == 2)
        #expect(arrangement == ["v1", "c", "v1", "c"])
        #expect(secCount == 2)
        #expect(v1Sym == "G")
        #expect(v1Trans == "How great Thou art")
    }

    @Test func roundTripsPerVersionOverrides() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let ctx = ModelContext(container)
        let col = SongCollection(name: "T", sourceFormat: "test"); ctx.insert(col)
        let song = Song(title: "Mare ești Tu"); ctx.insert(song); song.collection = col

        let v0 = SongVersion(name: "Original", order: 0, key: "G"); v0.song = song
        let s0 = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: [SongLine(text: "Mare ești Tu")])
        s0.version = v0

        let v1 = SongVersion(name: "Spaniolă", order: 1); v1.song = song
        v1.overridesMetadata = true
        v1.displayTitle = "Grande eres Tú"
        v1.author = "Trad. X"
        v1.language = "es"
        v1.key = "A"
        let s1 = SongSection(sectionKey: "v1", type: "verse", label: "Estrofa", order: 0, repeatCount: 2, lines: [SongLine(text: "Grande eres Tú")])
        s1.version = v1
        try ctx.save()

        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let results = try TopPresenterSongImporter.allResults(from: Data(json.utf8))
        guard let r = results.first, r.versions.count >= 2 else { #expect(Bool(false), "missing versions"); return }

        let rv1 = r.versions[1]
        let overrides = rv1.overridesMetadata
        let dt = rv1.displayTitle
        let auth = rv1.author
        let lang = rv1.language
        let key = rv1.key
        let rep = rv1.sections.first?.repeatCount
        #expect(r.versions.count == 2)
        #expect(overrides == true)
        #expect(dt == "Grande eres Tú")
        #expect(auth == "Trad. X")
        #expect(lang == "es")
        #expect(key == "A")
        #expect(rep == 2)
    }

    @Test func chordProParsesChordsAndSections() {
        let content = """
        {title: Amazing Grace}
        {artist: John Newton}
        {key: G}
        {start_of_verse}
        [G]Amazing [G7]grace how [C]sweet the [G]sound
        {end_of_verse}
        {start_of_chorus}
        [D]Praise the [G]Lord
        {end_of_chorus}
        """
        let r = ChordProImporter.parse(content: content, fallbackTitle: "x")
        #expect(r.title == "Amazing Grace")
        #expect(r.key == "G")
        // Extract scalars before #expect (avoids the macro copying the whole struct).
        let sectionCount = r.versions.first?.sections.count
        let firstType = r.versions.first?.sections.first?.type
        let firstLine = r.versions.first?.sections.first?.lines.first?.text
        let firstChord = r.versions.first?.sections.first?.lines.first?.chords.first?.sym
        let lastType = r.versions.first?.sections.last?.type
        #expect(sectionCount == 2)
        #expect(firstType == "verse")
        #expect(firstLine == "Amazing grace how sweet the sound")
        #expect(firstChord == "G")
        #expect(lastType == "chorus")
    }

    @Test func plainTextSplitsStanzasAndDetectsChorus() {
        let content = """
        Strofa unu
        linia doi

        [Chorus]
        Refrenul aici
        înca o linie
        """
        let r = PlainTextSongImporter.parse(content: content, fallbackTitle: "Cant")
        #expect(r.title == "Cant")
        let sectionCount = r.versions.first?.sections.count
        let firstType = r.versions.first?.sections.first?.type
        let lastType = r.versions.first?.sections.last?.type
        let lastLineCount = r.versions.first?.sections.last?.lines.count
        #expect(sectionCount == 2)
        #expect(firstType == "verse")
        #expect(lastType == "chorus")
        #expect(lastLineCount == 2)
    }
}

// MARK: - Recursive bulk import + duplicate→version

@MainActor struct SongBulkImportTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    private func writeSong(_ title: String, verse: String = "Prima strofa", chorus: String = "Refren aici", to url: URL) throws {
        let xml = "<song><title>\(title)</title><lyrics>[V1]\n\(verse)\n[C]\n\(chorus)</lyrics></song>"
        try Data(xml.utf8).write(to: url)
    }

    @Test func recursiveImportFindsSongsInSubfolders() async throws {
        let context = try makeContext()
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("bulk-\(UUID().uuidString)")
        let sub = root.appendingPathComponent("Laszlo/Nesortate")
        try fm.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        try writeSong("Cantec Unu", to: root.appendingPathComponent("a.xml"))
        try writeSong("Cantec Doi", to: sub.appendingPathComponent("b.xml"))

        let result = await ImportService.importSongItems(urls: [root], collectionName: "Bulk", modelContext: context)
        #expect(result.importedTitles.count == 2)
        #expect(result.collection?.songs.count == 2)
    }

    @Test func duplicateImportAddsAsVersionDiacriticInsensitive() async throws {
        let context = try makeContext()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("dup-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        // The same title (diacritics folded) and the same first line, with a
        // different chorus: the same song, a second arrangement. Identical
        // lyrics are not a new arrangement — they are skipped, see
        // `SongImportIdentityTests.reimportingTheSameFileAddsNothing`.
        try writeSong("Același Cântec", verse: "Prima strofă a cântecului", to: dir.appendingPathComponent("v1.xml"))
        try writeSong("Acelasi Cantec", verse: "Prima strofa a cantecului", chorus: "Alt refren", to: dir.appendingPathComponent("v2.xml"))

        let result = await ImportService.importSongItems(
            urls: [dir], collectionName: "Dup", modelContext: context, duplicateResolution: .addAsVersion
        )
        #expect(result.collection?.songs.count == 1)
        let song = try #require(result.collection?.songs.first)
        #expect(song.versions.count == 2)
    }

    @Test func keepBothImportsSeparately() async throws {
        let context = try makeContext()
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("keep-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        // Different content under the same title and first line. (Identical
        // content is skipped whatever the policy, as it is for Bibles.)
        try writeSong("Egal", to: dir.appendingPathComponent("a.xml"))
        try writeSong("Egal", chorus: "Alt refren", to: dir.appendingPathComponent("b.xml"))

        let result = await ImportService.importSongItems(
            urls: [dir], collectionName: "Keep", modelContext: context, duplicateResolution: .keepBoth
        )
        #expect(result.collection?.songs.count == 2)
    }

    @Test func slideBuilderAutoSplitsAndExpandsArrangement() throws {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let ctx = ModelContext(container)
        let song = Song(title: "X")
        ctx.insert(song)
        let v = SongVersion(name: "V", order: 0)
        v.song = song
        let s1 = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0,
                             lines: (1...5).map { SongLine(text: "linia \($0)") })
        s1.version = v
        let s2 = SongSection(sectionKey: "c", type: "chorus", label: "Refren", order: 1,
                             lines: [SongLine(text: "ref")])
        s2.version = v
        v.arrangement = ["v1", "c", "v1"]   // verse (splits) + chorus + verse again
        try ctx.save()

        let slides = buildSongSlides(version: v, maxLines: 2, bilingual: false, language: nil)
        // v1 (5 lines / 2 = 3 slides) + c (1) + v1 (3) = 7
        #expect(slides.count == 7)
        #expect(slides.allSatisfy { $0.total == 7 })
        #expect(slides.first?.text.contains("linia 1") == true)
    }
}

// MARK: - Bible language detection / correction

@MainActor
struct BibleLanguageDetectionTests {
    @Test func refineOverridesNonLatinMismatches() {
        // A Greek interlinear mistakenly tagged "ro" → corrected to "gr".
        #expect(BibleLanguageDetection.refine(declared: "ro", sample: "Ἐν ἀρχῇ ἐποίησεν ὁ θεὸς τὸν οὐρανὸν") == "gr")
        // Hebrew → "ebr".
        #expect(BibleLanguageDetection.refine(declared: "ro", sample: "בְּרֵאשִׁית בָּרָא אֱלֹהִים אֵת הַשָּׁמַיִם") == "ebr")
        // Cyrillic mislabeled "ro" → "ru"; an already-Cyrillic code is kept.
        #expect(BibleLanguageDetection.refine(declared: "ro", sample: "В начале сотворил Бог небо и землю") == "ru")
        #expect(BibleLanguageDetection.refine(declared: "ukr", sample: "На початку Бог створив небо і землю") == "ukr")
    }

    @Test func refineLeavesLatinAndMatchingScriptsAlone() {
        // Latin script → trust the declared code (can't tell ro/en/de by letters).
        #expect(BibleLanguageDetection.refine(declared: "ro", sample: "La început a făcut Dumnezeu cerurile și pământul") == "ro")
        #expect(BibleLanguageDetection.refine(declared: "en", sample: "In the beginning God created the heavens") == "en")
        // Already-correct non-Latin code stays.
        #expect(BibleLanguageDetection.refine(declared: "gr", sample: "Ἐν ἀρχῇ ἦν ὁ λόγος καὶ ὁ λόγος") == "gr")
    }

    @Test func importCorrectsGreekModuleTaggedRomanian() async throws {
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let ctx = container.mainContext
        func write(_ j: [String: Any], _ name: String) throws -> URL {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            try JSONSerialization.data(withJSONObject: j).write(to: u)
            return u
        }

        // Greek verse text but declared language "ro" (the mislabel bug) → corrected to "gr".
        let greek: [String: Any] = ["format": "TopPresenter Bible",
            "translation": ["code": "INTER", "name": "Interlinear", "language": "ro"],
            "books": [["number": 64, "name": "3 John", "testament": "NT", "chapters": [
                ["number": 1, "verses": [["number": 1, "text": "Ὁ πρεσβύτερος τῷ ἀγαπητῷ Γαΐῳ ὃν ἐγὼ ἀγαπῶ"]]]]]]]
        let gm = try await ImportService.importBible(fileURL: try write(greek, "lang_gr.json"), format: .topPresenter, modelContext: ctx, resolution: .keepBoth).module
        #expect(gm.language == "gr")
        #expect(gm.languageName == "Ελληνικά")

        // A genuinely Romanian module keeps "ro".
        let ro: [String: Any] = ["format": "TopPresenter Bible",
            "translation": ["code": "VDC", "name": "Cornilescu", "language": "ro"],
            "books": [["number": 64, "name": "3 Ioan", "testament": "NT", "chapters": [
                ["number": 1, "verses": [["number": 1, "text": "Bătrânul, către preaiubitul Gaiu, pe care îl iubesc în adevăr"]]]]]]]
        let rm = try await ImportService.importBible(fileURL: try write(ro, "lang_ro.json"), format: .topPresenter, modelContext: ctx, resolution: .keepBoth).module
        #expect(rm.language == "ro")
    }
}

// MARK: - melodia.ro song: chords + arrangement + _extensions round-trip

@MainActor struct MelodiaSongRoundTripTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    /// A melodia-shaped GOAT song (chords at positions, deduped chorus reused in
    /// the arrangement, melodia extras under `_extensions`) imports with all of it
    /// preserved, and re-exports the `_extensions` block intact.
    @Test func importsChordsArrangementAndExtensionsThenReExports() async throws {
        let json = """
        { "schemaVersion": "1.0.0", "format": "TopPresenter Song",
          "song": {
            "title": "Voi cânta bunătatea Ta", "language": "ro",
            "themes": ["Bunatate", "indurare"],
            "authorWords": "Revive", "authorMusic": "Revive",
            "copyright": "©Revive 2023",
            "versions": [{
              "name": "", "language": "ro", "key": "F", "capo": 0, "tempo": "180", "timeSignature": "4/4",
              "source": "https://melodia.ro/cantari/Voi-canta-bunatatea-Ta",
              "arrangement": ["v1", "c1", "v2", "c1"],
              "sections": [
                { "id": "v1", "type": "verse", "label": "Strofa 1", "order": 0,
                  "lines": [{ "text": "Voi cânta a Ta îndurare,", "chords": [{ "sym": "F", "pos": 1 }] }] },
                { "id": "c1", "type": "chorus", "label": "Refren", "order": 1,
                  "lines": [{ "text": "Voi cânta bunătatea Ta,", "chords": [{ "sym": "Bb", "pos": 0 }, { "sym": "C", "pos": 13 }] }] },
                { "id": "v2", "type": "verse", "label": "Strofa 2", "order": 2,
                  "lines": [{ "text": "Ceru-ntreg e uimit de Tine", "chords": [{ "sym": "F", "pos": 1 }] }] }
              ]
            }],
            "_extensions": { "melodia": {
              "id": "7080", "slug": "Voi-canta-bunatatea-Ta", "composedYear": 2022, "meetingsCount": 100,
              "availableKeys": ["C", "Db", "D", "F"],
              "instruments": { "guitar": { "recommendedCapo": 3, "shapeKey": "D" } },
              "anatomiaEvangheliei": { "score": 4, "scoreMax": 5, "categories": [{ "name": "Adorare", "percent": 72 }] }
            } }
          } }
        """
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Voi-canta-bunatatea-Ta.tpsong")
        try Data(json.utf8).write(to: file)

        let ctx = try makeContext()
        let result = await ImportService.importSongItems(urls: [file], collectionName: "melodia", modelContext: ctx)
        let song = try #require(result.collection?.songs.first)

        // melodia extras survived import → DB.
        #expect(song.extensionsJSON.contains("anatomiaEvangheliei"))
        #expect(song.extensionsJSON.contains("\"composedYear\""))
        #expect(song.extensionsJSON.contains("7080"))

        // Chords + arrangement (deduped chorus reused) survived.
        let version = try #require(song.activeVersion)
        #expect(version.key == "F")
        #expect(version.arrangement == ["v1", "c1", "v2", "c1"])
        #expect(version.sortedSections.count == 3)            // chorus stored ONCE
        let chorus = try #require(version.sortedSections.first { $0.type == "chorus" })
        #expect(chorus.lines.first?.chords.map(\.sym) == ["Bb", "C"])

        // Re-export keeps the _extensions block.
        let exported = try ExportService.exportSongToTopPresenterJSON(song)
        #expect(exported.contains("_extensions"))
        #expect(exported.contains("anatomiaEvangheliei"))
        #expect(exported.contains("\"composedYear\""))
    }
}

// MARK: - Scraped sources (cantaricrestine / acorduri) import into TopPresenter

@MainActor struct ScrapedSongsImportTests {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }
    private func importOne(_ json: String) async throws -> Song {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("scrape-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("song.tpsong")
        try Data(json.utf8).write(to: file)
        let ctx = try makeContext()
        let res = await ImportService.importSongItems(urls: [file], collectionName: "scrape", modelContext: ctx)
        return try #require(res.collection?.songs.first)
    }

    /// A cantaricrestine song (lyrics + songbook + PowerPoint ref) imports with all of it.
    @Test func importsCantaricrestineSong() async throws {
        let json = """
        { "schemaVersion": "1.0.0", "format": "TopPresenter Song",
          "song": {
            "title": "Aceasta e ziua Domnului", "language": "ro", "songNumber": "001",
            "songbook": { "name": "Cantecele Bucuriei", "number": "001" },
            "versions": [{ "name": "", "language": "ro", "arrangement": ["v1"],
              "sections": [{ "id": "v1", "type": "verse", "label": "Strofa 1", "order": 0,
                "lines": [{ "text": "Aceasta e ziua Domnului," }, { "text": "Veseli să fim, să ne bucurăm;" }] }] }],
            "_extensions": { "cantaricrestine": { "id": "8445", "pptUrl": "https://www.cantaricrestine.ro/cantari/cb/x.ppt",
              "dataAdaugare": "2019-03-15 10:30:00", "downloads": 342, "categorySymbol": "cb", "hasLyrics": true, "hasPptx": true } }
          } }
        """
        let song = try await importOne(json)
        #expect(song.title == "Aceasta e ziua Domnului")
        #expect(song.songbook?.name == "Cantecele Bucuriei" || song.songbookNumber == "001")
        #expect(song.extensionsJSON.contains("cantaricrestine"))
        #expect(song.extensionsJSON.contains("8445"))
        let sec = try #require(song.activeVersion?.sortedSections.first)
        #expect(sec.lines.first?.text == "Aceasta e ziua Domnului,")
        // re-export keeps the source extras
        let exported = try ExportService.exportSongToTopPresenterJSON(song)
        #expect(exported.contains("cantaricrestine") && exported.contains("pptUrl"))
    }

    /// An acorduri song (author + key + positional chords) imports with chords intact.
    @Test func importsAcorduriSongWithChords() async throws {
        let json = """
        { "schemaVersion": "1.0.0", "format": "TopPresenter Song",
          "song": {
            "title": "Lauda", "language": "ro", "author": "Trei, doi, unu",
            "versions": [{ "name": "", "language": "ro", "key": "A", "arrangement": ["v1"],
              "sections": [{ "id": "v1", "type": "verse", "label": "Strofa 1", "order": 0,
                "lines": [{ "text": "Lauda fie adusa celui ce S-a nascut",
                  "chords": [{ "sym": "A", "pos": 0 }, { "sym": "D", "pos": 7 }, { "sym": "F#m", "pos": 25 }] }] }] }],
            "_extensions": { "resursecrestineAcorduri": { "id": "200084", "slug": "lauda", "hasChords": true, "keyInferred": true } }
          } }
        """
        let song = try await importOne(json)
        #expect(song.title == "Lauda")
        #expect(song.author.contains("Trei"))
        let version = try #require(song.activeVersion)
        #expect(version.key == "A")
        let line = try #require(version.sortedSections.first?.lines.first)
        #expect(line.chords.map(\.sym) == ["A", "D", "F#m"])
        #expect(line.chords.map(\.pos) == [0, 7, 25])
        #expect(song.extensionsJSON.contains("resursecrestineAcorduri"))
    }

    /// A worshiptogether song (CCLI + key + themes + positional chords + arrangement
    /// reuse) imports with everything intact — the richest of the song sources.
    @Test func importsWorshipTogetherSong() async throws {
        let json = """
        { "schemaVersion": "1.0.0", "format": "TopPresenter Song",
          "song": {
            "title": "Nothing But The Blood", "language": "en",
            "author": "Tommee Profitt, Jeremy Rosado", "authorMusic": "Tommee Profitt",
            "copyright": "© 2021 Capitol CMG", "ccliNumber": "7278328",
            "themes": ["Adoration & Praise", "Communion", "Easter"],
            "versions": [{ "name": "", "language": "en", "key": "E", "tempo": "111",
              "arrangement": ["v1", "c1", "v2", "c1", "b1"],
              "sections": [
                { "id": "v1", "type": "verse", "label": "Verse 1", "order": 0,
                  "lines": [{ "text": "What can wash away my sin?", "chords": [{ "sym": "E5", "pos": 0 }, { "sym": "B/D#", "pos": 9 }, { "sym": "C#m7", "pos": 22 }] }] },
                { "id": "c1", "type": "chorus", "label": "Chorus", "order": 1,
                  "lines": [{ "text": "O precious is the flow", "chords": [{ "sym": "E", "pos": 0 }] }] },
                { "id": "v2", "type": "verse", "label": "Verse 2", "order": 2, "lines": [{ "text": "For my pardon this I see" }] },
                { "id": "b1", "type": "bridge", "label": "Bridge", "order": 3, "lines": [{ "text": "Through Him I'll overcome" }] }
              ] }],
            "_extensions": { "worshipTogether": { "url": "https://www.worshiptogether.com/songs/x/", "ccli": "7278328",
              "originalKey": "E", "recommendedKeys": ["Db", "D", "Eb"], "bpm": 111, "tempoLabel": "Medium",
              "scripture": "Hebrews 9:22; Ephesians 1:7", "themes": ["Adoration & Praise"] } }
          } }
        """
        let song = try await importOne(json)
        #expect(song.title == "Nothing But The Blood")
        #expect(song.ccliNumber == "7278328")
        #expect(song.themes.contains("Communion"))
        let version = try #require(song.activeVersion)
        #expect(version.key == "E")
        #expect(version.arrangement == ["v1", "c1", "v2", "c1", "b1"])   // chorus reused
        let line = try #require(version.sortedSections.first?.lines.first)
        #expect(line.chords.map(\.sym) == ["E5", "B/D#", "C#m7"])
        #expect(song.extensionsJSON.contains("worshipTogether"))
        #expect(song.extensionsJSON.contains("Hebrews 9:22"))
    }
}

// MARK: - Presentation history (separate store)

@MainActor
struct HistoryStoreTests {
    private func makeStore() -> HistoryStore { HistoryStore(inMemory: true) }

    @Test func songKeyPrefersCCLIElseNormalizedTitle() {
        #expect(HistoryStore.songKey(ccli: "7278328", title: "X", source: "wt") == "ccli:7278328")
        // Same song, different casing/source → same stable key (survives re-import).
        let a = HistoryStore.songKey(ccli: "", title: "Nothing But The Blood", source: "worshiptogether")
        let b = HistoryStore.songKey(ccli: "", title: "nothing but the blood", source: "WORSHIPTOGETHER")
        #expect(a == b)
    }

    @Test func aggregatesSongSessionsAndVerses() throws {
        let s = makeStore()
        let s1 = UUID(), s2 = UUID(), key = "ccli:111"
        // Session 1: verses 1,2,3; session 2: verses 1,2.
        for (i, sess) in [(0, s1), (1, s1), (2, s1), (0, s2), (1, s2)] {
            s.record(PresentationEvent(timestamp: Date().addingTimeInterval(Double(i)), sessionID: sess,
                dwellSeconds: 5, contentType: "song", songKey: key, songTitle: "Test", verseLabel: "v\(i + 1)"))
        }
        let sum = try #require(s.reader.songSummary(of: key))
        #expect(sum.timesPresented == 2)   // distinct sessions
        #expect(sum.verseShows == 5)
        #expect(s.reader.detail(ofSongKey: key).slides.contains { $0.label == "v1" && $0.count == 2 })
        #expect(s.reader.detail(ofSongKey: key).services.count == 2)
    }

    @Test func aggregatesBibleVerse() throws {
        let s = makeStore()
        s.record(PresentationEvent(timestamp: .now, sessionID: UUID(), dwellSeconds: 5, contentType: "bible",
            translation: "EDC100", translationName: "Cornilescu", bookNumber: 43, bookName: "Ioan",
            chapter: 3, verseStart: 16, verseEnd: 16, reference: "Ioan 3:16"))
        let b = try #require(s.reader.bibleSummaries().first)
        #expect(b.reference == "Ioan 3:16")
        #expect(b.translation == "EDC100")
        #expect(b.timesPresented == 1)
    }

    @Test func exportsCSVAndJSON() throws {
        let s = makeStore()
        s.record(PresentationEvent(timestamp: .now, sessionID: UUID(), dwellSeconds: 5, contentType: "song",
            songKey: "ccli:1", songTitle: "Amazing Grace", verseLabel: "v1"))
        let csv = HistoryExportService.eventsCSV(s.reader.events(), locale: Locale(identifier: "en_US"))
        #expect(csv.hasPrefix("\u{FEFF}timestamp,type,title"))
        #expect(csv.contains("Amazing Grace") && csv.hasSuffix(",5.0"))
        // Where the comma is in the numbers, it cannot part the columns.
        let romanian = HistoryExportService.eventsCSV(s.reader.events(), locale: Locale(identifier: "ro_RO"))
        #expect(romanian.hasPrefix("\u{FEFF}timestamp;type;title") && romanian.hasSuffix(";5,0"))
        let json = try HistoryExportService.json(s.reader)
        #expect(json.contains("TopPresenter History"))
        #expect(json.contains("aggregates"))
    }
}

// MARK: - ChordTransposer

@MainActor struct ChordTransposerTests {

    @Test func parsesRootQualityAndBass() {
        let c = ChordTransposer.parse("Dm7")
        #expect(c?.rootPC == 2)
        #expect(c?.quality == "m7")
        #expect(c?.bassPC == nil)

        let slash = ChordTransposer.parse("D/F#")
        #expect(slash?.rootPC == 2)
        #expect(slash?.quality == "")
        #expect(slash?.bassPC == 6)

        // Non-chords are left for the caller to keep verbatim.
        #expect(ChordTransposer.parse("N.C.") == nil)
        #expect(ChordTransposer.parse("") == nil)
    }

    @Test func transposesUpKeepingQuality() {
        // C -> D is +2 semitones.
        #expect(ChordTransposer.transpose("C", by: 2, preferFlats: false) == "D")
        #expect(ChordTransposer.transpose("Am7", by: 2, preferFlats: false) == "Bm7")
        #expect(ChordTransposer.transpose("G/B", by: 2, preferFlats: false) == "A/C#")
        #expect(ChordTransposer.transpose("Csus4", by: 5, preferFlats: false) == "Fsus4")
    }

    @Test func enharmonicSpellingFollowsTargetFlavour() {
        // +1 from C: sharp world = C#, flat world = Db.
        #expect(ChordTransposer.transpose("C", by: 1, preferFlats: false) == "C#")
        #expect(ChordTransposer.transpose("C", by: 1, preferFlats: true) == "Db")
        // A flat key prefers flats throughout.
        #expect(ChordTransposer.preferFlats(forKey: "Eb"))
        #expect(ChordTransposer.preferFlats(forKey: "Bbm"))
        #expect(!ChordTransposer.preferFlats(forKey: "E"))
        #expect(!ChordTransposer.preferFlats(forKey: "A"))
    }

    @Test func semitonesBetweenKeys() {
        #expect(ChordTransposer.semitones(fromKey: "C", toKey: "D") == 2)
        #expect(ChordTransposer.semitones(fromKey: "E", toKey: "C") == 8)  // forward wrap
        #expect(ChordTransposer.semitones(fromKey: "G", toKey: "G") == 0)
    }

    @Test func transposesAWholeLineKeepingPositions() {
        let line = SongLine(text: "Mare ești Tu", chords: [SongChord(sym: "G", pos: 0), SongChord(sym: "D", pos: 10)])
        let up = ChordTransposer.transpose(line: line, by: 2, preferFlats: false)
        #expect(up.text == "Mare ești Tu")
        #expect(up.chords.map(\.sym) == ["A", "E"])
        #expect(up.chords.map(\.pos) == [0, 10])
        // A full octave (or no shift) is a no-op.
        #expect(ChordTransposer.transpose(line: line, by: 12, preferFlats: false).chords.map(\.sym) == ["G", "D"])
    }

    @Test func capoShapesAndSuggestions() {
        // To sound in F, capo 1 + E shapes (or capo 3 + D shapes, etc.).
        let sugg = ChordTransposer.capoSuggestions(forSoundingKey: "F")
        #expect(sugg.contains { $0.capo == 1 && $0.shapeKey == "E" })
        #expect(sugg.allSatisfy { $0.capo >= 1 && $0.capo <= 7 })
        // A song in minor has the open shapes in minor.
        let minor = ChordTransposer.capoSuggestions(forSoundingKey: "F#m")
        #expect(minor.contains { $0.capo == 2 && $0.shapeKey == "Em" })
        #expect(minor.allSatisfy { ChordTransposer.isMinor($0.shapeKey) })
    }

    /// "D" chosen over a song in Am made it Dm, and nothing in the list was ticked.
    @Test func theKeysOfASongInMinorAreMinor() {
        #expect(ChordTransposer.isMinor("Am") && ChordTransposer.isMinor(" Ebm ") && !ChordTransposer.isMinor("C") && !ChordTransposer.isMinor("Bdim"))
        #expect(ChordTransposer.minorWheel.allSatisfy(ChordTransposer.isMinor))
        #expect(ChordTransposer.minorWheel.compactMap(ChordTransposer.pitchClass) == Array(0..<12))
        #expect(ChordTransposer.keyWheel.compactMap(ChordTransposer.pitchClass) == Array(0..<12))
        // However it is spelled, one of them is meant.
        let up = ChordTransposer.transpose("Am", by: 6, preferFlats: ChordTransposer.preferFlats(forKey: "Am"))
        #expect(ChordTransposer.minorWheel.contains { ChordTransposer.pitchClass(of: $0) == ChordTransposer.pitchClass(of: up) })
    }

    @Test func parsesRecommendedKeysFromExtensions() {
        let json = #"{"worshipTogether":{"recommendedKeys":["Db","D","Eb"],"bpm":111}}"#
        #expect(ChordTransposer.recommendedKeys(fromExtensionsJSON: json) == ["Db", "D", "Eb"])
        // Comma string + junk are tolerated.
        let json2 = #"{"melodia":{"keys":"G, A, junk"}}"#
        #expect(ChordTransposer.recommendedKeys(fromExtensionsJSON: json2) == ["G", "A"])
        #expect(ChordTransposer.recommendedKeys(fromExtensionsJSON: "{}") == [])
    }
}

// MARK: - Chord chart repeat markers

@MainActor struct ChordChartMarkerTests {

    @Test func bracketShiftsFirstLineChordPositions() {
        let lines = [
            SongLine(text: "Mare ești", chords: [SongChord(sym: "G", pos: 0), SongChord(sym: "D", pos: 5)]),
            SongLine(text: "Doamne", chords: [SongChord(sym: "C", pos: 0)]),
        ]
        let out = applyRepeatMarkerRich(lines, count: 2, bracket: "slash", countStyle: "none")
        #expect(out.count == 2)
        // First line gets the "/: " prefix and every chord shifts right by 3.
        #expect(out[0].text == "/: Mare ești")
        #expect(out[0].chords.map(\.pos) == [3, 8])
        #expect(out[0].chords.map(\.sym) == ["G", "D"])
        // Last line gets the closing marker; its chords are untouched.
        #expect(out[1].text == "Doamne :/")
        #expect(out[1].chords.map(\.pos) == [0])
    }

    @Test func bracketAndCountCombineInline() {
        let lines = [
            SongLine(text: "Mare ești", chords: [SongChord(sym: "G", pos: 0)]),
            SongLine(text: "Doamne", chords: [SongChord(sym: "C", pos: 0)]),
        ]
        let out = applyRepeatMarkerRich(lines, count: 2, bracket: "bar", countStyle: "times")
        #expect(out.count == 2)                         // no extra line — count is inline
        #expect(out[0].text == "‖: Mare ești")
        #expect(out[0].chords.map(\.pos) == [3])        // shifted by the 3-char prefix
        #expect(out[1].text == "Doamne :‖ (×2)")        // bracket + count on the last line
        #expect(out[1].chords.map(\.pos) == [0])
        // Text path produces the SAME line count so slides chunk identically.
        #expect(applyRepeatMarker(["Mare ești", "Doamne"], count: 2, bracket: "bar", countStyle: "times").count == 2)
    }

    @Test func bisterCountSuffix() {
        let lines = [SongLine(text: "Aleluia")]
        #expect(applyRepeatMarkerRich(lines, count: 2, bracket: "none", countStyle: "bister")[0].text == "Aleluia bis")
        #expect(applyRepeatMarkerRich(lines, count: 3, bracket: "none", countStyle: "bister")[0].text == "Aleluia ter")
    }

    @Test func noMarkerWhenSingleOrAllNone() {
        let lines = [SongLine(text: "x", chords: [SongChord(sym: "C", pos: 0)])]
        #expect(applyRepeatMarkerRich(lines, count: 1, bracket: "slash", countStyle: "times") == lines)
        #expect(applyRepeatMarkerRich(lines, count: 2, bracket: "none", countStyle: "none") == lines)
    }

    @Test func versionOverrideResolvesBracketVsCount() {
        // A version bracket override keeps the global count; a count override keeps the global bracket.
        #expect(resolveRepeat(versionStyle: "bar", globalBracket: "none", globalCount: "times") == ("bar", "times"))
        #expect(resolveRepeat(versionStyle: "times", globalBracket: "slash", globalCount: "none") == ("slash", "times"))
        #expect(resolveRepeat(versionStyle: "none", globalBracket: "bar", globalCount: "times") == ("none", "none"))
        #expect(resolveRepeat(versionStyle: "", globalBracket: "pipe", globalCount: "bister") == ("pipe", "bister"))
    }
}

// MARK: - Song verified flag + edit-log diff

@MainActor struct SongVerifiedAndEditLogTests {

    private func result(title: String, verified: Bool = false, sections: [SongImportSection]) -> SongImportResult {
        SongImportResult(
            title: title, author: "A", copyright: "", ccliNumber: "", key: "C", tempo: "",
            songNumber: "", tags: "", verses: [],
            versions: [SongImportVersion(name: "", sections: sections)], verified: verified)
    }

    @Test func verifiedExportsAndParses() {
        // Export side: songDictV2 carries the flag only when true.
        let song = Song(title: "Test")
        #expect(ExportService.songDictV2(song)["verified"] == nil)
        song.verified = true
        #expect(ExportService.songDictV2(song)["verified"] as? Bool == true)
        // Import side: round-trips back through the GOAT parser.
        let json = #"{"song":{"title":"X","verified":true,"versions":[]}}"#
        #expect(TopPresenterSongImporter.result(fromJSON: json)?.verified == true)
        #expect(TopPresenterSongImporter.result(fromJSON: #"{"song":{"title":"Y"}}"#)?.verified == false)
    }

    @Test func editLogDiffSummarizesChanges() {
        let v1 = SongImportSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: [SongLine(text: "a")])
        let old = result(title: "Cântec", sections: [v1])

        let v1edited = SongImportSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: [SongLine(text: "a schimbat")])
        let chorus = SongImportSection(sectionKey: "c", type: "chorus", label: "Refren", order: 1, lines: [SongLine(text: "r")])
        let new = result(title: "Cântec nou", verified: true, sections: [v1edited, chorus])

        let s = ImportService.summarizeChanges(old: old, new: new)
        // Compare against the SAME localized strings the code produces — asserting
        // the Romanian wording made these tests fail the moment English shipped.
        #expect(s.contains(String(localized: "Titlu modificat", comment: "Edit log")))
        #expect(s.contains(String(localized: "Marcat verificat", comment: "Edit log")))
        // The section labels are DATA, so they stay verbatim in every language.
        #expect(s.contains { $0.contains("Strofa 1") })
        #expect(s.contains { $0.contains("Refren") })
        #expect(s.count == 4)

        // No changes → no entries.
        #expect(ImportService.summarizeChanges(old: old, new: old).isEmpty)
    }

    @Test func deletedSectionIsReported() {
        let v1 = SongImportSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: [SongLine(text: "a")])
        let chorus = SongImportSection(sectionKey: "c", type: "chorus", label: "Refren", order: 1, lines: [SongLine(text: "r")])
        let old = result(title: "C", sections: [v1, chorus])
        let new = result(title: "C", sections: [v1])
        let s = ImportService.summarizeChanges(old: old, new: new)
        // Build the expectation through the SAME interpolated key the code uses
        // («%@» șters). A literal "«Refren» șters" is a different key entirely —
        // untranslated, so it would resolve to Romanian while the code returns
        // the localized form.
        let label = "Refren"
        #expect(s == [String(localized: "«\(label)» șters", comment: "Edit log")])
    }
}

// MARK: - PinStore Tests (session-only song pins)

@MainActor struct PinStoreTests {
    @Test @MainActor func toggleAndClearSemantics() {
        let store = PinStore()
        let a = UUID(), b = UUID()
        #expect(!store.hasPins)

        store.togglePin(a)
        #expect(store.isPinned(a))
        #expect(!store.isPinned(b))
        #expect(store.hasPins)

        store.togglePin(a)   // toggle off
        #expect(!store.isPinned(a))
        #expect(!store.hasPins)

        store.togglePin(a); store.togglePin(b)
        store.clearPins()
        #expect(!store.isPinned(a) && !store.isPinned(b))
        #expect(!store.hasPins)
    }
}

// MARK: - Session Tests (stable refs, resolution, runner navigation)

@MainActor
struct SessionTests {
    private func makeInMemoryContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    // MARK: Payload round-trip + resilience

    @Test func payloadRoundTripsAndDecodesMissingKeys() {
        var p = SessionItemPayload()
        p.translation = "EDC100"; p.bookNumber = 43; p.bookName = "Ioan"
        p.chapter = 3; p.verseStart = 16; p.verseEnd = 17
        let decoded = SessionItemPayload.decode(fromJSON: p.encodedJSON())
        #expect(decoded == p)

        // Older/minimal JSON (missing keys) → defaults, no crash.
        let minimal = SessionItemPayload.decode(fromJSON: #"{"songKey":"ccli:12345"}"#)
        #expect(minimal.songKey == "ccli:12345")
        #expect(minimal.translation.isEmpty && minimal.verseStart == 0)
        #expect(p.verseNumbers?.text == "16-17", "saved before `verses` was")
        p.verses = "16,18-20"
        #expect(SessionItemPayload.decode(fromJSON: p.encodedJSON()).verseNumbers?.text == "16,18-20")
        // Garbage → empty payload.
        #expect(SessionItemPayload.decode(fromJSON: "not json").isEmpty)
    }

    // MARK: Append drafts

    @Test func appendStampsPayloadSnapshotAndOrder() throws {
        let context = try makeInMemoryContext()
        let schedule = SessionService.createSession(name: "Duminică", context: context)

        let song = Song(title: "Măreț ești Tu", ccliNumber: "14181")
        context.insert(song)
        let media = MediaItem(name: "fundal.jpg", filePath: "/x/fundal.jpg", mediaType: "image")
        context.insert(media)

        SessionService.append(.bible(translation: "EDC100", bookNumber: 43, bookName: "Ioan",
                                     chapter: 3, verseStart: 16, verseEnd: 17,
                                     displayReference: "Ioan 3:16-17", snapshotText: "Fiindcă atât..."),
                              to: schedule, context: context)
        SessionService.append(.song(song, version: nil), to: schedule, context: context)
        SessionService.append(.media(media), to: schedule, context: context)
        SessionService.append(.blank, to: schedule, context: context)

        let items = schedule.sortedItems
        #expect(items.map(\.itemType) == ["bible", "song", "media", "blank"])
        #expect(items.map(\.order) == [0, 1, 2, 3])
        // Snapshots stay readable.
        #expect(items[0].title == "Ioan 3:16-17")
        #expect(items[1].title == "Măreț ești Tu")
        // Stable refs stamped.
        #expect(SessionService.payload(for: items[0]).verseStart == 16)
        #expect(SessionService.payload(for: items[1]).songKey == "ccli:14181")
        #expect(SessionService.payload(for: items[2]).mediaID == media.id.uuidString)
    }

    // MARK: Resolution

    @Test func songResolvesByStableKeyAndMediaByIDThenName() throws {
        let context = try makeInMemoryContext()
        let schedule = SessionService.createSession(name: "Test", context: context)

        let song = Song(title: "Aleluia", ccliNumber: "777")
        context.insert(song)
        let media = MediaItem(name: "intro.mp4", filePath: "/x/intro.mp4", mediaType: "video")
        context.insert(media)
        let songItem = try #require(SessionService.append(.song(song, version: nil), to: schedule, context: context))
        let mediaItem = try #require(SessionService.append(.media(media), to: schedule, context: context))

        // Song: delete + re-import with a NEW UUID but same CCLI → still resolves.
        context.delete(song)
        let reimported = Song(title: "Aleluia (nou)", ccliNumber: "777")
        context.insert(reimported)
        try context.save()
        guard case let .song(resolved, _) = SessionService.resolve(songItem, context: context) else {
            Issue.record("song did not resolve"); return
        }
        #expect(resolved.id == reimported.id)

        // Media: delete + same NAME → resolves by name fallback.
        context.delete(media)
        // A file that exists: an item whose file is gone resolves as missing.
        let realFile = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-intro.mp4")
        try Data("x".utf8).write(to: realFile)
        defer { try? FileManager.default.removeItem(at: realFile) }
        let renamedID = MediaItem(name: "intro.mp4", filePath: realFile.path, mediaType: "video")
        context.insert(renamedID)
        try context.save()
        guard case let .media(resolvedMedia) = SessionService.resolve(mediaItem, context: context) else {
            Issue.record("media did not resolve"); return
        }
        #expect(resolvedMedia.id == renamedID.id)

        // Gone entirely → .missing.
        context.delete(renamedID)
        context.delete(reimported)
        try context.save()
        #expect(SessionService.resolve(songItem, context: context).isMissing)
        #expect(SessionService.resolve(mediaItem, context: context).isMissing)
    }

    /// The number alone leads to the song in another language, and by the key of
    /// the history all titles in Cyrillic are one.
    @Test func aSongIsFoundByItsNameBeforeItsNumber() throws {
        let context = try makeInMemoryContext(), schedule = SessionService.createSession(name: "Test", context: context)
        func row(_ title: String, ccli: String) throws -> ScheduleItem {
            let song = Song(title: title, ccliNumber: ccli)
            context.insert(song)
            let item = try #require(SessionService.append(.song(song, version: nil), to: schedule, context: context))
            context.delete(song)
            return item
        }
        func found(_ item: ScheduleItem) -> String? {
            if case .song(let song, _) = SessionService.resolve(item, context: context) { song.title } else { nil }
        }
        let romanian = try row("Mare ești Doamne", ccli: "14181"), russian = try row("Осанна", ccli: "")
        context.insert(Song(title: "How Great Thou Art", ccliNumber: "14181"))
        context.insert(Song(title: "Осанна в вышних"))
        try context.save()
        #expect(found(romanian) == "How Great Thou Art" && found(russian) == nil)
        // Of the same title with a number of its own: another song.
        context.insert(Song(title: "Mare ești Doamne", ccliNumber: "999"))
        try context.save()
        Notification.Name.postLibraryChange(.song)
        #expect(found(romanian) == "How Great Thou Art")
        context.insert(Song(title: "Mare ești Doamne"))
        context.insert(Song(title: "Осанна!"))
        try context.save()
        Notification.Name.postLibraryChange(.song)
        #expect(found(romanian) == "Mare ești Doamne" && found(russian) == "Осанна!")
    }

    @Test func bibleResolvesVerseRangeFromLibrary() throws {
        let context = try makeInMemoryContext()
        let module = BibleModule(name: "Test Bible", abbreviation: "TB1", language: "ro", sourceFormat: "test")
        let book = BibleBook(name: "Ioan", bookNumber: 43, testament: "NT")
        let chapter = BibleChapter(chapterNumber: 3)
        chapter.verses = [
            BibleVerse(verseNumber: 16, text: "Fiindcă atât de mult a iubit Dumnezeu lumea"),
            BibleVerse(verseNumber: 17, text: "Dumnezeu nu a trimis pe Fiul Său ca să judece"),
        ]
        book.chapters = [chapter]
        module.books = [book]
        context.insert(module)
        try context.save()

        let schedule = SessionService.createSession(name: "T", context: context)
        let item = try #require(SessionService.append(.bible(translation: "TB1", bookNumber: 43, bookName: "Ioan",
                                                chapter: 3, verseStart: 16, verseEnd: 17,
                                                displayReference: "Ioan 3:16-17", snapshotText: "x"),
                                         to: schedule, context: context))

        guard case let .bible(passage) = SessionService.resolve(item, context: context) else {
            Issue.record("bible did not resolve"); return
        }
        #expect(passage.text().contains("iubit") && passage.text().contains("judece"))
        #expect(passage.reference == "Ioan 3:16-17")
        #expect(passage.module?.abbreviation == "TB1")

        // Unknown translation → the text saved with the item (a session from
        // another Mac whose translation is not installed here), no anchor.
        let bad = try #require(SessionService.append(.bible(translation: "NOPE", bookNumber: 43, bookName: "Ioan",
                                               chapter: 3, verseStart: 16, verseEnd: 16,
                                               displayReference: "Ioan 3:16", snapshotText: "x"),
                                        to: schedule, context: context))
        guard case let .savedPassage(savedText, savedReference, _) = SessionService.resolve(bad, context: context) else {
            Issue.record("the saved text was not used"); return
        }
        #expect(savedText == "x")
        #expect(savedReference == "Ioan 3:16")

        // …and with nothing saved either → missing.
        let empty = try #require(SessionService.append(.bible(translation: "NOPE", bookNumber: 43, bookName: "Ioan",
                                                 chapter: 3, verseStart: 16, verseEnd: 16,
                                                 displayReference: "Ioan 3:16", snapshotText: ""),
                                          to: schedule, context: context))
        #expect(SessionService.resolve(empty, context: context).isMissing)
    }

    // MARK: Runner navigation

    @Test func runnerWalksItemsSkipsMissingAndClamps() throws {
        let context = try makeInMemoryContext()
        let schedule = SessionService.createSession(name: "Flux", context: context)
        SessionService.append(.text(title: "Bun venit", content: "Salut"), to: schedule, context: context)
        // A missing item in the middle (media that doesn't exist).
        let ghost = MediaItem(name: "ghost.mp4", filePath: "/none", mediaType: "video")
        context.insert(ghost)
        SessionService.append(.media(ghost), to: schedule, context: context)
        context.delete(ghost)
        SessionService.append(.text(title: "Încheiere", content: "Amin"), to: schedule, context: context)
        try context.save()

        let cues = makeCues(context), runner = cues.runner
        #expect(cues.next == nil)
        cues.show(schedule)
        #expect(runner.isRunning)
        #expect(runner.itemIndex == 0)

        cues.showNext()                        // skips the missing media
        #expect(runner.itemIndex == 2)
        #expect(cues.next == nil, "the end of the service")
        cues.showNext()
        #expect(runner.itemIndex == 2)
        cues.showPreceding()                   // skips back over the missing one
        #expect(runner.itemIndex == 0)
        #expect(!cues.canGoBack)
        cues.showPreceding()
        #expect(runner.itemIndex == 0)
        #expect(cues.pm.liveContent.mainText == "Salut")

        cues.endService()
        #expect(!runner.isRunning)
        #expect(cues.pm.liveContent.isLive, "what is on the screen stays there")
    }

    @Test func runnerWiredToPresentationManagerPutsTextOnTheOutput() throws {
        let context = try makeInMemoryContext()
        let schedule = SessionService.createSession(name: "Flux", context: context)
        SessionService.append(.text(title: "Bun venit", content: "Salut"), to: schedule, context: context)
        SessionService.append(.text(title: "Încheiere", content: "Amin"), to: schedule, context: context)
        try context.save()

        let cues = makeCues(context), pm = cues.pm
        cues.show(schedule)
        #expect(pm.liveContent.mainText == "Salut")
        #expect(pm.liveContent.isLive)
        // Plain text carries no tokens, so nothing is resolved asynchronously.
        #expect(!pm.isResolvingSlide)

        cues.showNext()
        #expect(pm.liveContent.mainText == "Amin")

        cues.endService()
        #expect(!pm.isResolvingSlide)
    }
}

// MARK: - Session Archive Tests (.tpschedule round-trip)

@MainActor
struct SessionArchiveTests {
    private func makeInMemoryContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    @Test func exportImportRoundTripPreservesEverything() throws {
        let source = try makeInMemoryContext()
        let schedule = SessionService.createSession(name: "Duminică dimineața", context: source)
        schedule.notes = "Cu botez"
        SessionService.append(.bible(translation: "EDC100", bookNumber: 43, bookName: "Ioan",
                                     chapter: 3, verseStart: 16, verseEnd: 16,
                                     displayReference: "Ioan 3:16", snapshotText: "Fiindcă atât…"),
                              to: schedule, context: source)
        SessionService.append(.text(title: "Anunțuri", content: "Program de vară"), to: schedule, context: source)
        SessionService.append(.blank, to: schedule, context: source)

        let data = try SessionArchiveService.export(schedule)

        // Import into a FRESH library.
        let dest = try makeInMemoryContext()
        let (imported, unresolved, _) = try SessionArchiveService.importSession(data, context: dest)
        #expect(imported.name == "Duminică dimineața")
        #expect(imported.notes == "Cu botez")
        #expect(unresolved.isEmpty)

        let items = imported.sortedItems
        #expect(items.map(\.itemType) == ["bible", "text", "blank"])
        #expect(items.map(\.order) == [0, 1, 2])
        #expect(items[0].title == "Ioan 3:16")
        #expect(SessionService.payload(for: items[0]).verseStart == 16)
        #expect(items[1].content == "Program de vară")
    }

    @Test func importRelinksMediaByNameAndReportsMissing() throws {
        let source = try makeInMemoryContext()
        let schedule = SessionService.createSession(name: "Media test", context: source)
        let media = MediaItem(name: "intro.mp4", filePath: "/a/intro.mp4", mediaType: "video")
        source.insert(media)
        SessionService.append(.media(media), to: schedule, context: source)
        let ghost = MediaItem(name: "ghost.jpg", filePath: "/a/ghost.jpg", mediaType: "image")
        source.insert(ghost)
        SessionService.append(.media(ghost), to: schedule, context: source)
        let data = try SessionArchiveService.export(schedule)

        // Destination library has "intro.mp4" under a DIFFERENT id, and no ghost.
        let dest = try makeInMemoryContext()
        let realFile = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-intro.mp4")
        try Data("x".utf8).write(to: realFile)
        defer { try? FileManager.default.removeItem(at: realFile) }
        let localIntro = MediaItem(name: "intro.mp4", filePath: realFile.path, mediaType: "video")
        dest.insert(localIntro)
        try dest.save()

        let (imported, unresolved, _) = try SessionArchiveService.importSession(data, context: dest)
        #expect(unresolved == ["ghost.jpg"])
        let payload = SessionService.payload(for: imported.sortedItems[0])
        #expect(payload.mediaID == localIntro.id.uuidString)   // re-linked by name
        // The re-linked item resolves; the ghost is missing.
        #expect(!SessionService.resolve(imported.sortedItems[0], context: dest).isMissing)
        #expect(SessionService.resolve(imported.sortedItems[1], context: dest).isMissing)
    }

    @Test func decodesMinimalAndRejectsForeignJSON() throws {
        let dest = try makeInMemoryContext()
        // Older/minimal archive (missing keys everywhere) still imports.
        let minimal = #"{"format":"TopPresenter Session","items":[{"itemType":"blank"}]}"#
        let (imported, _, _) = try SessionArchiveService.importSession(Data(minimal.utf8), context: dest)
        #expect(imported.sortedItems.count == 1)
        #expect(imported.sortedItems[0].itemType == "blank")

        // Foreign JSON is rejected with a clear error.
        #expect(throws: (any Error).self) {
            try SessionArchiveService.importSession(Data(#"{"hello":1}"#.utf8), context: dest)
        }
    }
}

// MARK: - MediaLibrary Tests (kind classification + shared filter/stepping)

// MARK: - Custom slide search
//
// The one library list that had no search at all. It searches more than the
// title because a slide is often "Untitled" until someone names it, and the
// thing the operator remembers is the text on it.

@MainActor struct CustomSlideSearchTests {

    private func slides() -> [PresentationSlide] {
        [
            PresentationSlide(title: "Anunțuri", content: "Vă așteptăm duminică"),
            PresentationSlide(title: "Untitled", content: "Bine ați venit!", subtitle: "Intro"),
            PresentationSlide(title: "Verset", content: "{bible:Ioan 3:16}"),
        ]
    }

    @Test func anEmptyQueryKeepsEverythingInOrder() {
        let all = slides()
        #expect(CustomSlideLibrary.filter(all, query: "").map(\.id) == all.map(\.id))
        // Whitespace is not a search — trimming keeps a stray space from
        // emptying the list.
        #expect(CustomSlideLibrary.filter(all, query: "   ").map(\.id) == all.map(\.id))
    }

    @Test func itMatchesWithoutDiacritics() {
        // The operator's keyboard layout may have no ț — typing "anunturi" must
        // still find „Anunțuri", or the search is worse than scrolling.
        let all = slides()
        #expect(CustomSlideLibrary.filter(all, query: "anunturi").map(\.title) == ["Anunțuri"])
        #expect(CustomSlideLibrary.filter(all, query: "ANUNȚURI").map(\.title) == ["Anunțuri"])
    }

    @Test func itSearchesBodyAndSubtitleNotJustTheTitle() {
        let all = slides()
        // "Untitled" is findable only by what it says.
        #expect(CustomSlideLibrary.filter(all, query: "bine ați venit").map(\.title) == ["Untitled"])
        #expect(CustomSlideLibrary.filter(all, query: "intro").map(\.title) == ["Untitled"])
        // A dynamic slide is recognised by the token it carries.
        #expect(CustomSlideLibrary.filter(all, query: "bible:").map(\.title) == ["Verset"])
    }

    @Test func noMatchIsEmptyRatherThanEverything() {
        #expect(CustomSlideLibrary.filter(slides(), query: "zzzz").isEmpty)
    }
}

@MainActor struct MediaLibraryTests {
    @Test func classifiesByExtension() {
        #expect(MediaKind.classify(extension: "JPG") == .image)
        #expect(MediaKind.classify(extension: "heic") == .image)
        #expect(MediaKind.classify(extension: "mp4") == .video)
        #expect(MediaKind.classify(extension: "MOV") == .video)
        #expect(MediaKind.classify(extension: "mp3") == .audio)
        #expect(MediaKind.classify(extension: "flac") == .audio)
        #expect(MediaKind.classify(extension: "xyz") == nil)      // "not media" is sayable now
        #expect(MediaKind.classify(extension: "svg") == .image)   // was known to one list only
        #expect(MediaKind.classify(extension: "flv") == nil)      // AVPlayer cannot play it
    }

    /// Four kinds of file were taken in that macOS has no reader for: they stood
    /// black on the screen.
    @Test func onlyFilmsThatCanBePlayedAreTaken() {
        let known = Set(AVURLAsset.audiovisualTypes().map(\.rawValue))
        for each in MediaKind.video.fileExtensions {
            #expect(UTType(filenameExtension: each).map { known.contains($0.identifier) } == true, "\(each)")
        }
        for each in MediaKind.unplayable {
            #expect(MediaKind.classify(extension: each) == nil)
            #expect(ImportPlanModel.reason(unsupported: URL(filePath: "/x/film.\(each)")).contains("MP4"))
        }
    }

    @Test @MainActor func filterByKindAndQueryPreservesOrder() {
        let a = MediaItem(name: "Închinare fundal.jpg", filePath: "/a", mediaType: "image")
        let b = MediaItem(name: "Intro video.mp4", filePath: "/b", mediaType: "video")
        let c = MediaItem(name: "Inchinare pian.mp3", filePath: "/c", mediaType: "audio")
        let items = [a, b, c]

        // "all" + empty query → everything, input order.
        #expect(MediaLibrary.filter(items, kindRaw: "all", query: "").map(\.id) == items.map(\.id))
        // Kind filter.
        #expect(MediaLibrary.filter(items, kindRaw: "video", query: "").map(\.id) == [b.id])
        // Diacritic-insensitive query matches both "Închinare" and "Inchinare".
        #expect(MediaLibrary.filter(items, kindRaw: "all", query: "inchinare").map(\.id) == [a.id, c.id])
        // Query + kind combine.
        #expect(MediaLibrary.filter(items, kindRaw: "audio", query: "închinare").map(\.id) == [c.id])
    }
}
