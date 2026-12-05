//
//  EditorAndImportTests.swift
//  TopPresenterTests
//
//  Lyric edits that keep a line's translations and chords, module language
//  codes, and the duplicate choices the import sheet offers.
//

import Testing
import Foundation
import SwiftData
@testable import TopPresenter

@Suite("Song editor — a line keeps its translations and chords")
struct SongLineEditingTests {
    private let old = [
        SongLine(text: "Mare esti Tu", chords: [SongChord(sym: "G", pos: 0)], translations: ["en": "How great Thou art"]),
        SongLine(text: "Cântă inima mea", chords: [SongChord(sym: "D", pos: 6)], translations: ["en": "Then sings my soul"]),
    ]

    @Test func aTypoFixKeepsTheTranslation() {
        let typed = [SongLine(text: "Mare ești Tu"), SongLine(text: "Cântă inima mea")]
        let merged = SongLineEditing.merging(typed, into: old, keepChords: false)
        #expect(merged[0].translations["en"] == "How great Thou art",
                "typing in the lyrics erased the section's second-language lines")
        #expect(merged[1].translations["en"] == "Then sings my soul")
        #expect(merged[0].chords.isEmpty, "with chords shown, the typed text decides the chords")
    }

    @Test func withChordsHiddenTheyAreCarriedOver() {
        let typed = [SongLine(text: "Mare ești Tu"), SongLine(text: "Cântă inima mea")]
        let merged = SongLineEditing.merging(typed, into: old, keepChords: true)
        #expect(merged[0].chords.first?.sym == "G")
        #expect(merged[1].chords.first?.pos == 6)
    }

    @Test func anAddedLineHasNoneAndTheOthersKeepTheirOwn() {
        let typed = [SongLine(text: "Mare esti Tu"), SongLine(text: "O, Doamne"), SongLine(text: "Cântă inima mea")]
        let merged = SongLineEditing.merging(typed, into: old, keepChords: true)
        #expect(merged[1].translations.isEmpty)
        #expect(merged[2].translations["en"] == "Then sings my soul")
    }
}

@Suite("Bible import — language codes")
struct BibleLanguageCodeTests {
    @Test func declaredCodesAreNormalised() {
        #expect(BibleLanguageDetection.normalize("eng") == "en")
        #expect(BibleLanguageDetection.normalize("ro-RO") == "ro")
        #expect(BibleLanguageDetection.normalize("deu") == "de")
        #expect(BibleLanguageDetection.normalize("ell") == "gr")
    }

    @Test func aCyrillicLanguageKeepsItsOwnCode() {
        let sample = String(repeating: "В начало Бог създаде небето и земята. ", count: 3)
        #expect(BibleLanguageDetection.refine(declared: "bg", sample: sample) == "bg",
                "a Bulgarian Bible was relabelled Russian")
        #expect(BibleLanguageDetection.refine(declared: "en", sample: sample) == "ru")
    }

    @Test func anUndeclaredLanguageComesFromTheBookNames() {
        let romanian = (1...6).compactMap { BibleBookLocalization.name(number: $0, language: "ro") }
        #expect(romanian.count == 6)
        #expect(BibleBookLocalization.language(ofBookNames: romanian) == "ro")
        #expect(BibleBookLocalization.language(ofBookNames: ["Alpha", "Beta"]) == nil)
    }
}

@Suite("Import sheet — duplicate choices that are honoured")
struct DuplicateChoiceTests {
    @Test func askIsNotOfferedWhereNothingAsks() {
        for kind in [ImportKind.bible, .song, .session, .theme] {
            #expect(!DuplicatePolicy.allowed(for: kind).contains(.ask), "\(kind) still offers Ask")
        }
        #expect(DuplicatePolicy.batchDefault(for: .theme) == .replace)
    }
}

@MainActor
@Suite("Library task progress — weighted items")
struct TaskProgressWeightTests {
    @Test func aGroupOfFilesAdvancesByItsCount() {
        let progress = LibraryTaskProgress()
        progress.begin(.importing, total: 100)
        progress.startItem("songs", weight: 80)
        progress.setItemFraction(0.5)
        #expect(abs(progress.fraction - 0.4) < 0.001, "eighty songs counted as one item of a hundred")
        progress.finishItem()
        #expect(abs(progress.fraction - 0.8) < 0.001)
    }

    @Test func startingTheNextItemFinishesTheOpenOne() {
        let progress = LibraryTaskProgress()
        progress.begin(.importing, total: 4)
        progress.startItem("a")
        progress.startItem("b")
        progress.startItem("c")
        #expect(abs(progress.fraction - 0.5) < 0.001, "jobs that only report item starts never advanced")
    }
}

@MainActor
@Suite("Session media — a file that is gone")
struct SessionMissingMediaTests {
    @Test func anItemWhoseFileIsGoneIsMissing() throws {
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = container.mainContext
        let schedule = SessionService.createSession(name: "S", context: ctx)
        let media = MediaItem(name: "gone.jpg", filePath: "/nowhere/gone.jpg", mediaType: "image")
        ctx.insert(media)
        let item = SessionService.append(.media(media), to: schedule, context: ctx)
        #expect(SessionService.resolve(item, context: ctx).isMissing,
                "the runner stepped onto an item it could not show")
    }
}
