//
//  VerseNumbers.swift
//  TopPresenter
//
//  Which verses of a chapter: "16-18,20". A first and a last number were kept
//  instead, and verses 16 and 18 chosen from the list came back from a session,
//  or from their own reference typed into ⌘K, with 17 between them.
//

import Foundation

nonisolated struct VerseNumbers: Hashable, Sendable {
    /// In their order, a number apart at least; never empty.
    let spans: [ClosedRange<Int>]

    init?(_ parts: some Sequence<ClosedRange<Int>>) {
        var spans: [ClosedRange<Int>] = []
        for part in parts.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = spans.last, part.lowerBound - 1 <= last.upperBound {
                spans[spans.count - 1] = last.lowerBound...max(last.upperBound, part.upperBound)
            } else {
                spans.append(part)
            }
        }
        guard !spans.isEmpty else { return nil }
        self.spans = spans
    }

    /// As `text` writes them.
    init?(_ text: String) {
        self.init(text.split(separator: ",").compactMap { part in
            let ends = part.split(separator: "-").compactMap { Int($0) }
            return ends.first.map { $0...max($0, ends.last ?? $0) }
        })
    }

    var first: Int { spans[0].lowerBound }
    var last: Int { spans[spans.count - 1].upperBound }
    var hasGap: Bool { spans.count > 1 }

    /// Whether any verse from `first` to `last` is one of them: what a
    /// translation prints as "16-17" is chosen with either.
    func includes(_ first: Int, _ last: Int) -> Bool { spans.contains { $0.lowerBound <= last && first <= $0.upperBound } }

    var text: String {
        spans.map { $0.lowerBound == $0.upperBound ? "\($0.lowerBound)" : "\($0.lowerBound)-\($0.upperBound)" }.joined(separator: ",")
    }
}
