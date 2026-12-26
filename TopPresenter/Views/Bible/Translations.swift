//
//  Translations.swift
//  TopPresenter
//
//  The Bibles of the library by language, with a field to find one: under the
//  title of a chapter, for comparing, and before the first one is opened.
//

import SwiftData
import SwiftUI

/// The open translation, as a button under the title of the chapter.
struct TranslationButton: View {
    @Environment(LibraryManager.self) private var library
    @State private var isOpen = false

    var body: some View {
        Button { isOpen.toggle() } label: {
            HStack(spacing: 5) {
                // The whole name is under the title of the window.
                Text(library.selectedBibleModule?.shortName ?? "").lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .fixedSize()
        }
        .buttonStyle(.quiet)
        .help([library.selectedBibleModule?.name ?? "", String(localized: "Another translation", comment: "Tooltip")].joined(separator: "\n"))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            TranslationList(open: library.selectedBibleModule?.id, isEditable: true, most: 520) {
                library.selectModule($0)
                isOpen = false
            }
            .frame(width: 360)
        }
    }
}

struct TranslationList: View {
    var open: UUID?
    /// One that is not among them: the one that is compared.
    var without: UUID?
    /// With export and delete on each row.
    var isEditable = false
    /// As high as its rows, up to this; nil: as high as there is room.
    var most: CGFloat?
    let choose: (BibleModule) -> Void

    @Query(sort: \BibleModule.name) private var all: [BibleModule]
    @Environment(LibraryTaskRunner.self) private var tasks
    @Environment(SearchIndex.self) private var index
    @State private var filter = ""
    @State private var takesKeyboard = true
    @State private var toDelete: BibleModule?

    var body: some View {
        let groups = groups
        VStack(spacing: 0) {
            FilterField(text: $filter, prompt: String(localized: "Filter translations", comment: "Search field"), answersFocusCommand: false,
                        submit: { if let first = groups.first?.modules.first { choose(first) } }, takesKeyboard: $takesKeyboard)
                .padding(12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(groups, id: \.code) { group in
                        Text(group.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary).padding(.leading, 10).padding(.top, 10).padding(.bottom, 3)
                        ForEach(group.modules) { row($0) }
                    }
                    if groups.isEmpty { NothingFound { filter = "" }.padding(.top, 24) }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
        .frame(height: most.map { min($0, CGFloat(modules.count) * 44 + 110) })
        .confirmDestructive(String(localized: "Delete Bible Module", comment: "Alert title"), item: $toDelete, name: \.name) { module in
            // As SQL and off the main thread: a translation has 31 000 verses.
            tasks.deleteBibleModules([module], searchIndex: index)
        }
    }

    private var modules: [BibleModule] { without == nil ? all : all.filter { $0.id != without } }

    private var groups: [(code: String, name: String, modules: [BibleModule])] {
        let words = searchTokens(filter)
        let shown = words.isEmpty ? modules : modules.filter { module in
            let text = searchFold("\(module.name) \(module.abbreviation) \(BibleLanguageNames.name(for: module.language))")
            return words.allSatisfy(text.contains)
        }
        // The language of the app first, then English, then by name.
        let own = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
        let rank: (String) -> Int = { $0 == own ? 0 : $0 == "en" ? 1 : 2 }
        return Dictionary(grouping: shown, by: \.language)
            .map { (code: $0.key, name: BibleLanguageNames.name(for: $0.key), modules: $0.value) }
            .sorted { (rank($0.code), $0.name) < (rank($1.code), $1.name) }
    }

    private func row(_ module: BibleModule) -> some View {
        Button { choose(module) } label: {
            ListRow(title: module.name, detail: [module.name == module.shortName ? "" : module.shortName, BibleScope(module).label].filter { !$0.isEmpty }.joined(separator: " · "),
                    isOpen: module.id == open) {
                if isEditable { MoreMenu { actions(module) } }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { if isEditable { actions(module) } }
    }

    @ViewBuilder private func actions(_ module: BibleModule) -> some View {
        Button(String(localized: "Export…", comment: "Menu item"), systemImage: "square.and.arrow.up") { BibleExport.ask([module], tasks: tasks) }
        Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive) { toDelete = module }
            .disabled(tasks.isBusy)
    }
}

/// How much of the Bible a translation has.
struct BibleScope {
    let label: String

    init(_ module: BibleModule) {
        let key = "\(module.id)-\(module.importDate.timeIntervalSince1970)"
        if let hit = Self.known[key] { label = hit; return }
        let numbers = module.books.map(\.bookNumber)
        let old = numbers.contains { $0 <= 39 }, new = numbers.contains { (40...66).contains($0) }
        var label = if numbers.contains(where: { $0 > 66 }) { String(localized: "With deuterocanonical books", comment: "What a translation contains") }
            else if old, new { String(localized: "Whole Bible", comment: "What a translation contains") }
            else if new { String(localized: "New Testament", comment: "Section header") }
            else if old { String(localized: "Old Testament", comment: "Section header") }
            else { "" }
        if module.incomplete { label += (label.isEmpty ? "" : ", ") + String(localized: "incomplete", comment: "What a translation contains — books or chapters are missing") }
        Self.known[key] = label
        self.label = label
    }

    /// Read off the books once: 70 translations of 66 books each were loaded
    /// again whenever the list was opened.
    private static var known: [String: String] = [:]
}
