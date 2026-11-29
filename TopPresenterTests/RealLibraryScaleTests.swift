//
//  RealLibraryScaleTests.swift
//  TopPresenterTests
//
//  Opt-in measurements on a library the size of the one that broke: ~40 000
//  songs and every Bible. Skipped unless `TP_REAL_STORE` names a COPY of a
//  store (or an empty file location to build one in).
//
//  Build the store once, then measure:
//
//    TEST_RUNNER_TP_REAL_STORE=<dir>/default.store
//    TEST_RUNNER_TP_SCALE_TARGET=40000 TEST_RUNNER_TP_SCALE_SOURCE=<folder of .tpsong>
//    TEST_RUNNER_TP_SCALE_BIBLES=<folder of .tpbible>
//    TEST_RUNNER_TP_PERF_OUT=<file.md>
//    xcodebuild test … -parallel-testing-enabled NO
//                      -only-testing:TopPresenterTests/RealLibraryBibleScaleUp
//                      -only-testing:TopPresenterTests/RealLibraryScaleUp
//                      -only-testing:TopPresenterTests/RealLibraryLagTests
//
//  The sandboxed test host can only read inside its container, so the store
//  and the corpus live under ~/Library/Containers/com.robyrew.TopPresenter/Data.
//
//  `-parallel-testing-enabled NO` matters: with parallel clones each scale-up
//  ran in two processes at once, and the store ended up with both copies.
//  Build the store in one run and measure in a SECOND run — Swift Testing runs
//  suites concurrently, and a measurement against a half-built store is noise.
//

import Testing
import Foundation
import SwiftData
import Darwin
@testable import TopPresenter

private func residentMB() -> Double {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : -1
}

private func ms(_ d: Duration) -> String {
    let v = Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    return v >= 1000 ? String(format: "%.2f s", v / 1000) : String(format: "%.0f ms", v)
}

/// Counts main-actor ticks while work runs elsewhere: a responsive main actor
/// ticks ~every 10 ms; a blocked one does not tick at all.
@MainActor
private final class MainTicker {
    private(set) var ticks = 0
    private var task: Task<Void, Never>?
    func start() {
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.ticks += 1
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }
    func stop() { task?.cancel() }
}

@Suite("Real library Bible scale-up", .serialized)
@MainActor
struct RealLibraryBibleScaleUp {
    nonisolated static var source: URL? {
        ProcessInfo.processInfo.environment["TP_SCALE_BIBLES"].map { URL(fileURLWithPath: $0) }
    }

    @Test(.enabled(if: RealLibraryPerformanceTests.storeURL != nil && RealLibraryBibleScaleUp.source != nil))
    func importEveryBible() async throws {
        let storeURL = try #require(RealLibraryPerformanceTests.storeURL)
        let source = try #require(Self.source)
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                           configurations: [ModelConfiguration(url: storeURL)])
        let have = try ModelContext(container).fetchCount(FetchDescriptor<BibleModule>())
        let files = (try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil))
            .filter { $0.pathExtension == "tpbible" }
            .sorted { $0.path < $1.path }
        print("bible scale-up: \(have) modules present, \(files.count) files")
        guard have < files.count else { return }
        let clock = ContinuousClock()
        let elapsed = try await clock.measure {
            for file in files {
                _ = try? await ImportService.importBibleDetached(
                    fileURL: file, format: .topPresenter, container: container, resolution: .keepBoth)
            }
        }
        let now = try ModelContext(container).fetchCount(FetchDescriptor<BibleModule>())
        print("bible scale-up: \(now) modules after \(ms(elapsed))")
        #expect(now >= have)
    }
}

/// Wait until `id` is the published verse module — or two minutes, so a module
/// that cannot be indexed ends the measurement instead of hanging it.
@MainActor
private func waitForVerses(_ index: SearchIndex, _ id: UUID) async {
    let deadline = ContinuousClock.now + .seconds(120)
    while (index.isIndexingVerses || index.activeVerseModuleID != id), ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(5))
    }
}

@Suite("Real library lag", .serialized)
@MainActor
struct RealLibraryLagTests {

