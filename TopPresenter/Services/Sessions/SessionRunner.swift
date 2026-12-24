//
//  SessionRunner.swift
//  TopPresenter
//
//  THE one presenter for schedule sessions — ScheduleView and SchedulePreviewPanel
//  both drive this instead of calling pm.show* themselves. App-global: there is ONE
//  live output, so there is ONE running session, whichever tab controls it.
//
//  A session item expands into slides at PRESENT time (a song → its slides built
//  with the operator's current song options; bible/media/text → one slide), so
//  next/prev walk slide-by-slide through the whole service. Missing items (deleted
//  library content) are skipped by navigation but stay visible in the UI.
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

    // Wired once in TopPresenterApp.init — weak where the object also owns us.
    @ObservationIgnored weak var pm: PresentationManager?
    @ObservationIgnored weak var video: VideoPlayerService?
    @ObservationIgnored weak var audio: AudioPlayerManager?
    /// For resolving `{{…}}` tokens in session TEXT items (dynamic slides).
    @ObservationIgnored weak var searchIndex: SearchIndex?

    // MARK: Lifecycle

    /// Start a session; `index` starts it AT that item (a click on a row of
    /// a stopped session). The click used to start at item 1 and then jump, so
    /// item 1 went live first and its video or audio kept playing.
    func start(_ schedule: ServiceSchedule, at index: Int? = nil, context: ModelContext) {
        activeScheduleID = schedule.id
        slideIndex = 0
        isBetweenItems = false
        let count = schedule.sortedItems.count
        if let index, count > 0 {
            itemIndex = min(max(index, 0), count - 1)
        } else {
            itemIndex = 0
            // Land on the first presentable item.
            if slideCount(at: 0, in: schedule, context: context) == 0 {
                _ = advanceItem(direction: +1, in: schedule, context: context)
            }
        }
        presentCurrent(context: context)
    }

    func stop() {
        pm?.dropPendingSlide()
        activeScheduleID = nil
        itemIndex = 0
        slideIndex = 0
        isBetweenItems = false
    }

    /// Stop, and take off what the session put there: the slide, the video and
    /// the sound. The two Stop buttons did different things, and neither
    /// silenced a track the session had started.
    func stopAndClear() {
        stop()
        pm?.clearOutput()
        if let startedAudio, audio?.currentFileName == startedAudio { audio?.stop() }
        startedAudio = nil
    }

    /// The last sound a session started. By name: once it is over, another one
    /// started by hand is not the session's to stop.
    @ObservationIgnored private var startedAudio: String?

    // MARK: Navigation

    /// The slide of a song that was shown last, and in which item.
    @ObservationIgnored private var shownSlide: (item: UUID, song: UUID, slide: SongSlide)?

    /// A file was written over these songs.
    func songsWereReplaced(_ songs: Set<UUID>) {
        if let shownSlide, songs.contains(shownSlide.song) { self.shownSlide?.slide.place.forgetPart() }
    }

    /// The song may have been edited, or cut into other slides, since. By its
    /// number alone → went back to words that had been sung, or left some out.
    private func findSlideAgain(in schedule: ServiceSchedule, _ context: ModelContext) {
        let place = slidePosition(in: schedule, context)
        if place != slideIndex { slideIndex = place }
    }

    /// Which slide the session is at, of those the song has now.
    func slidePosition(in schedule: ServiceSchedule, _ context: ModelContext) -> Int {
        let items = schedule.sortedItems
        guard let shownSlide, !isBetweenItems, items.indices.contains(itemIndex), items[itemIndex].id == shownSlide.item,
              case .song(let song, let version) = SessionService.resolve(items[itemIndex], context: context),
              let place = SongSlideCache.slides(for: song, version: version ?? song.activeVersion).place(of: shownSlide.slide) else { return slideIndex }
        return place
    }

    func next(context: ModelContext) {
        guard let schedule = activeSchedule(context) else { return }
        findSlideAgain(in: schedule, context)
        if isBetweenItems {
            itemIndex -= 1
            guard advanceItem(direction: +1, in: schedule, context: context) else {
                itemIndex += 1   // nothing after the gap: stay in it
                return
            }
        } else if slideIndex + 1 < slideCount(at: itemIndex, in: schedule, context: context) {
            slideIndex += 1
        } else if !advanceItem(direction: +1, in: schedule, context: context) {
            return   // already at the end
        }
        presentCurrent(context: context)
    }

    func previous(context: ModelContext) {
        guard let schedule = activeSchedule(context) else { return }
        findSlideAgain(in: schedule, context)
        if isBetweenItems { slideIndex = 0 }
        if slideIndex > 0 {
            slideIndex -= 1
        } else if advanceItem(direction: -1, in: schedule, context: context) {
            // Entering the previous item from the back — land on its LAST slide.
            slideIndex = max(slideCount(at: itemIndex, in: schedule, context: context) - 1, 0)
        } else {
            return   // already at the start
        }
        presentCurrent(context: context)
    }

    /// The item the runner is on, by id. Positions shift when the running order
    /// is edited; ids do not.
    func currentItemID(context: ModelContext) -> UUID? {
        guard let schedule = activeSchedule(context) else { return nil }
        let items = schedule.sortedItems
        return !isBetweenItems && items.indices.contains(itemIndex) ? items[itemIndex].id : nil
    }

    /// Changes the running order, and stays on the item it was on. The runner
    /// knows only a position, so deleting or moving an item made another one
    /// current. When its own item goes, it stands in the gap that one left, and
    /// the gap is after the item before it wherever that goes.
    func reorder(_ schedule: ServiceSchedule, moving: Set<UUID> = [], context: ModelContext, _ change: () -> Void) {
        guard activeScheduleID == schedule.id else { return change() }
        let current = currentItemID(context: context)
        let before = schedule.sortedItems.prefix(itemIndex).map(\.id).last { !moving.contains($0) }
        change()
        let order = schedule.sortedItems.map(\.id)
        guard !order.isEmpty else { return stop() }
        if let current, let place = order.firstIndex(of: current) {
            itemIndex = place
            return
        }
        if !isBetweenItems { slideIndex = 0 }
        isBetweenItems = true
        itemIndex = before.flatMap(order.firstIndex).map { $0 + 1 } ?? 0
    }

    /// Jump straight to an item (running-order click); presents immediately.
    func jump(toItem index: Int, context: ModelContext) {
        guard let schedule = activeSchedule(context) else { return }
        let items = schedule.sortedItems
        guard !items.isEmpty else { return }
        itemIndex = min(max(index, 0), items.count - 1)
        slideIndex = 0
        presentCurrent(context: context)
    }

    // MARK: Presentation

    func presentCurrent(context: ModelContext) {
        guard let schedule = activeSchedule(context) else { return }
        let items = schedule.sortedItems
        guard itemIndex >= 0, itemIndex < items.count else { return }
        isBetweenItems = false
        present(item: items[itemIndex], slide: slideIndex, context: context)
    }

    /// One-shot: present an item OUTSIDE a running session (Show / double-click
    /// while not running) — same resolution + present path as the runner.
    func presentOnce(_ item: ScheduleItem, context: ModelContext) {
        present(item: item, slide: 0, context: context)
    }

    /// The text of an item was corrected: on the output too, if it is there.
    /// Being the current item was enough, and it was shown over a cleared or
    /// black output, or in place of a verse.
    func textChanged(of item: ScheduleItem, context: ModelContext) {
        guard case .text(let title, let content) = SessionService.resolve(item, context: context) else { return }
        pm?.refreshLiveSlide(item.id, title: title, subtitle: item.subtitle, content: content,
                             context: searchIndex.map { SlideTokenContext(index: $0, modelContext: context) })
    }

    /// How many slides an item expands to right now (0 = missing/unpresentable).
    func slideCount(of item: ScheduleItem, context: ModelContext) -> Int {
        switch SessionService.resolve(item, context: context) {
        case .song(let song, let version):
            return max(SongSlideCache.slides(for: song, version: version ?? song.activeVersion).count, 1)
        case .media(let media):
            // A PDF's pages are its slides: a session showed page 1 and → went
            // to the next item.
            return MediaKind(rawValue: media.mediaType) == .document ? max(pageCount(of: media), 1) : 1
        case .bible, .savedPassage, .text, .blank:
            return 1
        case .missing:
            return 0
        }
    }

    // MARK: - Internals

    /// PDF page counts by media id, so counting slides does not open the
    /// file on every render.
    @ObservationIgnored private var pageCounts: [UUID: Int] = [:]

    private func pageCount(of media: MediaItem) -> Int {
        if let known = pageCounts[media.id] { return known }
        guard let url = media.resolvedURL else { return 1 }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let count = PDFPageRenderer.pageCount(of: url)
        // Not a file that could not be read: it may be back in a moment.
        if count > 0 { pageCounts[media.id] = count }
        return count
    }

    private func activeSchedule(_ context: ModelContext) -> ServiceSchedule? {
        guard let id = activeScheduleID else { return nil }
        var d = FetchDescriptor<ServiceSchedule>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return (try? context.fetch(d))?.first
    }

    private func slideCount(at index: Int, in schedule: ServiceSchedule, context: ModelContext) -> Int {
        let items = schedule.sortedItems
        guard index >= 0, index < items.count else { return 0 }
        return slideCount(of: items[index], context: context)
    }

    /// Move itemIndex to the nearest presentable item in `direction`,
    /// skipping missing ones. Returns false when none exists.
    private func advanceItem(direction: Int, in schedule: ServiceSchedule, context: ModelContext) -> Bool {
        let items = schedule.sortedItems
        var idx = itemIndex + direction
        while idx >= 0 && idx < items.count {
            if slideCount(of: items[idx], context: context) > 0 {
                itemIndex = idx
                slideIndex = 0
                return true
            }
            idx += direction
        }
        return false
    }

    private func present(item: ScheduleItem, slide: Int, context: ModelContext) {
        guard let pm else { return }
        // Also for a blank on a black output, or a sound: a slide whose text was
        // still being fetched lit the projector up seconds later.
        pm.dropPendingSlide()
        shownSlide = nil
        switch SessionService.resolve(item, context: context) {
        case let .bible(passage): pm.show(passage)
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
            if MediaPresenter.present(mediaItem, pm: pm, video: video, audio: audio, page: slide),
               mediaItem.mediaType == MediaKind.audio.rawValue { startedAudio = audio.currentFileName }
            // The file may have been written again with more pages.
            if let live = pm.liveDocument, live.url == mediaItem.resolvedURL { pageCounts[mediaItem.id] = live.count }

        case let .text(title, content):
            // Live data in it is filled in now, as in a custom slide.
            pm.presentCustomSlide(title: title, subtitle: item.subtitle, content: content, slideID: item.id,
                                  context: searchIndex.map { SlideTokenContext(index: $0, modelContext: context) })

        case .blank:
            // Black is a slide of the session here, and a frozen output shows none.
            if !pm.isFrozen { pm.setBlack(true) }

        case .missing:
            break   // navigation skips these; a direct jump is a no-op
        }
    }
}
