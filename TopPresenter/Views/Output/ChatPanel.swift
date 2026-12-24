//
//  ChatPanel.swift
//  TopPresenter
//
//  The lower part of the output column: what the viewers write, of all
//  platforms in one list, and the button that puts one message on the picture.
//

import SwiftUI

struct ChatPanel: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @State private var position = ScrollPosition(edge: .bottom)
    @State private var isAtEnd = true
    /// How many there were when the operator scrolled up.
    @State private var seen = 0

    var body: some View {
        let chat = studio.chat
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ForEach(ChatPlatform.allCases.filter { chat.isSetUp($0) || chat.state($0) != .off }, id: \.self) { platform in
                    ChatStateMark(name: platform.name, state: chat.state(platform))
                }
                Spacer(minLength: 0)
                menu
            }
            .frame(height: 32)
            .padding(.leading, 16).padding(.trailing, 7)
            if let message = studio.onPicture { onPicture(message) }
            if chat.messages.isEmpty {
                Text(hint(chat)).font(.system(size: 12)).foregroundStyle(Palette.secondary).multilineTextAlignment(.center)
                    .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                list(chat.messages)
            }
        }
        .onAppear { chat.isSeen = true }
        .onDisappear { chat.isSeen = false }
    }

    private func hint(_ chat: ChatDesk) -> String {
        chat.states.values.contains { $0.isTrying } ? String(localized: "What viewers write appears here.", comment: "In the empty chat")
            : String(localized: "The chat is read from “Go live” on. It can also be switched on by itself, under Studio, Stream.", comment: "In the empty chat")
    }

    // MARK: - The list

    private func list(_ messages: [ChatMessage]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { ForEach(messages) { ChatRow(message: $0) } }
                .padding(.horizontal, 8).padding(.bottom, 8)
        }
        .scrollPosition($position)
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.containerSize.height >= $0.contentSize.height - 40 } action: { _, new in
            isAtEnd = new
            if new { seen = messages.count }
        }
        // Whoever reads further up is not pulled down.
        .onChange(of: messages.last?.id) { if isAtEnd { position.scrollTo(edge: .bottom) } }
        .overlay(alignment: .bottom) {
            if !isAtEnd {
                Button(String(localized: "To the newest", comment: "Button — the end of the chat"), systemImage: "arrow.down") { withAnimation(Motion.quick) { position.scrollTo(edge: .bottom) } }
                    .buttonStyle(.smallTile).padding(.bottom, 10)
                    .background(Palette.panel.opacity(0.9), in: .rect(cornerRadius: Corner.small, style: .continuous).inset(by: -2))
            }
        }
    }

    private func onPicture(_ message: ChatMessage) -> some View {
        let refused = studio.refusals(of: message)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "tv").foregroundStyle(Palette.live)
                Text("\(message.author): \(message.text)").font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Button(String(localized: "Take away", comment: "Button — a message of the chat, off the picture")) { studio.put(nil) }.buttonStyle(.smallTile)
            }
            if let name = refused.values.sorted().first {
                Text(String(localized: "Not on the picture for \(name): its rules allow no messages of other platforms.", comment: "Note under a message of the chat"))
                    .font(.system(size: 11)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(Palette.raised, in: .rect(cornerRadius: Corner.small, style: .continuous))
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    private var menu: some View {
        @Bindable var studio = studio
        return Menu {
            Section(String(localized: "Messages also appear on", comment: "Menu — besides the stream, a list of screens follows")) {
                Toggle(String(localized: "Room", comment: "The main screen, that people look at"), isOn: isOn(Layers.room))
                ForEach(pm.screens.all.filter { $0.stream == nil }) { screen in Toggle(screen.name, isOn: isOn(screen.id)) }
            }
            Divider()
            Button(String(localized: "Empty the list", comment: "Menu — the chat"), systemImage: "trash") { studio.chat.clear() }
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
    }

    private func isOn(_ screen: UUID) -> Binding<Bool> {
        Binding(get: { studio.messageScreens.contains(screen) }, set: { if $0 { studio.messageScreens.insert(screen) } else { studio.messageScreens.remove(screen) } })
    }
}

private struct ChatRow: View {
    let message: ChatMessage
    @Environment(StreamStudio.self) private var studio
    @State private var isOver = false

    var body: some View {
        let isShown = studio.onPicture?.id == message.id
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(message.author).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if let sign { Image(systemName: sign).font(.system(size: 9)).accessibilityLabel(role) }
                    Text("\(message.platform.name) · \(message.time.formatted(date: .omitted, time: .shortened))").font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1).fixedSize()
                }
                Text(message.text).font(.system(size: 13)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { studio.put(isShown ? nil : message) } label: { Image(systemName: "tv").font(.system(size: 12)).foregroundStyle(isShown ? Palette.live : isOver ? Palette.ink : Palette.secondary) }
                .buttonStyle(.quiet)
                .help(isShown ? String(localized: "Take away", comment: "Button — a message of the chat, off the picture") : String(localized: "Show on the picture", comment: "Button — a message of the chat"))
                .accessibilityLabel(String(localized: "Show on the picture", comment: "Button — a message of the chat"))
                .accessibilityAddTraits(isShown ? .isSelected : [])
        }
        .padding(.leading, 8).padding(.vertical, 6)
        .background(isOver || isShown ? Palette.raised : .clear, in: .rect(cornerRadius: Corner.small, style: .continuous))
        .onHover { isOver = $0 }
    }

    private var sign: String? { switch message.role { case .viewer: nil; case .moderator: "shield.fill"; case .owner: "star.fill" } }
    private var role: String {
        message.role == .owner ? String(localized: "Owner of the channel", comment: "Accessibility — who writes in the chat") : String(localized: "Moderator", comment: "Accessibility — who writes in the chat")
    }
}

/// A dot and a name; what is wrong is its tooltip.
private struct ChatStateMark: View {
    let name: String
    let state: ChatDesk.State

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(state.isWarning ? Palette.warning : state == .reading ? Palette.meter : Palette.secondary).frame(width: 6, height: 6)
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.secondary)
        }
        .help(state.words)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue(state.words)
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
