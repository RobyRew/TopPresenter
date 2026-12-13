//
//  SearchIndexService.swift
//  TopPresenter
//
//  THE search/browse backbone for large libraries (30–60k songs, whole Bibles).
//  Native only: a plain-actor builder walks SwiftData OFF the main actor and
//  produces immutable, Sendable PROJECTIONS + a token inverted index; the
//  MainActor `SearchIndex` publishes snapshots that the library browser and the
//  ⌘K palette render from — zero SwiftData faulting per keystroke/cell, no
//  fetch-alls on the main thread. Rebuilds are debounced and incremental-ish
//  (full background rebuild ~O(n) once, then only on library changes).
//

import Foundation
import SwiftData
import CoreData
import Observation
import Synchronization

// MARK: - Projections (Sendable value rows — what lists render)

nonisolated struct SongIndexEntry: Sendable, Identifiable, Equatable {
    let id: UUID                 // Song.id
    let title: String
    let author: String
    let language: String
    let songNumber: String
    let songbookName: String
    let collectionID: UUID?
    let collectionName: String
    let versionCount: Int
    let hasMedia: Bool
    let verified: Bool
    let modifiedDate: Date
    /// First lyric line — grid card preview without faulting the model graph.
    let firstLine: String
    /// Folded (lowercased, diacritic-insensitive) searchable text.
    let blob: String
    /// Stable history key (HistoryStore.songKey) — palette popularity ranking.
    let songKey: String
    /// The collection's `sourceFormat` — how this song got here ("manual" for
    /// one written in the app, an importer's name otherwise). Carried on the
    /// projection so ranking never has to fault the collection per row.
    let sourceFormat: String
    /// Host of the page this song was scraped from, "" when it has none.
    /// Distinguishes "from a website" from "typed in here" for ranking.
    let webHost: String
    /// `searchFold(title)`, computed once here rather than per hit per
    /// keystroke in the ranker.
    let foldedTitle: String
}

nonisolated struct MediaIndexEntry: Sendable, Identifiable {
    let id: UUID
    let name: String
    let mediaType: String
    let folded: String
}

nonisolated struct SessionIndexEntry: Sendable, Identifiable {
    let id: UUID
    let name: String
    let date: Date
    let folded: String
}

nonisolated struct BookIndexEntry: Sendable, Codable {
    let moduleID: UUID
    let bookNumber: Int
    let name: String
    let folded: String
    let abbreviationFolded: String
    let chapterCount: Int
    /// chapterNumber → highest verse number — lets the reference parser reject
    /// or clamp impossible verses ("Apocalipsa 22:420").
    var verseCounts: [Int: Int] = [:]
}

nonisolated struct VerseIndexEntry: Sendable, Codable {
    let moduleID: UUID
    let bookNumber: Int
    let bookName: String
    let chapter: Int
    let verse: Int
    let text: String
    let folded: String
}

// MARK: - Token inverted index (prefix search over 60k songs in <1ms)

/// Sorted unique tokens + postings lists (indices into the entries array).
/// Query tokens match by PREFIX (binary search over the sorted token table),
/// posting lists are unioned per query token and intersected across tokens.
nonisolated struct TokenIndex: Sendable, Codable {
    let tokens: [String]
    let postings: [[Int32]]

    static let empty = TokenIndex(tokens: [], postings: [])

    static func build(blobs: [String]) -> TokenIndex {
        // Chunked across cores. The work is a pure function of each blob, so
        // each chunk builds its own token → postings map; chunks are contiguous
        // ranges in order, so concatenating a token's postings chunk by chunk
        // keeps them ascending, which `match` relies on. Single-threaded this
        // measured 8.3 s for 40k songs (27 MB of lyrics) after the tokeniser
        // fix, 13.4 s before it.
        let cores = max(1, min(8, ProcessInfo.processInfo.activeProcessorCount))
        let chunkCount = blobs.count < 2_000 ? 1 : cores
        let chunkSize = (blobs.count + chunkCount - 1) / max(chunkCount, 1)
        let slots = Mutex<[[String: [Int32]]]>(Array(repeating: [:], count: chunkCount))
        DispatchQueue.concurrentPerform(iterations: chunkCount) { c in
            let start = c * chunkSize
            let end = min(start + chunkSize, blobs.count)
            guard start < end else { return }
            var map: [String: [Int32]] = [:]
            map.reserveCapacity((end - start) * 8)
            for i in start..<end {
                for tok in tokens(in: blobs[i]) { map[tok, default: []].append(Int32(i)) }
            }
            slots.withLock { $0[c] = map }
        }
        let partials = slots.withLock { $0 }
        var merged = partials[0]
        for c in 1..<partials.count {
            for (tok, ids) in partials[c] { merged[tok, default: []].append(contentsOf: ids) }
        }
        let sorted = merged.keys.sorted()
        return TokenIndex(tokens: sorted, postings: sorted.map { merged[$0]! })
    }

    /// The tokens one blob contributes — the ONE tokeniser, used by `build`,
    /// by the incremental swap and by `searchTokens`, so an edit and a
    /// rebuild cannot disagree about what a word is.
    ///
    /// Walks UNICODE SCALARS, not `Character`s. Blobs are already folded
    /// (lowercased, diacritics stripped), so grapheme clusters are single
    /// scalars and the `Character` walk bought nothing — but it cost grapheme
    /// segmentation and a Unicode property lookup per glyph. Building the index
    /// over 27 MB of lyrics measured 13.4 s that way.
    ///
    /// Single letters are noise, but single DIGITS are real content (songbook
    /// numbers, "Cântarea 5") — those are kept.
    static func tokens(in blob: String) -> Set<String> {
        var out = Set<String>()
        var current: [UInt8] = []
        current.reserveCapacity(24)
        @inline(__always) func flush() {
            defer { current.removeAll(keepingCapacity: true) }
            guard !current.isEmpty else { return }
            if current.count == 1, !(current[0] >= 48 && current[0] <= 57) { return }
            out.insert(String(decoding: current, as: UTF8.self))
        }
        for scalar in blob.unicodeScalars {
            let v = scalar.value
            // ASCII fast path covers folded text almost entirely.
            let isWord: Bool
            if v < 128 {
                isWord = (v >= 48 && v <= 57) || (v >= 97 && v <= 122) || (v >= 65 && v <= 90)
            } else {
                isWord = scalar.properties.isAlphabetic || scalar.properties.numericType != nil
            }
            if isWord {
                current.append(contentsOf: scalar.utf8)
            } else {
                flush()
            }
        }
        flush()
        return out
    }

    /// Entry indices whose blob contains a token starting with `prefix`.
    func candidates(prefix: String) -> Set<Int32> {
        guard !tokens.isEmpty, !prefix.isEmpty else { return [] }
        // Binary search for the first token >= prefix.
        var lo = 0, hi = tokens.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if tokens[mid] < prefix { lo = mid + 1 } else { hi = mid }
        }
        var out = Set<Int32>()
        var i = lo
        while i < tokens.count, tokens[i].hasPrefix(prefix) {
            out.formUnion(postings[i])
            i += 1
        }
        return out
    }

    /// Entry indices whose blob contains EXACTLY `token`.
    func candidates(exact token: String) -> Set<Int32> {
        guard !tokens.isEmpty, !token.isEmpty else { return [] }
        var lo = 0, hi = tokens.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if tokens[mid] < token { lo = mid + 1 } else { hi = mid }
        }
        guard lo < tokens.count, tokens[lo] == token else { return [] }
        return Set(postings[lo])
    }

    /// This index with ONE entry's tokens swapped: whatever `oldBlob` put in
    /// the postings for `entry` comes out, whatever `newBlob` produces goes in.
    ///
    /// Editing a song used to rebuild the whole index — every song row, every
    /// version, every first verse, and a full `build` over the entire library —
    /// measured at 11.7 s for 6 000 songs, and it contended the store with
    /// whatever the operator did next. Swapping one entry touches only the
    /// tokens that actually changed; the rest of the table is shared
    /// copy-on-write.
    ///
    /// Postings stay sorted ascending, as `build` leaves them. An `entry` equal
    /// to `postings`' entry count is an APPEND (a new song); `oldBlob` is then
    /// "". Deleting is `removing(entries:blobs:)`: indices are positional, so
    /// a removal also shifts every posting after it.
    func replacing(entry: Int32, oldBlob: String, newBlob: String) -> TokenIndex {
        let before = Self.tokens(in: oldBlob)
        let after = Self.tokens(in: newBlob)
        guard before != after else { return self }
        var tokens = self.tokens
        var postings = self.postings

        for tok in before.subtracting(after) {
            // Always the LOCAL table: each removal shifts what follows it.
            guard let j = Self.find(tok, in: tokens) else { continue }
            postings[j].removeAll { $0 == entry }
            if postings[j].isEmpty {
                tokens.remove(at: j)
                postings.remove(at: j)
            }
        }
        for tok in after.subtracting(before) {
            if let j = Self.find(tok, in: tokens) {
                let at = postings[j].firstIndex { $0 >= entry } ?? postings[j].count
                if at < postings[j].count, postings[j][at] == entry { continue }
                postings[j].insert(entry, at: at)
            } else {
                var lo = 0, hi = tokens.count
                while lo < hi {
                    let mid = (lo + hi) / 2
                    if tokens[mid] < tok { lo = mid + 1 } else { hi = mid }
                }
                tokens.insert(tok, at: lo)
                postings.insert([entry], at: lo)
            }
        }
        return TokenIndex(tokens: tokens, postings: postings)
    }

    /// This index with the entries at `removed` (ascending) taken out, and every
    /// posting after them shifted down to match the compacted entries array.
    /// `blobs[i]` is the blob `removed[i]` was indexed with.
    ///
    /// The shift touches every posting list once — tens of milliseconds at 40k
    /// songs, run off the main actor — which is what makes a delete an
    /// incremental update instead of a rebuild of the whole library.
    func removing(entries removed: [Int32], blobs: [String]) -> TokenIndex {
        guard !removed.isEmpty else { return self }
        var tokens = self.tokens
        var postings = self.postings
        for (entry, blob) in zip(removed, blobs) {
            for tok in Self.tokens(in: blob) {
                guard let j = Self.find(tok, in: tokens) else { continue }
                postings[j].removeAll { $0 == entry }
                if postings[j].isEmpty {
                    tokens.remove(at: j)
                    postings.remove(at: j)
                }
            }
        }
        // Filtering as well as shifting: a removed entry that is still listed
        // anywhere would otherwise come out of the shift as its neighbour.
        let gone = Set(removed)
        let first = removed[0]
        var keptTokens: [String] = []
        var keptPostings: [[Int32]] = []
        keptTokens.reserveCapacity(tokens.count)
        keptPostings.reserveCapacity(postings.count)
        for (j, list) in postings.enumerated() {
            let shifted: [Int32]
            if let last = list.last, last >= first {
                shifted = list.compactMap { p in
                    gone.contains(p) ? nil : p - Int32(Self.countLess(than: p, in: removed))
                }
            } else {
                shifted = list
            }
            guard !shifted.isEmpty else { continue }
            keptTokens.append(tokens[j])
            keptPostings.append(shifted)
        }
        return TokenIndex(tokens: keptTokens, postings: keptPostings)
    }

    /// How many values in `sorted` (ascending) are below `value`.
    static func countLess(than value: Int32, in sorted: [Int32]) -> Int {
        var lo = 0, hi = sorted.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if sorted[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    private static func find(_ tok: String, in table: [String]) -> Int? {
        var lo = 0, hi = table.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if table[mid] < tok { lo = mid + 1 } else { hi = mid }
        }
        return lo < table.count && table[lo] == tok ? lo : nil
    }

    /// Query semantics per token: NUMBERS match exactly ("matei 1 2" must not
    /// pull every song quoting "Matei 28:19" because 1⊂19, 2⊂28), words match
    /// by prefix.
    func candidates(for token: String) -> Set<Int32> {
        token.allSatisfy(\.isNumber) ? candidates(exact: token) : candidates(prefix: token)
    }

    /// AND across query tokens. Empty query → nil (no filter).
    func match(queryTokens: [String]) -> Set<Int32>? {
        guard !queryTokens.isEmpty else { return nil }
        var result: Set<Int32>? = nil
        for tok in queryTokens {
            let c = candidates(for: tok)
            result = result.map { $0.intersection(c) } ?? c
            if result?.isEmpty == true { return result }
        }
        return result
    }

    /// Typo tolerance: entry indices with a token whose PREFIX is within
    /// `maxDistance` edits of `token` ("amaizng" → "amazing", "grce" → "grace").
    /// Linear vocabulary scan with a banded early-exit DP — run OFF-main only.
    func fuzzyCandidates(token: String, maxDistance: Int) -> Set<Int32> {
        guard maxDistance > 0, !tokens.isEmpty else { return [] }
        let q = token.unicodeScalars.map(\.value)
        guard q.count > maxDistance else { return [] }
        var out = Set<Int32>()
        for (ti, t) in tokens.enumerated() {
            // Prefix semantics: only the first count+maxDistance scalars matter.
            guard t.count >= q.count - maxDistance else { continue }
            let tScalars = t.unicodeScalars.prefix(q.count + maxDistance).map(\.value)
            if Self.prefixDistanceWithin(q, tScalars, maxDistance) {
                out.formUnion(postings[ti])
            }
        }
        return out
    }

    /// True when SOME prefix of `t` is within `d` edits of `q` (Levenshtein DP
    /// over dp[q-consumed][t-consumed]; answer = min of the last row).
    static func prefixDistanceWithin(_ q: [UInt32], _ t: [UInt32], _ d: Int) -> Bool {
        let m = q.count, n = t.count
        guard n > 0 else { return m <= d }
        var prev = Array(0...n)
        var cur = [Int](repeating: 0, count: n + 1)
        for i in 1...m {
            cur[0] = i
            var rowMin = i
            for j in 1...n {
                let cost = q[i - 1] == t[j - 1] ? 0 : 1
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
                rowMin = min(rowMin, cur[j])
            }
            if rowMin > d { return false }
            swap(&prev, &cur)
        }
        return prev.min().map { $0 <= d } ?? false
    }

    /// Allowed edit distance per query-token length (short tokens never fuzz).
    static func fuzzyDistance(for token: String) -> Int {
        switch token.count {
        case ..<4: return 0
        case 4...6: return 1
        default: return 2
        }
    }
}

