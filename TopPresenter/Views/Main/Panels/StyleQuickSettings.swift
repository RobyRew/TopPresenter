//
//  StyleQuickSettings.swift
//  TopPresenter
//
//  The settings of a module that are reached for while people watch. The rest
//  is in Settings and in the theme editor.
//

import SwiftUI

struct StyleQuickSettings: View {
    enum Section: Hashable { case bible, songOptions, media }
    let sections: Set<Section>

    @Environment(PresentationManager.self) private var pm
    @AppStorage("interlinearLiveEnabled") private var showsInterlinear = true

    var body: some View {
        @Bindable var pm = pm
        let textSize = pm.mainTextSize(in: "bible")
        let marksJesus = pm.textBinding(\.wocStyleEnabled, for: "bible"), jesusColor = pm.textBinding(\.wocColorHex, for: "bible")
        Form {
            if sections.contains(.bible) {
                LabeledContent(String(localized: "Mărime text", comment: "Setting label")) {
                    HStack(spacing: 6) {
                        Slider(value: textSize, in: PresentationDefaults.minFontSize...PresentationDefaults.maxFontSize)
                        Text(verbatim: "\(Int(textSize.wrappedValue))").monospacedDigit().foregroundStyle(.secondary).frame(width: 26, alignment: .trailing)
                    }
                }
                LabeledContent(String(localized: "Cuvintele lui Isus în roșu", comment: "Setting label")) {
                    HStack(spacing: 8) {
                        if marksJesus.wrappedValue {
                            ColorPicker(String(localized: "Culoare", comment: "Label"),
                                        selection: Binding(get: { Color(hex: jesusColor.wrappedValue) ?? .red }, set: { jesusColor.wrappedValue = $0.toHex() }), supportsOpacity: false).labelsHidden()
                        }
                        Toggle(String(localized: "Cuvintele lui Isus în roșu", comment: "Setting label"), isOn: marksJesus).labelsHidden()
                    }
                }
                if pm.contentOptions(for: "bible").interlinearModeRaw != "off" {
                    Toggle(String(localized: "Afișează interliniar (grilă)", comment: "Setting label"), isOn: $showsInterlinear)
                }
            }
            if sections.contains(.songOptions) { SongSlideOptions() }
            if sections.contains(.media) {
                Toggle(String(localized: "Redă video în buclă", comment: "Setting label"), isOn: $pm.videoLoopsByDefault)
                    .help(String(localized: "Videoclipurile proiectate reiau de la capăt automat.", comment: "Tooltip"))
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .controlSize(.small)
        .font(.callout)
    }
}
