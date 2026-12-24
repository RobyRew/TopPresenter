//
//  StreamDestination.swift
//  TopPresenter
//
//  The places a stream can go to. What each platform allows was read on its own
//  pages: docs/STREAMING.md.
//

import Foundation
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

    /// The passwords of this Mac.
    static let keychain = StreamKeys(read: Keychain.read, write: Keychain.write)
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

    /// An empty one is taken out.
    @Sendable static func write(_ key: String, for id: UUID) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            let status = SecItemDelete(query(id) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(key.utf8)
        let status = SecItemUpdate(query(id) as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var new = query(id)
        new[kSecValueData] = data
        new[kSecAttrLabel] = service
        return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
    }
}
