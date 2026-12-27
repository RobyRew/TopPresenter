//
//  SessionRunner.swift
//  TopPresenter
//
//  Where a service is, and what comes before and after that. There is one output,
//  so one service runs, whichever window it was opened in; `Cues` asks here and
//  shows through here.
//
//  An item becomes slides when they are asked for: a song as it is cut now, a
//  passage in as many as it takes to be read, a PDF in its pages. Items whose
//  content is gone from the library are passed over, and stay in the list.
//

import Foundation
import SwiftData
import Observation

@Observable
final class SessionRunner {
    private(set) var activeScheduleID: UUID?
    private(set) var itemIndex = 0
    private(set) var slideIndex = 0
    var isRunning: Bool { activeScheduleID != nil }

    /// The live item was deleted: the runner stands in the gap BEFORE the item
    /// at `itemIndex`, which has not been shown. → shows that item from its
    /// first slide and ← the last slide of the one before it. Without this
    /// the item that moved into the deleted one's place counted as current, so
    /// → went past it (or past its first slide) while the projector still
    /// showed the deleted item.
    private(set) var isBetweenItems = false

    /// The item it is at. A file written over the service gives it other items,
    /// and nobody tells the runner where its own went.
    private(set) var itemID: UUID?

    /// Those before it, as the service was then: where it goes on when its item
    /// is not there any more. By the number alone items that had been shown came
    /// again, after a file had written other ones over the service.
    @ObservationIgnored private var before: [UUID] = []

    /// Black or a sound of the service was shown last, over a slide from
    /// elsewhere: the service is what goes on. As `PresentationManager.shows`
    /// was then; with the next slide that is shown it is over.
    private(set) var silentAt: Int?

    // Wired once in TopPresenterApp.init — weak where the object also owns us.
    @ObservationIgnored weak var pm: PresentationManager?
    @ObservationIgnored weak var video: VideoPlayerService?
    @ObservationIgnored weak var audio: AudioPlayerManager?
    /// For resolving `{{…}}` tokens in session TEXT items (dynamic slides).
    @ObservationIgnored weak var searchIndex: SearchIndex?

    // MARK: Lifecycle

    /// No service runs any more. What is on the screen stays there.
    func stop() {
        pm?.dropPendingSlide()
        activeScheduleID = nil
        itemIndex = 0
        slideIndex = 0
        isBetweenItems = false
        itemID = nil
        before = []
        silentAt = nil
    }

    /// What was hidden is back on the screen, and the service still stands at
    /// the black or the sound that came after it.
    func staysAtSilentItem() { silentAt = pm?.shows }

    // MARK: Navigation

    /// Where it stands among these items; `isBetween`: before that one.
    private func stand(in items: [ScheduleItem]) -> (index: Int, isBetween: Bool) {
        if !isBetweenItems {
            if items.indices.contains(itemIndex), items[itemIndex].id == itemID { return (itemIndex, false) }
            if let place = items.firstIndex(where: { $0.id == itemID }) { return (place, false) }
        }
        return (gap(in: items.map(\.id), after: before), true)
    }

    /// After the last of these that is still there.
    private func gap(in order: [UUID], after before: [UUID]) -> Int {
        before.reversed().lazy.compactMap { order.firstIndex(of: $0) }.first.map { $0 + 1 } ?? 0
    }

    /// The slide of a song that was shown last, and in which item.
    @ObservationIgnored private var shownSlide: (item: UUID, song: UUID, slide: SongSlide)?
    /// The same of a reading: which verses were on it.
    @ObservationIgnored private var shownVerses: (item: UUID, book: Int, chapter: Int, verses: ClosedRange<Int>)?

    /// The same of a presentation made of slides.
    @ObservationIgnored private var shownOwn: (item: UUID, slide: UUID)?

    /// A file was written over these songs.
    func songsWereReplaced(_ songs: Set<UUID>) {
        if let shownSlide, songs.contains(shownSlide.song) { self.shownSlide?.slide.place.forgetPart() }
    }

    /// What the screen has of an item, or had before it was taken off.
    private func shown(of item: ScheduleItem) -> LiveContent? {
        guard let pm, let last = pm.nextContent.isLive ? pm.nextContent : pm.hidden, case .service(let service, let place)? = last.cue,
              service == activeScheduleID, place.item == item.id, place.slide == slideIndex else { return nil }
        return last
    }

