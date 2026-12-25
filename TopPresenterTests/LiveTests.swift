//
//  LiveTests.swift
//  TopPresenterTests
//
//  Chat, viewers, questions and accounts of the platforms. Nobody is asked over
//  the internet: the answers are those their papers show.
//

import Foundation
import Testing
@testable import TopPresenter

@MainActor
@Suite("Chat, viewers and questions")
struct LiveTests {
    /// What a platform would answer; what it was asked is kept.
    nonisolated private final class Platform: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [(call: String, text: String, status: Int)]
        private var requests: [URLRequest] = []
        var asked: [URLRequest] { lock.withLock { requests } }

        /// The first that fits its address goes, and is used up if another one
        /// for the same call follows.
        init(_ answers: [(String, String, Int)]) { self.answers = answers.map { ($0.0, $0.1, $0.2) } }

        @Sendable func load(_ request: URLRequest) async throws -> (Data, Int) {
            try lock.withLock {
                requests.append(request)
                let link = (request.httpMethod ?? "GET") + " " + (request.url?.absoluteString ?? "")
                guard let place = answers.firstIndex(where: { answer in answer.call.split(separator: "*").allSatisfy { link.contains($0) } }) else { throw URLError(.notConnectedToInternet) }
                let next = answers[place]
                if answers[(place + 1)...].contains(where: { $0.call == next.call }) { answers.remove(at: place) }
                return (Data(next.text.utf8), next.status)
            }
        }
        func body(_ call: String) -> [String: Any]? {
            asked.last { (($0.httpMethod ?? "GET") + " " + ($0.url?.absoluteString ?? "")).contains(call) }?.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
    }

