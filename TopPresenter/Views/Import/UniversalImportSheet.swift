//
//  UniversalImportSheet.swift
//  TopPresenter
//
//  The one import interface: one file, many files, folders, folders of folders,
//  any mix of kinds. It says what it is going to do before it does it.
//

import os
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct UniversalImportSheet: View {
    /// Files the sheet was opened with (a drop, or a picked selection).
    var initialURLs: [URL] = []
    /// Opened from one library: what is TICKED, never what the sheet looks like.
    var preselectedKinds: Set<ImportKind> = []

    @Environment(\.dismiss) private var dismiss
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(LibraryTaskRunner.self) private var tasks
    @State private var plan = ImportPlanModel()

    var body: some View {
        NavigationStack {
            Group {
                switch plan.stage {
                case .empty: ImportDropZone { urls in Task { await plan.load(urls) } }
                case .scanning: scanning
                case .planning, .running, .finished: ImportPlanView(plan: plan)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .motion(Motion.standard, value: plan.stage)
            .navigationTitle(String(localized: "Import", comment: "Sheet title"))
            .toolbar { buttons }
        }
        .frame(width: 720, height: 560)
        .background(ClickOutsideDismiss { dismiss() })
        .task {
            plan.preselectedKinds = preselectedKinds
            if !initialURLs.isEmpty { await plan.load(initialURLs) }
        }
        .onDisappear { plan.cancelScan() }
        // Not when the runner stops being busy: a session, a theme or a deck is
        // imported before the window is drawn again, and that change was never
        // seen. Only the summary of the import this sheet started: any job
        // ending used to be adopted, so a sheet still being planned jumped to
        // "finished" with another import's headline.
        .onChange(of: tasks.lastSummarySerial) { _, serial in
            if plan.stage == .running, serial == plan.runSerial, let summary = tasks.lastSummary { plan.adopt(summary) }
        }
    }

    private var scanning: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(String(localized: "Looking through the selection…", comment: "Scanning state"))
            Text(String(localized: "\(plan.found) files found", comment: "Scanning state"))
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                .contentTransition(.numericText(value: Double(plan.found)))
                .motion(Motion.quick, value: plan.found)
        }
    }

    @ToolbarContentBuilder private var buttons: some ToolbarContent {
        switch plan.stage {
        case .finished:
            ToolbarItem(placement: .confirmationAction) { Button(String(localized: "Done", comment: "Button")) { dismiss() } }
        case .running:
            // The work belongs to the runner, and the main window shows it.
            ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Close", comment: "Button")) { dismiss() } }
        case .empty, .scanning:
            ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel", comment: "Button")) { dismiss() } }
        case .planning:
            ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel", comment: "Button")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(String(localized: "Import (\(plan.selectedCount))", comment: "Button — with how many files")) {
                    plan.run(using: tasks, presentationManager: presentationManager)
                }
                .disabled(!plan.canImport || tasks.isBusy)
                .help(tasks.isBusy ? String(localized: "Another library task is still running. Try again when it finishes.", comment: "Alert message") : "")
            }
        }
    }
}

// MARK: - Choosing

private struct ImportDropZone: View {
    let take: ([URL]) -> Void
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 12) {
                Image(systemName: isTargeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(isTargeted ? appAccent : .secondary)
                    .contentTransition(.symbolEffect(.replace))
                Text(isTargeted ? String(localized: "Release to add", comment: "Drop zone title, hovering")
                                : String(localized: "Drop files or folders here", comment: "Drop zone title"))
                    .font(.title2.weight(.medium))
                Text(String(localized: "Subfolders are scanned, and nothing is added until you confirm.", comment: "Drop zone subtitle"))
                    .foregroundStyle(.secondary)
                Button(String(localized: "Choose…", comment: "Button — files or folders to import"), action: browse)
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                    .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isTargeted ? AnyShapeStyle(appAccent.opacity(0.08)) : AnyShapeStyle(.quaternary.opacity(0.4)), in: shape)
            .overlay { shape.strokeBorder(isTargeted ? AnyShapeStyle(appAccent) : AnyShapeStyle(.separator), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])) }

            // From `ImportCatalog`, so it is what the classifier accepts.
            HStack(spacing: 0) {
                ForEach(ImportKind.allCases) { kind in
                    let formats = ImportCatalog.importable.filter { $0.kind == kind }
                    if !formats.isEmpty {
                        Label(kind.displayName, systemImage: kind.systemImage)
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .help(formats.map { "\($0.displayName) — " + $0.fileExtensions.map { ".\($0)" }.joined(separator: " ") }.joined(separator: "\n"))
                    }
                }
            }
        }
        .padding(16)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            take(from: providers)
            return true
        }
        .motion(Motion.quick, value: isTargeted)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.floating, style: .continuous) }

    private func browse() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = ImportCatalog.contentTypes()
        panel.message = String(localized: "Select files or folders to import", comment: "Open panel message")
        panel.prompt = String(localized: "Add", comment: "Open panel button")
        if panel.runModal() == .OK { take(panel.urls) }
    }

    /// Provider callbacks arrive on arbitrary threads, so they are collected
    /// behind a lock and handed over once, on the main actor.
    private func take(from providers: [NSItemProvider]) {
        let group = DispatchGroup()
        let collected = OSAllocatedUnfairLock(initialState: [URL]())
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url { collected.withLock { $0.append(url) } }
                group.leave()
            }
        }
        group.notify(queue: .main) { take(collected.withLock { $0 }) }
    }
}

