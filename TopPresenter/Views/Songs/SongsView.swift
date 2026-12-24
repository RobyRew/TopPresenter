//
//  SongsView.swift
//  TopPresenter
//
//  The songs of the library, and the slides of the one that is open.
//

import SwiftData
import SwiftUI

struct SongsView: View {
    static let modeKey = "songsViewMode"
    @AppStorage(modeKey) private var mode = "list"
    @Environment(LibraryTaskRunner.self) private var tasks
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @Environment(\.modelContext) private var context
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]
    @State private var rows = SongListRows()

    var body: some View {
        Group {
            if collections.isEmpty {
                EmptyStage(title: String(localized: "No songs yet", comment: "Empty state title"),
                           text: String(localized: "Import files of TopPresenter, OpenSong, OpenLyrics, ChordPro or PowerPoint, or plain text. You can also drop them on this window.", comment: "Empty state message"),
                           systemImage: "music.note.list") {
                    Button(String(localized: "Import songs…", comment: "Menu")) { Notification.Name.postImport(.song) }.buttonStyle(.primary)
                    Button(String(localized: "New song…", comment: "Menu"), action: newSong).buttonStyle(.tile)
                }
                .background(Palette.stage)
            } else {
                let isWall = mode == "grid" && library.selectedSong == nil
                ListAndStage(isListOnly: isWall) {
                    SongList(isWall: isWall, list: rows, collections: collections, newSong: newSong)
                } stage: {
                    if let song = library.selectedSong {
                        SongStage(song: song, version: library.selectedSongVersion ?? song.activeVersion).id(library.songRevision)
                    } else {
                        EmptyStage(title: String(localized: "Choose a song", comment: "Placeholder"),
                                   text: String(localized: "Its slides appear here. Double-click a song to show it at once.", comment: "Placeholder message"), systemImage: "music.note")
                    }
                }
            }
        }
        .pageKeys(PageKeys(choosePart: choosePart, step: { by, _ in step(by: by) }))
        .onLibraryAction(of: .songs) { action in
            switch action {
            case .newSong: newSong()
            case .exportSongs: SongExport.askForFolder(nil, tasks: tasks)
            default: break
            }
        }
    }

    /// An empty one, in the collection the list shows, open in the editor.
    private func newSong() { library.newSong() }

    private func step(by step: Int) {
        guard let id = rows.song(beside: library.selectedSong?.id, by: step), let song = context.model(Song.self, id: id) else { return }
        library.selectSong(song)
    }

    private func choosePart(_ key: String) -> Bool {
        guard let song = library.selectedSong else { return false }
        let version = library.selectedSongVersion ?? song.activeVersion, slides = SongSlideCache.slides(for: song, version: version)
        guard let slide = slides.next(forKey: key, after: cues.lastPlace(of: song, version: version, in: slides)) else { return false }
        cues.choose(.song(song.id, version: version?.id, slide: slide), slide: slides[slide])
        return true
    }
}
