//
//  LiveAccounts.swift
//  TopPresenter
//
//  At which platforms the operator is signed in, and what can be done there.
//  Keys and passes are in the keychain; the settings only know that there is
//  one.
//

import Foundation
import Observation

/// What one platform allows this app. Shown as it is: a button that cannot do
/// anything is not there.
nonisolated struct LiveRights: OptionSet, Sendable {
    let rawValue: Int
    static let chat = LiveRights(rawValue: 1), viewers = LiveRights(rawValue: 2), write = LiveRights(rawValue: 4), moderate = LiveRights(rawValue: 8), polls = LiveRights(rawValue: 16),
               title = LiveRights(rawValue: 32), health = LiveRights(rawValue: 64)
}

nonisolated struct LiveNumbers: Equatable, Sendable {
    /// nil: off the air, or it is not told.
    var viewers: Int?
    var likes: Int?
    var title: String?
    var category: String?
}

nonisolated struct LiveHealth: Equatable, Sendable {
    var grade: LiveGrade?
    /// In the platform's words.
    var issues: [String] = []
}

@Observable
@MainActor
final class LiveAccounts {
    private enum Secret {
        static let youtube = UUID(uuidString: "00000000-0000-4000-8000-0000000D0001")!
        static let twitch = UUID(uuidString: "00000000-0000-4000-8000-0000000D0002")!
        static let google = UUID(uuidString: "00000000-0000-4000-8000-0000000D0003")!
        static let kick = UUID(uuidString: "00000000-0000-4000-8000-0000000D0004")!
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keys: StreamKeys
    @ObservationIgnored private let load: LiveLoad
    /// Something can be read now, or not any more.
    @ObservationIgnored var changed: (StreamPlatform) -> Void = { _ in }

    /// The page of the broadcast. Another one for each service; with a sign-in
    /// it is found by itself.
    var youtubeLink: String {
        didSet {
            defaults.set(youtubeLink, forKey: "chat_youtube")
            if youtubeLink != oldValue { show = nil }
        }
    }
    private(set) var hasYouTubeKey: Bool
    /// The ids of the apps that are registered there by the operator.
    var googleClient: String { didSet { defaults.set(googleClient, forKey: "chat_googleClient") } }
    var twitchClient: String { didSet { defaults.set(twitchClient, forKey: "chat_twitchClient") } }
    var kickClient: String { didSet { defaults.set(kickClient, forKey: "chat_kickClient") } }
    var kickChannel: String { didSet { defaults.set(kickChannel, forKey: "chat_kickChannel") } }
    private(set) var hasKickSecret: Bool
    /// As whom.
    private(set) var googleName: String
    private(set) var twitchName: String

    /// One for each platform, also for two that ask at the same time: a pass can
    /// be renewed only once.
    @ObservationIgnored private var keepers: [StreamPlatform: Task<PassKeeper, any Error>] = [:]
    @ObservationIgnored private var kickPass: String?
    @ObservationIgnored private var show: (show: YouTubeLive.Show, time: Date)?

    init(defaults: UserDefaults, keys: StreamKeys, load: @escaping LiveLoad = LiveNet.load) {
        (self.defaults, self.keys, self.load) = (defaults, keys, load)
        func text(_ key: String) -> String { defaults.string(forKey: key) ?? "" }
        youtubeLink = text("chat_youtube")
        // What is in the keychain is asked for when it is used first.
        hasYouTubeKey = defaults.bool(forKey: "chat_hasYouTubeKey")
        (googleClient, twitchClient, kickClient, kickChannel) = (text("chat_googleClient"), text("chat_twitchClient"), text("chat_kickClient"), text("chat_kickChannel"))
        hasKickSecret = defaults.bool(forKey: "chat_hasKickSecret")
        (googleName, twitchName) = (text("chat_googleName"), text("chat_twitchName"))
    }

    // MARK: - What is there

    func rights(_ platform: StreamPlatform) -> LiveRights {
        switch platform {
        case .youtube where !googleName.isEmpty: [.chat, .viewers, .write, .moderate, .polls, .title, .health]
        case .youtube where hasYouTubeKey && YouTubeChat.video(in: youtubeLink) != nil: [.chat, .viewers]
        case .twitch where !twitchName.isEmpty: [.chat, .viewers, .write, .moderate, .polls, .title]
        case .kick where hasKickSecret && !kickClient.isEmpty && KickLive.channel(in: kickChannel) != nil: [.viewers]
        default: []
        }
    }

    /// Those that can be set up at all.
    static let platforms: [StreamPlatform] = [.youtube, .twitch, .kick]
    var used: [StreamPlatform] { Self.platforms.filter { !rights($0).isEmpty } }

    // MARK: - Keys and passes

    /// False: the keychain did not take it.
    func setYouTubeKey(_ key: String) -> Bool {
        guard keys.write(key, Secret.youtube) else { return false }
        hasYouTubeKey = !key.isEmpty
        defaults.set(hasYouTubeKey, forKey: "chat_hasYouTubeKey")
        changed(.youtube)
        return true
    }

    func setKickSecret(_ secret: String) -> Bool {
        guard keys.write(secret, Secret.kick) else { return false }
        (hasKickSecret, kickPass) = (!secret.isEmpty, nil)
        defaults.set(hasKickSecret, forKey: "chat_hasKickSecret")
        changed(.kick)
        return true
    }

