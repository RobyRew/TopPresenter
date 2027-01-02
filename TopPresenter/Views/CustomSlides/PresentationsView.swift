//
//  PresentationsView.swift
//  TopPresenter
//
//  One's own slides, the presentations made of slides, the PDFs and the
//  PowerPoint files, each as the slides the output will show.
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct PresentationsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SearchIndex.self) private var index
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @Query(filter: #Predicate<PresentationSlide> { $0.deckID == nil }, sort: \.order) private var own: [PresentationSlide]
    /// The first slide of each presentation made of slides: there can be
    /// thousands of them, and a list needs no more than that.
    @Query(filter: #Predicate<PresentationSlide> { $0.deckID != nil && $0.order == 0 }, sort: \.deckName) private var made: [PresentationSlide]
    @Query(filter: #Predicate<MediaItem> { $0.mediaType == "document" }, sort: \.importDate, order: .reverse) private var files: [MediaItem]

    @State private var filter = ""
    @State private var fileToDelete: MediaItem?
    @State private var renamed: SlideDecks.Deck?
    @State private var toDelete: SlideDecks.Deck?

    var body: some View {
        let count = files.count + made.count + (own.isEmpty ? 0 : 1)
        Group {
            if count == 0 {
                EmptyStage(title: String(localized: "No presentations yet", comment: "Empty state title"),
                           text: String(localized: "Write slides of your own for announcements and titles, or add a PowerPoint file or a PDF. They are shown as they were made, without PowerPoint on this Mac.", comment: "Empty state message"),
                           systemImage: "rectangle.on.rectangle") {
                    Button(String(localized: "Slide nou", comment: "Tooltip"), action: add).buttonStyle(.primary)
                    Button(String(localized: "Add PowerPoint or PDF…", comment: "Button")) { Notification.Name.postImport(.media) }.buttonStyle(.tile)
                }
                .background(Palette.stage)
            } else {
                ListAndStage { list } stage: { stage }
            }
        }
        // One was moved, or added: what comes next is in the order seen here. A
        // new slide opens at once, and the wall of them was gone before it knew.
        .onChange(of: own.map(\.id), initial: true) { old, all in cues.reorder(all, was: old) }
        .pageDetail(count == 0 ? "" : String(localized: "\(count) presentations", comment: "Under the title of the window"))
        .onLibraryAction(of: .customSlides) { action in
            switch action {
            case .newSlide: add()
            case .exportSlides: exportOpen()
            default: break
            }
        }
        // A slide can quote the translation this window shows.
        .onAppear { if let id = library.selectedBibleModule?.id { index.indexVerses(moduleID: id) } }
        .modifier(DeletesMedia(item: $fileToDelete))
        .modifier(MadeDeckDialogs(renamed: $renamed, toDelete: $toDelete))
    }

    // MARK: - The list

    private var list: some View {
        let shown = MediaLibrary.filter(files, kindRaw: "all", query: filter), words = searchTokens(filter)
        let shownMade = words.isEmpty ? made : made.filter { slide in let name = searchFold(slide.deckName); return words.allSatisfy(name.contains) }
        return ListColumn {
            HStack(spacing: 8) {
                FilterField(text: $filter, prompt: String(localized: "Filter presentations", comment: "Search field"))
                AddButton(title: String(localized: "New slide or file", comment: "Tooltip")) {
                    Button(String(localized: "Slide nou", comment: "Tooltip"), systemImage: "plus.rectangle", action: add)
                    Button(String(localized: "Add PowerPoint or PDF…", comment: "Button"), systemImage: "doc.richtext") { Notification.Name.postImport(.media) }
                    Divider()
                    Button(String(localized: "Import slides…", comment: "Menu"), systemImage: "square.and.arrow.down") { Notification.Name.postImport(.slides) }
                    Button(String(localized: "Export the slides…", comment: "Menu"), systemImage: "square.and.arrow.up", action: exportOpen)
                        .disabled(files.contains { $0.id == library.openDeck } || (own.isEmpty && !made.contains { $0.deckID == library.openDeck }))
                }
            }
        } rows: {
            ScrollView {
                LazyVStack(spacing: 1) {
                    Button { open(nil) } label: { OwnSlidesRow(slides: own, isOpen: library.openDeck == nil) }.buttonStyle(.plain)
                    if !made.isEmpty {
                        heading(String(localized: "Presentations", comment: "Sidebar item"), shownMade.count)
                        ForEach(shownMade) { slide in
                            if let deck = slide.deckID {
                                let whole = { SlideDecks.Deck(id: deck, name: slide.deckName, slides: SlideDecks.slides(of: deck, in: context)) }
                                Button { open(deck) } label: { MadeDeckRow(deck: deck, name: slide.deckName, isOpen: library.openDeck == deck) }.buttonStyle(.plain)
                                    .contextMenu { RowMenu(deck: whole, rename: { renamed = $0 }, delete: { toDelete = $0 }) }
                                    .draggedOntoServices { [.slides(whole())] }
                            }
                        }
                    }
                    if !files.isEmpty {
                        heading(String(localized: "Files", comment: "Settings tab"), shown.count)
                        ForEach(shown) { file in
                            Button { library.open(file) } label: { DeckRow(deck: file, isOpen: library.openDeck == file.id) }.buttonStyle(.plain)
                                .contextMenu { DeckMenu(deck: file) { fileToDelete = file } }
                                .draggedOntoServices { [.media(file)] }
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
    }

    private func heading(_ title: String, _ count: Int) -> some View {
        PanelHeading(title) { Text(verbatim: "\(count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.secondary).padding(.trailing, 6) }
            .padding(.horizontal, -8).padding(.top, 8)
    }

    // MARK: - The stage

    @ViewBuilder private var stage: some View {
        if let file = files.first(where: { $0.id == library.openDeck }) {
            DeckStage(deck: file) { fileToDelete = file }.id(file.id)
        } else if let deck = library.openDeck, made.contains(where: { $0.deckID == deck }) {
            MadeDeck(deck: deck).id(deck)
        } else {
            SlidesStage(slides: own, deck: nil, filter: $filter)
        }
    }

    private func open(_ deck: UUID?) { (library.openDeck, library.openSlide) = (deck, nil) }

    private func add() {
        let slide = SlideDecks.add(to: nil, after: own, in: context)
        (library.openDeck, library.openSlide) = (nil, slide.id)
    }

    /// The presentation that is open; else one's own slides.
    private func exportOpen() {
        if let open = library.openDeck, let name = made.first(where: { $0.deckID == open })?.deckName {
            let slides = SlideDecks.slides(of: open, in: context)
            SlideFile.save(slides, as: .init(id: open, name: name, slides: slides))
        } else {
            SlideFile.save(own)
        }
    }
}

/// Its slides are read when it opens, not with every row of the list.
private struct RowMenu: View {
    let deck: () -> SlideDecks.Deck
    let rename: (SlideDecks.Deck) -> Void
    let delete: (SlideDecks.Deck) -> Void

    var body: some View {
        let deck = deck()
        AddToServiceMenu { .slides(deck) }
        Divider()
        MadeDeckMenu(deck: deck, rename: { rename(deck) }, delete: { delete(deck) })
    }
}

private struct OwnSlidesRow: View {
    let slides: [PresentationSlide]
    let isOpen: Bool
    @Environment(Cues.self) private var cues

    var body: some View {
        let live: Int? = if case .slide(let id)? = cues.live { slides.firstIndex { $0.id == id } } else { nil }
        ListRow(systemImage: "text.below.photo", title: String(localized: "Own slides", comment: "Row — the slides written in the app"),
                detail: slides.isEmpty ? "" : String(localized: "\(slides.count) slides", comment: "Slide count"), isOpen: isOpen,
                livePlace: live.map { Cue.position($0, of: slides.count) })
    }
}

private struct MadeDeckRow: View {
    let deck: UUID
    let name: String
    let isOpen: Bool
    @Environment(Cues.self) private var cues
    @Environment(\.modelContext) private var context
    @State private var count = 0

    /// Its slides are read for the one that is on the screen, and the others are
    /// only counted: a list of thousands read all slides of every row it showed.
    private var live: Int? {
        guard case .slide(let id)? = cues.live, cues.deck(ofSlide: id) == deck else { return nil }
        return SlideDecks.slides(of: deck, in: context).firstIndex { $0.id == id }
    }

    var body: some View {
        ListRow(systemImage: "rectangle.stack", title: name, detail: count == 0 ? "" : String(localized: "\(count) slides", comment: "Slide count"), isOpen: isOpen,
                livePlace: live.map { Cue.position($0, of: count) })
            .truncationMode(.middle)
            .help(name)
            .task(id: deck) { read() }
            .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in read() }
    }

    private func read() { count = SlideDecks.count(of: deck, in: context) }
}

private struct DeckRow: View {
    let deck: MediaItem
    let isOpen: Bool
    @Environment(Cues.self) private var cues
    @State private var contents = DocumentPages.Contents()

    var body: some View {
        let live: Int? = if case .media(deck.id, let page)? = cues.live { page } else { nil }
        ListRow(systemImage: contents.isPresentation ? "rectangle.on.rectangle" : "doc.richtext", title: deck.title, detail: [deck.kindName, contents.count].filter { !$0.isEmpty }.joined(separator: " · "), isOpen: isOpen,
                livePlace: live.map(contents.title))
            // The end of a name is what tells the files of two Sundays apart.
            .truncationMode(.middle)
            .help(deck.name)
            .task(id: deck.id) { if let url = deck.resolvedURL { contents = await DocumentPages.contents(ofFileAt: url) } }
    }
}

/// A PowerPoint file can become slides of this app, or a song.
private struct DeckMenu: View {
    let deck: MediaItem
    let delete: () -> Void

    var body: some View {
        if DocumentPages.isPresentation(URL(filePath: deck.filePath)) {
            Button(String(localized: "Make slides of it…", comment: "Menu — of a PowerPoint file: slides that can be changed in this app"), systemImage: "rectangle.stack.badge.plus") { make(.slides) }
            Button(String(localized: "Make a song of it…", comment: "Menu — of a PowerPoint file"), systemImage: "music.note") { make(.song) }
            Divider()
        }
        MediaMenu(item: deck, delete: delete)
    }

    private func make(_ kind: ImportKind) {
        if let file = deck.resolvedURL { Notification.Name.postImport(kind, of: [file]) } else { MediaPresenter.reportUnavailable(deck) }
    }
}

// MARK: - A PDF or a PowerPoint file

struct DeckStage: View {
    let deck: MediaItem
    let delete: () -> Void
    @Environment(Cues.self) private var cues
    @Environment(\.isOpenedFile) private var isOpenedFile
    @State private var contents = DocumentPages.Contents()
    @State private var isRead = false
    @State private var isFraming = false

    private func place(_ source: CueSource?) -> WallPlace<Int>? {
        if case .media(deck.id, let page)? = source, let sheet = contents.sheet(of: page) { WallPlace(part: 0, slide: sheet) } else { nil }
    }

    var body: some View {
        Stage { EmptyView() } content: { width in
            SlideWall(parts: [WholePage()], width: width, count: { _ in contents.sheets.count }, live: place(cues.live), next: place(cues.next)) { _ in header } card: { _, sheet in
                DeckCard(deck: deck, contents: contents, sheet: sheet)
            }
        }
        .task(id: deck.id) {
            guard let url = deck.resolvedURL else { return }
            contents = await DocumentPages.contents(ofFileAt: url)
            isRead = true
            guard !Task.isCancelled, contents.pageCount > 0 else { return }
            cues.offer(.media(deck.id, page: 0), among: [deck.id])
            DocumentPages.prepare(url: url, page: 0)
        }
        .overlay {
            if isRead, contents.sheets.isEmpty {
                EmptyStage(title: String(localized: "This file cannot be read", comment: "Empty state title — a presentation"),
                           text: String(localized: "It is damaged, or protected with a password. Open it in the program it was made with and save it again.", comment: "Empty state message"), systemImage: "exclamationmark.triangle")
            } else if deck.resolvedURL == nil {
                EmptyStage(title: String(localized: "The file is not there", comment: "Empty state title — a PDF that was moved"),
                           text: String(localized: "It was moved or deleted: \(deck.filePath)", comment: "Empty state message"), systemImage: "questionmark.folder")
            }
        }
    }

    private var header: some View {
        StageHeader(title: deck.title) {
            FactLine(deck.kindName, contents.count)
            if let gaps = contents.gaps { Label(gaps, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.warning).help(gaps) }
        } actions: {
            if let url = deck.resolvedURL {
                Button(String(localized: "Zoom", comment: "Setting — of a picture in its box")) { isFraming = true }
                    .popover(isPresented: $isFraming, arrowEdge: .bottom) {
                        VStack(spacing: 14) {
                            FramingPicture(url: url, slide: .init(deck, picture: deck.picture(page: 0))).frame(width: 460)
                            FramingControls(url: url)
                        }
                        .padding(18).frame(width: 496)
                    }
            }
            if !isOpenedFile { MoreMenu { DeckMenu(deck: deck, delete: delete) } }
        } tile: {
            AddToServiceButton { .media(deck) }
        }
    }
}

/// A slide with all its lines. The clicks that bring them are said under it, and
/// a page of its own is each only for Show and Back.
private struct DeckCard: View {
    let deck: MediaItem
    let contents: DocumentPages.Contents
    let sheet: Int
    @Environment(Cues.self) private var cues

    private func isHere(_ source: CueSource?) -> Bool { if case .media(deck.id, let page)? = source { contents.sheets[sheet].pages.contains(page) } else { false } }

    var body: some View {
        // The file was read again and has fewer.
        if contents.sheets.indices.contains(sheet) {
            let own = contents.sheets[sheet], first = CueSource.media(deck.id, page: own.pages.lowerBound)
            CueCard(cue: Cue(source: first, key: "media", values: .init(deck, picture: deck.picture(page: own.pages.upperBound - 1)), title: contents.title(of: own.pages.lowerBound),
                             position: own.clicks > 0 ? String(localized: "\(own.clicks) clicks", comment: "A slide of a PowerPoint file — how many times Show brings another line") : ""),
                    row: [deck.id], known: isHere(cues.live) ? .live : isHere(cues.next) ? .next : .idle)
                .contextMenu { CueMenu(source: first, row: [deck.id]) }
                .overlay(alignment: .topTrailing) {
                    if !own.notes.isEmpty {
                        Image(systemName: "text.bubble.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.55), in: .circle).padding(8)
                            .help(own.notes)
                            .accessibilityLabel(String(localized: "Notes", comment: "Form label"))
                    }
                }
        }
    }
}

extension DocumentPages.Contents {
    /// "12 pages", "12 slides".
    fileprivate var count: String {
        guard !sheets.isEmpty else { return "" }
        return isPresentation ? String(localized: "\(sheets.count) slides", comment: "Slide count") : String(localized: "\(sheets.count) pagini", comment: "Pages of a PDF")
    }

    /// What will not look as it does in PowerPoint.
    fileprivate var gaps: String? {
        var out: [String] = []
        if !missingFonts.isEmpty { out.append(String(localized: "Fonts not on this Mac: \(missingFonts.formatted(.list(type: .and)))", comment: "Under the name of a presentation — others stand in for them")) }
        let names = DeckGap.allCases.filter(leftOut.contains).map { gap in
            switch gap {
            case .charts: String(localized: "charts", comment: "In a list — what is not shown of a presentation")
            case .films: String(localized: "videos", comment: "In a list — what is not shown of a presentation")
            case .sounds: String(localized: "sounds", comment: "In a list — what is not shown of a presentation")
            case .drawings: String(localized: "Windows drawings", comment: "In a list — what is not shown of a presentation: EMF and WMF pictures")
            }
        }
        if !names.isEmpty { out.append(String(localized: "Not shown: \(names.formatted(.list(type: .and)))", comment: "Under the name of a presentation")) }
        return out.isEmpty ? nil : out.joined(separator: "  ·  ")
    }
}
