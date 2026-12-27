//
//  ThemeActions.swift
//  TopPresenter
//
//  What can be done with a theme, once for the gallery and for the editor's
//  menu. Each had its own set, and both acted on the theme common to all even
//  when the presenter in front of the operator wore another.
//

import SwiftUI
import UniformTypeIdentifiers

/// What has to be asked before it is done.
enum ThemeDialog: Equatable {
    case save, combine
    case rename(PresentationManager.Theme), delete(PresentationManager.Theme)
}

/// The same choices for a card and for the theme in use.
struct ThemeActionsMenu: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryTaskRunner.self) private var tasks
    let theme: PresentationManager.Theme
    /// The presenter whose looks these are.
    let key: String
    @Binding var dialog: ThemeDialog?

    var body: some View {
        // What the app brings along stays as it is.
        let isOwn = !pm.isBuiltIn(theme.id)
        if isOwn {
            Button(String(localized: "Actualizează din aspectul curent", comment: "Context menu"), systemImage: "arrow.triangle.2.circlepath") {
                pm.updateTheme(id: theme.id, for: key)
                AppNotices.shared.done(String(localized: "Tema a fost actualizată", comment: "Notice"), theme.name)
            }
            Button(String(localized: "Redenumește…", comment: "Context menu"), systemImage: "pencil") { dialog = .rename(theme) }
            Picker(selection: Binding(get: { theme.formatRaw }, set: { pm.setFormat($0, ofTheme: theme.id) })) {
                Text(String(localized: "All slides", comment: "What a look is meant for")).tag("all")
                ForEach(PresentationManager.profileKeys, id: \.self) { Text(PresentationManager.contentKeyLabel($0)).tag($0) }
            } label: {
                Label(String(localized: "Meant for", comment: "Menu — the kind of slides a look is for"), systemImage: "tag")
            }
            .pickerStyle(.menu)
        }
        if pm.isChanged(theme.id) {
            Button(isOwn ? String(localized: "Back to how it was saved", comment: "Menu — of a look that was changed since") : String(localized: "Back to the original", comment: "Menu — of a look of the app that was changed"),
                   systemImage: "arrow.uturn.backward") { pm.undoChanges(of: theme.id) }
        }
        Button(String(localized: "Exportă…", comment: "Context menu"), systemImage: "square.and.arrow.up") { pm.askAndExport(theme, by: tasks) }
        if isOwn {
            Divider()
            Button(String(localized: "Șterge", comment: "Context menu"), systemImage: "trash", role: .destructive) { dialog = .delete(theme) }
        }
    }
}

/// What concerns no theme in particular.
struct ThemeLibraryMenu: View {
    @Environment(PresentationManager.self) private var pm
    let key: String
    @Binding var dialog: ThemeDialog?
    /// Where the import opens is for the place the menu is in: the main window
    /// has no room for it while the editor covers it.
    let importThemes: () -> Void

    var body: some View {
        Button(String(localized: "Importă teme…", comment: "Themes menu"), systemImage: "square.and.arrow.down", action: importThemes)
        Button(String(localized: "Combină teme…", comment: "Themes menu"), systemImage: "rectangle.on.rectangle") { dialog = .combine }
            .disabled(pm.themes.isEmpty)
        Divider()
        Toggle(String(localized: "Câte o temă pentru fiecare prezentator", comment: "Themes menu"),
               isOn: Binding(get: { pm.usesPerPresenterThemes }, set: { pm.setUsesPerPresenterThemes($0) }))
        if pm.hasOwnLook(key) {
            Button(String(localized: "\(PresentationManager.contentKeyLabel(key)): revino la tema comună", comment: "Themes menu — presenter name first")) {
                pm.wearCommonTheme(for: key)
            }
        }
    }
}

extension PresentationManager {
    /// Puts a theme on this presenter, or on all of them. Which one is said by
    /// the card: the one that is edited may be another by now, chosen in the
    /// window of the look or by the page of another tab.
    func wear(_ theme: Theme, for key: String) {
        // What is on stays as it is: a click on its card took back what had been
        // changed in it.
        guard resolvedThemeID(for: key) != theme.id, !applyTheme(id: theme.id, for: key) else { return }
        AppNotices.shared.failed(
            String(localized: "Tema „\(theme.name)” nu se poate aplica aici", comment: "Notice"),
            String(localized: "Nu are niciun aspect pentru \(Self.contentKeyLabel(key)).", comment: "Notice — presenter name"))
    }

    func askAndExport(_ theme: Theme, by tasks: LibraryTaskRunner) {
        let panel = NSSavePanel()
        // Without it the ending could be deleted, and the package was a folder.
        panel.allowedContentTypes = [UTType(exportedAs: "com.robyrew.toppresenter.theme")]
        panel.nameFieldStringValue = ExportNaming.filename(theme.name, format: .theme)
        panel.message = String(localized: "Exportă tema ca pachet .tptheme (include toate fișierele media)", comment: "Export panel message")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        tasks.exportTheme(theme, of: self, to: url)
    }

