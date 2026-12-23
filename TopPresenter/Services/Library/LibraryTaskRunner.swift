//
//  LibraryTaskRunner.swift
//  TopPresenter
//
//  The one owner of long library jobs: imports and bulk deletes.
//
//  It exists so those jobs OUTLIVE the sheet that started them. Importing
//  seventy Bibles used to hold a modal sheet open for the whole run, on the
//  main thread, with a beach ball where the app should be. Now the sheet starts
//  the job and can be closed; the job keeps going on a background actor and
//  reports into `progress`, which the main window shows in a strip at the
//  bottom with a cancel button.
//
//  One job at a time, deliberately. Two bulk writers on the same store
//  contend on the coordinator and each make the other slower — and "why is it
//  taking so long" is exactly the problem being fixed.
//

import Foundation
import SwiftData

@MainActor
@Observable
final class LibraryTaskRunner {

    let progress = LibraryTaskProgress()

    /// The last finished import, so the sheet can still show its summary after
    /// the job outlived the sheet that started it.
    private(set) var lastSummary: ImportCoordinator.Summary?
    /// What the last job did, failures included; also said at the foot of the
    /// window.
    private(set) var lastNote = ""

    private func say(_ note: String, failed: Bool = false) {
        lastNote = note
        // The first line says what happened, the rest names what failed.
        let lines = note.split(separator: "\n", maxSplits: 1).map(String.init)
        let title = lines.first ?? "", detail = lines.count > 1 ? lines[1] : ""
        if failed { AppNotices.shared.failed(title, detail) } else { AppNotices.shared.done(title, detail) }
    }

    /// Set when a job was asked for while another was running; the strip
    /// raises the alert. These requests used to be dropped silently.
    var busyNotice = false
    /// Identifies the import the sheet started, so it adopts only its own summary.
    private(set) var importSerial = 0
    /// The import `lastSummary` belongs to.
    private(set) var lastSummarySerial = 0

    /// True when a job is running, after flagging it for the operator.
    private func refuseWhileBusy() -> Bool {
        guard isBusy else { return false }
        busyNotice = true
        return true
    }

    private let container: ModelContainer
    private var background: BackgroundImportActor?
    private var maintenance: LibraryMaintenanceActor?
    private var current: Task<Void, Never>?

    var isBusy: Bool { progress.isRunning }

    init(container: ModelContainer) {
        self.container = container
    }

    private func makeBackground() -> BackgroundImportActor {
        if let background { return background }
        let actor = BackgroundImportActor(modelContainer: container)
        background = actor
        return actor
    }

    private func makeMaintenance() -> LibraryMaintenanceActor {
        if let maintenance { return maintenance }
        let actor = LibraryMaintenanceActor(modelContainer: container)
        maintenance = actor
        return actor
    }

    // MARK: - Import

    /// Start an import. Returns immediately; watch `progress`.
    /// `roots` are the URLs the operator actually chose — the folder from the
    /// open panel, not the files found inside it.
    ///
    /// They have to be held for the whole import, and this is the only place
    /// that can do it: the import OUTLIVES the sheet by design, so a scope
    /// opened by the sheet would be released the moment it closes. A URL
    /// restored from a bookmark grants nothing until its scope is open, so
    /// without this the walk finds every file in the folder and then every
    /// single one fails to open with "you don't have permission to view it".
    @discardableResult
    func startImport(
        files: [PendingImportFile],
        collectionName: String,
        policies: [ImportKind: DuplicatePolicy],
        presentationManager: PresentationManager?,
        roots: [URL] = [],
        onUpdate: @escaping @MainActor @Sendable (UUID, ImportFileStatus) -> Void = { _, _ in }
    ) -> Int? {
        // nil = not started. The sheet used to switch to "running" anyway and
        // then show the OTHER job's progress and summary as its own.
        guard !isBusy else { return nil }
        lastSummary = nil
        importSerial &+= 1
        let serial = importSerial
        progress.begin(.importing, total: files.count)

        let opened = roots.filter { $0.startAccessingSecurityScopedResource() }

        current = Task { [weak self] in
            // Balanced on every exit, including cancellation — an unbalanced
            // stop is what silently revokes access for the NEXT import.
            defer { for root in opened { root.stopAccessingSecurityScopedResource() } }
            guard let self else { return }
            let coordinator = ImportCoordinator(
                modelContext: container.mainContext,
                presentationManager: presentationManager,
                background: makeBackground(),
                progress: progress
            )
            coordinator.policies = policies
            let summary = await coordinator.run(files, songCollectionName: collectionName, onUpdate: onUpdate)
            lastSummary = summary
            lastSummarySerial = serial
            say(summary.headline, failed: summary.failed > 0)
            progress.end()
            // Name what actually changed, so the search index rebuilds only that.
            // Importing Bibles used to re-walk the whole song library afterwards.
            let kinds = Set(files.compactMap { $0.category.kind?.rawValue })
            NotificationCenter.default.post(
                name: .libraryDidChange, object: nil,
                userInfo: [Notification.Name.changedKindsKey: Array(kinds)])
            await makeMaintenance().tidyUp()
        }
        return serial
    }

