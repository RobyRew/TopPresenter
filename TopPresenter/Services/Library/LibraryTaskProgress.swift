//
//  LibraryTaskProgress.swift
//  TopPresenter
//
//  What a long library job is doing, while it does it.
//
//  Importing seventy Bibles and deleting them again are both minutes of work,
//  and both used to happen on the main thread behind a spinning beach ball with
//  nothing to look at and no way to tell whether the app had hung. The work
//  moved off the main actor; this is what makes it legible while it runs.
//
//  The estimate is deliberately simple — elapsed / completed, extrapolated —
//  and deliberately not shown until a couple of items are done. A remaining
//  time computed from one sample of a seventy-file job is a number that swings
//  by minutes between updates, which is worse than no number at all.
//

import Foundation
import os

@MainActor
@Observable
final class LibraryTaskProgress {

    /// Cancellation as the BACKGROUND sees it.
    ///
    /// `isCancelled` below is main-actor state, which the UI needs and an
    /// importer cannot read: the song loop polls between files, synchronously,
    /// from its own actor. Making it `await` a main-actor hop per file would
    /// serialise the import against the very thread it was moved off.
    ///
    /// So the flag is mirrored behind a lock. `cancel()` and `begin()` write
    /// both; nothing else may write this one.
    private let cancelFlag = OSAllocatedUnfairLock(initialState: false)

    /// Readable from any thread, unlike `isCancelled`.
    nonisolated var isCancelledNow: Bool { cancelFlag.withLock { $0 } }

    enum Kind: Sendable {
        case importing, deleting, exporting, correcting

        var verb: String {
            switch self {
            case .importing: return String(localized: "Importing", comment: "Progress verb")
            case .deleting: return String(localized: "Deleting", comment: "Progress verb")
            case .exporting: return String(localized: "Exporting", comment: "Progress verb")
            case .correcting: return String(localized: "Correcting", comment: "Progress verb")
            }
        }
    }

    private(set) var kind: Kind = .importing
    private(set) var isRunning = false
    /// What is being worked on right now — a filename, a module name.
    private(set) var currentItem = ""
    private(set) var completed = 0
    private(set) var total = 0
    /// 0…1 within the CURRENT item, for jobs that can say (a Bible reports per
    /// book). -1 when the item cannot report sub-progress.
    private(set) var itemFraction: Double = -1

    private var startedAt: Date?
    private var itemStartedAt: Date?
    /// How long each finished item took. The estimate uses the mean of these
    /// rather than overall elapsed, so one enormous Bible early on does not
    /// poison the estimate for sixty small ones.
    private var itemDurations: [TimeInterval] = []

    var isCancelled = false
    /// False for a job that is one step from beginning to end: its Stop button
    /// greyed out as if it had been heard, and nothing stopped.
    private(set) var canStop = true

    // MARK: - Driving it

    func begin(_ kind: Kind, total: Int, canStop: Bool = true) {
        self.kind = kind
        self.canStop = canStop
        self.total = total
        completed = 0
        currentItem = ""
        itemFraction = -1
        itemDurations = []
        isCancelled = false
        cancelFlag.withLock { $0 = false }
        itemWeight = 1
        later = 0
        itemIsOpen = false
        isRunning = true
        startedAt = Date()
        itemStartedAt = Date()
    }

    /// The job learned how many items it has after it started (an export of
    /// every collection counts them off the main thread).
    func setTotal(_ total: Int) {
        self.total = max(total, completed, 1)
    }

    /// How many of `total` the current item stands for. A song import is ONE
    /// call for N files; counted as one item, the bar sat at 1/N for the whole
    /// import and jumped at the end.
    private var itemWeight = 1
    private var later = 0
    /// An item was started and not finished. Jobs that only report "starting
    /// item k" (deletes, exports) never called `finishItem`, so their bar
    /// never advanced; starting the next item finishes the open one.
    private var itemIsOpen = false

    func startItem(_ name: String, weight: Int = 1) {
        if itemIsOpen { finishItem() }
        currentItem = name
        itemFraction = -1
        itemWeight = max(weight, 1)
        itemIsOpen = true
        itemStartedAt = Date()
    }

    /// The files of one kind come next, and `later` of other kinds after them. How
    /// long one takes says nothing about another: after five Bibles, 28 000 songs
    /// were about to take 77 hours.
    func startKind(before later: Int) {
        if itemIsOpen { finishItem() }
        self.later = later
        itemDurations = []
    }

