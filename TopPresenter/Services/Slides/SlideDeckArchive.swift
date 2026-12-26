//
//  SlideDeckArchive.swift
//  TopPresenter
//
//  .tpslides — the format Custom Slides never had.
//
//  Custom Slides could neither import nor export: the announcements someone
//  spent an evening writing existed on exactly one machine, and moving them
//  meant retyping them. Structurally identical to SessionArchive, and for the
//  same reasons — flat JSON, a schemaVersion, `decodeIfPresent` everywhere so
//  a file written by a newer build still opens in an older one.
//
//  Identity is per SLIDE, not per deck. A deck is a loose collection someone
//  adds to over months, so "I already have this deck" is rarely the question;
//  "I already have this slide" is. Re-importing a deck you extended elsewhere
//  brings in what is new and leaves the rest alone.
//
//  A presentation made from a PowerPoint file is the exception: its slides
//  belong together, a chorus is in it four times. It is one thing, known by its
//  id, and travels with the pictures of its slides.
//

import Foundation
import SwiftData

nonisolated struct SlideDeckArchive: Codable, Sendable {
    var schemaVersion = TopPresenterHeader.schemaVersion
    var format = TopPresenterFormat.slides.marker
    var appVersion = ""
    var exportedAt = ""
    var slides: [Slide] = []
    /// They are one presentation.
    var deck: Deck?
    /// By their names in the slides' designs.
    var pictures: [String: Data] = [:]

    struct Deck: Codable, Sendable {
        var id = "", name = "", source = ""

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            source = try c.decodeIfPresent(String.self, forKey: .source) ?? ""
        }
    }

    struct Slide: Codable, Sendable {
        /// Where it comes from. Services name a slide by it.
        var id = ""
        var title = ""
        var content = ""
        var subtitle = ""
        var slideType = "text"
        var order = 0
        var notes = ""
        /// The look it brings, as JSON.
        var design: String?
        var wearsDesign = true

        init() {}

        @MainActor init(_ slide: PresentationSlide) {
            id = slide.id.uuidString
            notes = slide.notes
            design = slide.designData.map { String(decoding: $0, as: UTF8.self) }
            wearsDesign = slide.wearsDesign
            title = slide.title
            content = slide.content
            subtitle = slide.subtitle
            slideType = slide.slideType
            order = slide.order
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
            content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
            subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
            slideType = try c.decodeIfPresent(String.self, forKey: .slideType) ?? "text"
            order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
            notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
            design = try c.decodeIfPresent(String.self, forKey: .design)
            wearsDesign = try c.decodeIfPresent(Bool.self, forKey: .wearsDesign) ?? true
        }

        /// Read and written anew: a file from elsewhere names no file of this
        /// Mac, and no size that nothing can be drawn at.
        @MainActor var readDesign: Data? {
            guard let design, let layout = try? JSONDecoder().decode(PresentationManager.LayoutProfile.self, from: Data(design.utf8)) else { return nil }
            return SlideDesign.data(of: layout.limited())
        }

        /// What makes two slides the same slide. Not the id — a slide arriving
        /// from another library has one of its own — and not the title, since
        /// a deck is full of slides called "Anunțuri".
        var contentDigest: String {
            ContentFingerprint.digest(of: ([title, subtitle, content, slideType] + (design.map { [$0, notes] } ?? [])).joined(separator: "\u{1}"))
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? TopPresenterHeader.schemaVersion
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? TopPresenterFormat.slides.marker
        appVersion = try c.decodeIfPresent(String.self, forKey: .appVersion) ?? ""
        exportedAt = try c.decodeIfPresent(String.self, forKey: .exportedAt) ?? ""
        slides = try c.decodeIfPresent([Slide].self, forKey: .slides) ?? []
        deck = try c.decodeIfPresent(Deck.self, forKey: .deck)
        pictures = try c.decodeIfPresent([String: Data].self, forKey: .pictures) ?? [:]
    }
}

enum SlideDeckArchiveService {
    static let fileExtension = TopPresenterFormat.slides.fileExtension

    struct ImportResult {
        var imported: [PresentationSlide] = []
        /// Slides already in the library, by title — reported, not swallowed.
        var skipped: [String] = []
        /// The file held a presentation, and this became of it.
        var deck: SlideDecks.Result?
    }

