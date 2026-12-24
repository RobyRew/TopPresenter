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
}

nonisolated struct ChatMessage: Identifiable, Equatable, Sendable {
    enum Role: Sendable { case viewer, moderator, owner }

    /// With the platform in front: two may use the same.
    let id: String
    let platform: ChatPlatform
    var author: String
    var text: String
    var role = Role.viewer
    var time = Date.now
}

/// What a platform says while it is being read.
nonisolated enum ChatEvent: Equatable, Sendable {
    case connected
    case messages([ChatMessage])
    /// Taken away by a moderator.
    case removed(String)
    /// The stream is over.
    case ended
}

/// There is nothing to read before the broadcast begins.
nonisolated struct ChatNotYet: Error { let text: String }

/// Something only the operator can change, in words that say what.
nonisolated struct ChatFault: LocalizedError, Equatable {
    let text: String
    var errorDescription: String? { text }
}
