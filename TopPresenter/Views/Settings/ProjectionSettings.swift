//
//  ProjectionSettings.swift
//  TopPresenter
//
//  The screen the output is on, and what happens when it goes. How the output looks is in the themes.
//

import SwiftUI

struct ProjectionSettings: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        @Bindable var pm = pm
        @Bindable var window = pm.window
        @Bindable var displays = pm.displays

        Section(String(localized: "Ecran de Proiecție", comment: "Settings section")) {
            Picker(String(localized: "Ecran", comment: "Setting label"), selection: $pm.chosenDisplay) { DisplayChoices() }
            let display = pm.displays.target
            LabeledContent(String(localized: "Ecran țintă", comment: "Setting label")) {
                Text(verbatim: "\(Int(display.resolution.width))×\(Int(display.resolution.height)) • \(display.aspectRatioLabel) • \(display.pixelsPerInch) PPI").monospacedDigit()
            }
            Picker(String(localized: "Nivel fereastră", comment: "Setting label"), selection: $window.level) {
                Text(String(localized: "Normal", comment: "Window level option")).tag(OutputWindow.Level.normal)
                Text(String(localized: "Floating", comment: "Window level option")).tag(OutputWindow.Level.floating)
                Text(String(localized: "Always on Top", comment: "Window level option")).tag(OutputWindow.Level.alwaysOnTop)
                Text(String(localized: "Behind Desktop", comment: "Window level option")).tag(OutputWindow.Level.behindDesktop)
            }
            Picker(String(localized: "La deconectarea ecranului", comment: "Setting label"), selection: $displays.onChange) {
                Text(String(localized: "Întreabă", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.ask)
                Text(String(localized: "Mută pe alt ecran", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.moveToAvailable)
                Text(String(localized: "Ecran negru", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.goBlack)
                Text(String(localized: "Nu face nimic", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.doNothing)
            }
        }

        Section {
            Toggle(String(localized: "Video în buclă implicit", comment: "Setting label"), isOn: $pm.videoLoopsByDefault)
            // The box the output draws media in. This picker wrote a value the
            // output had stopped reading.
            Picker(String(localized: "Încadrare media", comment: "Setting label"), selection: $pm.liveMediaFillRaw) {
                Text(String(localized: "Încadrează", comment: "Content mode")).tag("fit")
                Text(String(localized: "Umple", comment: "Content mode")).tag("fill")
            }
            .disabled(pm.canAddLiveMediaBox(in: "media"))
        } header: {
            Text(String(localized: "Media", comment: "Settings section"))
        } footer: {
            Text(String(localized: "Tranzițiile (efecte și durate pentru Intrare / Intermediar / Ieșire) se setează per prezentator în Editor de Teme ▸ Tranziții.", comment: "Settings hint"))
        }
    }
}

/// The displays the output can go to, for a picker here and one in the toolbar.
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
