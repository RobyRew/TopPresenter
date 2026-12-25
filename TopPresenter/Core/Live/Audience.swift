//
//  Audience.swift
//  TopPresenter
//
//  How many watch, everywhere together and at each platform, and what the
//  platform says about the picture it gets.
//

import Foundation
import Observation

@Observable
@MainActor
final class Audience {
    struct Sample: Equatable, Sendable { var time: Date, value: Double }

    struct Count: Equatable {
        var numbers = LiveNumbers()
        var health: LiveHealth?
        var most = 0
        var samples: [Sample] = []
        /// Why there is nothing.
        var fault: String?
    }

    /// Four hours, one for every half minute.
    private static let kept = 480
    /// A question to YouTube costs three units of the 10,000 of a day.
    private static let pause = 30.0

    @ObservationIgnored private let accounts: LiveAccounts
    private(set) var counts: [StreamPlatform: Count] = [:]
    private(set) var samples: [Sample] = []
    private(set) var most = 0
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// The stream runs, or somebody looks at the page.
    @ObservationIgnored private var reasons: Set<String> = []

    init(_ accounts: LiveAccounts) { self.accounts = accounts }

    /// nil: nobody tells.
    var viewers: Int? {
        let told = counts.values.compactMap(\.numbers.viewers)
        return told.isEmpty ? nil : told.reduce(0, +)
    }

    func watch(_ isOn: Bool, because reason: String) {
        if isOn { reasons.insert(reason) } else { reasons.remove(reason) }
        if reasons.isEmpty {
            asking?.cancel()
            asking = nil
        } else if asking == nil {
            asking = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.ask()
                    try? await Task.sleep(for: .seconds(Self.pause))
                }
            }
        }
    }

    /// A new broadcast begins with nothing.
    func begin() { (counts, samples, most) = ([:], [], 0) }
    func forget(_ platform: StreamPlatform) { counts[platform] = nil }

    /// At once, after something was changed.
    func ask() async {
        await withTaskGroup(of: (StreamPlatform, Result<(LiveNumbers, LiveHealth?), any Error>).self) { group in
            for platform in accounts.used {
                group.addTask { [accounts] in
                    do { return (platform, .success(try await accounts.numbers(platform))) } catch { return (platform, .failure(error)) }
                }
            }
            for await (platform, answer) in group { take(answer, of: platform) }
        }
        guard !Task.isCancelled, let viewers else { return }
        most = max(most, viewers)
        samples = Self.added(Double(viewers), to: samples)
    }

    func take(_ answer: Result<(LiveNumbers, LiveHealth?), any Error>, of platform: StreamPlatform, at time: Date = .now) {
        var count = counts[platform] ?? Count()
        switch answer {
        case .success(let (numbers, health)):
            (count.numbers, count.health, count.fault) = (numbers, health, nil)
            if let viewers = numbers.viewers {
                count.most = max(count.most, viewers)
                count.samples = Self.added(Double(viewers), to: count.samples, at: time)
            }
        case .failure(let error):
            // The title stays; how many watch is not known now.
            count.numbers.viewers = nil
            count.fault = (error as? ChatNotYet)?.text ?? error.localizedDescription
        }
        if counts[platform] != count { counts[platform] = count }
    }

    private static func added(_ value: Double, to samples: [Sample], at time: Date = .now) -> [Sample] { samples.suffix(kept - 1) + [Sample(time: time, value: value)] }
}
