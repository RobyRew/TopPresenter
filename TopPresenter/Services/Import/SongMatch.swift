//
//  SongMatch.swift
//  TopPresenter
//
//  Is this song already in the library?
//
//  Told by the WORDS. The rules before this one compared one digest of the
//  whole song with one of the whole library song, and matched on the title and
//  the first line:
//  - a song holding two arrangements never equalled a file with either of
//    them, so importing the same folder again added the arrangement again
//    (680 extra copies in a library imported once from overlapping sources);
//  - in hymn books the title IS the first line, so two different songs that
//    begin alike became one;
//  - a file with chords was "already there" because the words were.
//
//  Which of its arrangements a file is, the web page says that both are from:
//  two sites have the same words, and the file of one was written over the
//  arrangement of the other (17,219 in a library imported from both).
//

import Foundation

/// A song of the library, as far as comparing needs it.
nonisolated struct KnownSong: Sendable {
    var id: UUID
    var title: String
    var ccli: String
    var collection: String
    /// The book it is in and its number there.
    var book = "", number = ""
    var themes: [String] = []
    var versions: [Version]
    /// Which of them is the song itself; the others were merged into it.
    var original = 0

    nonisolated struct Version: Sendable {
        var digest: Int64?
        var lines: Set<Int64>
        /// Those that say something: "Aleluia, aleluia" is in many songs.
        var telling: Set<Int64>
        var chords: Int
        /// The words of each section in order: chords can be put on a song
        /// that has none only when its sections are the same ones.
        var sections: [Int64]
        /// What tells two with the same words apart, one in G and one in D.
        var harmony: Int64?, key = "", name = ""
        /// The web page it is from, as `page(of:)` writes it.
        var page = ""

        init(sections texts: [String], chords: Int, harmony: Int64? = nil, key: String = "", name: String = "", source: String = "") {
            digest = SongText.digest(texts.joined(separator: "\n"))
            (lines, telling) = ([], [])
            for line in texts.flatMap({ $0.split(separator: "\n") }) {
                let words = SongText.key(String(line))
                guard let number = SongText.lineDigest(ofKey: words) else { continue }
                lines.insert(number)
                if Set(words.split(separator: " ")).count > 2 { telling.insert(number) }
            }
            self.chords = chords
            sections = texts.map { SongText.lineDigest($0) ?? 0 }
            (self.harmony, self.key, self.name, page) = (harmony, key, name, Self.page(of: source))
        }

        init(_ version: SongRecord.Version) {
            self.init(sections: version.sections.map(\.plainText), chords: version.chordCount,
                      harmony: Self.harmony(of: version.sections.map(\.lines)), key: version.key, name: version.name, source: version.source)
        }

        /// A web address without what may change in it: "https://www.", and the
        /// title behind a number ("…/cantece/1003/song" was "…/1003/to-you"
        /// half a year later). Empty for a site alone and for other words.
        static func page(of source: String) -> String {
            guard let scheme = source.range(of: "://") else { return "" }
            let address = source[scheme.upperBound...].prefix { $0 != "#" }.lowercased()
            let path = address.prefix { $0 != "?" }, query = address.dropFirst(path.count)
            var parts = path.split(separator: "/")
            guard var site = parts.first, parts.count > 1 || query.count > 1 else { return "" }
            if site.hasPrefix("www.") { site = site.dropFirst(4) }
            func isNumber(_ part: Substring) -> Bool { part.utf8.allSatisfy { (0x30...0x39).contains($0) } }
            // "/2014/05/title" is a date, and a year stands right behind the
            // site: "…/cantece/2044/song" is number 2044.
            if parts.count > 2, let number = parts.dropLast().last, isNumber(number), parts.count > 3 || !(1900..<2100).contains(Int(number) ?? 0), parts.count < 4 || !isNumber(parts[parts.count - 3]) { parts.removeLast() }
            return ([site] + parts.dropFirst()).joined(separator: "/") + query
        }

        /// Both are from one web page.
        func isOfPage(_ other: Self) -> Bool { !page.isEmpty && page == other.page }

        /// Each is from a web page, and these are two: what the one says is no
        /// correction of the other.
        func isOfAnotherPage(than other: Self) -> Bool { !page.isEmpty && !other.page.isEmpty && page != other.page }

        /// The chords and where they stand, as a number; nil without any.
        static func harmony(of sections: [[SongLine]]) -> Int64? {
            let lines = sections.map { $0.map { $0.chords.map { "\($0.sym)@\($0.pos)" }.joined(separator: " ") }.joined(separator: "\n") }
            guard lines.contains(where: { $0.contains("@") }) else { return nil }
            return SongText.number(for: lines.joined(separator: "\n\n"))
        }

        /// Of two with the same words, how sure it is that this is the one: by
        /// the page they are from, by the chords, then by the key they are in,
        /// then by the name. "Versiunea 1" is a number and no name.
        func kinship(with other: Self) -> Int {
            (isOfPage(other) ? 8 : 0) + (harmony != nil && harmony == other.harmony ? 4 : 0) + (!key.isEmpty && key == other.key ? 2 : 0)
                + (name == other.name && SongVersion.isGiven(name) ? 1 : 0)
        }

        /// The same words, however they are cut into lines and verses.
        func sameWords(as other: Self) -> Bool {
            if let digest, let theirs = other.digest { return digest == theirs }
            return lines == other.lines
        }

        /// The part of the shorter text that the longer one has too. One line
        /// in common is none, unless it is all there is in both: in hymn books
        /// it is the title, and two songs that begin alike share it. `title`:
        /// of two songs called the same, that title as a line. Any other line
        /// they share does count, when it says something: a chorus of two
        /// lines, one of them corrected, was a second song. But two songs
        /// called "Aleluia" with an "Aleluia, aleluia" in each are two.
        func overlap(with other: Self, title: Int64? = nil) -> Double {
            let smaller = min(lines.count, other.lines.count), common = lines.intersection(other.lines)
            let isEvidence = switch common.count {
            case 0: false
            case 1: lines == other.lines || (title != nil && common.first != title && telling.contains(common.first!))
            case 2: lines == other.lines || common.contains { $0 != title && telling.contains($0) }
            default: true
            }
            return isEvidence ? Double(common.count) / Double(smaller) : 0
        }

        /// The part of the longer one that both have: of a short arrangement
        /// and a long one, all of the short one is in either. A line corrected
        /// counts once, as a line added does.
        func likeness(to other: Self) -> Double {
            Double(lines.intersection(other.lines).count) / Double(max(lines.count, other.lines.count, 1))
        }

        /// How well it goes in the place of `other`: from the same page, and
        /// alike or called the same; else by its words. 0: not at all.
        func fit(over other: Self, title: Int64? = nil) -> Double {
            let words = likeWords(over: other, title: title)
            return isOfPage(other) && (words > 0 || title != nil) ? 4 + words : words
        }

        /// The same words, with chords or without as that one; the same words; a
        /// third of the lines and more in common, for a corrected one.
        private func likeWords(over other: Self, title: Int64?) -> Double {
            let isAlike = (chords > 0) == (other.chords > 0)
            if sameWords(as: other) { return isAlike ? 3 : 2 }
            guard overlap(with: other, title: title) >= 1.0 / 3 else { return 0 }
            // As alike as another: the one that is sung in the same order (one
            // source writes the chorus after the first verse, another after the
            // last), the one as long as it, the one with chords or without as it.
            let inPlace = zip(sections, other.sections).count { $0 == $1 }
            return likeness(to: other) + 0.001 * Double(inPlace) / Double(max(sections.count, other.sections.count, 1))
                + (lines.count == other.lines.count ? 0.0002 : 0) + (isAlike ? 0.0001 : 0)
        }
    }

    init(id: UUID, title: String, ccli: String, collection: String, book: String = "", number: String = "", themes: [String] = [],
         versions: [Version], original: Int = 0) {
        self.id = id
        self.title = title
        self.ccli = ccli
        self.collection = collection
        self.book = book
        self.number = number
        self.themes = themes
        self.versions = versions
        self.original = original
    }

    init(id: UUID, record: SongRecord, collection: String) {
        self.init(id: id, title: record.title, ccli: record.ccliNumber, collection: collection, book: record.songbook?.name ?? "",
                  number: record.songbookNumber, themes: record.themes, versions: record.versions.map(Version.init),
                  original: record.original)
    }

    /// Its title as a line, when `other` is the same one.
    func sharedTitle(with other: String) -> Int64? {
        let line = SongText.lineDigest(title)
        return line == SongText.lineDigest(other) ? line : nil
    }

    /// Which of its arrangements each of `incoming` is; nil: none, or one that
    /// is given to another already. `written`: those that files before this one
    /// were written over, with the words they had.
    ///
    /// Each is the one it is most alike, or none. The next best, when that one
    /// was taken, is another text: a second copy of the short arrangement took
    /// the place of the long one, which has all of its lines.
    ///
    /// One that is from another web page is none of them: with the files of
    /// three sites, each wrote over the arrangements of the others. Nor is then
    /// the next best, unless it has the same words: a hymn that was there from
    /// another page went over a longer one of no page, with its chords.
    /// `isChosen`: somebody has looked at this one song and said so.
    func places(of incoming: [Version], titled other: String = "", written: [Int: Version] = [:], isChosen: Bool = false) -> [Int?] {
        let title = sharedTitle(with: other)
        let before = versions.indices.map { written[$0] ?? versions[$0] }
        var pairs: [(index: Int, place: Int, fit: Double, kinship: Int)] = []
        for index in incoming.indices {
            let fits = before.map { incoming[index].fit(over: $0, title: title) }
            guard let most = fits.max(), most > 0, let first = fits.firstIndex(of: most) else { continue }
            // Two here with the same words: one for each of two in the file, and
            // the one in G for the one in G.
            let same = fits.indices.filter { before[$0].sameWords(as: before[first]) && (isChosen || !incoming[index].isOfAnotherPage(than: before[$0])) }
            guard let best = same.map({ fits[$0] }).max() else { continue }
            for place in same where fits[place] == best {
                pairs.append((index, place, best, incoming[index].kinship(with: before[place])))
            }
        }
        var places = [Int?](repeating: nil, count: incoming.count)
        var free = Set(versions.indices).subtracting(written.keys)
        for pair in pairs.sorted(by: { ($1.fit, $1.kinship, $0.index, $0.place) < ($0.fit, $0.kinship, $1.index, $1.place) })
        where places[pair.index] == nil && free.contains(pair.place) {
            places[pair.index] = pair.place
            free.remove(pair.place)
        }
        return places
    }
}

