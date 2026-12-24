//
//  BibleExportSheet.swift
//  TopPresenter
//
//  Which translations to export, and where to.
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct BibleExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryManager.self) private var library
    @Environment(LibraryTaskRunner.self) private var tasks
    @Query(sort: \BibleModule.name) private var modules: [BibleModule]

    @State private var chosen: Set<UUID> = []
    @State private var filter = ""

    private var shown: [BibleModule] {
        let words = searchTokens(filter)
        guard !words.isEmpty else { return modules }
        return modules.filter { module in
            let text = searchFold("\(module.name) \(module.abbreviation) \(BibleLanguageNames.name(for: module.language))")
            return words.allSatisfy(text.contains)
        }
    }

    var body: some View {
        let shown = shown
        SheetFrame(title: String(localized: "Export Bibles", comment: "Sheet title")) {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    FilterField(text: $filter, prompt: String(localized: "Filter translations", comment: "Search field"), answersFocusCommand: false)
                    Toggle(sources: shown.map(isChosen), isOn: \.self) { Text(String(localized: "Toate", comment: "Checkbox — every one in the list")) }
                        .toggleStyle(.checkbox).fixedSize().disabled(shown.isEmpty)
                }
                .padding(.horizontal, 24).padding(.vertical, 12)
                if modules.isEmpty {
                    EmptyStage(title: String(localized: "No Bible yet", comment: "Empty state title"),
                               text: String(localized: "No Bible modules available. Import a module first.", comment: "Export warning"), systemImage: "book.closed")
                } else if shown.isEmpty {
                    NothingFound { filter = "" }
                } else {
                    ScrollView { LazyVStack(spacing: 0) { ForEach(shown) { row($0) } }.padding(.horizontal, 14).padding(.bottom, 12) }
                }
            }
        } buttons: {
            Button(String(localized: "Cancel", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
            Button(String(localized: "Export (\(chosen.count))", comment: "Button")) {
                if BibleExport.ask(modules.filter { chosen.contains($0.id) }, tasks: tasks) { dismiss() }
            }
            .buttonStyle(.primary).keyboardShortcut(.defaultAction)
            .disabled(chosen.isEmpty)
        }
        .onAppear { if let current = library.selectedBibleModule { chosen = [current.id] } }
    }

    private func row(_ module: BibleModule) -> some View {
        Toggle(isOn: isChosen(module)) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(module.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text("\(BibleLanguageNames.name(for: module.language)) · \(module.shortName)").font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(BibleScope(module).label).font(.system(size: 11)).foregroundStyle(Palette.secondary)
            }
            .padding(.leading, 6)
            .contentShape(.rect)
        }
        .toggleStyle(.checkbox)
        .padding(.horizontal, 10)
        .frame(height: 44)
    }

    private func isChosen(_ module: BibleModule) -> Binding<Bool> {
        Binding(get: { chosen.contains(module.id) },
                set: { if $0 { chosen.insert(module.id) } else { chosen.remove(module.id) } })
    }
}

enum BibleExport {
    /// One goes to a file the operator names, several to a folder. The task
    /// strip shows the work. False when nothing was started.
    @discardableResult
    static func ask(_ modules: [BibleModule], tasks: LibraryTaskRunner) -> Bool {
        guard let first = modules.first else { return false }
        let isStarted: Bool
        if modules.count == 1 {
            guard let (folder, name) = file(for: first) else { return false }
            isStarted = tasks.exportBibleModules(modules, to: folder, named: name)
        } else {
            guard let (folder, taken) = ExportFolder.ask(
                String(localized: "Choose a folder to save exported modules", comment: "Panel message"),
                making: { modules.map(ExportNaming.filename) }) else { return false }
            isStarted = tasks.exportBibleModules(modules, to: folder, taken: taken)
        }
        if !isStarted { AppNotices.shared.busy() }
        return isStarted
    }

    private static func file(for module: BibleModule) -> (folder: URL, name: String)? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: TopPresenterFormat.bible.fileExtension) ?? .json]
        panel.nameFieldStringValue = ExportNaming.filename(for: module)
        panel.message = String(localized: "Choose where to save the exported Bible module", comment: "Save panel message")
        panel.prompt = String(localized: "Export", comment: "Save panel button")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return (url.deletingLastPathComponent(), url.lastPathComponent)
    }
}
