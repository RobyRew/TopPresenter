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

    @Environment(\.modelContext) private var context
    @Environment(LibraryTaskRunner.self) private var tasks
    @Environment(SearchIndex.self) private var index
    @State private var filter = ""
    @State private var takesKeyboard = true
    @State private var toDelete: BibleModule?

    var body: some View {
        // As a query it read all of every translation each time a letter was
        // typed here, and once more when one was chosen.
        let all = BibleNavigator.shared.translations(in: context)
        let shown = all.filter { $0.id != without }, groups = groups(of: shown, all)
        VStack(spacing: 0) {
            FilterField(text: $filter, prompt: String(localized: "Filter translations", comment: "Search field"), answersFocusCommand: false,
                        submit: { if let first = groups.first?.translations.first { choose(first.id) } }, takesKeyboard: $takesKeyboard)
                .padding(12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(groups, id: \.code) { group in
                        Text(group.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary).padding(.leading, 10).padding(.top, 10).padding(.bottom, 3)
                        ForEach(group.translations) { row($0) }
                    }
                    if groups.isEmpty { NothingFound { filter = "" }.padding(.top, 24) }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
        .frame(height: most.map { min($0, CGFloat(shown.count) * 44 + 110) })
        .confirmDestructive(String(localized: "Delete Bible Module", comment: "Alert title"), item: $toDelete, name: \.name) { module in
            // As SQL and off the main thread: a translation has 31 000 verses.
            tasks.deleteBibleModules([module], searchIndex: index)
        }
    }

    private func module(_ id: UUID) -> BibleModule? { BibleNavigator.shared.module(id: id, in: context) }

    private func choose(_ id: UUID) { module(id).map(choose) }

    private func groups(of listed: [BibleNavigator.Translation], _ all: [BibleNavigator.Translation]) -> [(code: String, name: String, translations: [BibleNavigator.Translation])] {
        let words = searchTokens(filter)
        let shown = words.isEmpty ? listed : listed.filter { words.allSatisfy($0.words.contains) }
        // The language that is read first, then that of the app, then English,
        // then by name.
        let read = (open ?? without).flatMap { id in all.first { $0.id == id }?.language }
        let own = Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } ?? "en"
        let rank: (String) -> Int = { $0 == read ? 0 : $0 == own ? 1 : $0 == "en" ? 2 : 3 }
        return Dictionary(grouping: shown, by: \.language)
            .map { (code: $0.key, name: BibleLanguageNames.name(for: $0.key), translations: $0.value) }
            .sorted { (rank($0.code), $0.name) < (rank($1.code), $1.name) }
    }

    private func row(_ one: BibleNavigator.Translation) -> some View {
        Button { choose(one.id) } label: {
            ListRow(title: one.name, detail: [one.name == one.shortName ? "" : one.shortName, scope(of: one).label].filter { !$0.isEmpty }.joined(separator: " · "),
                    isOpen: one.id == open) {
                if isEditable { MoreMenu { actions(one.id) } }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { if isEditable { actions(one.id) } }
    }

    private func scope(of one: BibleNavigator.Translation) -> BibleScope {
        BibleScope(id: one.id, added: one.added, isIncomplete: one.isIncomplete, in: context)
    }

    @ViewBuilder private func actions(_ id: UUID) -> some View {
        Button(String(localized: "Export…", comment: "Menu item"), systemImage: "square.and.arrow.up") { if let module = module(id) { BibleExport.ask([module], tasks: tasks) } }
        Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive) { toDelete = module(id) }
            .disabled(tasks.isBusy)
    }
}

/// How much of the Bible a translation has.
struct BibleScope {
    let label: String

    init(_ module: BibleModule) {
        self.init(id: module.id, added: module.importDate, isIncomplete: module.incomplete, in: module.modelContext)
    }

    init(id: UUID, added: Date, isIncomplete: Bool, in context: ModelContext?) {
        let key = "\(id)-\(added.timeIntervalSince1970)"
        if let hit = Self.known[key] { label = hit; return }
        guard let context else { label = ""; return }
        // Counted, not read: 66 books for each row of the list.
        func has(_ first: Int, _ last: Int) -> Bool {
            let books = FetchDescriptor<BibleBook>(predicate: #Predicate { $0.module?.id == id && $0.bookNumber >= first && $0.bookNumber <= last })
            return ((try? context.fetchCount(books)) ?? 0) > 0
        }
        let old = has(.min, 39), new = has(40, 66)
        var label = if has(67, .max) { String(localized: "With deuterocanonical books", comment: "What a translation contains") }
            else if old, new { String(localized: "Whole Bible", comment: "What a translation contains") }
            else if new { String(localized: "New Testament", comment: "Section header") }
            else if old { String(localized: "Old Testament", comment: "Section header") }
            else { "" }
        if isIncomplete { label += (label.isEmpty ? "" : ", ") + String(localized: "incomplete", comment: "What a translation contains — books or chapters are missing") }
        Self.known[key] = label
        self.label = label
    }

    /// Asked for once: whenever the list was opened it was again.
    private static var known: [String: String] = [:]
}