    /// Once per launch, when the window has long been up.
    func tidyUpLater() async {
        try? await Task.sleep(for: .seconds(30))
        guard !isBusy, !Task.isCancelled else { return }
        await makeMaintenance().tidyUp()
    }

    // MARK: - Delete

    /// Delete Bible modules off the main thread.
    ///
    /// The ids are read on the main context BEFORE the job starts, because that
    /// is the only thread allowed to touch those objects; everything after is
    /// the actor's.
    ///
    func deleteBibleModules(_ modules: [BibleModule], searchIndex: SearchIndex?) {
        guard !modules.isEmpty, !refuseWhileBusy() else { return }
        let ids = modules.map(\.id)
        for id in ids { searchIndex?.moduleDeleted(id) }
        Notification.Name.postWillDelete(.bibles(ids))

        progress.begin(.deleting, total: ids.count)
        current = Task { [weak self] in
            guard let self else { return }
            let outcome = await makeMaintenance().deleteBibleModules(
                ids: ids,
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
            )
            say(Self.note(outcome), failed: !outcome.failures.isEmpty)
            progress.end()
            Notification.Name.postLibraryChange(.bible)
            await makeMaintenance().tidyUp()
        }
    }

    /// The reasons too: "2 failed" told nobody what to do.
    private static func note(_ outcome: LibraryMaintenanceActor.DeleteOutcome) -> String {
        var note = outcome.failures.isEmpty
            ? String(localized: "\(outcome.deleted) deleted.", comment: "Delete result")
            : String(localized: "\(outcome.deleted) deleted, \(outcome.failures.count) failed.", comment: "Delete result")
                + "\n" + outcome.failures.prefix(20).joined(separator: "\n")
        if outcome.wasCancelled { note = String(localized: "Cancelled — \(note)", comment: "Import summary when stopped part-way") }
        return note
    }

    /// Move every song from one collection into another, off the main thread.
    func moveSongs(from source: SongCollection, to target: SongCollection) {
        guard !refuseWhileBusy() else { return }
        let sourceID = source.id, targetID = target.id, name = target.name
        progress.begin(.importing, total: 1)
        current = Task { [weak self] in
            guard let self else { return }
            progress.startItem(name)
            do {
                let moved = try await makeMaintenance().moveSongs(fromCollection: sourceID, toCollection: targetID)
                say(String(localized: "\(moved) moved to \(name).", comment: "Move result"))
            } catch {
                // It read "0 moved".
                say(String(localized: "The songs could not be moved: \(error.localizedDescription)", comment: "Move result"), failed: true)
            }
            progress.finishItem()
            progress.end()
            Notification.Name.postLibraryChange(.song)
        }
    }

    func deleteSongCollections(_ collections: [SongCollection]) {
        guard !collections.isEmpty, !refuseWhileBusy(), !SongEditing.refusesDeletion() else { return }
        let ids = collections.map(\.id)
        Notification.Name.postWillDelete(.collections(ids))

        progress.begin(.deleting, total: ids.count)
        current = Task { [weak self] in
            guard let self else { return }
            let outcome = await makeMaintenance().deleteSongCollections(
                ids: ids,
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
            )
            say(Self.note(outcome), failed: !outcome.failures.isEmpty)
            progress.end()
            await makeMaintenance().tidyUp()
            Notification.Name.postLibraryChange(.song)
        }
    }