    /// `deck`: they are all slides of this one, and stay together.
    static func export(_ slides: [PresentationSlide], as deck: SlideDecks.Deck? = nil) throws -> Data {
        var archive = SlideDeckArchive()
        archive.appVersion = TopPresenterHeader.appVersion
        archive.exportedAt = ISO8601DateFormatter().string(from: Date())
        archive.slides = slides.sorted { $0.order < $1.order }.map(SlideDeckArchive.Slide.init)
        if let deck {
            var named = SlideDeckArchive.Deck()
            (named.id, named.name, named.source) = (deck.id.uuidString, deck.name, slides.first?.deckSource ?? "")
            archive.deck = named
        }
        for slide in slides {
            for file in slide.designData.map(SlideDesign.files) ?? [] where archive.pictures[file] == nil {
                archive.pictures[file] = try SlideMedia.file(file, in: slide.deckID).map { try Data(contentsOf: $0) }
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }

    /// - Parameter run: shared caches for a BATCH. Without one this fetches every
    ///   slide in the library and re-digests it, which is fine for a single deck
    ///   and quadratic over four hundred — see `ImportRun`.
    /// - Parameter policy: `.keepBoth` imports a slide the library already has.
    ///   `.replace` is for presentations; a slide that says something else is
    ///   another slide.
    @discardableResult
    static func importDeck(_ data: Data, context: ModelContext,
                           run: ImportRun? = nil, policy: DuplicatePolicy = .skip, isNew: Bool = false) throws -> ImportResult {
        try importDeck(read(data), context: context, run: run, policy: policy, isNew: isNew)
    }

    /// The pictures of a presentation are in it, as text: 50 MB of that were
    /// unpacked while the window stood still.
    @concurrent static func read(fileAt url: URL) async throws -> SlideDeckArchive { try read(Data(contentsOf: url)) }

    private nonisolated static func read(_ data: Data) throws -> SlideDeckArchive {
        // Identity check FIRST and strictly: the resilient decoder defaults
        // every missing key, so it would happily "decode" a stranger's JSON
        // into an empty deck and report success.
        struct FormatProbe: Codable { var format: String? }
        let probe = try JSONDecoder().decode(FormatProbe.self, from: data)
        guard probe.format == TopPresenterFormat.slides.marker else {
            throw NSError(domain: "TopPresenter.SlideDeckArchive", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "This file is not a TopPresenter slide deck.",
                                                  comment: "Import error"),
            ])
        }
        return try JSONDecoder().decode(SlideDeckArchive.self, from: data)
    }

    @discardableResult
    static func importDeck(_ archive: SlideDeckArchive, context: ModelContext,
                           run: ImportRun? = nil, policy: DuplicatePolicy = .skip, isNew: Bool = false) throws -> ImportResult {
        if let deck = archive.deck, !archive.slides.isEmpty {
            let made = try SlideDecks.importDeck(deck, slides: archive.slides.sorted { $0.order < $1.order }, pictures: archive.pictures, context: context, policy: policy, isNew: isNew)
            return ImportResult(imported: made.outcome == .skipped ? [] : made.slides, skipped: made.outcome == .skipped ? [made.name] : [], deck: made)
        }

        // Primed once per run, then maintained below as slides are added — a
        // deck later in the batch has to see what an earlier one imported, or
        // the same slide lands twice.
        if let run, run.slideDigests == nil {
            let existing = (try? context.fetch(FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.deckID == nil }))) ?? []
            run.slideDigests = Set(existing.map { SlideDeckArchive.Slide($0).contentDigest })
            run.nextSlideOrder = (existing.map(\.order).max() ?? -1) + 1
        }
        var existingDigests: Set<String>
        var nextOrder: Int
        if let run, let cached = run.slideDigests {
            existingDigests = cached
            nextOrder = run.nextSlideOrder
        } else {
            let existing = (try? context.fetch(FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.deckID == nil }))) ?? []
            existingDigests = Set(existing.map { SlideDeckArchive.Slide($0).contentDigest })
            nextOrder = (existing.map(\.order).max() ?? -1) + 1
        }

        var result = ImportResult()
        try SlideMedia.store(archive.pictures, in: nil)
        let pages = archive.slides.sorted { $0.order < $1.order }, ids = SlideDecks.freeIDs(pages.map { isNew ? nil : UUID(uuidString: $0.id) }, in: context)
        for (archived, id) in zip(pages, ids) {
            guard existingDigests.insert(archived.contentDigest).inserted || policy == .keepBoth else {
                result.skipped.append(archived.title)
                continue
            }
            let slide = PresentationSlide(
                title: archived.title, content: archived.content,
                subtitle: archived.subtitle, slideType: archived.slideType,
                order: nextOrder
            )
            nextOrder += 1
            slide.id = id
            (slide.notes, slide.wearsDesign, slide.designData) = (archived.notes, archived.wearsDesign, archived.readDesign)
            context.insert(slide)
            result.imported.append(slide)
        }
        if let run {
            run.slideDigests = existingDigests
            run.nextSlideOrder = nextOrder
        }
        try context.save()
        return result
    }
}
