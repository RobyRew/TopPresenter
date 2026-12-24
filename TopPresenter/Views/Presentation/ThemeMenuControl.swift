//
//  ThemeMenuControl.swift
//  TopPresenter
//
//  The theme of the edited presenter, in the editor's header.
//

import SwiftUI

struct ThemeMenuControl: View {
    let importThemes: () -> Void
    @Environment(PresentationManager.self) private var pm
    @State private var dialog: ThemeDialog?

    var body: some View {
        let current = pm.currentTheme
        Menu(current?.name ?? String(localized: "Fără temă", comment: "No active theme"), systemImage: "paintpalette") {
            Picker(String(localized: "Teme", comment: "Theme gallery title"),
                   selection: Binding(get: { current?.id }, set: { id in if let theme = pm.themes.first(where: { $0.id == id }) { pm.wear(theme) } })) {
                ForEach(pm.themes) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Button(String(localized: "Salvează ca temă nouă…", comment: "Themes menu"), systemImage: "plus") { dialog = .save }
            if let current { Section(current.name) { ThemeActionsMenu(theme: current, dialog: $dialog) } }
            Divider()
            ThemeLibraryMenu(dialog: $dialog, importThemes: importThemes)
        }
        .fixedSize()
        .themeDialogs($dialog)
    }
}
