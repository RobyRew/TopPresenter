//
//  SongList.swift
//  TopPresenter
//
//  The songs of the library: filter, order, rows.
//

import AppKit
import SwiftData
import SwiftUI

struct SongList: View {
    /// Cards over the whole page, while no song is open.
    let isWall: Bool
    let list: SongListRows
    let collections: [SongCollection]
    let newSong: () -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(PinStore.self) private var pins
    @Environment(SearchIndex.self) private var index
    @Environment(SongPriorityStore.self) private var priority
    @Environment(LibraryTaskRunner.self) private var tasks
    @Environment(Cues.self) private var cues
    @Environment(\.modelContext) private var context

    @AppStorage("songsSortKey") private var sortKey = SongSortKey.title
    @AppStorage(SongsView.modeKey) private var mode = "list"
    @AppStorage(SlideColumns.key) private var moreOrLess = 0
    @Environment(\.stageInset) private var inset
    /// Not before it is measured: the wall came back to the row of the open song
    /// for another number of columns, far from it.
    @State private var wallWidth: CGFloat?
    @State private var language = ""
    @State private var onlyWithMedia = false
    @State private var onlyVerified = false
    @State private var picksSongbook = false
    @State private var songToDelete: Song?
    @State private var collectionToDelete: SongCollection?

    private var inputs: SongListRows.Inputs {
        .init(query: SongListQuery(text: library.songLibraryQuery, sortKey: sortKey, language: language, collection: library.songCollectionFilter,
                                   onlyWithMedia: onlyWithMedia, onlyVerified: onlyVerified, trait: library.songTrait),
              generation: index.songsGeneration, pinned: pins.pinnedSongIDs, priority: priority.rules)
    }

    var body: some View {
        Group {
            if isWall { wall } else {
                ListColumn {
                    field
                    menus.padding(.horizontal, -5)
                    if isFiltered { FlowLayout(hSpacing: 6, vSpacing: 6, isCentered: false) { filters }.frame(maxWidth: .infinity, alignment: .leading) }
                } rows: { found }
            }
        }
        .pageDetail(String(localized: "\(list.count) cântece", comment: "Count"))
        // Here alone the library is walked, and only when what is asked of it
        // changed.
        .task(id: inputs) { await list.update(inputs, index: index, presentCounts: index.presentCounts, open: library.selectedSong?.id) }
        .onChange(of: library.selectedSong?.id, initial: true) { _, id in list.reveal(id) }
        .onChange(of: library.songRevealSerial, initial: true) {
            guard let song = library.songToReveal else { return }
            library.songToReveal = nil
            list.reveal(song, isAsked: true, index: index)
        }
        .onChange(of: list.hiddenSerial) { showHidden() }
        .popover(isPresented: $picksSongbook, attachmentAnchor: .point(UnitPoint(x: 0.3, y: 0.1)), arrowEdge: .bottom) {
            SongbookList(selection: Binding(get: { "" }, set: { name in if !name.isEmpty { library.listSongs(with: .songbook(name)) } }), isOpen: $picksSongbook, makesNew: false)
        }
        .confirmDestructive(String(localized: "Delete Song", comment: "Alert title"), item: $songToDelete, name: { $0.title }, perform: { SongActions.delete($0, context: context) })
        // Always asked, with the count: every song in it goes too.
        .confirmDestructive(
            String(localized: "Șterge colecția?", comment: "Alert title"), item: $collectionToDelete, isAlwaysAsked: true,
            message: {
                String(localized: "„\($0.name)” și cele \(index.collectionCounts[$0.id] ?? 0) cântece ale ei dispar definitiv. Mută-le întâi în altă colecție dacă vrei să le păstrezi.",
                       comment: "Delete collection message")
            },
            perform: {
                if library.songCollectionFilter == $0.id { library.songCollectionFilter = nil }
                tasks.deleteSongCollections([$0])
            }
        )
    }