    /// Which slide of an item it is at, and which comes after it, of those the
    /// item has now: a song may have been edited, and both a song and a passage
    /// are cut into other slides when the letters change. By its number alone →
    /// went back to words that had been sung, or left some out.
    private func slides(around item: ScheduleItem, _ context: ModelContext) -> (at: Int, next: Int) {
        let content = shown(of: item)
        switch SessionService.resolve(item, context: context) {
        case .song(let song, let version):
            var slide = shownSlide?.item == item.id ? shownSlide?.slide : nil
            if case .song(song.id, _)? = content?.source { slide = content?.songSlide }
            let slides = SongSlideCache.slides(for: song, version: version ?? song.activeVersion)
            guard let slide, let at = slides.place(of: slide) else { break }
            return (at, slides.following(slide) ?? slides.count)
        case .bible(let passage):
            guard let pm else { break }
            var verses: ClosedRange<Int>?
            if let shownVerses, shownVerses.item == item.id, shownVerses.book == passage.book.bookNumber, shownVerses.chapter == passage.chapter.chapterNumber { verses = shownVerses.verses }
            if case .bible(let anchor?, _)? = content?.source { verses = anchor.verseStart...max(anchor.verseStart, anchor.verseEnd) }
            let slides = pm.slides(of: passage)
            guard let verses, let at = slides.firstIndex(where: { $0.lastNumber >= verses.lowerBound }) else { break }
            return (at, slides.firstIndex { $0.lastNumber > verses.upperBound } ?? slides.count)
        case .slides(let slides):
            // One was moved or deleted meanwhile. Where it was itself, the one
            // that was behind it stands now.
            var shown = shownOwn?.item == item.id ? shownOwn?.slide : nil
            if case .text(let id?)? = content?.source { shown = id }
            guard let shown else { break }
            guard let at = slides.firstIndex(where: { $0.id == shown }) else { return (slideIndex, slideIndex) }
            return (at, at + 1)
        default: break
        }
        return (slideIndex, slideIndex + 1)
    }

    private func slidePosition(in schedule: ServiceSchedule, _ context: ModelContext) -> Int {
        let items = schedule.sortedItems, stand = stand(in: items)
        return stand.isBetween || !items.indices.contains(stand.index) ? slideIndex : slides(around: items[stand.index], context).at
    }

    /// The slide after the one it is at; the first one of a service that was
    /// not begun. nil: there is none. Items whose content is gone are passed
    /// over.
    func following(in schedule: ServiceSchedule, context: ModelContext) -> ServicePlace? {
        let items = schedule.sortedItems, isActive = activeScheduleID == schedule.id
        var from = 0
        if isActive {
            let stand = stand(in: items)
            if !stand.isBetween, items.indices.contains(stand.index) {
                let item = items[stand.index], slide = slides(around: item, context).next
                if slide < slideCount(of: item, context: context) { return .init(item: item.id, slide: slide) }
            }
            from = stand.isBetween ? stand.index : stand.index + 1
        }
        return items.dropFirst(from).first { hasSlides($0, context) }.map { .init(item: $0.id) }
    }

    /// The slide before it; of the item before, its last one.
    func preceding(in schedule: ServiceSchedule, context: ModelContext) -> ServicePlace? {
        guard activeScheduleID == schedule.id else { return nil }
        let items = schedule.sortedItems, stand = stand(in: items)
        if !stand.isBetween, items.indices.contains(stand.index) {
            let slide = slidePosition(in: schedule, context)
            if slide > 0 { return .init(item: items[stand.index].id, slide: slide - 1) }
        }
        guard let before = items.prefix(stand.index).last(where: { hasSlides($0, context) }) else { return nil }
        return .init(item: before.id, slide: slideCount(of: before, context: context) - 1)
    }

    /// The slide it is at, whether or not that can be seen. nil: between two
    /// items, or another service is running.
    func place(in schedule: ServiceSchedule, context: ModelContext) -> ServicePlace? {
        guard activeScheduleID == schedule.id, let item = currentItemID(context: context) else { return nil }
        return .init(item: item, slide: slidePosition(in: schedule, context))
    }

