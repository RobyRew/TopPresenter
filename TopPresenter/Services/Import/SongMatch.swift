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
    var versions: [Version]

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

        /// The part of the shorter text that the longer one has too.
        func overlap(with other: Self) -> Double {
            let smaller = min(lines.count, other.lines.count)
            return smaller == 0 ? 0 : Double(lines.intersection(other.lines).count) / Double(smaller)
        }
    }

    init(id: UUID, title: String, ccli: String, collection: String, versions: [Version]) {
        self.id = id
        self.title = title
        self.ccli = ccli
        self.collection = collection
        self.versions = versions
    }

    init(id: UUID, record: SongRecord, collection: String) {
        self.init(id: id, title: record.title, ccli: record.ccliNumber, collection: collection,
                  versions: record.versions.map(Version.init))
    }
}

nonisolated enum SongMatch: Sendable {
    /// Not in the library.
    case new
    /// Every arrangement of the file is there already.
    case same(KnownSong)
    /// The words are there, without the chords the file has.
    case addsChords(KnownSong, version: Int, from: Int)
    /// The same song with other words: an arrangement or a translation.
    /// `missing`: the arrangements of the file the library does not have.
    case other(KnownSong, missing: [Int])

    static func find(_ record: SongRecord, among candidates: [KnownSong]) -> SongMatch {
        let incoming = record.versions.map(KnownSong.Version.init)
        let titleKey = SongText.key(record.title)
        var best: (score: Double, match: SongMatch) = (0, .new)
        for song in candidates {
            // Which arrangement of the library song each one of the file is.
            let places = incoming.map { version in song.versions.firstIndex { $0.sameWords(as: version) } }
            let missing = places.indices.filter { places[$0] == nil }
            let sameTitle = !titleKey.isEmpty && SongText.key(song.title) == titleKey

            if missing.isEmpty {
                // Short texts carry no digest and are compared by line: then
                // only the title says it is the same song.
                guard sameTitle || incoming.contains(where: { $0.digest != nil }) else { continue }
                let bare = places.indices.first { incoming[$0].chords > 0 && song.versions[places[$0]!].chords == 0 }
                if let bare, let at = places[bare] {
                    if best.score < 3 { best = (3, .addsChords(song, version: at, from: bare)) }
                    continue
                }
                return .same(song)
            }
            let sameNumber = !record.ccliNumber.isEmpty && song.ccli == record.ccliNumber
            let overlap = incoming.flatMap { v in song.versions.map { $0.overlap(with: v) } }.max() ?? 0
            // The licence number is certain. The title alone is not, nor the
            // title with the first line: a third of the lines have to agree.
            let score = sameNumber ? 2 + overlap : sameTitle && overlap >= 1.0 / 3 ? 1 + overlap
                : places.contains { $0 != nil } ? 1 : 0
            if score > best.score { best = (score, .other(song, missing: missing)) }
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