    /// Wipe the song library. Same treatment as the Bibles: SQL, off the main
    /// thread, reported in the strip.
    func deleteAllSongs(onFinish: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard !refuseWhileBusy(), !SongEditing.refusesDeletion() else { return onFinish(false) }
        Notification.Name.postWillDelete(.allSongs)
        progress.begin(.deleting, total: 3)
        current = Task { [weak self] in
            guard let self else { return }
            let outcome = await makeMaintenance().deleteAllSongs(
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) }
            )
            say(outcome.failures.isEmpty
                ? String(localized: "All songs deleted.", comment: "Delete result")
                : outcome.failures.joined(separator: "\n"), failed: !outcome.failures.isEmpty)
            progress.end()
            Notification.Name.postLibraryChange(.song)
            onFinish(outcome.failures.isEmpty)
            await makeMaintenance().tidyUp()
        }
    }

    // MARK: - Export

    /// Export Bible modules to a folder. Same deal as import: off the main
    /// thread, reported in the strip, cancellable, and the sheet may close.
    /// Returns false when nothing was started (another library job is running),
    /// so the caller can say so instead of closing as if it had worked.
    @discardableResult
    func exportBibleModules(_ modules: [BibleModule], to folder: URL) -> Bool {
        guard !isBusy, !modules.isEmpty else { return false }
        let ids = modules.map(\.id)
        progress.begin(.exporting, total: ids.count)
        current = Task { [weak self] in
            guard let self else { return }
            let outcome = await makeMaintenance().exportBibleModules(
                ids: ids, toFolder: folder,
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                onItemProgress: { [weak self] in self?.progress.setItemFraction($0) },
                isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
            )
            // The reasons, not just a count: "2 failed" told nobody what to fix.
            say(outcome.failures.isEmpty
                ? String(localized: "\(outcome.exported) exported.", comment: "Export result")
                : String(localized: "\(outcome.exported) exported, \(outcome.failures.count) failed.",
                         comment: "Export result") + "\n" + outcome.failures.joined(separator: "\n"),
                failed: !outcome.failures.isEmpty)
            progress.end()
        }
        return true
    }

    /// Export songs (some collections, or nil for all) to a folder, off the
    /// main thread, reported in the strip. Returns false when another job runs.
    @discardableResult
    func exportSongs(collections: [SongCollection]?, to folder: URL) -> Bool {
        guard !isBusy else { return false }
        let ids = collections?.map(\.id)
        progress.begin(.exporting, total: max(ids?.count ?? 1, 1))
        current = Task { [weak self] in
            guard let self else { return }
            let outcome = await makeMaintenance().exportSongs(
                collectionIDs: ids, toFolder: folder,
                // "All songs" does not know its collections until the actor
                // has listed them: the total stayed 1, so the strip read
                // 1/1 with a full bar from the second collection on.
                onPlanned: { [weak self] in self?.progress.setTotal($0) },
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                onItemProgress: { [weak self] in self?.progress.setItemFraction($0) },
                isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
            )
            var note = outcome.failures.isEmpty
                ? String(localized: "\(outcome.exported) songs exported.", comment: "Export result")
                : String(localized: "\(outcome.exported) songs exported, \(outcome.failures.count) failed.",
                         comment: "Export result") + "\n" + outcome.failures.prefix(20).joined(separator: "\n")
            // A stopped export read as a finished one.
            if outcome.wasCancelled {
                note = String(localized: "Cancelled — \(note)", comment: "Import summary when stopped part-way")
            }
            say(note, failed: !outcome.failures.isEmpty)
            progress.end()
        }
        return true
    }

    /// Export one module to a chosen file, off the main thread. Not a strip
    /// job: the export sheet stays open and shows its own progress.
    func exportBibleModule(_ module: BibleModule, format: SupportedExportFormat, to url: URL,
                           onProgress: @escaping @MainActor @Sendable (Double, String) -> Void,
                           onFinish: @escaping @MainActor @Sendable (String?) -> Void) {
        let id = module.id
        let actor = makeMaintenance()
        Task {
            do {
                try await actor.exportBibleModule(id: id, format: format, to: url, onProgress: onProgress)
                onFinish(nil)
            } catch {
                onFinish(error.localizedDescription)
            }
        }
    }

    /// Verse count of one module, computed off the main thread.
    func verseCount(of moduleID: UUID) async -> Int {
        await makeMaintenance().verseCount(moduleID: moduleID)
    }

    func cancel() { progress.cancel() }
}