    /// Files that go in as one. The name of the first stood there until the last
    /// was in.
    func startItem(files: [PendingImportFile]) {
        startItem(files.count == 1 ? files[0].fileName : "", weight: files.count)
    }

    func setItemFraction(_ fraction: Double) {
        itemFraction = min(max(fraction, 0), 1)
    }

    func finishItem() {
        itemIsOpen = false
        if let itemStartedAt {
            // Per unit of weight, so the remaining-time estimate stays per file.
            let each = Date().timeIntervalSince(itemStartedAt) / Double(itemWeight)
            itemDurations.append(contentsOf: Array(repeating: each, count: min(itemWeight, 50)))
        }
        completed = min(completed + itemWeight, total)
        itemWeight = 1
        itemFraction = -1
        itemStartedAt = Date()
    }

    func end() {
        isRunning = false
        currentItem = ""
        itemFraction = -1
    }

    func cancel() {
        isCancelled = true
        cancelFlag.withLock { $0 = true }
    }

    // MARK: - Reading it

    /// Overall 0…1, counting how far into the current item we are when it says.
    var fraction: Double {
        guard total > 0 else { return 0 }
        let within = (itemFraction >= 0 ? itemFraction : 0) * Double(itemWeight)
        return min((Double(completed) + within) / Double(total), 1)
    }

    var elapsed: TimeInterval { startedAt.map { Date().timeIntervalSince($0) } ?? 0 }

    /// nil until there is enough evidence to be worth showing.
    ///
    /// Two finished items is the threshold: with one, the estimate is that
    /// item's duration times the count, which for a mixed batch is wrong by
    /// minutes and visibly jumps every time an item finishes. Silence beats a
    /// number nobody can trust.
    /// Songs are one item for all their files, which says how far it is: with
    /// nothing finished, an import of minutes had no estimate at all.
    var estimatedRemaining: TimeInterval? {
        guard later == 0 else { return nil }
        if itemIsOpen, itemWeight > 1, itemFraction > 0.03, let itemStartedAt, case let spent = Date().timeIntervalSince(itemStartedAt), spent > 5 {
            let done = itemFraction * Double(itemWeight)
            return spent / done * (Double(total - completed) - done)
        }
        guard itemDurations.count >= 2, completed < total else { return nil }
        let mean = itemDurations.reduce(0, +) / Double(itemDurations.count)
        let remaining = Double(total - completed) - (itemFraction >= 0 ? itemFraction : 0)
        return max(mean * remaining, 0)
    }

    /// Before anything starts, from what is about to be read. Rough, and said
    /// to be where it is shown: a large file is read at about 8 MB a second, and
    /// each song costs its own write and its place in the search.
    static func estimate(bytes: Int, songs: Int) -> TimeInterval { Double(bytes) / (8 * 1024 * 1024) + Double(songs) * 0.006 }

    // MARK: - Formatting

    static func formatted(_ interval: TimeInterval) -> String {
        let seconds = Int(interval.rounded())
        if seconds < 60 { return String(localized: "\(seconds)s", comment: "Duration") }
        let minutes = seconds / 60
        let rest = seconds % 60
        if minutes < 60 { return String(localized: "\(minutes)m \(rest)s", comment: "Duration") }
        return String(localized: "\(minutes / 60)h \(minutes % 60)m", comment: "Duration")
    }

    var statusLine: String {
        guard isRunning else { return "" }
        let position = min(completed + 1 + Int((itemFraction >= 0 ? itemFraction : 0) * Double(itemWeight - 1)), total)
        // What a correction counts is no number of songs or Bibles.
        var parts = [kind == .correcting ? kind.verb : "\(kind.verb) \(position.formatted())/\(total.formatted())"]
        if !currentItem.isEmpty { parts.append(currentItem) }
        return parts.joined(separator: " — ")
    }

    var timingLine: String {
        guard isRunning else { return "" }
        var parts = [String(localized: "\(Self.formatted(elapsed)) elapsed", comment: "Progress timing")]
        if let remaining = estimatedRemaining {
            parts.append(String(localized: "about \(Self.formatted(remaining)) left", comment: "Progress timing"))
        }
        return parts.joined(separator: " · ")
    }
}
