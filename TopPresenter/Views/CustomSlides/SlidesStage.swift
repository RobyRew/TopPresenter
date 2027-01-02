//
//  SlidesStage.swift
//  TopPresenter
//
//  The slides written here, or those of a presentation made of slides, beside
//  each other; and the one that is open to be changed.
//

import SwiftData
import SwiftUI

/// A presentation made of slides. It reads its own: the list has only the first
/// one of each.
struct MadeDeck: View {
    let deck: UUID
    @Query private var slides: [PresentationSlide]
    @Environment(Cues.self) private var cues

    init(deck: UUID) {
        self.deck = deck
        let wanted: UUID? = deck
        _slides = Query(filter: #Predicate<PresentationSlide> { $0.deckID == wanted }, sort: \.order)
    }

    var body: some View {
        SlidesStage(slides: slides, deck: .init(id: deck, name: slides.first?.deckName ?? "", slides: slides), filter: .constant(""))
            .onChange(of: slides.map(\.id), initial: true) { old, all in cues.reorder(all, was: old) }
    }
}

struct SlidesStage: View {
    let slides: [PresentationSlide]
    /// nil: one's own slides.
    let deck: SlideDecks.Deck?
    /// What is looked for in the list beside it, where one's own slides are.
    @Binding var filter: String

    @Environment(\.modelContext) private var context
    @Environment(LibraryManager.self) private var library
    @State private var toDelete: PresentationSlide?

    var body: some View {
        Group {
            if let slide = slides.first(where: { $0.id == library.openSlide }) {
                SlidePage(slide: slide, among: slides, deck: deck) { toDelete = slide }.id(slide.id)
            } else {
                SlidesWall(slides: slides, deck: deck, filter: $filter, add: add) { toDelete = $0 }
            }
        }
        .confirmDestructive(String(localized: "Delete Slide", comment: "Alert title"), item: $toDelete, name: { $0.displayTitle }) { slide in
            if library.openSlide == slide.id { library.openSlide = nil }
            if deck != nil, slides.count == 1 { library.openDeck = nil }
            SlideDecks.delete(slide, among: slides)
        }
    }

    private func add() { library.openSlide = SlideDecks.add(to: deck, after: slides, in: context).id }
}

private struct SlidesWall: View {
    let slides: [PresentationSlide]
    let deck: SlideDecks.Deck?
    @Binding var filter: String
    let add: () -> Void
    let delete: (PresentationSlide) -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @AppStorage("customSlidesOnlyDynamic") private var onlyDynamic = false
    @State private var renamed: SlideDecks.Deck?
    @State private var toDelete: SlideDecks.Deck?

    var body: some View {
        let found = CustomSlideLibrary.filter(slides, query: filter), shown = onlyDynamic && deck == nil ? found.filter { $0.tokenCount > 0 } : found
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
                    OneSlideCard(slide: shown[index], index: index, row: row, among: slides, move: { step in shown.indices.contains(index + step) ? { move(shown[index], past: shown[index + step], by: step) } : nil }, delete: { delete(shown[index]) }).id(row[index])
                }
            }
        }
        .onChange(of: row.first, initial: true) { if let first = row.first { cues.offer(.slide(first), among: row) } }
        .modifier(MadeDeckDialogs(renamed: $renamed, toDelete: $toDelete))
    }

    private var header: some View {
        StageHeader(title: deck?.name ?? String(localized: "Own slides", comment: "Row — the slides written in the app")) {
            if !slides.isEmpty { FactLine(String(localized: "\(slides.count) slides", comment: "Slide count")) }
        } actions: {
            if let deck {
                MoreMenu { MadeDeckMenu(deck: deck, rename: { renamed = deck }, delete: { toDelete = deck }) }
            } else {
                let dynamic = slides.count { $0.tokenCount > 0 }
                if dynamic > 0 { FilterChip(title: String(localized: "With live data", comment: "Filter — slides that fill in verses, dates, news"), systemImage: "bolt.fill", count: dynamic, isOn: onlyDynamic) { onlyDynamic.toggle() } }
            }
        } tile: {
            HStack(spacing: 8) {
                // Without one the button is in the middle of the page.
                if !slides.isEmpty { Button { add() } label: { Label(String(localized: "Slide nou", comment: "Tooltip"), systemImage: "plus") }.buttonStyle(.smallTile) }
                if let deck { AddToServiceButton { .slides(deck) } }
            }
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
        SlideDecks.number(order)
        slide.modelContext?.saveOrReport()
        if deck != nil { Notification.Name.postLibraryChange(.slides) }
    }
}