    /// Shows a slide of a service, which is the one that runs from then on.
    /// False: the content of the item is gone, and everything stays as it was.
    @discardableResult
    func show(_ place: ServicePlace, of schedule: ServiceSchedule, context: ModelContext) -> Bool {
        let items = schedule.sortedItems
        guard let index = items.firstIndex(where: { $0.id == place.item }) else { return false }
        if case .missing(let reason) = SessionService.resolve(items[index], context: context) {
            AppNotices.shared.refused(reason, items[index].title)
            return false
        }
        activeScheduleID = schedule.id
        isBetweenItems = false
        itemIndex = index
        itemID = place.item
        before = items.prefix(index).map(\.id)
        slideIndex = place.slide
        let shows = pm?.shows
        present(item: items[index], slide: place.slide, context: context)
        silentAt = pm?.shows == shows ? shows : nil
        return true
    }

    /// The slide beside any other of the service, wherever it is itself.
    func place(beside place: ServicePlace, by step: Int, in schedule: ServiceSchedule, context: ModelContext) -> ServicePlace? {
        let items = schedule.sortedItems
        guard let index = items.firstIndex(where: { $0.id == place.item }) else { return nil }
        if (0..<slideCount(of: items[index], context: context)).contains(place.slide + step) { return .init(item: place.item, slide: place.slide + step) }
        if step > 0 { return firstPlace(after: place.item, in: schedule, context: context) }
        return items.prefix(index).last { hasSlides($0, context) }
            .map { .init(item: $0.id, slide: slideCount(of: $0, context: context) - 1) }
    }

    /// The first slide of the item that follows this one.
    func firstPlace(after item: UUID, in schedule: ServiceSchedule, context: ModelContext) -> ServicePlace? {
        let items = schedule.sortedItems
        guard let index = items.firstIndex(where: { $0.id == item }) else { return nil }
        return items.dropFirst(index + 1).first { hasSlides($0, context) }.map { .init(item: $0.id) }
    }

    /// The item the runner is on, by id. Positions shift when the running order
    /// is edited; ids do not.
    func currentItemID(context: ModelContext) -> UUID? {
        guard let schedule = activeSchedule(context) else { return nil }
        let items = schedule.sortedItems, stand = stand(in: items)
        return !stand.isBetween && items.indices.contains(stand.index) ? items[stand.index].id : nil
    }

    /// Changes the running order, and stays on the item it was on. The runner
    /// knows only a position, so deleting or moving an item made another one
    /// current. When its own item goes, it stands in the gap that one left, and
    /// the gap is after the item before it wherever that goes.
    func reorder(_ schedule: ServiceSchedule, moving: Set<UUID> = [], context: ModelContext, _ change: () -> Void) {
        guard activeScheduleID == schedule.id else { return change() }
        let items = schedule.sortedItems, stand = stand(in: items)
        let current = !stand.isBetween && items.indices.contains(stand.index) ? items[stand.index].id : nil
        let before = items.prefix(stand.index).map(\.id).filter { !moving.contains($0) }
        change()
        let order = schedule.sortedItems.map(\.id)
        guard !order.isEmpty else { return stop() }
        if let current, let place = order.firstIndex(of: current) {
            itemIndex = place
        } else {
            if !isBetweenItems { slideIndex = 0 }
            isBetweenItems = true
            itemIndex = gap(in: order, after: before)
        }
        self.before = Array(order.prefix(itemIndex))
    }

    /// Out of the running order, which stays where it was.
    func remove(_ item: ScheduleItem, from schedule: ServiceSchedule, context: ModelContext) {
        reorder(schedule, moving: [item.id], context: context) {
            schedule.remove([item], in: context)
            context.saveOrReport()
        }
    }

    // MARK: Presentation

    /// The text of an item was corrected: on the output too, if it is there.
    /// Being the current item was enough, and it was shown over a cleared or
    /// black output, or in place of a verse.
    func textChanged(of item: ScheduleItem, context: ModelContext) {
        guard case .text(let title, let content) = SessionService.resolve(item, context: context) else { return }
        pm?.refreshLiveSlide(item.id, title: title, subtitle: item.subtitle, content: content, brought: SessionService.extras(of: item, context: context),
                             context: searchIndex.map { SlideTokenContext(index: $0, modelContext: context) })
    }

