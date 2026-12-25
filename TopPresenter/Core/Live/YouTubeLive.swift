//
//  YouTubeLive.swift
//  TopPresenter
//
//  What YouTube says about a broadcast, and what can be told to it. With a key
//  it can only be read; with a sign-in the operator can also write.
//
//  A key has 10,000 units a day. Reading costs 1 (the chat 5), writing 20, and
//  shutting somebody out 200: docs/STREAMING.md.
//

import Foundation

nonisolated struct YouTubeLive: Sendable {
    enum Way: Sendable { case key(String), pass(PassKeeper) }
    let way: Way
    var load: LiveLoad = LiveNet.load

    static let address = "https://youtube.googleapis.com/youtube/v3/"

    struct Refusal: LocalizedError, Equatable {
        let reason: String
        let text: String
        var errorDescription: String? { text }
    }

    static func words(_ data: Data, _ status: Int) -> Refusal {
        struct Fault: Decodable {
            struct Body: Decodable {
                struct One: Decodable { var reason: String? }
                var message: String?, errors: [One]?
            }
            var error: Body
        }
        let fault = try? JSONDecoder().decode(Fault.self, from: data)
        // Google puts links into its sentences.
        let text = fault?.error.message?.replacing(/<[^>]+>/, with: "") ?? "YouTube: \(status)"
        return Refusal(reason: fault?.error.errors?.first?.reason ?? "", text: text)
    }

    @discardableResult
    func send(_ method: String, _ call: String, _ query: [(String, String)], body: [String: Any]? = nil) async throws -> Data {
        var request = try LiveNet.request(method, Self.address + call, query, body: body)
        let answer: (Data, Int)
        switch way {
        case .key(let key):
            // Not in the address, where it would be written into logs on the way.
            request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
            answer = try await load(request)
        case .pass(let keeper):
            answer = try await keeper.ask(request, load) { $0.setValue("Bearer " + $1.access, forHTTPHeaderField: "Authorization") }
        }
        guard (200..<300).contains(answer.1) else {
            // 429: too much at once, not too much for the day.
            if answer.1 >= 500 || answer.1 == 429 || answer.1 == 0 { throw URLError(.badServerResponse) }
            throw Self.words(answer.0, answer.1)
        }
        return answer.0
    }

    func ask<Answer: Decodable>(_ call: String, _ query: [(String, String)]) async throws -> Answer { try await JSONDecoder().decode(Answer.self, from: send("GET", call, query)) }

    // MARK: - Which broadcast

    struct Show: Equatable, Sendable {
        var video: String
        var title = ""
        var chat: String?
        /// The line it comes in on.
        var stream: String?
        var start: String?
        var isRunning = true
    }

    /// Of the channel that is signed in: the one that runs, or else the one
    /// planned for a time close to now. One of last month that never began is
    /// still on YouTube's list.
    func mine(at now: Date = .now) async throws -> Show? {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Snippet: Decodable { var title: String?, liveChatId: String?, scheduledStartTime: String? }
                struct Details: Decodable { var boundStreamId: String? }
                var id: String, snippet: Snippet?, contentDetails: Details?
            }
            var items: [Item]?
        }
        for status in ["active", "upcoming"] {
            let answer: Answer = try await ask("liveBroadcasts", [("part", "id,snippet,contentDetails"), ("broadcastStatus", status), ("broadcastType", "all"), ("maxResults", "50")])
            func far(_ item: Answer.Item) -> Double {
                guard let text = item.snippet?.scheduledStartTime, let time = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: text.contains("."))) else { return .infinity }
                return abs(time.timeIntervalSince(now))
            }
            if let found = (answer.items ?? []).min(by: { far($0) < far($1) }) {
                return Show(video: found.id, title: found.snippet?.title ?? "", chat: found.snippet?.liveChatId, stream: found.contentDetails?.boundStreamId, start: found.snippet?.scheduledStartTime, isRunning: status == "active")
            }
        }
        return nil
    }

    // MARK: - How it is doing

    func numbers(of video: String) async throws -> LiveNumbers {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Details: Decodable { var concurrentViewers: String? }
                struct Statistics: Decodable { var likeCount: String? }
                struct Snippet: Decodable { var title: String? }
                var liveStreamingDetails: Details?, statistics: Statistics?, snippet: Snippet?
            }
            var items: [Item]?
        }
        let answer: Answer = try await ask("videos", [("part", "snippet,liveStreamingDetails,statistics"), ("id", video)])
        guard let item = answer.items?.first else { return LiveNumbers() }
        return LiveNumbers(viewers: item.liveStreamingDetails?.concurrentViewers.flatMap { Int($0) }, likes: item.statistics?.likeCount.flatMap { Int($0) }, title: item.snippet?.title)
    }

    /// What YouTube thinks of what it gets.
    func health(of stream: String) async throws -> LiveHealth? {
        struct Answer: Decodable {
            struct Item: Decodable {
                struct Status: Decodable {
                    struct Health: Decodable {
                        struct Issue: Decodable { var type: String?, severity: String?, reason: String?, description: String? }
                        var status: String?, configurationIssues: [Issue]?
                    }
                    var healthStatus: Health?
                }
                var status: Status?
            }
            var items: [Item]?
        }
        let answer: Answer = try await ask("liveStreams", [("part", "status"), ("id", stream)])
        guard let health = answer.items?.first?.status?.healthStatus else { return nil }
        let grade: LiveGrade? = switch health.status {
        case "good": .good
        case "ok": .fair
        case "bad": .poor
        default: nil
        }
        // "info" is no fault.
        return LiveHealth(grade: grade, issues: (health.configurationIssues ?? []).filter { $0.severity != "info" }.compactMap { $0.reason ?? $0.description })
    }

    // MARK: - Writing

    func say(_ text: String, in chat: String) async throws {
        try await send("POST", "liveChat/messages", [("part", "snippet")], body: ["snippet": ["liveChatId": chat, "type": "textMessageEvent", "textMessageDetails": ["messageText": text]]])
    }
    func delete(_ message: String) async throws { try await send("DELETE", "liveChat/messages", [("id", message)]) }

    /// `seconds`: nil shuts out for good.
    func shutOut(_ author: String, from chat: String, for seconds: Int?) async throws {
        var snippet: [String: Any] = ["liveChatId": chat, "type": seconds == nil ? "permanent" : "temporary", "bannedUserDetails": ["channelId": author]]
        if let seconds { snippet["banDurationSeconds"] = seconds }
        try await send("POST", "liveChat/bans", [("part", "snippet")], body: ["snippet": snippet])
    }

    func rename(_ show: Show, _ title: String) async throws {
        // What is left out would be emptied: the time it was planned for goes
        // back as it came.
        var snippet: [String: Any] = ["title": title]
        if let start = show.start { snippet["scheduledStartTime"] = start }
        try await send("PUT", "liveBroadcasts", [("part", "snippet")], body: ["id": show.video, "snippet": snippet])
    }

    // MARK: - Asking the viewers

    struct PollItem: Decodable {
        struct Snippet: Decodable {
            struct Details: Decodable {
                struct Metadata: Decodable {
                    struct Option: Decodable { var optionText: String?, tally: String? }
                    var options: [Option]?
                }
                var metadata: Metadata?
            }
            var pollDetails: Details?
        }
        var id: String?
        var snippet: Snippet?

        var votes: [Int]? { snippet?.pollDetails?.metadata?.options.map { $0.map { Int($0.tally ?? "") ?? 0 } } }
    }

    func open(_ poll: Poll, in chat: String) async throws -> String {
        let data = try await send("POST", "liveChat/messages", [("part", "snippet")], body: ["snippet": ["liveChatId": chat, "type": "pollEvent", "pollDetails": ["metadata": [
            "questionText": poll.question, "options": poll.answers.map { ["optionText": $0] },
        ]]] as [String: Any]])
        guard let id = try JSONDecoder().decode(PollItem.self, from: data).id else { throw URLError(.cannotParseResponse) }
        return id
    }

    /// The votes at the end, where they are told.
    func close(_ poll: String) async throws -> [Int]? {
        let answer = try await send("POST", "liveChat/messages/transition", [("id", poll), ("status", "closed"), ("part", "snippet")])
        return (try? JSONDecoder().decode(PollItem.self, from: answer))?.votes
    }
}