    private var field: some View {
        @Bindable var library = library
        return HStack(spacing: 6) {
            FilterField(text: $library.songLibraryQuery, prompt: String(localized: "Filter songs", comment: "Search field"))
            // The cards are the page without an open song: of this window. The
            // choice is that of all of them, and closed their songs too.
            ListOrGrid(mode: Binding(get: { mode }, set: { chosen in
                mode = chosen
                if chosen == "grid" { library.selectedSong = nil }
            }))
            AddButton(title: String(localized: "Cântec nou", comment: "Button — create a song")) {
                Button(String(localized: "New song…", comment: "Menu"), systemImage: "square.and.pencil", action: newSong)
                Button(String(localized: "Import songs…", comment: "Menu"), systemImage: "square.and.arrow.down") { Notification.Name.postImport(.song) }
            }
        }
    }

    private var isFiltered: Bool { library.songTrait != nil || !language.isEmpty || onlyWithMedia || onlyVerified }

    /// What the list is narrowed to, each with its cross.
    @ViewBuilder private var filters: some View {
        if let trait = library.songTrait { filter(trait.label) { library.songTrait = nil } }
        if !language.isEmpty { filter(languageName(language)) { language = "" } }
        if onlyWithMedia { filter(String(localized: "Doar cu media", comment: "Filter")) { onlyWithMedia = false } }
        if onlyVerified { filter(String(localized: "Doar verificate", comment: "Filter — verified only")) { onlyVerified = false } }
    }

    private func filter(_ name: String, drop: @escaping () -> Void) -> some View {
        FilterChip(title: name, systemImage: "xmark", isOn: true, action: drop).help(String(localized: "Renunță la filtru", comment: "Tooltip"))
    }

    private var collectionName: String {
        collections.first { $0.id == library.songCollectionFilter }?.name ?? String(localized: "All songs", comment: "Menu — no collection chosen")
    }

    private var found: some View {
        Group {
            if index.songs.isEmpty && index.isBuilding {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(String(localized: "Se indexează biblioteca…", comment: "Index building")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
            } else if list.isReady && list.count == 0 {
                NothingFound { clear() }
            } else if isWall {
                if let wallWidth { cards(in: wallWidth) } else { Color.clear }
            } else {
                rows
            }
        }
    }

    private func clear() {
        library.songLibraryQuery = ""
        library.songTrait = nil
        library.songCollectionFilter = nil
        (language, onlyWithMedia, onlyVerified) = ("", false, false)
    }

    /// Whoever opened a song elsewhere wants to see it: what is typed goes
    /// first, the filters when that was not enough.
    private func showHidden() {
        guard !library.songLibraryQuery.isEmpty || library.songTrait != nil else { return clear() }
        library.songLibraryQuery = ""
        library.songTrait = nil
    }

    /// The first slide, of the arrangement on the page where it is the open one.
    private func show(_ id: UUID) {
        cues.show(.song(id, version: library.selectedSong?.id == id ? library.selectedSongVersion?.id : nil, slide: 0))
    }

    private func open(_ id: UUID) {
        list.openedHere = id
        if let song = context.model(Song.self, id: id) { library.selectSong(song) }
    }

    // MARK: - Filter and order

    private var menus: some View {
        HStack(spacing: 0) {
            Menu {
                SongCollectionsMenu(collections: collections, chooseSongbook: { picksSongbook = true }, delete: { collectionToDelete = $0 }) {
                    Section(String(localized: "Filtre", comment: "Filter menu")) {
                        if index.availableLanguages.count > 1 {
                            Picker(String(localized: "Limbă", comment: "Language"), selection: $language) {
                                Text(String(localized: "Toate", comment: "All")).tag("")
                                ForEach(index.availableLanguages, id: \.self) { Text(languageName($0)).tag($0) }
                            }
                        }
                        Toggle(String(localized: "Doar cu media", comment: "Filter"), isOn: $onlyWithMedia)
                        Toggle(String(localized: "Doar verificate", comment: "Filter — verified only"), isOn: $onlyVerified)
                    }
                }
            } label: { MenuLabel(collectionName) }
            .help(String(localized: "Collections, songbooks and filters", comment: "Tooltip"))
            Spacer(minLength: 4)
            // The words that were typed order it.
            if list.isRanked {
                Text(String(localized: "Best match", comment: "The order of a list while something is searched for")).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize().padding(.trailing, 9)
            } else { order }
        }
        .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden)
    }

