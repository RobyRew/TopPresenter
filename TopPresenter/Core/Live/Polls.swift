//
//  Polls.swift
//  TopPresenter
//
//  One question to the viewers of all platforms at once. Where a platform has
//  polls of its own, its viewers press a button there; everywhere else they
//  write the number of their answer into the chat, and it is counted here.
//

import Foundation
import Observation

nonisolated struct Poll: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var question = ""
    var options = ["", ""]
    /// How long it is open.
    var seconds = 120

    /// What fits everywhere: Twitch takes 60 letters and 25, YouTube four
    /// answers.
    static let questionMost = 60, optionMost = 25, optionsMost = 4
    static let lengths = [60, 120, 180, 300, 600]

    /// Those that say something.
    var answers: [String] { options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
    var isReady: Bool {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines), answers = answers
        return (1...Self.questionMost).contains(question.count) && (2...Self.optionsMost).contains(answers.count) && answers.allSatisfy { $0.count <= Self.optionMost }
            && Set(answers.map { $0.lowercased() }).count == answers.count
    }

    /// Which answer a message means: its number, or its words. nil: it is only
    /// a message.
    func vote(in text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), answers = answers
        if let match = text.prefixMatch(of: /[!#]?\s?(\d)(?:[\.\)\:!]|\s|$)/), let number = match.1.wholeNumberValue, (1...answers.count).contains(number) {
            // "3 ani" is an answer to something else.
            return text.count <= 3 || plain(String(text[match.range.upperBound...])) == plain(answers[number - 1]) ? number - 1 : nil
        }
        return answers.firstIndex { plain($0) == plain(text) }
    }
    private func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }
}

/// Written by the platform with a number of its own.
nonisolated private extension Substring { var wholeNumberValue: Int? { first?.wholeNumberValue } }

struct RunningPoll: Equatable {
    enum Way: Equatable {
        case asking
        /// The platform counts.
        case own(String)
        /// The numbers in its chat are counted. With the reason, where the
        /// platform could have done it.
        case counted(String?)
    }

    var poll: Poll
    var began = Date.now
    var ends: Date
    var isOpen = true
    var ways: [ChatPlatform: Way] = [:]
    /// Told by the platforms.
    var told: [ChatPlatform: [Int]] = [:]
    /// Who has written which number, with the platform in front: the last one
    /// counts.
    var written: [String: Int] = [:]
    var writers: [String: ChatPlatform] = [:]

    func votes(of platform: ChatPlatform) -> [Int] {
        var out = told[platform] ?? []
        out += Array(repeating: 0, count: max(poll.answers.count - out.count, 0))
        for (who, option) in written where writers[who] == platform { out[option] += 1 }
        return Array(out.prefix(poll.answers.count))
    }
    /// Of all of them, or of one.
    func votes(_ platform: ChatPlatform? = nil) -> [Int] {
        if let platform { return votes(of: platform) }
        return ways.keys.reduce(Array(repeating: 0, count: poll.answers.count)) { zip($0, votes(of: $1)).map(+) }
    }
}

@Observable
@MainActor
final class PollDesk {
    @ObservationIgnored private let accounts: LiveAccounts
    @ObservationIgnored private let chat: ChatDesk
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "live_polls"

    /// What is being written: the window it is written in may close.
    var draft = Poll()
    /// Written beforehand, for a service.
    private(set) var prepared: [Poll] { didSet { if prepared != oldValue, let data = try? JSONEncoder().encode(prepared) { defaults.set(data, forKey: Self.key) } } }
    private(set) var running: RunningPoll? { didSet { if running != oldValue { changed() } } }
    /// It has other numbers now.
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored private var clock: Task<Void, Never>?

