//
//  ImportPlanModel.swift
//  TopPresenter
//
//  Everything the import sheet knows, with no view attached: what gets
//  selected and what counts as a duplicate is tested without driving a UI.
//

import Foundation

@Observable
final class ImportPlanModel {

    // MARK: Rows

    nonisolated struct Row: Identifiable, Sendable {
        let id: UUID
        let url: URL
        var category: DroppedFileCategory
        /// The name as the filter field looks for it.
        let folded: String
        /// How large it is.
        var bytes = 0
        /// Its place, to know it by. Asked of 28 000 files on the main thread, it
        /// held the window when the list came and when "Import" was pressed.
        let place: URL
        /// Found in a folder that was chosen, not chosen itself.
        let isFromFolder: Bool
        var isSelected = true
        var status: ImportFileStatus = .pending
        /// Set when this file duplicates an EARLIER file in the same batch.
        /// The row says which one: "deselected, no reason given" is
        /// indistinguishable from a bug.
        var duplicateOf: String?

        var kind: ImportKind? { category.kind }
        var isPowerPoint: Bool { SupportedSongFormat.powerPoint.fileExtensions.contains(url.pathExtension.lowercased()) }
        var fileName: String { url.lastPathComponent }
    }

    nonisolated struct Unsupported: Identifiable, Sendable {
        let id = UUID()
        let url: URL
        let reason: String
        var fileName: String { url.lastPathComponent }
    }

    enum Stage: Equatable {
        case empty, scanning, planning, running, finished
    }

    /// The list as the table shows it: positions in `rows` and `unsupported`,
    /// under the kind they belong to.
    enum Line {
        case kind(ImportKind), file(Int)
        case notRecognised, unsupported(Int)
    }

    /// One kind in the plan.
    struct Share: Identifiable, Equatable {
        let kind: ImportKind
        var total = 0
        var selected = 0
        var id: ImportKind { kind }
    }

    // MARK: State

    private(set) var stage: Stage = .empty
    private(set) var rows: [Row] = []
    private(set) var unsupported: [Unsupported] = []
    private(set) var truncations: [ImportScanner.Truncation] = []
    /// Files found by the scan that is going on.
    private(set) var found = 0
    /// Kept beside the rows and not counted off them: the sheet is drawn again
    /// for every file that was imported, and there can be 28 000.
    private(set) var shares: [Share] = []
    private(set) var lines: [Line] = []
    /// Moves when `lines` does.
    private(set) var linesSerial = 0

    var policies: [ImportKind: DuplicatePolicy] = [:]
    var songCollectionName = String(localized: "Imported Songs", comment: "Default song collection")
    /// Songs exported from this app say which collection they were in.
    var keepsCollections = true
    /// Whether files that can say so are ticked.
    private(set) var hasOwnFormat = false
    /// What becomes of a PowerPoint file: a song, whose words are taken out of
    /// it; slides that can be changed here; or itself, shown as it was made.
    enum PowerPointUse: CaseIterable { case song, slides, itself }
    var powerPointUse = PowerPointUse.song { didSet { if powerPointUse != oldValue { sortPowerPoint(); count(); arrange() } } }
    private(set) var hasPowerPoint = false
    var filterText = "" { didSet { if filterText != oldValue { arrange() } } }
    /// After the import: only the files that did not get in.
    var showsOnlyMissed = false { didSet { if showsOnlyMissed != oldValue { arrange() } } }
    private(set) var missed = 0
    private(set) var summary: ImportCoordinator.Summary?
    /// Preselect a kind when the sheet is opened from a specific library.
    var preselectedKinds: Set<ImportKind> = []

    /// What the operator actually chose — the folder, not the files inside it.
    ///
    /// Access is granted for THESE urls, not for the ones the walk discovers
    /// underneath them. The scan holds them itself; the import is handed them
    /// so it can hold them too, since it outlives this model.
    private(set) var roots: [URL] = []

    var selectedRows: [Row] { rows.filter(\.isSelected) }
    var selectedCount: Int { shares.reduce(0) { $0 + $1.selected } }
    var canImport: Bool { stage == .planning && selectedCount > 0 }

    // MARK: Building the plan

    private nonisolated struct Findings: Sendable {
        var rows: [Row] = []
        var unsupported: [Unsupported] = []
        var truncations: [ImportScanner.Truncation] = []
    }

    @ObservationIgnored private var scan: Task<Findings, Never>?

    /// About how long the ticked files take; nil under half a minute.
    private(set) var estimate: TimeInterval?