// MARK: - Folding

nonisolated func searchFold(_ s: String) -> String {
    // `folding(options:)` is Foundation: the String it returns is backed by an
    // NSString, and every later comparison, prefix test or `contains` on it
    // crosses the bridge. Folded titles and blobs are compared hundreds of
    // thousands of times per keystroke, so they are made native here, once.
    var out = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
    out.makeContiguousUTF8()
    return out
}

/// Query tokens, in the order typed. Same word rule as the index (letters and
/// digits, on unicode scalars) — a query must split exactly the way the blobs
/// it is matched against did, or a hyphenated title becomes unfindable.
///
/// Unlike the index, single letters are KEPT: the palette treats a typed "a"
/// as a prefix, and `TokenIndex.candidates(prefix:)` handles it.
nonisolated func searchTokens(_ query: String) -> [String] {
    var out: [String] = []
    var current: [UInt8] = []
    func flush() {
        if !current.isEmpty { out.append(String(decoding: current, as: UTF8.self)) }
        current.removeAll(keepingCapacity: true)
    }
    for scalar in searchFold(query).unicodeScalars {
        let v = scalar.value
        let isWord = v < 128
            ? (v >= 48 && v <= 57) || (v >= 97 && v <= 122) || (v >= 65 && v <= 90)
            : (scalar.properties.isAlphabetic || scalar.properties.numericType != nil)
        if isWord { current.append(contentsOf: scalar.utf8) } else { flush() }
    }
    flush()
    return out
}

// MARK: - Palette search (pure + Sendable — runs in a detached task)

/// Immutable capture of everything the ⌘K palette searches. Arrays are CoW —
/// taking a snapshot is O(1); the detached query never touches the MainActor.
nonisolated struct PaletteSnapshot: Sendable {
    let songs: [SongIndexEntry]
    let songTokens: TokenIndex
    let verses: [VerseIndexEntry]
    let verseTokens: TokenIndex
    let media: [MediaIndexEntry]
    let sessions: [SessionIndexEntry]
    let books: [BookIndexEntry]
    /// songKey → distinct presentation sessions (HistoryStore) — church
    /// staples rank above never-presented songs at equal match quality.
    let presentCounts: [String: Int]
    /// The operator's band order (Settings ▸ Cântece ▸ Prioritate).
    let priority: SongPriorityRules
    /// `priority.rank` for every song, packed (`band << 16 | position`),
    /// parallel to `songs`. Computed once per index generation — see
    /// `SearchIndex.rankTable`.
    let ranks: [Int32]
}

/// One query's results, pre-ranked and capped — the palette renders this state
/// verbatim (no recomputation in `body`). Display priority: reference →
/// song TITLE matches → verse full-text → songs matched only in lyrics/author
/// → media → sessions.
nonisolated struct PaletteHits: Sendable {
    let query: String
    /// Folded query tokens — used for match highlighting in rows.
    let tokens: [String]
    let reference: BibleReferenceMatch?
    /// Songs whose TITLE matches the query (prefix hits first).
    let songsByTitle: [SongIndexEntry]
    let songsByTitleTotal: Int
    /// Songs matched only in lyrics/author — ranked BELOW verses.
    let songsByContent: [SongIndexEntry]
    let songsByContentTotal: Int
    let verses: [VerseIndexEntry]
    let versesTotal: Int
    let media: [MediaIndexEntry]
    let mediaTotal: Int
    let sessions: [SessionIndexEntry]
    let sessionsTotal: Int

    static let none = PaletteHits(query: "", tokens: [], reference: nil,
                                  songsByTitle: [], songsByTitleTotal: 0,
                                  songsByContent: [], songsByContentTotal: 0,
                                  verses: [], versesTotal: 0,
                                  media: [], mediaTotal: 0,
                                  sessions: [], sessionsTotal: 0)
    var isEmpty: Bool {
        reference == nil && songsByTitle.isEmpty && songsByContent.isEmpty
            && verses.isEmpty && media.isEmpty && sessions.isEmpty
    }
}

