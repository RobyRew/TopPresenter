//
//  YouTubeChat.swift
//  TopPresenter
//
//  Reads the chat of a broadcast. Asked every few seconds, as often as YouTube
//  says: the call that stays open costs as much each time, and how its answers
//  are cut over HTTP is not documented.
//

import Foundation

nonisolated struct YouTubeChat: Sendable {
    let live: YouTubeLive
    /// nil: the one of the channel that is signed in.
    let video: String?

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
        var page: String?, isThere = false
        while !Task.isCancelled {
            var query = [("liveChatId", chat), ("part", "id,snippet,authorDetails"), ("maxResults", "200")]
            if let page { query.append(("pageToken", page)) }
            let answer: Page
            do { answer = try await live.ask("liveChat/messages", query) } catch let fault as YouTubeLive.Refusal where fault.reason == "liveChatEnded" { return await tell(.ended) }
            // Not before: a chat that is refused each time would look as if it
            // were read, and be asked again without a pause.
            if !isThere { await tell(.connected) }
            isThere = true
            for event in answer.events { await tell(event) }
            if answer.offlineAt != nil { return await tell(.ended) }
            page = answer.nextPageToken ?? page
            // A question costs five of the 10,000 units a key has for a day: every
            // five seconds that is less than three hours, so a quiet chat is asked
            // half as often.
            let isQuiet = answer.messages.isEmpty && answer.activePollItem == nil
            try await Task.sleep(for: .milliseconds(max(answer.pollingIntervalMillis ?? 0, isQuiet ? 10_000 : 5000)))
        }
    }

    func liveChat() async throws -> String {
        let notYet = ChatNotYet(text: String(localized: "This video has no chat now: it is not live yet, or its chat is off.", comment: "Error — chat of a stream"))
        guard let video else {
            guard let show = try await live.mine() else { throw ChatNotYet(text: String(localized: "There is no broadcast on this channel yet.", comment: "Error — chat of a stream")) }
            guard let chat = show.chat else { throw notYet }
            return chat
        }
        struct Videos: Decodable {
            struct Item: Decodable {
                struct Details: Decodable { var activeLiveChatId: String? }
                var liveStreamingDetails: Details?
            }
            var items: [Item]
        }
        let answer: Videos = try await live.ask("videos", [("id", video), ("part", "liveStreamingDetails")])
        guard let found = answer.items.first else {
            throw ChatFault(text: String(localized: "YouTube does not find this video. A private one cannot be read.", comment: "Error — chat of a stream"))
        }
        guard let chat = found.liveStreamingDetails?.activeLiveChatId else { throw notYet }
        return chat
    }

    // MARK: - Answers

    struct Page: Decodable {
        struct Item: Decodable {
            struct Snippet: Decodable {
                struct Deleted: Decodable { var deletedMessageId: String }
                struct Banned: Decodable {
                    struct Who: Decodable { var channelId: String? }
                    var bannedUserDetails: Who?
                }
                struct Paid: Decodable { var amountDisplayString: String?, userComment: String? }
                var type: String
                var displayMessage: String?
                var publishedAt: String?
                var messageDeletedDetails: Deleted?
                var userBannedDetails: Banned?
                var superChatDetails: Paid?
                var superStickerDetails: Paid?
            }
            struct Author: Decodable {
                var channelId: String?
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
        var activePollItem: YouTubeLive.PollItem?

        var messages: [ChatMessage] {
            (items ?? []).compactMap { item in
                let paid = item.snippet.superChatDetails ?? item.snippet.superStickerDetails
                // With money the sum stands by itself, and not in the sentence.
                guard let text = item.snippet.superChatDetails?.userComment ?? item.snippet.displayMessage, !text.isEmpty || paid != nil, let author = item.authorDetails else { return nil }
                let time = item.snippet.publishedAt.flatMap { try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: $0.contains("."))) }
                return ChatMessage(id: "youtube " + item.id, platform: .youtube, author: author.displayName, authorID: author.channelId ?? "", text: text,
                                   role: author.isChatOwner == true ? .owner : author.isChatModerator == true ? .moderator : .viewer, gift: paid?.amountDisplayString, time: time ?? .now)
            }
        }

        var events: [ChatEvent] {
            let items = items ?? []
            var out: [ChatEvent] = messages.isEmpty ? [] : [.messages(messages)]
            out += items.compactMap { $0.snippet.messageDeletedDetails.map { .removed("youtube " + $0.deletedMessageId) } }
            out += items.compactMap { $0.snippet.userBannedDetails?.bannedUserDetails?.channelId.map { .removedAuthor($0) } }
            if let poll = activePollItem, let id = poll.id, let votes = poll.votes { out.append(.votes(poll: id, votes)) }
            return out
        }
    }
}
