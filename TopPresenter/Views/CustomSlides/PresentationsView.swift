//
//  PresentationsView.swift
//  TopPresenter
//
//  One's own slides and the PDFs, each as the slides the output will show.
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct PresentationsView: View {
    @Environment(\.modelContext) private var context
    @Environment(SearchIndex.self) private var index
    @Environment(LibraryManager.self) private var library
    @Query(sort: \PresentationSlide.order) private var slides: [PresentationSlide]
    @Query(sort: \MediaItem.importDate, order: .reverse) private var media: [MediaItem]

    @State private var filter = ""
    @State private var toDelete: PresentationSlide?
    @State private var deckToDelete: MediaItem?

    private var decks: [MediaItem] { media.filter { $0.mediaType == MediaKind.document.rawValue } }

    var body: some View {
        let decks = decks
        Group {
            if slides.isEmpty, decks.isEmpty {
                EmptyStage(title: String(localized: "No presentations yet", comment: "Empty state title"),
                           text: String(localized: "Write slides of your own for announcements and titles, or add a PDF. Keynote, PowerPoint and Google Slides export to PDF.", comment: "Empty state message"),
                           systemImage: "rectangle.on.rectangle") {
                    Button(String(localized: "Slide nou", comment: "Tooltip"), action: add).buttonStyle(.primary)
                    Button(String(localized: "Add a PDF…", comment: "Button")) { Notification.Name.postImport(.media) }.buttonStyle(.tile)
                }
                .background(Palette.stage)
            } else {
                ListAndStage { list(decks) } stage: { stage(decks) }
            }
        }
        .pageDetail(decks.isEmpty && slides.isEmpty ? "" : String(localized: "\(decks.count + (slides.isEmpty ? 0 : 1)) presentations", comment: "Under the title of the window"))
        .onLibraryAction(of: .customSlides) { action in
            switch action {
            case .newSlide: add()
            case .exportSlides: SlideFile.save(slides)
            default: break
            }
        }
        // A slide can quote the translation this window shows.
        .onAppear { if let id = library.selectedBibleModule?.id { index.indexVerses(moduleID: id) } }
        .confirmDestructive(String(localized: "Delete Slide", comment: "Alert title"), item: $toDelete, name: { $0.displayTitle }, perform: delete)
        .modifier(DeletesMedia(item: $deckToDelete))
    }

    // MARK: - The list

    private func list(_ decks: [MediaItem]) -> some View {
        let shown = MediaLibrary.filter(decks, kindRaw: "all", query: filter)
        return ListColumn {
            HStack(spacing: 8) {
                FilterField(text: $filter, prompt: String(localized: "Filter presentations", comment: "Search field"))
                AddButton(title: String(localized: "New slide or file", comment: "Tooltip")) {
                    Button(String(localized: "Slide nou", comment: "Tooltip"), systemImage: "plus.rectangle", action: add)
                    Button(String(localized: "Add a PDF…", comment: "Button"), systemImage: "doc.richtext") { Notification.Name.postImport(.media) }
                    Divider()
                    Button(String(localized: "Import slides…", comment: "Menu"), systemImage: "square.and.arrow.down") { Notification.Name.postImport(.slides) }
                    Button(String(localized: "Export the slides…", comment: "Menu"), systemImage: "square.and.arrow.up") { SlideFile.save(slides) }.disabled(slides.isEmpty)
                }
            }
        } rows: {
            ScrollView {
                LazyVStack(spacing: 1) {
                    Button { library.openDeck = nil; library.openSlide = nil } label: { OwnSlidesRow(slides: slides, isOpen: library.openDeck == nil) }.buttonStyle(.plain)
                    if !decks.isEmpty {
                        PanelHeading(String(localized: "Files", comment: "Settings tab")) { Text(verbatim: "\(shown.count)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.secondary).padding(.trailing, 6) }
                            .padding(.horizontal, -8).padding(.top, 8)
                    }
                    ForEach(shown) { deck in
                        Button { library.open(deck) } label: { DeckRow(deck: deck, isOpen: library.openDeck == deck.id) }.buttonStyle(.plain)
                            .contextMenu { DeckMenu(deck: deck) { deckToDelete = deck } }
                            .draggedOntoServices { [.media(deck)] }
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 12)
            }
        }
    }

    // MARK: - The stage

    @ViewBuilder private func stage(_ decks: [MediaItem]) -> some View {
        if let deck = decks.first(where: { $0.id == library.openDeck }) {
            DeckStage(deck: deck) { deckToDelete = deck }.id(deck.id)
        } else if let slide = slides.first(where: { $0.id == library.openSlide }) {
            SlidePage(slide: slide, among: slides, delete: { toDelete = slide }).id(slide.id)
        } else {
            OwnSlides(slides: slides, filter: $filter, add: add, delete: { toDelete = $0 })
        }
    }

    private func add() {
        // After the highest order, not the count: deletes leave gaps.
        let slide = PresentationSlide(title: "", content: "", slideType: "text", order: (slides.map(\.order).max() ?? -1) + 1)
        context.insert(slide)
        context.saveOrReport()
        library.openDeck = nil
        library.openSlide = slide.id
    }

    private func delete(_ slide: PresentationSlide) {
        if library.openSlide == slide.id { library.openSlide = nil }
        context.delete(slide)
        context.saveOrReport()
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

private struct DeckRow: View {
    let deck: MediaItem
    let isOpen: Bool
    @Environment(Cues.self) private var cues
    @State private var pages = 0

    var body: some View {
        let live: Int? = if case .media(deck.id, let page)? = cues.live { page } else { nil }
        ListRow(systemImage: "doc.richtext", title: deck.name, detail: pages > 0 ? "PDF · " + String(localized: "\(pages) pagini", comment: "Pages of a PDF") : "PDF", isOpen: isOpen,
                livePlace: live.map { String(localized: "Page \($0 + 1)", comment: "A page of a PDF") })
            // The end of a name is what tells the files of two Sundays apart.
            .truncationMode(.middle)
            .help(deck.name)
            .task(id: deck.id) { if let url = deck.resolvedURL { pages = await PDFPageRenderer.pages(of: url) } }
    }
}

private struct DeckMenu: View {
    let deck: MediaItem
    let delete: () -> Void
    var body: some View { MediaMenu(item: deck, delete: delete) }
}

// MARK: - One's own slides

private struct OwnSlides: View {
    let slides: [PresentationSlide]
    @Binding var filter: String
    let add: () -> Void
    let delete: (PresentationSlide) -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @AppStorage("customSlidesOnlyDynamic") private var onlyDynamic = false

    var body: some View {
        let found = CustomSlideLibrary.filter(slides, query: filter), shown = onlyDynamic ? found.filter { $0.tokenCount > 0 } : found
        let row = shown.map(\.id)
        Stage { EmptyView() } content: { width in
            if shown.isEmpty {
                VStack(spacing: 0) {
                    header
                    if slides.isEmpty {
                        EmptyStage(title: String(localized: "No slides of your own yet", comment: "Empty state title"),
                                   text: String(localized: "For announcements, titles and any other words. A slide can fill in verses, songs, the date or news by itself.", comment: "Empty state message"), systemImage: "text.below.photo") {
                            Button(String(localized: "Slide nou", comment: "Tooltip"), action: add).buttonStyle(.tile)
                        }
                    } else {
                        NothingFound { onlyDynamic = false; filter = "" }.padding(.top, 24)
                    }
                }
            } else {
                SlideWall(parts: [WholePage()], width: width, count: { _ in shown.count }, live: place(cues.live, row), next: place(cues.next, row)) { _ in header } card: { _, index in
                    OwnSlideCard(slide: shown[index], index: index, row: row, move: { step in shown.indices.contains(index + step) ? { move(shown[index], past: shown[index + step], by: step) } : nil }, delete: { delete(shown[index]) }).id(row[index])
                }
            }
        }
        .onChange(of: row.first, initial: true) { if let first = row.first { cues.offer(.slide(first), among: row) } }
        // One was moved, or added: what comes next is in the order seen here.
        .onChange(of: slides.map(\.id), initial: true) { old, all in cues.reorder(all, was: old) }
    }

    private var header: some View {
        StageHeader(title: String(localized: "Own slides", comment: "Row — the slides written in the app")) {
            if !slides.isEmpty { FactLine(String(localized: "\(slides.count) slides", comment: "Slide count")) }
        } actions: {
            let dynamic = slides.count { $0.tokenCount > 0 }
            if dynamic > 0 { FilterChip(title: String(localized: "With live data", comment: "Filter — slides that fill in verses, dates, news"), systemImage: "bolt.fill", count: dynamic, isOn: onlyDynamic) { onlyDynamic.toggle() } }
        } tile: {
            // Without one the button is in the middle of the page.
            if !slides.isEmpty { Button { add() } label: { Label(String(localized: "Slide nou", comment: "Tooltip"), systemImage: "plus") }.buttonStyle(.smallTile) }
        }
    }

    private func place(_ source: CueSource?, _ row: [UUID]) -> WallPlace<Int>? {
        guard case .slide(let id)? = source, let slide = row.firstIndex(of: id) else { return nil }
        return WallPlace(part: 0, slide: slide)
    }

    /// Past the one that is seen beside it. With a filter on, others stand
    /// between the two.
    private func move(_ slide: PresentationSlide, past other: PresentationSlide, by step: Int) {
        var order = slides.filter { $0.id != slide.id }
        guard let place = order.firstIndex(where: { $0.id == other.id }) else { return }
        order.insert(slide, at: step > 0 ? place + 1 : place)
        for (place, slide) in order.enumerated() where slide.order != place { slide.order = place }
        slide.modelContext?.saveOrReport()
    }
}

private struct OwnSlideCard: View {
    let slide: PresentationSlide
    let index: Int
    let row: [UUID]
    /// nil: it is the first or the last.
    let move: (Int) -> (() -> Void)?
    let delete: () -> Void
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @State private var isHovered = false

    var body: some View {
        let source = CueSource.slide(slide.id), edit = String(localized: "Editează", comment: "Edit button")
        // Read in its own place: the wall says which stand beside each other.
        let words = cues.words(of: slide)
        CueCard(cue: Cue(source: source, key: "text", values: .init(mainText: words.content, reference: words.title, subtitle: words.subtitle), title: slide.displayTitle, position: "\(index + 1)"), row: row)
            .overlay(alignment: .topTrailing) { if isHovered { CardButton(title: edit, systemImage: "pencil") { library.openSlide = slide.id } } }
            .overlay(alignment: .topLeading) {
                if slide.tokenCount > 0 {
                    Image(systemName: "bolt.fill").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.55), in: .circle).padding(8)
                        .help(String(localized: "Fills in \(slide.tokenCount) things by itself", comment: "Tooltip — a slide with live data"))
                }
            }
            .onHover { isHovered = $0 }
            .draggedOntoServices { [.text(title: slide.title, content: slide.content, subtitle: slide.subtitle)] }
            .contextMenu {
                Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { cues.choose(source, among: row) }
                Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") { cues.show(source, among: row) }
                ShowOnScreen { source } row: { row }
                Button(edit, systemImage: "pencil") { library.openSlide = slide.id }
                AddToServiceMenu { .text(title: slide.title, content: slide.content, subtitle: slide.subtitle) }
                Divider()
                Button(String(localized: "Move to the left", comment: "Menu — a slide among the others"), systemImage: "arrow.left") { move(-1)?() }.disabled(move(-1) == nil)
                Button(String(localized: "Move to the right", comment: "Menu — a slide among the others"), systemImage: "arrow.right") { move(1)?() }.disabled(move(1) == nil)
                Divider()
                Button(String(localized: "Export slide…", comment: "Context menu"), systemImage: "square.and.arrow.up") { SlideFile.save([slide]) }
                Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive, action: delete)
            }
    }
}

// MARK: - A PDF

private struct DeckStage: View {
    let deck: MediaItem
    let delete: () -> Void
    @Environment(Cues.self) private var cues
    @State private var pages = 0
    @State private var isFraming = false

    private func place(_ source: CueSource?) -> WallPlace<Int>? {
        if case .media(deck.id, let page)? = source { WallPlace(part: 0, slide: page) } else { nil }
    }

    var body: some View {
        Stage { EmptyView() } content: { width in
            SlideWall(parts: [WholePage()], width: width, count: { _ in pages }, live: place(cues.live), next: place(cues.next)) { _ in header } card: { _, page in
                CueCard(cue: Cue(.media(deck.id, page: page), deck, page: page, pages: max(pages, 2)), caption: String(localized: "Page \(page + 1)", comment: "Caption — of a PDF"), row: [deck.id])
            }
        }
        .task(id: deck.id) {
            pages = cues.runner.pageCount(of: deck)
            if pages > 0 { cues.offer(.media(deck.id, page: 0), among: [deck.id]) }
        }
        .overlay {
            if deck.resolvedURL == nil {
                EmptyStage(title: String(localized: "The file is not there", comment: "Empty state title — a PDF that was moved"),
                           text: String(localized: "It was moved or deleted: \(deck.filePath)", comment: "Empty state message"), systemImage: "questionmark.folder")
            }
        }
    }

    private var header: some View {
        StageHeader(title: deck.name) {
            FactLine("PDF", String(localized: "\(pages) pagini", comment: "Pages of a PDF"))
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
            MoreMenu { MediaMenu(item: deck, delete: delete) }
        } tile: {
            AddToServiceButton { .media(deck) }
        }
    }
}

// MARK: - A slide being written

private struct SlidePage: View {
    @Bindable var slide: PresentationSlide
    let among: [PresentationSlide]
    let delete: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @State private var cursor: TextSelection?

    private var place: Int { among.firstIndex { $0.id == slide.id } ?? 0 }
    private var source: CueSource { .slide(slide.id) }

    var body: some View {
        Stage { header } content: { width in
            ScrollView {
                let layout = width >= 760 ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                layout {
                    fields.frame(maxWidth: .infinity)
                    picture.frame(maxWidth: width >= 760 ? 420 : .infinity)
                }
                .padding(24)
            }
        }
        .task(id: [slide.title, slide.subtitle, slide.content]) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { save() }
        }
        .onDisappear(perform: save)
    }

    private var header: some View {
        StageHeader(title: slide.displayTitle) {
            BackButton(title: String(localized: "Own slides", comment: "Row — the slides written in the app")) { library.openSlide = nil }
            FactLine(Cue.position(place, of: among.count)).padding(.leading, 8)
        } actions: {
            NeighbourButtons(canGoBack: place > 0, canGoOn: place + 1 < among.count) { library.openSlide = among[place + $0].id }
            MoreMenu {
                Button(String(localized: "Export slide…", comment: "Context menu"), systemImage: "square.and.arrow.up") { SlideFile.save([slide]) }
                Divider()
                Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive, action: delete)
            }
        } tile: {
            HStack(spacing: 8) {
                Button(String(localized: "Make it next", comment: "Menu — the first slide of an item")) { save(); cues.choose(source, among: among.map(\.id)) }
                    .buttonStyle(.smallTile).disabled(cues.next == source)
                AddToServiceButton { .text(title: slide.title, content: slide.content, subtitle: slide.subtitle) }
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 16) {
            field(String(localized: "Title", comment: "Text field"), $slide.title)
            field(String(localized: "Subtitle", comment: "Text field"), $slide.subtitle)
            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Text", comment: "Label — the words of a slide")).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
                TextEditor(text: $slide.content, selection: $cursor)
                    .font(.system(size: 15)).scrollContentBackground(.hidden)
                    .padding(8).frame(minHeight: 180)
                    .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.hairline) }
                SlideTokenToolbar(insert: insert)
            }
        }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
            TextField(title, text: text).textFieldStyle(.plain).font(.system(size: 15)).padding(.horizontal, 10).frame(height: 34)
                .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.hairline) }
        }
    }

    /// As the output will draw it, with its live data.
    private var picture: some View {
        let words = cues.words(of: slide)
        return VStack(alignment: .leading, spacing: 8) {
            SlideCard(title: String(localized: "On the screen it looks like this", comment: "Caption — preview of a slide"), state: cues.live == source ? .live : cues.next == source ? .next : .idle) {
                SlidePicture(key: "text", slide: .init(mainText: words.content, reference: words.title, subtitle: words.subtitle))
            }
            if slide.tokenCount > 0 {
                Text(String(localized: "The live data is read again each time the slide is shown.", comment: "Editor hint")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
    }

    /// Where it is on the screen, the new words wait for the next Show.
    private func save() {
        guard context.hasChanges else { return }
        context.saveOrReport()
        cues.wordsChanged(of: slide)
    }

    /// Where the cursor is; at the end without one.
    private func insert(_ token: String) {
        if case .selection(let range)? = cursor?.indices, range.upperBound <= slide.content.endIndex {
            slide.content.replaceSubrange(range, with: token)
        } else {
            slide.content += (slide.content.isEmpty || slide.content.last?.isWhitespace == true ? "" : " ") + token
        }
        cursor = nil
    }
}

// MARK: - As a file

enum SlideFile {
    static func save(_ slides: [PresentationSlide]) {
        guard !slides.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: TopPresenterFormat.slides.fileExtension) ?? .json]
        panel.nameFieldStringValue = ExportNaming.filename(slides.count == 1 ? slides[0].displayTitle : String(localized: "Slides", comment: "Default deck name"), format: .slides)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SlideDeckArchiveService.export(slides).write(to: url, options: .atomic)
            AppNotices.shared.done(String(localized: "Slides exported", comment: "Notice"), url.lastPathComponent)
        } catch {
            AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
        }
    }
}

extension PresentationSlide {
    var displayTitle: String {
        if !title.isEmpty { return title }
        return content.split(separator: "\n").first.map(String.init) ?? String(localized: "Untitled", comment: "Placeholder")
    }

    /// The live data it quotes: what makes a slide dynamic.
    var tokenCount: Int { SlideTemplate.tokenCount(title) + SlideTemplate.tokenCount(subtitle) + SlideTemplate.tokenCount(content) }
}