    private var order: some View {
        Menu {
            Picker(String(localized: "Ordonează după", comment: "Sort menu"), selection: $sortKey) {
                ForEach(SongSortKey.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
            }
            .pickerStyle(.inline)
        } label: { MenuLabel(sortKey.label) }
            .fixedSize()
            .help(String(localized: "Ordonează după", comment: "Sort menu"))
    }

    // MARK: - Rows

    /// A table that makes the rows in view (`VirtualList` says why it is not a
    /// SwiftUI `List`).
    private var rows: some View {
        let list = list, rows = list.rows
        return VirtualList<SongListRows.RowID>(
            count: rows.count,
            serial: list.serial,
            id: { row in
                switch rows[row] {
                case .header(let key): .header(key)
                case .song(let entry): .song(entry.id)
                }
            },
            isHeader: { row in if case .header = rows[row] { true } else { false } },
            indexOf: { id in if case .song(let song) = id { list.place[song] } else { nil } },
            rowHeight: 46,
            headerHeight: 26,
            selection: library.selectedSong.map { .song($0.id) },
            onSelect: { if case .song(let song) = $0 { open(song) } },
            onDoubleClick: { if case .song(let song) = $0 { show(song) } },
            dragged: { id in
                guard case .song(let song) = id, let song = context.currentSong(song) else { return [] }
                return [.song(song, version: nil)]
            },
            topSerial: list.topSerial,
            reveal: { library.selectedSong.map { .song($0.id) } },
            revealSerial: list.revealSerial,
            content: { row, isOpen in
                switch rows[row] {
                case .header(let key): AnyView(SongListHeading(key: key))
                case .song(let entry): AnyView(SongListRow(entry: entry, isOpen: isOpen, usualLanguage: list.usualLanguage).contextMenu {
                    // Of the open song the arrangement on its page, as a double click shows it.
                    SongMenu(entry: entry, version: library.selectedSong?.id == entry.id ? library.selectedSongVersion?.id : nil) { songToDelete = $0 }
                })
                }
            })
    }
}

// MARK: - Cards

extension SongList {
    private var wall: some View {
        VStack(spacing: 0) {
            StageHeader(title: collectionName) {
                menus.fixedSize().padding(.leading, -9)
                HStack(spacing: 6) { filters }.padding(.leading, 6)
            } actions: {
                EmptyView()
            } tile: {
                field.frame(width: 300)
            }
            found.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Palette.stage)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wallWidth = $0 }
    }

