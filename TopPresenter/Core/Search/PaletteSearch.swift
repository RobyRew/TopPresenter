//
//  PaletteSearch.swift
//  TopPresenter
//
//  The search behind ⌘K and the song list: which entries match, and in what
//  order. Pure functions over a snapshot, run off the main thread.
//

import Foundation

/// Immutable capture of everything the ⌘K palette searches. Arrays are CoW —
/// taking a snapshot is O(1); the detached query never touches the MainActor.
nonisolated struct PaletteSnapshot: Sendable {
    let songs: [SongIndexEntry]
    let songTokens: any TokenLookup
    let verses: [VerseIndexEntry]
    let verseTokens: TokenIndex
    let media: [MediaIndexEntry]
    let sessions: [SessionIndexEntry]
    let books: [BookIndexEntry]
    /// Of the translation the verses and the books are of.
    var language = ""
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
nonisolated func paletteSectionOrder(context: String, hits: PaletteHits) -> [String] {
    var order = paletteSectionOrder(context: context)
    // Files and services stand at the end, but not when one is called what was
    // typed: a picture named “Seara la mare” came after two verses and 124
    // songs that only have those words, and ⏎ took the first verse. Songs by
    // their title stay before it when one begins with the words too.
    let words = searchFold(hits.query)
    guard !words.isEmpty else { return order }
    // The name of a book alone can be any word: "predica" is Ecclesiastes, and
    // came before the five songs that are called so.
    if hits.reference?.isBookOnly == true, context != "Bible", !hits.songsByTitle.isEmpty, let songs = order.firstIndex(of: "songs") {
        order.remove(at: 0)
        order.insert("ref", at: songs)
    }
    let named = [("media", hits.media.contains { $0.folded.hasPrefix(words) }), ("sessions", hits.sessions.contains { $0.folded.hasPrefix(words) })].filter(\.1).map(\.0)
    guard !named.isEmpty else { return order }
    order.removeAll(where: named.contains)
    let hasSong = hits.songsByTitle.contains { $0.foldedTitle.hasPrefix(words) }
    order.insert(contentsOf: named, at: (order.firstIndex(of: hasSong ? "songs" : "ref") ?? 0) + 1)
    return order
}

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
        var reference = BibleReferenceParser.parse(trimmed, books: s.books)
        reference?.language = s.language
        return PaletteHits(
            query: trimmed,
            tokens: toks,
            reference: reference,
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
    static func matchTokens(_ toks: [String], index: any TokenLookup) -> Set<Int32>? {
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
        _ toks: [String], songs: [SongIndexEntry], tokens: any TokenLookup,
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
        // One song in several books: by the book and the number there, else by
        // who wrote it. Only for equal titles, so the entries are touched for
        // few of them.
        let order: (Keyed, Keyed) -> Bool = { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.popularity != b.popularity { return a.popularity > b.popularity }
            if a.foldedTitle != b.foldedTitle { return a.foldedTitle < b.foldedTitle }
            let x = songs[Int(a.index)], y = songs[Int(b.index)]
            if x.songbookName != y.songbookName { return y.songbookName.isEmpty || (!x.songbookName.isEmpty && x.songbookName < y.songbookName) }
            if x.songNumber != y.songNumber { return x.songNumber.compare(y.songNumber, options: .numeric) == .orderedAscending }
            return x.author == y.author ? a.index < b.index : x.author < y.author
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
    static func rankedSongList(_ toks: [String], songs: [SongIndexEntry], tokens: any TokenLookup,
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
