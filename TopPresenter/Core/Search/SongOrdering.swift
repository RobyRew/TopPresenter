//
//  SongOrdering.swift
//  TopPresenter
//
//  The library browser's sort orders, built OFF the main actor and maintained
//  incrementally.
//
//  They used to be computed lazily on the main actor, the first time a view
//  asked after any index change: 40 000 titles through `localizedStandardCompare`
//  (about 600 000 comparisons) on the thread that draws the window, after every
//  song edit and — because songs and verses shared one generation counter —
//  after every Bible switch too.
//

import Foundation
import Synchronization

nonisolated enum SongOrdering {
    /// A title without the signs before its first letter: “- Rămâi cu noi” and
    /// „Isus e viu” stood before A, among the numbers.
    static func sortable(_ title: String) -> String {
        guard let first = title.utf8.first else { return title }
        if (first >= 0x30 && first <= 0x39) || (first | 0x20 >= 0x61 && first | 0x20 <= 0x7A) { return title }
        let words = title.drop { !$0.isLetter && !$0.isNumber }
        return words.isEmpty || words.startIndex == title.startIndex ? title : String(words)
    }

    /// The strict total order for `key`. The entry index is the final
    /// tie-break, which makes it identical to a STABLE sort of `0..<n`; that
    /// is what lets an incremental insert land exactly where a full sort would
    /// have put the entry.
    static func precedes(_ a: Int32, _ b: Int32, in songs: [SongIndexEntry], key: SongSortKey) -> Bool {
        let x = songs[Int(a)], y = songs[Int(b)]
        switch key {
        case .title:
            let c = sortable(x.title).localizedStandardCompare(sortable(y.title))
            if c != .orderedSame { return c == .orderedAscending }
        case .author:
            let c = x.author.localizedStandardCompare(y.author)
            if c != .orderedSame { return c == .orderedAscending }
        case .songbook:
            // No songbook sorts last.
            let c = songbookKey(x).localizedStandardCompare(songbookKey(y))
            if c != .orderedSame { return c == .orderedAscending }
        case .language:
            let c = x.language.localizedStandardCompare(y.language)
            if c != .orderedSame { return c == .orderedAscending }
            let t = sortable(x.title).localizedStandardCompare(sortable(y.title))
            if t != .orderedSame { return t == .orderedAscending }
        case .recent:
            if x.modifiedDate != y.modifiedDate { return x.modifiedDate > y.modifiedDate }
        }
        return a < b
    }

    private static func songbookKey(_ e: SongIndexEntry) -> String {
        e.songbookName.isEmpty ? "\u{10FFFF}" : e.songbookName
    }

    /// One full ordering.
    ///
    /// Sorted twice. The order that counts is `precedes`, whose locale-aware
    /// comparison costs microseconds a call: sorting 53 714 songs by it from
    /// scratch took about 4 s, for each key, at every launch and after every
    /// import. So the indices are first put in the order of a cheap key — the
    /// folded text compared byte-wise — which agrees with the real order
    /// almost everywhere, and the real sort then runs over an input that is
    /// nearly in place, where it needs few comparisons. `precedes` is a strict
    /// total order, so the result is the one a single sort would have given.
    static func order(for key: SongSortKey, songs: [SongIndexEntry]) -> [Int32] {
        var indices = Array(Int32(0) ..< Int32(songs.count))
        if key == .recent {
            return indices.sorted { precedes($0, $1, in: songs, key: key) }
        }
        let rough: [String] = songs.map { song in
            switch key {
            case .title: sortable(song.foldedTitle)
            case .author: searchFold(song.author)
            case .songbook: song.songbookName.isEmpty ? "\u{10FFFF}" : searchFold(song.songbookName)
            case .language: searchFold(song.language) + "\u{1}" + sortable(song.foldedTitle)
            case .recent: ""
            }
        }
        indices.sort { rough[Int($0)] < rough[Int($1)] }
        indices.sort { precedes($0, $1, in: songs, key: key) }
        return indices
    }

    /// Every ordering, one per core.
    static func allOrders(for songs: [SongIndexEntry]) -> [SongSortKey: [Int32]] {
        let keys = SongSortKey.allCases
        let slots = Mutex<[SongSortKey: [Int32]]>([:])
        DispatchQueue.concurrentPerform(iterations: keys.count) { i in
            let built = order(for: keys[i], songs: songs)
            slots.withLock { $0[keys[i]] = built }
        }
        return slots.withLock { $0 }
    }

    /// `orders` with the entries at `changed` re-placed: each is taken out and
    /// binary-inserted at its new position. `songs` is the array AFTER the
    /// change; indices at or past the old count are appends.
    static func updating(_ orders: [SongSortKey: [Int32]], songs: [SongIndexEntry],
                         changed: [Int32]) -> [SongSortKey: [Int32]] {
        guard !changed.isEmpty else { return orders }
        let changedSet = Set(changed)
        var out: [SongSortKey: [Int32]] = [:]
        for key in SongSortKey.allCases {
            guard let base = orders[key] else {
                out[key] = order(for: key, songs: songs)
                continue
            }
            var order = base.filter { !changedSet.contains($0) }
            for i in changed {
                var lo = 0, hi = order.count
                while lo < hi {
                    let mid = (lo + hi) / 2
                    if precedes(order[mid], i, in: songs, key: key) { lo = mid + 1 } else { hi = mid }
                }
                order.insert(i, at: lo)
            }
            // An ordering that does not cover every entry exactly once would
            // index past the end of `songs` somewhere downstream. Rebuild it
            // rather than publish it.
            out[key] = order.count == songs.count ? order : self.order(for: key, songs: songs)
        }
        return out
    }

    /// `orders` with the entries at `removed` (ascending) dropped and every
    /// later index shifted down to match the compacted array.
    static func removing(_ removed: [Int32], from orders: [SongSortKey: [Int32]]) -> [SongSortKey: [Int32]] {
        guard !removed.isEmpty else { return orders }
        let gone = Set(removed)
        var out: [SongSortKey: [Int32]] = [:]
        for (key, order) in orders {
            out[key] = order.compactMap { i in
                gone.contains(i) ? nil : i - Int32(TokenIndex.countLess(than: i, in: removed))
            }
        }
        return out
    }
}
