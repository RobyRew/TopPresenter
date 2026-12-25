//
//  ChatMessage.swift
//  TopPresenter
//
//  What people write under a stream, whichever platform it comes from.
//

import Foundation

nonisolated enum ChatPlatform: String, Codable, CaseIterable, Sendable {
    case youtube, twitch

    var name: String { stream.name }
    var stream: StreamPlatform { self == .youtube ? .youtube : .twitch }
    /// Letters in one message.
    var most: Int { self == .youtube ? 200 : 500 }
    init?(_ stream: StreamPlatform) {
        switch stream {
        case .youtube: self = .youtube
        case .twitch: self = .twitch
        default: return nil
        }
    }
}

nonisolated struct ChatMessage: Identifiable, Equatable, Sendable {
    enum Role: Sendable { case viewer, moderator, owner }

    /// With the platform in front: two may use the same.
    let id: String
    let platform: ChatPlatform
    var author: String
    /// The platform's id of who wrote it: a name can be another one tomorrow.
    var authorID = ""
    var text: String
    var role = Role.viewer
    /// Something was given with it, in the platform's words: "10,00 €".
    var gift: String?
    /// Whom it answers.
    var answers: String?
    var time = Date.now

    /// As the platform knows it.
    var foreignID: String { String(id.dropFirst(platform.rawValue.count + 1)) }
}

/// What a platform says while it is being read.
nonisolated enum ChatEvent: Equatable, Sendable {
    case connected
    case messages([ChatMessage])
    /// Taken away by a moderator.
    case removed(String)
    /// Shut out: with all that they wrote.
    case removedAuthor(String)
    /// How a question to the viewers stands.
    case votes(poll: String, [Int])
    /// The stream is over.
    case ended
}

/// The channel has another broadcast now, with a chat of its own.
nonisolated struct ChatMoved: Error {}

/// There is nothing to read before the broadcast begins.
nonisolated struct ChatNotYet: Error { let text: String }

/// Something only the operator can change, in words that say what.
nonisolated struct ChatFault: LocalizedError, Equatable {
    let text: String
    var errorDescription: String? { text }

    /// Trying again does not help: the key, the quota, the rights.
    static func isFinal(_ error: any Error) -> Bool {
        switch error {
        // Too often in a minute, or a place in the chat that is too old.
        case let refusal as YouTubeLive.Refusal: !["rateLimitExceeded", "userRateLimitExceeded", "pageTokenInvalid"].contains(refusal.reason)
        case let refusal as TwitchLive.Refusal: refusal.status != 429
        default: error is ChatFault
        }
    }
}
