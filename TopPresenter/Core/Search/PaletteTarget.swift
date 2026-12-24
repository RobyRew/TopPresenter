//
//  PaletteTarget.swift
//  TopPresenter
//
//  What a row of ⌘K stands for. A result and the same thing among the recents
//  lead to one place; each had its own way there.
//

import Foundation

/// A chapter, or some verses of it.
struct PalettePassage: Equatable {
    /// As the translation it was found in numbers its books.
    let book: Int
    /// The book's place in the canon, for any other translation.
    var canon: Int?
    let chapter: Int
    /// nil for the whole chapter.
    let verses: VerseNumbers?
}

enum PaletteTarget: Equatable {
    case song(UUID), media(UUID), session(UUID), passage(PalettePassage)
}

extension PaletteResult {
    /// nil for a recent whose kind this version does not know.
    var target: PaletteTarget? {
        switch self {
        case .song(let song): .song(song.id)
        case .media(let media): .media(media.id)
        case .session(let session): .session(session.id)
        case .verse(let verse):
            .passage(PalettePassage(book: verse.bookNumber, chapter: verse.chapter, verses: VerseNumbers([verse.verse...verse.lastVerse])))
        case .reference(let match): .passage(PalettePassage(book: match.bookNumber, chapter: match.chapter, verses: match.verses))
        case .recent(let recent):
            switch (recent.kind, recent.uuid) {
            case ("song", let id?): .song(id)
            case ("media", let id?): .media(id)
            case ("session", let id?): .session(id)
            case ("verse", _), ("reference", _):
                .passage(PalettePassage(book: recent.bookNumber, canon: recent.canon, chapter: recent.chapter, verses: recent.verseNumbers))
            default: nil
            }
        }
    }

    /// Everything but a session itself, and a chapter that is not verses.
    var canJoinSession: Bool {
        switch target {
        case .song, .media, .passage: true
        case .session, nil: false
        }
    }

    /// As the search log and the recents store it.
    var kindName: String {
        switch self {
        case .song: "song"
        case .media: "media"
        case .session: "session"
        case .verse: "verse"
        case .reference: "reference"
        case .recent(let recent): recent.kind
        }
    }

    /// - Parameters:
    ///   - subtitle: for a reference, which has no words of its own.
    ///   - reference: names one in the language of the shown translation.
    func recent(subtitle: String, reference: (BibleReferenceMatch) -> String) -> PaletteRecent {
        switch self {
        case .song(let song):
            PaletteRecent(kind: kindName, uuid: song.id, title: song.title, subtitle: song.author.isEmpty ? song.collectionName : song.author)
        case .verse(let verse):
            PaletteRecent(kind: kindName, uuid: nil, bookNumber: verse.bookNumber, chapter: verse.chapter, verseStart: verse.verse, verseEnd: verse.lastVerse,
                          title: "\(verse.bookName) \(verse.chapter):\(verse.number)", subtitle: String(verse.text.prefix(90)))
        case .reference(let match):
            PaletteRecent(kind: kindName, uuid: nil, bookNumber: match.bookNumber, chapter: match.chapter, verseStart: match.verses?.first ?? 0,
                          verseEnd: match.verses?.last ?? 0, title: reference(match), subtitle: subtitle, verses: match.verses?.text)
        case .media(let media):
            PaletteRecent(kind: kindName, uuid: media.id, title: media.name, subtitle: MediaKind.label(media.mediaType))
        case .session(let session):
            PaletteRecent(kind: kindName, uuid: session.id, title: session.name, subtitle: session.date.formatted(date: .abbreviated, time: .omitted))
        case .recent(let recent):
            recent
        }
    }
}
