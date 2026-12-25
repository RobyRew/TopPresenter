//
//  StreamDestination.swift
//  TopPresenter
//
//  The places a stream can go to. What each platform allows was read on its own
//  pages: docs/STREAMING.md.
//

import Foundation
import os
import Security

nonisolated enum StreamPlatform: String, Codable, CaseIterable, Sendable {
    case youtube, twitch, facebook, instagram, tiktok, kick, telegram, x, own

    /// Names of companies are the same in every language.
    var name: String {
        switch self {
        case .youtube: "YouTube"
        case .twitch: "Twitch"
        case .facebook: "Facebook"
        case .instagram: "Instagram"
        case .tiktok: "TikTok"
        case .kick: "Kick"
        case .telegram: "Telegram"
        case .x: "X"
        case .own: String(localized: "Own server", comment: "Stream destination — an address of one's own")
        }
    }

    /// The same for everybody there; empty where each account is given its own.
    var address: String {
        switch self {
        case .youtube: "rtmps://a.rtmps.youtube.com/live2"
        case .twitch: "rtmps://ingest.global-contribute.live-video.net/app"
        case .facebook: "rtmps://live-api-s.facebook.com:443/rtmp"
        case .instagram, .tiktok, .kick, .telegram, .x, .own: ""
        }
    }

    /// nil: both.
    var onlyShape: StreamShape? {
        switch self {
        case .instagram: .tall
        case .twitch, .kick: .wide
        default: nil
        }
    }

    /// The page the key is on.
    var keyPage: URL? {
        switch self {
        case .youtube: URL(string: "https://studio.youtube.com/channel/UC/livestreaming")
        case .twitch: URL(string: "https://dashboard.twitch.tv/settings/stream")
        case .facebook: URL(string: "https://www.facebook.com/live/producer")
        case .instagram: URL(string: "https://www.instagram.com")
        case .tiktok: URL(string: "https://livecenter.tiktok.com/producer")
        case .kick: URL(string: "https://dashboard.kick.com/stream")
        case .x: URL(string: "https://studio.x.com/producer")
        case .telegram, .own: nil
        }
    }

    /// It ends or hides a stream whose picture does not move.
    var needsMovement: Bool { self == .facebook || self == .instagram }

    /// Its rules allow no messages, or not even names, of other platforms in
    /// the picture.
    var refusesOtherChats: Bool { self == .twitch || self == .tiktok }
}

nonisolated struct StreamDestination: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var platform: StreamPlatform
    /// What the operator calls it: a church can have two channels in one place.
    var name: String
    var address: String
    var shape: StreamShape
    /// It goes on the air with the others.
    var isOn = true

    init(_ platform: StreamPlatform) {
        self.platform = platform
        (name, address, shape) = (platform.name, platform.address, platform.onlyShape ?? .wide)
    }
}

/// Whoever has the key of a stream can go on the air in the name of its owner:
/// it is not in the settings of the app, and in no file that is exported.
nonisolated struct StreamKeys: Sendable {
    var read: @Sendable (UUID) -> String
    /// False: it was not taken.
    var write: @Sendable (String, UUID) -> Bool
    var isThere: @Sendable (UUID) -> Bool

    /// The passwords of this Mac.
    static let keychain = StreamKeys(read: Keychain.read, write: Keychain.write, isThere: Keychain.isThere)

    /// The only way to read one. macOS asks the person whether this app may, after
    /// every update anew, and `read` waits for the answer: at the start of the app
    /// it stood on the main thread, and no window came up. Nor does it stand on one
    /// of the few threads all tasks share.
    func secret(_ id: UUID) async -> String { await wanted(id) ?? "" }

    /// nil: whoever waited was cancelled. The question of macOS cannot be taken
    /// back, but nothing here hangs on it any more. Whoever wants the key again
    /// while it stands gets the answer to it: "Allow" is good for one reading.
    func wanted(_ id: UUID) async -> String? {
        let (answers, answer) = AsyncStream<String>.makeStream(), read = read, questions = questions
        if let question = questions.join(id, answer) {
            DispatchQueue.global(qos: .userInitiated).async { questions.close(question, of: id, with: read(id)) }
        }
        for await key in answers { return Task.isCancelled ? nil : key }
        return nil
    }

    let questions = Questions()

    /// Those that stand, and who waits for the answer.
    final class Questions: Sendable {
        final class Question: Sendable { fileprivate let waiting = OSAllocatedUnfairLock<[AsyncStream<String>.Continuation]>(initialState: []) }
        private let open = OSAllocatedUnfairLock<[UUID: Question]>(initialState: [:])

        /// nil: it is asked already.
        fileprivate func join(_ id: UUID, _ answer: AsyncStream<String>.Continuation) -> Question? {
            open.withLock { open in
                let old = open[id], question = old ?? Question()
                open[id] = question
                question.waiting.withLock { $0.append(answer) }
                return old == nil ? question : nil
            }
        }

        fileprivate func close(_ question: Question, of id: UUID, with key: String) {
            open.withLock { if $0[id] === question { $0[id] = nil } }
            for answer in question.waiting.withLock({ $0 }) {
                answer.yield(key)
                answer.finish()
            }
        }

        /// The key is another one now: who asks from here on reads that.
        func forget(_ id: UUID) { open.withLock { $0[id] = nil } }
    }
}

private nonisolated enum Keychain {
    private static let service = "TopPresenter stream key"

    private static func query(_ id: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: id.uuidString]
    }

    @Sendable static func read(_ id: UUID) -> String {
        var query = query(id), found: CFTypeRef?
        query[kSecReturnData] = true
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Without what is in it: for that alone macOS does not ask.
    @Sendable static func isThere(_ id: UUID) -> Bool {
        var query = query(id), found: CFTypeRef?
        query[kSecReturnAttributes] = true
        return SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess
    }

    /// An empty one is taken out. One that is there is not changed but made anew:
    /// it belongs to the version of the app that wrote it, and a change would be
    /// asked about.
    @Sendable static func write(_ key: String, for id: UUID) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { return false }
        guard !key.isEmpty else { return true }
        var new = query(id)
        new[kSecValueData] = Data(key.utf8)
        new[kSecAttrLabel] = service
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
