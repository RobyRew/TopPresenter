//
//  LibraryMaintenanceActor.swift
//  TopPresenter
//
//  Bulk deletes, off the main thread, one module at a time.
//
//  WHAT WAS WRONG
//
//  Deleting Bibles ran `modelContext.delete(module)` on the MAIN context, in a
//  loop, followed by a single `save()`. A Bible is ~31 000 verses; seventy of
//  them is over two million rows cascade-deleted inside one transaction, on the
//  thread that draws the window. That is the six-minute beach ball — and the
//  CoreData log said so plainly: a 301 MB store, a 73 000-page freelist, and a
//  vacuum afterwards that had to walk all of it.
//
//  WHAT THIS DOES INSTEAD
//
//  A @ModelActor, so the work happens on its own context and its own thread,
//  and one save PER MODULE rather than one at the end.
//
//  THAT WAS NOT ENOUGH, and the second CoreData log said why: a
//  `wal_checkpoint(TRUNCATE)` and an `incremental_vacuum` after every save. The
//  work had moved off the main thread but had not got smaller — and a checkpoint
//  takes an EXCLUSIVE store lock, so the main thread still stalled on its next
//  read. Off-thread is not the same as out of the way.
//
//  The real cost was never the save. It was building two million Swift objects
//  in order to throw them away: `modelContext.delete(module)` faults in every
//  book, chapter and verse so it can walk the cascade in memory.
//
//  `delete(model:where:)` is an NSBatchDeleteRequest — it runs as SQL and never
//  builds the objects at all. Measured on a real-sized Bible: **7.97 s → 0.17 s**,
//  and it still honours the four-level `.cascade` down to the verses (verified
//  in `BulkDeleteSpike`, because a cascade that quietly stopped short would
//  orphan 31 000 rows per module — a worse bug than being slow).
//
//  Reaching UP from the leaves instead — deleting verses by
//  `$0.chapter?.book?.module?.id` — is not an available fallback: that predicate
//  compiles and then aborts the process. Also in the spike, so nobody tries it.
//

import Foundation
import SwiftData

