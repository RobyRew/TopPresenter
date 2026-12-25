//
//  LiveSettings.swift
//  TopPresenter
//
//  Studio ▸ Live ▸ settings: the picture and its recordings, and at which
//  platforms the operator is signed in.
//

import SwiftUI

struct LiveSettings: View {
    @Environment(StreamStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SheetFrame(title: String(localized: "Settings of the stream", comment: "Title of a sheet"), text: String(localized: "What you sign in to shows its viewers and chat on this page, and can be answered from here.", comment: "Under the title — settings of the stream"), width: 560, height: 640) {
            Form {
                PictureSettings()
                YouTubeAccount()
                TwitchAccount()
                KickAccount()
                Section {} footer: {
                    Text(String(localized: "Facebook, Instagram, TikTok and Telegram do not let other programs read chat or viewers without an approval of their own: the picture goes there all the same.", comment: "Note — settings of the stream"))
                        .font(.system(size: 11)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
        } buttons: {
            Button(String(localized: "Done", comment: "Button")) { dismiss() }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
        }
    }
}

private struct PictureSettings: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        @Bindable var studio = studio
        @Bindable var broadcast = studio.broadcast
        Section(String(localized: "Picture and recording", comment: "Heading")) {
            Picker(String(localized: "Wide picture", comment: "Setting of the stream"), selection: $broadcast.quality) {
                ForEach(Broadcast.Quality.allCases, id: \.self) { quality in
                    let format = quality.format(.wide)
                    Text(verbatim: "\(format.height)p\(format.rate) · \((Double(format.bits) / 1_000_000).formatted()) Mbit/s").tag(quality)
                }
            }
            .disabled(!broadcast.shapesInUse.isEmpty)
            Toggle(String(localized: "Record the upright picture too", comment: "Setting of the recording"), isOn: $studio.recordsTall).disabled(broadcast.isRecording)
            LabeledContent(String(localized: "Recordings", comment: "Setting — the folder they are kept in")) {
                HStack(spacing: 10) {
                    if let folder = studio.folder { Button(folder.lastPathComponent) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }.buttonStyle(.link) }
                    Button(String(localized: "Choose a folder…", comment: "Button")) { studio.chooseFolder() }.disabled(broadcast.isRecording)
                }
            }
        }
    }
}

// MARK: - Accounts

/// The name of a platform, and whether it is connected.
private struct AccountHeader: View {
    let platform: StreamPlatform
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let isReady = !studio.accounts.rights(platform).isEmpty
        HStack(spacing: 6) {
            Text(platform.name)
            Spacer(minLength: 8)
            if isReady { Label(String(localized: "Connected", comment: "State of a platform"), systemImage: "checkmark.circle.fill").labelStyle(TightLabelStyle()).font(.system(size: 12)).foregroundStyle(Palette.meter) }
        }
    }
}

