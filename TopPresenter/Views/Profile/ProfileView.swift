//
//  ProfileView.swift
//  TopPresenter
//
//  A LOCAL preferences screen (no online account): a few personal defaults,
//  stored in UserDefaults via @AppStorage, and the app version. The presenter
//  name, church and default-language fields that stood here were saved and
//  read by nothing (the language picker set no language), and were removed.
//

import SwiftUI

struct ProfileView: View {
    @AppStorage("song_maxLinesPerSlide") private var songMaxLines = 6
    // The same key as Settings ▸ Interfață and the delete alerts: this was a
    // second switch of its own that nothing read.
    @AppStorage("confirmBeforeDelete") private var confirmBeforeDelete = true

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(v) (\(b))"
    }

    var body: some View {
        Form {
            Section(String(localized: "Preferințe", comment: "Preferences section")) {
                Stepper(String(localized: "Linii per slide: \(songMaxLines)", comment: "Field"),
                        value: $songMaxLines, in: 2...12)
                Toggle(String(localized: "Confirmă înainte de ștergere", comment: "Field"), isOn: $confirmBeforeDelete)
            }

            Section(String(localized: "Despre", comment: "About section")) {
                LabeledContent(String(localized: "Versiune", comment: "Field"), value: appVersion)
            }
        }
        .formStyle(.grouped)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle(String(localized: "Account", comment: "Profile title"))
    }
}
