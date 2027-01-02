//
//  RoundTripTests.swift
//  TopPresenterTests
//
//  Every stored field, out to a file and back.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - Round-trip guards
//
// Two mechanisms, and BOTH are needed. A round-trip test alone can be satisfied
// by never updating the snapshot; a coverage test alone proves a field is listed
// but not that its value survives. Together they form a ratchet: add a field to
// a model and the coverage test fails by name; add it to the snapshot and the
// round-trip test fails until the exporter and importer carry it.
//
// The third leg is fixture completeness — a fixture that leaves fields at their
// defaults makes every round-trip test using it pass for free, which is exactly
// how `theWholePayloadIsPreserved` passed while ~15 theme fields went unchecked.

/// Every persisted property name of a SwiftData model.
///
/// `schemaMetadata` is synthesised by the `@Model` macro, so a newly added `var`
/// appears here with no hand-maintained list to forget. `PropertyMetadata.name`
/// is not an accessible member in this SDK, so it is read via `Mirror` over the
/// metadata value — verified stable: `PropertyMetadata(name:keypath:defaultValue:metadata:)`.
enum PersistedFieldNames {
    static func of<T: PersistentModel>(_ type: T.Type) -> Set<String> {
        Set(type.schemaMetadata.compactMap { property -> String? in
            guard let name = Mirror(reflecting: property).children
                .first(where: { $0.label == "name" })
                .map({ "\($0.value)" }) else { return nil }
            // `#Index<Song>(…)` shows up in schemaMetadata as a pseudo-property.
            // It is a database index, not a field anything could export.
            return name.hasPrefix("SwiftData.Schema.") ? nil : name
        })
    }
}

/// Field names of a plain value type, and which of them are still at default.
///
/// The SwiftData models get their field list from `schemaMetadata`; the payload
/// structs that travel inside those files (`SessionItemPayload`, `ThemePayload`,
/// `LayoutProfile`) have no such macro, so they are reflected instead.
nonisolated enum ReflectedFields {
    static func names<T>(of value: T) -> Set<String> {
        Set(Mirror(reflecting: value).children.compactMap(\.label))
    }

    /// Fields that look untouched. Conservative on purpose: calling a set field
    /// unset is a loud failure someone fixes in a minute, while the opposite
    /// would quietly bless a vacuous fixture — which is the whole failure mode
    /// this exists to catch.
    static func unset<T>(in value: T) -> Set<String> {
        let defaults: Set<String> = ["", "0", "false", "[]", "{}", "nil", "Optional(\"\")", "[:]"]
        return Set(Mirror(reflecting: value).children.compactMap { child in
            guard let label = child.label else { return nil }
            return defaults.contains(String(describing: child.value)) ? label : nil
        })
    }

    /// Fields still holding exactly what a freshly-constructed value holds.
    ///
    /// Strictly stronger than `unset`, and the only one that works on types with
    /// non-empty defaults: `LayoutProfile.transitionInDuration` defaults to -1
    /// and `ThemePayload.globalTextOpacity` to 1.0, so no amount of looking for
    /// empties and zeroes would ever notice a fixture that never touched them.
    static func unchanged<T>(in value: T, from blueprint: T) -> Set<String> {
        let base = Dictionary(
            Mirror(reflecting: blueprint).children.compactMap { child in
                child.label.map { ($0, String(describing: child.value)) }
            },
            uniquingKeysWith: { a, _ in a })
        return Set(Mirror(reflecting: value).children.compactMap { child in
            guard let label = child.label, let original = base[label] else { return nil }
            return String(describing: child.value) == original ? label : nil
        })
    }
}

/// Fails naming any field left at its type's default value.
///
/// Guards the fixtures, not the code. A fixture that stops being exhaustive
/// silently weakens every test built on it, and the failure looks like success.
@MainActor
func assertFullyPopulated<T>(
    _ value: T,
    exempt: Set<String> = [],
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let unset = ReflectedFields.unset(in: value).subtracting(exempt)
    #expect(unset.isEmpty,
            "fixture leaves \(unset.sorted()) at default — tests built on it would pass vacuously",
            sourceLocation: sourceLocation)
}

