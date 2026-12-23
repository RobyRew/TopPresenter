//
//  CurrentSong.swift
//  TopPresenter
//
//  Reading a song that may have been written behind this context.
//

import Foundation
import SwiftData

extension ModelContext {
    /// The song with this id as the library has it now, down to its sections.
    ///
    /// A context is not told of what an import, or another context, writes: an
    /// object somebody holds stays as it was first read. Fetching the song
    /// again refreshes the song and the list of its arrangements, but an
    /// arrangement a window holds keeps its old sections until it is fetched
    /// too, and so do they; a song replaced by an import went on showing, and
    /// projecting, its old words. Edits not saved yet stay.
    ///
    /// By ids: asked for "the sections of this arrangement", SwiftData puts the
    /// column inside a CASE, and SQLite then reads the whole table.
    @discardableResult
    func currentSong(_ id: UUID) -> Song? {
        var descriptor = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let song = (try? fetch(descriptor))?.first else { return nil }
        let versionIDs = song.versions.map(\.id), verseIDs = song.verses.map(\.id)
        let versions = (try? fetch(FetchDescriptor<SongVersion>(predicate: #Predicate { versionIDs.contains($0.id) }))) ?? []
        let sectionIDs = versions.flatMap(\.sections).map(\.id)
        _ = try? fetch(FetchDescriptor<SongSection>(predicate: #Predicate { sectionIDs.contains($0.id) }))
        _ = try? fetch(FetchDescriptor<SongVerse>(predicate: #Predicate { verseIDs.contains($0.id) }))
        return song
    }
}
