//
//  SongbookChooser.swift
//  TopPresenter
//
//  The songbooks a song is in.
//

import SwiftData
import SwiftUI

/// The songbook of a version: a button that opens a searchable list.
///
/// This was a menu `Picker` over every songbook in the library. A menu is
/// built whole — one item per book — and rebuilt on each layout pass of the
/// sheet. A library made from scraped albums holds a book per album: with
/// 27 702 songs loaded, opening the editor took 47 s, clicking into a verse
/// 13 s and saving 23 s, all of it inside `AppKitMenuCore`. The list here is
/// built when the popover opens and only for the rows in view.
struct SongbookChooser: View {
    @Binding var selection: String
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 4) {
                Text(selection.isEmpty ? String(localized: "Fără carte", comment: "Option") : selection).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary)
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            SongbookList(selection: $selection, isOpen: $isOpen)
        }
    }
}

/// The popover's content. The books are read HERE, so the editor pays for
/// them when the list is opened and not on every redraw.
struct SongbookList: View {
    @Binding var selection: String
    @Binding var isOpen: Bool
    /// A name that is not there can be chosen, and none at all.
    var makesNew = true
    @Environment(\.modelContext) private var modelContext
    @State private var names: [String] = []
    @State private var filter = ""
    @State private var takesKeyboard = true

    private var shown: [String] {
        let needle = searchFold(filter.trimmingCharacters(in: .whitespaces))
        return needle.isEmpty ? names : names.filter { searchFold($0).contains(needle) }
    }

    var body: some View {
        let shown = shown, typed = filter.trimmingCharacters(in: .whitespaces)
        VStack(spacing: 0) {
            FilterField(text: $filter, prompt: makesNew ? String(localized: "Caută sau scrie o carte nouă…", comment: "Search field — songbooks") : String(localized: "Filter songbooks", comment: "Search field"),
                        answersFocusCommand: false, takesKeyboard: $takesKeyboard)
                .padding(10)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // The book itself is made when the song is saved.
                    if makesNew, !typed.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(typed) == .orderedSame }) {
                        row(typed, label: String(localized: "Carte nouă: \(typed)", comment: "Row — makes the songbook that was typed"), systemImage: "plus")
                    }
                    if makesNew, typed.isEmpty { row("", label: String(localized: "Fără carte", comment: "Option")) }
                    ForEach(shown, id: \.self) { name in DeferredRow { row(name, label: name) } }
                }
                .padding(.vertical, 4)
            }
        }
        .frame(width: 320, height: 360)
        .task {
            var found = await Self.names(in: modelContext.container)
            // A version can carry a book name the table has no row for (the
            // importers write the name on every version and a row only for
            // the original one). Without its own row it could not be picked
            // again once another book had been chosen.
            if !selection.isEmpty,
               !found.contains(where: { $0.caseInsensitiveCompare(selection) == .orderedSame }) {
                found.insert(selection, at: 0)
            }
            names = found
        }
    }

    /// Names only, distinct, in name order. Beside the main thread: a library of
    /// scraped albums has 2,000 of them.
    @concurrent private static func names(in container: ModelContainer) async -> [String] {
        var d = FetchDescriptor<Songbook>(sortBy: [SortDescriptor(\.name)])
        d.propertiesToFetch = [\.name]
        var seen = Set<String>()
        return ((try? ModelContext(container).fetch(d)) ?? []).map(\.name).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func row(_ name: String, label: String, systemImage: String = "checkmark") -> some View {
        Button {
            selection = name
            isOpen = false
        } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .imageScale(.small)
                    .opacity(name == selection || systemImage != "checkmark" ? 1 : 0)
                Text(label).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
