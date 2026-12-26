//
//  OpenedPage.swift
//  TopPresenter
//
//  Files that are open and not in the library: what is in them, to look through
//  and to show, and over it what the library has of them and what can be done
//  about it.
//

import AppKit
import SwiftData
import SwiftUI

struct OpenedPage: View {
    @Environment(OpenedFiles.self) private var opened
    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            if let file = opened.current {
                VStack(spacing: 0) {
                    if opened.files.count > 1 { OpenedTabs() }
                    OpenedBar(file: file)
                    OpenedContent(file: file).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .id(file.id)
            } else {
                EmptyStage(title: String(localized: "No file is open", comment: "Empty state title"),
                           text: String(localized: "Open a song, a Bible, slides or a PowerPoint file to look at it and show it without adding it to the library.", comment: "Empty state message"), systemImage: "doc") {
                    Button(String(localized: "Open a file…", comment: "Menu item — looked at and shown without being imported")) { NotificationCenter.default.post(name: .openFiles, object: nil) }.buttonStyle(.primary)
                }
            }
        }
        .background(Palette.stage)
        // To the page where it would be, had it been imported.
        .onChange(of: opened.files.isEmpty) { _, isEmpty in if isEmpty { appState.selectedSidebarItem = opened.lastForm.page } }
    }
}

extension OpenedFile.Form {
    var page: AppState.SidebarItem {
        switch self {
        case .bible: .bible
        case .songs: .songs
        case .slides, .itself: .customSlides
        }
    }

    var systemImage: String {
        switch self {
        case .bible: "book"
        case .songs: "music.note"
        case .slides: "rectangle.stack"
        case .itself: "rectangle.on.rectangle"
        }
    }
}

/// Which files are open, when there are several.
private struct OpenedTabs: View {
    @Environment(OpenedFiles.self) private var opened

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(opened.files) { file in
                        FilterChip(title: file.name, systemImage: file.form.systemImage, isOn: file.id == opened.current?.id) { opened.shown = file.id }
                            .frame(maxWidth: 220).truncationMode(.middle).help(file.url.path(percentEncoded: false))
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
            // The last one of many was cut off at the edge.
            .onChange(of: opened.current?.id, initial: true) { _, id in scroll.scrollTo(id) }
        }
        .frame(height: 40)
        .background(Palette.panel)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }
}

// MARK: - What can be done with it

private struct OpenedBar: View {
    let file: OpenedFile
    @Environment(OpenedFiles.self) private var opened
    @Environment(LibraryManager.self) private var library
    @Environment(AppState.self) private var appState
    @Environment(LibraryTaskRunner.self) private var tasks
    @Environment(\.modelContext) private var context
    @Query(sort: \SongCollection.name) private var collections: [SongCollection]

