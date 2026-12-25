//
//  TwitchChat.swift
//  TopPresenter
//
//  Reads the chat of the channel that is signed in. Twitch asks for a sign-in
//  even to read.
//

import Foundation

nonisolated struct TwitchChat: Sendable {
    let live: TwitchLive

    /// One message of the socket.
    struct Envelope: Decodable {
        struct Metadata: Decodable { var message_type: String; var message_timestamp: String?; var subscription_type: String? }
        struct Payload: Decodable {
            struct Session: Decodable { var id: String; var keepalive_timeout_seconds: Double? }
            struct Subscription: Decodable { var status: String? }
            struct Event: Decodable {
                struct Message: Decodable { var text: String }
                struct Badge: Decodable { var set_id: String }
                struct Cheer: Decodable { var bits: Int }
                struct Reply: Decodable { var parent_user_name: String? }
                var message_id: String?
                var chatter_user_id: String?
                var chatter_user_name: String?
                var target_user_id: String?
                var message: Message?
                var badges: [Badge]?
                var cheer: Cheer?
                var reply: Reply?
            }
            var session: Session?
            var subscription: Subscription?
            var event: Event?
        }
        var metadata: Metadata
        var payload: Payload

        var chat: ChatEvent? {
            guard metadata.message_type == "notification", let event = payload.event else { return nil }
            if metadata.subscription_type == "channel.chat.clear_user_messages" { return event.target_user_id.map { .removedAuthor($0) } }
            guard let id = event.message_id else { return nil }
            if metadata.subscription_type == "channel.chat.message_delete" { return .removed("twitch " + id) }
            guard let author = event.chatter_user_name, var text = event.message?.text else { return nil }
            // What somebody does ("/me waves") comes between two control signs.
            if text.hasPrefix("\u{1}ACTION") { text = text.dropFirst(7).trimmingCharacters(in: CharacterSet(charactersIn: "\u{1} ")) }
            let badges = Set((event.badges ?? []).map(\.set_id))
            return .messages([ChatMessage(id: "twitch " + id, platform: .twitch, author: author, authorID: event.chatter_user_id ?? "", text: text,
                                          role: badges.contains("broadcaster") ? .owner : badges.contains("moderator") ? .moderator : .viewer,
                                          gift: event.cheer.map { "\($0.bits) bits" }, answers: event.reply?.parent_user_name)])
        }
    }

    @concurrent
    func read(_ tell: @escaping @Sendable (ChatEvent) async -> Void) async throws {
        let address = URL(string: "wss://eventsub.wss.twitch.tv/ws")!
        while !Task.isCancelled {
            let socket = URLSession.shared.webSocketTask(with: address)
            socket.resume()
            defer { socket.cancel(with: .goingAway, reason: nil) }
            var patience = 20.0, isClosing = false
            while !isClosing {
                guard let envelope = try await Self.message(from: socket, within: patience) else { continue }
                switch envelope.metadata.message_type {
                case "session_welcome":
                    guard let session = envelope.payload.session else { continue }
                    // Twice the time it says it is silent at the most.
                    patience = (session.keepalive_timeout_seconds ?? 10) * 2
                    try await subscribe(to: "channel.chat.message", session.id)
                    // Without these it is read all the same.
                    for type in ["channel.chat.message_delete", "channel.chat.clear_user_messages"] { try? await subscribe(to: type, session.id) }
                    await tell(.connected)
                // Twitch closes this line soon. A new one from the beginning, in
                // place of the address it names: that one has to be entered
                // while this one is still open.
                case "session_reconnect": isClosing = true
                case "revocation": throw ChatFault(text: String(localized: "Twitch asks for a new sign-in.", comment: "Error — chat of a stream"))
                default: if let event = envelope.chat { await tell(event) }
                }
            }
        }
    }

    /// nil: something that is not known here. Silence for too long is an end.
    private static func message(from socket: URLSessionWebSocketTask, within seconds: Double) async throws -> Envelope? {
        let received = try await withThrowingTaskGroup(of: URLSessionWebSocketTask.Message?.self) { group in
            group.addTask { try await socket.receive() }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                socket.cancel(with: .goingAway, reason: nil)
                return nil
            }
            defer { group.cancelAll() }
            return try await group.next() ?? nil
        }
        switch received {
        case .string(let text): return try? JSONDecoder().decode(Envelope.self, from: Data(text.utf8))
        case .data(let data): return try? JSONDecoder().decode(Envelope.self, from: data)
        case nil: throw URLError(.timedOut)
        @unknown default: return nil
        }
    }

    private func subscribe(to type: String, _ session: String) async throws {
        let user = await live.keeper.now().user
        try await live.send("POST", "eventsub/subscriptions", body: [
            "type": type, "version": "1",
            "condition": ["broadcaster_user_id": user, "user_id": user],
            "transport": ["method": "websocket", "session_id": session],
        ])
    }
}
