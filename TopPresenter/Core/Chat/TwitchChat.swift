//
//  TwitchChat.swift
//  TopPresenter
//
//  Reads the chat of the channel that is signed in. Twitch asks for a sign-in
//  even to read: the operator types a short code on Twitch's own page, and this
//  app never sees a password.
//

import Foundation

/// What Twitch gives after the sign-in. Kept in the keychain.
nonisolated struct TwitchPass: Codable, Equatable, Sendable {
    var client: String
    var access: String
    var refresh: String
    var login = ""
    var user = ""
}

nonisolated struct TwitchSignIn: Sendable {
    let client: String
    var load: @Sendable (URLRequest) async throws -> (Data, Int) = YouTubeChat.fromTheInternet

    struct Code: Decodable, Sendable {
        var device_code: String
        var user_code: String
        var verification_uri: String
        var interval: Double
        var expires_in: Double
    }
    private struct Tokens: Decodable { var access_token: String, refresh_token: String }
    private struct Owner: Decodable { var login: String, user_id: String }
    private struct Fault: Decodable { var message: String? }

    private static let scope = "user:read:chat"

    private func post(_ path: String, _ fields: [String: String]) async throws -> (Data, Int) {
        var request = URLRequest(url: URL(string: "https://id.twitch.tv/oauth2/" + path)!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var plain = CharacterSet.alphanumerics
        plain.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }.joined(separator: "&").utf8)
        return try await load(request)
    }

    private func words(_ data: Data, _ status: Int) -> String { (try? JSONDecoder().decode(Fault.self, from: data))?.message ?? "Twitch: \(status)" }

    /// A code for the page of Twitch.
    func begin() async throws -> Code {
        let (data, status) = try await post("device", ["client_id": client, "scopes": Self.scope])
        guard status == 200 else { throw ChatFault(text: words(data, status)) }
        return try JSONDecoder().decode(Code.self, from: data)
    }

    /// Asks until the operator has typed it.
    @concurrent
    func wait(for code: Code) async throws -> TwitchPass {
        let end = Date.now.addingTimeInterval(code.expires_in)
        while Date.now < end {
            try await Task.sleep(for: .seconds(max(code.interval, 1)))
            let (data, status) = try await post("token", ["client_id": client, "scopes": Self.scope, "device_code": code.device_code,
                                                          "grant_type": "urn:ietf:params:oauth:grant-type:device_code"])
            if status == 200 { return try await owner(of: JSONDecoder().decode(Tokens.self, from: data)) }
            let said = words(data, status)
            if said != "authorization_pending" { throw ChatFault(text: said) }
        }
        throw ChatFault(text: String(localized: "The code has expired. Ask for a new one.", comment: "Error — sign-in"))
    }

    private func owner(of tokens: Tokens) async throws -> TwitchPass {
        var request = URLRequest(url: URL(string: "https://id.twitch.tv/oauth2/validate")!, timeoutInterval: 20)
        request.setValue("OAuth " + tokens.access_token, forHTTPHeaderField: "Authorization")
        let (data, status) = try await load(request)
        guard status == 200 else { throw ChatFault(text: words(data, status)) }
        let owner = try JSONDecoder().decode(Owner.self, from: data)
        return TwitchPass(client: client, access: tokens.access_token, refresh: tokens.refresh_token, login: owner.login, user: owner.user_id)
    }

    /// A pass lasts four hours. The one for a new pass can be used once: the
    /// answer has to be kept at once.
    func renew(_ pass: TwitchPass) async throws -> TwitchPass {
        let (data, status) = try await post("token", ["client_id": client, "grant_type": "refresh_token", "refresh_token": pass.refresh])
        guard status == 200 else {
            throw ChatFault(text: String(localized: "Twitch asks for a new sign-in.", comment: "Error — chat of a stream"))
        }
        return try await owner(of: JSONDecoder().decode(Tokens.self, from: data))
    }
}

