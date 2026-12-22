//
//  SongIndexState.swift
//  TopPresenter
//
//  The whole song side of the search index — entries, token index, every
//  browse ordering and the small derived tables — built together and
//  PUBLISHED together.
//
//  It used to be published in pieces: `songs` was assigned, then the rebuild
//  awaited the media/session pass, and only after that were the sort caches
//  cleared and the generation bumped. A view that rendered in that window
//  combined the NEW `songs` with the OLD orderings — positions into an array
//  that no longer matched them, which is an out-of-range crash as soon as a
//  delete makes the library shorter.
//

import Foundation

nonisolated struct SongIndexState: Sendable {
    var entries: [SongIndexEntry]
    var tokens: any TokenLookup
    var orders: [SongSortKey: [Int32]]
    var languages: [String]
    /// Collection id → number of songs in it. Read by the collection menu,
    /// which used to fault `collection.songs` — every song of every
    /// collection — on each render just to decide whether a menu item was
    /// enabled.
    var collectionCounts: [UUID: Int]

    static let empty = SongIndexState(entries: [], tokens: TokenIndex.empty, orders: [:],
                                      languages: [], collectionCounts: [:])

    /// A full build: tokens, every ordering, the derived tables.
    static func build(entries: [SongIndexEntry]) -> SongIndexState {
        SongIndexState(entries: entries,
                       tokens: TokenIndex.build(blobs: entries.map(\.blob)),
                       orders: SongOrdering.allOrders(for: entries),
                       languages: languages(in: entries),
                       collectionCounts: collectionCounts(in: entries))
    }

    /// This state with one change folded in.
    ///
    /// `requested` names every song the change touched; `fresh` holds the new
    /// projection of each one that still exists. An id that was requested and
    /// has no fresh projection was deleted, and is removed — positions after
    /// it shift down in the entries, the postings and every ordering alike.
    /// Deletes used to force a full rebuild of the library for that reason.
    func applying(fresh: [UUID: SongIndexEntry], requested: Set<UUID>) -> SongIndexState {
        var entries = self.entries
        // Only an index in memory is changed this way; the one on disk is
        // brought up to date by `SongCatalog.sync`.
        var tokens = self.tokens as? TokenIndex ?? .build(blobs: entries.map(\.blob))
        var position: [UUID: Int] = [:]
        position.reserveCapacity(entries.count)
        for (i, e) in entries.enumerated() { position[e.id] = i }

        var placed: [Int32] = []
        var removed: [Int32] = []
        // Sorted so a batch is applied in the same order every time.
        for id in requested.sorted(by: { $0.uuidString < $1.uuidString }) {
            if let entry = fresh[id] {
                if let i = position[id] {
                    tokens = tokens.replacing(entry: Int32(i), oldBlob: entries[i].blob, newBlob: entry.blob)
                    entries[i] = entry
                    placed.append(Int32(i))
                } else {
                    let i = entries.count
                    tokens = tokens.replacing(entry: Int32(i), oldBlob: "", newBlob: entry.blob)
                    entries.append(entry)
                    position[id] = i
                    placed.append(Int32(i))
                }
            } else if let i = position[id] {
                removed.append(Int32(i))
            }
        }

        var orders = SongOrdering.updating(self.orders, songs: entries, changed: placed)
        if !removed.isEmpty {
            removed.sort()
            tokens = tokens.removing(entries: removed, blobs: removed.map { entries[Int($0)].blob })
            orders = SongOrdering.removing(removed, from: orders)
            let gone = Set(removed)
            var kept: [SongIndexEntry] = []
            kept.reserveCapacity(entries.count - removed.count)
            for (i, e) in entries.enumerated() where !gone.contains(Int32(i)) { kept.append(e) }
            entries = kept
        }
        return SongIndexState(entries: entries, tokens: tokens, orders: orders,
                              languages: Self.languages(in: entries),
                              collectionCounts: Self.collectionCounts(in: entries))
    }

    static func languages(in entries: [SongIndexEntry]) -> [String] {
        var set = Set<String>()
        for e in entries where !e.language.isEmpty { set.insert(e.language) }
        return set.sorted()
    }

    static func collectionCounts(in entries: [SongIndexEntry]) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for e in entries { if let c = e.collectionID { counts[c, default: 0] += 1 } }
        return counts
    }
}

/// What has changed since the index last caught up.
///
/// Folding a change in can only WIDEN the pending work. The old pair of
/// optionals used `nil` both for "everything changed" and for "nothing is
/// pending", so an un-annotated change followed by a song edit inside one
/// debounce window narrowed a full rebuild down to that one song.
nonisolated struct PendingIndexChanges: Equatable, Sendable {
    private(set) var everything = false
    private(set) var kinds: Set<String> = []
    /// Songs named by every song change so far; nil once any song change
    /// arrived without names (an import, a bulk delete) — then the songs
    /// need a full rebuild.
    private(set) var songIDs: Set<UUID>? = []

    var isEmpty: Bool { !everything && kinds.isEmpty }

    mutating func record(kinds changed: Set<String>?, songIDs ids: Set<UUID>?) {
        guard let changed else {
            everything = true
            songIDs = nil
            return
        }
        kinds.formUnion(changed)
        if changed.contains(ImportKind.song.rawValue) {
            if let ids, !ids.isEmpty, songIDs != nil {
                songIDs!.formUnion(ids)
            } else {
                songIDs = nil
            }
        }
    }

    var touchesSongs: Bool { everything || kinds.contains(ImportKind.song.rawValue) }
    var touchesMedia: Bool { everything || kinds.contains(ImportKind.media.rawValue) }
    var touchesSessions: Bool { everything || kinds.contains(ImportKind.session.rawValue) }
    var touchesBibles: Bool { everything || kinds.contains(ImportKind.bible.rawValue) }
}
