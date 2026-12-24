//
//  ChatDesk.swift
//  TopPresenter
//
//  The chats of the platforms in one list, for whoever answers.
//

import Foundation
import Observation

@Observable
@MainActor
final class ChatDesk {
    enum State: Equatable {
        case off, connecting, reading
        /// It is tried again by itself.
        case waiting(String)
        case ended
        /// Only the operator can change it.
        case failed(String)

        var isTrying: Bool { switch self { case .off, .ended, .failed: false; default: true } }
    }

    /// More is not read by anybody, and each is a row.
    nonisolated static let most = 500
    private enum Secret {
        static let youtube = UUID(uuidString: "00000000-0000-4000-8000-0000000D0001")!
        static let twitch = UUID(uuidString: "00000000-0000-4000-8000-0000000D0002")!
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keys: StreamKeys
    @ObservationIgnored private var tasks: [ChatPlatform: Task<Void, Never>] = [:]

    /// A moderator took it out: it may be on the picture.
    @ObservationIgnored var takenAway: (ChatMessage.ID) -> Void = { _ in }

    private(set) var states: [ChatPlatform: State] = [:]
    /// The oldest first.
    private(set) var messages: [ChatMessage] = []
    /// Those that came while nobody had the list open.
    private(set) var unread = 0
    @ObservationIgnored var isSeen = false { didSet { if isSeen { unread = 0 } } }

    /// The page of the broadcast. Another one for each service.
    var youtubeLink: String { didSet { defaults.set(youtubeLink, forKey: "chat_youtube") } }
    private(set) var hasYouTubeKey: Bool
    /// The id of the app that is registered at Twitch.
    var twitchClient: String { didSet { defaults.set(twitchClient, forKey: "chat_twitchClient") } }
    private(set) var twitch: TwitchPass?

    init(defaults: UserDefaults = .standard, keys: StreamKeys = .keychain) {
        (self.defaults, self.keys) = (defaults, keys)
        youtubeLink = defaults.string(forKey: "chat_youtube") ?? ""
        twitchClient = defaults.string(forKey: "chat_twitchClient") ?? ""
        // What is in the keychain is asked for when the chat is used first.
        hasYouTubeKey = defaults.bool(forKey: "chat_hasYouTubeKey")
        twitch = nil
        hasTwitch = defaults.bool(forKey: "chat_hasTwitch")
    }

    // MARK: - What is there

    private(set) var hasTwitch: Bool

    func state(_ platform: ChatPlatform) -> State { states[platform] ?? .off }

    func isSetUp(_ platform: ChatPlatform) -> Bool {
        switch platform {
        case .youtube: hasYouTubeKey && YouTubeChat.video(in: youtubeLink) != nil
        case .twitch: hasTwitch
        }
    }

    /// The list has a place beside the looks.
    var isUsed: Bool { ChatPlatform.allCases.contains(where: isSetUp) || !messages.isEmpty }

    /// False: the keychain did not take it.
    func setYouTubeKey(_ key: String) -> Bool {
        guard keys.write(key, Secret.youtube) else { return false }
        hasYouTubeKey = !key.isEmpty
        defaults.set(hasYouTubeKey, forKey: "chat_hasYouTubeKey")
        return true
    }

    /// nil: signed out.
    @discardableResult
    func setTwitch(_ pass: TwitchPass?) -> Bool {
        let text = pass.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        guard keys.write(text, Secret.twitch) else { return false }
        (twitch, hasTwitch) = (pass, pass != nil)
        defaults.set(hasTwitch, forKey: "chat_hasTwitch")
        if pass == nil { stop(.twitch) }
        return true
    }

    /// Who is signed in, for the page.
    func readTwitch() {
        guard hasTwitch, twitch == nil else { return }
        twitch = try? JSONDecoder().decode(TwitchPass.self, from: Data(keys.read(Secret.twitch).utf8))
    }

    // MARK: - Reading

    /// Those that are set up, with the stream.
    func startAll() { for platform in ChatPlatform.allCases where isSetUp(platform) && !state(platform).isTrying { start(platform) } }

    func start(_ platform: ChatPlatform) {
        stop(platform)
        states[platform] = .connecting
        tasks[platform] = Task { [weak self] in await self?.follow(platform) }
    }

    func stop(_ platform: ChatPlatform) {
        tasks[platform]?.cancel()
        (tasks[platform], states[platform]) = (nil, nil)
    }

    private func follow(_ platform: ChatPlatform) async {
        var pause = 2.0
        while !Task.isCancelled {
            do {
                try await read(platform)
                if !Task.isCancelled { states[platform] = .ended }
                return
            } catch is TwitchChat.PassExpired {
                guard await renew() else { return }
                continue
            } catch let notYet as ChatNotYet {
                pause = 30
                if !Task.isCancelled { states[platform] = .waiting(notYet.text) }
            } catch {
                guard !Task.isCancelled else { return }
                if YouTubeChat.isFinal(error) { return states[platform] = .failed(error.localizedDescription) }
                // It was there: the next pauses are short again.
                if state(platform) == .reading { pause = 2 }
                states[platform] = .waiting(error.localizedDescription)
            }
            try? await Task.sleep(for: .seconds(pause))
            pause = min(pause * 2, 30)
        }
    }

    private func read(_ platform: ChatPlatform) async throws {
        let tell: @Sendable (ChatEvent) async -> Void = { [weak self] event in await self?.take(event, from: platform) }
        switch platform {
        case .youtube:
            guard let video = YouTubeChat.video(in: youtubeLink) else {
                throw ChatFault(text: String(localized: "This is not a link to a video on YouTube.", comment: "Error — chat of a stream"))
            }
            try await YouTubeChat(video: video, key: keys.read(Secret.youtube)).read(tell)
        case .twitch:
            readTwitch()
            guard let twitch else { throw ChatFault(text: String(localized: "Twitch asks for a new sign-in.", comment: "Error — chat of a stream")) }
            try await TwitchChat(pass: twitch).read(tell)
        }
    }

    /// The pass of four hours is over. False: the operator has to sign in.
    private func renew() async -> Bool {
        guard let old = twitch else { return false }
        do {
            let new = try await TwitchSignIn(client: old.client).renew(old)
            setTwitch(new)
            return true
        } catch {
            states[.twitch] = error is ChatFault ? .failed(error.localizedDescription) : .waiting(error.localizedDescription)
            guard !(error is ChatFault) else { return false }
            try? await Task.sleep(for: .seconds(10))
            return !Task.isCancelled
        }
    }

    func take(_ event: ChatEvent, from platform: ChatPlatform) {
        switch event {
        case .connected: states[platform] = .reading
        case .ended: states[platform] = .ended
        case .removed(let id):
            messages.removeAll { $0.id == id }
            takenAway(id)
        case .messages(let new):
            let known = Set(messages.suffix(200).map(\.id)), new = new.filter { !known.contains($0.id) }
            guard !new.isEmpty else { return }
            messages.append(contentsOf: new)
            messages.sort { $0.time < $1.time }
            if messages.count > Self.most { messages.removeFirst(messages.count - Self.most) }
            if !isSeen { unread += new.count }
        }
    }

    func clear() { (messages, unread) = ([], 0) }
}
