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

import AppKit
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
        if failed { AppNotices.shared.failed(title, detail) } else { AppNotices.shared.done(title, detail, stays: progress.elapsed > 20) }
    }

    /// Identifies the import the sheet started, so it adopts only its own summary.
    private(set) var importSerial = 0
    /// The import `lastSummary` belongs to.
    private(set) var lastSummarySerial = 0

    /// True when a job is running, after telling the operator. These requests
    /// used to be dropped silently.
    private func refuseWhileBusy() -> Bool {
        guard isBusy else { return false }
        AppNotices.shared.busy()
        return true
    }

    private let container: ModelContainer
    private var background: BackgroundImportActor?
    private var maintenance: LibraryMaintenanceActor?
    private var current: Task<Void, Never>?

    var isBusy: Bool { progress.isRunning }

    /// Its songs are named by their titles, which a correction changes.
    @ObservationIgnored weak var history: HistoryStore?

    init(container: ModelContainer) {
        self.container = container
        Self.ofApp = self
    }

    // MARK: - Quitting

    /// For the question on quitting.
    static private(set) weak var ofApp: LibraryTaskRunner?

    /// The app does not quit before the job is at its end, or was stopped by the
    /// operator (`mayQuit`). ⌘Q ended an import in the middle, and nothing said
    /// which songs were missing. What it gives back is for the end of the task.
    private func begin(_ kind: LibraryTaskProgress.Kind, total: Int, canStop: Bool = true) -> () -> Void {
        progress.begin(kind, total: total, canStop: canStop)
        let finish = RunningExports.begin()
        letsGo = finish
        return finish
    }

    @ObservationIgnored private var letsGo: (() -> Void)?

    /// Nobody waits for the tidying after it.
    private func end() {
        progress.end()
        letsGo?()
        letsGo = nil
    }

    /// False: the app stays, and the job goes on. One that is a single step, or
    /// that was stopped already, is waited for without a question.
    func mayQuit() -> Bool {
        guard isBusy, progress.canStop, !progress.isCancelled else { return true }
        let alert = NSAlert()
        alert.messageText = switch progress.kind {
        case .importing: String(localized: "An import is still running", comment: "Alert title — on quitting")
        case .exporting: String(localized: "An export is still running", comment: "Alert title — on quitting")
        case .deleting, .correcting: String(localized: "The library is still being changed", comment: "Alert title — on quitting")
        }
        alert.informativeText = String(localized: "If you stop it, what it has not reached yet is left out.", comment: "Alert message — on quitting")
        alert.addButton(withTitle: String(localized: "Keep Going", comment: "Alert button"))
        alert.addButton(withTitle: String(localized: "Stop and Quit", comment: "Alert button")).hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return false }
        if isBusy { cancel() }
        return true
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
        keepsCollections: Bool = false,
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
        let finish = begin(.importing, total: files.count)

        let opened = roots.filter { $0.startAccessingSecurityScopedResource() }

        current = Task { [weak self] in
            defer { finish() }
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
            let summary = await coordinator.run(files, songCollectionName: collectionName, keepsCollections: keepsCollections, onUpdate: onUpdate)
            lastSummary = summary
            lastSummarySerial = serial
            say(summary.headline, failed: summary.failed > 0)
            end()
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

    /// Once per launch, when the window has long been up. Every window asks.
    func tidyUpLater() async {
        try? await Task.sleep(for: .seconds(30))
        guard !hasTidied, !isBusy, !Task.isCancelled else { return }
        hasTidied = true
        await makeMaintenance().tidyUp()
        await MediaImportService.describeMissing(in: container.mainContext)
    }

    @ObservationIgnored private var hasTidied = false

    // MARK: - Delete

    /// Delete Bible modules off the main thread.
    ///
    /// The ids are read on the main context BEFORE the job starts, because that
    /// is the only thread allowed to touch those objects; everything after is
    /// the actor's. `onFinish` gets what was done, in words.
    func deleteBibleModules(_ modules: [BibleModule], searchIndex: SearchIndex?,
                            onFinish: @escaping @MainActor (String) -> Void = { _ in }) {
        guard !modules.isEmpty, !refuseWhileBusy() else { return }
        let ids = modules.map(\.id)
        for id in ids { searchIndex?.moduleDeleted(id) }
        Notification.Name.postWillDelete(.bibles(ids))

        let finish = begin(.deleting, total: ids.count)
        current = Task { [weak self] in
            defer { finish() }
            guard let self else { return }
            let outcome = await makeMaintenance().deleteBibleModules(
                ids: ids,
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
            )
            let note = Self.note(outcome)
            say(note, failed: !outcome.failures.isEmpty)
            end()
            onFinish(note)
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
        if outcome.songsOfUnfinished > 0 {
            let songs = String(localized: "\(outcome.songsOfUnfinished) songs deleted, the others are still in their collection.",
                               comment: "Delete result, when it was stopped or refused in the middle of a collection")
            note = outcome.deleted == 0 && outcome.failures.isEmpty ? songs : songs + "\n" + note
        }
        if outcome.wasCancelled { note = String(localized: "Cancelled — \(note)", comment: "Import summary when stopped part-way") }
        return note
    }

    /// Move every song from one collection into another, off the main thread.
    func moveSongs(from source: SongCollection, to target: SongCollection) {
        guard !refuseWhileBusy() else { return }
        let sourceID = source.id, targetID = target.id, name = target.name
        // Done stores the whole song, with the collection it had when the
        // editor opened.
        let edited = SongEditing.open.first { container.mainContext.currentSong($0)?.collection?.id == sourceID }
        if let edited, SongEditing.refusesChange(of: edited) { return }
        let finish = begin(.importing, total: 1, canStop: false)
        current = Task { [weak self] in
            defer { finish() }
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
            end()
            Notification.Name.postLibraryChange(.song)
        }
    }

    func deleteSongCollections(_ collections: [SongCollection]) {
        guard !collections.isEmpty, !refuseWhileBusy(), !SongEditing.refusesDeletion() else { return }
        let ids = collections.map(\.id)
        Notification.Name.postWillDelete(.collections(ids))

        let finish = begin(.deleting, total: ids.count)
        current = Task { [weak self] in
            defer { finish() }
            guard let self else { return }
            let outcome = await makeMaintenance().deleteSongCollections(
                ids: ids,
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                onFraction: { [weak self] in self?.progress.setItemFraction($0) },
                isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
            )
            say(Self.note(outcome), failed: !outcome.failures.isEmpty)
            await makeMaintenance().tidyUp()
            // Nothing else may begin before the notice: it would end that too.
            end()
            Notification.Name.postLibraryChange(.song)
        }
    }

    /// Wipe the song library, off the main thread, reported in the strip.
    func deleteAllSongs(onFinish: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard !refuseWhileBusy(), !SongEditing.refusesDeletion() else { return onFinish(false) }
        Notification.Name.postWillDelete(.allSongs)
        // The songs, then their collections and songbooks, which are nothing
        // beside them.
        let finish = begin(.deleting, total: 20, canStop: false)
        current = Task { [weak self] in
            defer { finish() }
            guard let self else { return }
            let outcome = await makeMaintenance().deleteAllSongs(
                onProgress: { [weak self] name, step in self?.progress.startItem(name, weight: step == 0 ? 18 : 1) },
                onFraction: { [weak self] in self?.progress.setItemFraction($0) }
            )
            say(outcome.failures.isEmpty
                ? String(localized: "All songs deleted.", comment: "Delete result")
                : outcome.failures.joined(separator: "\n"), failed: !outcome.failures.isEmpty)
            end()
            Notification.Name.postLibraryChange(.song)
            onFinish(outcome.failures.isEmpty)
            await makeMaintenance().tidyUp()
        }
    }

    // MARK: - Letters

    /// ş and ţ in what is in the library already (`LetterCorrection`).
    func correctLetters() {
        guard !refuseWhileBusy() else { return }
        // It moves songs to another songbook and deletes the one they were in.
        CurrentRows.startsWriting(.song, .bible)
        let finish = begin(.correcting, total: 1)
        current = Task { [weak self] in
            defer { finish() }
            guard let self else { return }
            do {
                let outcome = try await makeMaintenance().correctLetters(
                    onPlanned: { [weak self] in self?.progress.setTotal($0) },
                    onProgress: { [weak self] in self?.progress.startItem($0, weight: $1) },
                    onFraction: { [weak self] in self?.progress.setItemFraction($0) },
                    onRenamed: { [weak self] in self?.history?.rename($0) },
                    isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
                )
                let result = outcome.songs + outcome.bibles == 0 ? String(localized: "Nothing to correct was found.", comment: "Result of correcting letters")
                    : String(localized: "Corrected: \(outcome.songs) songs, \(outcome.bibles) Bibles.", comment: "Result of correcting letters")
                say(outcome.wasCancelled ? String(localized: "Cancelled — \(result)", comment: "Import summary when stopped part-way") : result)
            } catch {
                say(String(localized: "The letters could not be corrected", comment: "Result of correcting letters") + "\n" + error.localizedDescription, failed: true)
            }
            history?.renamingIsOver()
            end()
            Notification.Name.postLibraryChange(.song, .bible)
            await makeMaintenance().tidyUp()
        }
    }

    // MARK: - Export

    /// A theme with its files, which may be videos of some gigabytes. As a job
    /// of the strip, and one the app waits for before it quits: nothing said
    /// that it was running, and after ⌘Q there was no package.
    func exportTheme(_ theme: PresentationManager.Theme, of manager: PresentationManager, to url: URL) {
        guard !refuseWhileBusy() else { return }
        let finish = begin(.exporting, total: 1, canStop: false)
        current = Task { [weak self] in
            defer { finish() }
            self?.progress.startItem(theme.name)
            do {
                let missing = try await manager.exportTheme(id: theme.id, to: url)
                if missing.isEmpty {
                    self?.say(String(localized: "Tema a fost exportată", comment: "Notice") + "\n" + url.lastPathComponent)
                } else {
                    self?.say(String(localized: "Tema a fost exportată fără unele fișiere", comment: "Notice") + "\n"
                        + String(localized: "Nu se mai găsesc: \(missing.formatted(.list(type: .and)))", comment: "Notice — file names"), failed: true)
                }
            } catch {
                self?.say(String(localized: "Export Failed", comment: "Alert title") + "\n" + error.localizedDescription, failed: true)
            }
            self?.end()
        }
    }

    /// Export Bible modules to a folder. Same deal as import: off the main
    /// thread, reported in the strip, cancellable, and the sheet may close.
    /// Returns false when nothing was started (another library job is running),
    /// so the caller can say so instead of closing as if it had worked.
    /// `taken`: names in the folder that are not to be used again.
    @discardableResult
    func exportBibleModules(_ modules: [BibleModule], to folder: URL, named: String? = nil, taken: Set<String> = []) -> Bool {
        guard !isBusy, !modules.isEmpty else { return false }
        let ids = modules.map(\.id)
        let finish = begin(.exporting, total: ids.count)
        current = Task { [weak self, progress] in
            defer { finish() }
            guard let self else { return }
            let outcome = await makeMaintenance().exportBibleModules(
                ids: ids, toFolder: folder, named: named, taken: taken,
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                onItemProgress: { [weak self] in self?.progress.setItemFraction($0) },
                isCancelled: { progress.isCancelledNow }
            )
            // The reasons, not just a count: "2 failed" told nobody what to fix.
            report(outcome, outcome.failures.isEmpty
                ? String(localized: "\(outcome.exported) exported.", comment: "Export result")
                : String(localized: "\(outcome.exported) exported, \(outcome.failures.count) failed.", comment: "Export result"))
            end()
        }
        return true
    }

    /// Export songs (some collections, or nil for all) to a folder, off the
    /// main thread, reported in the strip. Returns false when another job runs.
    @discardableResult
    func exportSongs(collections: [SongCollection]?, to folder: URL, taken: Set<String> = []) -> Bool {
        guard !isBusy else { return false }
        let ids = collections?.map(\.id)
        let finish = begin(.exporting, total: max(ids?.count ?? 1, 1))
        current = Task { [weak self] in
            defer { finish() }
            guard let self else { return }
            let outcome = await makeMaintenance().exportSongs(
                collectionIDs: ids, toFolder: folder, taken: taken,
                // "All songs" does not know its collections until the actor
                // has listed them: the total stayed 1, so the strip read
                // 1/1 with a full bar from the second collection on.
                onPlanned: { [weak self] in self?.progress.setTotal($0) },
                onProgress: { [weak self] name, _ in self?.progress.startItem(name) },
                onItemProgress: { [weak self] in self?.progress.setItemFraction($0) },
                isCancelled: { [weak self] in self?.progress.isCancelled ?? false }
            )
            report(outcome, outcome.failures.isEmpty
                ? String(localized: "\(outcome.exported) songs exported.", comment: "Export result")
                : String(localized: "\(outcome.exported) songs exported, \(outcome.failures.count) failed.", comment: "Export result"))
            end()
        }
        return true
    }

    /// The folders an export of these collections (nil: all) would make.
    func exportFolders(of collections: [SongCollection]?) -> [String] {
        let all = collections ?? (try? container.mainContext.fetch(FetchDescriptor<SongCollection>())) ?? []
        return all.map { LibraryMaintenanceActor.safeFileName($0.name) }
            + (collections == nil ? [LibraryMaintenanceActor.safeFileName(LibraryMaintenanceActor.noCollection)] : [])
    }

    private func report(_ outcome: LibraryMaintenanceActor.ExportOutcome, _ result: String) {
        // A stopped export read as a finished one.
        let headline = outcome.wasCancelled
            ? String(localized: "Cancelled — \(result)", comment: "Import summary when stopped part-way") : result
        say(([headline] + outcome.failures.prefix(20)).joined(separator: "\n"), failed: !outcome.failures.isEmpty)
    }

    func cancel() { progress.cancel() }
}
