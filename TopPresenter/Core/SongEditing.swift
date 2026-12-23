//
//  SongEditing.swift
//  TopPresenter
//
//  Which songs are open in an editor, in any window. Whoever writes to the
//  library in the background asks before touching one: an import with "Replace"
//  gave the song other arrangements while its editor held the ones that were
//  gone, and a collection could be deleted from another window under it.
//

import Foundation
import SwiftData
import Synchronization

nonisolated enum SongEditing {
    private static let songs = Mutex<[UUID]>([])

    static var open: Set<UUID> { songs.withLock { Set($0) } }

    /// The editors share the main context and pause its autosave, so that
    /// Cancel can undo exactly. Counted: with two editors open, the second one
    /// to close restored the "off" it had met, and autosave stayed off.
    @MainActor private static var autosaved = true

    @MainActor static func begin(_ song: UUID, in context: ModelContext) {
        songs.withLock {
            if $0.isEmpty { autosaved = context.autosaveEnabled }
            $0.append(song)
        }
        context.autosaveEnabled = false
        // The editor writes back what it was opened on.
        context.currentSong(song)
    }

    @MainActor static func end(_ song: UUID, in context: ModelContext) {
        let isLast = songs.withLock { open in
            if let index = open.firstIndex(of: song) { open.remove(at: index) }
            return open.isEmpty
        }
        if isLast { context.autosaveEnabled = autosaved }
    }

    /// True, after saying so, when a deletion would take away a song that is
    /// being edited.
    @MainActor static func refusesDeletion(of ids: [UUID]? = nil) -> Bool {
        let open = open
        guard !open.isEmpty, ids.map({ !open.isDisjoint(with: $0) }) ?? true else { return false }
        AppNotices.shared.failed(String(localized: "Close the song editor first", comment: "Refusal title"),
                                 String(localized: "A song that would be deleted is being edited.", comment: "Refusal message"))
        return true
    }
}
