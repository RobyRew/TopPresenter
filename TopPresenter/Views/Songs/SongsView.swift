//
//  SongsView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftData
import SwiftUI

/// The song library beside the song that is selected.
struct SongsView: View {
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(LibraryManager.self) private var libraryManager
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]

    var body: some View {
        @Bindable var library = libraryManager
        Group {
            if collections.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "No Song Collections", comment: "Empty state title"), systemImage: "music.note.list")
                } description: {
                    Text(String(localized: "Import songs to get started.\nSupported: .tpsong, OpenSong, OpenLyrics, ChordPro, PowerPoint, plain text.", comment: "Empty state message"))
                } actions: {
                    Button(String(localized: "Import Songs", comment: "Button"), systemImage: "square.and.arrow.down") { Notification.Name.postImport(.song) }
                        .buttonStyle(.borderedProminent)
                    Button(String(localized: "Cântec nou", comment: "Button — create a song"), systemImage: "plus", action: createSong)
                }
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ResizableSplit(storageKey: "split_songs", minLeading: 260, maxFraction: 0.5) { SongListPanel() } trailing: {
                    SongDetailPanel().id(libraryManager.songRevision)
                }
            }
        }
        .sheet(item: $library.songEditor) { SongEditorSheet(request: $0) }
        .onLibraryAction(of: .songs) { action in
            switch action {
            case .newSong: createSong()
            case .exportSongs: SongExport.askForFolder(nil, tasks: libraryTasks)
            default: break
            }
        }
    }

    /// An empty song, in the collection the list shows, open in the editor.
    private func createSong() {
        libraryManager.songEditor = SongEditRequest(collection: libraryManager.songCollectionFilter)
    }
}
