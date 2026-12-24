//
//  ChatSources.swift
//  TopPresenter
//
//  Studio ▸ Stream: whose chat is read, and what has to be there for it.
//

import SwiftUI

struct ChatSources: View {
    @Environment(StreamStudio.self) private var studio
    @State private var setUp: ChatPlatform?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Chat", comment: "Tab, heading — messages of the viewers of a stream")).font(.system(size: 15, weight: .semibold))
                Text(String(localized: "In one list, on the right of every page. Other platforms cannot be read here yet.", comment: "Beside the heading of the chat"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
            }
            VStack(spacing: 0) {
                ForEach(ChatPlatform.allCases, id: \.self) { platform in
                    if platform != ChatPlatform.allCases.first { Rectangle().fill(Palette.hairline).frame(height: 1) }
                    row(platform)
                }
            }
            .padding(.horizontal, 14)
            .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
        }
        .sheet(item: $setUp) { ChatSetup(platform: $0) }
    }

    private func row(_ platform: ChatPlatform) -> some View {
        let chat = studio.chat, state = chat.state(platform), isSetUp = chat.isSetUp(platform)
        return HStack(spacing: 12) {
            Toggle(platform.name, isOn: Binding(get: { state.isTrying }, set: { if $0 { chat.start(platform) } else { chat.stop(platform) } }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden().disabled(!isSetUp && !state.isTrying)
            Text(platform.name).font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 8)
            Text(isSetUp || state != .off ? state.words : String(localized: "Not set up", comment: "State of a chat"))
                .font(.system(size: 12)).foregroundStyle(state.isWarning ? Palette.warning : Palette.secondary).lineLimit(2).multilineTextAlignment(.trailing)
                .frame(maxWidth: 420, alignment: .trailing)
            Button(isSetUp ? String(localized: "Change…", comment: "Button") : String(localized: "Set up…", comment: "Button")) { setUp = platform }.buttonStyle(.smallTile)
        }
        .frame(minHeight: 48)
    }
}

extension ChatPlatform: Identifiable { var id: Self { self } }

private struct ChatSetup: View {
    let platform: ChatPlatform
    @Environment(StreamStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var link = ""
    @State private var key = ""
    @State private var fault: String?
    @State private var code: TwitchSignIn.Code?
    @State private var signingIn: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            Form { if platform == .youtube { youtube } else { twitch } }
                .formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                Spacer()
                if platform == .youtube {
                    Button(String(localized: "Cancel", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save", comment: "Button")) { save() }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
                        .disabled(!link.isEmpty && YouTubeChat.video(in: link) == nil)
                } else {
                    Button(String(localized: "Done", comment: "Button")) { dismiss() }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
                }
            }
            .padding(16)
        }
        .frame(width: 480, height: 400)
        .background(Palette.panel)
        .onAppear {
            link = studio.chat.youtubeLink
            if platform == .twitch { studio.chat.readTwitch() }
        }
        .onDisappear { signingIn?.cancel() }
    }

    private var title: some View { Text(platform.name).font(.system(size: 17, weight: .bold)).foregroundStyle(.primary) }

    private func note(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
            if let fault { Text(fault).foregroundStyle(Palette.warning) }
        }
        .font(.system(size: 11)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - YouTube

    @ViewBuilder private var youtube: some View {
        Section {
            TextField(String(localized: "Link to the broadcast", comment: "Field"), text: $link, prompt: Text(verbatim: "https://youtube.com/live/…"))
            SecureField(String(localized: "Key for Google's API", comment: "Field"), text: $key,
                        prompt: Text(studio.chat.hasYouTubeKey ? String(localized: "Saved in the keychain", comment: "In the field of a stream key that is there already") : String(localized: "Paste it here", comment: "In an empty field")))
            LabeledContent(String(localized: "The key is made at Google", comment: "In the settings of the chat")) {
                Button(String(localized: "Open the page", comment: "Button")) { openURL(URL(string: "https://console.cloud.google.com/apis/library/youtube.googleapis.com")!) }
            }
        } header: { title } footer: {
            note(String(localized: "The link is another one for each service, the key stays. Switch on the “YouTube Data API v3” there and make an API key: it is free, and enough for two to five hours of chat a day.", comment: "Note in the settings of the chat"))
        }
    }

    private func save() {
        let new = key.trimmingCharacters(in: .whitespacesAndNewlines), isRunning = studio.chat.state(.youtube).isTrying
        if !new.isEmpty, !studio.chat.setYouTubeKey(new) {
            fault = String(localized: "macOS did not take the key into the keychain.", comment: "Error")
            return
        }
        studio.chat.youtubeLink = link.trimmingCharacters(in: .whitespacesAndNewlines)
        // Another broadcast.
        if isRunning { if studio.chat.isSetUp(.youtube) { studio.chat.start(.youtube) } else { studio.chat.stop(.youtube) } }
        dismiss()
    }

    // MARK: - Twitch

    @ViewBuilder private var twitch: some View {
        @Bindable var chat = studio.chat
        if let pass = chat.twitch {
            Section {
                LabeledContent(String(localized: "Signed in", comment: "In the settings of the chat")) { Text(pass.login) }
                Button(String(localized: "Sign out", comment: "Button")) { chat.setTwitch(nil) }
            } header: { title }
        } else {
            Section {
                TextField(String(localized: "Client ID", comment: "Field — of an app registered at Twitch"), text: $chat.twitchClient)
                if let code {
                    LabeledContent(String(localized: "Type this code there", comment: "In the settings of the chat")) {
                        HStack(spacing: 10) {
                            Text(code.user_code).font(.system(size: 20, weight: .bold, design: .monospaced)).textSelection(.enabled)
                            Button(String(localized: "Open the page", comment: "Button")) { if let page = code.page { openURL(page) } }
                        }
                    }
                    ProgressView(String(localized: "Waiting for Twitch…", comment: "In the settings of the chat")).controlSize(.small)
                } else {
                    Button(String(localized: "Sign in…", comment: "Button")) { signIn() }
                        .disabled(chat.twitchClient.trimmingCharacters(in: .whitespaces).isEmpty)
                    LabeledContent(String(localized: "The ID is made at Twitch", comment: "In the settings of the chat")) {
                        Button(String(localized: "Open the page", comment: "Button")) { openURL(URL(string: "https://dev.twitch.tv/console/apps")!) }
                    }
                }
            } header: { title } footer: {
                note(String(localized: "Register an app there once, of the type “Public”. You sign in on Twitch's own page: TopPresenter never sees your password, and may only read the chat.", comment: "Note in the settings of the chat"))
            }
        }
    }

    private func signIn() {
        let entry = TwitchSignIn(client: studio.chat.twitchClient.trimmingCharacters(in: .whitespacesAndNewlines))
        fault = nil
        signingIn = Task {
            do {
                let new = try await entry.begin()
                code = new
                let pass = try await entry.wait(for: new)
                if !studio.chat.setTwitch(pass) { fault = String(localized: "macOS did not take the key into the keychain.", comment: "Error") }
            } catch {
                if !Task.isCancelled { fault = error.localizedDescription }
            }
            code = nil
        }
    }
}

private extension TwitchSignIn.Code {
    /// Only a page of Twitch is opened, whatever the answer says.
    var page: URL? {
        guard let url = URL(string: verification_uri), url.scheme == "https", let host = url.host(), host == "twitch.tv" || host.hasSuffix(".twitch.tv") else { return nil }
        return url
    }
}
