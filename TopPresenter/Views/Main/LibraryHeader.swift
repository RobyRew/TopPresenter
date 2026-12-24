//
//  LibraryHeader.swift
//  TopPresenter
//
//  The top of every library list: search, then filters, count and list/grid, in
//  the same places in every module. Making, importing and exporting is the "+"
//  menu of the toolbar.
//

import SwiftUI

/// List or grid. The raw values are kept in the settings.
enum LibraryViewMode: String, CaseIterable, Identifiable {
    case list, grid

    var id: String { rawValue }
    var systemImage: String { self == .list ? "list.bullet" : "square.grid.2x2" }
    var label: String {
        self == .list ? String(localized: "Listă", comment: "View mode") : String(localized: "Grilă", comment: "View mode")
    }
}

struct LibraryViewModeToggle: View {
    @Binding var mode: LibraryViewMode

    var body: some View {
        Picker(String(localized: "Mod de afișare", comment: "View mode picker"), selection: $mode) {
            ForEach(LibraryViewMode.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .labelsHidden()
        .fixedSize()
        .help(String(localized: "Listă sau grilă", comment: "Tooltip"))
    }
}

/// A filter that is on or off, in the system's filter-bar style.
struct LibraryChip: View {
    let label: String
    var icon: String?
    var count: Int?
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isActive }, set: { _ in action() })) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).imageScale(.small) }
                Text(label)
                if let count { Text("\(count)").monospacedDigit().foregroundStyle(.secondary) }
            }
        }
        .toggleStyle(.button)
        .buttonStyle(.accessoryBar)
        // Still there to be clicked: how one confirms that a kind has nothing.
        .opacity(count == 0 && !isActive ? 0.5 : 1)
    }
}

/// A filter with a list of its own.
struct LibraryFilterMenu<Items: View>: View {
    let label: String
    let icon: String
    var isActive = false
    @ViewBuilder let items: () -> Items

    var body: some View {
        Menu(content: items) { Label(label, systemImage: icon).labelStyle(.titleAndIcon).lineLimit(1) }
            .menuStyle(.button)
            .buttonStyle(.accessoryBar)
            .foregroundStyle(isActive ? AnyShapeStyle(appAccent) : AnyShapeStyle(.primary))
            .fixedSize()
    }
}

struct LibraryHeader<Filters: View>: View {
    @Binding var query: String
    let placeholder: String
    @Binding var viewMode: LibraryViewMode
    let count: String
    @ViewBuilder var filters: Filters

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                LibrarySearchField(text: $query, placeholder: placeholder)
                LibraryViewModeToggle(mode: $viewMode)
            }
            HStack(spacing: 8) {
                // Scrolls rather than wraps: a header that changes its height
                // makes the list below jump.
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 2) { filters } }
                Text(count).font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
            }
            .frame(minHeight: 22)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

extension LibraryHeader where Filters == EmptyView {
    init(query: Binding<String>, placeholder: String, viewMode: Binding<LibraryViewMode>, count: String) {
        self.init(query: query, placeholder: placeholder, viewMode: viewMode, count: count) { EmptyView() }
    }
}