// MARK: - What will be, is and was imported

private struct ImportPlanView: View {
    @Bindable var plan: ImportPlanModel

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch plan.stage {
                case .running: ImportProgressStrip()
                case .finished: ImportResultStrip(plan: plan)
                default: ImportOptions(plan: plan)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)

            if !plan.truncations.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(plan.truncations.enumerated()), id: \.offset) { Label($1.message, systemImage: "exclamationmark.triangle") }
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(.yellow.opacity(0.12))
            }
            Divider()
            // The table of the song library: a folder can hold 28 000 files.
            VirtualList(
                count: plan.lines.count, serial: plan.linesSerial, id: { $0 },
                isHeader: { index in
                    switch plan.lines[index] {
                    case .kind, .notRecognised: true
                    case .file, .unsupported: false
                    }
                },
                indexOf: { $0 }, rowHeight: 38, headerHeight: 24, topSerial: plan.linesSerial
            ) { index, _ in
                AnyView(ImportLine(plan: plan, index: index))
            }
            .overlay {
                if plan.lines.isEmpty, !plan.filterText.isEmpty { ContentUnavailableView.search(text: plan.filterText) }
            }
        }
    }
}

/// What will happen with each kind that was found.
private struct ImportOptions: View {
    @Bindable var plan: ImportPlanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(plan.shares) { share in
                    GridRow {
                        Toggle(sources: [selection(of: share, wanted: share.total), selection(of: share, wanted: 1)], isOn: \.self) {
                            Label(share.kind.displayName, systemImage: share.kind.systemImage)
                        }
                        .toggleStyle(.checkbox)
                        Text(String(localized: "\(share.selected) of \(share.total)", comment: "Import — files that are ticked, of all files of a kind"))
                            .monospacedDigit().foregroundStyle(.secondary)
                        if share.kind == .song {
                            ImportCollectionPicker(name: $plan.songCollectionName)
                        } else {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                        Picker(String(localized: "Dacă există deja:", comment: "Import — what to do with something the library has"), selection: policy(for: share.kind)) {
                            ForEach(DuplicatePolicy.allowed(for: share.kind)) { Text($0.displayName).tag($0) }
                        }
                        .fixedSize()
                        .gridColumnAlignment(.trailing)
                        .disabled(share.selected == 0)
                    }
                }
            }
            if plan.hasOwnFormat {
                Toggle(String(localized: "Păstrează colecția scrisă în fișier", comment: "Import option"), isOn: $plan.keepsCollections)
                    .toggleStyle(.checkbox)
                    .help(String(localized: "Cântecele exportate din TopPresenter spun din ce colecție sunt. Celelalte merg în colecția aleasă.", comment: "Tooltip"))
            }
            if plan.rows.count > 8 {
                LibrarySearchField(text: $plan.filterText, placeholder: String(localized: "Filter files", comment: "Filter prompt"))
            }
        }
    }

    /// On when at least `wanted` files are ticked: with all of them and with
    /// one of them as the two sources, the box shows a dash in between.
    private func selection(of share: ImportPlanModel.Share, wanted: Int) -> Binding<Bool> {
        Binding(get: { share.selected >= wanted }, set: { plan.setSelected($0, forKind: share.kind) })
    }

    private func policy(for kind: ImportKind) -> Binding<DuplicatePolicy> {
        Binding(get: { plan.policies[kind] ?? DuplicatePolicy.batchDefault(for: kind) }, set: { plan.policies[kind] = $0 })
    }
}

