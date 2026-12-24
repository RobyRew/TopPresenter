//
//  UpdatesSettings.swift
//  TopPresenter
//
//  Settings ▸ Actualizări — the user-facing controls for Sparkle: opt out of
//  automatic checks, pick the cadence, allow silent install, join the beta channel,
//  check now, and open the full Versions list (install, reinstall; older ones open their release page).
//

import SwiftUI

struct UpdatesSettings: View {
    @EnvironmentObject private var updater: UpdateController
    /// The page nobody needs before something is wrong.
    let openAdvanced: () -> Void
    @State private var showVersions = false
    @State private var clicks = 0
    @State private var lastClick = Date.distantPast

    private var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(v) (\(b))"
    }

    private var autoCheck: Binding<Bool> {
        Binding(get: { updater.automaticallyChecksForUpdates }, set: { updater.automaticallyChecksForUpdates = $0 })
    }
    private var autoDownload: Binding<Bool> {
        Binding(get: { updater.automaticallyDownloadsUpdates }, set: { updater.automaticallyDownloadsUpdates = $0 })
    }
    private var channel: Binding<UpdateChannel> {
        Binding(get: { updater.channel }, set: { updater.channel = $0 })
    }
    private var interval: Binding<TimeInterval> {
        Binding(get: { updater.updateCheckInterval }, set: { updater.updateCheckInterval = $0 })
    }

    var body: some View {
        if UpdateController.updatesConfigured {
            configured
        } else {
            ContentUnavailableView {
                Label(String(localized: "Actualizări neconfigurate", comment: "Updates not set up"), systemImage: "arrow.triangle.2.circlepath")
            } description: {
                Text(String(localized: "Cheia de semnare Sparkle nu e configurată încă. Vezi UPDATES.md pentru pașii unici de configurare.", comment: "Updates not configured detail"))
            }
        }
    }

    private func countClick() {
        clicks = Date.now.timeIntervalSince(lastClick) > 2 ? 1 : clicks + 1
        lastClick = .now
        guard clicks >= 10 else { return }
        clicks = 0
        openAdvanced()
    }

    @ViewBuilder private var configured: some View {
        Section {
            Toggle(String(localized: "Caută actualizări automat", comment: "Setting"), isOn: autoCheck)
            Picker(String(localized: "Frecvență", comment: "Setting"), selection: interval) {
                Text(String(localized: "La fiecare oră", comment: "Interval")).tag(TimeInterval(3600))
                Text(String(localized: "La 2 ore", comment: "Interval")).tag(TimeInterval(7200))
                Text(String(localized: "Zilnic", comment: "Interval")).tag(TimeInterval(86400))
                Text(String(localized: "Săptămânal", comment: "Interval")).tag(TimeInterval(604800))
            }
            .disabled(!autoCheck.wrappedValue)
            Toggle(String(localized: "Descarcă și instalează automat", comment: "Setting"), isOn: autoDownload)
                .disabled(!autoCheck.wrappedValue)
            // A choice between two things, not an opt-in: an operator who
            // wants stable builds only should be able to SEE that that is
            // what they have. The picker names the channel; the checkbox
            // only ever named the exception.
            Picker(String(localized: "Canal de actualizări", comment: "Setting — update channel"),
                   selection: channel) {
                ForEach(UpdateChannel.allCases) { c in
                    Text(c.localizedName).tag(c)
                }
            }
            .pickerStyle(.segmented)
            Text(channel.wrappedValue == .beta
                 ? String(localized: "Primești și versiunile beta — mai noi, mai puțin testate. Poți reveni oricând la Stabil.",
                          comment: "Setting hint — beta channel")
                 : String(localized: "Primești doar versiunile stabile.",
                          comment: "Setting hint — stable channel"))
                .font(.system(size: 12)).foregroundStyle(Palette.secondary)
        } header: {
            Text(String(localized: "Actualizări automate", comment: "Section"))
        } footer: {
            SettingsNote(String(localized: "Verificarea rulează la pornire și apoi la intervalul ales. Notificările sunt discrete — poți dezactiva oricând.", comment: "Updates footer"))
        }

        Section {
            HStack {
                Button(String(localized: "Caută acum", comment: "Button")) { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
                Spacer()
                if let d = updater.lastUpdateCheckDate {
                    Text(String(localized: "Ultima verificare: \(d.formatted(date: .abbreviated, time: .shortened))", comment: "Last check"))
                }
            }
            Button(String(localized: "Toate versiunile…", comment: "Button — all versions")) { showVersions = true }
            LabeledContent(String(localized: "Versiune curentă", comment: "Field"), value: appVersion)
                .contentShape(.rect)
                .onTapGesture(perform: countClick)
        }
        .sheet(isPresented: $showVersions) {
            VersionsView().environmentObject(updater)
        }
    }
}