    /// Looks through a selection, off the main thread.
    func load(_ urls: [URL]) async {
        cancelScan()
        // More files were added: those that were there stay as they were
        // ticked. All of a folder came on again behind the operator's back.
        let ticks = Dictionary(rows.map { ($0.place, $0.isSelected) }) { first, _ in first }
        if rows.isEmpty { powerPointUse = preselectedKinds == [.media] ? .itself : preselectedKinds == [.slides] ? .slides : .song }
        stage = .scanning
        found = 0
        roots = urls
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            // A bookmark-restored folder grants nothing until its scope is
            // open, so the walk has to run inside it or it finds nothing.
            ImportScanner.withScopedRoots(urls) {
                Self.look(through: urls) { count in
                    Task { @MainActor [weak self] in self?.found = max(self?.found ?? 0, count) }
                }
            }
        }
        scan = task
        let findings = await task.value
        guard scan == task else { return }
        scan = nil
        rows = findings.rows
        unsupported = findings.unsupported
        truncations = findings.truncations
        hasPowerPoint = rows.contains(where: \.isPowerPoint)
        sortPowerPoint()
        // Opened from the Songs tab, the Bibles of the same folder are shown
        // and not ticked.
        if !preselectedKinds.isEmpty {
            for index in rows.indices where !preselectedKinds.contains(rows[index].kind ?? .media) { rows[index].isSelected = false }
        }
        if !ticks.isEmpty {
            for index in rows.indices { if let tick = ticks[rows[index].place] { rows[index].isSelected = tick } }
        }
        count()
        arrange()
        stage = rows.isEmpty && unsupported.isEmpty ? .empty : .planning
    }

    /// The sheet was closed, or given something else to look through.
    func cancelScan() {
        scan?.cancel()
        scan = nil
    }

    private nonisolated static func look(through urls: [URL], onProgress: (Int) -> Void) -> Findings {
        let scan = ImportScanner.scan(urls, isCancelled: { Task.isCancelled }, onProgress: onProgress)
        onProgress(scan.files.count)
        var findings = Findings(truncations: scan.truncations)
        // Two sources: files the scanner refused to open (the extension is not
        // ours) and files it collected but the classifier could not identify.
        findings.unsupported = scan.rejected.map { Unsupported(url: $0, reason: reason(unsupported: $0)) }
        let files = DragDropImportHandler.classify(scan.files), chosen = Set(urls.map(\.standardizedFileURL))
        findings.unsupported += files.filter { $0.category.kind == nil }.map { Unsupported(url: $0.url, reason: reason(unsupported: $0.url)) }
        findings.rows = files.filter { $0.category.kind != nil }.concurrentMap { file in
            let place = file.url.standardizedFileURL
            return Row(id: file.id, url: file.url, category: file.category, folded: searchFold(file.fileName),
                       bytes: (try? file.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0, place: place, isFromFolder: !chosen.contains(place))
        }
        guard !Task.isCancelled else { return findings }
        // Two paths holding the same bytes, `Biblia.tpbible` and
        // `Biblia copy.tpbible`: the first is kept, the others are not ticked
        // and say what they match.
        for (index, original) in DuplicateResolver.identicalFiles(findings.rows.map(\.url)) {
            findings.rows[index].isSelected = false
            findings.rows[index].duplicateOf = findings.rows[original].fileName
        }
        return findings
    }

    /// Internal rather than private so the messages can be pinned: this is the
    /// only thing an operator sees about a file the app would not take, and the
    /// `.json` case exists precisely because "unrecognised" was not enough.
    nonisolated static func reason(unsupported url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
           isDirectory.boolValue, !ImportCatalog.directoryExtensions.contains(ext) {
            return String(localized: "Nothing in this folder is a format TopPresenter reads.",
                          comment: "Unsupported file reason")
        }
        if ext.isEmpty {
            return String(localized: "No extension, and the contents are not a format we read.",
                          comment: "Unsupported file reason")
        }
        // A TopPresenter file under the wrong extension is the one case where
        // "unrecognised" is unhelpful — there is something specific to do.
        if ext == "json" {
            return String(localized: "TopPresenter files use their own extensions now. Re-export it, or rename it.",
                          comment: "Unsupported file reason")
        }
        if MediaKind.unplayable.contains(ext) {
            return String(localized: "macOS cannot play .\(ext) files. Convert it to MP4 first, or a sound to M4A.",
                          comment: "Unsupported file reason")
        }
        return String(localized: ".\(ext) is not a format TopPresenter reads.",
                      comment: "Unsupported file reason")
    }

    private func sortPowerPoint() {
        let category: DroppedFileCategory = switch powerPointUse {
        case .song: .song(.powerPoint)
        case .slides: .slides
        case .itself: .media(MediaKind.document.rawValue)
        }
        for index in rows.indices where rows[index].isPowerPoint { rows[index].category = category }
    }

    // MARK: The list

    private func arrange() {
        let words = searchTokens(filterText)
        func isShown(_ row: Row) -> Bool {
            // What was asked for and did not get in, not what was left unticked.
            if showsOnlyMissed {
                guard row.isSelected else { return false }
                if case .success = row.status { return false }
            }
            return words.allSatisfy(row.folded.contains)
        }
        var byKind: [ImportKind: [Line]] = [:]
        for (index, row) in rows.enumerated() where isShown(row) { byKind[row.kind ?? .media, default: []].append(.file(index)) }
        var lines: [Line] = []
        for kind in ImportCoordinator.kindOrder {
            guard let files = byKind[kind] else { continue }
            lines.append(.kind(kind))
            lines += files
        }
        if !unsupported.isEmpty, words.isEmpty, !showsOnlyMissed {
            // Never swallowed: every file that was passed over is listed, with
            // the reason it was.
            lines.append(.notRecognised)
            lines += unsupported.indices.map(Line.unsupported)
        }
        self.lines = lines
        linesSerial += 1
    }

    private func count() {
        var shares: [ImportKind: Share] = [:]
        hasOwnFormat = false
        var bytes = 0
        for row in rows {
            let kind = row.kind ?? .media
            shares[kind, default: Share(kind: kind)].total += 1
            guard row.isSelected else { continue }
            shares[kind]?.selected += 1
            // Media stays where it is and is not read.
            if kind == .bible || kind == .song { bytes += row.bytes }
            if !hasOwnFormat, kind == .song { hasOwnFormat = row.url.pathExtension.lowercased() == TopPresenterFormat.song.fileExtension }
        }
        self.shares = ImportCoordinator.kindOrder.compactMap { shares[$0] }
        // Drawing the slides of one takes about a third of a second.
        let drawn = powerPointUse == .slides ? rows.count { $0.isPowerPoint && $0.isSelected } : 0
        let seconds = LibraryTaskProgress.estimate(bytes: bytes, songs: shares[.song]?.selected ?? 0) + Double(drawn) / 3
        estimate = seconds >= 30 ? seconds : nil
    }

    // MARK: Selection

    func setSelected(_ isSelected: Bool, at index: Int) {
        guard stage == .planning, rows.indices.contains(index) else { return }
        rows[index].isSelected = isSelected
        count()
    }

    func setSelected(_ isSelected: Bool, forKind kind: ImportKind) {
        guard stage == .planning else { return }
        for index in rows.indices where rows[index].kind == kind { rows[index].isSelected = isSelected }
        count()
    }

    // MARK: Running

    /// Hands the job to the app-wide runner. The sheet may be closed: the strip
    /// in the main window carries on, with the same Stop button.
    func run(using runner: LibraryTaskRunner, presentationManager: PresentationManager? = nil) {
        // The sheet walks the folders itself and hands over files, so the
        // importer no longer sees which ones came out of a folder; it used to
        // tag those songs with the folder's name, and through this sheet the
        // tag was lost.
        let selected = selectedRows.map { PendingImportFile(url: $0.url, category: $0.category, id: $0.id, fromFolder: $0.isFromFolder) }
        // Where each row is. The status callback looked every file up by
        // scanning `rows`; one batch of songs reports all its files in a row,
        // so 27 000 files cost 27 000 scans of 27 000 rows on the main thread
        // — the window froze for 140 s as the import finished.
        var position: [PendingImportFile.ID: Int] = [:]
        position.reserveCapacity(rows.count)
        for (index, row) in rows.enumerated() { position[row.id] = index }
        runSerial = runner.startImport(
            files: selected,
            collectionName: songCollectionName,
            keepsCollections: keepsCollections,
            policies: policies,
            presentationManager: presentationManager,
            roots: roots
        ) { [weak self] id, status in
            // The rows do not move while a run is on.
            guard let self, let index = position[id], rows.indices.contains(index), rows[index].id == id else { return }
            arrived.append((index, status))
            if arrived.count == 1 { Task { self.enterArrived() } }
        }
        // Running only if the runner took the job: another one may hold it.
        guard runSerial != nil else { return }
        filterText = ""
        stage = .running
    }

    /// What came in one turn of the main thread, entered together: each row by
    /// itself told the list about it, 1.4 s for 28,620 songs at the end.
    @ObservationIgnored private var arrived: [(index: Int, status: ImportFileStatus)] = []

    private func enterArrived() {
        guard !arrived.isEmpty else { return }
        var all = rows
        for (index, status) in arrived where all.indices.contains(index) { all[index].status = status }
        arrived = []
        rows = all
    }

    /// The runner's serial for the import THIS sheet started; nil when none.
    private(set) var runSerial: Int?

    /// Called by the sheet when the runner reports the job finished.
    func adopt(_ summary: ImportCoordinator.Summary) {
        enterArrived()
        self.summary = summary
        missed = rows.count { row in
            guard row.isSelected else { return false }
            if case .success = row.status { return false }
            return true
        }
        stage = .finished
        // What did not get in is what there is to do something about.
        if missed > 0 { showsOnlyMissed = true } else { arrange() }
    }
}
