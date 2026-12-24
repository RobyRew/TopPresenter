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
        var chords: Int
        /// The words of each section in order: chords can be put on a song
        /// that has none only when its sections are the same ones.
        var sections: [Int64]

        init(sections texts: [String], chords: Int) {
            digest = SongText.digest(texts.joined(separator: "\n"))
            lines = Set(texts.flatMap { $0.split(separator: "\n") }.compactMap { SongText.lineDigest(String($0)) })
            self.chords = chords
            sections = texts.map { SongText.lineDigest($0) ?? 0 }
        }

        init(_ version: SongRecord.Version) {
            self.init(sections: version.sections.map(\.plainText), chords: version.chordCount)
        }

        /// The same words, however they are cut into lines and verses.
        func sameWords(as other: Self) -> Bool {
            if let digest, let theirs = other.digest { return digest == theirs }
            return lines == other.lines
        }

        /// The part of the shorter text that the longer one has too. One line
        /// in common is none, unless it is all there is: in hymn books it is
        /// the title, and two songs that begin alike share it. `title`: of two
        /// songs called the same, that title as a line. Any other line they
        /// share does count: a chorus of two lines, one of them corrected, was
        /// a second song.
        func overlap(with other: Self, title: Int64? = nil) -> Double {
            let smaller = min(lines.count, other.lines.count), common = lines.intersection(other.lines)
            guard let line = common.first, common.count > 1 || smaller == 1 || (title != nil && line != title) else { return 0 }
            return Double(common.count) / Double(smaller)
        }

        /// The part of the longer one that both have: of a short arrangement
        /// and a long one, all of the short one is in either. A line corrected
        /// counts once, as a line added does.
        func likeness(to other: Self) -> Double {
            Double(lines.intersection(other.lines).count) / Double(max(lines.count, other.lines.count, 1))
        }

        /// How well it goes in the place of `other`: the same words, with chords
        /// or without as that one; the same words; a third of the lines and more
        /// in common, for a corrected one. 0: not at all.
        func fit(over other: Self, title: Int64? = nil) -> Double {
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
    func places(of incoming: [Version], titled other: String = "", written: [Int: Version] = [:]) -> [Int?] {
        let title = sharedTitle(with: other)
        let before = versions.indices.map { written[$0] ?? versions[$0] }
        var pairs: [(index: Int, place: Int, fit: Double)] = []
        for index in incoming.indices {
            let fits = before.map { incoming[index].fit(over: $0, title: title) }
            guard let best = fits.max(), best > 0, let first = fits.firstIndex(of: best) else { continue }
            // Two here with the same words: one for each of two in the file.
            for place in fits.indices where fits[place] == best && before[place].sameWords(as: before[first]) { pairs.append((index, place, best)) }
        }
        var places = [Int?](repeating: nil, count: incoming.count)
        var free = Set(versions.indices).subtracting(written.keys)
        for pair in pairs.sorted(by: { ($1.fit, $0.index, $0.place) < ($0.fit, $1.index, $1.place) })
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

    static func find(_ record: SongRecord, among candidates: [KnownSong]) -> SongMatch {
        let incoming = record.versions.map(KnownSong.Version.init)
        let titleKey = SongText.key(record.title)
        var best: (score: Double, match: SongMatch) = (0, .new)
        for song in candidates {
            // The arrangement here with the words of each one of the file.
            var places: [Int?] = [], taken = Set<Int>()
            for (index, version) in incoming.enumerated() {
                let same = song.versions.indices.filter { song.versions[$0].sameWords(as: version) }
                guard version.chords > 0 else { places.append(same.first); continue }
                // With chords, one that has some: the first without them was
                // found again at each import, and the chords added again. And
                // each its own: of two in a file, in G and in D, one was lost.
                let free = same.filter { !taken.contains($0) }
                if let place = free.first(where: { song.versions[$0].chords > 0 }) ?? free.first {
                    places.append(place)
                    taken.insert(place)
                } else {
                    let twin = places.indices.first { record.versions[$0].sections.map(\.lines) == record.versions[index].sections.map(\.lines) }
                    places.append(twin.flatMap { places[$0] })
                }
            }
            let missing = places.indices.filter { places[$0] == nil }
            var chords: [(from: Int, version: Int)] = []
            for (from, place) in places.enumerated() {
                guard let place, incoming[from].chords > 0, song.versions[place].chords == 0, !chords.contains(where: { $0.version == place }) else { continue }
                chords.append((from, place))
            }
            let sameTitle = !titleKey.isEmpty && SongText.key(song.title) == titleKey
            if missing.isEmpty {
                // Short texts carry no digest and are compared by line: then
                // only the title says it is the same song.
                guard sameTitle || incoming.contains(where: { $0.digest != nil }) else { continue }
                if chords.isEmpty { return .known(song, missing: [], chords: []) }
                if best.score < 3 { best = (3, .known(song, missing: [], chords: chords)) }
                continue
            }
            let sameNumber = !record.ccliNumber.isEmpty && song.ccli == record.ccliNumber
            let title = sameTitle ? SongText.lineDigest(record.title) : nil
            let overlap = incoming.flatMap { v in song.versions.map { $0.overlap(with: v, title: title) } }.max() ?? 0
            // The licence number is certain. The title alone is not, nor the
            // title with the first line: a third of the lines have to agree.
            let score = sameNumber ? 2 + min(overlap, 0.99) : sameTitle && overlap >= 1.0 / 3 ? 1 + min(overlap, 0.99)
                : places.contains { $0 != nil } ? 1 : 0
            if score > best.score { best = (score, .known(song, missing: missing, chords: chords)) }
        }
        return best.match
    }
}

nonisolated extension SongText {
    /// As `digest`, for one line: any length, nil for one without words.
    static func lineDigest(_ line: String) -> Int64? {
        let words = key(line)
        guard !words.isEmpty else { return nil }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in words.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return Int64(bitPattern: hash)
    }
}