/// Display order of the ⌘K sections for the module the palette was opened
/// from (AppState.SidebarItem rawValue; AppState is per-window ⇒ per-tab
/// behavior for free). In the Bible module verses outrank songs; Media and
/// Schedule float their own kind. The reference row stays pinned FIRST
/// everywhere — it only exists when the query parses as a reference, and then
/// it's always the best answer. DISPLAY order only; ranking inside each
/// section is untouched.
nonisolated func paletteSectionOrder(context: String) -> [String] {
    switch context {
    case "Bible":    return ["ref", "verses", "songs", "songContent", "media", "sessions"]
    case "Media":    return ["ref", "media", "songs", "verses", "songContent", "sessions"]
    case "Schedule": return ["ref", "sessions", "songs", "verses", "songContent", "media"]
    default:         return ["ref", "songs", "verses", "songContent", "media", "sessions"]
    }
}

nonisolated enum PaletteSearch {
    /// Full palette query: reference parse + ranked songs (typo-tolerant,
    /// popularity-boosted) + verse full-text (book-aware, typo-tolerant) +
    /// media + sessions. `carry` results per category travel to the UI (the
    /// palette shows a collapsed slice + „Arată mai multe"); each category
    /// also reports its TOTAL match count.
    static func run(_ rawQuery: String, in s: PaletteSnapshot, carry: Int = 50) -> PaletteHits {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .none }
        let toks = searchTokens(trimmed)
        let folded = searchFold(trimmed)
        let songs = rankedSongs(toks, in: s, carry: carry)
        let verses = verseHits(folded, tokens: toks, in: s, carry: carry)
        let mediaAll = s.media.filter { $0.folded.contains(folded) }
        let sessionsAll = s.sessions.filter { $0.folded.contains(folded) }
        return PaletteHits(
            query: trimmed,
            tokens: toks,
            reference: BibleReferenceParser.parse(trimmed, books: s.books),
            songsByTitle: songs.title, songsByTitleTotal: songs.titleTotal,
            songsByContent: songs.content, songsByContentTotal: songs.contentTotal,
            verses: verses.picked, versesTotal: verses.total,
            media: Array(mediaAll.prefix(carry)), mediaTotal: mediaAll.count,
            sessions: Array(sessionsAll.prefix(carry)), sessionsTotal: sessionsAll.count
        )
    }

    /// AND across query tokens; a WORD token with zero exact-prefix hits falls
    /// back to its fuzzy candidates so one typo doesn't blank the whole search.
    /// Numeric tokens never fuzz — "12" must not drift to "13".
    static func matchTokens(_ toks: [String], index: TokenIndex) -> Set<Int32>? {
        guard !toks.isEmpty else { return nil }
        var result: Set<Int32>? = nil
        for tok in toks {
            var c = index.candidates(for: tok)
            if c.isEmpty, !tok.allSatisfy(\.isNumber) {
                c = index.fuzzyCandidates(token: tok, maxDistance: TokenIndex.fuzzyDistance(for: tok))
            }
            result = result.map { $0.intersection(c) } ?? c
            if result?.isEmpty == true { return result }
        }
        return result
    }

    /// Song hits in three relevance buckets: title-PREFIX, title-contains, and
    /// matched only in lyrics/author. Inside each bucket: most-often presented
    /// first (HistoryStore counts), then alphabetical.
    ///
    /// Shared with the Songs library browser, whose own search used to be a bare
    /// AND-match rendered in alphabetical order — no typo tolerance, no
    /// relevance, no popularity — so the same query ranked differently depending
    /// on which search box it was typed into.
    static func songBuckets(
        _ toks: [String], songs: [SongIndexEntry], tokens: TokenIndex,
        presentCounts: [String: Int], priority: SongPriorityRules = SongPriorityRules(isEnabled: false),
        ranks: [Int32]? = nil
    ) -> (prefix: [SongIndexEntry], titleHit: [SongIndexEntry], rest: [SongIndexEntry]) {
        guard !toks.isEmpty, let hits = matchTokens(toks, index: tokens) else { return ([], [], []) }
        let folded = toks.joined(separator: " ")

        // Everything the sort compares on is computed ONCE per hit, up front,
        // and the rank not even then: it is a function of the entry and the
        // rules, not of the query, so `ranks` carries it precomputed per index
        // generation. The first version called `priority.rank` inside the
        // comparator (≈140 000 folds per keystroke at 6k songs); the second
        // called it once per hit, which still folded twice per hit for every
        // song outside a songbook — 700 ms for a 22 000-hit query at 40k.
        // What gets SORTED is deliberately small: an index, two integers and
        // the one string the tie-break needs. Sorting the entries themselves —
        // seventeen fields, ten of them refcounted — meant every swap in a
        // 22 000-element sort retained and released ten Strings, which was
        // most of the 600 ms a common query cost at 40k songs. The entries
        // are looked up once, at the end, in final order.
        struct Keyed {
            let index: Int32
            let rank: Int32
            let popularity: Int32
            let foldedTitle: String
        }
        let table = ranks?.count == songs.count ? ranks : nil
        var prefix: [Keyed] = [], titleHit: [Keyed] = [], rest: [Keyed] = []
        for i in hits {
            let e = songs[Int(i)]
            let rank = table?[Int(i)] ?? SongPriorityRules.pack(priority.rank(e))
            let t = e.foldedTitle
            let k = Keyed(index: i, rank: rank,
                          popularity: Int32(clamping: presentCounts[e.songKey] ?? 0),
                          foldedTitle: t)
            if t.hasPrefix(folded) { prefix.append(k) }
            else if toks.allSatisfy({ t.contains($0) }) { titleHit.append(k) }
            else { rest.append(k) }
        }
        // Inside a relevance bucket: the operator's explicit band order first,
        // then how often the church has actually presented it, then the title.
        // Priority outranks popularity because one is configured and the other
        // is inferred — an operator who says "hymnal songs first" means it.
        // The final tie-break compares the FOLDED title: already lowercased and
        // stripped to (mostly) ASCII, so the comparison takes String's fast
        // path instead of Unicode collation. With no presentation history and
        // most hits in one band, nearly every comparison reaches this line —
        // ~330 000 of them for a 22 000-hit query.
        let order: (Keyed, Keyed) -> Bool = { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.popularity != b.popularity { return a.popularity > b.popularity }
            return a.foldedTitle < b.foldedTitle
        }
        prefix.sort(by: order)
        titleHit.sort(by: order)
        rest.sort(by: order)
        return (prefix.map { songs[Int($0.index)] },
                titleHit.map { songs[Int($0.index)] },
                rest.map { songs[Int($0.index)] })
    }

    /// The same ranking as one ordered list — what a single-kind result list
    /// (the Songs tab) renders.
    static func rankedSongList(_ toks: [String], songs: [SongIndexEntry], tokens: TokenIndex,
                               presentCounts: [String: Int],
                               priority: SongPriorityRules = SongPriorityRules(isEnabled: false),
                               ranks: [Int32]? = nil
    ) -> [SongIndexEntry] {
        let b = songBuckets(toks, songs: songs, tokens: tokens,
                            presentCounts: presentCounts, priority: priority, ranks: ranks)
        return b.prefix + b.titleHit + b.rest
    }

    /// Splits song hits by WHERE they matched: title (prefix hits first, then
    /// title-contains) vs. lyrics/author only.
    private static func rankedSongs(
        _ toks: [String], in s: PaletteSnapshot, carry: Int
    ) -> (title: [SongIndexEntry], titleTotal: Int, content: [SongIndexEntry], contentTotal: Int) {
        let b = songBuckets(toks, songs: s.songs, tokens: s.songTokens,
                            presentCounts: s.presentCounts, priority: s.priority, ranks: s.ranks)
        let title = b.prefix + b.titleHit
        return (Array(title.prefix(carry)), title.count,
                Array(b.rest.prefix(carry)), b.rest.count)
    }

    /// A query token naming a Bible book → scope hint ("isus fapte" = Isus in
    /// Faptele Apostolilor), ANY token position. STRICT matching only (exact
    /// name/abbrev → name/abbrev prefix, shortest name wins) — never the
    /// reference parser's fuzzy fallback ("isus cant" must not hint Cântarea).
    /// All-numeric remainders are references — the parser owns those.
    static func bookHint(tokens: [String], books: [BookIndexEntry])
        -> (book: BookIndexEntry, remaining: [String])? {
        guard tokens.count >= 2, !books.isEmpty else { return nil }
        for (idx, tok) in tokens.enumerated() where !tok.allSatisfy(\.isNumber) {
            var matches = books.filter { $0.folded == tok || (!$0.abbreviationFolded.isEmpty && $0.abbreviationFolded == tok) }
            if matches.isEmpty, tok.count >= 3 {
                matches = books.filter { $0.folded.hasPrefix(tok) || $0.abbreviationFolded.hasPrefix(tok) }
            }
            guard let book = matches.min(by: { $0.folded.count < $1.folded.count }) else { continue }
            var remaining = tokens
            remaining.remove(at: idx)
            guard !remaining.isEmpty, !remaining.allSatisfy({ $0.allSatisfy(\.isNumber) }) else { return nil }
            return (book, remaining)
        }
        return nil
    }

    /// Verse full-text via the token index — two passes:
    ///  1. BOOK-SCOPED: a token naming a book scopes the remaining tokens to
    ///     that book; those verses rank FIRST.
    ///  2. GLOBAL: all tokens as text, phrase hits first, canonical order,
    ///     capped at 2 per book while filling (spread across books), then
    ///     relaxed so „Arată mai multe" still reaches everything carried.
    private static func verseHits(_ folded: String, tokens: [String],
                                  in s: PaletteSnapshot, carry: Int)
        -> (picked: [VerseIndexEntry], total: Int) {
        guard folded.count >= 3 else { return ([], 0) }

        var picked: [Int32] = []
        var pickedSet = Set<Int32>()
        var matchedUnion = Set<Int32>()

        func fill(_ ordered: [Int32], perBookCap: Int?) {
            var perBook: [Int: Int] = [:]
            for i in ordered {
                guard picked.count < carry else { return }
                guard !pickedSet.contains(i) else { continue }
                if let cap = perBookCap {
                    let book = s.verses[Int(i)].bookNumber
                    if perBook[book, default: 0] >= cap { continue }
                    perBook[book, default: 0] += 1
                }
                pickedSet.insert(i)
                picked.append(i)
            }
        }

        /// Phrase-containing hits first, then the rest — both in index
        /// (= canonical Bible) order.
        func phraseRanked(_ hits: Set<Int32>, phrase: String) -> [Int32] {
            var withPhrase: [Int32] = [], rest: [Int32] = []
            for i in hits.sorted() {
                if s.verses[Int(i)].folded.contains(phrase) { withPhrase.append(i) }
                else { rest.append(i) }
            }
            return withPhrase + rest
        }

        // Pass 1 — book-scoped.
        if let (book, remaining) = bookHint(tokens: tokens, books: s.books),
           let scoped = matchTokens(remaining, index: s.verseTokens) {
            let inBook = Set(scoped.filter { s.verses[Int($0)].bookNumber == book.bookNumber })
            matchedUnion.formUnion(inBook)
            fill(phraseRanked(inBook, phrase: remaining.joined(separator: " ")), perBookCap: nil)
        }

        // Pass 2 — global full-text.
        if let hits = matchTokens(tokens, index: s.verseTokens), !hits.isEmpty {
            matchedUnion.formUnion(hits)
            let ordered = phraseRanked(hits, phrase: folded)
            fill(ordered, perBookCap: 2)
            fill(ordered, perBookCap: nil)
        }

        return (picked.map { s.verses[Int($0)] }, matchedUnion.count)
    }
}

