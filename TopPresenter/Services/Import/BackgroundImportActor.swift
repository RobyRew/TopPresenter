//
//  BackgroundImportActor.swift
//  TopPresenter
//
//  Batch imports run HERE, off the main actor.
//
//  This was a `@ModelActor`, and a `@ModelActor` runs its jobs on the MAIN
//  thread on this OS wherever it is created (measured: 1.5 s of work inside
//  one let the main actor tick once). So every song insert of a 40 000-song
//  import ran on the thread that draws the window. It is a plain actor now,
//  and each import opens its own `ModelContext` on the actor's executor —
//  a fresh one per job, so nothing fetched by one import is still sitting in
//  memory, or stale, when the next one runs.
//

import Foundation
import SwiftData

actor BackgroundImportActor {
    let modelContainer: ModelContainer

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// For the test that keeps this off the main thread (`LibraryActorThreadTests`).
    func executesOnMainThread() -> Bool { pthread_main_np() != 0 }

    /// Import every Bible file in the batch on this actor's context.
    /// Status updates hop to the main actor; returns how many succeeded.
    @discardableResult
    /// `resolution` used to be hardcoded to `.keepBoth` here, so a batch import
    /// silently bypassed the conflict dialog that the single-file path shows —
    /// two editions of the same translation both landed, renamed, with nothing
    /// asked. It is the caller's decision now. (Identical content is skipped by
    /// `importBible` itself, whatever this says: re-dropping a file you already
    /// have is not a conflict.)
    func importBibles(
        files: [PendingImportFile],
        resolution: ImportService.BibleConflictResolution = .keepBoth,
        onUpdate: @escaping @MainActor @Sendable (UUID, ImportFileStatus) -> Void,
        onItemProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in },
        isCancelled: @escaping @MainActor @Sendable () -> Bool = { false }
    ) async -> [ImportCoordinator.Result] {
        var results: [ImportCoordinator.Result] = []
        for file in files {
            guard case .bible(let format) = file.category else { continue }
            if await isCancelled() { break }

            await onUpdate(file.id, .importing)
            do {
                // Detached, on a context of its own — see `importBibleDetached`.
                // Running it on THIS actor's context put every insert on the
                // main thread, because a `nonisolated async` callee inherits
                // its caller's executor and the chain above starts on
                // `@MainActor`.
                let outcome = try await ImportService.importBibleDetached(
                    fileURL: file.url,
                    format: format,
                    container: modelContainer,
                    resolution: resolution,
                    isCancelled: isCancelled
                ) { fraction, _ in
                    // A whole Bible is minutes of work on its own, so the bar
                    // has to move WITHIN a file, not only between files.
                    onItemProgress(fraction)
                }
                switch outcome.action {
                case .skippedDuplicate(let matchedOn):
                    results.append(.skippedDuplicate(name: outcome.moduleName, matchedOn: matchedOn))
                    await onUpdate(file.id, .success(String(localized: "\(outcome.moduleName) — already in the library",
                                                            comment: "Batch import status")))
                case .replaced:
                    results.append(.replaced(outcome.moduleName))
                    await onUpdate(file.id, .success(outcome.moduleName))
                case .merged:
                    results.append(.merged(outcome.moduleName))
                    await onUpdate(file.id, .success(outcome.moduleName))
                case .imported:
                    results.append(.imported(outcome.moduleName))
                    await BibleNavigator.shared.forgetTranslations()
                    await onUpdate(file.id, .success(outcome.moduleName))
                }
            } catch is CancellationError {
                // Stopped while this file was being read: nothing of it was
                // written, and it goes back to waiting like the files after it.
                await onUpdate(file.id, .pending)
                break
            } catch is ImportService.BibleImportCancelled {
                let reason = String(localized: "an edition already in the library", comment: "Duplicate match reason")
                results.append(.skippedDuplicate(name: file.fileName, matchedOn: reason))
                await onUpdate(file.id, .success(String(localized: "\(file.fileName) — already in the library",
                                                        comment: "Batch import status")))
            } catch {
                results.append(.failed(name: file.fileName, reason: error.localizedDescription))
                await onUpdate(file.id, .failed(error.localizedDescription))
            }
        }
        return results
    }

    /// Import songs on THIS actor's context.
    ///
    /// The song call graph was made `nonisolated` so it *could* run here, and
    /// then nothing actually moved it: `ImportCoordinator` is `@MainActor` and
    /// was still handing `importSongItems` the main context. Every song was
    /// parsed off the main thread and then inserted on it, which is the half of
    /// the work that touches the store — so the window still stuttered, exactly
    /// as the coordinator's own comment admitted.
    func importSongs(
        urls: [URL],
        folderTagged: Set<URL> = [],
        collectionName: String,
        keepsCollections: Bool = false,
        resolution: SongDuplicateResolution,
        isLibrary: Bool = true,
        onProgress: @escaping @MainActor @Sendable (Double, String) -> Void = { _, _ in },
        isCancelled: @escaping @Sendable () -> Bool = { false }
    ) async -> SongImportReport {
        let modelContext = ModelContext(modelContainer)
        modelContext.autosaveEnabled = false
        let batch = await ImportService.importSongItems(
            urls: urls,
            folderTagged: folderTagged,
            collectionName: collectionName,
            keepsCollections: keepsCollections,
            modelContext: modelContext,
            duplicateResolution: resolution,
            isLibrary: isLibrary,
            isCancelled: isCancelled,
            progressHandler: { fraction, note in
                Task { @MainActor in onProgress(fraction, note) }
            }
        )
        return batch.report
    }
}