    /// A look that is on stays: a screen would lose it with nothing to say why.
    fileprivate func deleteOrSayWhyNot(_ theme: Theme) {
        let wearers = wearers(of: theme.id)
        guard !wearers.isEmpty else { return _ = deleteTheme(id: theme.id) }
        AppNotices.shared.refused(
            String(localized: "„\(theme.name)” este în uz", comment: "Theme delete refused — title"),
            String(localized: "Still used by: \(wearers.formatted(.list(type: .and))). Put another look on there first.", comment: "Refusal message — a look is not deleted"))
    }
}

extension View {
    func themeDialogs(_ dialog: Binding<ThemeDialog?>, for key: String) -> some View { modifier(ThemeDialogs(key: key, dialog: dialog)) }
}

private struct ThemeDialogs: ViewModifier {
    @Environment(PresentationManager.self) private var pm
    let key: String
    @Binding var dialog: ThemeDialog?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: dialog) { _, new in
                if case .rename(let theme) = new { name = theme.name } else { name = "" }
            }
            .alert(String(localized: "Temă nouă", comment: "New theme alert title"), isPresented: isShown { $0 == .save }) {
                TextField(String(localized: "Numele temei", comment: "Theme name field"), text: $name)
                Button(String(localized: "Salvează", comment: "Save button")) { pm.saveCurrentAsTheme(named: chosenName) }
                // Four presenters may be wearing four themes.
                if pm.usesPerPresenterThemes {
                    Button(String(localized: "Doar \(PresentationManager.contentKeyLabel(key))", comment: "Save theme scope — active presenter only")) {
                        pm.saveCurrentAsTheme(named: chosenName, onlyProfile: key)
                    }
                }
                Button(String(localized: "Anulează", comment: "Cancel button"), role: .cancel) {}
            } message: {
                Text(String(localized: "Salvează aspectul curent (casete, stiluri, fundal, media) ca temă.", comment: "New theme alert message"))
            }
            .alert(String(localized: "Redenumește tema", comment: "Rename theme alert title"),
                   isPresented: isShown { if case .rename = $0 { true } else { false } }, presenting: renamed) { theme in
                TextField(String(localized: "Numele temei", comment: "Theme name field"), text: $name)
                Button(String(localized: "Salvează", comment: "Save button")) { pm.renameTheme(id: theme.id, to: chosenName) }
                Button(String(localized: "Anulează", comment: "Cancel button"), role: .cancel) {}
            }
            .confirmDestructive(String(localized: "Șterge tema", comment: "Themes menu"), item: deleted, name: \.name) { pm.deleteOrSayWhyNot($0) }
            .sheet(isPresented: isShown { $0 == .combine }) { CombineThemesSheet() }
    }

    private var chosenName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Temă fără nume", comment: "Default theme name") : trimmed
    }

    private var renamed: PresentationManager.Theme? { if case .rename(let theme) = dialog { theme } else { nil } }

    private var deleted: Binding<PresentationManager.Theme?> {
        Binding(get: { if case .delete(let theme) = dialog { theme } else { nil } }, set: { if $0 == nil { dialog = nil } })
    }

    private func isShown(_ matches: @escaping (ThemeDialog) -> Bool) -> Binding<Bool> {
        Binding(get: { dialog.map(matches) ?? false }, set: { if !$0 { dialog = nil } })
    }
}

/// The look of each presenter from a theme of its own, saved as a new theme.
/// It was a menu that had to be opened once for every presenter.
private struct CombineThemesSheet: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var picks: [String: UUID] = [:]

    var body: some View {
        SheetFrame(title: String(localized: "Combină teme", comment: "Sheet title"),
                   text: String(localized: "Se face o temă nouă. Temele alese rămân cum sunt.", comment: "Combine themes hint"), width: 460, height: 400) {
            VStack(alignment: .leading, spacing: 6) {
                TextField(String(localized: "Numele temei", comment: "Theme name field"), text: $name,
                          prompt: Text(String(localized: "Se alege din temele combinate", comment: "Combine themes — empty name")))
                    .textFieldStyle(.roundedBorder).padding(.bottom, 8)
                ForEach(PresentationManager.profileKeys, id: \.self) { key in
                    SettingRow(title: PresentationManager.contentKeyLabel(key)) {
                        Picker(PresentationManager.contentKeyLabel(key), selection: $picks[key]) {
                            Text(String(localized: "Aspectul de acum", comment: "Combine themes — keep the current look")).tag(UUID?.none)
                            Divider()
                            ForEach(pm.themes.filter { $0.payload.profiles[key] != nil }) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        .labelsHidden().frame(width: 220)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(24)
        } buttons: {
            Button(String(localized: "Anulează", comment: "Cancel button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
            Button(String(localized: "Creează", comment: "Button"), action: create).buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(picks.isEmpty)
        }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let theme = pm.combineThemes(picks: picks, name: trimmed.isEmpty ? nil : trimmed) {
            AppNotices.shared.done(String(localized: "Tema a fost creată", comment: "Notice"), theme.name)
        }
        dismiss()
    }
}