    private func cards(in width: CGFloat) -> some View {
        let list = list, columns = SlideColumns.count(in: width - inset * 2, moreOrLess: moreOrLess), rows = list.cards(in: columns), inset = inset
        return VirtualList<Int>(
            count: rows.count,
            serial: list.serial * 16 + columns,
            id: { $0 },
            isHeader: { row in if case .header = rows[row] { true } else { false } },
            indexOf: { $0 },
            rowHeight: 104,
            headerHeight: 30,
            topSerial: list.topSerial,
            // Back from a song: where it stands, not at the first card.
            reveal: { list.lastOpen.flatMap { list.cardRow(of: $0, in: columns) } },
            content: { row, _ in
                switch rows[row] {
                case .header(let key): AnyView(SongListHeading(key: key).padding(.horizontal, inset - 20).background(Palette.stage))
                case .songs(let songs):
                    AnyView(HStack(spacing: 12) {
                        ForEach(songs) { song in
                            SongCard(entry: song, usualLanguage: list.usualLanguage)
                                .onTapGesture {
                                    SecondClick.take { show(song.id) }
                                    open(song.id)
                                }
                                .accessibilityAction { open(song.id) }
                                .contextMenu { SongMenu(entry: song) { songToDelete = $0 } }
                                .draggedOntoServices { context.currentSong(song.id).map { [.song($0, version: nil)] } ?? [] }
                        }
                        ForEach(songs.count..<max(columns, songs.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                    .padding(.horizontal, inset)
                    .padding(.bottom, 12))
                }
            })
    }
}

/// A song without its slides: they would have to be read from the library for
/// every card that scrolls by.
private struct SongCard: View {
    let entry: SongIndexEntry
    let usualLanguage: String
    @Environment(PresentationManager.self) private var pm
    @State private var isHovered = false

    var body: some View {
        let isLive = pm.liveSongID == entry.id, shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Text(entry.opening).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(2)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if isLive { OnScreenWord() } else { Text(entry.listDetail).font(.system(size: 11)).foregroundStyle(Palette.secondary) }
                Spacer(minLength: 4)
                SongBadges(entry: entry, usualLanguage: usualLanguage)
            }
            .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 92, maxHeight: 92, alignment: .topLeading)
        .background(isHovered ? Palette.raisedHover : Palette.raised, in: shape)
        .overlay { shape.strokeBorder(isLive ? pm.liveColor : Palette.hairline, lineWidth: isLive ? 2 : 1) }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .help(entry.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private extension SongIndexEntry {
    /// The number and its book, and who wrote it. The number first: the names
    /// of books are long, and are cut at their end.
    var listDetail: String { [songNumber, songbookName, author].filter { !$0.isEmpty }.joined(separator: " · ") }
}

/// What is to be known of a song without opening it.
private struct SongBadges: View {
    let entry: SongIndexEntry
    let usualLanguage: String
    @Environment(PinStore.self) private var pins

    var body: some View {
        HStack(spacing: 5) {
            if pins.isPinned(entry.id) {
                Image(systemName: "pin.fill").help(String(localized: "Fixat pentru această sesiune", comment: "Pinned badge"))
            }
            if entry.verified {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.secondary).help(String(localized: "Verificat", comment: "Verified badge"))
            }
            if entry.versionCount > 1 {
                HStack(spacing: 2) {
                    Image(systemName: "square.stack")
                    Text(verbatim: "\(entry.versionCount)")
                }
                .help(String(localized: "\(entry.versionCount) arrangements", comment: "Tooltip — of a song"))
            }
            if !entry.language.isEmpty, entry.language != usualLanguage { Text(entry.language.uppercased()).help(languageName(entry.language)) }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Palette.secondary)
    }
}

/// The words of a menu in a list column, with the sign that it is one.
struct MenuLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 4) {
            Text(text).truncationMode(.tail)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Palette.secondary)
        }
    }
}

/// In place of the rows, where a filter leaves none.
struct NothingFound: View {
    let clear: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text(String(localized: "Nothing found", comment: "Empty list")).font(.system(size: 13, weight: .semibold))
            Button(String(localized: "Show all", comment: "Button — takes the filters away"), action: clear).buttonStyle(.smallTile)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

private struct SongListHeading: View {
    let key: String
    @Environment(PinStore.self) private var pins

    var body: some View {
        HStack(spacing: 5) {
            if key == SongSweep.pinnedGroupKey {
                Image(systemName: "pin.fill").font(.system(size: 9))
                Text(String(localized: "Fixate", comment: "Pinned songs group heading"))
                Spacer(minLength: 0)
                Button(String(localized: "Șterge toate fixările", comment: "Tooltip — clear session pins"), systemImage: "xmark.circle") { pins.clearPins() }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .help(String(localized: "Șterge toate fixările", comment: "Tooltip — clear session pins"))
            } else {
                Text(key == SongListRows.restKey ? String(localized: "Toate", comment: "All collections") : key)
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Palette.secondary)
        .lineLimit(1)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Palette.panel)
    }
}

private struct SongListRow: View {
    let entry: SongIndexEntry
    let isOpen: Bool
    let usualLanguage: String
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        ListRow(title: entry.title, detail: entry.listDetail, isOpen: isOpen, livePlace: pm.liveSongID == entry.id ? place : nil, keepsDetail: true) { SongBadges(entry: entry, usualLanguage: usualLanguage) }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
    }

    private var place: String { Cue.position(pm.nextContent.songSlide.index, of: pm.nextContent.songSlide.total) }
}