/// What can be done with a presentation made of slides: at its head, and with a
/// right click in the list.
struct MadeDeckMenu: View {
    let deck: SlideDecks.Deck
    let rename: () -> Void
    let delete: () -> Void
    @Environment(Cues.self) private var cues

    var body: some View {
        let dressed = deck.slides.filter { $0.designData != nil }
        Button(String(localized: "Rename…", comment: "Menu"), systemImage: "pencil", action: rename)
        if !dressed.isEmpty {
            Toggle(String(localized: "With the look of the file", comment: "Menu — slides made from a PowerPoint file; off, they have the look of the app"),
                   isOn: Binding(get: { dressed.allSatisfy(\.wearsDesign) }, set: { isOn in
                       for slide in dressed { slide.wearsDesign = isOn }
                       dressed[0].modelContext?.saveOrReport()
                       for slide in dressed { cues.wordsChanged(of: slide) }
                   }))
        }
        Divider()
        Button(String(localized: "Export the slides…", comment: "Menu"), systemImage: "square.and.arrow.up") { SlideFile.save(deck.slides, as: deck) }
        Divider()
        Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive, action: delete)
    }
}

/// The questions that come with it.
struct MadeDeckDialogs: ViewModifier {
    @Binding var renamed: SlideDecks.Deck?
    @Binding var toDelete: SlideDecks.Deck?
    @Environment(LibraryManager.self) private var library
    /// nil: as it is called.
    @State private var typed: String?

    func body(content: Content) -> some View {
        content
            .alert(String(localized: "Name of the presentation", comment: "Dialog title"),
                   isPresented: Binding(get: { renamed != nil }, set: { if !$0 { (renamed, typed) = (nil, nil) } }), presenting: renamed) { deck in
                TextField(String(localized: "Name", comment: "Field"), text: Binding(get: { typed ?? deck.name }, set: { typed = $0 }))
                Button(String(localized: "Save", comment: "Button")) { SlideDecks.rename(deck, to: typed ?? deck.name) }
                Button(String(localized: "Cancel", comment: "Button"), role: .cancel) {}
            }
            .confirmDestructive(String(localized: "Delete the presentation?", comment: "Dialog title"), item: $toDelete, name: \.name) { deck in
                if library.openDeck == deck.id { library.openDeck = nil }
                SlideDecks.delete(deck)
            }
    }
}

private struct OneSlideCard: View {
    let slide: PresentationSlide
    let index: Int
    let row: [UUID]
    let among: [PresentationSlide]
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
        CueCard(cue: Cue(source: source, key: "text", values: .init(words, slide.extras), title: cues.title(of: slide), position: "\(index + 1)"), row: row)
            .overlay(alignment: .topTrailing) { if isHovered { CardButton(title: edit, systemImage: "pencil") { library.openSlide = slide.id } } }
            .overlay(alignment: .topLeading) {
                HStack(spacing: 4) {
                    if slide.tokenCount > 0 { sign("bolt.fill", String(localized: "Fills in \(slide.tokenCount) things by itself", comment: "Tooltip — a slide with live data")) }
                    if !slide.notes.isEmpty { sign("text.bubble.fill", slide.notes) }
                }
                .padding(8)
            }
            .onHover { isHovered = $0 }
            .draggedOntoServices { [draft] }
            .contextMenu {
                CueMenu(source: source, row: row)
                Button(edit, systemImage: "pencil") { library.openSlide = slide.id }
                AddToServiceMenu { draft }
                Divider()
                Button(String(localized: "Move to the left", comment: "Menu — a slide among the others"), systemImage: "arrow.left") { move(-1)?() }.disabled(move(-1) == nil)
                Button(String(localized: "Move to the right", comment: "Menu — a slide among the others"), systemImage: "arrow.right") { move(1)?() }.disabled(move(1) == nil)
                Button(String(localized: "Duplicate", comment: "Menu — a slide"), systemImage: "plus.square.on.square") { SlideDecks.duplicate(slide, among: among) }
                Divider()
                Button(String(localized: "Export slide…", comment: "Context menu"), systemImage: "square.and.arrow.up") { SlideFile.save([slide]) }
                Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive, action: delete)
            }
    }

    private var draft: SessionItemDraft { .text(title: slide.title, content: slide.content, subtitle: slide.subtitle, slide: slide.id) }

    private func sign(_ image: String, _ help: String) -> some View {
        Image(systemName: image).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).frame(width: 22, height: 22).background(.black.opacity(0.55), in: .circle).help(help)
    }
}
