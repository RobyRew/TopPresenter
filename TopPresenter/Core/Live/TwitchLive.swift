//
//  TwitchLive.swift
//  TopPresenter
//
//  What Twitch says about the channel that is signed in, and what can be told
//  to it.
//

import Foundation

nonisolated struct TwitchLive: Sendable {
    let keeper: PassKeeper
    var load: LiveLoad = LiveNet.load

    private static let address = "https://api.twitch.tv/helix/"

    /// Twitch's own words, or what they mean here.
    struct Refusal: LocalizedError, Equatable {
        let status: Int
        let text: String
        var errorDescription: String? { text }
    }

    @discardableResult
    func send(_ method: String, _ call: String, _ query: [(String, String)] = [], body: [String: Any]? = nil) async throws -> Data {
        struct Fault: Decodable { var message: String? }
        let request = try LiveNet.request(method, Self.address + call, query, body: body)
        let (data, status) = try await keeper.ask(request, load) {
            $0.setValue("Bearer " + $1.access, forHTTPHeaderField: "Authorization")
            $0.setValue($1.client, forHTTPHeaderField: "Client-Id")
        }
        guard (200..<300).contains(status) else {
            if status >= 500 || status == 0 { throw URLError(.badServerResponse) }
            throw Refusal(status: status, text: (try? JSONDecoder().decode(Fault.self, from: data))?.message ?? "Twitch: \(status)")
        }
        return data
    }

    func numbers() async throws -> LiveNumbers {
        struct Answer: Decodable {
            struct Item: Decodable { var viewer_count: Int?, title: String?, game_name: String?, started_at: String? }
            var data: [Item]
        }
        let user = await keeper.now().user
        if let found = try await JSONDecoder().decode(Answer.self, from: send("GET", "streams", [("user_id", user)])).data.first {
            return LiveNumbers(viewers: found.viewer_count, title: found.title, category: found.game_name)
        }
        // Off the air only the channel has a title.
        struct Channel: Decodable {
            struct Item: Decodable { var title: String?, game_name: String? }
            var data: [Item]
        }
        let channel = try await JSONDecoder().decode(Channel.self, from: send("GET", "channels", [("broadcaster_id", user)])).data.first
        return LiveNumbers(title: channel?.title, category: channel?.game_name)
    }

    // MARK: - Writing

    func say(_ text: String, answering message: String?) async throws {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Reason: Decodable { var message: String? }
                var is_sent: Bool, drop_reason: Reason?
            }
            var data: [Item]
        }
        let user = await keeper.now().user
        var body: [String: Any] = ["broadcaster_id": user, "sender_id": user, "message": text]
        body["reply_parent_message_id"] = message
        let answer = try await JSONDecoder().decode(Answer.self, from: send("POST", "chat/messages", body: body)).data.first
        // Taken, but held back by the channel's own rules.
        if let answer, !answer.is_sent { throw ChatFault(text: answer.drop_reason?.message ?? String(localized: "Twitch did not show the message.", comment: "Error — chat of a stream")) }
    }

    func delete(_ message: String) async throws {
        let user = await keeper.now().user
        try await send("DELETE", "moderation/chat", [("broadcaster_id", user), ("moderator_id", user), ("message_id", message)])
    }

    /// `seconds`: nil shuts out for good.
    func shutOut(_ author: String, for seconds: Int?) async throws {
        let user = await keeper.now().user
        var data: [String: Any] = ["user_id": author]
        if let seconds { data["duration"] = seconds }
        try await send("POST", "moderation/bans", [("broadcaster_id", user), ("moderator_id", user)], body: ["data": data])
    }

    func rename(_ title: String) async throws { try await send("PATCH", "channels", [("broadcaster_id", keeper.now().user)], body: ["title": title]) }

    // MARK: - Asking the viewers

    private struct Polls: Decodable {
        struct Item: Decodable {
            struct Choice: Decodable { var title: String?, votes: Int? }
            var id: String, status: String?, choices: [Choice]?
        }
        var data: [Item]
    }

    func open(_ poll: Poll) async throws -> String {
        do {
            let data = try await send("POST", "polls", body: ["broadcaster_id": keeper.now().user, "title": poll.question, "choices": poll.answers.map { ["title": $0] }, "duration": min(max(poll.seconds, 15), 1800)])
            guard let id = try JSONDecoder().decode(Polls.self, from: data).data.first?.id else { throw URLError(.cannotParseResponse) }
            return id
        } catch let refusal as Refusal where refusal.status == 403 {
            throw ChatFault(text: String(localized: "Twitch has polls only for affiliates and partners.", comment: "Error — asking the viewers"))
        }
    }

    func votes(_ poll: String) async throws -> (votes: [Int], isOpen: Bool) {
        let found = try await JSONDecoder().decode(Polls.self, from: send("GET", "polls", [("broadcaster_id", keeper.now().user), ("id", poll)])).data.first
        return ((found?.choices ?? []).map { $0.votes ?? 0 }, found?.status == "ACTIVE")
    }

    func close(_ poll: String) async throws -> [Int] {
        // Ended, and still shown there.
        let data = try await send("PATCH", "polls", body: ["broadcaster_id": keeper.now().user, "id": poll, "status": "TERMINATED"])
        return (try JSONDecoder().decode(Polls.self, from: data).data.first?.choices ?? []).map { $0.votes ?? 0 }
    }
}
