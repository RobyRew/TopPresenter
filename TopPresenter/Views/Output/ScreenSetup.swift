//
//  ScreenSetup.swift
//  TopPresenter
//
//  The screen people look at: which display it is, how its window lies there,
//  and what happens when the display goes.
//

import SwiftUI

struct ScreenSetup: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        @Bindable var pm = pm
        @Bindable var window = pm.window
        @Bindable var displays = pm.displays
        let display = pm.displays.target
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "Room", comment: "The main screen, that people look at")).font(.system(size: 17, weight: .bold))
            Text(pm.displays.hasNone ? String(localized: "There is only this display. Connect a projector or a second screen, or choose this one to have the slides cover it.", comment: "Screen setup")
                 : "\(Int(display.resolution.width)) × \(Int(display.resolution.height)) · \(display.aspectRatioLabel) · \(display.pixelsPerInch) PPI")
                .font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            SettingRow(title: String(localized: "Display", comment: "Screen setup — which display it is")) {
                Picker(String(localized: "Display", comment: "Screen setup — which display it is"), selection: $pm.chosenDisplay) { DisplayChoices() }.fixedSize()
            }
            SettingRow(title: String(localized: "Over other windows", comment: "Screen setup — level of the output window")) {
                Picker(String(localized: "Over other windows", comment: "Screen setup — level of the output window"), selection: $window.level) {
                    Text(String(localized: "Always on Top", comment: "Window level option")).tag(OutputWindow.Level.alwaysOnTop)
                    Text(String(localized: "Floating", comment: "Window level option")).tag(OutputWindow.Level.floating)
                    Text(String(localized: "Normal", comment: "Window level option")).tag(OutputWindow.Level.normal)
                    Text(String(localized: "Behind Desktop", comment: "Window level option")).tag(OutputWindow.Level.behindDesktop)
                }
                .fixedSize()
            }
            SettingRow(title: String(localized: "When it is unplugged", comment: "Screen setup")) {
                Picker(String(localized: "When it is unplugged", comment: "Screen setup"), selection: $displays.onChange) {
                    Text(String(localized: "Întreabă", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.ask)
                    Text(String(localized: "Mută pe alt ecran", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.moveToAvailable)
                    Text(String(localized: "Ecran negru", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.goBlack)
                    Text(String(localized: "Nu face nimic", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.doNothing)
                }
                .fixedSize()
            }
        }
        .padding(20)
        .frame(width: 380)
        // The others lie as this one does.
        .onChange(of: window.level) { pm.screens.arrange() }
    }
}

/// The displays the output can go to.
struct DisplayChoices: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Text(String(localized: "Auto", comment: "Picker option")).tag(nil as OutputDisplay.ID?)
        ForEach(pm.displays.all) { Text($0.name).tag($0.id as OutputDisplay.ID?) }
        // It is taken again once it is back.
        if let chosen = pm.chosenDisplay, !pm.displays.all.contains(where: { $0.id == chosen }) {
            Text(String(localized: "Ecranul ales (deconectat)", comment: "Picker option — the chosen display is not connected")).tag(chosen as OutputDisplay.ID?)
        }
    }
}
