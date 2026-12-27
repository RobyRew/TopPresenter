//
//  BoxList.swift
//  TopPresenter
//
//  The boxes of the edited presenter, the one in front first.
//

import SwiftData
import SwiftUI

struct BoxList<Last: View>: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(\.modelContext) private var modelContext
    /// The pictures and films that came last, for the menu.
    @Query(Self.latest) private var library: [MediaItem]
    private static var latest: FetchDescriptor<MediaItem> {
        var latest = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.mediaType == "image" || $0.mediaType == "video" }, sortBy: [SortDescriptor(\.importDate, order: .reverse)])
        latest.fetchLimit = 20
        return latest
    }

    @Binding var selection: BoxIdentity?
    /// Not while something other than a box is chosen.
    let isShown: Bool
    /// What lies under all of them.
    @ViewBuilder let last: Last
    @State private var renaming: BoxIdentity?
    /// Kept, for someone who always wants both.
    @AppStorage("mediaBoxAlsoImportsToLibrary") private var alsoImports = false

    var body: some View {
        let boxes = pm.orderedBoxTokens().reversed().compactMap(boxIdentity(fromToken:))
        VStack(spacing: 0) {
            PanelHeading(String(localized: "On the slide", comment: "Heading — the boxes of a look")) { add }
            List {
                ForEach(boxes, id: \.self) { box in
                    BoxListRow(identity: box, isOpen: isShown && selection == box, open: { selection = box }, remove: remove)
                        .contextMenu { BoxActionsMenu(identity: box, selection: $selection, renaming: $renaming) }
                        .modifier(PanelRow())
                }
                .onMove { from, to in
                    var order = boxes
                    order.move(fromOffsets: from, toOffset: to)
                    pm.setBoxOrder(order.reversed().map { boxToken(for: $0) })
                }
                last.modifier(PanelRow())
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Of a row, 32 and its edges. With less, a box put in at the top got that
            // height, over the edge of the list, and was not seen.
            .environment(\.defaultMinListRowHeight, 34)
        }
        .renameBoxAlert($renaming)
    }

    private func remove(_ box: BoxIdentity) { pm.remove(box, selection: $selection) }

    // MARK: Adding

    private var add: some View {
        Menu {
            Button(String(localized: "Casetă Text", comment: "Add box button"), systemImage: "textbox") { selection = .custom(pm.addCustomTextBox().id) }
            // Follows the Media module: one box for every clip.
            if pm.activeProfileKey == "media", pm.canAddLiveMediaBox() {
                Button(String(localized: "Media în direct", comment: "Add media menu section — live"), systemImage: "play.rectangle") {
                    if let box = pm.addLiveMediaBox() { selection = .media(box.id) }
                }
            }
            if !library.isEmpty {
                Menu(String(localized: "Din biblioteca Media", comment: "Add media menu section"), systemImage: "photo.on.rectangle") {
                    ForEach(library) { item in Button(item.name) { addFile(item.resolvedURL) } }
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
        } label: {
            // Said of the menu it reached what is in it: icons without a name.
            Label(String(localized: "Adaugă o casetă", comment: "Add box menu"), systemImage: "plus").labelStyle(.iconOnly)
        }
        .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden)
        .fixedSize()
    }

    private func addFile(_ url: URL?) {
        guard let url else { return }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        if let box = pm.addMediaBox(url: url) { selection = .media(box.id) }
    }
}

private struct PanelRow: ViewModifier {
    func body(content: Content) -> some View {
        content.listRowInsets(EdgeInsets(top: 1, leading: 10, bottom: 1, trailing: 10)).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

/// Something that can be chosen in the panel: grey while it is open.
struct LayerRow<End: View>: View {
    let title: String
    let systemImage: String
    let isOpen: Bool
    let open: () -> Void
    @ViewBuilder let end: End
    @State private var isPointed = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(Palette.secondary).frame(width: 18)
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            end
        }
        .font(.system(size: 13))
        .padding(.leading, 8).padding(.trailing, 6).frame(height: 32)
        .background(isOpen ? Palette.chosen : isPointed ? Palette.hover : .clear, in: .rect(cornerRadius: Corner.control, style: .continuous))
        .contentShape(.rect)
        .onHover { isPointed = $0 }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
    }
}

/// Its own view, so that moving one box does not draw the whole editor again.
private struct BoxListRow: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity
    let isOpen: Bool
    let open: () -> Void
    let remove: (BoxIdentity) -> Void
    @State private var isPointed = false

    var body: some View {
        let isVisible = pm.isBoxVisible(identity)
        LayerRow(title: boxLabel(for: identity, pm: pm), systemImage: boxIcon(for: identity, pm: pm), isOpen: isOpen, open: open) {
            Group {
                if isPointed {
                    Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash") { remove(identity) }
                        .help(identity.isBuiltIn
                              ? String(localized: "Elimină caseta. O găsești din nou la „Adaugă o casetă”.", comment: "Tooltip")
                              : String(localized: "Șterge caseta", comment: "Tooltip"))
                }
                if isPointed || !isVisible {
                    Button(isVisible ? String(localized: "Ascunde caseta", comment: "Tooltip") : String(localized: "Afișează caseta", comment: "Tooltip"),
                           systemImage: isVisible ? "eye" : "eye.slash") { pm.toggleBoxVisibility(identity) }
                        .help(isVisible ? String(localized: "Ascunde caseta", comment: "Tooltip") : String(localized: "Afișează caseta", comment: "Tooltip"))
                }
                BoxColorSwatch(identity: identity)
            }
            .foregroundStyle(Palette.secondary)
        }
        .foregroundStyle(isVisible ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.secondary))
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .onHover { isPointed = $0 }
        .help(boxSourceDescription(for: identity, pm: pm))
    }
}
