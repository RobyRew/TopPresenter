//
//  SessionModels.swift
//  TopPresenter
//
//  A session (ServiceSchedule) stores INTENT, not frozen text: each item carries a
//  stable reference to real library content in `ScheduleItem.payloadJSON`, resolved
//  back to live content at present time. Stable keys: songs → HistoryStore.songKey
//  (CCLI-first), bible → translation abbreviation + book/chapter/verse numbers,
//  media → MediaItem.id with a name fallback. All Codable is resilient
//  (decodeIfPresent + defaults) so old payloads keep decoding as fields grow.
//

import Foundation

// MARK: - Stable reference payload (stored in ScheduleItem.payloadJSON)

struct SessionItemPayload: Codable, Equatable {
    // Bible — translation abbreviation + numeric coordinates.
    var translation = ""
    var bookNumber = 0
    var bookName = ""
    var chapter = 0
    var verseStart = 0
    var verseEnd = 0
    /// "16,18-20", only when a verse between the two is left out.
    var verses = ""
    /// The module the passage was added from. Resolved before the
    /// abbreviation, which two installed editions can share. "" for items made
    /// before this existed, and for items from another library.
    var moduleID = ""

    // Song — HistoryStore.songKey + display title; optional specific arrangement.
    var songKey = ""
    var songTitle = ""
    /// The song's own UUID. Resolved FIRST: the key above is built from the
    /// title and the collection's source, so renaming the song or moving it
    /// to another collection broke every session that used it. "" for items
    /// made before this existed, and for items from another library.
    var songID = ""
    var versionID = ""      // UUID string; "" = the song's active version
    var versionName = ""    // fuzzy re-match fallback after re-import
    /// Its place in the song, from 0: of several arrangements with that name, as
    /// songs put together from several files have them, the one that is meant.
    var versionPlace: Int?

    // Media — MediaItem id + name fallback.
    var mediaID = ""
    var mediaName = ""

    // A presentation made of slides — its id + name fallback.
    var deckID = ""
    var deckName = ""
    /// Of a single slide: the words are the item's own, the look it brings is
    /// taken from the slide while that is in the library.
    var slideID = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        translation = try c.decodeIfPresent(String.self, forKey: .translation) ?? ""
        bookNumber = try c.decodeIfPresent(Int.self, forKey: .bookNumber) ?? 0
        bookName = try c.decodeIfPresent(String.self, forKey: .bookName) ?? ""
        chapter = try c.decodeIfPresent(Int.self, forKey: .chapter) ?? 0
        verseStart = try c.decodeIfPresent(Int.self, forKey: .verseStart) ?? 0
        verseEnd = try c.decodeIfPresent(Int.self, forKey: .verseEnd) ?? 0
        verses = try c.decodeIfPresent(String.self, forKey: .verses) ?? ""
        moduleID = try c.decodeIfPresent(String.self, forKey: .moduleID) ?? ""
        songKey = try c.decodeIfPresent(String.self, forKey: .songKey) ?? ""
        songTitle = try c.decodeIfPresent(String.self, forKey: .songTitle) ?? ""
        songID = try c.decodeIfPresent(String.self, forKey: .songID) ?? ""
        versionID = try c.decodeIfPresent(String.self, forKey: .versionID) ?? ""
        versionName = try c.decodeIfPresent(String.self, forKey: .versionName) ?? ""
        versionPlace = try c.decodeIfPresent(Int.self, forKey: .versionPlace)
        mediaID = try c.decodeIfPresent(String.self, forKey: .mediaID) ?? ""
        mediaName = try c.decodeIfPresent(String.self, forKey: .mediaName) ?? ""
        deckID = try c.decodeIfPresent(String.self, forKey: .deckID) ?? ""
        deckName = try c.decodeIfPresent(String.self, forKey: .deckName) ?? ""
        slideID = try c.decodeIfPresent(String.self, forKey: .slideID) ?? ""
    }

    /// Sessions saved before `verses` have the first and the last.
    var verseNumbers: VerseNumbers? { VerseNumbers(verses) ?? VerseNumbers([verseStart...max(verseStart, verseEnd)]) }

    var isEmpty: Bool { self == SessionItemPayload() }

    func encodedJSON() -> String {
        guard let data = try? JSONEncoder().encode(self),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    static func decode(fromJSON json: String) -> SessionItemPayload {
        guard let data = json.data(using: .utf8),
              let p = try? JSONDecoder().decode(SessionItemPayload.self, from: data) else {
            return SessionItemPayload()
        }
        return p
    }
}

// MARK: - What a tab hands to „Adaugă la sesiune"

enum SessionItemDraft {
    case bible(translation: String, bookNumber: Int, bookName: String,
               chapter: Int, verseStart: Int, verseEnd: Int,
               displayReference: String, snapshotText: String, moduleID: UUID? = nil, verses: VerseNumbers? = nil)
    /// Whole song + optional specific arrangement; slides derive at present time.
    case song(Song, version: SongVersion?)
    case media(MediaItem)
    /// `slide`: the one of one's own these words are from.
    case text(title: String, content: String, subtitle: String = "", slide: UUID? = nil)
    case slides(SlideDecks.Deck)
    case blank
}

// MARK: - Present-time resolution result

enum SessionResolution {
    case bible(BiblePassage)
    /// The words saved with the item, when the library does not have the passage.
    case savedPassage(text: String, reference: String, translation: String)
    case song(Song, version: SongVersion?)
    case media(MediaItem)
    case text(title: String, content: String)
    /// Of one presentation, in their order; never without any.
    case slides([PresentationSlide])
    case blank
    /// Localized reason the reference no longer resolves (deleted/renamed content).
    case missing(String)

    var isMissing: Bool {
        if case .missing = self { return true }
        return false
    }
}