    init(_ accounts: LiveAccounts, _ chat: ChatDesk, defaults: UserDefaults) {
        (self.accounts, self.chat, self.defaults) = (accounts, chat, defaults)
        prepared = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Poll].self, from: $0) } ?? []
        chat.heard = { [weak self] in self?.count($0) }
        chat.voted = { [weak self] in self?.take($0, $1, $2) }
    }

    func keep(_ poll: Poll) { if let place = prepared.firstIndex(where: { $0.id == poll.id }) { prepared[place] = poll } else { prepared.append(poll) } }
    func forget(_ id: Poll.ID) { prepared.removeAll { $0.id == id } }

    // MARK: - Asking

    /// Where it can be asked: whose chat is read.
    var platforms: [ChatPlatform] { ChatPlatform.allCases.filter { chat.isSetUp($0) } }

    func begin(_ poll: Poll, on platforms: Set<ChatPlatform>) async {
        guard poll.isReady, !platforms.isEmpty else { return }
        await end()
        var new = RunningPoll(poll: poll, ends: .now + Double(poll.seconds))
        for platform in platforms { new.ways[platform] = .asking }
        running = new
        clock = Task { [weak self] in await self?.follow(poll.id) }
        for platform in platforms {
            // Its messages are needed for either way.
            if !chat.state(platform).isTrying { chat.start(platform) }
            let way = await ask(poll, on: platform)
            guard running?.poll.id == poll.id else { return }
            running?.ways[platform] = way
            if case .counted = way, accounts.rights(platform.stream).contains(.write) {
                let options = poll.answers.enumerated().map { "\($0.offset + 1) \($0.element)" }.joined(separator: " · ")
                _ = await chat.send("\(poll.question) \(options)", to: [platform])
            }
        }
    }

    private func ask(_ poll: Poll, on platform: ChatPlatform) async -> RunningPoll.Way {
        let rights = accounts.rights(platform.stream)
        guard rights.contains(.polls) else {
            // Nobody there would know that there is something to answer.
            return .counted(rights.contains(.write) ? nil : String(localized: "with a key alone the question cannot be written into its chat. Put it on the picture.", comment: "Reason in the note under a poll — after “YouTube did not take the poll:”"))
        }
        do {
            switch platform {
            case .youtube: return .own(try await accounts.youtube().open(poll, in: accounts.youtubeChat()))
            case .twitch: return .own(try await accounts.twitch().open(poll))
            }
        } catch let notYet as ChatNotYet { return .counted(notYet.text) } catch { return .counted(error.localizedDescription) }
    }

    /// YouTube tells its numbers with the chat; Twitch is asked. At the end of
    /// its time it is closed: YouTube has no time of its own.
    private func follow(_ id: Poll.ID) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let now = running, now.poll.id == id, now.isOpen else { return }
            if case .own(let poll) = now.ways[.twitch], let told = try? await accounts.twitch().votes(poll), running?.poll.id == id { running?.told[.twitch] = told.votes }
            if now.ends <= .now {
                guard !Task.isCancelled, running?.poll.id == id else { return }
                // end() cancels the clock, and this is it: what is asked of the
                // platforms after that would be cancelled as well.
                clock = nil
                return await end()
            }
        }
    }

    /// The numbers stay to be read.
    func end() async {
        guard let now = running, now.isOpen else { return }
        clock?.cancel()
        running?.isOpen = false
        for (platform, way) in now.ways {
            guard case .own(let id) = way else { continue }
            let last = switch platform {
            case .youtube: try? await accounts.youtube().close(id)
            case .twitch: try? await accounts.twitch().close(id)
            }
            if let last, !last.isEmpty, running?.poll.id == now.poll.id { running?.told[platform] = last }
        }
    }

    /// Off the page, and off the picture.
    func putAway() async {
        await end()
        running = nil
    }

    // MARK: - Counting

    private func count(_ messages: [ChatMessage]) {
        guard let now = running, now.isOpen else { return }
        for message in messages where message.time >= now.began.addingTimeInterval(-2) {
            guard case .counted = now.ways[message.platform], let vote = now.poll.vote(in: message.text) else { continue }
            let who = "\(message.platform.rawValue) \(message.authorID.isEmpty ? message.author : message.authorID)"
            running?.written[who] = vote
            running?.writers[who] = message.platform
        }
    }

    private func take(_ platform: ChatPlatform, _ poll: String, _ votes: [Int]) {
        guard case .own(poll) = running?.ways[platform] else { return }
        running?.told[platform] = votes
    }
}
