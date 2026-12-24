//
//  SongSweep.swift
//  TopPresenter
//
//  The Songs list's filter + rank + group pass, as a pure function of a
//  snapshot — so it runs OFF the main actor.
//
//  It used to run synchronously in the list's `.task(id:)`, on the main actor:
//  a pass over 40 000 entries, a regular expression per entry to find its A-Z
//  heading, and on every keystroke the full ranking. Entering the Songs tab or
//  typing one letter froze the window for the length of it.
//

import Foundation
import Synchronization

nonisolated struct SongSweepInput: Sendable {
    let songs: [SongIndexEntry]
    let tokens: any TokenLookup
    let order: [Int32]
    let presentCounts: [String: Int]
    let priority: SongPriorityRules
    let ranks: [Int32]
    let query: String
    let sortKey: SongSortKey
    let language: String
    let collection: UUID?
    let onlyWithMedia: Bool
    let onlyVerified: Bool
    var trait: SongTrait?
    let pinned: Set<UUID>
    /// Localized on the main actor, where the caller builds the input.
    let noSongbookLabel: String
}

/// One run of the list: an A-Z initial, a book, a language, or the pins.
nonisolated struct SongGroup: Identifiable, Equatable, Sendable {
    let key: String
    let songs: [SongIndexEntry]
    var id: String { key }
}

nonisolated enum SongSweep {
    /// Sentinel group key for the session pins — \u{0} can never collide with
    /// an A-Z initial, book name, or language code.
    static let pinnedGroupKey = "\u{0}pinned"

    struct Result: Sendable {
        let groups: [SongGroup]
        let count: Int
        /// Words were looked for: the best match is first, whatever the order
        /// of the list is.
        var isRanked = false
    }

    /// nil when `isCancelled` turned true part-way.
    static func run(_ input: SongSweepInput, isCancelled: () -> Bool) -> Result? {
        var tokens = searchTokens(input.query)
        // "verificat" / "✓" tokens act as the verified filter.
        var mustBeVerified = input.onlyVerified
        tokens.removeAll { tok in
            if tok == "verificat" || tok == "✓" { mustBeVerified = true; return true }
            return false
        }

        func passes(_ e: SongIndexEntry) -> Bool {
            if let id = input.collection, e.collectionID != id { return false }
            if !input.language.isEmpty, e.language != input.language { return false }
            if input.onlyWithMedia, !e.hasMedia { return false }
            if mustBeVerified, !e.verified { return false }
            if let trait = input.trait, !trait.belongs(to: e) { return false }
            return true
        }

        var entries: [SongIndexEntry] = []
        if !tokens.isEmpty {
            // A QUERY is answered by relevance, with the same ranking as ⌘K.
            entries = PaletteSearch.rankedSongList(tokens, songs: input.songs, tokens: input.tokens,
                                                   presentCounts: input.presentCounts,
                                                   priority: input.priority, ranks: input.ranks)
                .filter(passes)
        } else {
            // No query: a browser, ordered by the chosen sort key.
            entries.reserveCapacity(min(input.order.count, 4096))
            for (n, i) in input.order.enumerated() {
                if n % 4096 == 0, isCancelled() { return nil }
                guard Int(i) < input.songs.count else { continue }
                let e = input.songs[Int(i)]
                if passes(e) { entries.append(e) }
            }
        }
        if isCancelled() { return nil }
        let groups = group(entries, input: input, searching: !tokens.isEmpty)
        return Result(groups: groups, count: entries.count, isRanked: !tokens.isEmpty)
    }

    /// Grouped by the sort key (A-Z initial / book / language / artist
    /// initial). Pinned songs float into one group on top, and appear only
    /// there. While searching, one flat section keeps the ranking visible.
    static func group(_ entries: [SongIndexEntry], input: SongSweepInput,
                      searching: Bool) -> [SongGroup] {
        var pinned: [SongIndexEntry] = []
        var rest: [SongIndexEntry] = []
        if input.pinned.isEmpty {
            rest = entries
        } else {
            for e in entries {
                if input.pinned.contains(e.id) { pinned.append(e) } else { rest.append(e) }
            }
        }
        var groups: [SongGroup] = []
        if !pinned.isEmpty { groups.append(SongGroup(key: pinnedGroupKey, songs: pinned)) }
        if input.sortKey == .recent || searching {
            groups.append(SongGroup(key: "", songs: rest))
            return groups
        }
        func keyFor(_ e: SongIndexEntry) -> String {
            switch input.sortKey {
            case .title: return initialLetter(e.title)
            case .author: return e.author.isEmpty ? "—" : initialLetter(e.author)
            case .songbook: return e.songbookName.isEmpty ? input.noSongbookLabel : e.songbookName
            case .language: return e.language.isEmpty ? "—" : e.language.uppercased()
            case .recent: return ""
            }
        }
        var order: [String] = []
        var map: [String: [SongIndexEntry]] = [:]
        for e in rest {
            let k = keyFor(e)
            if map[k] == nil { order.append(k); map[k] = [] }
            map[k]?.append(e)
        }
        return groups + order.map { SongGroup(key: $0, songs: map[$0] ?? []) }
    }

    /// First letter (diacritic-folded) for an A-Z heading; "#" for anything
    /// else. Same answer as the regular expression it replaces, which was
    /// compiled once per song per sweep.
    static func initialLetter(_ s: String) -> String {
        guard let c = SongOrdering.sortable(s).first(where: { !$0.isWhitespace }) else { return "#" }
        let u = String(c).folding(options: .diacriticInsensitive, locale: nil).uppercased()
        return u.unicodeScalars.contains { (65...90).contains($0.value) } ? u : "#"
    }
}

/// A flag a detached task can poll, set from the cancellation handler of the
/// task that awaits it — cancellation does not reach a detached task by itself.
nonisolated final class SweepCancellation: Sendable {
    private let flag = Mutex(false)
    var isCancelled: Bool { flag.withLock { $0 } }
    func cancel() { flag.withLock { $0 = true } }
}