// MARK: - Off-main builder

/// A PLAIN actor, deliberately not `@ModelActor`.
///
/// A `@ModelActor` runs its jobs on the MAIN thread on this OS, wherever it is
/// created — measured: 1.5 s of work inside one let the main actor tick once.
/// So the "off-main" song index build (8 s at 40 000 songs) froze the window
/// after every launch, import and delete. A plain actor runs on the
/// cooperative pool, and each job opens its own `ModelContext` there.
actor SearchIndexBuilder {
    let modelContainer: ModelContainer

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// For the test that keeps this off the main thread (`LibraryActorThreadTests`).
    func executesOnMainThread() -> Bool { pthread_main_np() != 0 }

    /// A context for ONE job, created on this actor's executor. Never stored:
    /// a long-lived context keeps every object it ever fetched.
    private func makeContext() -> ModelContext {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        return context
    }

    struct SongsPayload: Sendable {
        let entries: [SongIndexEntry]
        let tokens: TokenIndex
        let languages: [String]
    }

    /// Builds the whole song projection.
    ///
    /// Two paths. The Core Data one is what runs against a real library: it
    /// asks the store for COLUMNS — dictionary-result fetches with the
    /// relationships grouped or projected as object ids — so nothing is
    /// instantiated and nothing faults. The SwiftData walk below it is the
    /// fallback for in-memory stores (tests, previews), which have no file for
    /// a second coordinator to open.
    ///
    /// Why it had to change: the SwiftData walk read `v.song?.id` per verse,
    /// `ver.song?.id` per version and `song.songbook`/`song.collection` per
    /// song — a fault each, tens of thousands of queries hidden behind four
    /// fetches. On a 40 000-song library that measured **73 s**, on every
    /// launch, every import, and (until the incremental path) every edit.
    /// `relationshipKeyPathsForPrefetching` made it SLOWER (19 s → 25 s):
    /// SwiftData materialises the full related object per row.
    func buildSongs() -> SongsPayload {
        let entries = (try? songEntriesFromColumns()) ?? songEntriesByWalking()
        return SongsPayload(entries: entries,
                            tokens: TokenIndex.build(blobs: entries.map(\.blob)),
                            languages: SongIndexState.languages(in: entries))
    }

    /// The whole song side, orderings included — what `SearchIndex` publishes.
    func buildSongState() -> SongIndexState {
        SongIndexState.build(entries: (try? songEntriesFromColumns()) ?? songEntriesByWalking())
    }

    /// The song side WITHOUT the lyrics: titles, authors, numbers, books.
    /// For the first build after launch, so the library can be browsed and
    /// searched by title while the full index is still being read. Reading
    /// every song's lyrics and building the index over them took 11 s warm
    /// (about 20 s after a cold start) at 53 714 songs, with the Songs screen
    /// on "Indexing the library…" for all of it. nil when the store cannot be
    /// read by columns: the full build's walk is then the only way.
    func buildSongStateWithoutLyrics() -> SongIndexState? {
        guard let entries = try? songEntriesFromColumns(lyrics: false) else { return nil }
        return SongIndexState.build(entries: entries)
    }

    /// Fresh projections of the named songs. An id missing from the result no
    /// longer exists.
    func buildSongs(ids: Set<UUID>) -> [UUID: SongIndexEntry] {
        let context = makeContext()
        var out: [UUID: SongIndexEntry] = [:]
        for id in ids {
            if let entry = Self.buildSong(id: id, in: context) { out[id] = entry }
        }
        return out
    }

    /// Lazily opened; the bridge stack is reused across rebuilds.
    private var columnContext: NSManagedObjectContext?

    func buildSongsFromColumns() throws -> SongsPayload {
        let entries = try songEntriesFromColumns()
        return SongsPayload(entries: entries,
                            tokens: TokenIndex.build(blobs: entries.map(\.blob)),
                            languages: SongIndexState.languages(in: entries))
    }

    /// `lyrics: false` leaves out what the full-text index and the grid
    /// cards need (the search text and the first line): the entry's
    /// searchable text is then its title and author, and its `firstLine` is
    /// empty until the full build. The web host is read either way: the
    /// priority ranks are computed from it.
    func songEntriesFromColumns(lyrics: Bool = true) throws -> [SongIndexEntry] {
        let context: NSManagedObjectContext
        if let existing = columnContext {
            context = existing
        } else {
            let coordinator = try SwiftDataModelBridge.coordinator(for: modelContainer)
            let fresh = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
            fresh.persistentStoreCoordinator = coordinator
            columnContext = fresh
            context = fresh
        }

        /// A dictionary fetch of `properties` (attribute names or to-one
        /// relationship names) plus the row's own object id under "oid".
        func rows(_ entity: String, _ properties: [String], predicate: NSPredicate? = nil,
                  groupBy: [String]? = nil, extra: [NSExpressionDescription] = []) throws -> [NSDictionary] {
            let request = NSFetchRequest<NSDictionary>(entityName: entity)
            request.resultType = .dictionaryResultType
            request.predicate = predicate
            request.includesPendingChanges = false
            var fetch: [Any] = properties
            if groupBy == nil {
                let oid = NSExpressionDescription()
                oid.name = "oid"
                oid.expression = NSExpression.expressionForEvaluatedObject()
                oid.expressionResultType = .objectIDAttributeType
                fetch.append(oid)
            }
            fetch.append(contentsOf: extra)
            request.propertiesToFetch = fetch
            request.propertiesToGroupBy = groupBy
            return try context.fetch(request)
        }

        var result: [SongIndexEntry]?
        var failure: Error?
        context.performAndWait {
            do {
                // Small lookups first.
                var songbookNames: [NSManagedObjectID: String] = [:]
                for r in try rows("Songbook", ["name"]) {
                    if let oid = r["oid"] as? NSManagedObjectID { songbookNames[oid] = r["name"] as? String ?? "" }
                }
                struct Col { let id: UUID?; let name: String; let source: String }
                var collections: [NSManagedObjectID: Col] = [:]
                for r in try rows("SongCollection", ["id", "name", "sourceFormat"]) {
                    if let oid = r["oid"] as? NSManagedObjectID {
                        collections[oid] = Col(id: r["id"] as? UUID, name: r["name"] as? String ?? "",
                                               source: r["sourceFormat"] as? String ?? "")
                    }
                }

                // Version counts: ONE grouped query instead of a fault per version.
                let count = NSExpressionDescription()
                count.name = "n"
                count.expression = NSExpression(forFunction: "count:", arguments: [NSExpression(forKeyPath: "song")])
                count.expressionResultType = .integer64AttributeType
                var versionCounts: [NSManagedObjectID: Int] = [:]
                for r in try rows("SongVersion", ["song"], groupBy: ["song"], extra: [count]) {
                    if let oid = r["song"] as? NSManagedObjectID { versionCounts[oid] = (r["n"] as? Int) ?? 0 }
                }

                // First lines: the verse rows at order 0, with the song's id projected.
                var firstLines: [NSManagedObjectID: String] = [:]
                if lyrics {
                    for r in try rows("SongVerse", ["song", "text"], predicate: NSPredicate(format: "order == 0")) {
                        if let oid = r["song"] as? NSManagedObjectID {
                            firstLines[oid] = String((r["text"] as? String ?? "").prefix(120))
                        }
                    }
                }

                // The songs themselves: every column the projection reads, plus
                // the two to-one relationships as object ids.
                let songRows = try rows("Song", [
                    "id", "title", "author", "language", "songNumber", "mediaJSON", "verified",
                    "modifiedDate", "ccliNumber", "extensionsJSON", "songbook", "collection",
                ] + (lyrics ? ["searchText"] : []))
                var entries: [SongIndexEntry] = []
                entries.reserveCapacity(songRows.count)
                for r in songRows {
                    guard let id = r["id"] as? UUID, let oid = r["oid"] as? NSManagedObjectID else { continue }
                    let title = r["title"] as? String ?? ""
                    let language = r["language"] as? String ?? ""
                    let author = r["author"] as? String ?? ""
                    let searchText = lyrics ? (r["searchText"] as? String ?? "") : "\(title) \(author)"
                    let mediaJSON = r["mediaJSON"] as? String ?? "[]"
                    let col = (r["collection"] as? NSManagedObjectID).flatMap { collections[$0] }
                    let source = col?.source ?? ""
                    entries.append(SongIndexEntry(
                        id: id,
                        title: title,
                        author: author,
                        language: language,
                        songNumber: r["songNumber"] as? String ?? "",
                        songbookName: (r["songbook"] as? NSManagedObjectID).flatMap { songbookNames[$0] } ?? "",
                        collectionID: col?.id,
                        collectionName: col?.name ?? "",
                        versionCount: versionCounts[oid] ?? 0,
                        hasMedia: mediaJSON != "[]" && !mediaJSON.isEmpty,
                        verified: r["verified"] as? Bool ?? false,
                        modifiedDate: r["modifiedDate"] as? Date ?? .distantPast,
                        firstLine: firstLines[oid] ?? "",
                        blob: searchFold(searchText.isEmpty ? title : searchText),
                        songKey: HistoryStore.songKey(ccli: r["ccliNumber"] as? String ?? "",
                                                      title: title, source: source),
                        sourceFormat: source,
                        webHost: Song.webURL(inExtensionsJSON: r["extensionsJSON"] as? String ?? "")?.host() ?? "",
                        foldedTitle: searchFold(title)
                    ))
                }
                result = entries
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
        return result ?? []
    }

    /// The original walk — kept for stores the bridge cannot open.
    func buildSongsByWalking() -> SongsPayload {
        let entries = songEntriesByWalking()
        return SongsPayload(entries: entries,
                            tokens: TokenIndex.build(blobs: entries.map(\.blob)),
                            languages: SongIndexState.languages(in: entries))
    }

    func songEntriesByWalking() -> [SongIndexEntry] {
        let modelContext = makeContext()
        // First lyric line per song — ONE query instead of 60k faults.
        var firstLines: [UUID: String] = [:]
        let verseDescriptor = FetchDescriptor<SongVerse>(predicate: #Predicate { $0.order == 0 })
        for v in (try? modelContext.fetch(verseDescriptor)) ?? [] {
            guard let songID = v.song?.id else { continue }
            firstLines[songID] = String(v.text.prefix(120))
        }

        // Version counts per song — one pass over versions.
        var versionCounts: [UUID: Int] = [:]
        for ver in (try? modelContext.fetch(FetchDescriptor<SongVersion>())) ?? [] {
            guard let songID = ver.song?.id else { continue }
            versionCounts[songID, default: 0] += 1
        }

        var entries: [SongIndexEntry] = []
        // NO relationshipKeyPathsForPrefetching here: measured on a 40k-song
        // library it made every phase SLOWER (19 s → 25 s, 24 s → 34 s) —
        // SwiftData materialises the full related object per row. The faults
        // are the cheaper of the two bad options; the real fix is below.
        let songs = (try? modelContext.fetch(FetchDescriptor<Song>())) ?? []
        entries.reserveCapacity(songs.count)
        for song in songs {
            autoreleasepool {
                entries.append(Self.project(song, firstLine: firstLines[song.id] ?? "",
                                            versionCount: versionCounts[song.id] ?? 0))
            }
        }
        return entries
    }

    /// ONE song's projection — for the incremental path, so an edit updates one
    /// entry instead of rebuilding the library. nil when the song is gone.
    ///
    /// Reads the song's own relationships directly (a handful of faults for one
    /// row), which is exactly the cost `buildSongs` avoids by batching.
    func buildSong(id: UUID) -> SongIndexEntry? {
        Self.buildSong(id: id, in: makeContext())
    }

    nonisolated static func buildSong(id: UUID, in modelContext: ModelContext) -> SongIndexEntry? {
        var d = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        guard let song = (try? modelContext.fetch(d))?.first else { return nil }
        let firstLine = song.sortedVerses.first.map { String($0.text.prefix(120)) } ?? ""
        return Self.project(song, firstLine: firstLine, versionCount: song.versions.count)
    }

    /// The one place a `Song` becomes a `SongIndexEntry`. Both the full build
    /// and the single-song update go through here, so they cannot drift.
    nonisolated static func project(_ song: Song, firstLine: String, versionCount: Int) -> SongIndexEntry {
        let blobSource = song.searchText.isEmpty ? song.title : song.searchText
        let source = song.collection?.sourceFormat ?? ""
        return SongIndexEntry(
            id: song.id,
            title: song.title,
            author: song.author,
            language: song.language,
            songNumber: song.songNumber,
            songbookName: song.songbook?.name ?? "",
            collectionID: song.collection?.id,
            collectionName: song.collection?.name ?? "",
            versionCount: versionCount,
            hasMedia: song.mediaJSON != "[]" && !song.mediaJSON.isEmpty,
            verified: song.verified,
            modifiedDate: song.modifiedDate,
            firstLine: firstLine,
            blob: searchFold(blobSource),
            songKey: HistoryStore.songKey(ccli: song.ccliNumber, title: song.title, source: source),
            sourceFormat: source,
            webHost: song.webURL?.host() ?? "",
            foldedTitle: searchFold(song.title)
        )
    }

    func buildMediaAndSessions() -> (media: [MediaIndexEntry], sessions: [SessionIndexEntry]) {
        let modelContext = makeContext()
        let media = ((try? modelContext.fetch(FetchDescriptor<MediaItem>())) ?? []).map {
            MediaIndexEntry(id: $0.id, name: $0.name, mediaType: $0.mediaType,
                            folded: searchFold($0.name))
        }
        let sessions = ((try? modelContext.fetch(FetchDescriptor<ServiceSchedule>())) ?? []).map {
            SessionIndexEntry(id: $0.id, name: $0.name, date: $0.date,
                              folded: searchFold($0.name))
        }
        return (media, sessions)
    }

    /// Verse full-text index for ONE translation — ~31k rows, built once per
    /// module and then cached on disk (`VerseIndexCache`).
    ///
    /// For callers already on this actor (tests). The app builds verses in
    /// `SearchIndex.indexVerses`, on a detached task it can cancel.
    func buildVerses(moduleID: UUID) -> (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex) {
        Self.buildVerses(moduleID: moduleID, in: makeContext())
            ?? ([], [], .empty)
    }

    /// nil when the module does not exist, or when `isCancelled` turned true
    /// part-way: a partial index must never be published or saved.
    ///
    /// The check runs per book. Cancelling the task that awaited a detached
    /// walk never reached the walk itself, so switching quickly through
    /// translations stacked several 31 000-verse walks on the store at once.
    nonisolated static func buildVerses(
        moduleID: UUID, in modelContext: ModelContext, isCancelled: () -> Bool = { false }
    ) -> (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex)? {
        var d = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == moduleID })
        d.fetchLimit = 1
        guard let module = (try? modelContext.fetch(d))?.first else { return nil }

        var books: [BookIndexEntry] = []
        var verses: [VerseIndexEntry] = []
        for book in module.books.sorted(by: { $0.bookNumber < $1.bookNumber }) {
            if isCancelled() { return nil }
            var verseCounts: [Int: Int] = [:]
            autoreleasepool {
                // Relationship arrays are UNORDERED — sort, so index position
                // IS canonical Bible order (ranking tie-breaks depend on it).
                for chapter in book.chapters.sorted(by: { $0.chapterNumber < $1.chapterNumber }) {
                    let sortedVerses = chapter.verses.sorted(by: { $0.verseNumber < $1.verseNumber })
                    verseCounts[chapter.chapterNumber] = sortedVerses.last?.verseNumber ?? 0
                    for verse in sortedVerses {
                        verses.append(VerseIndexEntry(
                            moduleID: moduleID, bookNumber: book.bookNumber,
                            bookName: book.name, chapter: chapter.chapterNumber,
                            verse: verse.verseNumber, text: verse.text,
                            folded: searchFold(verse.text)
                        ))
                    }
                }
            }
            books.append(BookIndexEntry(
                moduleID: moduleID, bookNumber: book.bookNumber, name: book.name,
                folded: searchFold(book.name),
                abbreviationFolded: searchFold(book.abbreviation),
                chapterCount: book.chapters.count,
                verseCounts: verseCounts
            ))
        }
        return (books, verses, TokenIndex.build(blobs: verses.map(\.folded)))
    }
}

extension SearchIndexBuilder {
    /// One module's verse index from COLUMNS: dictionary-result fetches over
    /// the Core Data bridge (books, then their chapters, then those chapters'
    /// verses), so nothing is instantiated and nothing faults.
    ///
    /// The relationship walk (`buildVerses(moduleID:in:)`) faults every book,
    /// chapter and verse of the module. Measured on a 74 000-song, 129-module
    /// library: 7.4–8.9 s for each 31 000-verse module the first time it was
    /// opened — the walk that switching Bibles kept paying for. Throws for a
    /// store the bridge cannot open (in-memory stores: every test); the caller
    /// then walks. nil when the module is gone or `isCancelled` turned true.
    nonisolated static func buildVersesFromColumns(
        moduleID: UUID, container: ModelContainer, isCancelled: () -> Bool = { false }
    ) throws -> (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex)? {
        let coordinator = try SwiftDataModelBridge.coordinator(for: container)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator

        func rows(_ entity: String, _ properties: [String], _ predicate: NSPredicate) throws -> [NSDictionary] {
            let request = NSFetchRequest<NSDictionary>(entityName: entity)
            request.resultType = .dictionaryResultType
            request.predicate = predicate
            request.includesPendingChanges = false
            let oid = NSExpressionDescription()
            oid.name = "oid"
            oid.expression = NSExpression.expressionForEvaluatedObject()
            oid.expressionResultType = .objectIDAttributeType
            request.propertiesToFetch = properties + [oid]
            return try context.fetch(request)
        }

        var output: (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex)?
        var failure: Error?
        context.performAndWait {
            do {
                let modules = try rows("BibleModule", ["id"], NSPredicate(format: "id == %@", moduleID as NSUUID))
                guard let moduleOID = modules.first?["oid"] as? NSManagedObjectID else { return }

                struct Book { let number: Int; let name: String; let abbreviation: String }
                var books: [NSManagedObjectID: Book] = [:]
                for r in try rows("BibleBook", ["bookNumber", "name", "abbreviation"],
                                  NSPredicate(format: "module == %@", moduleOID)) {
                    guard let oid = r["oid"] as? NSManagedObjectID else { continue }
                    books[oid] = Book(number: r["bookNumber"] as? Int ?? 0,
                                      name: r["name"] as? String ?? "",
                                      abbreviation: r["abbreviation"] as? String ?? "")
                }
                if isCancelled() { return }

                struct Chapter { let book: NSManagedObjectID; let number: Int }
                var chapters: [NSManagedObjectID: Chapter] = [:]
                if !books.isEmpty {
                    for r in try rows("BibleChapter", ["chapterNumber", "book"],
                                      NSPredicate(format: "book IN %@", Array(books.keys))) {
                        guard let oid = r["oid"] as? NSManagedObjectID,
                              let book = r["book"] as? NSManagedObjectID else { continue }
                        chapters[oid] = Chapter(book: book, number: r["chapterNumber"] as? Int ?? 0)
                    }
                }
                if isCancelled() { return }

                struct Verse { let number: Int; let text: String }
                var versesByChapter: [NSManagedObjectID: [Verse]] = [:]
                if !chapters.isEmpty {
                    for r in try rows("BibleVerse", ["verseNumber", "text", "chapter"],
                                      NSPredicate(format: "chapter IN %@", Array(chapters.keys))) {
                        guard let chapter = r["chapter"] as? NSManagedObjectID else { continue }
                        versesByChapter[chapter, default: []].append(
                            Verse(number: r["verseNumber"] as? Int ?? 0, text: r["text"] as? String ?? ""))
                    }
                }
                if isCancelled() { return }

                // The same shape and order as the walk: books by number,
                // chapters by number, verses by number — index position IS
                // canonical Bible order.
                var chaptersByBook: [NSManagedObjectID: [(oid: NSManagedObjectID, number: Int)]] = [:]
                for (oid, c) in chapters { chaptersByBook[c.book, default: []].append((oid, c.number)) }

                var bookEntries: [BookIndexEntry] = []
                var verseEntries: [VerseIndexEntry] = []
                verseEntries.reserveCapacity(versesByChapter.values.reduce(0) { $0 + $1.count })
                for (bookOID, book) in books.sorted(by: { $0.value.number < $1.value.number }) {
                    var verseCounts: [Int: Int] = [:]
                    let bookChapters = (chaptersByBook[bookOID] ?? []).sorted { $0.number < $1.number }
                    for chapter in bookChapters {
                        let sorted = (versesByChapter[chapter.oid] ?? []).sorted { $0.number < $1.number }
                        verseCounts[chapter.number] = sorted.last?.number ?? 0
                        for verse in sorted {
                            verseEntries.append(VerseIndexEntry(
                                moduleID: moduleID, bookNumber: book.number, bookName: book.name,
                                chapter: chapter.number, verse: verse.number, text: verse.text,
                                folded: searchFold(verse.text)))
                        }
                    }
                    bookEntries.append(BookIndexEntry(
                        moduleID: moduleID, bookNumber: book.number, name: book.name,
                        folded: searchFold(book.name),
                        abbreviationFolded: searchFold(book.abbreviation),
                        chapterCount: bookChapters.count,
                        verseCounts: verseCounts))
                }
                output = (bookEntries, verseEntries, .empty)
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
        guard var built = output, !isCancelled() else { return nil }
        built.tokens = TokenIndex.build(blobs: built.verses.map(\.folded))
        return built
    }
}

// MARK: - MainActor façade (what views read)

// Spelled out although the target's default isolation already says it: a
// release build with testability enabled rejected the `isolated deinit` below
// ("containing class is not isolated to an actor") when the tests imported
// the module.
@MainActor
@Observable
final class SearchIndex {
    private(set) var songs: [SongIndexEntry] = []
    private(set) var songTokens: TokenIndex = .empty
    private(set) var availableLanguages: [String] = []
    /// Collection id → song count, from the projection — no relationship faults.
    private(set) var collectionCounts: [UUID: Int] = [:]
    private(set) var media: [MediaIndexEntry] = []
    private(set) var sessions: [SessionIndexEntry] = []
    private(set) var books: [BookIndexEntry] = []
    private(set) var verses: [VerseIndexEntry] = []
    private(set) var verseTokens: TokenIndex = .empty
    private(set) var activeVerseModuleID: UUID?
    /// The module `verses`, `books` and `verseTokens` belong to. It lags
    /// `activeVerseModuleID` while a switch decodes or walks the new module, and
    /// readers check it: the palette used to serve the previous translation's
    /// verses labelled with the new one.
    private(set) var publishedVerseModuleID: UUID?
    private(set) var isBuilding = false
    private(set) var isIndexingVerses = false
    /// songKey → distinct presentation sessions — palette popularity ranking.
    private(set) var presentCounts: [String: Int] = [:]
    /// Bumps on every publish of anything — the ⌘K palette's invalidation key.
    private(set) var generation = 0
    /// Bumps only when the SONG side changes (entries, tokens, orderings,
    /// popularity). Song-sized caches key on this, not on `generation`: the
    /// two used to be one counter, so every Bible switch threw away the song
    /// ranks and the Songs list re-swept 40 000 entries on its next render.
    private(set) var songsGeneration = 0

    /// Published together with `songs`, never separately — see `SongIndexState`.
    @ObservationIgnored private var songOrders: [SongSortKey: [Int32]] = [:]
    @ObservationIgnored private var builder: SearchIndexBuilder?
    /// Kept so the verse walk can be handed a context of its own, off any actor.
    @ObservationIgnored private var container: ModelContainer?
    @ObservationIgnored private weak var historyStore: HistoryStore?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var pending = PendingIndexChanges()
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    /// The ONE task that applies pending changes. While it runs, new changes
    /// queue in `pending` and the same loop picks them up — two rebuilds can
    /// never overlap, so an older payload can never be published over a newer one.
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var verseTask: Task<Void, Never>?
    /// A module asked for before `configure`; see `indexVerses`.
    @ObservationIgnored private var verseModuleWantedBeforeConfigure: UUID?
    /// The detached verse walk itself. Held so it can be cancelled: cancelling
    /// `verseTask` alone never reached it.
    @ObservationIgnored private var verseWork: Task<VerseBuildOutcome, Never>?
    @ObservationIgnored private var spotlightTask: Task<Void, Never>?
    /// In-memory LRU of built verse indexes (newest first).
    @ObservationIgnored private var versePayloadLRU: [VerseIndexCache] = []
    /// Five translations: going back to one that had dropped out cost 1.4–2 s
    /// of disk decode on a large library; each payload is ~15 MB.
    private static let versePayloadLRUCap = 5
    @ObservationIgnored private var rankCache: (generation: Int, rules: SongPriorityRules, table: [Int32])?

    // MARK: Lifecycle

    /// Idempotent — call once from the app root.
    func configure(container: ModelContainer, history: HistoryStore? = nil) {
        guard builder == nil else { return }
        builder = SearchIndexBuilder(modelContainer: container)
        self.container = container
        historyStore = history
        if let wanted = verseModuleWantedBeforeConfigure {
            verseModuleWantedBeforeConfigure = nil
            indexVerses(moduleID: wanted)
        }
        observer = NotificationCenter.default.addObserver(
            forName: .libraryDidChange, object: nil, queue: .main
        ) { [weak self] note in
            let kinds = note.userInfo?[Notification.Name.changedKindsKey] as? [String]
            let ids = note.userInfo?[Notification.Name.changedSongIDsKey] as? [UUID]
            MainActor.assumeIsolated {
                // A named song edit is small: catch up quickly so the row the
                // operator just changed does not show its old title for a second.
                let named = ids.map { !$0.isEmpty } ?? false
                self?.scheduleRebuild(after: named ? .milliseconds(150) : .seconds(1),
                                      changed: kinds.map(Set.init), songIDs: ids.map(Set.init))
            }
        }
        scheduleRebuild(after: .zero)
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// Above this many named songs a full rebuild is cheaper than N single
    /// fetches — and a batch that size is an import, not an edit.
    private static let incrementalCap = 64

    /// Record a change and (re)start the debounce. `changed` nil = everything.
    func scheduleRebuild(after delay: Duration = .seconds(1), changed: Set<String>? = nil,
                         songIDs: Set<UUID>? = nil) {
        pending.record(kinds: changed, songIDs: songIDs)
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
            }
            self?.startLoop()
        }
    }

    /// Rebuild everything now and return when the index has caught up.
    func rebuildNow() async {
        pending.record(kinds: nil, songIDs: nil)
        debounceTask?.cancel()
        startLoop()
        await loopTask?.value
    }

    /// Apply whatever is pending NOW and return when it is applied — without
    /// widening it to a full rebuild the way `rebuildNow` does. For tests.
    func flushPendingChanges() async {
        debounceTask?.cancel()
        startLoop()
        await loopTask?.value
    }

    private func startLoop() {
        guard loopTask == nil else { return }   // the running loop takes what was just recorded
        loopTask = Task { [weak self] in await self?.runLoop() }
    }

    private func runLoop() async {
        while !pending.isEmpty {
            let batch = pending
            pending = PendingIndexChanges()
            await apply(batch)
        }
        // No suspension between the emptiness check and this line, so a change
        // recorded in between cannot be stranded without a loop to run it.
        loopTask = nil
    }

    private func apply(_ batch: PendingIndexChanges) async {
        guard let builder else { return }
        isBuilding = true
        defer { isBuilding = false }
        let rules = SongPriorityStore.shared.rules

        var songsRebuiltFully = false
        if batch.touchesSongs {
            if let ids = batch.songIDs, !ids.isEmpty, ids.count <= Self.incrementalCap, !songs.isEmpty {
                let fresh = await builder.buildSongs(ids: ids)
                // Captured AFTER the await, from what is published now. Only
                // this loop publishes songs, so nothing can change it before
                // the result comes back.
                let current = SongIndexState(entries: songs, tokens: songTokens, orders: songOrders,
                                             languages: availableLanguages, collectionCounts: collectionCounts)
                let previousRanks = rankCache.flatMap {
                    $0.generation == songsGeneration && $0.rules.ranksLike(rules) && $0.table.count == songs.count
                        ? $0.table : nil
                }
                let (next, ranks) = await Task.detached(priority: .userInitiated) {
                    let next = current.applying(fresh: fresh, requested: ids)
                    return (next, Self.ranks(for: next.entries, rules: rules, reusing: previousRanks,
                                             from: current.entries, except: ids))
                }.value
                publishSongs(next, ranks: ranks, rules: rules)
                pushSpotlightSongChanges(Array(fresh.values),
                                         removed: ids.filter { fresh[$0] == nil })
            } else {
                // Nothing to show yet (launch): titles first, so the list and
                // a search by title are there in a second or two, then the
                // full index below replaces it.
                if songs.isEmpty, let quick = await builder.buildSongStateWithoutLyrics(), !quick.entries.isEmpty {
                    let ranks = await Task.detached(priority: .userInitiated) {
                        quick.entries.map { SongPriorityRules.pack(rules.rank($0)) }
                    }.value
                    publishSongs(quick, ranks: ranks, rules: rules)
                }
                let next = await builder.buildSongState()
                let ranks = await Task.detached(priority: .userInitiated) {
                    next.entries.map { SongPriorityRules.pack(rules.rank($0)) }
                }.value
                publishSongs(next, ranks: ranks, rules: rules)
                songsRebuiltFully = true
            }
        }
        if batch.touchesMedia || batch.touchesSessions {
            let extra = await builder.buildMediaAndSessions()
            media = extra.media
            sessions = extra.sessions
            generation += 1
        }
        // On every apply, not only a song one: presenting a song posts nothing,
        // so with this limited to song changes the counts (and the ranking by
        // popularity) stayed those of the last song edit or of launch through
        // a whole service. It returns at once when nothing changed.
        refreshPresentCounts()
        if batch.touchesBibles {
            revalidateVerseCaches()
        }
        // Spotlight mirrors the projections. All songs only after a FULL
        // rebuild: re-pushing 40 000 items for one edit is the work the
        // incremental path exists to avoid (it pushes just the songs it
        // rebuilt), and a media change has nothing to do with songs.
        if songsRebuiltFully || batch.touchesSessions {
            pushSpotlight(songs: songsRebuiltFully ? songs : nil,
                          sessions: batch.touchesSessions || songsRebuiltFully ? sessions : nil)
        }
    }

    /// Ranks for `entries`, reusing `previous` (parallel to `old`) for every
    /// entry not in `changed`. Folding the facets of every song again after one
    /// edit measured 1.06 s at 74 000 songs.
    nonisolated static func ranks(for entries: [SongIndexEntry], rules: SongPriorityRules,
                                  reusing previous: [Int32]?, from old: [SongIndexEntry],
                                  except changed: Set<UUID>) -> [Int32] {
        guard let previous, previous.count == old.count else {
            return entries.map { SongPriorityRules.pack(rules.rank($0)) }
        }
        var oldPosition: [UUID: Int] = [:]
        oldPosition.reserveCapacity(old.count)
        for (i, e) in old.enumerated() { oldPosition[e.id] = i }
        return entries.map { e in
            if !changed.contains(e.id), let p = oldPosition[e.id] { return previous[p] }
            return SongPriorityRules.pack(rules.rank(e))
        }
    }

    /// Everything the song side shows changes in ONE synchronous step.
    private func publishSongs(_ state: SongIndexState, ranks: [Int32], rules: SongPriorityRules) {
        songs = state.entries
        songTokens = state.tokens
        songOrders = state.orders
        availableLanguages = state.languages
        collectionCounts = state.collectionCounts
        songsGeneration += 1
        generation += 1
        rankCache = ranks.count == state.entries.count ? (songsGeneration, rules, ranks) : nil
    }

    private func refreshPresentCounts() {
        guard let historyStore else { return }
        let counts = historyStore.songPresentCounts()
        guard counts != presentCounts else { return }
        presentCounts = counts
        songsGeneration += 1
        generation += 1
        // Ranks do not depend on popularity; carry the table across.
        if let c = rankCache { rankCache = (songsGeneration, c.rules, c.table) }
    }

    private func pushSpotlight(songs: [SongIndexEntry]?, sessions: [SessionIndexEntry]?) {
        let previous = spotlightTask
        // Cancelled only by a push that replaces BOTH domains, which leaves
        // nothing the cancelled one would have added. A sessions-only push
        // (a song added to the running order) used to cancel a full song push
        // between batches: the song domain had been emptied first, so
        // Spotlight kept only the batches sent before the cancel until the
        // next launch.
        if songs != nil, sessions != nil { previous?.cancel() }
        // Each push waits for the one before it: two interleaved pushes could
        // delete the domain under each other and leave deleted songs behind.
        spotlightTask = Task.detached(priority: .utility) {
            await previous?.value
            guard !Task.isCancelled else { return }
            await SpotlightIndexer.reindex(songs: songs, sessions: sessions)
        }
    }

    /// The songs one incremental apply rebuilt or removed. The push in flight
    /// is NOT cancelled: a full push stopped between batches leaves the domain
    /// half-filled, so this small one queues behind it.
    private func pushSpotlightSongChanges(_ changed: [SongIndexEntry], removed: [UUID]) {
        guard !changed.isEmpty || !removed.isEmpty else { return }
        let previous = spotlightTask
        spotlightTask = Task.detached(priority: .utility) {
            await previous?.value
            guard !Task.isCancelled else { return }
            await SpotlightIndexer.update(songs: changed, removing: removed)
        }
    }

    /// O(1) capture for the palette's detached query.
    /// `verseModule`: the translation the caller shows. When the published
    /// verses belong to another module (a switch still decoding), the snapshot
    /// carries none, rather than another translation's text.
    func snapshot(verseModule wanted: UUID?) -> PaletteSnapshot {
        let rules = SongPriorityStore.shared.rules
        let current = wanted != nil && wanted == publishedVerseModuleID
        return PaletteSnapshot(songs: songs, songTokens: songTokens,
                               verses: current ? verses : [], verseTokens: current ? verseTokens : .empty,
                               media: media, sessions: sessions, books: current ? books : [],
                               presentCounts: presentCounts,
                               priority: rules, ranks: rankTable(for: rules))
    }

    /// Every song's priority rank under `rules`, packed, parallel to `songs`.
    /// Built off-main with each publish for the current rules; recomputed here
    /// only when the operator changes the rules.
    func rankTable(for rules: SongPriorityRules) -> [Int32] {
        if let c = rankCache, c.generation == songsGeneration, c.table.count == songs.count,
           c.rules.ranksLike(rules) { return c.table }
        let table = songs.map { SongPriorityRules.pack(rules.rank($0)) }
        rankCache = (songsGeneration, rules, table)
        return table
    }

    /// The library browser's ordering for a sort key. Built with the index,
    /// off the main actor, and published together with `songs`.
    func sortedOrder(for key: SongSortKey) -> [Int32] {
        if let order = songOrders[key], order.count == songs.count { return order }
        let order = SongOrdering.order(for: key, songs: songs)
        songOrders[key] = order
        return order
    }

    // MARK: Verses

    /// What a verse walk produced.
    nonisolated enum VerseBuildOutcome: Sendable {
        case built(VerseIndexCache)
        /// The module no longer exists.
        case missing
        case cancelled
    }

    /// Point the verse index at a translation: in-memory LRU (instant) → disk
    /// cache whose stamp still matches the module → ONE walk, saved to disk.
    ///
    /// At most one walk runs at a time: a newer request cancels the older walk,
    /// which stops at its next book. A walk that finishes is saved even when the
    /// operator has moved on, so it is never paid for twice.
    func indexVerses(moduleID: UUID, force: Bool = false) {
        // Asked before `configure` handed over the store: the window's first
        // render does that. It used to mark the module active and then return
        // for want of a container, and every later request for the same
        // module was skipped as "already active" — the open Bible had no
        // verses in ⌘K (no reference, no text match) until another Bible was
        // selected. The request is kept and made when the store arrives.
        guard container != nil else {
            verseModuleWantedBeforeConfigure = moduleID
            return
        }
        // "Already active" only while it is published or on its way: a walk
        // that was cancelled leaves the module active with nothing to show.
        let settled = publishedVerseModuleID == moduleID || isIndexingVerses
        guard force || moduleID != activeVerseModuleID || !settled else { return }
        activeVerseModuleID = moduleID
        verseTask?.cancel()
        verseWork?.cancel()

        if force {
            versePayloadLRU.removeAll { $0.moduleID == moduleID }
            VerseIndexCache.delete(moduleID: moduleID)
        }
        if let hit = versePayloadLRU.first(where: { $0.moduleID == moduleID }) {
            publishVerses(hit)
            return
        }
        guard let container else { return }

        isIndexingVerses = true
        let work = Task.detached(priority: .userInitiated) { () -> VerseBuildOutcome in
            let context = ModelContext(container)
            context.autosaveEnabled = false
            guard let stamp = VerseIndexCache.stamp(moduleID: moduleID, in: context) else { return .missing }
            if let cached = VerseIndexCache.load(moduleID: moduleID, stamp: stamp) { return .built(cached) }
            // Columns first; the relationship walk only for stores the bridge
            // cannot open (in-memory).
            let columns = try? SearchIndexBuilder.buildVersesFromColumns(
                moduleID: moduleID, container: container, isCancelled: { Task.isCancelled })
            guard let payload = columns ?? SearchIndexBuilder.buildVerses(
                moduleID: moduleID, in: context, isCancelled: { Task.isCancelled }) else {
                return Task.isCancelled ? .cancelled : .missing
            }
            let cache = VerseIndexCache(moduleID: moduleID, stamp: stamp, books: payload.books,
                                        verses: payload.verses, tokens: payload.tokens)
            cache.save()
            return .built(cache)
        }
        verseWork = work
        verseTask = Task { [weak self] in
            let outcome = await work.value
            guard let self, !Task.isCancelled, self.activeVerseModuleID == moduleID else { return }
            switch outcome {
            case .built(let cache): self.publishVerses(cache)
            case .missing: self.clearPublishedVerses()
            case .cancelled: self.isIndexingVerses = false
            }
        }
    }

    private func publishVerses(_ cache: VerseIndexCache) {
        books = cache.books
        verses = cache.verses
        verseTokens = cache.tokens
        publishedVerseModuleID = cache.moduleID
        isIndexingVerses = false
        generation += 1
        versePayloadLRU.removeAll { $0.moduleID == cache.moduleID }
        versePayloadLRU.insert(cache, at: 0)
        if versePayloadLRU.count > Self.versePayloadLRUCap {
            versePayloadLRU.removeLast(versePayloadLRU.count - Self.versePayloadLRUCap)
        }
    }

    private func clearPublishedVerses() {
        verseTask?.cancel()
        verseWork?.cancel()
        activeVerseModuleID = nil
        publishedVerseModuleID = nil
        books = []
        verses = []
        verseTokens = .empty
        isIndexingVerses = false
        generation += 1
    }

    /// A Bible module was deleted: drop its caches; clear the published index
    /// if it was the active one (a re-import gets a NEW module UUID).
    func moduleDeleted(_ moduleID: UUID) {
        versePayloadLRU.removeAll { $0.moduleID == moduleID }
        VerseIndexCache.delete(moduleID: moduleID)
        if activeVerseModuleID == moduleID { clearPublishedVerses() }
    }

    /// After any Bible change: drop cached indexes whose module changed (merge,
    /// replace) or vanished, and rebuild the active one if it is among them.
    ///
    /// Merging new verses into a module kept its id, so the old verse index —
    /// in memory and on disk — kept being served and the new verses were never
    /// searchable. The disk cache is also stamp-checked on load; this covers
    /// the in-memory copies.
    private func revalidateVerseCaches() {
        guard let container, !versePayloadLRU.isEmpty else { return }
        let cached = versePayloadLRU.map { ($0.moduleID, $0.stamp) }
        Task { [weak self] in
            let stale = await Task.detached(priority: .utility) { () -> Set<UUID> in
                let context = ModelContext(container)
                return Set(cached.compactMap { id, stamp in
                    VerseIndexCache.stamp(moduleID: id, in: context) == stamp ? nil : id
                })
            }.value
            guard let self, !stale.isEmpty else { return }
            self.versePayloadLRU.removeAll { stale.contains($0.moduleID) }
            if let active = self.activeVerseModuleID, stale.contains(active) {
                self.indexVerses(moduleID: active, force: true)
            }
        }
    }

    /// Advanced settings ▸ „Reindexează tot": wipe every cache (memory + disk
    /// + Spotlight via rebuild) and rebuild from the store.
    func reindexEverything(activeModuleID: UUID?) async {
        versePayloadLRU.removeAll()
        VerseIndexCache.deleteAll()
        await rebuildNow()
        if let activeModuleID { indexVerses(moduleID: activeModuleID, force: true) }
    }

    // MARK: Queries (fast, MainActor, no SwiftData)

    /// Ranked song search: title-prefix hits first, then title contains, then
    /// blob (lyrics/author) matches. `limit: 0` = unlimited (library browser).
    func searchSongs(_ query: String, limit: Int = 0) -> [SongIndexEntry] {
        let toks = searchTokens(query)
        guard !toks.isEmpty else { return limit > 0 ? Array(songs.prefix(limit)) : songs }
        guard let hits = songTokens.match(queryTokens: toks) else { return [] }
        let folded = toks.joined(separator: " ")
        var prefix: [SongIndexEntry] = [], titleHit: [SongIndexEntry] = [], rest: [SongIndexEntry] = []
        for i in hits {
            let e = songs[Int(i)]
            let t = e.foldedTitle
            if t.hasPrefix(folded) { prefix.append(e) }
            else if toks.allSatisfy({ t.contains($0) }) { titleHit.append(e) }
            else { rest.append(e) }
        }
        prefix.sort { $0.title < $1.title }
        titleHit.sort { $0.title < $1.title }
        rest.sort { $0.title < $1.title }
        let ranked = prefix + titleHit + rest
        return limit > 0 ? Array(ranked.prefix(limit)) : ranked
    }

    func searchMedia(_ query: String, limit: Int = 6) -> [MediaIndexEntry] {
        let folded = searchFold(query)
        guard !folded.isEmpty else { return [] }
        return Array(media.filter { $0.folded.contains(folded) }.prefix(limit))
    }

}
