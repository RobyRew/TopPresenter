//
//  YouTubeChat.swift
//  TopPresenter
//
//  Reads the chat of a public broadcast with a key for Google's API that
//  belongs to the operator. Asked every few seconds, as often as YouTube says:
//  the call that stays open costs as much each time, and how its answers are
//  cut over HTTP is not documented.
//

import Foundation

nonisolated struct YouTubeChat: Sendable {
    let video: String
    let key: String
    var load: @Sendable (URLRequest) async throws -> (Data, Int) = Self.fromTheInternet

    private static let address = "https://youtube.googleapis.com/youtube/v3/"

    /// Out of a link as the browser has it, or what is in it.
    static func video(in text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func isID(_ part: String) -> Bool { part.count == 11 && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") } }
        if isID(text) { return text }
        guard let link = URLComponents(string: text.contains("://") ? text : "https://" + text), let host = link.host?.lowercased(),
              host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com") else { return nil }
        if let id = link.queryItems?.first(where: { $0.name == "v" })?.value, isID(id) { return id }
        // youtu.be/…, /live/…, /video/…/livestreaming in the studio
        return link.path.split(separator: "/").map(String.init).first(where: isID)
    }

    @concurrent
    func read(_ tell: @escaping @Sendable (ChatEvent) async -> Void) async throws {
        let chat = try await liveChat()
        await tell(.connected)
        var page: String?
        while !Task.isCancelled {
            var query = ["liveChatId": chat, "part": "id,snippet,authorDetails", "maxResults": "200"]
            query["pageToken"] = page
            let answer: Page
            do { answer = try await ask("liveChat/messages", query) } catch let fault as Refusal where fault.reason == "liveChatEnded" { return await tell(.ended) }
            for id in answer.removed { await tell(.removed(id)) }
            if !answer.messages.isEmpty { await tell(.messages(answer.messages)) }
            if answer.offlineAt != nil { return await tell(.ended) }
            page = answer.nextPageToken ?? page
            // A question costs five of the 10,000 units a key has for a day: every
            // five seconds that is less than three hours, so a quiet chat is asked
            // half as often.
            try await Task.sleep(for: .milliseconds(max(answer.pollingIntervalMillis ?? 0, answer.messages.isEmpty ? 10_000 : 5000)))
        }
    }

    private func liveChat() async throws -> String {
        let answer: Videos = try await ask("videos", ["id": video, "part": "liveStreamingDetails"])
        guard let found = answer.items.first else {
            throw ChatFault(text: String(localized: "YouTube does not find this video. A private one cannot be read.", comment: "Error — chat of a stream"))
        }
        guard let chat = found.liveStreamingDetails?.activeLiveChatId else {
            throw ChatNotYet(text: String(localized: "This video has no chat now: it is not live yet, or its chat is off.", comment: "Error — chat of a stream"))
        }
        return chat
    }

    // MARK: - Answers

    private struct Refusal: LocalizedError {
        let reason: String
        let text: String
        var errorDescription: String? { text }
    }

    private struct Videos: Decodable {
        struct Item: Decodable {
            struct Details: Decodable { var activeLiveChatId: String? }
            var liveStreamingDetails: Details?
        }
        var items: [Item]
    }

    struct Page: Decodable {
        struct Item: Decodable {
            struct Snippet: Decodable {
                struct Deleted: Decodable { var deletedMessageId: String }
                var type: String
                var displayMessage: String?
                var publishedAt: String?
                var messageDeletedDetails: Deleted?
            }
            struct Author: Decodable {
                var displayName: String
                var isChatOwner: Bool?
                var isChatModerator: Bool?
            }
            var id: String
            var snippet: Snippet
            var authorDetails: Author?
        }
        var items: [Item]?
        var nextPageToken: String?
        var pollingIntervalMillis: Int?
        var offlineAt: String?

        var messages: [ChatMessage] {
            (items ?? []).compactMap { item in
                guard let text = item.snippet.displayMessage, !text.isEmpty, let author = item.authorDetails else { return nil }
                let time = item.snippet.publishedAt.flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: $0.contains("."))) }
                return ChatMessage(id: "youtube " + item.id, platform: .youtube, author: author.displayName, text: text,
                                   role: author.isChatOwner == true ? .owner : author.isChatModerator == true ? .moderator : .viewer, time: time ?? .now)
            }
        }
        var removed: [String] { (items ?? []).compactMap { $0.snippet.messageDeletedDetails.map { "youtube " + $0.deletedMessageId } } }
    }

    private struct Fault: Decodable {
        struct Body: Decodable {
            struct One: Decodable { var reason: String? }
            var message: String?
            var errors: [One]?
        }
        var error: Body
    }

    private func ask<Answer: Decodable>(_ call: String, _ query: [String: String]) async throws -> Answer {
        var link = URLComponents(string: Self.address + call)!
        link.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: link.url!, timeoutInterval: 20)
        // Not in the address, where it would be written into logs on the way.
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        let (data, status) = try await load(request)
        guard status == 200 else {
            let fault = try? JSONDecoder().decode(Fault.self, from: data)
            throw Refusal(reason: fault?.error.errors?.first?.reason ?? "", text: fault?.error.message ?? "YouTube: \(status)")
        }
        return try JSONDecoder().decode(Answer.self, from: data)
    }

    @Sendable static func fromTheInternet(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, answer) = try await URLSession.shared.data(for: request)
        return (data, (answer as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Trying again does not help: the key, the quota, the rights.
    static func isFinal(_ error: any Error) -> Bool { error is ChatFault || error is Refusal }
}
