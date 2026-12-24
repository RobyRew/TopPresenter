//
//  SettingsView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI

/// Settings live in the main window, as History does. The advanced page exists
/// only after ten clicks on the Settings row of the sidebar and goes when the
/// operator leaves Settings.
struct SettingsContentView: View {
    @Environment(AppState.self) private var appState
    @State private var page = SettingsPage.interface

    private var pages: [(title: String, pages: [SettingsPage])] {
        [(String(localized: "Aplicație", comment: "Settings group"), [.interface, .projection, .updates]),
         (String(localized: "Conținut", comment: "Settings group"), [.bible, .songs, .importExport])]
            + (appState.advancedSettingsUnlocked ? [(String(localized: "Avansat", comment: "Settings group"), [.advanced])] : [])
    }

    var body: some View {
        HStack(spacing: 0) {
            List(selection: Binding(get: { page }, set: { page = $0 ?? page })) {
                ForEach(pages, id: \.title) { group in
                    Section(group.title) {
                        ForEach(group.pages) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .frame(width: 200)
            Divider()
            // One page, one form: title, sections, hints in the rows.
            Form { page.content }
                .formStyle(.grouped)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .id(page)
        }
        .onChange(of: appState.advancedSettingsUnlocked) { _, unlocked in
            if !unlocked, page == .advanced { page = .interface }
        }
        .onChange(of: appState.settingsTabRequest, initial: true) { _, request in
            guard let request else { return }
            if let wanted = SettingsPage(rawValue: request), wanted != .advanced || appState.advancedSettingsUnlocked { page = wanted }
            appState.settingsTabRequest = nil
        }
    }
}

enum SettingsPage: String, Identifiable {
    case interface, projection, updates, bible, songs, importExport, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .interface: String(localized: "Interfață", comment: "Settings tab")
        case .projection: String(localized: "Proiecție", comment: "Settings tab")
        case .updates: String(localized: "Actualizări", comment: "Settings tab")
        case .bible: String(localized: "Biblie", comment: "Settings tab")
        case .songs: String(localized: "Cântece", comment: "Settings tab")
        case .importExport: String(localized: "Import / Export", comment: "Settings tab")
        case .advanced: String(localized: "Avansat", comment: "Settings tab")
        }
    }

    var systemImage: String {
        switch self {
        case .interface: "paintbrush"
        case .projection: "tv"
        case .updates: "arrow.triangle.2.circlepath"
        case .bible: "book.closed"
        case .songs: "music.note.list"
        case .importExport: "square.and.arrow.down"
        case .advanced: "wrench.and.screwdriver"
        }
    }

    @ViewBuilder var content: some View {
        switch self {
        case .interface: InterfaceSettings()
        case .projection: ProjectionSettings()
        case .updates: UpdatesSettings()
        case .bible: BibleSettings()
        case .songs: SongsSettings()
        case .importExport: ImportSettings()
        case .advanced: AdvancedSettings()
        }
    }
}

/// A switch with what it does under its name.
struct SettingToggle: View {
    let title: String
    var hint: String?
    @Binding var isOn: Bool

    init(_ title: String, hint: String? = nil, isOn: Binding<Bool>) {
        self.title = title; self.hint = hint; _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            if let hint { Text(hint) }
        }
    }
}
