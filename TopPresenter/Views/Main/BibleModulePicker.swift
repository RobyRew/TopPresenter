//
//  BibleModulePicker.swift
//  TopPresenter
//
//  Which translation the Bible module shows, by language; and what can be done
//  with one: export it, delete it.
//

import SwiftData
import SwiftUI

struct BibleModulePicker: View {
    @Environment(LibraryManager.self) private var library
    @Environment(LibraryTaskRunner.self) private var tasks
    @Environment(SearchIndex.self) private var index
    @Query(sort: \BibleModule.name) private var modules: [BibleModule]
    @State private var isOpen = false
    @State private var filter = ""
    @State private var toDelete: BibleModule?

    var body: some View {
        // All of them again, not the ones last searched for.
        Button { filter = ""; isOpen.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "books.vertical")
                Text(library.selectedBibleModule?.shortName ?? String(localized: "Select Module", comment: "Picker placeholder")).lineLimit(1)
                Image(systemName: "chevron.down").imageScale(.small).foregroundStyle(.secondary)
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { list }
        .confirmDestructive(String(localized: "Delete Bible Module", comment: "Alert title"), item: $toDelete, name: \.name) { module in
            // As SQL and off the main thread: a translation has 31 000 verses.
            tasks.deleteBibleModules([module], searchIndex: index)
        }
    }

    private var groups: [(code: String, name: String, modules: [BibleModule])] {
        let words = searchTokens(filter)
        let shown = words.isEmpty ? modules : modules.filter { module in
            let text = searchFold("\(module.name) \(module.abbreviation) \(BibleLanguageNames.name(for: module.language))")
            return words.allSatisfy(text.contains)
        }
        // Romanian and English first, then by name.
        let rank: (String) -> Int = { $0 == "ro" ? 0 : ($0 == "en" ? 1 : 2) }
        return Dictionary(grouping: shown, by: \.language)
            .map { (code: $0.key, name: BibleLanguageNames.name(for: $0.key), modules: $0.value) }
            .sorted { (rank($0.code), $0.name) < (rank($1.code), $1.name) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            LibrarySearchField(text: $filter, placeholder: String(localized: "Caută o traducere…", comment: "Search field"), answersFocusCommand: false)
                .padding(8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(groups, id: \.code) { group in
                        Section {
                            ForEach(group.modules) { row($0) }
                        } header: {
                            Text(group.name)
                                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12).padding(.vertical, 4)
                                .background(.regularMaterial)
                        }
                    }
                }
            }
        }
        .frame(width: 330, height: min(480, CGFloat(modules.count) * 40 + 110))
    }

    private func row(_ module: BibleModule) -> some View {
        HStack(spacing: 4) {
            Button {
                library.selectModule(module)
                isOpen = false
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.caption.weight(.semibold))
                        .opacity(library.selectedBibleModule?.id == module.id ? 1 : 0)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(module.shortName).font(.callout.weight(.medium))
                        if module.name != module.shortName { Text(module.name).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 8)
                    BibleScopeBadge(module: module)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { actions(module) } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(String(localized: "Acțiuni", comment: "Menu of a row"))
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .contextMenu { actions(module) }
    }

    @ViewBuilder private func actions(_ module: BibleModule) -> some View {
        Button(String(localized: "Export Bible Module...", comment: "Menu item"), systemImage: "square.and.arrow.up") {
            isOpen = false
            BibleExport.ask([module], tasks: tasks)
        }
        Button(String(localized: "Delete Bible Module", comment: "Alert title"), systemImage: "trash", role: .destructive) {
            isOpen = false
            toDelete = module
        }
        .disabled(tasks.isBusy)
    }
}

/// Which books a translation has.
struct BibleScopeBadge: View {
    let module: BibleModule

    var body: some View {
        let scope = Self.scope(of: module)
        Badge(module.incomplete ? "\(scope.label) ·" : scope.label, tint: scope.color)
            .help(module.incomplete ? String(localized: "Unele cărți sau capitole lipsesc din această traducere", comment: "Tooltip") : "")
    }

    /// Read off the books once: 70 translations of 66 books each were loaded
    /// again whenever the list was opened.
    private static var known: [String: (label: String, color: Color)] = [:]

    private static func scope(of module: BibleModule) -> (label: String, color: Color) {
        let key = "\(module.id)-\(module.importDate.timeIntervalSince1970)"
        if let hit = known[key] { return hit }
        let numbers = module.books.map(\.bookNumber)
        let old = numbers.contains { $0 <= 39 }, new = numbers.contains { (40...66).contains($0) }
        let scope: (String, Color) = if numbers.contains(where: { $0 > 66 }) { (String(localized: "Orthodox", comment: "Canon badge"), .purple) }
            else if old, new { (String(localized: "Full", comment: "Canon badge"), .green) }
            else if new { (String(localized: "NT", comment: "Canon badge"), .blue) }
            else if old { (String(localized: "OT", comment: "Canon badge"), .orange) }
            else { ("—", .secondary) }
        known[key] = scope
        return scope
    }
}
