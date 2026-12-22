//
//  SearchEntries.swift
//  TopPresenter
//
//  What a list, a search and a rank need to know about a song, a verse, a media
//  item or a session: plain values, made once and read from any thread.
//

import Foundation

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
    /// The last of the verses printed as this one, when there are several.
    var verseEnd: Int?

    var lastVerse: Int { max(verse, verseEnd ?? 0) }
    /// "16" or "16-17".
    var number: String { lastVerse == verse ? "\(verse)" : "\(verse)-\(lastVerse)" }
    /// Whether any of its verses is between these two.
    func isIn(_ first: Int, _ last: Int) -> Bool { verse <= last && lastVerse >= first }
}

nonisolated extension Collection where Element == VerseIndexEntry {
    /// "3:16-18", for verses of one chapter in their order.
    var place: String? {
        guard let first, let last = map(\.lastVerse).max() else { return nil }
        return first.verse == last ? "\(first.chapter):\(first.verse)" : "\(first.chapter):\(first.verse)-\(last)"
    }
    /// With the number of each verse, when there is more than one.
    var numberedText: String {
        count == 1 ? first!.text : map { "(\($0.number)) \($0.text)" }.joined(separator: " ")
    }
}