nonisolated enum SongMatch: Sendable {
    /// Not in the library.
    case new
    /// It is there. `missing`: the arrangements of the file that are not.
    /// `chords`: those whose words are, without the chords the file has.
    case known(KnownSong, missing: [Int], chords: [(from: Int, version: Int)])

    /// The arrangement of `song` with the words of each one of the file.
    ///
    /// With chords, one that has some: the first without them was found again at
    /// each import, and the chords added again. And each its own, the most alike
    /// first: given out in the order of the file, the one in G took the place of
    /// the one in D, which was then added a second time, and G was lost.
    private static func places(of incoming: [KnownSong.Version], in song: KnownSong, record: SongRecord) -> [Int?] {
        var pairs: [(index: Int, place: Int, isChorded: Bool, kinship: Int)] = []
        var places = [Int?](repeating: nil, count: incoming.count), taken = Set<Int>()
        for (index, version) in incoming.enumerated() {
            let same = song.versions.indices.filter { song.versions[$0].sameWords(as: version) }
            guard version.chords > 0 else {
                places[index] = same.max { (version.kinship(with: song.versions[$0]), $1) < (version.kinship(with: song.versions[$1]), $0) }
                continue
            }
            pairs += same.map { (index, $0, song.versions[$0].chords > 0, version.kinship(with: song.versions[$0])) }
        }
        for pair in pairs.sorted(by: {
            ($0.isChorded ? 0 : 1, $1.kinship, $0.index, $0.place) < ($1.isChorded ? 0 : 1, $0.kinship, $1.index, $1.place)
        }) where places[pair.index] == nil && !taken.contains(pair.place) {
            places[pair.index] = pair.place
            taken.insert(pair.place)
        }
        // Twice in the file, and once here.
        for index in incoming.indices where places[index] == nil {
            let twin = incoming.indices.first { places[$0] != nil && record.versions[$0].sections.map(\.lines) == record.versions[index].sections.map(\.lines) }
            places[index] = twin.flatMap { places[$0] }
        }
        return places
    }

    /// `candidates`: those of the collection the song goes to first. Under
    /// "Replace", `target` is that collection, and `written` what this run has
    /// put in the songs here already.
    ///
    /// Under "Replace", a song from the page of the file is the one it corrects,
    /// and not another one that has the corrected words already. In another
    /// collection it is so only when the file corrects none in its own.
    static func find(_ record: SongRecord, among candidates: [KnownSong], target: String? = nil,
                     written: [UUID: [Int: KnownSong.Version]] = [:]) -> SongMatch {
        guard let target else { return match(record, among: candidates) }
        let incoming = record.versions.map(KnownSong.Version.init)
        let own = candidates.filter { song in incoming.contains { version in song.versions.contains { version.isOfPage($0) } } }
        func isKnown(_ match: SongMatch) -> Bool { if case .known = match { true } else { false } }
        let here = match(record, among: own.filter { $0.collection == target }, target: target, written: written)
        if isKnown(here) { return here }
        let any = match(record, among: candidates, target: target, written: written)
        if own.isEmpty { return any }
        if case .known(let song, _, _) = any, song.collection == target, song.places(of: incoming, titled: record.title).contains(where: { $0 != nil }) { return any }
        let there = match(record, among: own, target: target, written: written)
        return isKnown(there) ? there : any
    }

    private static func match(_ record: SongRecord, among candidates: [KnownSong], target: String? = nil,
                              written: [UUID: [Int: KnownSong.Version]] = [:]) -> SongMatch {
        let incoming = record.versions.map(KnownSong.Version.init)
        let titleKey = SongText.key(record.title)
        var best: (kind: Int, fit: Double, collection: String, match: SongMatch) = (0, 0, "", .new)
        var exact: (song: KnownSong, isFree: Bool, kinship: Int, isCalled: Bool)?
        for song in candidates {
            // A song of another collection was written over, because it had the
            // words without the mistake that the file corrects in this one.
            if let target, song.collection != target, best.kind > 0, best.collection == target { continue }
            let places = places(of: incoming, in: song, record: record)
            let missing = places.indices.filter { places[$0] == nil }
            var chords: [(from: Int, version: Int)] = []
            for (from, place) in places.enumerated() {
                guard let place, incoming[from].chords > 0, song.versions[place].chords == 0, !chords.contains(where: { $0.version == place }) else { continue }
                chords.append((from, place))
            }
            let sameTitle = !titleKey.isEmpty && SongText.key(song.title) == titleKey
            // Under "Replace", a song with a place for the file comes before one
            // that has the words from another page: the copy it corrects stayed as
            // it was, and the file was "the same words".
            let used = places.enumerated().compactMap { index, place in place.map { (index: index, place: $0) } }, done = written[song.id] ?? [:]
            let isFree = used.isEmpty || used.contains { done[$0.place] == nil && (target == nil || !incoming[$0.index].isOfAnotherPage(than: song.versions[$0.place])) }
            if missing.isEmpty {
                // Short texts carry no digest and are compared by line: then
                // only the title says it is the same song.
                guard sameTitle || incoming.contains(where: { $0.digest != nil }) else { continue }
                guard chords.isEmpty else {
                    let fit = target != nil && isFree ? 1.0 : 0
                    if best.kind < 3 || song.collection == best.collection && fit > best.fit { best = (3, fit, song.collection, .known(song, missing: [], chords: chords)) }
                    continue
                }
                // The same words twice in one collection, in G and in D: each
                // file goes to its own, and not both to the first.
                let kinship = used.reduce(0) { $0 + incoming[$1.index].kinship(with: song.versions[$1.place]) }
                // Under "Replace" the song gets the title of the file: of two
                // with these words the one that has it.
                let isCalled = target != nil && sameTitle
                guard let first = exact else { exact = (song, isFree, kinship, isCalled); continue }
                if song.collection == first.song.collection,
                   (isFree ? 1 : 0, kinship, isCalled ? 1 : 0) > (first.isFree ? 1 : 0, first.kinship, first.isCalled ? 1 : 0) { exact = (song, isFree, kinship, isCalled) }
                continue
            }
            let sameNumber = !record.ccliNumber.isEmpty && song.ccli == record.ccliNumber
            let title = sameTitle ? SongText.lineDigest(record.title) : nil
            let fit = incoming.flatMap { v in song.versions.map { v.fit(over: $0, title: title) } }.max() ?? 0
            // The licence number is certain. The title alone is not, nor the
            // title with the first line: a third of the lines have to agree.
            // A page that has another title now is still that page.
            let kind = sameNumber ? 2 : sameTitle && fit > 0 || target != nil && fit > 4 || places.contains { $0 != nil } ? 1 : 0
            // Then the one it is most alike: by the lines they share alone, a
            // short song that is all in it came before the song itself. Those of
            // the collection it goes to are first, and one line in twenty is no
            // reason to go to another; within one collection any line is.
            let isCloser = song.collection == best.collection ? min(fit, 2) > best.fit : min(fit, 1) > min(best.fit, 1) + 0.05
            if kind > best.kind || kind == best.kind && kind > 0 && isCloser {
                best = (kind, min(fit, 2), song.collection, .known(song, missing: missing, chords: chords))
            }
        }
        return exact.map { .known($0.song, missing: [], chords: []) } ?? best.match
    }
}

nonisolated extension SongText {
    /// As `digest`, for one line: any length, nil for one without words.
    static func lineDigest(_ line: String) -> Int64? { lineDigest(ofKey: key(line)) }

    static func lineDigest(ofKey words: String) -> Int64? { words.isEmpty ? nil : number(for: words) }

    static func number(for text: String) -> Int64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return Int64(bitPattern: hash)
    }
}
