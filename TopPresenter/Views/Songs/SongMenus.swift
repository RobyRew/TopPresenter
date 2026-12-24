//
//  SongMenus.swift
//  TopPresenter
//
//  What can be done with a song of the library, and with a collection.
//

import SwiftData
import SwiftUI

struct SongMenu: View {
    let entry: SongIndexEntry
    let delete: (Song) -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm
    @Environment(PinStore.self) private var pins
    @Environment(\.modelContext) private var context
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]

    private var song: Song? { context.currentSong(entry.id) }

    var body: some View {
        Button(String(localized: "Proiectează", comment: "Menu"), systemImage: "play.fill") {
            if let song { SongActions.projectFirstSlide(of: song, library: library, pm: pm) }
        }
        AddToSessionMenu(draft: { song.map { .song($0, version: nil) } })
        Button(pins.isPinned(entry.id) ? String(localized: "Anulează fixarea", comment: "Menu — unpin song")
               : String(localized: "Fixează sus", comment: "Menu — pin song to top for this session"),
               systemImage: pins.isPinned(entry.id) ? "pin.slash" : "pin") { pins.togglePin(entry.id) }
        Divider()
        Button(String(localized: "Editează…", comment: "Menu"), systemImage: "pencil") {
            guard let song else { return }
            library.selectSong(song)
            library.editSong(song)
        }
        Button(entry.verified ? String(localized: "Scoate verificarea", comment: "Menu") : String(localized: "Marchează verificat", comment: "Menu"),
               systemImage: "checkmark.seal") {
            change { $0.verified.toggle(); $0.modifiedDate = .now }
        }
        Menu(String(localized: "Mută în colecția", comment: "Menu"), systemImage: "folder") {
            ForEach(collections.filter { $0.id != entry.collectionID }) { target in
                Button(target.name) { change { $0.collection = target } }
            }
        }
        .disabled(collections.count < 2)
        Button(String(localized: "Exportă JSON…", comment: "Menu"), systemImage: "square.and.arrow.up") {
            if let song { SongExport.askForFile(song) }
        }
        Divider()
        Button(String(localized: "Șterge cântecul", comment: "Menu"), systemImage: "trash", role: .destructive) {
            if let song { delete(song) }
        }
    }

    private func change(_ edit: (Song) -> Void) {
        guard let song, !SongEditing.refusesChange(of: song.id) else { return }
        edit(song)
        context.saveOrReport()
        Notification.Name.postSongChange([song.id])
    }
}

enum SongActions {
    static func projectFirstSlide(of song: Song, library: LibraryManager, pm: PresentationManager) {
        library.selectSong(song)
        let version = song.activeVersion
        guard let first = SongSlideCache.slides(for: song, version: version).first else {
            AppNotices.shared.failed(String(localized: "Acest cântec nu are versuri.", comment: "Empty"), song.title)
            return
        }
        library.select(first)
        pm.show(first, of: song, version: version)
    }

    static func delete(_ song: Song, context: ModelContext) {
        let id = song.id
        guard !SongEditing.refusesDeletion(of: [id]) else { return }
        // Every window lets go of it first.
        Notification.Name.postWillDelete(.songs([id]))
        // A book is in the lists as long as a song is in it.
        if let book = song.songbook, SongEditing.open.isEmpty {
            let bookID = book.id
            var others = FetchDescriptor<Song>(predicate: #Predicate { $0.songbook?.id == bookID && $0.id != id })
            others.fetchLimit = 1
            if (try? context.fetchCount(others)) == 0 { context.delete(book) }
        }
        context.delete(song)
        context.saveOrReport()
        // Named, so the index drops one entry instead of reading the library.
        Notification.Name.postSongChange([id])
    }
}

/// The collections: which one the list shows, and what can be done with each.
struct SongCollectionsMenu: View {
    let collections: [SongCollection]
    @Binding var shown: UUID?
    let delete: (SongCollection) -> Void

    @Environment(SearchIndex.self) private var index
    @Environment(LibraryTaskRunner.self) private var tasks

    var body: some View {
        LibraryFilterMenu(label: collections.first { $0.id == shown }?.name ?? String(localized: "All Collections", comment: "Picker option"),
                          icon: "books.vertical", isActive: shown != nil) {
            Toggle(String(localized: "All Collections", comment: "Picker option"), isOn: showing(nil))
            Divider()
            ForEach(collections) { collection in
                let count = index.collectionCounts[collection.id] ?? 0
                Menu {
                    Toggle(String(localized: "Arată doar această colecție", comment: "Menu"), isOn: showing(collection.id))
                    Button(String(localized: "Exportă colecția…", comment: "Menu — export one collection"), systemImage: "square.and.arrow.up") {
                        SongExport.askForFolder([collection], tasks: tasks)
                    }
                    .disabled(tasks.isBusy || count == 0)
                    Menu(String(localized: "Mută toate cântecele în", comment: "Menu"), systemImage: "folder") {
                        ForEach(collections.filter { $0.id != collection.id }) { target in
                            Button(target.name) { tasks.moveSongs(from: collection, to: target) }
                        }
                    }
                    .disabled(tasks.isBusy || collections.count < 2 || count == 0)
                    Divider()
                    Button(String(localized: "Șterge colecția…", comment: "Menu"), systemImage: "trash", role: .destructive) { delete(collection) }
                        .disabled(tasks.isBusy)
                } label: {
                    Text(verbatim: "\(collection.name) (\(count.formatted()))")
                }
            }
        }
    }

    private func showing(_ id: UUID?) -> Binding<Bool> { Binding(get: { shown == id }, set: { _ in shown = id }) }
}
