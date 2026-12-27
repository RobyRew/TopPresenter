//
//  SongFacts.swift
//  TopPresenter
//
//  Who wrote a song, its key, its songbook …: kept by each arrangement, and on
//  the song for the library and the search. The song has those of its ORIGINAL
//  arrangement. The editor and the ★ button each kept the two alike in their
//  own way; the button moved the songbook and left the rest.
//

import Foundation
import SwiftData

enum SongFacts {
    typealias Pair = (own: ReferenceWritableKeyPath<SongVersion, String>, shared: ReferenceWritableKeyPath<Song, String>)

    /// An import gives an arrangement facts of its own when it differs in one
    /// of these.
    private static let told: [Pair] = [
        (\.author, \.author), (\.language, \.language), (\.key, \.key), (\.tempo, \.tempo), (\.copyright, \.copyright),
        (\.ccliNumber, \.ccliNumber), (\.style, \.style), (\.songbookNumber, \.songbookNumber),
    ]
    private static let all = told + [
        (\.authorWords, \.authorWords), (\.authorMusic, \.authorMusic), (\.authorTranslation, \.authorTranslation), (\.notes, \.notes),
    ]

    /// Imported songs may have their facts on the song only. The original gets
    /// them where it has none, so that there is one place to edit them. Its own
    /// title is for one that is not the song's: a copy of that is dropped, or
    /// it stays behind when the song is given another title.
    static func fillOriginal(of song: Song) {
        guard let original = song.activeVersion else { return }
        if original.displayTitle == song.title { original.displayTitle = "" }
        for fact in all where original[keyPath: fact.own].isEmpty { original[keyPath: fact.own] = song[keyPath: fact.shared] }
        if original.songbookName.isEmpty { original.songbookName = song.songbook?.name ?? "" }
        if original.themes.isEmpty { original.themes = song.themes }
    }

    static func copyOriginal(to song: Song, in context: ModelContext) {
        guard let original = song.activeVersion else { return }
        for fact in all { song[keyPath: fact.shared] = original[keyPath: fact.own] }
        song.songbook = original.songbookName.isEmpty ? nil : songbook(named: original.songbookName, in: context)
        song.themes = original.themes
    }

    /// Own facts start as those of the original, not as blanks.
    static func setOwn(_ isOn: Bool, for version: SongVersion, of song: Song) {
        if isOn, !version.overridesMetadata, let original = song.activeVersion, original.id != version.id {
            for fact in all where version[keyPath: fact.own].isEmpty { version[keyPath: fact.own] = original[keyPath: fact.own] }
            if version.displayTitle.isEmpty { version.displayTitle = original.displayTitle }
            if version.timeSignature.isEmpty { version.timeSignature = original.timeSignature }
            if version.capo == 0 { version.capo = original.capo }
            if version.repeatStyle.isEmpty { version.repeatStyle = original.repeatStyle }
            if version.songbookName.isEmpty { version.songbookName = original.songbookName }
            if version.themes.isEmpty { version.themes = original.themes }
        }
        version.overridesMetadata = isOn
    }

    /// All the facts of an arrangement, for a copy of it.
    static func copy(_ source: SongVersion, to version: SongVersion) {
        for fact in all { version[keyPath: fact.own] = source[keyPath: fact.own] }
        version.displayTitle = source.displayTitle
        version.timeSignature = source.timeSignature
        version.capo = source.capo
        version.repeatStyle = source.repeatStyle
        version.songbookName = source.songbookName
        version.themes = source.themes
        version.overridesMetadata = source.overridesMetadata
    }

    /// The arrangement the song opens with. One without facts of its own had
    /// those of the original so far: it takes them along. The one it replaces
    /// keeps its own, or it would now show the new one's.
    ///
    /// The original's facts are complete when this is called (`fillOriginal`).
    /// Done here again, from a song in the editor, an author that was just
    /// cleared came back: the song itself has the old one until Done.
    static func makeOriginal(_ version: SongVersion, of song: Song) {
        guard let before = song.activeVersion, before.id != version.id else { return }
        if !version.overridesMetadata {
            // What it still holds was hidden, and is not what was read there: a
            // key from before the original's was corrected became the song's.
            for fact in told { version[keyPath: fact.own] = before[keyPath: fact.own] }
            version.songbookName = before.songbookName
        }
        setOwn(true, for: version, of: song)
        before.overridesMetadata = true
        song.originalVersionID = version.id.uuidString
    }

    /// The book with this name whatever its case, or a new one. The exact name
    /// first: one row, instead of every book on each save.
    private static func songbook(named name: String, in context: ModelContext) -> Songbook {
        var exact = FetchDescriptor<Songbook>(predicate: #Predicate { $0.name == name })
        exact.fetchLimit = 1
        if let book = (try? context.fetch(exact))?.first { return book }
        let books = (try? context.fetch(FetchDescriptor<Songbook>())) ?? []
        if let book = books.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return book }
        let book = Songbook(name: name)
        context.insert(book)
        return book
    }
}

extension Song {
    /// The arrangement that says key, tempo and language: itself only when it
    /// is marked so, else the original, as on the output. An arrangement keeps
    /// the key it was imported with also after the original's was corrected.
    func facts(of version: SongVersion?) -> SongVersion? { version?.overridesMetadata == true ? version : (activeVersion ?? version) }

    /// One of them, with that of the song where the arrangement has none.
    func shown(_ own: KeyPath<SongVersion, String>, _ shared: KeyPath<Song, String>, in version: SongVersion?) -> String {
        facts(of: version).map { $0[keyPath: own] }.flatMap { $0.isEmpty ? nil : $0 } ?? self[keyPath: shared]
    }

    /// The number belongs to the book: that of another one said nothing.
    func shownBook(in version: SongVersion?) -> (name: String, number: String) {
        if let facts = facts(of: version), !facts.songbookName.isEmpty { return (facts.songbookName, facts.songbookNumber) }
        return (songbook?.name ?? "", songbookNumber)
    }
}