    /// Whether there is anything of it to show. Not how much: a key that goes on
    /// to a presentation waited until all its pages were counted.
    private func hasSlides(_ item: ScheduleItem, _ context: ModelContext) -> Bool {
        switch SessionService.resolve(item, context: context) {
        case .bible, .slides: slideCount(of: item, context: context) > 0
        case .missing: false
        case .song, .media, .savedPassage, .text, .blank: true
        }
    }

    /// How many slides an item expands to right now (0 = missing/unpresentable).
    func slideCount(of item: ScheduleItem, context: ModelContext) -> Int {
        switch SessionService.resolve(item, context: context) {
        case .song(let song, let version):
            return max(SongSlideCache.slides(for: song, version: version ?? song.activeVersion).count, 1)
        case .media(let media): return pageCount(of: media)
        case .bible(let passage): return pm?.slides(of: passage).count ?? 1
        case .slides(let slides): return slides.count
        case .savedPassage, .text, .blank: return 1
        case .missing:
            return 0
        }
    }

    // MARK: - Internals

    /// 1 for what has no pages.
    func pageCount(of media: MediaItem) -> Int { max(contents(of: media).pageCount, 1) }

    /// Empty for a file that was not read yet, and whoever draws it is told when
    /// it was: a service with five presentations read all five while its page
    /// stood still.
    func contents(of media: MediaItem) -> DocumentPages.Contents {
        guard media.mediaType == MediaKind.document.rawValue, let url = media.resolvedURL else { return .init() }
        _ = filesRead
        let known = DocumentPages.known(url)
        if let known, known.isCurrent { return known.contents }
        guard !isAnswering else {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            return DocumentPages.contents(of: url)
        }
        read(url)
        // Written again: as it was, until it is read.
        return known?.contents ?? .init()
    }

    /// Goes up with every document that was read.
    private var filesRead = 0
    @ObservationIgnored private var reading: Set<URL> = []
    /// Those that could not be read, as they were then: a view that is drawn
    /// again does not try them again.
    @ObservationIgnored private var unreadable: [URL: Date?] = [:]
    @ObservationIgnored private var isAnswering = false

    private func read(_ url: URL) {
        let written = url.lastWritten
        if let tried = unreadable[url], tried == written { return }
        guard reading.insert(url).inserted else { return }
        Task {
            let found = await DocumentPages.contents(ofFileAt: url)
            reading.remove(url)
            if found.pageCount > 0 { filesRead += 1 } else { unreadable.updateValue(written, forKey: url) }
        }
    }

    /// For a key or a click: which slide follows, or stands before, has to be
    /// right at once, also when that needs a file that was not read yet.
    func answering<T>(_ question: () -> T) -> T {
        let was = isAnswering
        isAnswering = true
        defer { isAnswering = was }
        return question()
    }

    private func activeSchedule(_ context: ModelContext) -> ServiceSchedule? {
        guard let id = activeScheduleID else { return nil }
        var d = FetchDescriptor<ServiceSchedule>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return (try? context.fetch(d))?.first
    }

