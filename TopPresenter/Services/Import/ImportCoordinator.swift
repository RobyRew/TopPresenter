//
//  ImportCoordinator.swift
//  TopPresenter
//
//  Runs one import — whatever kinds it contains — and reports what happened.
//
//  The order the kinds run in is not arbitrary and not cosmetic. Media goes
//  FIRST because `SessionArchiveService.importSession` re-links each media item
//  against the library as it stands at that moment: a session and the clips it
//  references, imported together in the wrong order, would arrive with every
//  media item reported missing. Sessions therefore go last, once everything
//  they can point at exists.
//
//  The summary is the other half of the job. The old batch sheet dismissed to
//  an alert carrying a single count, which cannot distinguish "12 imported"
//  from "2 imported and 10 already there" — which is exactly how a silent
//  double-import goes unnoticed.
//

import Foundation
import SwiftData

@MainActor
final class ImportCoordinator {

    /// What happened to one file.
    enum Result: Sendable, Equatable {
        case imported(String)
        case skippedDuplicate(name: String, matchedOn: String)
        case replaced(String)
        case merged(String)
        case failed(name: String, reason: String)
        case unsupported(name: String)
    }

    struct Summary {
        var results: [Result] = []
        /// The operator stopped it part-way. What was saved before that stays.
        var wasCancelled = false
        /// Files the run did not get to: after a Stop, or after a save that
        /// failed. They were in no number at all.
        var notReached = 0

        /// How many of each, counted in one go: for the line below, a list of
        /// 28,000 was made anew for every number, twice.
        private var numbers: (imported: Int, skipped: Int, replaced: Int, merged: Int, failed: Int, unsupported: Int) {
            var out = (imported: 0, skipped: 0, replaced: 0, merged: 0, failed: 0, unsupported: 0)
            for result in results {
                switch result {
                case .imported: out.imported += 1
                case .skippedDuplicate: out.skipped += 1
                case .replaced: out.replaced += 1
                case .merged: out.merged += 1
                case .failed: out.failed += 1
                case .unsupported: out.unsupported += 1
                }
            }
            return out
        }
        var imported: Int { numbers.imported }
        var skipped: Int { numbers.skipped }
        var replaced: Int { numbers.replaced }
        var merged: Int { numbers.merged }
        var failed: Int { numbers.failed }
        var unsupported: Int { numbers.unsupported }

        var isEmpty: Bool { results.isEmpty }

        /// One line for an alert. Only mentions what actually happened, so a
        /// clean import does not read like a report of four zeroes.
        var headline: String {
            var parts: [String] = []
            let (imported, skipped, replaced, merged, failed, unsupported) = numbers
            if imported > 0 { parts.append(String(localized: "\(imported) imported", comment: "Import summary")) }
            if skipped > 0 { parts.append(String(localized: "\(skipped) already in the library", comment: "Import summary")) }
            if replaced > 0 { parts.append(String(localized: "\(replaced) replaced", comment: "Import summary")) }
            if merged > 0 { parts.append(String(localized: "\(merged) merged", comment: "Import summary")) }
            if failed > 0 { parts.append(String(localized: "\(failed) failed", comment: "Import summary")) }
            if unsupported > 0 { parts.append(String(localized: "\(unsupported) not recognised", comment: "Import summary")) }
            if notReached > 0 { parts.append(String(localized: "\(notReached) not reached", comment: "Import summary")) }
            let line = parts.isEmpty
                ? String(localized: "Nothing to import", comment: "Import summary")
                : parts.joined(separator: ", ")
            return wasCancelled
                ? String(localized: "Cancelled — \(line)", comment: "Import summary when stopped part-way")
                : line
        }

        /// The per-file detail, for "Copy report". A summary line is enough to
        /// notice something happened; this is what makes it actionable.
        var report: String {
            results.map { result in
                switch result {
                case .imported(let name): return "✓ \(name)"
                case .skippedDuplicate(let name, let matchedOn): return "= \(name) — \(matchedOn)"
                case .replaced(let name): return "⟳ \(name)"
                case .merged(let name): return "+ \(name)"
                case .failed(let name, let reason): return "✗ \(name) — \(reason)"
                case .unsupported(let name): return "? \(name)"
                }
            }.joined(separator: "\n")
        }
    }

