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
    /// What the list can be narrowed to. Not in `blob`: half the library has
    /// the theme "Diverse", and is not what one looks for with that word.
    var themes: [String] = []
    var style = ""

    /// What tells it from another song with its title.
    var opening: String { SongText.after(title: title, firstLine) }
}

/// Something a song has in common with others: a click on it lists them.
/// "Romanian" for "ro", in the language of the app.
nonisolated func languageName(_ code: String) -> String {
    Locale.current.localizedString(forLanguageCode: code).map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? code.uppercased()
}

nonisolated enum SongTrait: Hashable, Sendable {
    case songbook(String), theme(String), style(String), language(String)

    var label: String {
        switch self {
        case .songbook(let name), .theme(let name), .style(let name): name
        case .language(let code): languageName(code)
        }
    }

    func belongs(to song: SongIndexEntry) -> Bool {
        switch self {
        case .songbook(let name): song.songbookName == name
        case .theme(let name): song.themes.contains(name)
        case .style(let name): song.style == name
        case .language(let code): song.language == code
        }
    }
}

nonisolated struct MediaIndexEntry: Sendable, Identifiable {
    let id: UUID
    let name: String
    let mediaType: String
    /// "PDF", "PowerPoint", "Video": what it is called in a list.
    var kindName = ""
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
}

nonisolated extension Collection where Element == VerseIndexEntry {
    /// "3:16-18,20", for verses of one chapter.
    var place: String? {
        guard let first, let numbers = VerseNumbers(map { $0.verse...$0.lastVerse }) else { return nil }
        return "\(first.chapter):\(numbers.text)"
    }
    /// With the number of each verse, when there is more than one.
    var numberedText: String {
        count == 1 ? first!.text : map { "(\($0.number)) \($0.text)" }.joined(separator: " ")
    }
}
