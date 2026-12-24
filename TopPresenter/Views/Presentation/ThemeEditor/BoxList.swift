//
//  BoxList.swift
//  TopPresenter
//
//  The boxes of the edited presenter, the one in front first.
//

import SwiftData
import SwiftUI

struct BoxList: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \MediaItem.importDate, order: .reverse) private var library: [MediaItem]

    @Binding var selection: BoxIdentity?
    @State private var renaming: BoxIdentity?
    /// Kept, for someone who always wants both.
    @AppStorage("mediaBoxAlsoImportsToLibrary") private var alsoImports = false

    private static let rowHeight: CGFloat = 26

    var body: some View {
        let boxes = pm.orderedBoxTokens().reversed().compactMap(boxIdentity(fromToken:))
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(boxes, id: \.self) { BoxListRow(identity: $0, remove: remove) }
                    .onMove { from, to in
                        var order = boxes
                        order.move(fromOffsets: from, toOffset: to)
                        pm.setBoxOrder(order.reversed().map { boxToken(for: $0) })
                    }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, Self.rowHeight)
            .contextMenu(forSelectionType: BoxIdentity.self) { chosen in
                if let box = chosen.first { BoxActionsMenu(identity: box, selection: $selection, renaming: $renaming) }
            }
            .onDeleteCommand { if let selection { remove(selection) } }
            .frame(height: CGFloat(min(max(boxes.count, 2), 6)) * (Self.rowHeight + 2) + 6)
            HStack(spacing: 8) {
                add
                Spacer()
                Button(String(localized: "Anulează ultima modificare", comment: "Tooltip"), systemImage: "arrow.uturn.backward") { pm.undoLayout() }
                    .disabled(!pm.canUndoLayout)
                    .keyboardShortcut("z", modifiers: .command)
                    .help(String(localized: "Anulează ultima modificare", comment: "Tooltip"))
                Button(String(localized: "Refă modificarea anulată", comment: "Tooltip"), systemImage: "arrow.uturn.forward") { pm.redoLayout() }
                    .disabled(!pm.canRedoLayout)
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .help(String(localized: "Refă modificarea anulată", comment: "Tooltip"))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .renameBoxAlert($renaming)
    }

    private func remove(_ box: BoxIdentity) { pm.remove(box, selection: $selection) }

    // MARK: Adding

    private var add: some View {
        Menu(String(localized: "Adaugă o casetă", comment: "Add box menu"), systemImage: "plus") {
            Button(String(localized: "Casetă Text", comment: "Add box button"), systemImage: "textbox") { selection = .custom(pm.addCustomTextBox().id) }
            // Follows the Media module: one box for every clip.
            if pm.canAddLiveMediaBox() {
                Button(String(localized: "Media în direct", comment: "Add media menu section — live"), systemImage: "play.rectangle") {
                    if let box = pm.addLiveMediaBox() { selection = .media(box.id) }
                }
            }
            let visual = library.filter { $0.mediaType == MediaKind.image.rawValue || $0.mediaType == MediaKind.video.rawValue }
            if !visual.isEmpty {
                Menu(String(localized: "Din biblioteca Media", comment: "Add media menu section"), systemImage: "photo.on.rectangle") {
                    ForEach(visual.prefix(20)) { item in Button(item.name) { addFile(item.resolvedURL) } }
                }
            }
            Button(String(localized: "Din fișier…", comment: "Add media menu — from disk"), systemImage: "folder") {
                guard let url = VisualFilePanel.choose() else { return }
                addFile(url)
                if alsoImports { Task { await MediaImportService.importMedia(urls: [url], modelContext: modelContext) } }
            }
            Toggle(String(localized: "Importă și în bibliotecă", comment: "Add media menu — also import"), isOn: $alsoImports)
            // A built-in box that was deleted keeps its place and look.
            let missing = pm.restorableSections()
            if !missing.isEmpty {
                Section(String(localized: "Casete eliminate", comment: "Add box menu — deleted built-in boxes")) {
                    ForEach(missing, id: \.self) { section in
                        Button(section.label(for: pm.activeProfileKey), systemImage: section.icon) {
                            pm.restoreSection(section)
                            selection = .section(section)
                        }
                    }
                }
            }
        }
        .labelStyle(.titleAndIcon)
        .menuStyle(.button)
        .fixedSize()
    }

    private func addFile(_ url: URL?) {
        guard let url else { return }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        if let box = pm.addMediaBox(url: url) { selection = .media(box.id) }
    }
}

/// Its own view, so that moving one box does not draw the whole editor again.
private struct BoxListRow: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity
    let remove: (BoxIdentity) -> Void
    @State private var isPointed = false

    var body: some View {
        let isVisible = pm.isBoxVisible(identity)
        HStack(spacing: 8) {
            BoxColorSwatch(identity: identity)
            Image(systemName: boxIcon(for: identity, pm: pm)).foregroundStyle(.secondary).frame(width: 16)
            Text(boxLabel(for: identity, pm: pm)).lineLimit(1).foregroundStyle(isVisible ? .primary : .secondary)
            Spacer(minLength: 4)
            if isPointed {
                Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash") { remove(identity) }
                    .help(identity.isBuiltIn
                          ? String(localized: "Elimină caseta. O găsești din nou la „Adaugă o casetă”.", comment: "Tooltip")
                          : String(localized: "Șterge caseta", comment: "Tooltip"))
            }
            Button(isVisible ? String(localized: "Ascunde caseta", comment: "Tooltip") : String(localized: "Afișează caseta", comment: "Tooltip"),
                   systemImage: isVisible ? "eye" : "eye.slash") { pm.toggleBoxVisibility(identity) }
                .foregroundStyle(isVisible ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                .help(isVisible ? String(localized: "Ascunde caseta", comment: "Tooltip") : String(localized: "Afișează caseta", comment: "Tooltip"))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .contentShape(Rectangle())
        .onHover { isPointed = $0 }
        .help(boxSourceDescription(for: identity, pm: pm))
    }
}
