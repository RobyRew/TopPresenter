//
//  OpenListTests.swift
//  TopPresenterTests
//
//  A page that shows the children of something is told when one is added or
//  taken away. The store had them right all the time; the page did not.
//

import Foundation
import Observation
import SwiftData
import Testing
@testable import TopPresenter

@MainActor
@Suite("Open lists — what a page is told of its items")
struct OpenListTests {
    /// Whether whoever reads this is told while `change` runs.
    private func isTold(of read: () -> Void, by change: () throws -> Void) rethrows -> Bool {
        var isTold = false
        withObservationTracking(read) { MainActor.assumeIsolated { isTold = true } }
        try change()
        return isTold
    }

    @Test func aServiceTellsOfWhatIsAddedAndDeleted() throws {
        let container = try memoryContainer(), context = container.mainContext, runner = SessionRunner()
        let service = SessionService.createSession(name: "Duminică", context: context)
        func titles() -> [String] { service.sortedItems.map(\.title) }
        func add(_ title: String) { _ = SessionService.append(.text(title: title, content: "", subtitle: "", slide: nil), to: service, context: context) }
        #expect(isTold(of: { _ = titles() }, by: { add("Unu") }))
        #expect(isTold(of: { _ = titles() }, by: { add("Doi") }))
        #expect(titles() == ["Unu", "Doi"])
        let first = try #require(service.sortedItems.first)
        #expect(isTold(of: { _ = titles() }, by: { runner.remove(first, from: service, context: context) }))
        #expect(titles() == ["Doi"])
        #expect(try context.fetch(FetchDescriptor<ScheduleItem>()).map(\.title) == ["Doi"])
        #expect(service.items.first?.schedule === service)
    }

    /// The file of a service that is open, with one item more and one less.
    @Test func aServiceThatIsImportedOverAnOpenOneTellsOfIt() throws {
        let container = try memoryContainer(), context = container.mainContext, runner = SessionRunner()
        let service = SessionService.createSession(name: "Duminică", context: context)
        func add(_ title: String) { _ = SessionService.append(.text(title: title, content: "", subtitle: "", slide: nil), to: service, context: context) }
        ["Doi", "Trei"].forEach(add)
        let file = try SessionArchiveService.export(service)
        runner.remove(try #require(service.sortedItems.last), from: service, context: context)
        add("Unu")
        #expect(service.sortedItems.map(\.title) == ["Doi", "Unu"])
        let told = try isTold(of: { _ = service.items.map(\.id) }) {
            let done = try SessionArchiveService.importSession(file, context: context)
            #expect(done.schedule === service)
        }
        #expect(told)
        #expect(service.sortedItems.map(\.title) == ["Doi", "Trei"])
    }

    @Test func aSongTellsOfItsPartsAndArrangements() throws {
        let container = try memoryContainer(), context = container.mainContext
        let song = SongFactory.create(in: nil, context: context)
        try context.save()
        let session = try #require(SongEditSession(SongEditRequest(song: song.id), main: context)), version = try #require(session.version)
        defer { session.end() }
        let parts = version.sections.count
        #expect(isTold(of: { _ = version.sections.map(\.sectionKey) }, by: { session.addSection(.chorus) }))
        let chorus = try #require(session.section)
        #expect(isTold(of: { _ = version.sections.map(\.sectionKey) }, by: { session.duplicate(chorus) }))
        #expect(version.sections.count == parts + 2)
        #expect(isTold(of: { _ = session.song.versions.map(\.name) }, by: { session.addVersion() }))
        #expect(session.song.versions.count == 2)
        #expect(session.version?.sortedSections.map(\.sectionKey) == version.sortedSections.map(\.sectionKey))
        let saved = try #require(session.save(in: context))
        #expect(saved.versions.count == 2)
        #expect(saved.versions.allSatisfy { $0.sections.count == parts + 2 })
    }
}