nonisolated struct TwitchChat: Sendable {
    let pass: TwitchPass
    var load: @Sendable (URLRequest) async throws -> (Data, Int) = YouTubeChat.fromTheInternet

    /// The pass is too old: a new one is needed, not a new sign-in.
    struct PassExpired: Error {}

    /// One message of the socket.
    struct Envelope: Decodable {
        struct Metadata: Decodable { var message_type: String; var message_timestamp: String?; var subscription_type: String? }
        struct Payload: Decodable {
            struct Session: Decodable { var id: String; var keepalive_timeout_seconds: Double?; var reconnect_url: String? }
            struct Subscription: Decodable { var status: String? }
            struct Event: Decodable {
                struct Message: Decodable { var text: String }
                struct Badge: Decodable { var set_id: String }
                var message_id: String?
                var chatter_user_name: String?
                var message: Message?
                var badges: [Badge]?
            }
            var session: Session?
            var subscription: Subscription?
            var event: Event?
        }
        var metadata: Metadata
        var payload: Payload

        var chat: ChatEvent? {
            guard metadata.message_type == "notification", let event = payload.event, let id = event.message_id else { return nil }
            if metadata.subscription_type == "channel.chat.message_delete" { return .removed("twitch " + id) }
            guard let author = event.chatter_user_name, var text = event.message?.text else { return nil }
            // What somebody does ("/me waves") comes between two control signs.
            if text.hasPrefix("\u{1}ACTION") { text = text.dropFirst(7).trimmingCharacters(in: CharacterSet(charactersIn: "\u{1} ")) }
            let badges = Set((event.badges ?? []).map(\.set_id))
            return .messages([ChatMessage(id: "twitch " + id, platform: .twitch, author: author, text: text,
                                          role: badges.contains("broadcaster") ? .owner : badges.contains("moderator") ? .moderator : .viewer)])
        }
    }

    @concurrent
    func read(_ tell: @escaping @Sendable (ChatEvent) async -> Void) async throws {
        var address = URL(string: "wss://eventsub.wss.twitch.tv/ws")!, isMoved = false
        while !Task.isCancelled {
            let socket = URLSession.shared.webSocketTask(with: address)
            socket.resume()
            defer { socket.cancel(with: .goingAway, reason: nil) }
            var patience = 20.0, next: URL?
            while next == nil {
                guard let envelope = try await Self.message(from: socket, within: patience) else { continue }
                switch envelope.metadata.message_type {
                case "session_welcome":
                    guard let session = envelope.payload.session else { continue }
                    // Twice the time it says it is silent at the most.
                    patience = (session.keepalive_timeout_seconds ?? 10) * 2
                    // After a move what was asked for goes on.
                    if !isMoved { for type in ["channel.chat.message", "channel.chat.message_delete"] { try await subscribe(to: type, session.id) } }
                    await tell(.connected)
                case "session_reconnect": next = envelope.payload.session?.reconnect_url.flatMap(URL.init)
                case "revocation": throw ChatFault(text: String(localized: "Twitch asks for a new sign-in.", comment: "Error — chat of a stream"))
                default: if let event = envelope.chat { await tell(event) }
                }
            }
            (address, isMoved) = (next!, true)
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

    private struct Fault: Decodable { var message: String? }

    private func subscribe(to type: String, _ session: String) async throws {
        var request = URLRequest(url: URL(string: "https://api.twitch.tv/helix/eventsub/subscriptions")!, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("Bearer " + pass.access, forHTTPHeaderField: "Authorization")
        request.setValue(pass.client, forHTTPHeaderField: "Client-Id")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "type": type, "version": "1",
            "condition": ["broadcaster_user_id": pass.user, "user_id": pass.user],
            "transport": ["method": "websocket", "session_id": session],
        ] as [String: Any])
        let (data, status) = try await load(request)
        if status == 401 { throw PassExpired() }
        guard (200 ..< 300).contains(status) else { throw ChatFault(text: (try? JSONDecoder().decode(Fault.self, from: data))?.message ?? "Twitch: \(status)") }
    }
}
