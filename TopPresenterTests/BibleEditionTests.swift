//
//  BibleEditionTests.swift
//  TopPresenterTests
//
//  Importing a translation the library already has, on a store on disk: the way
//  a real import takes (`BibleBulkWriter`), which a store in memory does not.
//

import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@Suite("Bible editions — the same one again, a corrected one, a merge", .serialized)
@MainActor struct BibleEditionTests {

    private final class Library {
        let folder: URL
        let container: ModelContainer

        init() throws {
            folder = FileManager.default.temporaryDirectory.appending(path: "editions-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            container = try ModelContainer(for: BibleModule.self, BibleBook.self, BibleChapter.self, BibleVerse.self,
                                           configurations: ModelConfiguration(url: folder.appending(path: "library.store")))
        }

        deinit { try? FileManager.default.removeItem(at: folder) }

        /// chapter → verse → text, as John's gospel.
        func file(_ chapters: [Int: [Int: String]], code: String = "ED", name: String = "Edition", language: String = "ro") throws -> URL {
            let json: [String: Any] = [
                "format": "TopPresenter Bible", "translation": ["code": code, "name": name, "language": language],
                "books": [["number": 43, "name": "Ioan", "testament": "NT", "chapters": chapters.sorted { $0.key < $1.key }.map { chapter in
                    ["number": chapter.key, "verses": chapter.value.sorted { $0.key < $1.key }.map { ["number": $0.key, "text": $0.value] }]
                }]],
            ]
            let url = folder.appending(path: "\(UUID().uuidString).tpbible")
            try JSONSerialization.data(withJSONObject: json).write(to: url)
            return url
        }

        func add(_ url: URL, format: SupportedBibleFormat = .topPresenter,
                 _ resolution: ImportService.BibleConflictResolution = .ask) async throws -> ImportService.BibleImportAction {
            try await ImportService.importBibleDetached(fileURL: url, format: format, container: container, resolution: resolution).action
        }

        /// A context that has seen nothing: what the next launch reads.
        var modules: [BibleModule] { get throws { try ModelContext(container).fetch(FetchDescriptor<BibleModule>()) } }
        func count<T: PersistentModel>(_: T.Type) throws -> Int { try ModelContext(container).fetchCount(FetchDescriptor<T>()) }
        func words(_ module: BibleModule) -> [Int: [Int: String]] {
            Dictionary(uniqueKeysWithValues: (module.books.first?.chapters ?? []).map { chapter in
                (chapter.chapterNumber, Dictionary(uniqueKeysWithValues: chapter.verses.map { ($0.verseNumber, $0.text) }))
            })
        }
    }

    @Test func theSameFileAgainAddsNothing() async throws {
        let library = try Library()
        let url = try library.file([3: [16: "Fiindcă atât de mult"]])
        #expect(try await library.add(url) == .imported)
        guard case .skippedDuplicate = try await library.add(url) else { Issue.record("the same file was written twice"); return }
        #expect(try library.modules.count == 1)
    }

    @Test func aCorrectedEditionTakesTheIdOfTheOneItReplaces() async throws {
        let library = try Library()
        _ = try await library.add(library.file([3: [16: "Fiindca atat", 17: "Dumnezeu"], 4: [1: "Domnul"]]))
        let id = try #require(try library.modules.first?.id)
        let corrected = try library.file([3: [16: "Fiindcă atât", 17: "Dumnezeu"]])
        #expect(try await library.add(corrected, .replace) == .replaced)
        let module = try #require(try library.modules.first)
        #expect(try library.modules.count == 1)
        #expect(module.id == id, "a session looks for the Bible it was saved with by this id")
        #expect(library.words(module) == [3: [16: "Fiindcă atât", 17: "Dumnezeu"]])
        // Nothing of the old edition stays behind in the store.
        #expect(try library.count(BibleBook.self) == 1)
        #expect(try library.count(BibleChapter.self) == 1)
        #expect(try library.count(BibleVerse.self) == 2)
    }

    @Test func aMergeAddsWhatIsMissingAndChangesNothing() async throws {
        let library = try Library()
        _ = try await library.add(library.file([3: [16: "al meu"]]))
        let id = try #require(try library.modules.first?.id)
        #expect(try await library.add(library.file([3: [16: "al lor", 17: "nou"], 5: [1: "alt capitol"]]), .merge) == .merged)
        let module = try #require(try library.modules.first)
        #expect(module.id == id)
        #expect(library.words(module) == [3: [16: "al meu", 17: "nou"], 5: [1: "alt capitol"]])
        #expect(try library.count(BibleVerse.self) == 3)
    }

    @Test func aWindowIsToldWhileBothEditionsExist() async throws {
        let library = try Library()
        _ = try await library.add(library.file([3: [16: "vechi"]]))
        let open = try #require(try library.container.mainContext.fetch(FetchDescriptor<BibleModule>()).first)
        let id = open.id, old = open.persistentModelID
        var told: (old: PersistentIdentifier?, texts: [String])?
        let context = library.container.mainContext
        let observer = NotificationCenter.default.addObserver(forName: .bibleWillBeReplaced, object: nil, queue: nil) { note in
            let was = note.userInfo?["old"] as? PersistentIdentifier, now = note.userInfo?["id"] as? UUID
            MainActor.assumeIsolated {
                guard was == old, let now else { return }           // another suite's
                let found = try? context.fetch(FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == now })).first
                told = (was, found?.books.first?.chapters.first?.verses.map(\.text) ?? [])
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        _ = try await library.add(library.file([3: [16: "nou"]]), .replace)
        #expect(told?.old == old)
        #expect(told?.texts == ["nou"], "the id has to lead to the new edition when the windows are told")
        #expect(try library.modules.map(\.id) == [id])
    }

    @Test func twoTranslationsWithoutAnAbbreviationStayTwo() async throws {
        let library = try Library()
        for (folder, words) in [("asv", "For God so loved the world, that he gave his only begotten Son"),
                                ("web", "For God so loved the world, that he gave his one and only Son")] {
            let directory = library.folder.appending(path: folder)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try "\\id JHN\n\\c 3\n\\p\n\\v 16 \(words)\n".write(to: directory.appending(path: "44-JHN.usfm"), atomically: true, encoding: .utf8)
            #expect(try await library.add(directory, format: .usfm) == .imported)
        }
        #expect(try library.modules.count == 2)
    }

    @Test func aBibleThatDoesNotNameItsLanguageIsRecognisedAgain() async throws {
        let library = try Library()
        let url = try library.file([3: [16: "Ибо так возлюбил Бог мир, что отдал Сына Своего Единородного", 17: "Ибо не послал Бог Сына Своего в мир"]],
                                   code: "", name: "Синодальный", language: "")
        #expect(try await library.add(url) == .imported)
        guard case .skippedDuplicate = try await library.add(url) else { Issue.record("added once more"); return }
        #expect(try library.modules.map(\.language) == ["ru"])
    }
}
