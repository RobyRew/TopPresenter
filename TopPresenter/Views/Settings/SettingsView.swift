//
//  SettingsView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI

/// The settings of the app, in the window macOS has for them. How slides look
/// is in the look editor, how they are cut beside the slides, and the screen in
/// the menu of the output.
struct SettingsWindow: View {
    @State private var page = SettingsPage.interface
    /// Ten quick clicks on the version number; until the window is closed.
    @State private var showsAdvanced = false
    @State private var place = ScrollPosition(edge: .top)

    var body: some View {
        TabView(selection: $page) {
            ForEach(SettingsPage.allCases.filter { $0 != .advanced || showsAdvanced }) { page in
                Tab(page.title, systemImage: page.systemImage, value: page) {
                    // One page, one form: title, sections, hints in the rows.
                    Form { content(page) }.formStyle(.grouped)
                        .scrollPosition($place)
                }
            }
        }
        // A page that is opened later is laid out before it knows of the
        // toolbar, and began under it: its first rows could not be seen.
        // `defaultScrollAnchor` leaves it there.
        .onChange(of: page) { place.scrollTo(edge: .top) }
        .frame(width: 680)
        .frame(minHeight: 460, idealHeight: 600, maxHeight: 900)
        .onDisappear { showsAdvanced = false; if page == .advanced { page = .interface } }
    }

    @ViewBuilder private func content(_ page: SettingsPage) -> some View {
        switch page {
        case .interface: InterfaceSettings()
        case .songs: SongsSettings()
        case .bible: BibleSettings()
        case .files: ImportSettings()
        case .updates: UpdatesSettings { showsAdvanced = true; self.page = .advanced }
        case .advanced: AdvancedSettings { showsAdvanced = false; self.page = .interface }
        }
    }
}

enum SettingsPage: String, Identifiable, CaseIterable {
    case interface, songs, bible, files, updates, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .interface: String(localized: "General", comment: "Settings section")
        case .songs: String(localized: "Cântece", comment: "Settings tab")
        case .bible: String(localized: "Biblie", comment: "Settings tab")
        case .files: String(localized: "Files", comment: "Settings tab")
        case .updates: String(localized: "Actualizări", comment: "Settings tab")
        case .advanced: String(localized: "Avansat", comment: "Settings tab")
        }
    }

    var systemImage: String {
        switch self {
        case .interface: "gearshape"
        case .songs: "music.note.list"
        case .bible: "book"
        case .files: "doc"
        case .updates: "arrow.triangle.2.circlepath"
        case .advanced: "wrench.and.screwdriver"
        }
    }
}

/// Under a section, what is to be said about all of it.
struct SettingsNote: View {
    let texts: [String]
    var fault: String?

    init(_ texts: String?..., fault: String? = nil) { (self.texts, self.fault) = (texts.compactMap(\.self), fault) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(texts, id: \.self) { Text($0) }
            if let fault { Text(fault).foregroundStyle(Palette.warning) }
        }
        // A form sets what stands under a section to the right.
        .font(.system(size: 11)).foregroundStyle(Palette.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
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