/// The collection the songs go to: one the library has, or a new one.
private struct ImportCollectionPicker: View {
    @Binding var name: String
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]
    @State private var isNaming = false
    @State private var newName = ""

    private static let new = "\u{0}new"

    var body: some View {
        Picker(String(localized: "În colecția:", comment: "Field label"), selection: Binding(get: { name }, set: { choose($0) })) {
            if !collections.contains(where: { $0.name == name }) { Text(name).tag(name) }
            ForEach(collections) { Text($0.name).tag($0.name) }
            Divider()
            Text(String(localized: "Colecție nouă…", comment: "Menu")).tag(Self.new)
        }
        .frame(maxWidth: 260)
        .alert(String(localized: "Colecție nouă", comment: "Alert title"), isPresented: $isNaming) {
            TextField(String(localized: "Nume colecție", comment: "Field placeholder"), text: $newName)
            Button(String(localized: "Create", comment: "Button")) {
                let wanted = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !wanted.isEmpty { name = wanted }
            }
            Button(String(localized: "Cancel", comment: "Button"), role: .cancel) {}
        }
    }

    private func choose(_ choice: String) {
        guard choice == Self.new else { return name = choice }
        newName = ""
        isNaming = true
    }
}

private struct ImportProgressStrip: View {
    @Environment(LibraryTaskRunner.self) private var tasks

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tasks.progress.statusLine).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                LibraryTaskTiming()
                LibraryTaskStop()
            }
            ProgressView(value: tasks.progress.fraction)
        }
    }
}

private struct ImportResultStrip: View {
    @Bindable var plan: ImportPlanModel

    var body: some View {
        HStack(spacing: 10) {
            Label(plan.summary?.headline ?? "", systemImage: plan.missed == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(plan.missed == 0 ? AnyShapeStyle(.green) : AnyShapeStyle(.orange), AnyShapeStyle(.primary))
                .font(.headline)
                .textSelection(.enabled)
            Spacer(minLength: 12)
            if plan.missed > 0 {
                Toggle(String(localized: "Only what is missing (\(plan.missed))", comment: "Filter — files that were not imported"), isOn: $plan.showsOnlyMissed)
                    .toggleStyle(.checkbox)
            }
            Button(String(localized: "Copy report", comment: "Button")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(plan.summary?.report ?? "", forType: .string)
            }
        }
    }
}

// MARK: - One line of the list

private struct ImportLine: View {
    let plan: ImportPlanModel
    let index: Int

    var body: some View {
        if index < plan.lines.count {
            switch plan.lines[index] {
            case .kind(let kind):
                header(kind.displayName, symbol: kind.systemImage)
            case .notRecognised:
                header(String(localized: "Not recognised (\(plan.unsupported.count))", comment: "Section"), symbol: "questionmark.folder")
            case .file(let row):
                file(plan.rows[row], at: row)
            case .unsupported(let item):
                names(plan.unsupported[item].fileName, plan.unsupported[item].reason)
                    .padding(.leading, 24)
            }
        }
    }

    private func header(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
    }

    @ViewBuilder private func file(_ row: ImportPlanModel.Row, at position: Int) -> some View {
        if plan.stage == .planning {
            Toggle(isOn: Binding(get: { row.isSelected }, set: { plan.setSelected($0, at: position) })) {
                names(row.fileName, row.duplicateOf.map { String(localized: "identical to \($0)", comment: "Duplicate row note") } ?? folder(of: row))
                    .padding(.leading, 4)
            }
            .toggleStyle(.checkbox)
            .padding(.horizontal, 6)
        } else {
            HStack(spacing: 8) {
                ImportStatusMark(status: row.status, isChosen: row.isSelected).frame(width: 16)
                names(row.fileName, detail(of: row), isError: { if case .failed = row.status { true } else { false } }())
            }
            .padding(.horizontal, 6)
            .opacity(row.isSelected ? 1 : 0.5)
        }
    }

    private func names(_ name: String, _ detail: String, isError: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).truncationMode(.middle)
            if !detail.isEmpty {
                Text(detail).font(.caption).foregroundStyle(isError ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).truncationMode(.tail)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .help(isError ? detail : "")
    }

    private func folder(of row: ImportPlanModel.Row) -> String { row.url.deletingLastPathComponent().lastPathComponent }

    private func detail(of row: ImportPlanModel.Row) -> String {
        switch row.status {
        case .failed(let reason): return "\(folder(of: row)) · \(reason)"
        case .success(let message) where message != row.fileName: return message
        case .success, .importing: return folder(of: row)
        case .pending:
            if !row.isSelected { return String(localized: "not chosen", comment: "Import — a file that was not ticked") }
            return plan.stage == .finished ? String(localized: "not reached", comment: "Import — a file the import did not get to") : folder(of: row)
        }
    }
}

private struct ImportStatusMark: View {
    let status: ImportFileStatus
    let isChosen: Bool

    var body: some View {
        switch status {
        case .importing: ProgressView().controlSize(.mini)
        case .success: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .pending: Image(systemName: isChosen ? "circle" : "minus").foregroundStyle(.secondary)
        }
    }
}