/// A PLAIN actor, not `@ModelActor`: a `@ModelActor` runs on the main thread
/// on this OS, so these "background" deletes, moves and exports all ran on the
/// thread that draws the window. Each job opens its own context here.
actor LibraryMaintenanceActor {
    let modelContainer: ModelContainer

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// For the test that keeps this off the main thread (`LibraryActorThreadTests`).
    func executesOnMainThread() -> Bool { pthread_main_np() != 0 }

    /// A context for ONE job, created on this actor's executor.
    private func makeContext() -> ModelContext {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        return context
    }

    struct DeleteOutcome: Sendable {
        var deleted = 0
        var failures: [String] = []
        var wasCancelled = false
    }

    /// Delete Bible modules by id, saving after each one.
    ///
    /// By ID, not by object: a `BibleModule` belongs to the context it was
    /// fetched in, and this actor has its own. Passing ids is what keeps the
    /// hand-off honest instead of relying on a model crossing isolation.
    func deleteBibleModules(
        ids: [UUID],
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void,
        isCancelled: @escaping @MainActor @Sendable () -> Bool
    ) async -> DeleteOutcome {
        let modelContext = makeContext()
        var outcome = DeleteOutcome()

        for (index, id) in ids.enumerated() {
            if await isCancelled() {
                outcome.wasCancelled = true
                break
            }
            // The name is read through a fetch that pulls ONE row. Reading it is
            // the only reason this module is ever faulted; the delete below never
            // touches the object.
            let descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
            guard let name = try? modelContext.fetch(descriptor).first?.name else { continue }
            await onProgress(name, index)

            do {
                try modelContext.delete(model: BibleModule.self, where: #Predicate { $0.id == id })
                try modelContext.save()
                outcome.deleted += 1
            } catch {
                outcome.failures.append("\(name) — \(error.localizedDescription)")
            }
        }
        // A batch delete deliberately does NOT update in-memory state, so this
        // actor's own context is still holding rows that no longer exist. The
        // main context is rolled back by the caller for the same reason.
        modelContext.rollback()
        return outcome
    }

    /// Delete every song collection (and its songs) the same way.
    func deleteSongCollections(
        ids: [UUID],
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void,
        isCancelled: @escaping @MainActor @Sendable () -> Bool
    ) async -> DeleteOutcome {
        let modelContext = makeContext()
        var outcome = DeleteOutcome()
        for (index, id) in ids.enumerated() {
            if await isCancelled() {
                outcome.wasCancelled = true
                break
            }
            let descriptor = FetchDescriptor<SongCollection>(predicate: #Predicate { $0.id == id })
            guard let name = try? modelContext.fetch(descriptor).first?.name else { continue }
            await onProgress(name, index)
            do {
                try modelContext.delete(model: SongCollection.self, where: #Predicate { $0.id == id })
                try modelContext.save()
                outcome.deleted += 1
            } catch {
                outcome.failures.append("\(name) — \(error.localizedDescription)")
            }
        }
        modelContext.rollback()
        return outcome
    }

    /// Move every song out of one collection and into another.
    ///
    /// Off-main and in one save, for the same reason the deletes are: a
    /// scraped collection is thousands of songs, and reassigning each of them
    /// on the main context is thousands of observed property writes with the
    /// UI waiting on every one.
    ///
    /// The source collection is left in place, empty. Deleting it is a separate
    /// decision, and a separate command — it cascades to its songs, so the two
    /// must never be one gesture.
    func moveSongs(fromCollection source: UUID, toCollection target: UUID) throws -> Int {
        let context = makeContext()
        guard let destination = try context.fetch(FetchDescriptor<SongCollection>(predicate: #Predicate { $0.id == target })).first else {
            return 0
        }
        let songs = try context.fetch(FetchDescriptor<Song>(predicate: #Predicate { $0.collection?.id == source }))
        for song in songs { song.collection = destination }
        try context.save()
        return songs.count
    }

    /// What a delete or an import leaves behind: songbooks no song is in any
    /// more, verse indexes of Bibles that are gone, and the store's own log of
    /// changes, of which nothing older than an hour is ever read here. That log
    /// had 2.5 million rows in a library of 54 000 songs.
    func tidyUp() {
        let context = makeContext()
        if SongEditing.open.isEmpty,
           let empty = try? context.fetch(FetchDescriptor<Songbook>(predicate: #Predicate { $0.songs.isEmpty })), !empty.isEmpty {
            for book in empty { context.delete(book) }
            try? context.save()
        }
        // The files belong to the library in its usual place, not to one a test opened.
        let folder = modelContainer.configurations.first?.url.deletingLastPathComponent().standardizedFileURL
        if folder == URL.applicationSupportDirectory.standardizedFileURL, let modules = try? context.fetch(FetchDescriptor<BibleModule>()) {
            VerseIndexCache.sweep(keeping: Set(modules.map(\.id)))
        }
        try? SwiftDataModelBridge.trimHistory(of: modelContainer, before: .now.addingTimeInterval(-3600))
    }

    /// Wipe the whole song library — collections, orphan songs, songbooks.
    ///
    /// The old version of this did it on the MAIN context: three fetch-all
    /// loops calling `delete(_:)` object by object, then one save. A library of
    /// any size makes that the same beach ball the Bibles had, which is exactly
    /// what "I can't imagine for songs how it would be" was pointing at.
    ///
    /// Three batch deletes in dependency order instead. Collections cascade
    /// their songs; whatever is left is genuinely orphaned and swept after;
    /// songbooks go last because `Song.songbook` nullifies rather than
    /// cascades, and nullifying into rows that are already gone is wasted work.
    func deleteAllSongs(
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void
    ) async -> DeleteOutcome {
        let modelContext = makeContext()
        var outcome = DeleteOutcome()
        let steps: [(String, () throws -> Void)] = [
            (String(localized: "Collections", comment: "Delete progress"),
             { try modelContext.delete(model: SongCollection.self) }),
            (String(localized: "Songs", comment: "Delete progress"),
             { try modelContext.delete(model: Song.self) }),
            (String(localized: "Songbooks", comment: "Delete progress"),
             { try modelContext.delete(model: Songbook.self) }),
        ]
        for (index, step) in steps.enumerated() {
            await onProgress(step.0, index)
            do {
                try step.1()
                try modelContext.save()
                outcome.deleted += 1
            } catch {
                outcome.failures.append("\(step.0) — \(error.localizedDescription)")
            }
        }
        return outcome
    }

    /// Export ONE module to a file the operator chose, in any export format.
    ///
    /// The export sheet used to run this in a plain `Task` on the main actor:
    /// 31 000 verses through a dictionary, JSON and a file write on the thread
    /// that draws the window, with its own progress bar frozen until the end.
    func exportBibleModule(
        id: UUID, format: SupportedExportFormat, to url: URL,
        onProgress: @escaping @MainActor @Sendable (Double, String) -> Void
    ) async throws {
        let modelContext = makeContext()
        let descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
        guard let module = try modelContext.fetch(descriptor).first else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        try await ExportService.exportBible(module: module, format: format, to: url) { fraction, text in
            Task { @MainActor in onProgress(fraction, text) }
        }
    }

    /// Export songs, one `.tpsong` per song, into `folder` — a subfolder per
    /// collection, plus one for songs in no collection when exporting everything.
    ///
    /// There was no way to export more than one song: the collection exporter
    /// had no caller, named files by title (so two songs with one title
    /// overwrote each other) and wrote `.json`, which the importer refuses.
    func exportSongs(
        collectionIDs: [UUID]?,
        toFolder folder: URL,
        onPlanned: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void,
        onItemProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
        isCancelled: @escaping @MainActor @Sendable () -> Bool
    ) async -> ExportOutcome {
        var outcome = ExportOutcome()
        let listing = makeContext()
        var groups: [(id: UUID?, name: String)] = []
        let all: [SongCollection]
        do { all = try listing.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.name)])) } catch {
            outcome.failures.append(error.localizedDescription)
            return outcome
        }
        for collection in all where collectionIDs?.contains(collection.id) ?? true {
            groups.append((collection.id, collection.name))
        }
        if collectionIDs == nil {
            groups.append((nil, String(localized: "Fără colecție", comment: "Folder for songs in no collection")))
        }

        await onPlanned(groups.count)
        var usedFolders = Set<String>()
        for (index, group) in groups.enumerated() {
            if await isCancelled() { outcome.wasCancelled = true; break }
            await onProgress(group.name, index)
            let ids: [PersistentIdentifier]
            do {
                let wanted: Predicate<Song>
                if let id = group.id { wanted = #Predicate { $0.collection?.id == id } } else { wanted = #Predicate { $0.collection == nil } }
                ids = try listing.fetchIdentifiers(FetchDescriptor(predicate: wanted, sortBy: [SortDescriptor(\.title)]))
            } catch {
                outcome.failures.append("\(group.name) — \(error.localizedDescription)")
                continue
            }
            guard !ids.isEmpty else { continue }
            let folderName = Self.unique(Self.safeFileName(group.name), used: &usedFolders)
            let subfolder = folder.appendingPathComponent(folderName, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
            } catch {
                outcome.failures.append("\(group.name) — \(error.localizedDescription)")
                continue
            }
            var usedNames = Set<String>()
            // A context per 200 songs: all the songs of a collection, with
            // their verses, were in memory until its last file was written.
            for start in stride(from: 0, to: ids.count, by: 200) {
                if await isCancelled() { outcome.wasCancelled = true; break }
                let fraction = Double(start) / Double(ids.count)
                Task { @MainActor in onItemProgress(fraction) }
                let chunk = Array(ids[start..<min(start + 200, ids.count)])
                let context = makeContext()
                let songs: [Song]
                do {
                    songs = try context.fetch(FetchDescriptor<Song>(
                        predicate: #Predicate { chunk.contains($0.persistentModelID) }, sortBy: [SortDescriptor(\.title)]))
                } catch {
                    outcome.failures.append("\(group.name) — \(error.localizedDescription)")
                    break
                }
                for song in songs { autoreleasepool {
                    let name = Self.unique(ExportNaming.filename(song.title, format: .song), used: &usedNames)
                    do {
                        try ExportService.exportSongToTopPresenterJSON(song)
                            .write(to: subfolder.appendingPathComponent(name), atomically: true, encoding: .utf8)
                        outcome.exported += 1
                    } catch {
                        outcome.failures.append("\(song.title) — \(error.localizedDescription)")
                    }
                } }
            }
            if outcome.wasCancelled { break }
        }
        return outcome
    }

    /// A collection name as a folder name: no path separators or colons.
    static func safeFileName(_ name: String) -> String {
        let cleaned = name.map { "/:\\".contains($0) ? "-" : $0 }
        let result = String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "Songs" : result
    }

    /// Verses in one module, counted on this actor — never in a view body,
    /// where it faulted every verse of the module on the main thread.
    func verseCount(moduleID: UUID) -> Int {
        let modelContext = makeContext()
        let descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == moduleID })
        guard let module = (try? modelContext.fetch(descriptor))?.first else { return 0 }
        return module.books.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + $1.verses.count } }
    }

    /// `name`, or `name (2)`, `name (3)`… — whichever this run has not used.
    static func unique(_ name: String, used: inout Set<String>) -> String {
        let url = URL(fileURLWithPath: name)
        let ext = url.pathExtension
        let stem = ext.isEmpty ? name : String(name.dropLast(ext.count + 1))
        var candidate = name
        var n = 2
        while used.contains(candidate.lowercased()) {
            candidate = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            n += 1
        }
        used.insert(candidate.lowercased())
        return candidate
    }

    struct ExportOutcome: Sendable {
        var exported = 0
        var failures: [String] = []
        var wasCancelled = false
    }

    /// Export Bible modules to a folder, off the main thread.
    ///
    /// Serializing a Bible is the same order of work as importing one — 31 000
    /// verses into JSON — so doing seventy of them on the context that draws
    /// the window beach-balls exactly like the delete did.
    func exportBibleModules(
        ids: [UUID],
        toFolder folder: URL,
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void,
        onItemProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
        isCancelled: @escaping @MainActor @Sendable () -> Bool
    ) async -> ExportOutcome {
        var outcome = ExportOutcome()
        var usedNames = Set<String>()
        for (index, id) in ids.enumerated() {
            // A context per MODULE: one for the whole batch kept every exported
            // Bible's 31 000 verses alive until the last one was written.
            let modelContext = makeContext()
            if await isCancelled() {
                outcome.wasCancelled = true
                break
            }
            let descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
            guard let module = try? modelContext.fetch(descriptor).first else {
                // Counted, not skipped: "3 exported" for four selected was a lie.
                outcome.failures.append(String(localized: "A module that is no longer in the library",
                                               comment: "Export failure"))
                continue
            }
            let name = module.name
            await onProgress(name, index)

            // Two modules with the same abbreviation and language — a revised
            // edition beside the old one — mapped to ONE file name, and the
            // second export silently replaced the first.
            let fileName = Self.unique(ExportNaming.filename(
                module.abbreviation.isEmpty ? module.name : module.abbreviation,
                qualifier: module.language.uppercased(), format: .bible), used: &usedNames)
            do {
                try await ExportService.exportBible(
                    module: module, format: .topPresenter,
                    to: folder.appendingPathComponent(fileName)
                ) { fraction, _ in
                    // HOP to the main actor. `MainActor.assumeIsolated` only
                    // held while this actor was (wrongly) running on the main
                    // thread; off it, the assumption traps.
                    Task { @MainActor in onItemProgress(fraction) }
                }
                outcome.exported += 1
            } catch {
                outcome.failures.append("\(name) — \(error.localizedDescription)")
            }
        }
        return outcome
    }
}
