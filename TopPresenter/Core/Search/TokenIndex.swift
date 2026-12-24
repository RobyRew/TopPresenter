//
//  TokenIndex.swift
//  TopPresenter
//
//  Words → the entries that hold them, in memory: the index of one open Bible.
//  (Songs are indexed on disk, see `SongCatalog`.) Also the one definition of
//  what a word is and how text is folded for comparing.
//

import Foundation
import Synchronization

/// Sorted unique tokens + postings lists (indices into the entries array).
/// Query tokens match by PREFIX (binary search over the sorted token table),
/// posting lists are unioned per query token and intersected across tokens.
nonisolated struct TokenIndex: TokenLookup, Codable {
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
            guard t.count >= q.count - maxDistance, Self.mayBe(q, t.unicodeScalars.first?.value, maxDistance) else { continue }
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

    /// With two mistakes the first letter has to be right: "predica" found
    /// "ridica" in 646 verses.
    static func mayBe(_ q: [UInt32], _ first: UInt32?, _ d: Int) -> Bool { d < 2 || q.first == first }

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
