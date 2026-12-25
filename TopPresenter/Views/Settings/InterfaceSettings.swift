//
//  InterfaceSettings.swift
//  TopPresenter
//
//  Colours, language and how the app itself behaves.
//

import SwiftUI

struct InterfaceSettings: View {
    @AppStorage(AppState.SidebarItem.startKey) private var startupSection = AppState.SidebarItem.schedule.rawValue
    @AppStorage("confirmBeforeDelete") private var confirmBeforeDelete = true
    @AppStorage(MenuBarPanel.key) private var showsMenuBarItem = true
    @AppStorage(ClearAction.deepPressKey) private var deepPress = ClearAction.clearAll.rawValue
    @AppStorage("sidebarRowSizeOption") private var sidebarRowSizeRaw = "system"
    @AppStorage("sidebarCustomIconSize") private var sidebarCustomSize = 14.0
    @AppStorage(AppLanguage.settingKey) private var languageOverride = AppLanguage.system.rawValue
    /// `AppleLanguages` is read at launch only.
    @State private var languageNeedsRestart = false

    var body: some View {
        Section {
            AccentRow()
            OpenRowColor()
            Picker(String(localized: "Iconițe bară laterală", comment: "Setting label"), selection: $sidebarRowSizeRaw) {
                Text(String(localized: "Sistem", comment: "Sidebar icon size option")).tag("system")
                Text(String(localized: "Mic", comment: "Sidebar icon size option")).tag("small")
                Text(String(localized: "Mediu", comment: "Sidebar icon size option")).tag("medium")
                Text(String(localized: "Mare", comment: "Sidebar icon size option")).tag("large")
                Text(String(localized: "Personalizat", comment: "Sidebar icon size option")).tag("custom")
            }
            if sidebarRowSizeRaw == "custom" {
                LabeledContent(String(localized: "Mărime", comment: "Setting label")) {
                    HStack {
                        Slider(value: $sidebarCustomSize.snapped(1), in: 11...20).frame(maxWidth: 220)
                        Text(verbatim: "\(Int(sidebarCustomSize)) pt").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            Picker(String(localized: "Limba interfeței", comment: "Setting label"), selection: $languageOverride) {
                ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            .onChange(of: languageOverride) { _, newValue in
                let language = AppLanguage(rawValue: newValue) ?? .system
                AppLanguage.apply(language)
                languageNeedsRestart = AppLanguage.restartPending(for: language)
            }
            .onAppear {
                AppLanguage.captureLaunchState()
                languageNeedsRestart = AppLanguage.restartPending(for: AppLanguage(rawValue: languageOverride) ?? .system)
            }
            Toggle(isOn: $showsMenuBarItem) {
                Text(String(localized: "In the menu bar of macOS", comment: "Setting label"))
                Text(String(localized: "Show, black, hide text, freeze and the position of the slides, at hand while another program is in front.", comment: "Setting hint"))
            }
            if languageNeedsRestart {
                Label(String(localized: "Repornește TopPresenter ca schimbarea să aibă efect.", comment: "Settings info — language restart"),
                      systemImage: "arrow.clockwise").foregroundStyle(Palette.warning)
            }
        } header: {
            Text(String(localized: "Aspect", comment: "Settings section"))
        } footer: {
            SettingsNote(String(localized: "The accent marks what comes next. Red always means what people see.", comment: "Settings info"))
        }

        Section(String(localized: "Starting and deleting", comment: "Settings section")) {
            Picker(String(localized: "Secțiunea de start", comment: "Setting label"),
                   selection: Binding(get: { AppState.SidebarItem(setting: startupSection) ?? .schedule }, set: { startupSection = $0.rawValue })) {
                ForEach([.schedule] + AppState.SidebarItem.library) { Text($0.localizedName).tag($0) }
            }
            Toggle(String(localized: "Confirmă înainte de ștergere", comment: "Setting label"), isOn: $confirmBeforeDelete)
            Picker(selection: $deepPress) {
                ForEach(ClearAction.deepPress) { Text($0.title).tag($0.rawValue) }
            } label: {
                Text(String(localized: "A deep press on “Hide text”", comment: "Setting label"))
                Text(String(localized: "With a Force Touch trackpad: press harder than for a click.", comment: "Settings info"))
            }
        }
    }
}

/// Under the row that is open in a list.
private struct OpenRowColor: View {
    var body: some View {
        @Bindable var store = AccentStore.shared
        LabeledContent(String(localized: "Open row in lists", comment: "Setting label — its colour")) {
            HStack(spacing: 8) {
                if store.rowColor == .custom {
                    ColorWell(String(localized: "Personalizat", comment: "Accent option"), selection: $store.customRow, supportsOpacity: false).labelsHidden()
                }
                Picker(String(localized: "Open row in lists", comment: "Setting label — its colour"), selection: $store.rowColor) {
                    Text(String(localized: "Grey", comment: "Colour of the open row")).tag(AccentStore.RowColor.grey)
                    Text(String(localized: "Culoare accent", comment: "Setting label")).tag(AccentStore.RowColor.accent)
                    Text(String(localized: "Personalizat", comment: "Accent option")).tag(AccentStore.RowColor.custom)
                }
                .labelsHidden().fixedSize()
            }
        }
    }
}

/// Four colours that are neither the red of the screen nor one of the parts of
/// a song, the one of macOS, and one's own.
private struct AccentRow: View {
    var body: some View {
        @Bindable var store = AccentStore.shared
        LabeledContent(String(localized: "Culoare accent", comment: "Setting label")) {
            HStack(spacing: 8) {
                ForEach(AppAccentOption.presets + [.system]) { swatch($0) }
                ColorWell(String(localized: "Personalizat", comment: "Accent option"),
                            selection: Binding(get: { store.customAccent }, set: { store.customAccent = $0; store.option = .custom }), supportsOpacity: false)
                    .labelsHidden()
                    .overlay {
                        RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(.primary, lineWidth: 2).padding(-3).opacity(store.option == .custom ? 1 : 0)
                    }
                    .help(String(localized: "Personalizat", comment: "Accent option"))
            }
        }
    }

    private func swatch(_ option: AppAccentOption) -> some View {
        let isChosen = AccentStore.shared.option == option
        return Button { AccentStore.shared.option = option } label: {
            Circle()
                .fill(option.pair.map { AnyShapeStyle(Color(light: $0.fill, dark: $0.line)) }
                      ?? AnyShapeStyle(AngularGradient(colors: [.blue, .purple, .pink, .orange, .yellow, .green, .blue], center: .center)))
                .frame(width: 20, height: 20)
                .overlay { Circle().strokeBorder(.primary, lineWidth: 2).padding(-3).opacity(isChosen ? 1 : 0) }
                .frame(width: 26, height: 26)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(option.localizedName)
        .accessibilityLabel(option.localizedName)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