private struct AccountNote: View {
    let text: String
    var fault: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
            if let fault { Text(fault).foregroundStyle(Palette.warning) }
        }
        .font(.system(size: 11)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Signing in on the platform's own page, with a code.
private struct SignInRow: View {
    let platform: StreamPlatform
    var secret = ""
    let isReady: Bool
    @Binding var fault: String?
    @Environment(StreamStudio.self) private var studio
    @Environment(\.openURL) private var openURL
    @State private var code: LiveSignIn.Code?
    @State private var work: Task<Void, Never>?

    var body: some View {
        Group {
            if let code {
                LabeledContent(String(localized: "Type this code there", comment: "In the settings of the chat")) {
                    HStack(spacing: 10) {
                        Text(code.user).font(.system(size: 20, weight: .bold, design: .monospaced)).textSelection(.enabled)
                        if let page = page(code) {
                            Button(String(localized: "Copy and open the page", comment: "Button — of a sign-in code")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(code.user, forType: .string)
                                openURL(page)
                            }
                        }
                    }
                }
                HStack {
                    ProgressView(String(localized: "Waiting for \(platform.name)…", comment: "During a sign-in — name of the platform")).controlSize(.small)
                    Spacer()
                    Button(String(localized: "Cancel", comment: "Button")) { work?.cancel(); self.code = nil }
                }
            } else {
                Button(String(localized: "Sign in…", comment: "Button"), action: begin).disabled(!isReady || work != nil)
            }
        }
        .onDisappear { work?.cancel() }
    }

    /// Only a page of the platform is opened, whatever the answer says.
    private func page(_ code: LiveSignIn.Code) -> URL? {
        guard let url = URL(string: code.page), url.scheme == "https", let host = url.host()?.lowercased() else { return nil }
        let own = platform == .twitch ? ["twitch.tv"] : ["google.com", "youtube.com"]
        return own.contains { host == $0 || host.hasSuffix("." + $0) } ? url : nil
    }

    private func begin() {
        let entry = studio.accounts.signIn(platform, secret: secret)
        fault = nil
        work = Task {
            defer { work = nil }
            do {
                let new = try await entry.begin()
                guard !Task.isCancelled else { return }
                code = new
                let pass = try await entry.wait(for: new)
                guard !Task.isCancelled else { return }
                if !studio.accounts.set(pass, for: platform) { fault = String(localized: "macOS did not take the key into the keychain.", comment: "Error") }
            } catch {
                if !Task.isCancelled { fault = error.localizedDescription }
            }
            code = nil
        }
    }
}

private struct YouTubeAccount: View {
    @Environment(StreamStudio.self) private var studio
    @Environment(\.openURL) private var openURL
    @State private var onlyReads = false
    @State private var secret = ""
    @State private var key = ""
    @State private var fault: String?

    var body: some View {
        @Bindable var accounts = studio.accounts
        Section {
            if !accounts.googleName.isEmpty {
                LabeledContent(String(localized: "Signed in", comment: "In the settings of the chat")) {
                    HStack(spacing: 10) {
                        Text(accounts.googleName)
                        Button(String(localized: "Sign out", comment: "Button")) { accounts.set(nil, for: .youtube) }
                    }
                }
            } else {
                Picker(String(localized: "Way", comment: "Setting — how a platform is connected"), selection: $onlyReads) {
                    Text(String(localized: "Sign in: everything", comment: "Setting — how a platform is connected")).tag(false)
                    Text(String(localized: "With a key: only read", comment: "Setting — how a platform is connected")).tag(true)
                }
                .pickerStyle(.segmented).labelsHidden()
                if onlyReads {
                    TextField(String(localized: "Link to the broadcast", comment: "Field"), text: $accounts.youtubeLink, prompt: Text(verbatim: "https://youtube.com/live/…"))
                    SecureField(String(localized: "Key for Google's API", comment: "Field"), text: $key, prompt: Text(accounts.hasYouTubeKey ? String(localized: "Saved in the keychain", comment: "In the field of a stream key that is there already") : String(localized: "Paste it here", comment: "In an empty field")))
                        .onSubmit(keep)
                    if !key.isEmpty { Button(String(localized: "Save the key", comment: "Button"), action: keep) }
                } else {
                    TextField(String(localized: "Client ID", comment: "Field — of an app registered at Twitch"), text: $accounts.googleClient)
                    SecureField(String(localized: "Client secret", comment: "Field — of an app registered at a platform"), text: $secret)
                    SignInRow(platform: .youtube, secret: secret, isReady: ![accounts.googleClient, secret].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }, fault: $fault)
                }
                LabeledContent(String(localized: "Made at Google", comment: "Settings of the stream — where an id or a key comes from")) {
                    Button(String(localized: "Open the page", comment: "Button")) { openURL(URL(string: onlyReads ? "https://console.cloud.google.com/apis/library/youtube.googleapis.com" : "https://console.cloud.google.com/apis/credentials")!) }
                }
            }
        } header: { AccountHeader(platform: .youtube) } footer: {
            if accounts.googleName.isEmpty {
                AccountNote(text: onlyReads ? String(localized: "The link is another one for each service, the key stays. Switch on the “YouTube Data API v3” there and make an API key: it is free, and enough for two to five hours of chat a day.", comment: "Note in the settings of the chat")
                    : String(localized: "Once: switch on the “YouTube Data API v3” there and make an OAuth client of the type “TVs and limited input devices”. While Google lists the app as “Testing”, it asks for the sign-in again every seven days.", comment: "Note in the settings of the stream"), fault: fault)
            }
        }
        .onAppear { onlyReads = accounts.hasYouTubeKey }
    }

    private func keep() {
        let new = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty else { return }
        if studio.accounts.setYouTubeKey(new) { (key, fault) = ("", nil) } else { fault = String(localized: "macOS did not take the key into the keychain.", comment: "Error") }
    }
}

