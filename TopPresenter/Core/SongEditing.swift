//
//  SongEditing.swift
//  TopPresenter
//
//  Which songs are open in an editor, in any window. Whoever writes to the
//  library asks before touching one: Done stores the whole song, so what
//  another window or an import changed meanwhile would be gone.
//

import Foundation
import Synchronization

nonisolated enum SongEditing {
    private static let songs = Mutex<[UUID]>([])

    static var open: Set<UUID> { songs.withLock { Set($0) } }

    static func begin(_ song: UUID) { songs.withLock { $0.append(song) } }

    static func end(_ song: UUID) {
        songs.withLock { open in
            if let index = open.firstIndex(of: song) { open.remove(at: index) }
        }
    }

    /// True, after saying so, when a deletion would take away a song that is
    /// being edited.
    @MainActor static func refusesDeletion(of ids: [UUID]? = nil) -> Bool {
        let open = open
        guard !open.isEmpty, ids.map({ !open.isDisjoint(with: $0) }) ?? true else { return false }
        AppNotices.shared.refused(String(localized: "Close the song editor first", comment: "Refusal title"),
                                  String(localized: "A song that would be deleted is being edited.", comment: "Refusal message"))
        return true
    }

    /// True, after saying so, when another window has the song in its editor.
    @MainActor static func refusesChange(of song: UUID) -> Bool {
        guard open.contains(song) else { return false }
        AppNotices.shared.refused(String(localized: "Close the song editor first", comment: "Refusal title"),
                                  String(localized: "The song is being edited in another window.", comment: "Refusal message"))
        return true
    }
}