    private func present(item: ScheduleItem, slide: Int, context: ModelContext) {
        guard let pm else { return }
        // Also for a blank on a black output, or a sound: a slide whose text was
        // still being fetched lit the projector up seconds later.
        pm.dropPendingSlide()
        shownSlide = nil
        shownVerses = nil
        shownOwn = nil
        if pm.cueBeingShown == nil, let activeScheduleID { pm.cueBeingShown = .service(activeScheduleID, .init(item: item.id, slide: slide)) }
        switch SessionService.resolve(item, context: context) {
        case let .bible(passage):
            let slides = pm.slides(of: passage), place = min(max(slide, 0), slides.count - 1), shown = slides[place]
            shownVerses = (item.id, shown.book.bookNumber, shown.chapter.chapterNumber, shown.firstNumber...max(shown.firstNumber, shown.lastNumber))
            pm.show(shown, index: place, count: slides.count)
        case let .savedPassage(text, reference, translation):
            let p = SessionService.payload(for: item)
            pm.showBibleVerse(text: text, reference: reference, translationName: translation,
                              bookNumber: p.bookNumber, bookName: p.bookName, chapter: p.chapter,
                              verseStart: p.verseStart, verseEnd: max(p.verseEnd, p.verseStart))

        case let .song(song, version):
            let version = version ?? song.activeVersion
            let slides = SongSlideCache.slides(for: song, version: version)
            guard !slides.isEmpty else {
                pm.showSongVerse(text: item.content, title: song.title, verseLabel: item.subtitle)
                return
            }
            let slide = slides[min(max(slide, 0), slides.count - 1)]
            shownSlide = (item.id, song.id, slide)
            pm.show(slide, of: song, version: version)

        case let .media(mediaItem):
            guard let video, let audio else { return }
            if !MediaPresenter.present(mediaItem, pm: pm, video: video, audio: audio, page: slide) { MediaPresenter.reportUnavailable(mediaItem) }

        case let .text(title, content):
            // Live data in it is filled in now, as in a custom slide.
            pm.presentCustomSlide(title: title, subtitle: item.subtitle, content: content, slideID: item.id, brought: SessionService.extras(of: item, context: context),
                                  context: searchIndex.map { SlideTokenContext(index: $0, modelContext: context) })

        case let .slides(slides):
            let place = min(max(slide, 0), slides.count - 1), own = slides[place]
            shownOwn = (item.id, own.id)
            pm.presentCustomSlide(title: own.title, subtitle: own.subtitle, content: own.content, slideID: own.id, slideIndex: place, slideCount: slides.count, brought: own.extras,
                                  context: searchIndex.map { SlideTokenContext(index: $0, modelContext: context) })

        case .blank:
            pm.setBlack(true)

        case .missing:
            break   // navigation skips these; a direct jump is a no-op
        }
    }

    // MARK: - How its slides look

    /// All slides of an item, for the page of the service.
    func cues(of item: ScheduleItem, in schedule: UUID, context: ModelContext) -> [Cue] {
        (0..<slideCount(of: item, context: context)).compactMap { cue(of: item, slide: $0, in: schedule, context: context) }
    }

    func cue(of item: ScheduleItem, slide: Int, in schedule: UUID, context: ModelContext) -> Cue? {
        guard let pm else { return nil }
        let source = CueSource.service(schedule, .init(item: item.id, slide: slide))
        switch SessionService.resolve(item, context: context) {
        case .bible(let passage):
            let slides = pm.slides(of: passage)
            return slides.indices.contains(slide) ? Cue(source, slides[slide], layout: pm.bibleMultiVerse, index: slide, count: slides.count) : nil
        case .savedPassage(let text, let reference, let translation):
            return Cue(source: source, key: "bible", values: .init(mainText: text, reference: reference, translationName: translation),
                       title: BibleBookLocalization.localizedReference(reference), origin: translation)
        case .song(let song, let version):
            let version = version ?? song.activeVersion, slides = SongSlideCache.slides(for: song, version: version)
            guard !slides.isEmpty else {
                return Cue(source: source, key: "song", values: .init(mainText: item.content, reference: song.title, subtitle: item.subtitle), title: song.title)
            }
            return slides.indices.contains(slide) ? Cue(source, slides[slide], of: song, version: version) : nil
        case .media(let media): return Cue(source, media, page: slide, contents: contents(of: media))
        case .text(let title, let content):
            let raw = FilledSlides.Words(title: title, subtitle: item.subtitle, content: content), tokens = searchIndex.map { SlideTokenContext(index: $0, modelContext: context) }
            return Cue(source: source, key: "text", values: .init(FilledSlides.shared.words(raw, context: tokens), SessionService.extras(of: item, context: context)),
                       title: FilledSlides.shared.name(raw, context: tokens))
        case .slides(let slides):
            guard slides.indices.contains(slide) else { return nil }
            let own = slides[slide], raw = FilledSlides.Words(title: own.title, subtitle: own.subtitle, content: own.content)
            let tokens = searchIndex.map { SlideTokenContext(index: $0, modelContext: context) }
            return Cue(source: source, key: "text", values: .init(FilledSlides.shared.words(raw, context: tokens), own.extras), title: FilledSlides.shared.name(raw, context: tokens), position: Cue.position(slide, of: slides.count))
        case .blank: return Cue(source: source, key: "text", values: .init(), title: item.title, kind: .black)
        case .missing: return nil
        }
    }
}
