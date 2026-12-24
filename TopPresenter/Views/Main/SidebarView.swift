//
//  SidebarView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI

/// The modules, and History and Settings below them, in one list: one
/// selection, one row size, the arrow keys through all of it.
struct SidebarView: View {
    @Environment(AppState.self) private var appState

    /// "system" follows macOS Settings ▸ Appearance ▸ Sidebar icon size, small,
    /// medium and large are the native row sizes, "custom" is a size in points.
    @AppStorage("sidebarRowSizeOption") private var rowSize = "system"
    @AppStorage("sidebarCustomIconSize") private var customSize = 14.0

    /// Settings ▸ Avansat opens after ten quick clicks on the Settings row and
    /// closes again when the operator leaves Settings.
    @State private var settingsClicks = 0
    @State private var lastSettingsClick = Date.distantPast

    var body: some View {
        @Bindable var state = appState

        List(selection: Binding(get: { state.selectedSidebarItem }, set: { state.selectedSidebarItem = $0 ?? state.selectedSidebarItem })) {
            Section(String(localized: "Bibliotecă", comment: "Sidebar section")) {
                ForEach(AppState.SidebarItem.contentItems) { row($0) }
            }
            Section(String(localized: "Aplicație", comment: "Settings group")) {
                ForEach(AppState.SidebarItem.utilityItems) { item in
                    if item == .settings {
                        // Beside the list's own selection, which a click on
                        // the row that is already selected does not change.
                        row(item).simultaneousGesture(TapGesture().onEnded {
                            appState.selectedSidebarItem = item
                            countSettingsClick()
                        })
                    } else {
                        row(item)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .transformEnvironment(\.sidebarRowSize) { size in
            switch rowSize {
            case "small": size = .small
            case "medium": size = .medium
            case "large", "custom": size = .large
            default: break
            }
        }
        .font(rowSize == "custom" ? .system(size: min(max(customSize, 11), 20)) : nil)
        .navigationSplitViewColumnWidth(min: 160, ideal: 200, max: 250)
    }

    private func row(_ item: AppState.SidebarItem) -> some View {
        Label(item.localizedName, systemImage: item.systemImage)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .tag(item)
    }

    private func countSettingsClick() {
        let now = Date.now
        settingsClicks = now.timeIntervalSince(lastSettingsClick) > 2 ? 1 : settingsClicks + 1
        lastSettingsClick = now
        guard settingsClicks >= 10 else { return }
        settingsClicks = 0
        appState.advancedSettingsUnlocked = true
        appState.settingsTabRequest = SettingsPage.advanced.rawValue
    }
}
