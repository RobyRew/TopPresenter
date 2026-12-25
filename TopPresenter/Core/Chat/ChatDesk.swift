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

    @ObservationIgnored private let accounts: LiveAccounts
    @ObservationIgnored private var tasks: [ChatPlatform: Task<Void, Never>] = [:]

    /// A moderator took it out: it may be on the picture.
    @ObservationIgnored var takenAway: (ChatMessage.ID) -> Void = { _ in }

    private(set) var states: [ChatPlatform: State] = [:]
    /// The oldest first.
    private(set) var messages: [ChatMessage] = []
    /// Those that came while nobody had the list open.
    private(set) var unread = 0
    /// Pages that show it: the main window and the one of the stream may both.
    @ObservationIgnored private var lookers = 0
    func look(_ isLooking: Bool) {
        lookers += isLooking ? 1 : -1
        if lookers > 0 { unread = 0 }
    }

    /// What is being written, and to whom: the page may close before it is sent.
    var draft = ""
    var answered: ChatMessage?

    /// New ones, and how a question of a platform stands: for the polls.
    @ObservationIgnored var heard: ([ChatMessage]) -> Void = { _ in }
    @ObservationIgnored var voted: (ChatPlatform, String, [Int]) -> Void = { _, _, _ in }

    /// What could not be sent, with the reason.
    private(set) var fault: String?
    private(set) var isSending = false

    init(_ accounts: LiveAccounts) { self.accounts = accounts }

    // MARK: - What is there

    func state(_ platform: ChatPlatform) -> State { states[platform] ?? .off }
    func isSetUp(_ platform: ChatPlatform) -> Bool { accounts.rights(platform.stream).contains(.chat) }
    var isUsed: Bool { ChatPlatform.allCases.contains(where: isSetUp) || !messages.isEmpty }

    /// Another key, or another person.
    func refresh(_ platform: ChatPlatform) {
        if !isSetUp(platform) { stop(platform) } else if state(platform).isTrying { start(platform) }
    }

    // MARK: - Writing

    /// Those one can write to.
    var writable: [ChatPlatform] { ChatPlatform.allCases.filter { accounts.rights($0.stream).contains(.write) } }

    /// True: somebody has it, and it is not written once more. Who has not is in
    /// `fault`. An answer goes to where the question was asked.
    @discardableResult
    func send(_ text: String, to platforms: Set<ChatPlatform>, answering message: ChatMessage? = nil) async -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !platforms.isEmpty else { return false }
        (isSending, fault) = (true, nil)
        defer { isSending = false }
        var faults: [String] = []
        for platform in ChatPlatform.allCases where platforms.contains(platform) {
            do {
                switch platform {
                case .youtube:
                    // It knows no answers: the name says who is meant.
                    let text = message.map { $0.platform == .youtube ? "@\($0.author.hasPrefix("@") ? String($0.author.dropFirst()) : $0.author) \(text)" : text } ?? text
                    try await accounts.youtube().say(String(text.prefix(platform.most)), in: accounts.youtubeChat())
                case .twitch: try await accounts.twitch().say(String(text.prefix(platform.most)), answering: message?.platform == .twitch ? message?.foreignID : nil)
                }
            } catch let notYet as ChatNotYet { faults.append("\(platform.name): \(notYet.text)") } catch { faults.append("\(platform.name): \(error.localizedDescription)") }
        }
        if !faults.isEmpty { fault = faults.joined(separator: " ") }
        return faults.count < platforms.count
    }

    func isMine(_ platform: ChatPlatform) -> Bool { accounts.rights(platform.stream).contains(.moderate) }

    /// Out of the chat of the platform, for everybody.
    func delete(_ message: ChatMessage) async {
        await moderate(message) { accounts in
            switch message.platform {
            case .youtube: try await accounts.youtube().delete(message.foreignID)
            case .twitch: try await accounts.twitch().delete(message.foreignID)
            }
        } then: { self.take(.removed(message.id), from: message.platform) }
    }

    /// `seconds`: nil shuts out for good.
    func shutOut(_ message: ChatMessage, for seconds: Int?) async {
        await moderate(message) { accounts in
            switch message.platform {
            case .youtube: try await accounts.youtube().shutOut(message.authorID, from: accounts.youtubeChat(), for: seconds)
            case .twitch: try await accounts.twitch().shutOut(message.authorID, for: seconds)
            }
        } then: { self.take(.removedAuthor(message.authorID), from: message.platform) }
    }

    private func moderate(_ message: ChatMessage, _ what: (LiveAccounts) async throws -> Void, then: () -> Void) async {
        fault = nil
        do {
            try await what(accounts)
            then()
        } catch let notYet as ChatNotYet { fault = notYet.text } catch { fault = error.localizedDescription }
    }

    func forgetFault() { fault = nil }

    // MARK: - Reading

    /// Those that are set up, with the stream. Which were not read before.
    func startAll() -> Set<ChatPlatform> {
        let new = ChatPlatform.allCases.filter { isSetUp($0) && !state($0).isTrying }
        new.forEach(start)
        return Set(new)
    }

    /// By the operator.
    func turn(_ platform: ChatPlatform, _ isOn: Bool) {
        turned(platform)
        if isOn { start(platform) } else { stop(platform) }
    }
    @ObservationIgnored var turned: (ChatPlatform) -> Void = { _ in }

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
            } catch is ChatMoved {
                if !Task.isCancelled { states[platform] = .connecting }
                pause = 1
            } catch let notYet as ChatNotYet {
                pause = 30
                if !Task.isCancelled { states[platform] = .waiting(notYet.text) }
            } catch {
                guard !Task.isCancelled else { return }
                if ChatFault.isFinal(error) { return states[platform] = .failed(error.localizedDescription) }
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
            let video = try await accounts.youtubeShow().video, reader = try await YouTubeChat(live: accounts.youtube(), video: video)
            try await withThrowingTaskGroup(of: Void.self) { group in
                defer { group.cancelAll() }
                group.addTask { try await reader.read(tell) }
                // The old chat does not say that there is a new broadcast.
                group.addTask { [weak self] in
                    while true {
                        try await Task.sleep(for: .seconds(60))
                        if await self?.hasMoved(from: video) == true { throw ChatMoved() }
                    }
                }
                try await group.next()
            }
        case .twitch: try await TwitchChat(live: accounts.twitch()).read(tell)
        }
    }

    private func hasMoved(from video: String) async -> Bool { (try? await accounts.youtubeShow().video).map { $0 != video } ?? false }

    func take(_ event: ChatEvent, from platform: ChatPlatform) {
        switch event {
        case .connected: states[platform] = .reading
        case .ended: states[platform] = .ended
        case .removed(let id):
            messages.removeAll { $0.id == id }
            takenAway(id)
        case .removedAuthor(let who):
            guard !who.isEmpty else { return }
            for message in messages where message.platform == platform && message.authorID == who { takenAway(message.id) }
            messages.removeAll { $0.platform == platform && $0.authorID == who }
        case .votes(let poll, let votes): voted(platform, poll, votes)
        case .messages(let new):
            let known = Set(messages.suffix(200).map(\.id)), new = new.filter { !known.contains($0.id) }
            guard !new.isEmpty else { return }
            messages.append(contentsOf: new)
            messages.sort { $0.time < $1.time }
            if messages.count > Self.most { messages.removeFirst(messages.count - Self.most) }
            if lookers == 0 { unread += new.count }
            heard(new)
        }
    }

    func clear() { (messages, unread) = ([], 0) }
}
