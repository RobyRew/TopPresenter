//
//  LineStatistics.swift
//  TopPresenter
//
//  How a line to a platform is doing, and how it has been.
//

import Foundation

nonisolated enum LiveGrade: Int, Comparable, Sendable {
    case poor, fair, good
    static func < (one: LiveGrade, other: LiveGrade) -> Bool { one.rawValue < other.rawValue }
}

nonisolated struct LineStatistics: Equatable, Sendable {
    /// What was measured in the last two seconds.
    struct Sample: Equatable, Sendable {
        var time = Date.now
        /// Bits a second.
        var speed = 0.0
        /// Pictures left out because it was too slow.
        var dropped = 0
        /// Seconds to the platform and back; nil: not measured.
        var trip: Double?
        /// The part that had to be sent twice.
        var resent = 0.0
        /// Seconds of the stream that wait in this Mac.
        var waiting = 0.0
    }
    /// What is wrong, the worst first.
    enum Reason: Hashable, Sendable { case broken, dropped, slow, waiting, resent, far }

    /// What it should be.
    var goal = 0.0
    /// It is there, this time.
    var since = Date.now
    private(set) var samples: [Sample] = []
    var bytes = 0
    private(set) var dropped = 0
    /// It broke, and was there again.
    var breaks = 0
    /// It is away now.
    var isBroken = false

    /// Half an hour.
    static let kept = 900

    mutating func add(_ sample: Sample) {
        samples.append(sample)
        if samples.count > Self.kept { samples.removeFirst(samples.count - Self.kept) }
        dropped += sample.dropped
        isBroken = false
    }

    var now: Sample? { samples.last }
    /// The pictures of the last ten seconds.
    var droppedLately: Int { samples.suffix(5).reduce(0) { $0 + $1.dropped } }
    /// Over the last ten seconds: whole pictures come in lumps.
    var speed: Double {
        let last = samples.suffix(5)
        return last.isEmpty ? 0 : last.reduce(0) { $0 + $1.speed } / Double(last.count)
    }

    var reasons: [Reason] {
        guard !isBroken else { return [.broken] }
        guard let now else { return [] }
        var out: [Reason] = []
        if droppedLately > 0 { out.append(.dropped) }
        // A slide that does not move takes little: only together with pictures
        // that wait is it the line that is slow.
        if now.waiting > 1 { out.append(speed < goal * 0.8 ? .slow : .waiting) }
        // Again and again: a single lump comes from a Mac that is busy as well,
        // and a cable does not help there.
        if samples.suffix(5).count(where: { $0.resent > 0.03 }) >= 3 { out.append(.resent) }
        if (now.trip ?? 0) > 0.3 { out.append(.far) }
        return out
    }

    /// nil: nothing was sent yet.
    var grade: LiveGrade? {
        guard !isBroken else { return .poor }
        guard !samples.isEmpty else { return nil }
        let reasons = reasons
        return reasons.contains(.dropped) || reasons.contains(.slow) ? .poor : reasons.isEmpty ? .good : .fair
    }
}