    /// One way of putting it into the library.
    private struct Way: Identifiable {
        let title: String
        let help: String
        let policy: DuplicatePolicy
        var id: String { title }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                KindIcon(systemImage: file.form.systemImage, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    // Its name stands in the window's title and over the slides.
                    Text(state).font(.system(size: 13, weight: .semibold)).foregroundStyle(isFailed ? Palette.warning : Palette.ink).help(state)
                    Text(file.url.pathComponents.suffix(2).joined(separator: " ▸ ")).font(.system(size: 11)).foregroundStyle(Palette.secondary).truncationMode(.middle)
                        .help(file.url.path(percentEncoded: false))
                }
                .lineLimit(1)
                .layoutPriority(-1)
                Spacer(minLength: 0)
                // Before the space, and given its width: with `fixedSize` here all
                // buttons always fitted, and the menu in their place never came.
                if file.reading == .read { actions.disabled(tasks.isBusy).layoutPriority(1) }
                Button { opened.close(file) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.quiet)
                    .help(String(localized: "Close the file", comment: "Button"))
                    .accessibilityLabel(String(localized: "Close the file", comment: "Button"))
            }
            if file.forms.count > 1 {
                Picker(String(localized: "PowerPoint files", comment: "Import option"), selection: Binding(get: { file.form }, set: { form in Task { await opened.show(file, as: form) } })) {
                    ForEach(file.forms, id: \.self) { Text(name(of: $0)).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                .help(String(localized: "As it was made, it looks as in PowerPoint. As slides, its texts, pictures and look can be changed after the import. As a song, only its words are taken, in your look.", comment: "Tooltip — how a PowerPoint file is opened"))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Palette.panel)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        .task(id: file.id) { await opened.compareAgain(file) }
    }

    private func name(of form: OpenedFile.Form) -> String {
        switch form {
        case .bible: String(localized: "Bible", comment: "Sidebar item")
        case .itself: String(localized: "As it was made", comment: "How a PowerPoint file is opened")
        case .slides: String(localized: "As slides", comment: "How a PowerPoint file is opened")
        case .songs: String(localized: "As a song", comment: "How a PowerPoint file is opened")
        }
    }

    private var isFailed: Bool { if case .failed = file.reading { true } else { false } }

    private var state: String {
        switch file.reading {
        case .reading: return String(localized: "Reading…", comment: "State — of a file that is being opened")
        case .failed(let reason): return reason
        case .read: break
        }
        switch file.standing {
        case .comparing: return String(localized: "Comparing with your library…", comment: "State — of a file that is open")
        case .new: return String(localized: "Not in your library", comment: "State — of a file that is open")
        case .same: return String(localized: "Already in your library", comment: "State — of a file that is open")
        case .other:
            return switch file.form {
            case .bible: String(localized: "Your library has this translation with another text", comment: "State — of a file that is open")
            case .songs: String(localized: "Your library has this song with other words or chords", comment: "State — of a file that is open")
            case .slides, .itself: String(localized: "Your library has a presentation of this name with other slides", comment: "State — of a file that is open")
            }
        case .many(let new, let same, let other):
            var parts: [String] = []
            if new > 0 { parts.append(String(localized: "\(new) new", comment: "State — of the songs in a file")) }
            if same > 0 { parts.append(String(localized: "\(same) already in your library", comment: "State — of the songs in a file")) }
            if other > 0 { parts.append(String(localized: "\(other) with other words or chords", comment: "State — of the songs in a file")) }
            return parts.joined(separator: "  ·  ")
        }
    }

    // MARK: The buttons

    @ViewBuilder private var actions: some View {
        switch file.standing {
        case .comparing: ProgressView().controlSize(.small)
        case .same(let known):
            if let known { Button(String(localized: "Open it there", comment: "Button — the one that is in the library")) { open(known) }.buttonStyle(.tile) }
        case .new: importButton(.skip, String(localized: "Import", comment: "Button"))
        case .other(let known): choices(known, hasNew: false)
        case .many(let new, _, let other): if other > 0 { choices(nil, hasNew: new > 0) } else { importButton(.skip, String(localized: "Import the new ones", comment: "Button")) }
        }
    }

    /// For songs with the collections beside it.
    @ViewBuilder private func importButton(_ policy: DuplicatePolicy, _ title: String) -> some View {
        if file.form == .songs, !collections.isEmpty {
            HStack(spacing: 2) {
                Button(title) { bring(policy) }.buttonStyle(.primary)
                Menu {
                    Section(String(localized: "Into the collection", comment: "Menu section — where an opened song goes")) {
                        ForEach(collections) { collection in Button(collection.name) { bring(policy, into: collection.name) } }
                    }
                } label: { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)) }
                    .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
                    .help(String(localized: "Into the collection", comment: "Menu section — where an opened song goes"))
                    .accessibilityLabel(String(localized: "Into the collection", comment: "Menu section — where an opened song goes"))
            }
        } else {
            Button(title) { bring(policy) }.buttonStyle(.primary)
        }
    }

    private func ways(hasNew: Bool) -> [Way] {
        let replace = Way(title: String(localized: "Replace", comment: "Alert button"),
                          help: String(localized: "What is in your library is written over with this file. Services keep it.", comment: "Tooltip"), policy: .replace)
        let new = Way(title: String(localized: "Import the new ones", comment: "Button"), help: String(localized: "What is in your library stays as it is.", comment: "Tooltip"), policy: .skip)
        let beside: Way = switch file.form {
        case .songs: Way(title: String(localized: "Add as another arrangement", comment: "Button — of a song that is in the library"),
                         help: String(localized: "The song in your library keeps its words and gets these beside them.", comment: "Tooltip"), policy: .addAsVersion)
        default: Way(title: String(localized: "Keep both", comment: "Duplicate policy"), help: String(localized: "This one is added beside the one in your library.", comment: "Tooltip"), policy: .keepBoth)
        }
        return (hasNew ? [new] : []) + [beside, replace]
    }

    private func choices(_ known: UUID?, hasNew: Bool) -> some View {
        let ways = ways(hasNew: hasNew), keep = String(localized: "Keep mine", comment: "Button — the file is closed and not imported")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                if let known { Button(String(localized: "Open mine", comment: "Button — the one that is in the library")) { open(known) }.buttonStyle(.quiet) }
                Button(keep) { opened.close(file) }.buttonStyle(.tile)
                ForEach(ways) { way in Button(way.title) { bring(way.policy) }.buttonStyle(.tile).help(way.help) }
            }
            .fixedSize()
            Menu(String(localized: "Import", comment: "Button")) {
                ForEach(ways) { way in Button(way.title) { bring(way.policy) }.help(way.help) }
                Divider()
                if let known { Button(String(localized: "Open mine", comment: "Button — the one that is in the library")) { open(known) } }
                Button(keep) { opened.close(file) }
            }
            .menuStyle(.button).buttonStyle(.tile).fixedSize()
        }
    }

    private func bring(_ policy: DuplicatePolicy, into collection: String? = nil) {
        opened.bring(file, policy, into: collection, with: tasks)
    }

    /// The one of the library, on its page.
    private func open(_ known: UUID) {
        switch file.form {
        case .bible: if let module = context.model(BibleModule.self, id: known) { library.selectModule(module) }
        case .songs: if let song = context.currentSong(known) { library.openSong(song) }
        case .slides: (library.openDeck, library.openSlide) = (known, nil)
        case .itself: if let item = context.model(MediaItem.self, id: known) { library.open(item) }
        }
        appState.selectedSidebarItem = file.form.page
    }
}