    func signIn(_ platform: StreamPlatform, secret: String = "") -> LiveSignIn {
        platform == .twitch ? LiveSignIn(service: .twitch, client: twitchClient.trimmingCharacters(in: .whitespacesAndNewlines), load: load)
            : LiveSignIn(service: .google, client: googleClient.trimmingCharacters(in: .whitespacesAndNewlines), secret: secret.trimmingCharacters(in: .whitespacesAndNewlines), load: load)
    }

    /// nil: signed out.
    @discardableResult
    func set(_ pass: LivePass?, for platform: StreamPlatform) -> Bool {
        guard keep(pass, for: platform) else { return false }
        keepers[platform] = nil
        let name = pass.map { $0.login.isEmpty ? $0.user : $0.login } ?? ""
        if platform == .twitch { twitchName = name } else { (googleName, show) = (name, nil) }
        defaults.set(name, forKey: platform == .twitch ? "chat_twitchName" : "chat_googleName")
        changed(platform)
        return true
    }

    private func keep(_ pass: LivePass?, for platform: StreamPlatform) -> Bool {
        let text = pass.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
        return keys.write(text, platform == .twitch ? Secret.twitch : Secret.google)
    }

    private func keeper(_ platform: StreamPlatform) async throws -> PassKeeper {
        let asked = keepers[platform] ?? Task { try await openKeeper(platform) }
        keepers[platform] = asked
        do { return try await asked.value } catch {
            if keepers[platform] == asked { keepers[platform] = nil }
            throw error
        }
    }

    private func openKeeper(_ platform: StreamPlatform) async throws -> PassKeeper {
        let kept = await keys.secret(platform == .twitch ? Secret.twitch : Secret.google)
        guard let pass = try? JSONDecoder().decode(LivePass.self, from: Data(kept.utf8)) else {
            throw ChatFault(text: platform == .twitch ? String(localized: "Twitch asks for a new sign-in.", comment: "Error — chat of a stream") : String(localized: "YouTube asks for a new sign-in.", comment: "Error — chat of a stream"))
        }
        let entry = LiveSignIn(service: platform == .twitch ? .twitch : .google, client: pass.client, secret: pass.secret, load: load)
        return PassKeeper(pass, renew: { try await entry.renew($0) }, kept: { [weak self] pass in _ = await self?.keep(pass, for: platform) })
    }

    // MARK: - The platforms

    /// Signed in, or else with the key.
    func youtube() async throws -> YouTubeLive { try await YouTubeLive(way: googleName.isEmpty ? .key(keys.secret(Secret.youtube)) : .pass(keeper(.youtube)), load: load) }
    func twitch() async throws -> TwitchLive { try await TwitchLive(keeper: keeper(.twitch), load: load) }

    /// The broadcast on YouTube: that of the channel, or without a sign-in the
    /// one of the link. A link is not looked at beside a sign-in: it would be the
    /// one of last week. Looked for again now and then, since the next service
    /// has another; sooner while it has not begun.
    func youtubeShow() async throws -> YouTubeLive.Show {
        if let show, show.time.timeIntervalSinceNow > (show.show.isRunning ? -300 : -45) { return show.show }
        let live = try await youtube(), video = googleName.isEmpty ? YouTubeChat.video(in: youtubeLink) : nil
        let known = googleName.isEmpty ? video.map { YouTubeLive.Show(video: $0) } : try await live.mine()
        guard var found = known else { throw ChatNotYet(text: String(localized: "There is no broadcast on this channel yet.", comment: "Error — chat of a stream")) }
        if found.chat == nil { found.chat = try? await YouTubeChat(live: live, video: found.video).liveChat() }
        show = (found, .now)
        return found
    }

    func youtubeChat() async throws -> String {
        guard let chat = try await youtubeShow().chat else {
            show = nil
            throw ChatNotYet(text: String(localized: "This video has no chat now: it is not live yet, or its chat is off.", comment: "Error — chat of a stream"))
        }
        return chat
    }

    func numbers(_ platform: StreamPlatform) async throws -> (LiveNumbers, LiveHealth?) {
        switch platform {
        case .youtube:
            let live = try await youtube(), show = try await youtubeShow(), numbers = try await live.numbers(of: show.video)
            // Told only to the owner.
            guard let stream = show.stream else { return (numbers, nil) }
            return (numbers, try? await live.health(of: stream))
        case .twitch: return (try await twitch().numbers(), nil)
        case .kick:
            guard let channel = KickLive.channel(in: kickChannel) else { throw ChatFault(text: String(localized: "Kick does not know this channel.", comment: "Error — viewers of a stream")) }
            let kick = KickLive(channel: channel, client: kickClient.trimmingCharacters(in: .whitespacesAndNewlines), secret: await keys.secret(Secret.kick), load: load)
            if let kickPass, let found = try await kick.numbers(kickPass) { return (found, nil) }
            let new = try await kick.pass()
            kickPass = new
            return (try await kick.numbers(new) ?? LiveNumbers(), nil)
        default: return (LiveNumbers(), nil)
        }
    }

    func rename(_ platform: StreamPlatform, _ title: String) async throws {
        switch platform {
        case .youtube:
            show = nil
            try await youtube().rename(youtubeShow(), title)
            show = nil
        case .twitch: try await twitch().rename(title)
        default: break
        }
    }
}
