//
//  CurrentRows.swift
//  TopPresenter
//
//  What is in a service, as the library has it now: songs, translations, files. Read
//  once for each change of the library.
//

import Foundation
import SwiftData

/// The page of a service asks for each of its songs once per row, per slide and
/// per menu, and each time all of the song was read again: it stood still for
/// 2.5 s on a library of 53,700 songs.
///
/// What an import or another context writes is announced, and then forgotten
/// here. Between the notice that rows will go and the one that they are gone,
/// nothing is remembered: such a row may not be read any more.
@MainActor enum CurrentRows {
    private struct Row<Model: PersistentModel> {
        /// An opened file has a library of its own, with the same songs in it.
        weak var context: ModelContext?
        let model: Model

        func found(in context: ModelContext) -> Model? {
            self.context === context && !model.isDeleted && model.modelContext === context ? model : nil
        }
    }

    private static var songs: [UUID: Row<Song>] = [:]
    private static var modules: [UUID: Row<BibleModule>] = [:]
    private static var files: [UUID: Row<MediaItem>] = [:]
    private static var isWriting: Set<ImportKind> = []

    static func song(_ id: UUID, in context: ModelContext) -> Song? {
        watch()
        if let song = songs[id]?.found(in: context) { return song }
        guard let song = context.currentSong(id) else { return nil }
        if !isWriting.contains(.song) { songs[id] = Row(context: context, model: song) }
        return song
    }

    static func module(_ id: UUID, in context: ModelContext) -> BibleModule? {
        watch()
        if let module = modules[id]?.found(in: context) { return module }
        guard let module = BibleNavigator.shared.module(id: id, in: context) else { return nil }
        if !isWriting.contains(.bible) { modules[id] = Row(context: context, model: module) }
        return module
    }

    /// Files are added and deleted in the context that is asked, never behind it.
    static func file(_ id: UUID, in context: ModelContext) -> MediaItem? {
        if let file = files[id]?.found(in: context) { return file }
        guard let file = context.model(MediaItem.self, id: id) else { return nil }
        files[id] = Row(context: context, model: file)
        return file
    }

    /// A job writes to rows of these kinds from now on, until it says that the
    /// library changed.
    static func startsWriting(_ kinds: ImportKind...) {
        watch()
        kinds.forEach(begin)
    }

    /// From the start of the app: whoever hears of a change after this finds the
    /// new rows.
    static func watch() { _ = watching }

    private static let watching: [any NSObjectProtocol] = {
        func on(_ name: Notification.Name, _ answer: @escaping @MainActor ([AnyHashable: Any]) -> Void) -> any NSObjectProtocol {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                nonisolated(unsafe) let info = note.userInfo ?? [:]
                MainActor.assumeIsolated { answer(info) }
            }
        }
        return [
            on(.songsWillBeReplaced) { _ in begin(.song) },
            on(.songsWereReplaced) { _ in songs.removeAll() },
            on(.bibleWillBeReplaced) { _ in begin(.bible) },
            on(.libraryWillDelete) { info in
                switch info["rows"] as? DoomedRows {
                // At once, in one turn with the notice that it is gone.
                case .songs(let ids): ids.forEach { songs[$0] = nil }
                case .bibles: begin(.bible)
                case .collections, .allSongs, nil: begin(.song)
                }
            },
            on(.libraryDidChange) { info in
                // One song was edited, while a job may still be at its work.
                if let ids = info[Notification.Name.changedSongIDsKey] as? [UUID] { return ids.forEach { songs[$0] = nil } }
                let kinds = info[Notification.Name.changedKindsKey] as? [String]
                for kind in [ImportKind.song, .bible] where kinds?.contains(kind.rawValue) ?? true {
                    begin(kind)
                    isWriting.remove(kind)
                }
            },
        ]
    }()

    private static func begin(_ kind: ImportKind) {
        isWriting.insert(kind)
        if kind == .song { songs.removeAll() } else { modules.removeAll() }
    }
}
