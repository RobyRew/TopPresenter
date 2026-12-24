//
//  InterfaceSettings.swift
//  TopPresenter
//
//  Colours, language and how the app itself behaves.
//

import SwiftUI

struct InterfaceSettings: View {
    @AppStorage(AppState.SidebarItem.startKey) private var startupSection = AppState.SidebarItem.bible.rawValue
    @AppStorage("confirmBeforeDelete") private var confirmBeforeDelete = true
    @AppStorage(ClearAction.deepPressKey) private var deepPress = ClearAction.clearAll.rawValue
    @AppStorage("sidebarRowSizeOption") private var sidebarRowSizeRaw = "system"
    @AppStorage("sidebarCustomIconSize") private var sidebarCustomSize = 14.0
    @AppStorage(AppLanguage.settingKey) private var languageOverride = AppLanguage.system.rawValue
    /// `AppleLanguages` is read at launch only.
    @State private var languageNeedsRestart = false

    var body: some View {
        @Bindable var store = AccentStore.shared

        Section {
            colorRow(String(localized: "Culoare accent", comment: "Setting label"),
                     isSelected: { store.option == $0 },
                     select: { store.option = $0 },
                     custom: Binding(get: { store.customAccent },
                                     set: { store.customAccent = $0; store.option = .custom }),
                     customActive: store.option == .custom)
            Toggle(String(localized: "Evidențierea folosește accentul", comment: "Setting label"), isOn: $store.highlightFollowsAccent)
            if !store.highlightFollowsAccent {
                colorRow(String(localized: "Culoare evidențiere", comment: "Setting label"),
                         isSelected: { store.highlightOption == $0 },
                         select: { store.highlightOption = $0 },
                         custom: Binding(get: { store.customHighlight },
                                         set: { store.customHighlight = $0; store.highlightOption = .custom }),
                         customActive: store.highlightOption == .custom)
            }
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
        } header: {
            Text(String(localized: "Aspect", comment: "Settings section"))
        } footer: {
            Text(String(localized: "„Sistem” urmează culoarea de accent și mărimea iconițelor din Setările macOS. Evidențierea colorează selecțiile (versete, capitole, rezultate).", comment: "Settings info"))
        }

        Section {
            Picker(String(localized: "Limba interfeței", comment: "Setting label"), selection: $languageOverride) {
                ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0.rawValue) }
            }
            .onChange(of: languageOverride) { _, newValue in
                let language = AppLanguage(rawValue: newValue) ?? .system
                AppLanguage.apply(language)
                languageNeedsRestart = AppLanguage.restartPending(for: language)
            }
            .onAppear { AppLanguage.captureLaunchState() }
            if languageNeedsRestart {
                Label(String(localized: "Repornește TopPresenter ca schimbarea să aibă efect.", comment: "Settings info — language restart"),
                      systemImage: "arrow.clockwise").foregroundStyle(.orange)
            }
        } header: {
            Text(String(localized: "Limbă", comment: "Settings section"))
        }

        Section(String(localized: "General", comment: "Settings section")) {
            Picker(String(localized: "Secțiunea de start", comment: "Setting label"),
                   selection: Binding(get: { AppState.SidebarItem(setting: startupSection) ?? .bible }, set: { startupSection = $0.rawValue })) {
                ForEach(AppState.SidebarItem.contentItems) { Text($0.localizedName).tag($0) }
            }
            Toggle(String(localized: "Confirmă înainte de ștergere", comment: "Setting label"), isOn: $confirmBeforeDelete)
            Picker(selection: $deepPress) {
                ForEach(ClearAction.deepPress) { Label($0.title, systemImage: $0.systemImage).tag($0.rawValue) }
            } label: {
                Text(String(localized: "Force Touch pe butonul Clear", comment: "Setting label"))
                Text(String(localized: "Apasă tare (Force Touch) pe butonul Clear pentru a executa acțiunea selectată.", comment: "Settings info"))
            }
        }
    }

    /// One color channel row (macOS System Settings-style): preset swatches
    /// + a native ColorPicker well for the fully custom color.
    private func colorRow(_ label: String,
                          isSelected: @escaping (AppAccentOption) -> Bool,
                          select: @escaping (AppAccentOption) -> Void,
                          custom: Binding<Color>,
                          customActive: Bool) -> some View {
        LabeledContent(label) {
            HStack(spacing: 7) {
                ForEach(AppAccentOption.presets) { option in
                    swatch(option, selected: isSelected(option)) { select(option) }
                }
                ColorPicker("", selection: custom, supportsOpacity: false)
                    .labelsHidden()
                    .overlay(
                        RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
                            .strokeBorder(Color.primary.opacity(customActive ? 0.8 : 0), lineWidth: 2)
                            .padding(-3)
                    )
                    .help(String(localized: "Personalizat", comment: "Accent option"))
            }
        }
    }

    /// One preset swatch: filled circle, selection ring, „Sistem” shows the
    /// LIVE system accent with a tiny window glyph.
    private func swatch(_ option: AppAccentOption, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(option.color)
                    .frame(width: 20, height: 20)
                if option == .system {
                    Image(systemName: "macwindow")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                }
                if selected {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.8), lineWidth: 2)
                        .frame(width: 26, height: 26)
                }
            }
            .frame(width: 26, height: 26)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(option.localizedName)
        .accessibilityLabel(option.localizedName)
    }
}
