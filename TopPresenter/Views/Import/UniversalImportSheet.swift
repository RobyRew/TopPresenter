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
        VStack(spacing: 0) {
            Group {
                switch plan.stage {
                case .empty: ImportDropZone { urls in Task { await plan.load(urls) } }
                case .scanning: scanning
                case .planning, .running, .finished: ImportPlanView(plan: plan)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .motion(Motion.standard, value: plan.stage)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            HStack(spacing: 10) { buttons }.padding(.horizontal, 24).frame(height: 64)
        }
        .frame(width: 760, height: 640)
        .background(Palette.panel)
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
            ProgressView().controlSize(.large)
            Text(String(localized: "Looking through the selection…", comment: "Scanning state")).font(.system(size: 17, weight: .semibold))
            Text(String(localized: "\(plan.found) files found", comment: "Scanning state"))
                .font(.system(size: 13).monospacedDigit()).foregroundStyle(Palette.secondary)
                .contentTransition(.numericText(value: Double(plan.found)))
                .motion(Motion.quick, value: plan.found)
        }
    }

    @ViewBuilder private var buttons: some View {
        switch plan.stage {
        case .finished:
            Button(String(localized: "Copy report", comment: "Button")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(plan.summary?.report ?? "", forType: .string)
            }
            .buttonStyle(.quiet)
            Spacer()
            Button(String(localized: "Done", comment: "Button")) { dismiss() }.buttonStyle(.primary).keyboardShortcut(.defaultAction).alsoEscape { dismiss() }
        case .running:
            // The work belongs to the runner, and the main window shows it.
            Text(String(localized: "It goes on when this is closed.", comment: "Import sheet, while it runs")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            Spacer()
            LibraryTaskStop()
            Button(String(localized: "Close", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
        case .empty, .scanning:
            Spacer()
            Button(String(localized: "Cancel", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
        case .planning:
            Button(String(localized: "Add files…", comment: "Button"), systemImage: "plus") {
                let more = ImportDropZone.browse()
                if !more.isEmpty { Task { await plan.load(plan.roots + more) } }
            }
            .buttonStyle(.quiet)
            Spacer()
            if let estimate = plan.estimate {
                Label(String(localized: "about \(LibraryTaskProgress.formatted(estimate))", comment: "Import sheet — how long it will take"), systemImage: "clock")
                    .font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary)
                    .help(String(localized: "A rough estimate from the total size — the real time depends on the files.", comment: "Tooltip"))
            }
            Button(String(localized: "Cancel", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
            Button(String(localized: "Import (\(plan.selectedCount))", comment: "Button — with how many files")) {
                plan.run(using: tasks, presentationManager: presentationManager)
            }
            .buttonStyle(.primary).keyboardShortcut(.defaultAction)
            .disabled(!plan.canImport || tasks.isBusy)
            .help(tasks.isBusy ? String(localized: "Another library task is still running. Try again when it finishes.", comment: "Alert message") : "")
        }
    }
}

/// The first line of the sheet: what it is about now.
private struct ImportHeading: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 20, weight: .bold)).lineLimit(1)
            Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Choosing

private struct ImportDropZone: View {
    let load: ([URL]) -> Void
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 14) {
                KindIcon(systemImage: "square.and.arrow.down", size: 64)
                VStack(spacing: 6) {
                    Text(isTargeted ? String(localized: "Release to add", comment: "Drop zone title, hovering") : String(localized: "Drop files or folders here", comment: "Drop zone title"))
                        .font(.system(size: 20, weight: .bold))
                    Text(String(localized: "Subfolders are scanned, and nothing is added until you confirm.", comment: "Drop zone subtitle"))
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                Button(String(localized: "Choose…", comment: "Button — files or folders to import")) { take(Self.browse()) }
                    .buttonStyle(.primary).keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isTargeted ? AnyShapeStyle(appAccent.opacity(0.1)) : AnyShapeStyle(Color.primary.opacity(0.03)), in: shape)
            .overlay { shape.edge(isTargeted ? AnyShapeStyle(appAccent) : AnyShapeStyle(Color.primary.opacity(0.2)), style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])) }

            // From `ImportCatalog`, so it is what the classifier accepts.
            VStack(alignment: .leading, spacing: 6) {
                ForEach(ImportKind.allCases) { kind in
                    let formats = ImportCatalog.importable.filter { $0.kind == kind }
                    if !formats.isEmpty {
                        HStack(spacing: 10) {
                            // The signs are of different widths; the words begin under each other.
                            HStack(spacing: 6) {
                                Image(systemName: kind.systemImage).frame(width: 18).accessibilityHidden(true)
                                Text(kind.displayName)
                            }
                            .font(.system(size: 12, weight: .medium)).frame(width: 130, alignment: .leading)
                            Text(formats.map(\.displayName).joined(separator: ", ")).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1).truncationMode(.tail)
                        }
                        .help(formats.map { "\($0.displayName) — " + $0.fileExtensions.map { ".\($0)" }.joined(separator: " ") }.joined(separator: "\n"))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(24)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            take(from: providers)
            return true
        }
        .motion(Motion.quick, value: isTargeted)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.panel, style: .continuous) }

    private func take(_ urls: [URL]) { if !urls.isEmpty { load(urls) } }

    static func browse() -> [URL] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = ImportCatalog.contentTypes()
        panel.message = String(localized: "Select files or folders to import", comment: "Open panel message")
        panel.prompt = String(localized: "Add", comment: "Open panel button")
        return panel.runModal() == .OK ? panel.urls : []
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
            .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 14)

            if !plan.truncations.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(plan.truncations.enumerated()), id: \.offset) { Label($1.message, systemImage: "exclamationmark.triangle") }
                }
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.vertical, 8)
                .background(Palette.warningFill.opacity(0.16))
            }
            Rectangle().fill(Palette.hairline).frame(height: 1)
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
                AnyView(ImportLine(plan: plan, index: index).padding(.horizontal, 14))
            }
            .overlay {
                if plan.lines.isEmpty, !plan.filterText.isEmpty { NothingFound { plan.filterText = "" }.padding(.top, 40) }
            }
        }
    }
}