    private func open() throws -> ModelContainer {
        let url = try #require(RealLibraryPerformanceTests.storeURL)
        return try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                                  configurations: [ModelConfiguration(url: url)])
    }

    @Test(.enabled(if: RealLibraryPerformanceTests.storeURL != nil))
    func measure() async throws {
        let container = try open()
        let ctx = container.mainContext
        var lines: [String] = []
        func note(_ s: String) { print("lag: " + s); lines.append("- " + s) }

        let songCount = try ctx.fetchCount(FetchDescriptor<Song>())
        let moduleCount = try ctx.fetchCount(FetchDescriptor<BibleModule>())
        note("library: \(songCount) songs, \(moduleCount) Bible modules, RSS \(Int(residentMB())) MB")

        // 1. Full song index build — and whether the main actor stays free.
        let ticker = MainTicker()
        ticker.start()
        let clock = ContinuousClock()
        let builder = SearchIndexBuilder(modelContainer: container)
        var state: SongIndexState?
        let fullBuild = await clock.measure { state = await builder.buildSongState() }
        let ticks = ticker.ticks
        ticker.stop()
        let expected = Int(Double(fullBuild.components.seconds) * 100 + Double(fullBuild.components.attoseconds) / 1e16)
        note("full song index build (entries + tokens + 5 orderings): \(ms(fullBuild)); main actor ticked \(ticks) of ~\(expected) possible")

        // 2. The façade, end to end.
        let index = SearchIndex()
        index.configure(container: container)
        let firstPublish = await clock.measure { await index.rebuildNow() }
        note("SearchIndex first publish: \(ms(firstPublish)), \(index.songs.count) entries")

        // 3. One edit, applied incrementally.
        var d = FetchDescriptor<Song>(sortBy: [SortDescriptor(\.title)])
        d.fetchLimit = 1
        d.fetchOffset = min(1000, max(songCount - 1, 0))
        if let song = try ctx.fetch(d).first {
            let original = song.title
            song.title = original + " (editat)"
            song.rebuildFlattenedCache(in: ctx)
            try ctx.save()
            let edit = await clock.measure {
                index.scheduleRebuild(after: .zero, changed: [ImportKind.song.rawValue], songIDs: [song.id])
                await index.flushPendingChanges()
            }
            note("one song edit → index updated: \(ms(edit)); visible: \(index.songs.contains { $0.title == original + " (editat)" })")
            let sortAfterEdit = clock.measure { _ = index.sortedOrder(for: .title) }
            note("A-Z order read on the main actor after the edit: \(ms(sortAfterEdit))")
            song.title = original
            song.rebuildFlattenedCache(in: ctx)
            try ctx.save()
        }

        // 4. The Songs list sweep (runs off the main actor in the app).
        let input = SongSweepInput(
            songs: index.songs, tokens: index.songTokens, order: index.sortedOrder(for: .title),
            presentCounts: [:], priority: SongPriorityRules(isEnabled: false), ranks: [],
            query: "", sortKey: .title, language: "", collection: nil, onlyWithMedia: false,
            onlyVerified: false, pinned: [], noSongbookLabel: "—")
        let sweep = clock.measure { _ = SongSweep.run(input, isCancelled: { false }) }
        note("Songs list sweep, no query (\(index.songs.count) rows, off-main in the app): \(ms(sweep))")
        let ranks = index.rankTable(for: SongPriorityRules(isEnabled: false))
        let queryInput = SongSweepInput(
            songs: index.songs, tokens: index.songTokens, order: [],
            presentCounts: [:], priority: SongPriorityRules(isEnabled: false), ranks: ranks,
            query: "isus", sortKey: .title, language: "", collection: nil, onlyWithMedia: false,
            onlyVerified: false, pinned: [], noSongbookLabel: "—")
        var hits = 0
        let querySweep = clock.measure { hits = SongSweep.run(queryInput, isCancelled: { false })?.count ?? 0 }
        note("Songs list sweep, query \"isus\" (\(hits) hits, off-main in the app): \(ms(querySweep))")

        // 5. Switching Bibles: first visit (walk + save), then back (memory / disk).
        let modules = try ctx.fetch(FetchDescriptor<BibleModule>(sortBy: [SortDescriptor(\.name)]))
        let sample = Array(modules.prefix(8))
        let rssBefore = residentMB()
        let songsGenBefore = index.songsGeneration
        for module in sample {
            let id = module.id
            let t = await clock.measure {
                index.indexVerses(moduleID: id)
                await waitForVerses(index, id)
            }
            note("switch to \(module.abbreviation.isEmpty ? module.name : module.abbreviation): \(ms(t)), \(index.verses.count) verses, RSS \(Int(residentMB())) MB")
        }
        for module in sample.reversed() {
            let id = module.id
            let t = await clock.measure {
                index.indexVerses(moduleID: id)
                await waitForVerses(index, id)
            }
            note("switch back to \(module.abbreviation.isEmpty ? module.name : module.abbreviation): \(ms(t))")
        }
        // Rapid switching: cancelled walks must not stack.
        let rapid = await clock.measure {
            for module in modules.dropFirst(8).prefix(10) { index.indexVerses(moduleID: module.id) }
            if let last = modules.dropFirst(8).prefix(10).last {
                await waitForVerses(index, last.id)
            }
        }
        note("10 rapid switches (only the last one finishes): \(ms(rapid)), RSS \(Int(residentMB())) MB (was \(Int(rssBefore)) MB before switching)")
        note("song generation moved during Bible switching: \(index.songsGeneration != songsGenBefore)")
        _ = state

        if let out = RealLibraryPerformanceTests.outputURL {
            try ("## Real library — lag\n\n" + lines.joined(separator: "\n") + "\n")
                .write(to: out, atomically: true, encoding: .utf8)
        }
    }
}