/// Fails naming any field that still holds what a fresh value holds.
///
/// The version to reach for on types whose defaults are not empty — a theme
/// payload full of `1.0`s and `-1`s looks thoroughly populated to
/// `assertFullyPopulated` and proves nothing.
@MainActor
func assertFullyCustomized<T>(
    _ value: T,
    comparedTo blueprint: T,
    exempt: Set<String> = [],
    label: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let untouched = ReflectedFields.unchanged(in: value, from: blueprint).subtracting(exempt)
    #expect(untouched.isEmpty, """
        the \(label) fixture leaves \(untouched.sorted()) at their default values, \
        so every test built on it passes those fields for free.
        """, sourceLocation: sourceLocation)
}

/// Fails unless the given values, taken TOGETHER, touch every field of `blueprint`.
///
/// For fixtures where no single value can be exhaustive: a session item is
/// either a Bible reference or a song or a media clip, so all twelve payload
/// fields are only reachable across a set of items. Without this, adding a
/// thirteenth field would leave every session test passing.
@MainActor
func assertCollectivelyPopulated<Element, Blueprint>(
    _ values: [Element],
    covering blueprint: Blueprint,
    exempt: Set<String> = [],
    label: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let everyField = ReflectedFields.names(of: blueprint).subtracting(exempt)
    let touched = values.reduce(into: Set<String>()) { acc, value in
        acc.formUnion(ReflectedFields.names(of: value).subtracting(ReflectedFields.unset(in: value)))
    }
    let never = everyField.subtracting(touched)
    #expect(never.isEmpty,
            "no \(label) in the fixture sets \(never.sorted()) — those fields are carried by nothing and proved by nothing",
            sourceLocation: sourceLocation)
}

/// The three-way coverage contract for one model, in one place.
///
/// All three directions are needed. *Missing* catches a field added to the model
/// and forgotten everywhere else. *Stale* catches a snapshot still listing a
/// field the model renamed or dropped — without it, the missing-check keeps
/// passing while the snapshot describes a model that no longer exists. And an
/// exemption is a claim that losing a field is CORRECT, so it has to name a real
/// field and carry a reason someone can argue with.
@MainActor
func assertFieldCoverage<T: PersistentModel>(
    _ type: T.Type,
    snapshot: String,
    covered: Set<String>,
    exempt: [String: String],
    relationships: Set<String> = [],
    carriedBy: String,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let model = PersistedFieldNames.of(type)

    let missing = model.subtracting(covered).subtracting(exempt.keys).subtracting(relationships)
    #expect(missing.isEmpty, """
        \(type) gained \(missing.sorted()). Add each to \(snapshot) and to \(carriedBy) \
        — or list it in \(snapshot).exemptFields with the reason losing it is correct.
        """, sourceLocation: sourceLocation)

    let stale = covered.union(relationships).subtracting(model)
    #expect(stale.isEmpty, "\(snapshot) still lists \(stale.sorted()), which \(type) no longer has",
            sourceLocation: sourceLocation)

    for (field, reason) in exempt.sorted(by: { $0.key < $1.key }) {
        #expect(model.contains(field),
                "\(snapshot) exempts '\(field)', a field \(type) does not have",
                sourceLocation: sourceLocation)
        #expect(reason.count > 20,
                "the exemption for '\(type).\(field)' needs a real reason, not '\(reason)'",
                sourceLocation: sourceLocation)
    }
}

/// A `Song`'s exportable state, for whole-object comparison across a round trip.
///
/// Equatable so a failure names the differing field rather than saying "not
/// equal". Relationships are covered by their own suites; the exemptions below
/// each carry a reason, because an unexplained exemption is how a real loss
/// gets normalised.
@MainActor struct SongSnapshot: Equatable {
    var title = "", author = "", copyright = "", ccliNumber = ""
    var key = "", tempo = "", songNumber = "", tags = ""
    var titlesJSON = "", language = "", themesJSON = "", style = ""
    var songbookNumber = "", authorWords = "", authorMusic = "", authorTranslation = ""
    var notes = ""
    /// Decoded, for the same reason as `SongSectionSnapshot.lines`: the two
    /// sides use different encoders and the strings differ by key order alone.
    var media: [SongMediaRef] = []
    var extensionsJSON = ""
    var verified = false, sourceFile = ""
    /// The POSITION of the original version, not its UUID.
    ///
    /// A real import mints new version ids, so the raw string always differs and
    /// would report a loss on every import. What actually has to survive is
    /// which arrangement is the original — and E5 covers the id itself, on the
    /// revert path where it genuinely must not change.
    var originalVersionIndex = -1

    init(_ song: Song) {
        title = song.title; author = song.author; copyright = song.copyright
        ccliNumber = song.ccliNumber; key = song.key; tempo = song.tempo
        songNumber = song.songNumber; tags = song.tags
        titlesJSON = song.titlesJSON; language = song.language
        themesJSON = song.themesJSON; style = song.style
        songbookNumber = song.songbookNumber
        authorWords = song.authorWords; authorMusic = song.authorMusic
        authorTranslation = song.authorTranslation
        notes = song.notes; media = song.media
        extensionsJSON = song.extensionsJSON
        verified = song.verified; sourceFile = song.sourceFile
        originalVersionIndex = song.versions.sorted { $0.order < $1.order }
            .firstIndex { $0.id.uuidString == song.originalVersionID } ?? -1
    }

    /// Names this snapshot claims to cover — checked against the model.
    static let coveredFields: Set<String> = [
        "title", "author", "copyright", "ccliNumber", "key", "tempo",
        "songNumber", "tags", "titlesJSON", "language", "themesJSON", "style",
        "songbookNumber", "authorWords", "authorMusic", "authorTranslation",
        "notes", "mediaJSON", "extensionsJSON", "verified", "sourceFile",
        "originalVersionID",
    ]

    /// Deliberately outside the round trip. Each entry is a claim that losing
    /// this field is CORRECT — not that we forgot it.
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; identity is re-established by the duplicate resolver",
        "searchText": "denormalized cache rebuilt from title/aliases/author/lyrics",
        "editLogJSON": "internal change log, documented as never exported (SongModels.swift:153)",
        "modifiedDate": "a real import must NOT adopt a stranger's timestamp",
    ]

    static let relationshipFields: Set<String> = ["collection", "songbook", "versions", "verses"]
}

/// A `SongVersion` and its sections — where the lyrics actually live.
///
/// `SongSnapshot` covers only the song's own scalars, so until now the entire
/// version graph crossed the round trip unasserted: an arrangement, its chords,
/// its per-line translations and its override metadata could all have vanished
/// without a single test noticing.
@MainActor struct SongVersionSnapshot: Equatable {
    var name = "", displayTitle = "", author = "", language = "", key = ""
    var capo = 0, tempo = "", timeSignature = "", copyright = "", ccliNumber = ""
    var source = "", repeatStyle = "", titlesJSON = ""
    var authorWords = "", authorMusic = "", authorTranslation = ""
    var style = "", songbookNumber = "", themesJSON = "", notes = "", songbookName = ""
    var overridesMetadata = false, arrangementJSON = "", order = 0
    var sections: [SongSectionSnapshot] = []

    init(_ v: SongVersion) {
        name = v.name; displayTitle = v.displayTitle; author = v.author
        language = v.language; key = v.key; capo = v.capo; tempo = v.tempo
        timeSignature = v.timeSignature; copyright = v.copyright
        ccliNumber = v.ccliNumber; source = v.source; repeatStyle = v.repeatStyle
        titlesJSON = v.titlesJSON
        authorWords = v.authorWords; authorMusic = v.authorMusic
        authorTranslation = v.authorTranslation
        style = v.style; songbookNumber = v.songbookNumber
        themesJSON = v.themesJSON; notes = v.notes; songbookName = v.songbookName
        overridesMetadata = v.overridesMetadata
        arrangementJSON = v.arrangementJSON; order = v.order
        sections = v.sections.sorted { $0.order < $1.order }.map(SongSectionSnapshot.init)
    }

    static let coveredFields: Set<String> = [
        "name", "displayTitle", "author", "language", "key", "capo", "tempo",
        "timeSignature", "copyright", "ccliNumber", "source", "repeatStyle",
        "titlesJSON", "authorWords", "authorMusic", "authorTranslation", "style",
        "songbookNumber", "themesJSON", "notes", "songbookName",
        "overridesMetadata", "arrangementJSON", "order", "sections",
    ]
    static let exemptFields: [String: String] = [
        "id": "regenerated by the import, which is exactly the defect E5 fixes — asserted on its own in the session suite",
    ]
    static let relationshipFields: Set<String> = ["song"]
}

@MainActor struct SongSectionSnapshot: Equatable {
    var sectionKey = "", type = "", label = ""
    var order = 0, repeatCount = 0
    /// Decoded, never the raw `linesJSON`. The two sides serialize through
    /// different encoders, so the strings differ by KEY ORDER on identical
    /// content — comparing them reports a data loss that did not happen.
    var lines: [SongLine] = []
    var plainText = ""

    init(_ s: SongSection) {
        sectionKey = s.sectionKey; type = s.type; label = s.label
        order = s.order; repeatCount = s.repeatCount
        lines = s.lines; plainText = s.plainText
    }

    static let coveredFields: Set<String> = [
        "sectionKey", "type", "label", "order", "repeatCount", "linesJSON", "plainText",
    ]
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; a section's identity is its sectionKey within its version",
    ]
    static let relationshipFields: Set<String> = ["version"]
}

@MainActor struct ModelFieldCoverageTests {

    @Test func songSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            Song.self, snapshot: "SongSnapshot",
            covered: SongSnapshot.coveredFields,
            exempt: SongSnapshot.exemptFields,
            relationships: SongSnapshot.relationshipFields,
            carriedBy: "ExportService.songDictV2 and TopPresenterSongImporter")
    }

    @Test func bibleModuleSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            BibleModule.self, snapshot: "BibleModuleSnapshot",
            covered: BibleModuleSnapshot.coveredFields,
            exempt: BibleModuleSnapshot.exemptFields,
            carriedBy: "ExportService.exportToTopPresenterJSON and TopPresenterBibleImporter")
    }

    @Test func bibleBookSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            BibleBook.self, snapshot: "BibleBookSnapshot",
            covered: BibleBookSnapshot.coveredFields,
            exempt: BibleBookSnapshot.exemptFields,
            relationships: BibleBookSnapshot.relationshipFields,
            carriedBy: "ExportService.exportToTopPresenterJSON and TopPresenterBibleImporter")
    }

    @Test func bibleChapterSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            BibleChapter.self, snapshot: "BibleChapterSnapshot",
            covered: BibleChapterSnapshot.coveredFields,
            exempt: BibleChapterSnapshot.exemptFields,
            relationships: BibleChapterSnapshot.relationshipFields,
            carriedBy: "ExportService.exportToTopPresenterJSON and TopPresenterBibleImporter")
    }

    @Test func bibleVerseSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            BibleVerse.self, snapshot: "BibleVerseSnapshot",
            covered: BibleVerseSnapshot.coveredFields,
            exempt: BibleVerseSnapshot.exemptFields,
            relationships: BibleVerseSnapshot.relationshipFields,
            carriedBy: "ExportService.exportToTopPresenterJSON and TopPresenterBibleImporter")
    }

    @Test func songVersionSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            SongVersion.self, snapshot: "SongVersionSnapshot",
            covered: SongVersionSnapshot.coveredFields,
            exempt: SongVersionSnapshot.exemptFields,
            relationships: SongVersionSnapshot.relationshipFields,
            carriedBy: "ExportService.songDictV2 and TopPresenterSongImporter")
    }

    @Test func songSectionSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            SongSection.self, snapshot: "SongSectionSnapshot",
            covered: SongSectionSnapshot.coveredFields,
            exempt: SongSectionSnapshot.exemptFields,
            relationships: SongSectionSnapshot.relationshipFields,
            carriedBy: "ExportService.songDictV2 and TopPresenterSongImporter")
    }

    @Test func presentationSlideSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            PresentationSlide.self, snapshot: "PresentationSlideSnapshot",
            covered: PresentationSlideSnapshot.coveredFields,
            exempt: PresentationSlideSnapshot.exemptFields,
            carriedBy: "SlideDeckArchive (.tpslides)")
    }

    @Test func serviceScheduleSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            ServiceSchedule.self, snapshot: "ServiceScheduleSnapshot",
            covered: ServiceScheduleSnapshot.coveredFields,
            exempt: ServiceScheduleSnapshot.exemptFields,
            carriedBy: "SessionArchive and SessionArchiveService")
    }

    @Test func scheduleItemSnapshotAccountsForEveryStoredField() {
        assertFieldCoverage(
            ScheduleItem.self, snapshot: "ScheduleItemSnapshot",
            covered: ScheduleItemSnapshot.coveredFields,
            exempt: ScheduleItemSnapshot.exemptFields,
            relationships: ScheduleItemSnapshot.relationshipFields,
            carriedBy: "SessionArchive.Item and SessionArchiveService")
    }
}

// MARK: - Song round trip (GOAT)
//
// An export is how songs get to another computer, and importing one over the
// song it came from replaces every field: what the exporter leaves out is gone.
@MainActor struct SongRoundTripTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    /// Every exportable field set to a distinctive non-default value.
    /// `assertFullyPopulated` keeps it honest as the model grows.
    private func fullyPopulatedSong(in ctx: ModelContext) -> Song {
        let song = Song(title: "Mare ești Tu", author: "Anon",
                        copyright: "© 1953", ccliNumber: "7104200", songNumber: "7")
        ctx.insert(song)
        // Deliberately DISCRIMINATING values. An earlier version of this fixture
        // used song.key == the version's key and tags == themes.joined(", "),
        // so three of the losses below reconstructed by accident and the test
        // under-reported the bug. A fixture whose values can be re-derived from
        // elsewhere proves nothing.
        song.key = "D"                    // version's key is G — must not be re-derived
        song.tempo = "72"
        song.tags = "botez, seara"        // themes are worship/easter — must not be re-derived
        song.titles = ["How Great Thou Art"]
        song.language = "ro"
        song.themes = ["worship", "easter"]
        song.style = "imn"
        song.songbookNumber = "42"
        song.authorWords = "Carl Boberg"
        song.authorMusic = "Trad."
        song.authorTranslation = "N. Moldoveanu"
        song.notes = "verificat 2026"
        song.media = [SongMediaRef(role: "audio", kind: "mp3", filename: "mare.mp3", bookmark: nil)]
        song.extensionsJSON = #"{"anatomiaEvangheliei":"da"}"#
        song.verified = true
        song.sourceFile = "mare-esti-tu.tpsong"
        // With a songbook present, songDictV2 takes the branch that drops
        // songNumber; without one it drops songbookNumber. Both must survive.
        let book = Songbook(name: "Cântările Evangheliei", publisher: "X", language: "ro", year: "1990")
        ctx.insert(book)
        song.songbook = book

        let v = SongVersion(name: "Clasică", order: 0, language: "ro",
                            key: "G", capo: 2, tempo: "72", timeSignature: "4/4",
                            copyright: "© 1953 v", ccliNumber: "7104201", source: "eBiblia")
        v.displayTitle = "Mare ești Tu (clasică)"
        v.author = "Anon (v)"
        v.repeatStyle = "bracket"
        v.titles = ["How Great Thou Art (v)"]
        v.authorWords = "Carl Boberg (v)"
        v.authorMusic = "Trad. (v)"
        v.authorTranslation = "N. Moldoveanu (v)"
        v.style = "imn (v)"
        v.songbookNumber = "43"
        v.themes = ["worship (v)"]
        v.notes = "note de versiune"
        v.songbookName = "Cântările Evangheliei (v)"
        v.overridesMetadata = true
        v.arrangement = ["v1", "c"]
        v.song = song
        ctx.insert(v)
        let s1 = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0,
                             repeatCount: 2, lines: [
            SongLine(text: "Mare ești Tu", chords: [SongChord(sym: "G", pos: 0)],
                     translations: ["en": "How great Thou art"])
        ])
        s1.version = v
        ctx.insert(s1)
        song.originalVersionID = v.id.uuidString
        return song
    }

    @Test func theFixtureIsExhaustive() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        // The only version IS the original, so its index is 0 — the same
        // structural reason `order` is exempt below, not a gap in the fixture.
        assertFullyPopulated(SongSnapshot(song), exempt: ["originalVersionIndex"])
        let version = try #require(song.versions.first)
        // `order` is 0 on both because this is the first (and only) version, and
        // its first section. That is what a real one-arrangement song looks
        // like, so ordering gets its own test below rather than a fixture value
        // that could not occur.
        assertFullyPopulated(SongVersionSnapshot(version), exempt: ["order"])
        assertFullyPopulated(SongSectionSnapshot(try #require(version.sections.first)),
                             exempt: ["order"])
    }

    /// The version graph, which `SongSnapshot` does not reach: an arrangement,
    /// its chords, its per-line translations and its override metadata all
    /// crossed the round trip unasserted until now.
    @Test
    func theVersionGraphSurvivesAGoatRoundTrip() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        let before = song.versions.sorted { $0.order < $1.order }.map(SongVersionSnapshot.init)

        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: json))
        let rebuilt = Song(title: "")
        ctx.insert(rebuilt)
        rebuilt.fill(with: SongRecord(result), in: ctx)

        let after = rebuilt.versions.sorted { $0.order < $1.order }.map(SongVersionSnapshot.init)
        #expect(after == before)
    }

    /// An eighth lost field, and one the plan did not list: `versionDictV2`
    /// (`ExportService.swift:382-408`) emits every version field EXCEPT its
    /// alternate titles. A version exists to be a different rendition — a
    /// translation, a songbook variant — so the name it goes by is not
    /// incidental to it.
    @Test
    func theVersionsAlternateTitlesSurvive() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: json))
        let rebuilt = Song(title: "")
        ctx.insert(rebuilt)
        rebuilt.fill(with: SongRecord(result), in: ctx)

        let version = try #require(rebuilt.versions.first)
        #expect(version.titles == ["How Great Thou Art (v)"],
                "the version's alternate titles are lost — versionDictV2 emits no `titles` key")
    }

    /// Ordering across several arrangements, which one version cannot show.
    /// A song with three renditions is the app's headline case, and the running
    /// order of its arrangements is what the operator picks from.
    @Test func severalArrangementsKeepTheirOrder() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        for (index, name) in ["Tineret", "Instrumentală"].enumerated() {
            let extra = SongVersion(name: name, order: index + 1, language: "ro", key: "A")
            extra.song = song
            ctx.insert(extra)
            let section = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1",
                                      order: 0, lines: [SongLine(text: "linie \(name)")])
            section.version = extra
            ctx.insert(section)
        }

        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: json))
        let rebuilt = Song(title: "")
        ctx.insert(rebuilt)
        rebuilt.fill(with: SongRecord(result), in: ctx)

        let names = rebuilt.versions.sorted { $0.order < $1.order }.map(\.name)
        #expect(names == ["Clasică", "Tineret", "Instrumentală"])
        #expect(rebuilt.versions.sorted { $0.order < $1.order }.map(\.order) == [0, 1, 2])
    }

    @Test
    func everyFieldSurvivesAGoatRoundTrip() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        let before = SongSnapshot(song)

        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: json))
        let rebuilt = Song(title: "")
        ctx.insert(rebuilt)
        rebuilt.fill(with: SongRecord(result), in: ctx)

        #expect(SongSnapshot(rebuilt) == before)
    }

    @Test
    func theSevenLostFieldsAreNamedIndividually() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: json))
        let rebuilt = Song(title: "")
        ctx.insert(rebuilt)
        rebuilt.fill(with: SongRecord(result), in: ctx)

        #expect(rebuilt.key == "D", "key lost — re-derived from the version instead")
        #expect(rebuilt.tempo == "72", "tempo lost")
        #expect(rebuilt.tags == "botez, seara", "tags lost — rewritten from themes")
        #expect(rebuilt.songNumber == "7", "songNumber lost — emitted only when songbook == nil")
        #expect(rebuilt.sourceFile == "mare-esti-tu.tpsong", "sourceFile lost")
        // songbookNumber is NOT asserted here — see the companion test below.
    }

    /// `songDictV2` emits `songbook` **or** `songNumber` in an if/else
    /// (`ExportService.swift:362-369`), so exactly one of the pair is always
    /// lost and no single fixture can demonstrate both: with a songbook you lose
    /// `songNumber`, without one you lose `songbookNumber`.
    @Test
    func theSongbookPairIsMutuallyExclusiveAndOneIsAlwaysLost() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        song.songbook = nil               // take the OTHER branch
        song.songbookNumber = "42"

        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: json))
        let rebuilt = Song(title: "")
        ctx.insert(rebuilt)
        rebuilt.fill(with: SongRecord(result), in: ctx)

        #expect(rebuilt.songbookNumber == "42",
                "songbookNumber lost — emitted only inside the songbook dict")
    }

    @Test
    func aSongFilledFromItsOwnExportIsTheSame() throws {
        let ctx = try makeContext()
        let song = fullyPopulatedSong(in: ctx)
        let before = SongSnapshot(song)

        let snapshot = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: snapshot))
        song.fill(with: SongRecord(result), in: ctx)

        #expect(SongSnapshot(song) == before, "the export has to hold everything")
    }
}

// MARK: - Bible round trip (GOAT)
//
// The native Bible format had ZERO round-trip coverage: every existing Bible
// test either parses a foreign format or hand-builds a small JSON literal, so
// nothing ever asserted that what `ExportService` writes is what
// `TopPresenterBibleImporter` reads back. That is the format shipping 70
// translations in `bibles-1`.

/// `_extensions` compared as a decoded dictionary.
///
/// The two sides re-serialize through different code paths (`JSONSerialization`
/// on export, `JSONSerialization` again on import, neither with sorted keys), so
/// comparing the raw strings would fail on key order rather than on content.
nonisolated enum ExtensionPayload {
    static func decoded(_ json: String?) -> [String: String] {
        guard let json, let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj.compactMapValues { $0 as? String }
    }
}

/// A whole `BibleModule` tree, for comparison across a round trip.
///
/// Nested rather than flat: a book that loses its introduction and a verse that
/// loses its gloss are both losses *of the module*, and one comparison finds
/// either — naming the level it happened at.
struct BibleModuleSnapshot: Equatable {
    var name = "", abbreviation = "", language = "", sourceFormat = ""
    var moduleDescription = "", versification = "", canon = "", contentID = ""
    var nameLocal = "", languageName = "", copyright = "", aboutText = "", textSource = ""
    var year = 0, direction = ""
    var hasWordsOfChrist = false, hasStrongs = false, incomplete = false
    var extensions: [String: String] = [:]
    var books: [BibleBookSnapshot] = []

    init(_ m: BibleModule) {
        name = m.name; abbreviation = m.abbreviation; language = m.language
        sourceFormat = m.sourceFormat; moduleDescription = m.moduleDescription
        versification = m.versification ?? ""; canon = m.canon ?? ""
        contentID = m.contentID
        nameLocal = m.nameLocal; languageName = m.languageName
        copyright = m.copyright; aboutText = m.aboutText; textSource = m.textSource
        year = m.year ?? 0; direction = m.direction
        hasWordsOfChrist = m.hasWordsOfChrist; hasStrongs = m.hasStrongs
        incomplete = m.incomplete
        extensions = ExtensionPayload.decoded(m.extensionsJSON)
        books = m.books.sorted { $0.bookNumber < $1.bookNumber }.map(BibleBookSnapshot.init)
    }

    static let coveredFields: Set<String> = [
        "name", "abbreviation", "language", "sourceFormat", "moduleDescription",
        "versification", "canon", "nameLocal", "languageName", "copyright",
        "aboutText", "textSource", "year", "direction", "hasWordsOfChrist",
        "hasStrongs", "incomplete", "extensionsJSON", "contentID", "books",
    ]

    static let exemptFields: [String: String] = [
        "id": "regenerated on import; identity is re-established by the duplicate resolver (plan §4.2)",
        "importDate": "means 'when THIS library imported it' — adopting the exporter's date would be a lie",
    ]
}

struct BibleBookSnapshot: Equatable {
    var name = "", bookNumber = 0, testament = ""
    var nameEnglish = "", abbreviation = "", abbreviationEnglish = ""
    var expectedChapters = 0, introduction = ""
    var extensions: [String: String] = [:]
    var chapters: [BibleChapterSnapshot] = []

    init(_ b: BibleBook) {
        name = b.name; bookNumber = b.bookNumber; testament = b.testament
        nameEnglish = b.nameEnglish; abbreviation = b.abbreviation
        abbreviationEnglish = b.abbreviationEnglish
        expectedChapters = b.expectedChapters; introduction = b.introduction
        extensions = ExtensionPayload.decoded(b.extensionsJSON)
        chapters = b.sortedChapters.map(BibleChapterSnapshot.init)
    }

    static let coveredFields: Set<String> = [
        "name", "bookNumber", "testament", "nameEnglish", "abbreviation",
        "abbreviationEnglish", "expectedChapters", "introduction",
        "extensionsJSON", "chapters",
    ]
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; a book's identity is its number within its module",
    ]
    /// Parent back-reference — structure, not content.
    static let relationshipFields: Set<String> = ["module"]
}

struct BibleChapterSnapshot: Equatable {
    var chapterNumber = 0
    var headings: [BibleHeading] = []
    var extensions: [String: String] = [:]
    var verses: [BibleVerseSnapshot] = []

    init(_ c: BibleChapter) {
        chapterNumber = c.chapterNumber
        headings = c.headings
        extensions = ExtensionPayload.decoded(c.extensionsJSON)
        verses = c.sortedVerses.map(BibleVerseSnapshot.init)
    }

    static let coveredFields: Set<String> = [
        "chapterNumber", "headingsJSON", "extensionsJSON", "verses",
    ]
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; a chapter's identity is its number within its book",
    ]
    static let relationshipFields: Set<String> = ["book"]
}

struct BibleVerseSnapshot: Equatable {
    var verseNumber = 0, text = ""
    var runs: [VerseRun] = []
    var footnotes: [BibleFootnote] = []
    var crossReferences: [BibleCrossRef] = []
    var hasWordsOfChrist = false
    var gloss = ""
    var poetryIndent = 0
    var extensions: [String: String] = [:]

    init(_ v: BibleVerse) {
        verseNumber = v.verseNumber; text = v.text
        runs = v.runs; footnotes = v.footnotes; crossReferences = v.crossReferences
        hasWordsOfChrist = v.hasWordsOfChrist; gloss = v.gloss
        poetryIndent = v.poetryIndent ?? 0
        extensions = ExtensionPayload.decoded(v.extensionsJSON)
    }

    static let coveredFields: Set<String> = [
        "verseNumber", "text", "runsJSON", "footnotesJSON", "crossRefsJSON",
        "hasWordsOfChrist", "gloss", "poetryIndent", "extensionsJSON",
    ]
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; a verse's identity is its number within its chapter",
    ]
    static let relationshipFields: Set<String> = ["chapter"]
}

@MainActor struct BibleRoundTripTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    /// A module whose every value the importer cannot re-derive from anything
    /// else in the file.
    ///
    /// It is deliberately NOT a plausible Bible. A plausible one would let
    /// several fields pass by reconstruction rather than by preservation:
    ///
    /// - `testament` is `"DC"` on book **46**, where the importer's fallback
    ///   (`bookNumber <= 39 ? "OT" : "NT"`) would say `"NT"`
    /// - `hasWordsOfChrist` is true on a verse whose runs contain **no** `woc`
    ///   run, because the importer ORs the flag with `runs.contains { woc }`
    /// - `moduleDescription` differs from `copyright`, which the importer falls
    ///   back to when `description` is absent
    /// - `name`, `nameLocal` and `abbreviation` all differ, because the module
    ///   name falls back through all three
    /// - `direction` is `"rtl"`, since `"ltr"` is what the importer defaults to
    ///   and the exporter skips — a `"ltr"` fixture proves nothing about it
    /// - `sourceFormat` is `"osis"`, not `"topPresenter"`: this module came from
    ///   somewhere else, and where it came from is part of what has to survive
    /// - heading `beforeVerse`/`level` are 2, not the decoder's defaults of 1
    /// - footnote `marker` is non-empty and cross-ref `label` is non-nil, both
    ///   of which the decoders happily default
    func fullyPopulatedModule(in ctx: ModelContext) -> BibleModule {
        let module = BibleModule(
            name: "Biblia Ortodoxă Sinodală",
            abbreviation: "BOS",
            language: "ro",
            sourceFormat: "osis",
            moduleDescription: "Ediția sinodală, cu deuterocanonice",
            versification: "lxx",
            canon: "orthodox",
            nameLocal: "Sfânta Scriptură",
            languageName: "Română",
            copyright: "© 1988 Institutul Biblic",
            aboutText: "CUVÂNT ÎNAINTE — despre această ediție.",
            textSource: "Ediția tipărită 1988",
            year: 1988,
            direction: "rtl",
            hasWordsOfChrist: true,
            hasStrongs: true,
            incomplete: true,
            extensionsJSON: #"{"tpModuleNote":"extensii la nivel de modul"}"#
        )
        ctx.insert(module)

        let book = BibleBook(
            name: "Înțelepciunea lui Solomon",
            bookNumber: 46,
            testament: "DC",
            nameEnglish: "Wisdom of Solomon",
            abbreviation: "Înț",
            abbreviationEnglish: "Wis",
            expectedChapters: 19,
            introduction: "Introducere la cartea Înțelepciunii.",
            extensionsJSON: #"{"tpBookNote":"extensii la nivel de carte"}"#
        )
        book.module = module

        let chapter = BibleChapter(
            chapterNumber: 3,
            headingsJSON: BibleRichData.encode([
                BibleHeading(beforeVerse: 2, level: 2, text: "Soarta celor drepți")
            ]),
            extensionsJSON: #"{"tpChapterNote":"extensii la nivel de capitol"}"#
        )
        chapter.book = book

        // Verse 1 carries every rich field at once — and its runs are `add`,
        // never `woc`, so the words-of-Christ flag has to survive on its own.
        let v1 = BibleVerse(
            verseNumber: 1,
            text: "Sufletele drepților sunt în mâna lui Dumnezeu.",
            runsJSON: BibleRichData.encode([
                VerseRun(text: "Sufletele drepților", kind: "add",
                         strong: "H5315", morph: "N-NSF", gloss: "souls-of-the-righteous"),
                VerseRun(text: " sunt în mâna lui Dumnezeu.", kind: "plain")
            ]),
            footnotesJSON: BibleRichData.encode([
                BibleFootnote(marker: "a", text: "Sau: în puterea lui Dumnezeu.")
            ]),
            crossRefsJSON: BibleRichData.encode([
                BibleCrossRef(label: "cf.", targets: ["Deut 33:3", "Ioan 10:28"])
            ]),
            hasWordsOfChrist: true,
            gloss: "the souls of the righteous are in God's hand",
            poetryIndent: 2,
            extensionsJSON: #"{"tpVerseNote":"extensii la nivel de verset"}"#
        )
        v1.chapter = chapter

        // Verse 2 is deliberately narrow: it exists to exercise a `woc` run and
        // verse ordering. `theFixtureIsExhaustive` checks verse 1 only.
        let v2 = BibleVerse(
            verseNumber: 2,
            text: "Eu sunt lumina lumii.",
            runsJSON: BibleRichData.encode([VerseRun(text: "Eu sunt lumina lumii.", kind: "woc")]),
            hasWordsOfChrist: true
        )
        v2.chapter = chapter

        return module
    }

    /// Round trip through a real file, into a SEPARATE store.
    ///
    /// A separate store matters: re-importing into the same one hits the
    /// same-abbreviation duplicate path, and `.keepBoth` would rename the module
    /// to "… (2)" — a rename that has nothing to do with format integrity would
    /// show up as a name loss and obscure the real ones.
    private func roundTrip(_ module: BibleModule) async throws -> BibleModule {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("rt_bible_\(UUID().uuidString).tpbible")
        try await ExportService.exportBible(module: module, to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let fresh = try makeContext()
        return try await ImportService.importBible(
            fileURL: url, format: .topPresenter, modelContext: fresh, resolution: .keepBoth).module
    }

    @Test func theFixtureIsExhaustive() throws {
        let ctx = try makeContext()
        let snapshot = BibleModuleSnapshot(fullyPopulatedModule(in: ctx))
        assertFullyPopulated(snapshot)
        let book = try #require(snapshot.books.first)
        assertFullyPopulated(book)
        let chapter = try #require(book.chapters.first)
        assertFullyPopulated(chapter)
        let verse = try #require(chapter.verses.first)
        assertFullyPopulated(verse)
    }

    @Test
    func everyFieldSurvivesAGoatRoundTrip() async throws {
        let ctx = try makeContext()
        let module = fullyPopulatedModule(in: ctx)
        let before = BibleModuleSnapshot(module)

        let rebuilt = try await roundTrip(module)

        #expect(BibleModuleSnapshot(rebuilt) == before)
    }

    /// E1 — the asymmetry is one level deep and invisible from either side alone:
    /// `ExportService.swift:155` writes `translationDict["_extensions"]`, and
    /// `TopPresenterBibleImporter.swift:176` reads `json["_extensions"]` from the
    /// ROOT. Book, chapter and verse extensions round-trip correctly, which is
    /// exactly why nobody noticed the module's do not.
    @Test
    func moduleExtensionsSurviveWhileTheOtherThreeLevelsAlreadyDo() async throws {
        let ctx = try makeContext()
        let rebuilt = try await roundTrip(fullyPopulatedModule(in: ctx))
        let snapshot = BibleModuleSnapshot(rebuilt)

        // The control: these three prove the mechanism works and isolate the bug
        // to the module level rather than to `_extensions` in general.
        let book = try #require(snapshot.books.first)
        let chapter = try #require(book.chapters.first)
        let verse = try #require(chapter.verses.first)
        #expect(book.extensions["tpBookNote"] == "extensii la nivel de carte")
        #expect(chapter.extensions["tpChapterNote"] == "extensii la nivel de capitol")
        #expect(verse.extensions["tpVerseNote"] == "extensii la nivel de verset")

        #expect(snapshot.extensions["tpModuleNote"] == "extensii la nivel de modul",
                "module _extensions lost — written under `translation`, read from the root")
    }

    /// E2 — `importBible` hardcodes `sourceFormat: format.rawValue`, so every
    /// module that passes through an export becomes "topPresenter" and forgets
    /// it was ever OSIS, Zefania or MySword. The exporter never writes the field
    /// at all, so there is nothing for the importer to preserve either.
    @Test
    func theOriginalSourceFormatSurvives() async throws {
        let ctx = try makeContext()
        let rebuilt = try await roundTrip(fullyPopulatedModule(in: ctx))

        #expect(rebuilt.sourceFormat == "osis",
                "sourceFormat became '\(rebuilt.sourceFormat)' — the module's provenance was overwritten by the format it happened to be re-imported from")
    }

    /// E3 — `TopPresenterBibleImporter.swift:118` parses `poetryIndent` into
    /// `BibleImportVerse`, `ImportService` never reads it back out, and no model
    /// has anywhere to put it. Parsed, carried one layer, dropped. This asserts
    /// the field exists before asserting any value survives it.
    @Test
    func poetryIndentHasSomewhereToLand() {
        #expect(PersistedFieldNames.of(BibleVerse.self).contains("poetryIndent"), """
            BibleImportVerse.poetryIndent is parsed from every TopPresenter Bible \
            and then discarded, because BibleVerse has no field for it.
            """)
    }

    /// G4 — the guarantee named in plan §4.4: importing the same file twice with
    /// default policies is a no-op. Today the default is `.keepBoth`, so the
    /// second import silently creates "Biblia Ortodoxă Sinodală (2)".
    @Test
    func importingTheSameFileTwiceIsANoOp() async throws {
        let source = try makeContext()
        let module = fullyPopulatedModule(in: source)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("idem_bible_\(UUID().uuidString).tpbible")
        try await ExportService.exportBible(module: module, to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let target = try makeContext()
        _ = try await ImportService.importBible(fileURL: url, format: .topPresenter, modelContext: target)
        _ = try await ImportService.importBible(fileURL: url, format: .topPresenter, modelContext: target)

        let modules = try target.fetch(FetchDescriptor<BibleModule>())
        #expect(modules.count == 1,
                "the same file imported twice produced \(modules.map(\.name)) — identical content must be skipped, not duplicated")
    }
}

// MARK: - Session round trip (.tpschedule)
//
// `exportImportRoundTripPreservesEverything` does not preserve everything, and
// never claimed to in code: it asserts five fields across three item kinds and
// never builds a song or media item at all. A session's whole job is to survive
// leaving one library and arriving at another, so what it drops on the way is
// the one thing worth pinning down.

/// A `ScheduleItem`'s exportable state. The payload is compared as a decoded
/// struct, not as `payloadJSON`: both sides re-encode it, and comparing the
/// strings would turn a key-order difference into a phantom data loss.
@MainActor struct ScheduleItemSnapshot: Equatable {
    var title = "", itemType = "", content = "", subtitle = ""
    var order = 0
    var payload = SessionItemPayload()

    /// The blueprint `assertCollectivelyPopulated` reflects over.
    init() {}

    init(_ i: ScheduleItem) {
        title = i.title; itemType = i.itemType; content = i.content
        subtitle = i.subtitle; order = i.order
        payload = SessionService.payload(for: i)
    }

    static let coveredFields: Set<String> = [
        "title", "itemType", "content", "subtitle", "order", "payloadJSON",
    ]
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; a session item's identity is its order within its session",
        "referenceID": "documented dead field (PresentationModels.swift:213) — kept only so old stores still open",
    ]
    static let relationshipFields: Set<String> = ["schedule"]
}

@MainActor struct ServiceScheduleSnapshot: Equatable {
    var name = "", notes = ""
    var date = Date.distantPast
    var items: [ScheduleItemSnapshot] = []

    init(_ s: ServiceSchedule) {
        name = s.name; notes = s.notes; date = s.date
        items = s.sortedItems.map(ScheduleItemSnapshot.init)
    }

    static let coveredFields: Set<String> = ["name", "notes", "date", "items"]
    /// Not compared across a round trip: a locally-authored session has none
    /// until it is exported, and one that arrived carries the sender's. Its
    /// behaviour is asserted directly by the idempotency test instead.
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; identity comes from sourceSessionID instead",
        "sourceSessionID": "the SENDER's identity, deliberately not the local id — asserted by importingTheSameSessionTwiceIsANoOp",
    ]
}

@MainActor struct SessionRoundTripTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    /// A session holding one of every item kind, built through `SessionService`
    /// rather than by hand — a fixture that writes payloads directly would test
    /// the archive against itself and skip the code that fills them in.
    ///
    /// The date is a whole second on purpose: `dateISO` is written by
    /// `ISO8601DateFormatter`, which has no sub-second precision, so a `.now`
    /// fixture would fail on milliseconds and say nothing about the format.
    private func fullyPopulatedSession(in ctx: ModelContext) -> ServiceSchedule {
        let date = ISO8601DateFormatter().date(from: "2026-08-09T08:30:00Z") ?? .now
        let schedule = ServiceSchedule(name: "Duminică dimineața", date: date, notes: "Cu botez")
        ctx.insert(schedule)

        SessionService.append(.bible(translation: "EDC100", bookNumber: 43, bookName: "Ioan",
                                     chapter: 3, verseStart: 16, verseEnd: 20,
                                     displayReference: "Ioan 3:16,18-20", snapshotText: "Fiindcă atât de mult…",
                                     moduleID: UUID(uuidString: "6A1D3B9E-2F4C-4E8A-9B1D-3C5E7F9A0B2C"),
                                     verses: VerseNumbers("16,18-20")),
                              to: schedule, context: ctx)

        // A song item, which nothing has ever round-tripped.
        let song = Song(title: "Mare ești Tu", author: "Anon", ccliNumber: "7104200")
        ctx.insert(song)
        let version = SongVersion(name: "Clasică", order: 0, language: "ro", key: "G")
        version.song = song
        ctx.insert(version)
        // The version needs a section: a version with no sections does not
        // survive an export/rebuild at all, and a test about version IDENTITY
        // would then be failing for the unrelated reason that it vanished.
        let section = SongSection(sectionKey: "v1", type: "verse", label: "Strofa 1", order: 0, lines: [
            SongLine(text: "Mare ești Tu", chords: [], translations: [:])
        ])
        section.version = version
        ctx.insert(section)
        SessionService.append(.song(song, version: version), to: schedule, context: ctx)

        let media = MediaItem(name: "intro.mp4", filePath: "/a/intro.mp4", mediaType: "video")
        ctx.insert(media)
        SessionService.append(.media(media), to: schedule, context: ctx)

        SessionService.append(.text(title: "Anunțuri", content: "Program de vară", slide: UUID()), to: schedule, context: ctx)

        let slide = PresentationSlide(title: "Bun venit", content: "Ne bucurăm că ești aici", slideType: "text", order: 0)
        let deck = SlideDecks.Deck(id: UUID(), name: "Bun venit", slides: [slide])
        (slide.deckID, slide.deckName) = (deck.id, deck.name)
        ctx.insert(slide)
        SessionService.append(.slides(deck), to: schedule, context: ctx)

        SessionService.append(.blank, to: schedule, context: ctx)
        return schedule
    }

    /// Import into a library that already holds the same media, so the media
    /// re-link succeeds and the comparison is about the format rather than about
    /// a deliberately unresolvable reference.
    private func roundTrip(_ schedule: ServiceSchedule) throws -> ServiceSchedule {
        let data = try SessionArchiveService.export(schedule)
        let dest = try makeContext()
        for item in schedule.sortedItems where item.itemType == "media" {
            let payload = SessionService.payload(for: item)
            let local = MediaItem(name: payload.mediaName, filePath: "/b/\(payload.mediaName)",
                                  mediaType: item.subtitle.lowercased())
            dest.insert(local)
        }
        try dest.save()
        return try SessionArchiveService.importSession(data, context: dest).schedule
    }

    @Test func theFixtureExercisesEveryItemKindAndEveryPayloadField() throws {
        let ctx = try makeContext()
        let items = ServiceScheduleSnapshot(fullyPopulatedSession(in: ctx)).items

        #expect(Set(items.map(\.itemType)) == ["bible", "song", "media", "text", "slides", "blank"],
                "a kind with no fixture item is a kind with no coverage")

        // No single item can be exhaustive — a Bible reference has no songKey —
        // so the payload fields are only reachable across the whole set.
        assertCollectivelyPopulated(items.map(\.payload), covering: SessionItemPayload(),
                                    label: "session item payload")
        assertCollectivelyPopulated(items, covering: ScheduleItemSnapshot(),
                                    exempt: ["payload"], label: "session item")
    }

    @Test func everySessionFieldSurvivesTheArchive() throws {
        let ctx = try makeContext()
        let schedule = fullyPopulatedSession(in: ctx)
        var before = ServiceScheduleSnapshot(schedule)

        let imported = try roundTrip(schedule)

        // The media item is deliberately re-linked to the destination library's
        // own copy, so its id legitimately changes; the NAME is what has to
        // survive, and it is what the re-link matched on.
        for index in before.items.indices where before.items[index].itemType == "media" {
            before.items[index].payload.mediaID = ""
        }
        var after = ServiceScheduleSnapshot(imported)
        for index in after.items.indices where after.items[index].itemType == "media" {
            after.items[index].payload.mediaID = ""
        }

        #expect(after == before)
    }

    /// The song payload specifically — four fields, none of them ever asserted
    /// before, and the two that matter (`songKey`, `versionID`) are what makes a
    /// shared running order point at the right arrangement on arrival.
    @Test func theSongItemArrivesWithItsStableReferenceIntact() throws {
        let ctx = try makeContext()
        let schedule = fullyPopulatedSession(in: ctx)
        let sent = try #require(schedule.sortedItems.first { $0.itemType == "song" })
        let sentPayload = SessionService.payload(for: sent)

        let imported = try roundTrip(schedule)
        let arrived = try #require(imported.sortedItems.first { $0.itemType == "song" })
        let payload = SessionService.payload(for: arrived)

        #expect(payload.songKey == sentPayload.songKey)
        #expect(payload.songTitle == "Mare ești Tu")
        #expect(payload.versionID == sentPayload.versionID)
        #expect(payload.versionName == "Clasică")
        #expect(arrived.subtitle == "Anon · Clasică", "the display snapshot is what shows when the song is not in the destination library")
    }

    /// Every file counts its arrangements from one: a song put together from
    /// three has the same name three times, and another library other ids.
    @Test(arguments: [true, false]) func aSongItemFindsItsArrangementAmongThoseOfOneName(isOld: Bool) throws {
        func song(in context: ModelContext) throws -> Song {
            let song = Song(title: "Mare ești Tu", author: "Anon")
            context.insert(song)
            for (place, name) in ["Original", "Versiunea 1", "Versiunea 1", "Versiunea 1"].enumerated() {
                song.versions.append(SongVersion(name: name, order: place, language: "ro", key: "G"))
            }
            try context.save()
            return song
        }
        let here = try makeContext(), there = try makeContext()
        let schedule = ServiceSchedule(name: "Duminică", date: .now, notes: "")
        here.insert(schedule)
        let chosen = try #require(song(in: here).sortedVersions.last)
        SessionService.append(.song(try #require(chosen.song), version: chosen), to: schedule, context: here)
        if isOld {
            // As an item was stored before the place was kept.
            let item = try #require(schedule.sortedItems.first)
            var payload = SessionService.payload(for: item)
            payload.versionPlace = nil
            item.payloadJSON = payload.encodedJSON()
        }
        _ = try song(in: there)
        let arrived = try #require(SessionArchiveService.importSession(SessionArchiveService.export(schedule), context: there).schedule.sortedItems.first)
        guard case .song(_, let version) = SessionService.resolve(arrived, context: there) else { Issue.record("no song"); return }
        #expect(version?.order == 3 && version?.id != chosen.id)
    }

    /// G4 — plan §4.4. `SessionArchive.swift:135` inserts unconditionally, with
    /// no identity check of any kind, so a `.tpschedule` opened twice is simply
    /// there twice.
    @Test
    func importingTheSameSessionTwiceIsANoOp() throws {
        let ctx = try makeContext()
        let data = try SessionArchiveService.export(fullyPopulatedSession(in: ctx))

        let dest = try makeContext()
        _ = try SessionArchiveService.importSession(data, context: dest)
        _ = try SessionArchiveService.importSession(data, context: dest)

        let sessions = try dest.fetch(FetchDescriptor<ServiceSchedule>())
        #expect(sessions.count == 1,
                "the same session imported twice produced \(sessions.count) copies")
    }

    /// E5, seen from the session side. Replacing a song's arrangements with
    /// ones that have fresh ids left every session that pointed at one pointing
    /// at nothing. The `versionName` fallback (`SessionService.swift:184`) hides it,
    /// which is why it has gone unnoticed: rename an arrangement after sharing a
    /// running order and the reference is simply gone.
    @Test
    func aSessionsVersionReferenceSurvivesReimportingTheSong() throws {
        let ctx = try makeContext()
        let schedule = fullyPopulatedSession(in: ctx)
        let item = try #require(schedule.sortedItems.first { $0.itemType == "song" })
        let payload = SessionService.payload(for: item)
        let song = try #require(ctx.fetch(FetchDescriptor<Song>()).first)
        #expect(song.versions.contains { $0.id.uuidString == payload.versionID })

        // What an import with "Replace" does. The save matters:
        // before it, the deleted versions are still sitting in the relationship
        // array and the reference looks intact when it is already gone.
        let json = try ExportService.exportSongToTopPresenterJSON(song)
        let result = try #require(TopPresenterSongImporter.result(fromJSON: json))
        song.fill(with: SongRecord(result), in: ctx)
        try ctx.save()

        #expect(song.versions.count == 1, "the arrangement should have been rebuilt, not multiplied")
        #expect(song.versions.contains { $0.id.uuidString == payload.versionID }, """
            the session points at version \(payload.versionID), which no longer exists. \
            Only the versionName fallback still resolves it, and that fails the \
            moment an arrangement is renamed.
            """)
    }
}

// MARK: - Slides
//
// What a `.tpslides` file carries of each slide.

struct PresentationSlideSnapshot: Equatable {
    var title = "", content = "", subtitle = "", slideType = "", notes = ""
    var order = 0
    var designData: Data?
    var wearsDesign = true
    /// Of the presentation it belongs to: `SlideDeckArchive.Deck`.
    var deckName = "", deckSource = ""
    var deckID: UUID?

    init(_ s: PresentationSlide) {
        title = s.title; content = s.content; subtitle = s.subtitle; notes = s.notes
        slideType = s.slideType; order = s.order
        designData = s.designData; wearsDesign = s.wearsDesign
        deckName = s.deckName; deckSource = s.deckSource; deckID = s.deckID
    }

    static let coveredFields: Set<String> = ["title", "content", "subtitle", "slideType", "order", "notes", "designData", "wearsDesign", "deckID", "deckName", "deckSource"]
    static let exemptFields: [String: String] = [
        "id": "regenerated on import; a slide's identity is its content digest (plan §4.2)",
        "createdDate": "means 'when THIS library made it' — a slide arriving from elsewhere is new here",
    ]
}