/// What will happen with each kind that was found.
private struct ImportOptions: View {
    @Bindable var plan: ImportPlanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ImportHeading(title: String(localized: "Import \(plan.rows.count) files", comment: "Title of the import sheet"),
                          text: String(localized: "What cannot be read is at the end of the list, with the reason.", comment: "Import sheet"))
            VStack(spacing: 8) { ForEach(plan.shares) { card($0) } }
            if plan.hasOwnFormat {
                SettingRow(title: String(localized: "Păstrează colecția scrisă în fișier", comment: "Import option"),
                           help: String(localized: "Cântecele exportate din TopPresenter spun din ce colecție sunt. Celelalte merg în colecția aleasă.", comment: "Tooltip")) {
                    Toggle(String(localized: "Păstrează colecția scrisă în fișier", comment: "Import option"), isOn: $plan.keepsCollections).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
            }
            if plan.hasPowerPoint {
                SettingRow(title: String(localized: "PowerPoint files", comment: "Import option"),
                           help: String(localized: "As songs, their words are taken out and shown in your look. As slides, their texts, pictures and look can be changed here. As they are, the file itself is shown and stays where it is.", comment: "Tooltip — what becomes of PowerPoint files")) {
                    Picker(String(localized: "PowerPoint files", comment: "Import option"), selection: $plan.powerPointUse) {
                        Text(ImportKind.song.displayName).tag(ImportPlanModel.PowerPointUse.song)
                        Text(ImportKind.slides.displayName).tag(ImportPlanModel.PowerPointUse.slides)
                        Text(String(localized: "As they are", comment: "Import option — PowerPoint files, shown as they were made")).tag(ImportPlanModel.PowerPointUse.itself)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
            }
            if plan.rows.count > 8 { FilterField(text: $plan.filterText, prompt: String(localized: "Filter files", comment: "Filter prompt")) }
        }
    }

    /// One kind: whether it is taken, where to, and what happens to what the
    /// library has already.
    private func card(_ share: ImportPlanModel.Share) -> some View {
        HStack(spacing: 8) {
            KindIcon(systemImage: share.kind.systemImage, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(share.kind.displayName).font(.system(size: 13, weight: .semibold))
                Text(String(localized: "\(share.selected) of \(share.total)", comment: "Import — files that are ticked, of all files of a kind")).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            Spacer(minLength: 0)
            if share.selected > 0 {
                if share.kind == .song {
                    LabeledContent(String(localized: "Into", comment: "Import — the collection the songs go to")) { ImportCollectionPicker(name: $plan.songCollectionName) }
                }
                LabeledContent(String(localized: "Already here", comment: "Import — what to do with something the library has")) {
                    Picker(String(localized: "Already here", comment: "Import — what to do with something the library has"), selection: policy(for: share.kind)) {
                        ForEach(DuplicatePolicy.allowed(for: share.kind)) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                .fixedSize()
            }
            Toggle(sources: [selection(of: share, wanted: share.total), selection(of: share, wanted: 1)], isOn: \.self) { Text(share.kind.displayName) }
                .toggleStyle(.checkbox).labelsHidden()
        }
        .font(.system(size: 12)).lineLimit(1)
        .padding(.horizontal, 12).frame(height: 52)
        .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).edge(Palette.hairline) }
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
        .labelsHidden().frame(maxWidth: 170)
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
        VStack(alignment: .leading, spacing: 12) {
            ImportHeading(title: String(localized: "Importing…", comment: "Title of the import sheet, while it runs"), text: tasks.progress.statusLine)
            ProgressView(value: tasks.progress.fraction)
            LibraryTaskTiming()
        }
    }
}

private struct ImportResultStrip: View {
    @Bindable var plan: ImportPlanModel

    /// Under "Imported" stood "12 already in the library".
    private var isNothingNew: Bool { plan.summary.map { $0.imported + $0.merged + $0.replaced == 0 && !$0.wasCancelled } ?? false }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: plan.missed == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 26)).foregroundStyle(plan.missed == 0 ? Palette.ink : Palette.warning)
            ImportHeading(title: plan.missed == 0 ? (isNothingNew ? String(localized: "Nothing new", comment: "Title of the import sheet, at the end — all of it was there already")
                                                     : String(localized: "Imported", comment: "Title of the import sheet, at the end"))
                          : String(localized: "\(plan.missed) files were not imported in full", comment: "Title of the import sheet, at the end"), text: plan.summary?.headline ?? "")
                .textSelection(.enabled)
            if plan.missed > 0 {
                FilterChip(title: String(localized: "Only these", comment: "Filter — files that were not imported"), count: plan.missed, isOn: plan.showsOnlyMissed) { plan.showsOnlyMissed.toggle() }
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
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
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
            Text(name).font(.system(size: 13)).truncationMode(.middle)
            if !detail.isEmpty {
                Text(detail).font(.system(size: 11)).foregroundStyle(isError ? AnyShapeStyle(.red) : AnyShapeStyle(Palette.secondary)).truncationMode(.tail)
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
        case .failed: Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.warning)
        case .pending: Image(systemName: isChosen ? "circle" : "minus").foregroundStyle(.secondary)
        }
    }
}
