//
//  SlideDecks.swift
//  TopPresenter
//
//  Presentations made of slides of this app: from a PowerPoint file, or from
//  somebody else's library. Their slides are `PresentationSlide`s like those
//  written here, held together by the id of the presentation.
//

import CoreGraphics
import Foundation
import SwiftData

enum SlideDecks {
    /// One of them, as the lists show it.
    struct Deck: Identifiable {
        let id: UUID
        let name: String
        /// In their order.
        let slides: [PresentationSlide]
    }

    static func all(in slides: [PresentationSlide]) -> [Deck] {
        var decks: [UUID: [PresentationSlide]] = [:]
        for slide in slides { if let deck = slide.deckID { decks[deck, default: []].append(slide) } }
        return decks.map { id, slides in
            let slides = slides.sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
            return Deck(id: id, name: slides[0].deckName, slides: slides)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Asked for with every slide of a service that is drawn: what was found is
    /// remembered by its row in the store until the library changes.
    static func slides(of deck: UUID, in context: ModelContext) -> [PresentationSlide] {
        _ = reset
        if let known = known[deck], known.context == ObjectIdentifier(context) {
            let slides = known.rows.compactMap { context.registeredModel(for: $0) as PresentationSlide? }.filter { $0.modelContext != nil && !$0.isDeleted }
            if slides.count == known.rows.count { return slides.sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) } }
        }
        let wanted: UUID? = deck
        let found = (try? context.fetch(FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.deckID == wanted }))) ?? []
        // Rows of a store that was not saved yet have no lasting name.
        if !found.isEmpty, !context.hasChanges { known[deck] = (ObjectIdentifier(context), found.map(\.persistentModelID)) } else { known[deck] = nil }
        return found.sorted { ($0.order, $0.id.uuidString) < ($1.order, $1.id.uuidString) }
    }

    static func count(of deck: UUID, in context: ModelContext) -> Int {
        let wanted: UUID? = deck
        return (try? context.fetchCount(FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.deckID == wanted }))) ?? 0
    }

    /// An index is not a change of the schema to SwiftData: a library of before
    /// these were declared never got them, and every question for the slides of
    /// one presentation read the slides of all. By the names SwiftData gives.
    nonisolated static func addIndexes(to store: URL) {
        guard let store = try? SQLiteDatabase(url: store, readOnly: false) else { return }
        try? store.execute("create index if not exists Z_PresentationSlide_SwiftDataIndexOnBinarydeckIDorder on ZPRESENTATIONSLIDE (ZDECKID collate binary asc, ZORDER collate binary asc)")
        try? store.execute("create index if not exists Z_PresentationSlide_SwiftDataIndexOnBinarydeckSource on ZPRESENTATIONSLIDE (ZDECKSOURCE collate binary asc)")
    }

    private static var known: [UUID: (context: ObjectIdentifier, rows: [PersistentIdentifier])] = [:]
    private static let reset: NSObjectProtocol = NotificationCenter.default.addObserver(forName: .libraryDidChange, object: nil, queue: .main) { note in
        let kinds = note.userInfo?[Notification.Name.changedKindsKey] as? [String]
        if kinds?.contains(ImportKind.slides.rawValue) ?? true { MainActor.assumeIsolated { known = [:] } }
    }

    /// One that a service of another library names: by its id, else by its name.
    static func find(_ id: UUID?, named name: String, in context: ModelContext) -> [PresentationSlide] {
        if let id {
            let slides = slides(of: id, in: context)
            if !slides.isEmpty { return slides }
        }
        guard !name.isEmpty, let other = first(#Predicate { $0.deckName == name && $0.deckID != nil }, in: context)?.deckID else { return [] }
        return slides(of: other, in: context)
    }

    // MARK: - Into the library

    enum Outcome: Equatable { case imported, replaced, skipped }

    struct Result {
        var deck: UUID
        var name: String
        var outcome: Outcome
        var slides: [PresentationSlide]
        var leftOut: Set<DeckGap> = []
        /// The one it was in the library it comes from.
        var origin: UUID?
    }

    /// What a slide is made of, wherever it comes from.
    struct Page {
        var title = "", subtitle = "", content = "", type = "text", notes = ""
        var design: Data?
        var wearsDesign = true
        /// Where it comes from another library: services name a slide by it.
        var id: UUID?

        init(_ draft: DeckSlideDraft) {
            var texts = (title: draft.paintedTitle, words: "")
            design = SlideDesign.data(of: SlideDecks.layout(of: draft, &texts))
            (title, content, notes) = (texts.title, texts.words, draft.notes)
        }

        init(_ archived: SlideDeckArchive.Slide) {
            (title, subtitle, content, type, notes) = (archived.title, archived.subtitle, archived.content, archived.slideType, archived.notes)
            (design, wearsDesign, id) = (archived.readDesign, archived.wearsDesign, UUID(uuidString: archived.id))
        }

        fileprivate func write(into slide: PresentationSlide) {
            (slide.title, slide.subtitle, slide.content, slide.slideType, slide.notes) = (title, subtitle, content, type, notes)
            (slide.designData, slide.wearsDesign) = (design, wearsDesign)
        }
    }

    /// - Parameter policy: with a presentation of the same name that says
    ///   something else, `.replace` puts the new slides in its place and
    ///   everything else adds them beside it. The very same file is only added
    ///   again with `.keepBoth`.
    /// - Parameter run: two files of one name in it are two presentations.
    static func importPowerPoint(_ url: URL, context: ModelContext, run: ImportRun? = nil, policy: DuplicatePolicy = .skip, onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }) async throws -> Result {
        let name = url.deletingPathExtension().lastPathComponent.precomposedStringWithCanonicalMapping, deck = UUID()
        do {
            let made = try await DeckSlides.make(ofFileAt: url, into: SlideMedia.folder(of: deck)) { part in Task { @MainActor in onProgress(part) } }
            let source = made.source
            if policy != .keepBoth, !source.isEmpty, let known = first(#Predicate { $0.deckSource == source && $0.deckID != nil }, in: context), let id = known.deckID {
                SlideMedia.remove(deck)
                return Result(deck: id, name: known.deckName, outcome: .skipped, slides: slides(of: id, in: context), leftOut: made.leftOut)
            }
            var old: UUID?
            if policy == .replace {
                let named = (try? context.fetch(FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.deckName == name && $0.deckID != nil && $0.order == 0 }))) ?? []
                old = named.lazy.compactMap(\.deckID).first { run?.importedDecks.contains($0) != true }
            }
            var result = try put(made.slides.map(Page.init), as: deck, named: name, source: source, replacing: old, context)
            result.leftOut = made.leftOut
            run?.importedDecks.insert(result.deck)
            return result
        } catch {
            SlideMedia.remove(deck)
            throw error
        }
    }

    /// Of a file of slides from another library. `pictures`: by their names
    /// there, which say what is in them. `isNew`: with ids of its own, so that
    /// neither it nor its pictures are taken for those in the library.
    static func importDeck(_ archived: SlideDeckArchive.Deck, slides pages: [SlideDeckArchive.Slide], pictures: [String: Data], context: ModelContext, policy: DuplicatePolicy = .skip, isNew: Bool = false) throws -> Result {
        let id = UUID(uuidString: archived.id), source = archived.source, name = archived.name.isEmpty ? String(localized: "Presentation", comment: "Name of a presentation that has none") : archived.name
        var known = id.map { slides(of: $0, in: context) } ?? []
        if known.isEmpty, !source.isEmpty, let same = first(#Predicate { $0.deckSource == source && $0.deckID != nil }, in: context)?.deckID { known = slides(of: same, in: context) }
        let old = known.first?.deckID
        if let old, policy != .keepBoth, policy != .replace { return Result(deck: old, name: known[0].deckName, outcome: .skipped, slides: known) }
        let deck = old == nil && !isNew ? id ?? UUID() : UUID()
        do {
            try SlideMedia.store(pictures, in: deck)
            var pages = pages.map(Page.init)
            if isNew { for place in pages.indices { pages[place].id = nil } }
            var result = try put(pages, as: deck, named: name, source: source, replacing: policy == .replace ? old : nil, context)
            result.origin = id
            return result
        } catch {
            SlideMedia.remove(deck)
            throw error
        }
    }

    /// `old`: the one whose place they take. It stays the same presentation, and
    /// a slide that is in both stays the same slide: services and the slide on
    /// the screen know them by their ids.
    private static func put(_ pages: [Page], as new: UUID, named name: String, source: String, replacing old: UUID?, _ context: ModelContext) throws -> Result {
        let deck = old ?? new, before = old.map { SlideDecks.slides(of: $0, in: context) } ?? []
        if let old { try SlideMedia.move(from: new, to: old) }
        let kept = Self.kept(before, for: pages), free = freeIDs(pages.map(\.id), in: context)
        var slides: [PresentationSlide] = []
        for (place, page) in pages.enumerated() {
            let slide = kept[place] ?? PresentationSlide()
            page.write(into: slide)
            (slide.order, slide.deckID, slide.deckName, slide.deckSource) = (place, deck, name, source)
            if kept[place] == nil {
                slide.id = free[place]
                context.insert(slide)
            }
            slides.append(slide)
        }
        let stays = Set(kept.compactMap { $0?.id })
        for slide in before where !stays.contains(slide.id) { context.delete(slide) }
        known[deck] = nil
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
        if old != nil {
            SlideMedia.remove(new)
            SlideMedia.lookLater(at: deck)
        }
        return Result(deck: deck, name: name, outcome: old == nil ? .imported : .replaced, slides: slides)
    }

    /// The slide that each page is a newer one of, by what it says and only then
    /// by its number: with one slide put in at the front, every item of a
    /// service had the picture of the slide beside its own. The looks cannot
    /// tell: the boxes of a PowerPoint file have new ids each time it is read.
    private static func kept(_ before: [PresentationSlide], for pages: [Page]) -> [PresentationSlide?] {
        var left = Array(before.enumerated()), found = [PresentationSlide?](repeating: nil, count: pages.count)
        func take(_ fits: (_ place: Int, _ page: Page, _ old: (offset: Int, element: PresentationSlide)) -> Bool) {
            for (place, page) in pages.enumerated() where found[place] == nil {
                if let at = left.firstIndex(where: { fits(place, page, $0) }) { found[place] = left.remove(at: at).element }
            }
        }
        take { $1.id == $2.element.id }
        take { !($1.title.isEmpty && $1.content.isEmpty) && $1.title == $2.element.title && $1.content == $2.element.content }
        take { !$1.title.isEmpty && $1.title == $2.element.title }
        take { place, _, old in place == old.offset }
        return found
    }

    /// Of new slides: the ids they had where they come from, unless a slide here
    /// has them. Two with one id are one row in the store.
    static func freeIDs(_ asked: [UUID?], in context: ModelContext) -> [UUID] {
        let wanted = asked.compactMap(\.self)
        var taken: Set<UUID> = []
        if !wanted.isEmpty { taken = Set(((try? context.fetch(FetchDescriptor<PresentationSlide>(predicate: #Predicate { wanted.contains($0.id) }))) ?? []).map(\.id)) }
        return asked.map { id in id.flatMap { taken.insert($0).inserted ? $0 : nil } ?? UUID() }
    }

    /// What the library has of slides that are open from their file. `origin`:
    /// which presentation they were where they were exported.
    static func standing(of slides: [PresentationSlide], from origin: UUID?, in context: ModelContext) -> OpenedFile.Standing {
        func digests(_ slides: [PresentationSlide]) -> [String] { slides.map { SlideDeckArchive.Slide($0).contentDigest } }
        guard let one = slides.first, one.deckID != nil else {
            let known = Set(digests((try? context.fetch(FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.deckID == nil }))) ?? []))
            let same = digests(slides).count(where: known.contains)
            return same == 0 ? .new : same == slides.count ? .same(nil) : .many(new: slides.count - same, same: same, other: 0)
        }
        let source = one.deckSource, name = one.deckName
        if let origin, case let known = SlideDecks.slides(of: origin, in: context), !known.isEmpty {
            let isSame = digests(known) == digests(slides) && known[0].deckName == name && known.map(\.wearsDesign) == slides.map(\.wearsDesign) && known.map(\.notes) == slides.map(\.notes)
            return isSame ? .same(origin) : .other(origin)
        }
        if !source.isEmpty, let known = first(#Predicate { $0.deckSource == source && $0.deckID != nil }, in: context)?.deckID {
            // Of a PowerPoint file: what was changed of it here is still it.
            return origin == nil || digests(SlideDecks.slides(of: known, in: context)) == digests(slides) ? .same(known) : .other(known)
        }
        // A PowerPoint file of that name is taken for a newer one.
        if origin == nil, let known = first(#Predicate { $0.deckName == name && $0.deckID != nil }, in: context)?.deckID { return .other(known) }
        return .new
    }

    private static func first(_ predicate: Predicate<PresentationSlide>, in context: ModelContext) -> PresentationSlide? {
        var one = FetchDescriptor<PresentationSlide>(predicate: predicate)
        one.fetchLimit = 1
        return (try? context.fetch(one))?.first
    }

    // MARK: - The look of a slide

    /// `texts`: what goes into the slide itself, where it is searched and can be
    /// shown with any look.
    static func layout(of draft: DeckSlideDraft, _ texts: inout (title: String, words: String)) -> PresentationManager.LayoutProfile {
        var layout = PresentationManager.LayoutProfile.defaultProfile(for: "text"), order: [String] = []
        let title = TextBoxSection.reference, main = TextBoxSection.verseContent
        // Painted, it is there already.
        layout.visibility[title.rawValue] = draft.paintedTitle.isEmpty
        var letters = PresentationManager.CommonText()
        letters.shadowEnabled = false

        for part in draft.parts {
            switch part {
            case .title(let words):
                texts.title = words.text.replacingOccurrences(of: "\n", with: " ")
                (layout.frames[title.rawValue], layout.styles[title.rawValue]) = (frame(words.frame), style(words))
                order.append(PresentationManager.sectionToken(title))
            case .words(let words):
                texts.words = words.text
                (layout.frames[main.rawValue], layout.styles[main.rawValue]) = (frame(words.frame), style(words))
                (letters.fontName, letters.textColorHex, letters.fontSize) = (words.font, words.color.hex, words.size)
                order.append(PresentationManager.sectionToken(main))
            case .text(let words):
                var box = PresentationManager.CustomTextBox()
                (box.name, box.text, box.frame, box.style) = (String(words.text.prefix(24)).replacingOccurrences(of: "\n", with: " "), words.text, frame(words.frame), style(words))
                layout.customTextBoxes.append(box)
                order.append(PresentationManager.customToken(box.id))
            case .picture(let picture):
                var box = PresentationManager.MediaBox()
                box.name = String(localized: "Picture", comment: "Name of a box with a picture")
                (box.fileName, box.mediaTypeRaw, box.frame, box.opacity, box.contentModeRaw) = (picture.file, picture.type, frame(picture.frame), picture.opacity, "fill")
                layout.mediaBoxes.append(box)
                order.append(PresentationManager.mediaToken(box.id))
            }
        }
        layout.boxOrder = order
        layout.text = letters

        layout.background.enabled = true
        layout.background.showColor = true
        (layout.background.colorHex, layout.background.endColorHex) = (draft.color, draft.endColor)
        if let file = draft.background { (layout.background.useImage, layout.background.imageName, layout.background.mediaTypeRaw) = (true, file, "image") }
        return layout
    }

    private static func frame(_ rect: CGRect) -> PresentationManager.TextBoxFrame { .init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height).clamped() }

    private static func style(_ words: DeckSlideDraft.Words) -> PresentationManager.BoxTextStyle {
        var style = PresentationManager.BoxTextStyle()
        style.isCustomized = true
        (style.fontName, style.fontSize, style.weightRaw) = (words.font, words.size, words.isBold ? "bold" : "regular")
        (style.colorHex, style.opacity) = (words.color.hex, words.color.alpha)
        (style.hAlignRaw, style.vAlignRaw) = (words.align, words.anchor)
        // A box counts it in tenths of its letters.
        (style.lineSpacing, style.tracking, style.padding) = (words.size > 0 ? words.lineSpacing / words.size * 10 : 0, words.tracking, 0)
        style.transformRaw = words.isUppercase ? "upper" : "none"
        style.shadowMode = words.hasShadow ? "on" : "off"
        style.autoFitMode = "on"
        return style
    }

    // MARK: - In the library

    /// Their places from the first to the last. A list finds a presentation by
    /// the slide that stands at 0.
    static func number(_ slides: [PresentationSlide]) {
        for (place, slide) in slides.enumerated() where slide.order != place { slide.order = place }
    }

    /// A slide behind the others; nil: one's own ones.
    @discardableResult
    static func add(to deck: Deck?, after slides: [PresentationSlide], in context: ModelContext) -> PresentationSlide {
        // After the highest order, not the count: deletes leave gaps.
        let slide = PresentationSlide(title: "", content: "", slideType: "text", order: (slides.map(\.order).max() ?? -1) + 1)
        if let deck { (slide.deckID, slide.deckName, slide.deckSource) = (deck.id, deck.name, slides.first?.deckSource ?? "") }
        context.insert(slide)
        context.saveOrReport()
        Notification.Name.postLibraryChange(.slides)
        return slide
    }

    /// Right behind the one it is a copy of.
    static func duplicate(_ slide: PresentationSlide, among slides: [PresentationSlide]) {
        guard let context = slide.modelContext, let place = slides.firstIndex(where: { $0.id == slide.id }) else { return }
        let copy = PresentationSlide(title: slide.title, content: slide.content, slideType: slide.slideType, order: 0)
        (copy.subtitle, copy.notes, copy.designData, copy.wearsDesign) = (slide.subtitle, slide.notes, slide.designData, slide.wearsDesign)
        (copy.deckID, copy.deckName, copy.deckSource) = (slide.deckID, slide.deckName, slide.deckSource)
        context.insert(copy)
        var all = slides
        all.insert(copy, at: place + 1)
        number(all)
        context.saveOrReport()
        Notification.Name.postLibraryChange(.slides)
    }

    static func delete(_ slide: PresentationSlide, among slides: [PresentationSlide]) {
        guard let context = slide.modelContext else { return }
        let deck = slide.deckID, isIllustrated = slide.designData != nil
        context.delete(slide)
        if deck != nil { number(slides.filter { $0.id != slide.id }) }
        guard context.saveOrReport() else { return }
        if let deck { known[deck] = nil }
        if isIllustrated { SlideMedia.lookLater(at: deck) }
        Notification.Name.postLibraryChange(.slides)
    }

    static func rename(_ deck: Deck, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != deck.name else { return }
        for slide in deck.slides { slide.deckName = name }
        deck.slides.first?.modelContext?.saveOrReport()
        Notification.Name.postLibraryChange(.slides)
    }

    static func delete(_ deck: Deck) {
        guard let context = deck.slides.first?.modelContext else { return }
        for slide in deck.slides { context.delete(slide) }
        if context.saveOrReport() { SlideMedia.lookLater(at: deck.id) }
        Notification.Name.postLibraryChange(.slides)
    }

    /// Pictures that no slide has any more, where slides were changed or
    /// deleted. At the start of the app: before, one could still be on the
    /// screen or come back to it, in the look editor's steps back, or on a slide
    /// that is open from a file.
    static func removeUnusedMedia(in context: ModelContext) {
        for deck in SlideMedia.toLookAt {
            let of = FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.deckID == deck && $0.designData != nil })
            guard let left = try? context.fetch(of) else { continue }
            SlideMedia.keep(left.compactMap(\.designData).reduce(into: []) { $0.formUnion(SlideDesign.files(of: $1)) }, in: deck)
        }
    }
}
