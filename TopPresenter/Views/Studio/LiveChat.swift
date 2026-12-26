//
//  LiveChat.swift
//  TopPresenter
//
//  Those who watch: what they write, on all platforms in one list or on one,
//  and what is answered. Above it the question that is put to them.
//

import SwiftUI

struct LiveChat: View {
    @Binding var focus: LiveFocus?
    let settings: () -> Void
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @State private var asksAQuestion = false
    /// "Answer" was pressed here, on the same message too: the field takes the
    /// keyboard, and not the one in the other window that shows the chat.
    @State private var timesAnswered = 0
    /// Somebody is about to be shut out for good.
    @State private var unwanted: ChatMessage?

    private var platforms: [ChatPlatform] { ChatPlatform.allCases.filter { studio.chat.isSetUp($0) || studio.chat.state($0) != .off } }
    /// The one whose chat is shown alone. Another platform that is chosen may
    /// have none that can be read: then it is all of them.
    private var only: ChatPlatform? { focus.flatMap { ChatPlatform($0.platform) }.flatMap { platforms.contains($0) ? $0 : nil } }

    var body: some View {
        let chat = studio.chat, only = only, platforms = platforms
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(String(localized: "Chat", comment: "Tab, heading — messages of the viewers of a stream")).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 8)
                if studio.polls.running == nil, !platforms.isEmpty {
                    Button(String(localized: "Ask the viewers", comment: "Button — a question with answers to choose from"), systemImage: "chart.bar.xaxis") { asksAQuestion = true }.buttonStyle(.quiet)
                        .popover(isPresented: $asksAQuestion, arrowEdge: .bottom) { PollEditor(only: only) { asksAQuestion = false } }
                }
                menu(platforms)
            }
            .frame(height: 28)
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 12)
            if platforms.count > 1 { choice(platforms, only).padding(.horizontal, 14).padding(.bottom, 10) } else if let one = platforms.first, chat.state(one) != .reading { state(one).padding(.horizontal, 14).padding(.bottom, 10) }
            line
            if let running = studio.polls.running {
                PollStand(running: running, only: only)
                line
            }
            if let message = studio.onPicture {
                onPicture(message)
                line
            }
            if platforms.isEmpty { connect } else {
                ChatList(messages: only.map { one in chat.messages.filter { $0.platform == one } } ?? chat.messages, showsPlatform: only == nil && platforms.count > 1, answer: { message in
                    chat.answered = message
                    timesAnswered += 1
                }, shutOut: { unwanted = $0 })
                line
                ChatWriter(only: only, timesAnswered: timesAnswered, settings: settings)
            }
        }
        .frame(maxHeight: .infinity)
        .background(Palette.panel)
        .onAppear { chat.look(true) }
        .onDisappear { chat.look(false) }
        .confirmationDialog(String(localized: "Shut \(unwanted?.author ?? "") out?", comment: "Dialog title — of the chat of a platform, for good"), isPresented: Binding(get: { unwanted != nil }, set: { if !$0 { unwanted = nil } }), presenting: unwanted) { message in
            Button(String(localized: "Shut out", comment: "Dialog button — of the chat of a platform, for good"), role: .destructive) { Task { await chat.shutOut(message, for: nil) } }
        } message: { message in
            Text(String(localized: "For good, from the chat on \(message.platform.name). It can be undone only there.", comment: "Dialog message — somebody is shut out of the chat"))
        }
    }

    private var line: some View { Rectangle().fill(Palette.hairline).frame(height: 1) }

    // MARK: - Whose

    private func choice(_ platforms: [ChatPlatform], _ only: ChatPlatform?) -> some View {
        HStack(spacing: 6) {
            chip(String(localized: "All", comment: "Choice — the chats of all platforms"), nil, isOn: only == nil) { focus = nil }
            ForEach(platforms, id: \.self) { platform in
                chip(platform.name, studio.chat.state(platform), isOn: only == platform) { focus = LiveFocus(platform: platform.stream) }
            }
            Spacer(minLength: 0)
        }
    }

    private func chip(_ name: String, _ state: ChatDesk.State?, isOn: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 5) {
                if let state { Circle().fill(state.isWarning ? Palette.warning : state == .reading ? Palette.meter : Palette.secondary.opacity(0.6)).frame(width: 6, height: 6) }
                Text(name)
            }
        }
        .buttonStyle(.tile(isOn: isOn))
        .help(state?.words ?? "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityValue(state?.words ?? "")
    }

    private func state(_ platform: ChatPlatform) -> some View {
        let state = studio.chat.state(platform)
        return Text("\(platform.name): \(state.words)").font(.system(size: 12)).foregroundStyle(state.isWarning ? Palette.warning : Palette.secondary)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connect: some View {
        VStack(spacing: 14) {
            Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 28)).foregroundStyle(Palette.secondary)
            Text(String(localized: "Read and answer what the viewers write, count them, and ask them questions.", comment: "In the empty chat"))
                .font(.system(size: 13)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button(String(localized: "Connect an account…", comment: "Button — of YouTube, Twitch or Kick"), action: settings).buttonStyle(.tile)
            Text(String(localized: "YouTube and Twitch let other programs do this. Facebook, Instagram, TikTok, X and Telegram show their chat only on their own pages.", comment: "In the empty chat"))
                .font(.system(size: 11)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - On the picture

    private func onPicture(_ message: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "tv").foregroundStyle(Palette.live)
                Text("\(message.author): \(message.text)").font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Button(String(localized: "Take away", comment: "Button — a message of the chat, off the picture")) { studio.put(nil) }.buttonStyle(.smallTile)
            }
            if let name = studio.refusals(of: message).values.sorted().first { RefusalNote(name: name) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func menu(_ platforms: [ChatPlatform]) -> some View {
        Menu {
            ForEach(platforms, id: \.self) { platform in
                Toggle(String(localized: "Read \(platform.name) now", comment: "Menu — the chat, also without the stream"), isOn: Binding(get: { studio.chat.state(platform).isTrying }, set: { studio.chat.turn(platform, $0) }))
            }
            Section(String(localized: "Messages also appear on", comment: "Menu — besides the stream, a list of screens follows")) {
                Toggle(String(localized: "Room", comment: "The main screen, that people look at"), isOn: isOn(Layers.room))
                ForEach(pm.screens.all.filter { $0.stream == nil }) { screen in Toggle(screen.name, isOn: isOn(screen.id)) }
            }
            Divider()
            Button(String(localized: "Accounts…", comment: "Menu"), systemImage: "person.crop.circle", action: settings)
            Button(String(localized: "Empty the list", comment: "Menu — the chat"), systemImage: "trash") { studio.chat.clear() }.disabled(studio.chat.messages.isEmpty)
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
    }

    private func isOn(_ screen: UUID) -> Binding<Bool> {
        Binding(get: { studio.messageScreens.contains(screen) }, set: { if $0 { studio.messageScreens.insert(screen) } else { studio.messageScreens.remove(screen) } })
    }
}

/// Twitch and TikTok forbid it in their rules.
struct RefusalNote: View {
    let name: String
    var body: some View {
        Text(String(localized: "Not on the picture for \(name): its rules allow no messages of other platforms.", comment: "Note under a message of the chat"))
            .font(.system(size: 11)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - The list

private struct ChatList: View {
    let messages: [ChatMessage]
    let showsPlatform: Bool
    let answer: (ChatMessage) -> Void
    let shutOut: (ChatMessage) -> Void
    @Environment(StreamStudio.self) private var studio
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var isAtEnd = true

    var body: some View {
        if messages.isEmpty {
            Text(studio.chat.states.values.contains { $0.isTrying } ? String(localized: "What viewers write appears here.", comment: "In the empty chat")
                 : String(localized: "The chat is read from “Go live” on. It can also be switched on by itself, in the menu above.", comment: "In the empty chat"))
                .font(.system(size: 12)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
                .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(messages) { ChatRow(message: $0, showsPlatform: showsPlatform, answer: answer, shutOut: shutOut) } }
                    .padding(.horizontal, 6).padding(.vertical, 8)
            }
            .scrollPosition($position)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.containerSize.height >= $0.contentSize.height - 40 } action: { _, new in isAtEnd = new }
            // Whoever reads further up is not pulled down.
            .onChange(of: messages.last?.id) { if isAtEnd { position.scrollTo(edge: .bottom) } }
            .overlay(alignment: .bottom) {
                if !isAtEnd {
                    Button { withAnimation(Motion.quick) { position.scrollTo(edge: .bottom) } } label: {
                        Label(String(localized: "To the newest", comment: "Button — the end of the chat"), systemImage: "arrow.down").font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 28)
                    }
                    .buttonStyle(.plain).floatingSurface(in: .capsule).padding(.bottom, 10)
                }
            }
        }
    }
}

private struct ChatRow: View {
    let message: ChatMessage
    let showsPlatform: Bool
    let answer: (ChatMessage) -> Void
    let shutOut: (ChatMessage) -> Void
    @Environment(StreamStudio.self) private var studio
    @State private var isOver = false

    var body: some View {
        let isShown = studio.onPicture?.id == message.id, chat = studio.chat
        VStack(alignment: .leading, spacing: 2) {
            if let answers = message.answers { Label(answers, systemImage: "arrowshape.turn.up.left").labelStyle(TightLabelStyle()).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1) }
            HStack(spacing: 5) {
                Text(message.author).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if let sign { Image(systemName: sign).font(.system(size: 9)).accessibilityLabel(role) }
                Text(showsPlatform ? "\(message.platform.name) · \(time)" : time).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1).fixedSize()
            }
            if let gift = message.gift { Badge(gift, systemImage: "gift") }
            Text(message.text).font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(isOver || isShown ? Palette.raisedHover : .clear, in: .rect(cornerRadius: Corner.small, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if isOver || isShown { tools(isShown, chat) }
        }
        .onHover { isOver = $0 }
        .contextMenu { actions(isShown, chat) }
        .accessibilityElement(children: .combine)
        .accessibilityActions { actions(isShown, chat) }
    }

    private var time: String { message.time.formatted(date: .omitted, time: .shortened) }

    private func tools(_ isShown: Bool, _ chat: ChatDesk) -> some View {
        HStack(spacing: 0) {
            Button { studio.put(isShown ? nil : message) } label: { Image(systemName: "tv").foregroundStyle(isShown ? Palette.live : Palette.ink) }
                .help(isShown ? String(localized: "Take away", comment: "Button — a message of the chat, off the picture") : String(localized: "Show on the picture", comment: "Button — a message of the chat"))
            if chat.writable.contains(message.platform) {
                Button { answer(message) } label: { Image(systemName: "arrowshape.turn.up.left") }.help(String(localized: "Answer", comment: "Button — a message of the chat"))
            }
            if chat.isMine(message.platform) {
                Menu { moderation(chat) } label: { Image(systemName: "ellipsis") }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
            }
        }
        .buttonStyle(.quiet)
        .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.hairline) }
        .padding(3)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func actions(_ isShown: Bool, _ chat: ChatDesk) -> some View {
        Button(isShown ? String(localized: "Take away", comment: "Button — a message of the chat, off the picture") : String(localized: "Show on the picture", comment: "Button — a message of the chat"), systemImage: "tv") { studio.put(isShown ? nil : message) }
        if chat.writable.contains(message.platform) { Button(String(localized: "Answer", comment: "Button — a message of the chat"), systemImage: "arrowshape.turn.up.left") { answer(message) } }
        if chat.isMine(message.platform) {
            Divider()
            moderation(chat)
        }
    }

    @ViewBuilder private func moderation(_ chat: ChatDesk) -> some View {
        Button(String(localized: "Delete the message", comment: "Menu — out of the chat of the platform"), systemImage: "trash", role: .destructive) { Task { await chat.delete(message) } }
        // The owner cannot be shut out.
        if message.role != .owner, !message.authorID.isEmpty {
            Button(String(localized: "Silence \(message.author) for 10 minutes", comment: "Menu — in the chat of the platform"), systemImage: "speaker.slash") { Task { await chat.shutOut(message, for: 600) } }
            Button(String(localized: "Shut \(message.author) out…", comment: "Menu — for good, of the chat of the platform"), systemImage: "nosign", role: .destructive) { shutOut(message) }
        }
    }

    private var sign: String? { switch message.role { case .viewer: nil; case .moderator: "shield.fill"; case .owner: "star.fill" } }
    private var role: String {
        message.role == .owner ? String(localized: "Owner of the channel", comment: "Accessibility — who writes in the chat") : String(localized: "Moderator", comment: "Accessibility — who writes in the chat")
    }
}

// MARK: - Writing

private struct ChatWriter: View {
    let only: ChatPlatform?
    let timesAnswered: Int
    let settings: () -> Void
    @Environment(StreamStudio.self) private var studio
    @FocusState private var isWriting: Bool

    private var goals: Set<ChatPlatform> {
        let all = Set(studio.chat.writable)
        return studio.chat.answered.map { all.intersection([$0.platform]) } ?? only.map { all.intersection([$0]) } ?? all
    }

    var body: some View {
        @Bindable var chat = studio.chat
        let goals = goals, text = chat.draft
        VStack(alignment: .leading, spacing: 8) {
            if let answered = chat.answered {
                HStack(spacing: 6) {
                    Image(systemName: "arrowshape.turn.up.left").font(.system(size: 11))
                    Text("\(answered.author): \(answered.text)").font(.system(size: 12)).lineLimit(1)
                    Spacer(minLength: 4)
                    Button(String(localized: "Cancel", comment: "Button"), systemImage: "xmark") {
                        chat.answered = nil
                        if chat.draft.isEmpty { isWriting = false }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.quiet)
                }
                .foregroundStyle(Palette.secondary)
            }
            if goals.isEmpty {
                HStack {
                    Text(String(localized: "To write, sign in instead of using a key.", comment: "In place of the field of the chat")).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button(String(localized: "Sign in…", comment: "Button"), action: settings).buttonStyle(.smallTile)
                }
            } else {
                let most = goals.map(\.most).min() ?? 200, left = most - text.count
                HStack(alignment: .bottom, spacing: 8) {
                    TextField(prompt(goals), text: $chat.draft, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(.system(size: 13)).focused($isWriting).onSubmit(send)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Palette.stage, in: .rect(cornerRadius: Corner.control, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(isWriting ? Palette.secondary : Palette.hairline) }
                        .contentShape(.rect)
                        .onTapGesture { isWriting = true }
                    Button(String(localized: "Send", comment: "Button — a message into the chat"), systemImage: "paperplane.fill", action: send).labelStyle(.iconOnly).buttonStyle(.smallTile)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || left < 0 || chat.isSending)
                }
                // With the first letter it is gone from the field.
                if !text.isEmpty, chat.writable.count > 1 { Text(prompt(goals)).font(.system(size: 11)).foregroundStyle(Palette.secondary) }
                if left < 30 {
                    Text(String(localized: "Letters left: \(left)", comment: "Under the field of the chat")).font(.system(size: 11)).monospacedDigit().foregroundStyle(left < 0 ? Palette.warning : Palette.secondary)
                }
            }
            if let fault = chat.fault {
                HStack(alignment: .top, spacing: 6) {
                    Text(fault).font(.system(size: 11)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button(String(localized: "Close", comment: "Button"), systemImage: "xmark") { chat.forgetFault() }.labelStyle(.iconOnly).buttonStyle(.quiet)
                }
            }
        }
        .padding(12)
        // One message follows another, with Return and with the button.
        .typingArea(answers: .return)
        .onChange(of: timesAnswered) { isWriting = true }
    }

    private func prompt(_ goals: Set<ChatPlatform>) -> String {
        String(localized: "Write to \(ChatPlatform.allCases.filter(goals.contains).map(\.name).formatted(.list(type: .and)))", comment: "In the empty field of the chat — names of platforms")
    }

    /// What could not be sent stays in the field.
    private func send() {
        let chat = studio.chat, said = chat.draft, goals = goals, to = chat.answered
        guard !said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, said.count <= goals.map(\.most).min() ?? 200, !chat.isSending else { return }
        Task {
            if await chat.send(said, to: goals, answering: to) {
                if chat.draft == said { chat.draft = "" }
                if chat.answered?.id == to?.id { chat.answered = nil }
            }
        }
    }
}

extension ChatDesk.State {
    var isWarning: Bool { switch self { case .waiting, .failed: true; default: false } }

    var words: String {
        switch self {
        case .off: String(localized: "Not read now", comment: "State of a chat")
        case .connecting: String(localized: "Connecting…", comment: "State of a destination")
        case .reading: String(localized: "Is being read", comment: "State of a chat")
        case .waiting(let reason): String(localized: "Tried again by itself. \(reason)", comment: "State of a chat — with the reason")
        case .ended: String(localized: "The broadcast is over", comment: "State of a chat")
        case .failed(let reason): reason
        }
    }
}