    /// Per-kind duplicate policy. Kinds absent take `DuplicatePolicy.batchDefault`.
    var policies: [ImportKind: DuplicatePolicy] = [:]

    /// Media before sessions, always — see the note at the top of the file.
    static let kindOrder: [ImportKind] = [.media, .bible, .song, .theme, .slides, .session]

    private let modelContext: ModelContext
    /// Themes live in the manager, not the store, so importing one needs it.
    private let presentationManager: PresentationManager?
    /// Bibles and songs run HERE when it is present — on their own context and
    /// their own thread. Without it they run on the main context, which is what
    /// froze the app for minutes at a time.
    private let background: BackgroundImportActor?
    /// Reports what is happening while it happens.
    private let progress: LibraryTaskProgress?

    init(modelContext: ModelContext,
         presentationManager: PresentationManager? = nil,
         background: BackgroundImportActor? = nil,
         progress: LibraryTaskProgress? = nil) {
        self.modelContext = modelContext
        self.presentationManager = presentationManager
        self.background = background
        self.progress = progress
    }

    /// Import a classified selection, one kind at a time, in `kindOrder`.
    func run(
        _ files: [PendingImportFile],
        songCollectionName: String,
        keepsCollections: Bool = false,
        onUpdate report: @escaping @MainActor @Sendable (UUID, ImportFileStatus) -> Void = { _, _ in }
    ) async -> Summary {
        var summary = Summary()
        ended = []
        let onUpdate: @MainActor @Sendable (UUID, ImportFileStatus) -> Void = { [self] id, status in
            switch status {
            case .success, .failed: ended.insert(id)
            default: break
            }
            report(id, status)
        }
        defer { ended = [] }
        // One set of caches for the whole batch. Every importer below used to
        // re-read the library per FILE; see `ImportRun` for what that cost.
        let run = ImportRun()
        let byKind = Dictionary(grouping: files) { $0.category.kind }
        var later = files.count

        for kind in Self.kindOrder {
            guard let group = byKind[kind], !group.isEmpty else { continue }
            // Stop covers every kind. Only Bibles and songs checked it, so
            // themes, sessions and slides still imported after Stop and the
            // summary did not say the run was cut short.
            if progress?.isCancelled == true {
                summary.wasCancelled = true
                break
            }
            later -= group.count
            progress?.startKind(before: later)
            switch kind {
            case .media:
                progress?.startItem(files: group)
                defer { progress?.finishItem() }
                let outcome = await MediaImportService.importMedia(
                    urls: group.map(\.url), modelContext: modelContext, policy: policies[.media] ?? .skip, run: run,
                    isCancelled: { [progress] in progress?.isCancelled ?? false },
                    onProgress: { [progress] in progress?.setItemFraction($0) },
                    onUpdate: { onUpdate(group[$0].id, $1) })
                summary.results += outcome.imported.map { .imported($0.name) }
                summary.results += outcome.skipped.map {
                    .skippedDuplicate(name: $0.url.lastPathComponent, matchedOn: $0.matchedOn)
                }
                summary.results += outcome.unsupported.map { .unsupported(name: $0.lastPathComponent) }
                summary.results += outcome.failures.map { .failed(name: $0.url.lastPathComponent, reason: $0.reason) }
                if outcome.wasCancelled { summary.wasCancelled = true }

            case .bible:
                if let background {
                    summary.results += await background.importBibles(
                        files: group,
                        resolution: resolution(for: policies[.bible] ?? DuplicatePolicy.batchDefault(for: .bible)),
                        onUpdate: { [progress] id, status in
                            onUpdate(id, status)
                            if case .importing = status,
                               let file = group.first(where: { $0.id == id }) {
                                progress?.startItem(file.fileName)
                            }
                            if case .success = status { progress?.finishItem() }
                            if case .failed = status { progress?.finishItem() }
                        },
                        onItemProgress: { [progress] in progress?.setItemFraction($0) },
                        isCancelled: { [progress] in progress?.isCancelled ?? false })
                    // Said here: the check at the top of the loop only runs
                    // for the NEXT kind, so a stopped batch of Bibles alone
                    // read as finished with files left pending.
                    if progress?.isCancelled == true { summary.wasCancelled = true }
                    continue
                }
                for file in group {
                    if progress?.isCancelled == true { summary.wasCancelled = true; break }
                    guard case .bible(let format) = file.category else { continue }
                    onUpdate(file.id, .importing)
                    do {
                        let outcome = try await ImportService.importBible(
                            fileURL: file.url, format: format, modelContext: modelContext,
                            resolution: resolution(for: policies[.bible] ?? DuplicatePolicy.batchDefault(for: .bible)))
                        switch outcome.action {
                        case .imported:
                            summary.results.append(.imported(outcome.module.name))
                            onUpdate(file.id, .success(outcome.module.name))
                        case .skippedDuplicate(let matchedOn):
                            summary.results.append(.skippedDuplicate(name: outcome.module.name, matchedOn: matchedOn))
                            onUpdate(file.id, .success(String(localized: "\(outcome.module.name) — already in the library",
                                                              comment: "Batch import status")))
                        case .replaced:
                            summary.results.append(.replaced(outcome.module.name))
                            onUpdate(file.id, .success(outcome.module.name))
                        case .merged:
                            summary.results.append(.merged(outcome.module.name))
                            onUpdate(file.id, .success(outcome.module.name))
                        }
                    } catch is ImportService.BibleImportCancelled {
                        // The "Skip" policy met an edition already in the
                        // library: a skip, not a failure with an empty reason.
                        let reason = String(localized: "an edition already in the library",
                                            comment: "Duplicate match reason")
                        summary.results.append(.skippedDuplicate(name: file.fileName, matchedOn: reason))
                        onUpdate(file.id, .success(String(localized: "\(file.fileName) — already in the library",
                                                          comment: "Batch import status")))
                    } catch {
                        summary.results.append(.failed(name: file.fileName, reason: error.localizedDescription))
                        onUpdate(file.id, .failed(error.localizedDescription))
                    }
                }

            case .song:
                progress?.startItem(files: group)
                defer { progress?.finishItem() }
                let resolution = songResolution(for: policies[.song] ?? DuplicatePolicy.batchDefault(for: .song))
                let urls = group.map(\.url)
                let folderTagged = Set(group.filter(\.fromFolder).map(\.url))
                let batch: SongImportReport
                if let background {
                    // On the actor's own context, like the Bibles. Parsing was
                    // already off the main thread; this is what finally moves
                    // the INSERTS off it too.
                    batch = await background.importSongs(
                        urls: urls,
                        folderTagged: folderTagged,
                        collectionName: songCollectionName,
                        keepsCollections: keepsCollections,
                        resolution: resolution,
                        onProgress: { [weak progress] fraction, _ in progress?.setItemFraction(fraction) },
                        // The thread-safe mirror, not the main-actor property:
                        // this is polled between files from the importer's own
                        // actor, where an await would defeat the point.
                        isCancelled: { [weak progress] in progress?.isCancelledNow ?? false }
                    )
                } else {
                    // No actor (tests, and any caller that hands us a bare
                    // context): same work, caller's context.
                    batch = await ImportService.importSongItems(
                        urls: urls,
                        folderTagged: folderTagged,
                        collectionName: songCollectionName,
                        keepsCollections: keepsCollections,
                        modelContext: modelContext,
                        duplicateResolution: resolution
                    ).report
                }
                // Every outcome reported as what it was. All of these used to
                // read "imported", skipped songs were not counted at all, and
                // every file was marked successful — failed ones included.
                summary.results += batch.importedTitles.map { .imported($0) }
                summary.results += batch.mergedTitles.map { .merged($0) }
                summary.results += batch.replacedTitles.map { .replaced($0) }
                summary.results += batch.skipped.map { .skippedDuplicate(name: $0.title, matchedOn: $0.matchedOn) }
                summary.results += batch.failures.map { .failed(name: $0.file, reason: $0.reason) }
                if batch.wasCancelled { summary.wasCancelled = true }
                // By position, not by name: two folders often hold files with
                // the same name, and one that failed marked the other too.
                // Files the run never reached (Stop) stay pending.
                for (offset, file) in group.enumerated() where batch.files.indices.contains(offset) {
                    let outcome = batch.files[offset]
                    if let reason = outcome.refusal {
                        onUpdate(file.id, .failed(reason))
                    } else {
                        // Every song of it was there already.
                        let isKnown = !outcome.songs.isEmpty && outcome.songs.allSatisfy { if case .skipped = $0.outcome { true } else { false } }
                        let text = isKnown ? String(localized: "\(file.fileName) — already in the library", comment: "Batch import status") : file.fileName
                        // Marked, so that it is among those to look at.
                        onUpdate(file.id, !outcome.reached ? .pending : outcome.held.isEmpty ? .success(text)
                            : .failed("\(outcome.held.formatted(.list(type: .and))) — \(SongImportReport.File.isHeld)"))
                    }
                }

            case .theme:
                // One write of the gallery for the whole batch instead of one
                // per package — persisting re-encodes every theme's payload.
                presentationManager?.suspendThemePersistence()
                defer { presentationManager?.flushThemes() }
                for file in group {
                    if progress?.isCancelled == true { summary.wasCancelled = true; break }
                    progress?.startItem(file.fileName)
                    defer { progress?.finishItem() }
                    onUpdate(file.id, .importing)
                    do {
                        guard let theme = try await presentationManager?.importTheme(
                            from: file.url, run: run,
                            policy: policies[.theme] ?? DuplicatePolicy.batchDefault(for: .theme),
                            isCancelled: { [weak progress] in progress?.isCancelledNow ?? false }) else {
                            let reason = String(localized: "No presentation manager available.", comment: "Import error")
                            summary.results.append(.failed(name: file.fileName, reason: reason))
                            onUpdate(file.id, .failed(reason))
                            continue
                        }
                        switch presentationManager?.lastThemeImportOutcome ?? .imported {
                        case .skipped:
                            summary.results.append(.skippedDuplicate(
                                name: theme.name,
                                matchedOn: String(localized: "the same theme", comment: "Duplicate match reason")))
                        case .replaced:
                            summary.results.append(.replaced(theme.name))
                        case .imported:
                            summary.results.append(.imported(theme.name))
                        }
                        // Assets the package named but did not carry are said,
                        // not swallowed: the theme would go live with a blank
                        // background.
                        let missing = presentationManager?.lastThemeImportSkippedAssets ?? []
                        onUpdate(file.id, .success(missing.isEmpty
                            ? theme.name
                            : String(localized: "\(theme.name) — \(missing.count) media not found",
                                     comment: "Session import status")))
                    } catch is CancellationError {
                        summary.wasCancelled = true
                        onUpdate(file.id, .pending)
                        break
                    } catch {
                        summary.results.append(.failed(name: file.fileName, reason: error.localizedDescription))
                        onUpdate(file.id, .failed(error.localizedDescription))
                    }
                }

            case .session:
                for file in group {
                    if progress?.isCancelled == true { summary.wasCancelled = true; break }
                    progress?.startItem(file.fileName)
                    defer { progress?.finishItem() }
                    onUpdate(file.id, .importing)
                    do {
                        // Was a session actually added, or recognised as one we
                        // already had? Counted off the run's own cache rather
                        // than two more full fetches per file.
                        let data = try Data(contentsOf: file.url)
                        let result = try SessionArchiveService.importSession(
                            data, context: modelContext, run: run,
                            policy: policies[.session] ?? DuplicatePolicy.batchDefault(for: .session))
                        switch result.outcome {
                        case .skipped:
                            summary.results.append(.skippedDuplicate(
                                name: result.schedule.name,
                                matchedOn: String(localized: "the same session", comment: "Duplicate match reason")))
                        case .replaced:
                            summary.results.append(.replaced(result.schedule.name))
                        case .imported:
                            summary.results.append(.imported(result.schedule.name))
                        }
                        // Media that did not resolve is named, not swallowed:
                        // a session that silently loses its clips is worse than
                        // one that says which are missing.
                        onUpdate(file.id, .success(result.unresolvedMedia.isEmpty
                            ? result.schedule.name
                            : String(localized: "\(result.schedule.name) — \(result.unresolvedMedia.count) media not found",
                                     comment: "Session import status")))
                    } catch {
                        summary.results.append(.failed(name: file.fileName, reason: error.localizedDescription))
                        onUpdate(file.id, .failed(error.localizedDescription))
                    }
                }

            case .slides:
                for file in group {
                    if progress?.isCancelled == true { summary.wasCancelled = true; break }
                    progress?.startItem(file.fileName)
                    defer { progress?.finishItem() }
                    onUpdate(file.id, .importing)
                    do {
                        let policy = policies[.slides] ?? DuplicatePolicy.batchDefault(for: .slides)
                        let isPowerPoint = DocumentPages.isPresentation(file.url)
                        let result: SlideDeckArchiveService.ImportResult
                        if isPowerPoint {
                            let made = try await SlideDecks.importPowerPoint(file.url, context: modelContext, run: run, policy: policy)
                            result = .init(imported: made.outcome == .skipped ? [] : made.slides, deck: made)
                        } else {
                            result = try SlideDeckArchiveService.importDeck(await SlideDeckArchiveService.read(fileAt: file.url), context: modelContext, run: run, policy: policy)
                        }
                        if let deck = result.deck {
                            let told: Result = switch deck.outcome {
                            case .imported: .imported(deck.name)
                            case .replaced: .replaced(deck.name)
                            case .skipped: .skippedDuplicate(name: deck.name, matchedOn: String(localized: "the same presentation", comment: "Duplicate match reason"))
                            }
                            summary.results.append(told)
                            onUpdate(file.id, .success(String(localized: "\(result.imported.count) slides", comment: "Slide import status")))
                            continue
                        }
                        summary.results += result.imported.map { .imported($0.title) }
                        // A deck is a loose collection someone adds to over
                        // months, so identity is per SLIDE: re-importing a deck
                        // you extended elsewhere brings in what is new.
                        summary.results += result.skipped.map {
                            .skippedDuplicate(name: $0,
                                              matchedOn: String(localized: "the same slide",
                                                                comment: "Duplicate match reason"))
                        }
                        onUpdate(file.id, .success(String(localized: "\(result.imported.count) slides",
                                                          comment: "Slide import status")))
                    } catch {
                        summary.results.append(.failed(name: file.fileName, reason: error.localizedDescription))
                        onUpdate(file.id, .failed(error.localizedDescription))
                    }
                }
            }
        }
        summary.notReached = files.count { !ended.contains($0.id) }
        return summary
    }

    /// The files of the run whose outcome has been told.
    private var ended: Set<UUID> = []

    private func resolution(for policy: DuplicatePolicy) -> ImportService.BibleConflictResolution {
        switch policy {
        case .ask: return .ask
        case .replace: return .replace
        case .merge: return .merge
        case .skip: return .cancel
        case .keepBoth, .addAsVersion: return .keepBoth
        }
    }

    private func songResolution(for policy: DuplicatePolicy) -> SongDuplicateResolution {
        switch policy {
        case .replace: return .replace
        case .skip, .ask: return .skip
        case .keepBoth: return .keepBoth
        case .merge, .addAsVersion: return .addAsVersion
        }
    }
}