// MARK: - What is in it

private struct OpenedContent: View {
    let file: OpenedFile

    var body: some View {
        Group {
            switch file.reading {
            case .reading: ProgressView().controlSize(.large)
            case .failed(let reason):
                EmptyStage(title: String(localized: "This file cannot be shown", comment: "Empty state title — a file that was opened"), text: reason, systemImage: "exclamationmark.triangle")
            case .read:
                switch file.form {
                case .bible: BibleView()
                case .songs: OpenedSongs(songs: file.songs)
                case .slides: OpenedSlides(name: file.name, slides: file.slides)
                case .itself: if let item = file.item { DeckStage(deck: item) {} }
                }
            }
        }
        // Its own store and its own open chapter: nothing of it is looked for in
        // the library, and the page of the Bible stays where it is.
        .environment(file.library)
        .modelContext(file.context)
        .environment(\.isOpenedFile, true)
    }
}

private struct OpenedSongs: View {
    let songs: [Song]
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @State private var filter = ""

    var body: some View {
        Group { if songs.count == 1 { stage } else { ListAndStage { list } stage: { stage } } }
            .pageKeys(PageKeys(choosePart: choosePart, step: { by, _ in step(by: by) }))
    }

    /// The keys that stand on the parts.
    private func choosePart(_ key: String) -> Bool {
        guard let song = library.selectedSong else { return false }
        return cues.choosePart(key, of: song, version: library.selectedSongVersion ?? song.activeVersion)
    }

    private func step(by step: Int) {
        let shown = shown
        guard !shown.isEmpty else { return }
        let place = shown.firstIndex { $0.id == library.selectedSong?.id }
        let song = shown[place.map { min(max($0 + step, 0), shown.count - 1) } ?? 0]
        // Chosen again, it goes back to its first arrangement.
        if song.id != library.selectedSong?.id { library.selectSong(song) }
    }

    private var shown: [Song] {
        let words = searchTokens(filter)
        return words.isEmpty ? songs : songs.filter { song in
            let title = searchFold(song.title)
            return words.allSatisfy(title.contains)
        }
    }

    @ViewBuilder private var stage: some View {
        if let song = library.selectedSong { SongStage(song: song, version: library.selectedSongVersion) }
    }

    private var list: some View {
        let shown = shown
        return ListColumn {
            FilterField(text: $filter, prompt: String(localized: "Filter songs", comment: "Search field"))
        } rows: {
            if shown.isEmpty { NothingFound { filter = "" } } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(shown) { song in
                            Button { library.selectSong(song) } label: {
                                ListRow(title: song.title, detail: song.author, isOpen: song.id == library.selectedSong?.id)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 12)
                }
            }
        }
    }
}

private struct OpenedSlides: View {
    let name: String
    let slides: [PresentationSlide]
    @Environment(Cues.self) private var cues

    private func place(_ source: CueSource?) -> WallPlace<Int>? {
        guard case .slide(let id)? = source, let slide = slides.firstIndex(where: { $0.id == id }) else { return nil }
        return WallPlace(part: 0, slide: slide)
    }

    var body: some View {
        let row = slides.map(\.id)
        Stage { EmptyView() } content: { width in
            SlideWall(parts: [WholePage()], width: width, count: { _ in slides.count }, live: place(cues.live), next: place(cues.next)) { _ in
                StageHeader(title: slides.first.map(\.deckName).flatMap { $0.isEmpty ? nil : $0 } ?? name) { FactLine(String(localized: "\(slides.count) slides", comment: "Slide count")) } actions: { EmptyView() }
            } card: { _, index in
                let slide = slides[index], source = CueSource.slide(slide.id)
                CueCard(cue: Cue(source: source, key: "text", values: .init(cues.words(of: slide), slide.extras), title: cues.title(of: slide), position: "\(index + 1)"), row: row)
                    .contextMenu {
                        Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { cues.choose(source, among: row) }
                        Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") { cues.show(source, among: row) }
                        ShowOnScreen { source } row: { row }
                    }
                    .overlay(alignment: .topLeading) {
                        if !slide.notes.isEmpty {
                            Image(systemName: "text.bubble.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.55), in: .circle).padding(8).help(slide.notes)
                        }
                    }
            }
        }
    }
}

/// The panel of "Open a file…".
enum OpenPanel {
    static func files() async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = ImportCatalog.contentTypes()
        panel.message = String(localized: "What you open is next at once. It is added to your library only if you import it.", comment: "Open panel message")
        return await panel.answered() ? panel.urls : nil
    }
}