    nonisolated private final class Drawer: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: [UUID: String] = [:]
        var all: StreamKeys { StreamKeys(read: { id in self.lock.withLock { self.kept[id] ?? "" } }, write: { key, id in self.lock.withLock { self.kept[id] = key }; return true }, isThere: { id in self.lock.withLock { self.kept[id]?.isEmpty == false } }) }
    }

    private static func message(_ id: String, _ platform: ChatPlatform = .youtube, at seconds: Double = 0, by author: String = "Ana", _ text: String = "Amin") -> ChatMessage {
        ChatMessage(id: "\(platform.rawValue) \(id)", platform: platform, author: author, authorID: "id-" + author, text: text, time: Date(timeIntervalSinceReferenceDate: seconds))
    }

    private static let twitch = LivePass(client: "c", access: "a", refresh: "r", login: "biserica", user: "12")
    private static let google = LivePass(client: "c", secret: "s", access: "g", refresh: "r", login: "Biserica", user: "UC1")

    private func studio(_ pm: PresentationManager? = nil, _ platform: Platform = Platform([]), youtube: Bool = false, twitch: Bool = false) throws -> StreamStudio {
        let studio = StreamStudio(pm: pm ?? makeTestManager(), video: VideoPlayerService(), audio: AudioPlayerManager(), defaults: makeTestDefaults(), keys: Drawer().all, load: platform.load, folder: try libraryFolder("places"))
        if youtube { #expect(studio.accounts.set(Self.google, for: .youtube)) }
        if twitch { #expect(studio.accounts.set(Self.twitch, for: .twitch)) }
        return studio
    }

    // MARK: - Links

    @Test(arguments: ["dQw4w9WgXcQ", "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3", "youtu.be/dQw4w9WgXcQ?si=x", "https://youtube.com/live/dQw4w9WgXcQ?feature=share",
                      "https://studio.youtube.com/video/dQw4w9WgXcQ/livestreaming"])
    func theVideoIsFoundInALink(_ text: String) { #expect(YouTubeChat.video(in: text) == "dQw4w9WgXcQ") }

    @Test(arguments: ["", "https://example.com/watch?v=dQw4w9WgXcQ", "https://youtube.com.example.org/live/dQw4w9WgXcQ", "https://www.youtube.com/@channel"])
    func anotherLinkIsNotAVideo(_ text: String) { #expect(YouTubeChat.video(in: text) == nil) }

    @Test func aChannelOfKickIsFoundInItsLink() {
        #expect(KickLive.channel(in: "https://kick.com/Biserica/videos") == "biserica" && KickLive.channel(in: "Biserica-X") == "biserica-x")
        #expect(KickLive.channel(in: "https://kick.com.example.org/x") == nil && KickLive.channel(in: "") == nil)
    }

    // MARK: - Reading

    @Test func youTubeIsReadToTheEndOfTheBroadcast() async throws {
        nonisolated final class Heard: @unchecked Sendable {
            private let lock = NSLock()
            private var all: [ChatEvent] = []
            var events: [ChatEvent] { lock.withLock { all } }
            @Sendable func take(_ event: ChatEvent) async { lock.withLock { all.append(event) } }
        }
        let platform = Platform([
            ("GET *videos?", #"{"items":[{"liveStreamingDetails":{"activeLiveChatId":"chat"}}]}"#, 200),
            ("GET *liveChat/messages?", #"""
            {"offlineAt":"2026-12-24T10:00:00Z","nextPageToken":"n","items":[
            {"id":"1","snippet":{"type":"textMessageEvent","displayMessage":"Amin","publishedAt":"2026-12-24T09:59:00.5Z"},"authorDetails":{"channelId":"u1","displayName":"Ana","isChatOwner":false,"isChatModerator":true}},
            {"id":"3","snippet":{"type":"superChatEvent","displayMessage":"10 € from Ion: Slavă","publishedAt":"2026-12-24T09:59:01Z","superChatDetails":{"amountDisplayString":"10,00 €","userComment":"Slavă"}},"authorDetails":{"channelId":"u2","displayName":"Ion"}},
            {"id":"2","snippet":{"type":"messageDeletedEvent","messageDeletedDetails":{"deletedMessageId":"0"}}},
            {"id":"4","snippet":{"type":"userBannedEvent","userBannedDetails":{"bannedUserDetails":{"channelId":"u9"}}}}],
            "activePollItem":{"id":"p","snippet":{"pollDetails":{"metadata":{"options":[{"optionText":"Da","tally":"3"},{"optionText":"Nu"}]}}}}}
            """#, 200),
        ]), heard = Heard()
        try await YouTubeChat(live: YouTubeLive(way: .key("geheim"), load: platform.load), video: "v").read(heard.take)
        let events = heard.events
        #expect(events.first == .connected && events.last == .ended && events.contains(.removed("youtube 0")) && events.contains(.removedAuthor("u9")) && events.contains(.votes(poll: "p", [3, 0])))
        let messages = events.flatMap { if case .messages(let all) = $0 { all } else { [ChatMessage]() } }
        #expect(messages.map(\.author) == ["Ana", "Ion"] && messages[0].role == .moderator && messages[0].time.timeIntervalSince1970 == 1_798_106_340.5)
        #expect(messages[1].gift == "10,00 €" && messages[1].text == "Slavă")
        // The key is in no address: addresses are written into logs.
        #expect(platform.asked.allSatisfy { $0.url?.absoluteString.contains("geheim") == false && $0.value(forHTTPHeaderField: "X-Goog-Api-Key") == "geheim" })
    }

    @Test func aBroadcastThatHasNotBegunIsWaitedForAndARefusalIsNot() async {
        let early = Platform([("GET", #"{"items":[{"liveStreamingDetails":{}}]}"#, 200)])
        await #expect(throws: ChatNotYet.self) { _ = try await YouTubeChat(live: YouTubeLive(way: .key("k"), load: early.load), video: "v").liveChat() }
        let refused = Platform([("GET", #"{"error":{"message":"API key not valid.","errors":[{"reason":"badRequest"}]}}"#, 400)])
        do {
            _ = try await YouTubeChat(live: YouTubeLive(way: .key("k"), load: refused.load), video: "v").liveChat()
            Issue.record("a refusal is an error")
        } catch { #expect(ChatFault.isFinal(error) && error.localizedDescription == "API key not valid.") }
        #expect(!ChatFault.isFinal(URLError(.timedOut)))
        // Too often in a minute is tried again; too much for a day is not.
        #expect(!ChatFault.isFinal(YouTubeLive.Refusal(reason: "rateLimitExceeded", text: "")) && ChatFault.isFinal(YouTubeLive.Refusal(reason: "quotaExceeded", text: "")))
        #expect(!ChatFault.isFinal(TwitchLive.Refusal(status: 429, text: "")) && ChatFault.isFinal(TwitchLive.Refusal(status: 401, text: "")))
    }

    /// Before the service the list has one of last month that never began, and
    /// one for Christmas.
    @Test func theBroadcastIsTheOneCloseToNow() async throws {
        func show(_ id: String, _ time: String) -> String { #"{"id":"\#(id)","snippet":{"title":"\#(id)","liveChatId":"c","scheduledStartTime":"\#(time)"}}"# }
        let platform = Platform([("GET *broadcastStatus=active", #"{"items":[]}"#, 200),
                                 ("GET *broadcastStatus=upcoming", "{\"items\":[\(show("old", "2026-11-20T10:00:00Z")),\(show("now", "2026-12-20T10:00:00.000Z")),\(show("later", "2026-12-25T10:00:00Z"))]}", 200)])
        let live = YouTubeLive(way: .key("k"), load: platform.load), found = try #require(try await live.mine(at: Date("2026-12-20T09:40:00Z", strategy: .iso8601)))
        #expect(found.video == "now" && !found.isRunning)
    }

    /// The link of last week stays in its field after the sign-in.
    @Test func withASignInTheLinkIsNotLookedAt() async throws {
        let platform = Platform([("GET *broadcastStatus=active", #"{"items":[{"id":"mine","snippet":{"title":"S","liveChatId":"chat"}}]}"#, 200)])
        let accounts = try studio(nil, platform, youtube: true).accounts
        accounts.youtubeLink = "https://youtu.be/dQw4w9WgXcQ"
        #expect(try await accounts.youtubeShow().video == "mine")
    }

    @Test func aMessageOfTwitchIsReadOutOfItsEnvelope() throws {
        func envelope(_ kind: String, _ event: String) throws -> ChatEvent? {
            let text = #"{"metadata":{"message_id":"m","message_type":"notification","message_timestamp":"t","subscription_type":"\#(kind)"},"payload":{"subscription":{"status":"enabled"},"event":\#(event)}}"#
            return try JSONDecoder().decode(TwitchChat.Envelope.self, from: Data(text.utf8)).chat
        }
        let event = try envelope("channel.chat.message", #"""
        {"message_id":"7","chatter_user_id":"5","chatter_user_name":"Ion","message":{"text":"\u0001ACTION face cu mâna\u0001"},"badges":[{"set_id":"broadcaster","id":"1","info":""}],"cheer":{"bits":100},"reply":{"parent_user_name":"Ana"}}
        """#)
        guard case .messages(let all) = event, let one = all.first else { Issue.record("no message"); return }
        #expect(one.id == "twitch 7" && one.text == "face cu mâna" && one.role == .owner && one.authorID == "5" && one.gift != nil && one.answers == "Ana")
        #expect(try envelope("channel.chat.message_delete", #"{"message_id":"7"}"#) == .removed("twitch 7"))
    }

    @Test func theListIsInOrderHasNothingTwiceAndEnds() throws {
        let desk = try studio().chat
        desk.take(.connected, from: .youtube)
        desk.take(.messages([Self.message("2", at: 2), Self.message("1", at: 1)]), from: .youtube)
        desk.take(.messages([Self.message("2", at: 2), Self.message("1", .twitch, at: 1.5, by: "Ion")]), from: .twitch)
        #expect(desk.messages.map(\.id) == ["youtube 1", "twitch 1", "youtube 2"] && desk.unread == 3 && desk.state(.youtube) == .reading)
        // In two windows, of which one closes.
        desk.look(true)
        desk.look(true)
        desk.look(false)
        desk.take(.removed("twitch 1"), from: .twitch)
        desk.take(.messages((10 ..< 700).map { Self.message("\($0)", at: Double($0)) }), from: .youtube)
        #expect(desk.unread == 0 && desk.messages.count == ChatDesk.most && desk.messages.last?.id == "youtube 699" && !desk.messages.contains { $0.id == "twitch 1" })
        desk.take(.removedAuthor("id-Ana"), from: .twitch)
        #expect(!desk.messages.isEmpty, "shut out at another platform")
        desk.take(.removedAuthor("id-Ana"), from: .youtube)
        #expect(desk.messages.isEmpty)
    }

    // MARK: - Signing in

    @Test func theSignInWaitsForTheOperatorAndKeepsWhatItIsGiven() async throws {
        let platform = Platform([("POST *oauth2/token", #"{"status":400,"message":"authorization_pending"}"#, 400), ("POST *oauth2/token", #"{"access_token":"a","refresh_token":"r"}"#, 200),
                                 ("GET *validate", #"{"login":"biserica","user_id":"12","scopes":["user:read:chat"]}"#, 200)])
        let code = LiveSignIn.Code(device: "d", user: "ABCD", page: "https://www.twitch.tv/activate", interval: 0.05, end: .now + 60)
        let pass = try await LiveSignIn(service: .twitch, client: "c", load: platform.load).wait(for: code)
        #expect(pass == LivePass(client: "c", access: "a", refresh: "r", login: "biserica", user: "12", scopes: ["user:read:chat"]) && platform.asked.count == 3)

        let google = Platform([("POST *token", #"{"access_token":"g","refresh_token":"r"}"#, 200), ("GET *channels?", #"{"items":[{"id":"UC1","snippet":{"title":"Biserica"}}]}"#, 200)])
        let other = try await LiveSignIn(service: .google, client: "c", secret: "s", load: google.load).wait(for: code)
        #expect(other.login == "Biserica" && other.secret == "s" && String(decoding: google.asked[0].httpBody ?? Data(), as: UTF8.self).contains("client_secret=s"))
    }

    /// Twitch's for a new pass can be used once: many that notice it at the same
    /// moment ask once.
    @Test func anOldPassIsRenewedOnceForEverybody() async throws {
        let platform = Platform([("POST *oauth2/token", #"{"access_token":"new","refresh_token":"r2"}"#, 200)]), kept = Drawer().all, id = UUID()
        let entry = LiveSignIn(service: .twitch, client: "c", load: platform.load)
        let keeper = PassKeeper(Self.twitch, renew: { try await entry.renew($0) }, kept: { _ = kept.write($0.refresh, id) })
        let load: LiveLoad = { request in request.value(forHTTPHeaderField: "Authorization") == "Bearer new" ? (Data("{}".utf8), 200) : (Data(), 401) }
        let request = try LiveNet.request("GET", "https://api.twitch.tv/helix/streams", [])
        try await withThrowingTaskGroup(of: Int.self) { group in
            for _ in 0 ..< 8 { group.addTask { try await keeper.ask(request, load) { $0.setValue("Bearer " + $1.access, forHTTPHeaderField: "Authorization") }.1 } }
            for try await status in group { #expect(status == 200) }
        }
        #expect(platform.asked.count == 1 && kept.read(id) == "r2")
        #expect(await keeper.now().user == "12", "who it is stays")
    }

    @Test func onlyWhatAPlatformAllowsIsOffered() throws {
        let accounts = try studio().accounts
        #expect(accounts.used.isEmpty && accounts.rights(.facebook).isEmpty)
        accounts.youtubeLink = "https://youtu.be/dQw4w9WgXcQ"
        #expect(accounts.setYouTubeKey("k") && accounts.rights(.youtube) == [.chat, .viewers], "a key only reads")
        #expect(accounts.set(Self.google, for: .youtube) && accounts.rights(.youtube).contains([.write, .polls, .title, .health]))
        #expect(accounts.set(Self.twitch, for: .twitch) && !accounts.rights(.twitch).contains(.health))
        (accounts.kickChannel, accounts.kickClient) = ("kick.com/biserica", "c")
        #expect(accounts.rights(.kick).isEmpty)
        #expect(accounts.setKickSecret("s") && accounts.rights(.kick) == [.viewers] && accounts.used == [.youtube, .twitch, .kick])
        #expect(accounts.set(nil, for: .twitch) && accounts.rights(.twitch).isEmpty)
    }

    // MARK: - Viewers

    @Test func theViewersOfAllPlatformsAreAddedUp() async throws {
        let platform = Platform([
            ("GET *liveBroadcasts?", #"{"items":[{"id":"v","snippet":{"title":"Serviciu","liveChatId":"chat"},"contentDetails":{"boundStreamId":"s"}}]}"#, 200),
            ("GET *videos?", #"{"items":[{"snippet":{"title":"Serviciu"},"liveStreamingDetails":{"concurrentViewers":"120"},"statistics":{"likeCount":"8"}}]}"#, 200),
            ("GET *liveStreams?", #"{"items":[{"status":{"healthStatus":{"status":"bad","configurationIssues":[{"severity":"error","reason":"Check video settings"},{"severity":"info","reason":"x"}]}}}]}"#, 200),
            ("GET *helix/streams?", #"{"data":[{"viewer_count":30,"title":"Live","game_name":"Special Events"}]}"#, 200),
        ])
        let studio = try studio(nil, platform, youtube: true, twitch: true)
        await studio.audience.ask()
        #expect(studio.audience.viewers == 150 && studio.audience.most == 150 && studio.audience.samples.last?.value == 150)
        #expect(studio.audience.counts[.youtube]?.health == LiveHealth(grade: .poor, issues: ["Check video settings"]) && studio.audience.counts[.youtube]?.numbers.likes == 8)

        // One that is not told is not zero.
        studio.audience.take(.failure(URLError(.timedOut)), of: .youtube)
        #expect(studio.audience.viewers == 30 && studio.audience.counts[.youtube]?.numbers.title == "Serviciu" && studio.audience.counts[.youtube]?.fault != nil)
        studio.audience.begin()
        #expect(studio.audience.viewers == nil)
    }

    // MARK: - Writing

    @Test func anAnswerGoesToWhereItWasAsked() async throws {
        let platform = Platform([
            ("GET *liveBroadcasts?", #"{"items":[{"id":"v","snippet":{"title":"S","liveChatId":"chat"}}]}"#, 200), ("POST *liveChat/messages?", "{}", 200),
            ("POST *helix/chat/messages", #"{"data":[{"message_id":"1","is_sent":true}]}"#, 200), ("POST *helix/chat/messages", #"{"data":[{"is_sent":false,"drop_reason":{"message":"Slow mode"}}]}"#, 200),
        ])
        let chat = try studio(nil, platform, youtube: true, twitch: true).chat
        #expect(await chat.send("Bine ai venit", to: [.twitch], answering: Self.message("77", .twitch)))
        #expect(platform.body("helix/chat/messages")?["reply_parent_message_id"] as? String == "77" && platform.body("helix/chat/messages")?["message"] as? String == "Bine ai venit")
        #expect(await chat.send("Bine ai venit", to: [.youtube], answering: Self.message("5", by: "@Ana")))
        let details = (platform.body("liveChat/messages")?["snippet"] as? [String: Any])?["textMessageDetails"] as? [String: Any]
        #expect(details?["messageText"] as? String == "@Ana Bine ai venit", "YouTube knows no answers: the name says who is meant")
        // Taken by Twitch and not shown: that is no success.
        #expect(await !chat.send("Încă una", to: [.twitch]))
        #expect(chat.fault?.contains("Slow mode") == true)
        #expect(await !chat.send("   ", to: [.twitch]))
        // YouTube has it: it is not written there a second time.
        #expect(await chat.send("Pace", to: [.twitch, .youtube]) && chat.fault?.hasPrefix("Twitch: ") == true)
    }

    // MARK: - Asking the viewers

    @Test func aVoteIsReadOutOfAMessage() {
        let poll = Poll(question: "Ce cântăm?", options: ["O, ce veste", "Astăzi s-a născut", ""])
        #expect(poll.isReady && poll.answers.count == 2)
        for text in ["2", " 2 ", "#2", "!2", "2.", "2 Astăzi s-a născut", "astazi s-a nascut!"] { #expect(poll.vote(in: text) == 1, "\(text)") }
        for text in ["3", "2 ani a avut", "12", "Amin", "", "20 de lei"] { #expect(poll.vote(in: text) == nil, "\(text)") }
        #expect(!Poll(question: "?", options: ["Da", "da"]).isReady && !Poll(question: "", options: ["Da", "Nu"]).isReady)
        #expect(!Poll(question: "?", options: ["Da", String(repeating: "a", count: 26)]).isReady, "Twitch takes 25 letters")
    }

    @Test func oneQuestionIsAskedEverywhereAndTheVotesAreAdded() async throws {
        let platform = Platform([
            ("GET *liveBroadcasts?", #"{"items":[{"id":"v","snippet":{"title":"S","liveChatId":"chat"}}]}"#, 200), ("POST *liveChat/messages?", #"{"id":"p1"}"#, 200),
            ("POST *transition", #"{"id":"p1","snippet":{"pollDetails":{"metadata":{"options":[{"tally":"5"},{"tally":"2"}]}}}}"#, 200),
            // Not an affiliate: its chat is counted instead.
            ("POST *helix/polls", #"{"status":403,"message":"not a partner"}"#, 403), ("POST *helix/chat/messages", #"{"data":[{"is_sent":true}]}"#, 200),
        ])
        let pm = makeTestManager(), studio = try studio(pm, platform, youtube: true, twitch: true), polls = studio.polls
        let room = Layers.room
        studio.messageScreens = [room]
        await polls.begin(Poll(question: "Ce cântăm?", options: ["Unu", "Doi"], seconds: 300), on: [.youtube, .twitch])
        let running = try #require(polls.running)
        #expect(running.ways[.youtube] == .own("p1"))
        guard case .counted(let why) = running.ways[.twitch] else { Issue.record("Twitch is counted"); return }
        #expect(why?.isEmpty == false && platform.body("helix/chat/messages")?["message"] as? String == "Ce cântăm? 1 Unu · 2 Doi")

        studio.chat.take(.votes(poll: "p1", [4, 1]), from: .youtube)
        func vote(_ id: String, _ who: String, _ text: String, _ platform: ChatPlatform = .twitch) {
            studio.chat.take(.messages([ChatMessage(id: "\(platform.rawValue) \(id)", platform: platform, author: who, authorID: who, text: text)]), from: platform)
        }
        vote("1", "Ion", "1"); vote("2", "Ion", "2"); vote("3", "Dan", "2"); vote("4", "Eva", "1", .youtube)
        #expect(polls.running?.votes(.twitch) == [0, 2], "the last word of each counts")
        #expect(polls.running?.votes() == [4, 3], "YouTube counts its own")

        studio.putPoll(true)
        guard case .poll(let card) = pm.layers.layers(on: room).first?.content else { Issue.record("it is on the picture"); return }
        #expect(card.total == 7 && card.isOpen && card.isByNumber && card.options.map(\.votes) == [4, 3])
        await polls.end()
        #expect(polls.running?.isOpen == false && polls.running?.votes() == [5, 4])
        await polls.putAway()
        #expect(polls.running == nil && !studio.pollIsOnPicture && pm.layers.layers(on: room).isEmpty)
    }

    /// It closed itself with the clock that was just cancelled, and YouTube left
    /// the question open.
    @Test func aQuestionWhoseTimeIsOverIsClosedAtThePlatform() async throws {
        let platform = Platform([
            ("GET *liveBroadcasts?", #"{"items":[{"id":"v","snippet":{"title":"S","liveChatId":"chat"}}]}"#, 200), ("POST *liveChat/messages?", #"{"id":"p1"}"#, 200),
            ("POST *transition", #"{"id":"p1","snippet":{"pollDetails":{"metadata":{"options":[{"tally":"5"},{"tally":"2"}]}}}}"#, 200),
        ])
        let polls = try studio(nil, platform, youtube: true).polls
        await polls.begin(Poll(question: "Da?", options: ["Da", "Nu"], seconds: 1), on: [.youtube])
        // Up to a minute: on a machine with much to do, ten seconds were not enough.
        for _ in 0 ..< 2400 where polls.running?.told[.youtube] != [5, 2] { try await Task.sleep(for: .milliseconds(25)) }
        #expect(polls.running?.isOpen == false && polls.running?.told[.youtube] == [5, 2] && platform.asked.contains { $0.url?.absoluteString.contains("status=closed") == true })
    }

    // MARK: - On the picture

    @Test func aMessageStaysOffAPictureThatGoesToTwitch() throws {
        let pm = makeTestManager(), studio = try studio(pm)
        let wide = pm.screens.addStream(.wide), tall = pm.screens.addStream(.tall), message = Self.message("1")
        studio.put(message)
        #expect(pm.layers.layers(on: wide.id).count == 1 && pm.layers.layers(on: tall.id).count == 1 && pm.layers.layers(on: Layers.room).isEmpty)
        studio.messageScreens = [Layers.room]
        #expect(pm.layers.layers(on: Layers.room).count == 1)

        _ = studio.broadcast.add(.twitch)
        studio.put(message)
        #expect(studio.refusals(of: message) == [.wide: "Twitch"])
        #expect(pm.layers.layers(on: wide.id).isEmpty && pm.layers.layers(on: tall.id).count == 1)
        // Its own are allowed there.
        studio.put(Self.message("2", .twitch))
        #expect(pm.layers.layers(on: wide.id).count == 1)
        // A moderator took it out of the chat.
        studio.chat.take(.removed("twitch 2"), from: .twitch)
        #expect(studio.onPicture == nil && pm.layers.message == nil && pm.layers.layers(on: Layers.room).isEmpty)
    }

    // MARK: - The lines

    @Test func aLineIsGradedByWhatItLosesAndNotByAStillPicture() {
        var line = LineStatistics(goal: 6_000_000)
        #expect(line.grade == nil)
        for _ in 0 ..< 5 { line.add(.init(speed: 900_000)) }
        #expect(line.grade == .good && line.reasons.isEmpty, "a slide that stands takes little")
        line.add(.init(speed: 2_000_000, dropped: 12, waiting: 3))
        #expect(line.grade == .poor && line.reasons == [.dropped, .slow] && line.droppedLately == 12)
        for _ in 0 ..< 5 { line.add(.init(speed: 6_000_000, trip: 0.4)) }
        #expect(line.grade == .fair && line.reasons == [.far] && line.dropped == 12)
        line.isBroken = true
        #expect(line.grade == .poor && line.reasons == [.broken])
    }

    @Test func aLineLosesDataOnlyWhenItLasts() {
        var line = LineStatistics(goal: 6_000_000)
        for resent in [0, 0.4, 0, 0.1, 0] { line.add(.init(speed: 6_000_000, resent: resent)) }
        #expect(line.reasons.isEmpty)
        for _ in 0 ..< 3 { line.add(.init(speed: 6_000_000, resent: 0.05)) }
        #expect(line.reasons == [.resent])
    }
}
