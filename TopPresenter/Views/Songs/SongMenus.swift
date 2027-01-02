//
//  SongMenus.swift
//  TopPresenter
//
//  What can be done with a song and with a collection, from every place that
//  shows one.
//

import SwiftData
import SwiftUI

struct SongMenu: View {
    let id: UUID
    let isVerified: Bool
    let collection: UUID?
    /// The arrangement the page shows; nil: the one it opens with.
    var version: UUID?
    /// It is on the page: editing it is a button there.
    var isOpen = false
    let delete: (Song) -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @Environment(PinStore.self) private var pins
    @Environment(\.modelContext) private var context
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]

    private var song: Song? { context.currentSong(id) }

    var body: some View {
        Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") { cues.show(.song(id, version: version, slide: 0)) }
        ShowOnScreen { .song(id, version: version, slide: 0) }
        if !isOpen {
            Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { cues.choose(.song(id, version: version, slide: 0)) }
            AddToServiceMenu { song.map { song in .song(song, version: song.versions.first { $0.id == version }) } }
        }
        Button(pins.isPinned(id) ? String(localized: "Anulează fixarea", comment: "Menu — unpin song")
               : String(localized: "Fixează sus", comment: "Menu — pin song to top for this session"),
               systemImage: pins.isPinned(id) ? "pin.slash" : "pin") { pins.togglePin(id) }
        Divider()
        if !isOpen {
            Button(String(localized: "Editează…", comment: "Menu"), systemImage: "pencil") {
                guard let song else { return }
                library.selectSong(song)
                library.editSong(song)
            }
        }
        Button(isVerified ? String(localized: "Scoate verificarea", comment: "Menu") : String(localized: "Marchează verificat", comment: "Menu"),
               systemImage: "checkmark.seal") {
            change { $0.verified.toggle(); $0.modifiedDate = .now }
        }
        Menu(String(localized: "Mută în colecția", comment: "Menu"), systemImage: "folder") {
            ForEach(collections.filter { $0.id != collection }) { target in
                Button(target.name) { change { $0.collection = target } }
            }
        }
        .disabled(collections.count < 2)
        Button(String(localized: "Export…", comment: "Menu — one thing, to a file"), systemImage: "square.and.arrow.up") { if let song { SongExport.askForFile(song) } }
        Divider()
        Button(String(localized: "Șterge cântecul", comment: "Menu"), systemImage: "trash", role: .destructive) { if let song { delete(song) } }
    }

    private func change(_ edit: (Song) -> Void) {
        guard let song, !SongEditing.refusesChange(of: song.id) else { return }
        edit(song)
        context.saveOrReport()
        Notification.Name.postSongChange([song.id])
    }
}

extension SongMenu {
    init(entry: SongIndexEntry, version: UUID? = nil, delete: @escaping (Song) -> Void) {
        self.init(id: entry.id, isVerified: entry.verified, collection: entry.collectionID, version: version, delete: delete)
    }
}

enum SongActions {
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

    /// The part a slide is cut from: there is nothing smaller to remove.
    static func deletePart(_ key: String, of song: Song, version: SongVersion?, context: ModelContext, pm: PresentationManager) {
        // As it is in the library: an import may have added an arrangement, and
        // the search text is made again from all of them.
        guard !SongEditing.refusesChange(of: song.id), context.currentSong(song.id) != nil,
              let version, let section = version.sections.first(where: { $0.sectionKey == key }) else { return }
        version.remove(section, in: context)
        // The words are kept a second time, for the search.
        song.rebuildFlattenedCache(in: context)
        song.modifiedDate = .now
        context.saveOrReport()
        Notification.Name.postSongChange([song.id])
        pm.refreshLiveSong(song)
    }

    /// The arrangement that is presented, searched first and exported as the
    /// original one.
    static func makeOriginal(_ version: SongVersion, of song: Song, context: ModelContext) {
        guard !SongEditing.refusesChange(of: song.id) else { return }
        // An import may have added an arrangement meanwhile.
        context.currentSong(song.id)
        SongFacts.fillOriginal(of: song)
        SongFacts.makeOriginal(version, of: song)
        ImportService.applyOriginalVersionChange(for: song, modelContext: context)
    }
}

/// Which collection the list shows, and what can be done with each.
struct SongCollectionsMenu<Filters: View>: View {
    let collections: [SongCollection]
    let chooseSongbook: () -> Void
    let delete: (SongCollection) -> Void
    @ViewBuilder let filters: () -> Filters

    @Environment(LibraryManager.self) private var library
    @Environment(SearchIndex.self) private var index
    @Environment(LibraryTaskRunner.self) private var tasks

    var body: some View {
        Toggle(String(localized: "All songs", comment: "Menu — no collection chosen"), isOn: showing(nil))
        Section(String(localized: "Collections", comment: "Menu heading")) {
            ForEach(collections) { collection in
                let count = index.collectionCounts[collection.id] ?? 0
                Menu {
                    Toggle(String(localized: "Arată doar această colecție", comment: "Menu"), isOn: showing(collection.id))
                    Button(String(localized: "Exportă colecția…", comment: "Menu — export one collection"), systemImage: "square.and.arrow.up") { SongExport.askForFolder([collection], tasks: tasks) }
                        .disabled(tasks.isBusy || count == 0)
                    Menu(String(localized: "Mută toate cântecele în", comment: "Menu"), systemImage: "folder") {
                        ForEach(collections.filter { $0.id != collection.id }) { target in
                            Button(target.name) { tasks.moveSongs(from: collection, to: target) }
                        }
                    }
                    .disabled(tasks.isBusy || collections.count < 2 || count == 0)
                    Divider()
                    Button(String(localized: "Delete the collection", comment: "Menu"), systemImage: "trash", role: .destructive) { delete(collection) }
                        .disabled(tasks.isBusy)
                } label: {
                    Text(verbatim: "\(collection.name) (\(count.formatted()))")
                }
            }
        }
        Button(String(localized: "Choose a songbook…", comment: "Menu"), systemImage: "book.closed", action: chooseSongbook)
        filters()
        Divider()
        Button(String(localized: "Export all songs…", comment: "Menu"), systemImage: "square.and.arrow.up") { SongExport.askForFolder(nil, tasks: tasks) }.disabled(tasks.isBusy)
    }

    private func showing(_ id: UUID?) -> Binding<Bool> { Binding(get: { library.songCollectionFilter == id }, set: { _ in library.songCollectionFilter = id }) }
}
