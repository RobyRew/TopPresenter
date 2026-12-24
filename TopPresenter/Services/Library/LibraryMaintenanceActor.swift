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
        /// Those that went before a collection was stopped or refused: "0
        /// deleted" was said with 25 000 songs gone.
        var songsOfUnfinished = 0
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

    /// The songs of a collection, or all of them. False when Stop came first.
    /// `deleted` is right also when it throws.
    private func deleteSongs(
        of collection: UUID?,
        deleted: inout Int,
        onFraction: @escaping @MainActor @Sendable (Double) -> Void,
        isCancelled: @escaping @MainActor @Sendable () -> Bool
    ) async throws -> Bool {
        var done = 0
        defer { deleted = done }
        let isDone = try await StoredSongLibrary.delete(songsOf: collection, in: modelContainer) { count, all in
            done = count
            await onFraction(Double(count) / Double(max(all, 1)))
            return await !isCancelled()
        }
        if let isDone { return isDone }
        // A library in memory.
        let context = makeContext()
        for song in try context.fetch(FetchDescriptor<Song>()) where collection == nil || song.collection?.id == collection { context.delete(song) }
        try context.save()
        return true
    }

    /// Song collections with their songs: those first, then the empty
    /// collection. Stopped in between, it stays with the songs it still has.
    func deleteSongCollections(
        ids: [UUID],
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void,
        onFraction: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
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
            var songs = 0
            do {
                guard try await deleteSongs(of: id, deleted: &songs, onFraction: onFraction, isCancelled: isCancelled) else {
                    outcome.wasCancelled = true
                    outcome.songsOfUnfinished += songs
                    break
                }
                try modelContext.delete(model: SongCollection.self, where: #Predicate { $0.id == id })
                try modelContext.save()
                outcome.deleted += 1
            } catch {
                outcome.failures.append("\(name) — \(error.localizedDescription)")
                outcome.songsOfUnfinished += songs
            }
        }
        modelContext.rollback()
        return outcome
    }

    /// Move every song out of one collection and into another.
    ///
    /// Off the main thread and in batches: a scraped collection has tens of
    /// thousands of songs, and each one given to a SwiftData relationship reads
    /// all that are in it.
    ///
    /// The source collection is left in place, empty. Deleting it is a separate
    /// decision, and a separate command — it cascades to its songs, so the two
    /// must never be one gesture.
    func moveSongs(fromCollection source: UUID, toCollection target: UUID) throws -> Int {
        if let moved = try StoredSongLibrary.move(from: source, to: target, in: modelContainer) { return moved }
        // A library in memory.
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

    /// Wipe the whole song library: the songs, then the collections and the
    /// songbooks, which are empty by then. It stops at the first of the three
    /// that is refused: with the collections still there, taking the songbooks
    /// left every song without the book it is in.
    func deleteAllSongs(
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void,
        onFraction: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async -> DeleteOutcome {
        let modelContext = makeContext()
        var outcome = DeleteOutcome(), step = String(localized: "Songs", comment: "Delete progress")
        do {
            await onProgress(step, 0)
            var songs = 0
            _ = try await deleteSongs(of: nil, deleted: &songs, onFraction: onFraction, isCancelled: { false })
            outcome.deleted += 1
            step = String(localized: "Collections", comment: "Delete progress")
            await onProgress(step, 1)
            try modelContext.delete(model: SongCollection.self)
            try modelContext.save()
            outcome.deleted += 1
            step = String(localized: "Songbooks", comment: "Delete progress")
            await onProgress(step, 2)
            try modelContext.delete(model: Songbook.self)
            try modelContext.save()
            outcome.deleted += 1
        } catch {
            outcome.failures.append("\(step) — \(error.localizedDescription)")
        }
        return outcome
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
        taken: Set<String> = [],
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
            groups.append((nil, Self.noCollection))
        }

        await onPlanned(groups.count)
        var usedFolders = taken
        for (index, group) in groups.enumerated() {
            if await isCancelled() { outcome.wasCancelled = true; break }
            await onProgress(group.name, index)
            let ids: [PersistentIdentifier]
            do {
                let wanted: Predicate<Song>
                if let id = group.id { wanted = #Predicate { $0.collection?.id == id } } else { wanted = #Predicate { $0.collection == nil } }
                var songs = FetchDescriptor(predicate: wanted, sortBy: [SortDescriptor(\.title)])
                // Sorted ids are refused with it, whether anything is pending
                // or not, and no collection could be exported.
                songs.includePendingChanges = false
                ids = try listing.fetchIdentifiers(songs)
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

    static var noCollection: String { String(localized: "Fără colecție", comment: "Folder for songs in no collection") }

    /// A collection name as a folder name: no path separators or colons, and
    /// no dot in front, which hides the folder.
    static func safeFileName(_ name: String) -> String {
        let cleaned = name.map { "/:\\".contains($0) ? "-" : $0 }.drop { $0 == "." || $0.isWhitespace }
        let result = String(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "Songs" : result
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

    /// Export Bible modules to a folder, off the main thread. `named`: the
    /// file name chosen for the only one.
    ///
    /// Serializing a Bible is the same order of work as importing one — 31 000
    /// verses into JSON — so doing seventy of them on the context that draws
    /// the window beach-balls exactly like the delete did.
    func exportBibleModules(
        ids: [UUID],
        toFolder folder: URL,
        named: String? = nil,
        taken: Set<String> = [],
        onProgress: @escaping @MainActor @Sendable (String, Int) -> Void,
        onItemProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
        isCancelled: @escaping @Sendable () -> Bool
    ) async -> ExportOutcome {
        var outcome = ExportOutcome()
        var usedNames = taken
        for (index, id) in ids.enumerated() {
            // A context per MODULE: one for the whole batch kept every exported
            // Bible's 31 000 verses alive until the last one was written.
            let modelContext = makeContext()
            if isCancelled() {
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
            let fileName = named ?? Self.unique(ExportNaming.filename(for: module), used: &usedNames)
            do {
                try await ExportService.exportBible(
                    module: module,
                    to: folder.appendingPathComponent(fileName),
                    isCancelled: isCancelled
                ) { fraction, _ in
                    // HOP to the main actor. `MainActor.assumeIsolated` only
                    // held while this actor was (wrongly) running on the main
                    // thread; off it, the assumption traps.
                    Task { @MainActor in onItemProgress(fraction) }
                }
                outcome.exported += 1
            } catch is CancellationError {
                outcome.wasCancelled = true
                break
            } catch {
                outcome.failures.append("\(name) — \(error.localizedDescription)")
            }
        }
        return outcome
    }
}
