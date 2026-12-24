//
//  SongOrder.swift
//  TopPresenter
//
//  The parts of a song in the order they are sung, a chorus as often as it is.
//

import SwiftUI

struct SongOrder: View {
    let session: SongEditSession
    let version: SongVersion

    private struct Step: Identifiable { let id = UUID(); let key: String }
    @State private var steps: [Step] = []
    @State private var hovered: UUID?

    var body: some View {
        let names = version.partNames
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(String(localized: "Order", comment: "Heading — in which order the parts are sung")).font(.system(size: 13, weight: .semibold))
                Spacer()
                MoreMenu {
                    Button(String(localized: "O dată fiecare", comment: "Button — each section once, in the order they are listed")) { load(version.sortedSections.map(\.sectionKey)) }
                        .disabled(steps.map(\.key) == version.sortedSections.map(\.sectionKey))
                }
            }
            .padding(.leading, 16).padding(.trailing, 7)
            .frame(height: 44)
            List {
                ForEach(steps) { step in row(step, name: names[step.key] ?? step.key) }
                    .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
                Menu {
                    ForEach(version.sortedSections) { section in
                        Button(names[section.sectionKey] ?? section.label) { steps.append(Step(key: section.sectionKey)) }
                    }
                } label: {
                    Label(String(localized: "Add to the order", comment: "Menu — a part of the song, once more"), systemImage: "plus").font(.system(size: 12, weight: .medium))
                }
                .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden)
                .listRowInsets(EdgeInsets(top: 2, leading: 10, bottom: 2, trailing: 10)).listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
        }
        .background(Palette.panel)
        .onAppear { load(version.playOrder) }
        // Not when it is only shown: an imported order that lists every part
        // once would be stored in another form, as a change nobody made.
        .onChange(of: steps.map(\.key)) { _, keys in if !keys.isEmpty, keys != version.playOrder { version.playOrder = keys } }
        // A part was added, copied, moved or removed.
        .onChange(of: version.playOrder) { _, keys in if keys != steps.map(\.key) { load(keys) } }
    }

    private func load(_ keys: [String]) { steps = keys.map { Step(key: $0) } }

    private func row(_ step: Step, name: String) -> some View {
        let section = version.sections.first { $0.sectionKey == step.key }
        let isOpen = section != nil && section?.id == session.section?.id
        return HStack(spacing: 8) {
            Capsule().fill(songTypeColor(section?.type ?? "")).frame(width: 4, height: 14)
            Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Spacer(minLength: 0)
            if hovered == step.id, steps.count > 1 {
                Button(String(localized: "Scoate din ordine", comment: "Tooltip — of a step in the play order"), systemImage: "minus.circle") { steps.removeAll { $0.id == step.id } }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Palette.secondary)
                    .help(String(localized: "Scoate din ordine", comment: "Tooltip — of a step in the play order"))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(isOpen ? Palette.chosen : hovered == step.id ? Palette.hover : .clear, in: .rect(cornerRadius: Corner.control, style: .continuous))
        .contentShape(.rect)
        .onHover { hovered = $0 ? step.id : hovered == step.id ? nil : hovered }
        .onTapGesture { session.sectionID = section?.id }
        .contextMenu {
            Button(String(localized: "Once more", comment: "Menu — a part of the song is sung again"), systemImage: "plus") {
                if let place = steps.firstIndex(where: { $0.id == step.id }) { steps.insert(Step(key: step.key), at: place + 1) }
            }
            Button(String(localized: "Scoate din ordine", comment: "Tooltip — of a step in the play order"), systemImage: "minus.circle") { steps.removeAll { $0.id == step.id } }.disabled(steps.count == 1)
        }
        .listRowInsets(EdgeInsets(top: 1, leading: 10, bottom: 1, trailing: 10)).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

extension SongVersion {
    /// What each part is called, by its key: "Verse 2", "Chorus". Counted as
    /// they are sung, like the slides; those that are not sung come after.
    @MainActor var partNames: [String: String] {
        let order = playOrder, stored = sortedSections
        let sections = stored.sorted { one, other in
            (order.firstIndex(of: one.sectionKey) ?? .max, one.order) < (order.firstIndex(of: other.sectionKey) ?? .max, other.order)
        }
        let labels = SongSectionLabeling.labels(forTypes: sections.map(\.type), keys: sections.map(\.sectionKey), storedLabels: sections.map(\.label))
        return Dictionary(zip(sections, labels).map { section, label in
            (section.sectionKey, SongSlide(label: label, type: section.type, text: "", index: 0, total: 1).partName)
        }, uniquingKeysWith: { first, _ in first })
    }
}