private struct TwitchAccount: View {
    @Environment(StreamStudio.self) private var studio
    @Environment(\.openURL) private var openURL
    @State private var fault: String?

    var body: some View {
        @Bindable var accounts = studio.accounts
        Section {
            if !accounts.twitchName.isEmpty {
                LabeledContent(String(localized: "Signed in", comment: "In the settings of the chat")) {
                    HStack(spacing: 10) {
                        Text(accounts.twitchName)
                        Button(String(localized: "Sign out", comment: "Button")) { accounts.set(nil, for: .twitch) }
                    }
                }
            } else {
                TextField(String(localized: "Client ID", comment: "Field — of an app registered at Twitch"), text: $accounts.twitchClient)
                SignInRow(platform: .twitch, isReady: !accounts.twitchClient.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, fault: $fault)
                LabeledContent(String(localized: "Made at Twitch", comment: "Settings of the stream — where an id or a key comes from")) {
                    Button(String(localized: "Open the page", comment: "Button")) { openURL(URL(string: "https://dev.twitch.tv/console/apps")!) }
                }
            }
        } header: { AccountHeader(platform: .twitch) } footer: {
            if accounts.twitchName.isEmpty {
                AccountNote(text: String(localized: "Register an app there once, of the type “Public”. You sign in on Twitch's own page: TopPresenter never sees your password.", comment: "Note in the settings of the stream"), fault: fault)
            }
        }
    }
}

private struct KickAccount: View {
    @Environment(StreamStudio.self) private var studio
    @Environment(\.openURL) private var openURL
    @State private var secret = ""
    @State private var fault: String?

    var body: some View {
        @Bindable var accounts = studio.accounts
        Section {
            TextField(String(localized: "Channel", comment: "Field — its name on a platform"), text: $accounts.kickChannel, prompt: Text(verbatim: "kick.com/…"))
            TextField(String(localized: "Client ID", comment: "Field — of an app registered at Twitch"), text: $accounts.kickClient)
            SecureField(String(localized: "Client secret", comment: "Field — of an app registered at a platform"), text: $secret, prompt: Text(accounts.hasKickSecret ? String(localized: "Saved in the keychain", comment: "In the field of a stream key that is there already") : ""))
                .onSubmit(keep)
            if !secret.isEmpty { Button(String(localized: "Save the key", comment: "Button"), action: keep) }
            LabeledContent(String(localized: "Made at Kick", comment: "Settings of the stream — where an id or a key comes from")) {
                Button(String(localized: "Open the page", comment: "Button")) { openURL(URL(string: "https://kick.com/settings/developer")!) }
            }
        } header: { AccountHeader(platform: .kick) } footer: {
            AccountNote(text: String(localized: "Kick tells viewers and title. Its chat is only sent to servers on the internet, not to a program on a Mac.", comment: "Note in the settings of the stream"), fault: fault)
        }
    }

    private func keep() {
        let new = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty else { return }
        if studio.accounts.setKickSecret(new) { (secret, fault) = ("", nil) } else { fault = String(localized: "macOS did not take the key into the keychain.", comment: "Error") }
    }
}
