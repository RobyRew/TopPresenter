//
//  BoxActionsMenu.swift
//  TopPresenter
//
//  What can be done with a box: one menu for the canvas and for the list. They
//  were two, and "Elimină" hid the box in one and deleted it in the other.
//

import SwiftUI

struct BoxActionsMenu: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity
    @Binding var selection: BoxIdentity?
    @Binding var renaming: BoxIdentity?

    var body: some View {
        let token = boxToken(for: identity)
        let isVisible = pm.isBoxVisible(identity)
        Section(boxSourceDescription(for: identity, pm: pm)) {
            Button(isVisible ? String(localized: "Ascunde", comment: "Context menu") : String(localized: "Afișează", comment: "Context menu"),
                   systemImage: isVisible ? "eye.slash" : "eye") { pm.toggleBoxVisibility(identity) }
            // The names of the built-in boxes say what they hold.
            if !identity.isBuiltIn {
                Button(String(localized: "Redenumește…", comment: "Context menu"), systemImage: "pencil") { renaming = identity }
            }
            if case .custom(let id) = identity {
                Button(String(localized: "Duplică", comment: "Context menu"), systemImage: "plus.square.on.square") {
                    if let copy = pm.duplicateCustomTextBox(id: id) { selection = .custom(copy.id) }
                }
            }
        }
        Menu(String(localized: "Ordonare", comment: "Context menu"), systemImage: "square.3.layers.3d") {
            Button(String(localized: "Adu în față", comment: "Z-order")) { pm.moveBoxTokenToEdge(token, front: true) }
            Button(String(localized: "Mai în față", comment: "Z-order")) { pm.moveBoxToken(token, offset: 1) }
            Button(String(localized: "Mai în spate", comment: "Z-order")) { pm.moveBoxToken(token, offset: -1) }
            Button(String(localized: "Trimite în spate", comment: "Z-order")) { pm.moveBoxTokenToEdge(token, front: false) }
        }
        Menu(String(localized: "Aliniere", comment: "Text property"), systemImage: "align.horizontal.center") { BoxAlignButtons(identity: identity) }
        if let layer = pm.layer(from: identity) {
            Button(String(localized: "Keep as a layer", comment: "Menu — a box of a look, to be used on any screen"), systemImage: "square.3.layers.3d.down.right") { pm.layers.add(layer) }
        }
        Divider()
        Button(identity.isBuiltIn ? String(localized: "Elimină", comment: "Context menu") : String(localized: "Șterge", comment: "Context menu"),
               systemImage: "trash", role: .destructive) { pm.remove(identity, selection: $selection) }
    }
}

/// Places a box on the screen. Undo brings the earlier place back.
struct BoxAlignButtons: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity

    var body: some View {
        button(String(localized: "Centrează orizontal", comment: "Context menu"), "align.horizontal.center") { pm.centerBoxHorizontally(identity) }
        button(String(localized: "Centrează vertical", comment: "Context menu"), "align.vertical.center") { pm.centerBoxVertically(identity) }
        button(String(localized: "Lățime completă", comment: "Context menu"), "arrow.left.and.right") { pm.makeBoxFullWidth(identity) }
        button(String(localized: "Înălțime completă", comment: "Context menu"), "arrow.up.and.down") { pm.makeBoxFullHeight(identity) }
        button(String(localized: "Resetează poziția", comment: "Context menu"), "arrow.counterclockwise") { pm.resetBox(for: identity) }
    }

    private func button(_ title: String, _ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action).help(title)
    }
}

extension BoxIdentity {
    var isBuiltIn: Bool { if case .section = self { true } else { false } }
}

extension PresentationManager {
    /// The next box in front takes the selection.
    func remove(_ identity: BoxIdentity, selection: Binding<BoxIdentity?>) {
        removeBox(identity)
        if selection.wrappedValue == identity { selection.wrappedValue = orderedBoxTokens().last.flatMap(boxIdentity(fromToken:)) }
    }
}

extension View {
    func renameBoxAlert(_ identity: Binding<BoxIdentity?>) -> some View { modifier(RenameBoxAlert(identity: identity)) }
}

private struct RenameBoxAlert: ViewModifier {
    @Environment(PresentationManager.self) private var pm
    @Binding var identity: BoxIdentity?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: identity) { _, new in if let new { name = boxLabel(for: new, pm: pm) } }
            .alert(String(localized: "Redenumește caseta", comment: "Rename alert title"),
                   isPresented: Binding(get: { identity != nil }, set: { if !$0 { identity = nil } }), presenting: identity) { box in
                TextField(String(localized: "Nume", comment: "Rename field"), text: $name)
                Button(String(localized: "Salvează", comment: "Save button")) { pm.renameBox(box, to: name.trimmingCharacters(in: .whitespacesAndNewlines)) }
                Button(String(localized: "Anulează", comment: "Cancel button"), role: .cancel) {}
            }
    }
}
