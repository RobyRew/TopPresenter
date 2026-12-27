//
//  Cues.swift
//  TopPresenter
//
//  What comes next, and the two buttons that change what people see. There is
//  one output, so there is one next, whichever window or page is in front:
//  looking something up in the library does not move it. It is the slide after
//  the one on the screen, until another one is chosen.
//

import AppKit
import Observation
import SwiftData

@Observable
@MainActor
final class Cues {
    let pm: PresentationManager
    let runner: SessionRunner
    @ObservationIgnored let video: VideoPlayerService
    @ObservationIgnored let audio: AudioPlayerManager
    @ObservationIgnored let context: ModelContext

    /// Chosen by hand; nil: what follows.
    private(set) var chosen: CueSource?
    /// The slide of a song that was chosen, and the first verse of a passage of
    /// a service, to find it again when it is cut anew or corrected.
    @ObservationIgnored private var chosenSlide: SongSlide?
    @ObservationIgnored private var chosenSong: UUID?
    @ObservationIgnored private var chosenVerse: Int?
    /// A page offered it: another page may offer something else.
    @ObservationIgnored private var isOffered = false
    /// How often something was chosen by hand.
    @ObservationIgnored private(set) var choices = 0
    /// The pictures or slides the one on the screen was shown among, in the
    /// order of their page: what comes after one of them is the one beside it.
    private var row: [UUID] = []
    /// Those among which the next one was chosen. They are `row` once it is
    /// shown: with one list for both, a picture that was made next took the
    /// slides before and after it from the one on the screen.
    private var chosenRow: [UUID] = []
    /// Of files that are open and not in the library.
    @ObservationIgnored var guests: () -> [ModelContext] = { [] }
    /// What was shown last, and when.
    @ObservationIgnored private var lastShown: (source: CueSource, at: ContinuousClock.Instant)?
    /// How many verses go on a slide, as set now. Kept here because the store
    /// of settings tells nobody that it changed.
    var block = VerseCut.storedBlock

    init(pm: PresentationManager, runner: SessionRunner, video: VideoPlayerService, audio: AudioPlayerManager, context: ModelContext) {
        self.pm = pm
        self.runner = runner
        self.video = video
        self.audio = audio
        self.context = context
        pm.wordsOfNext = { [weak self] in self?.wordsOfNext ?? "" }
        pm.screens.following = { [weak self] source, step, row, isPressed in
            guard let self else { return nil }
            return isPressed ? self.runner.answering { self.cue(from: source, by: step, in: row) } : self.cue(from: source, by: step, in: row)
        }
    }

    // MARK: - What is on the screen

    /// Also after it was taken off: what comes next is counted from it.
    private var last: LiveContent? { pm.nextContent.isLive ? pm.nextContent : pm.hidden }

    /// Black or a sound of a service was the last thing shown: over a verse from
    /// the page of the Bible, the next verse followed and not the next item.
    private var isAtSilentItem: Bool { runner.silentAt != nil && runner.silentAt == pm.shows }

    private var placeOfService: CueSource? {
        guard let id = runner.activeScheduleID, let schedule = schedule(id) else { return nil }
        return runner.place(in: schedule, context: context).map { .service(id, $0) }
    }

    /// The slide on the screen, or the last one that was.
    var current: CueSource? {
        if isAtSilentItem, let placeOfService { return placeOfService }
        guard let last else { return placeOfService }
        if case .service(let id, let place)? = last.cue {
            // Ended: its slide may still be there, but nothing follows from it.
            guard !isEnded(id) else { return nil }
            return placeOfService ?? .service(id, place)
        }
        return source(of: last)
    }

    private func source(of last: LiveContent) -> CueSource? {
        switch last.source {
        case .song(let id?, let version):
            guard let song = song(id) else { return nil }
            let slides = slides(of: song, version)
            return slides.place(of: last.songSlide).map { .song(id, version: version, slide: $0) }
        case .bible(var anchor?, _):
            anchor.block = block
            return .verses(anchor)
        case .text(let id?): return .slide(id)
        case .document(_, let page, _): if case .media(let id, _)? = last.cue { return .media(id, page: page) } else { return nil }
        default: return last.cue
        }
    }

    /// The same, only while people can see it.
    var live: CueSource? {
        guard let last, pm.nextContent.isLive else { return nil }
        // A sound is heard, and the slide before it is what they see.
        guard isAtSilentItem, !pm.isBlackScreen else { return current }
        return last.cue?.service == nil ? source(of: last) : last.cue
    }

    // MARK: - What comes next

    var next: CueSource? { chosen.flatMap(exists) ?? following }

    /// After the one on the screen; nil: that was the last.
    var following: CueSource? {
        guard let current else { return nil }
        return slide(beside: current, by: 1) ?? due
    }

    private var preceding: CueSource? { current.flatMap { slide(beside: $0, by: -1) } }
    var canGoBack: Bool { (pm.nextContent.isLive || pm.hidden != nil || pm.isBlackScreen) && preceding != nil }

    /// The service it came from was ended meanwhile.
    private func isEnded(_ service: UUID) -> Bool { runner.activeScheduleID != service }

    /// Where the service goes on, while something else is on the screen.
    private var due: CueSource? {
        guard let id = runner.activeScheduleID, current?.service == nil, let schedule = schedule(id) else { return nil }
        return runner.following(in: schedule, context: context).map { .service(id, $0) }
    }

    func slide(beside source: CueSource, by step: Int) -> CueSource? {
        switch source {
        case .service(let id, let place):
            guard let schedule = schedule(id) else { return nil }
            // The runner knows of items that were deleted or moved meanwhile.
            if runner.place(in: schedule, context: context) == place || source == current {
                return (step > 0 ? runner.following(in: schedule, context: context) : runner.preceding(in: schedule, context: context)).map { .service(id, $0) }
            }
        case .song(let id, let version, _):
            // Of the one on the screen, by what was sung of it: it may be cut
            // another way now.
            if step > 0, let last, case .song(id, _) = last.source, source == current, let song = song(id) {
                return slides(of: song, version).following(last.songSlide).map { .song(id, version: version, slide: $0) }
            }
        default: break
        }
        return place(from: source, by: step, in: row(of: source))
    }

    /// By the library alone, wherever the service itself is. `row`: what a slide
    /// or a picture stands among.
    func place(from source: CueSource, by step: Int, in row: [UUID]) -> CueSource? {
        switch source {
        case .service(let id, let place):
            return schedule(id).flatMap { runner.place(beside: place, by: step, in: $0, context: context) }.map { .service(id, $0) }
        case .song(let id, let version, let slide):
            guard let song = song(id) else { return nil }
            let slides = slides(of: song, version)
            return slides.indices.contains(slide + step) ? .song(id, version: version, slide: slide + step) : nil
        case .verses(let anchor): return pm.verses(beside: anchor, by: step, in: home(of: anchor)).map(CueSource.verses)
        case .slide(let id): return neighbour(of: id, step, in: row) { customSlide($0) != nil }.map(CueSource.slide)
        case .media(let id, let page):
            if let item = media(id), (0..<runner.pageCount(of: item)).contains(page + step), item.mediaType == MediaKind.document.rawValue {
                return .media(id, page: page + step)
            }
            // A sound is not a step: the picture stays on the screen while it
            // plays, so the sound itself was what followed, again and again.
            guard let beside = neighbour(of: id, step, in: row, isThere: { media($0).map { $0.mediaType != MediaKind.audio.rawValue } ?? false }).flatMap(media) else { return nil }
            return .media(beside.id, page: step < 0 && beside.mediaType == MediaKind.document.rawValue ? runner.pageCount(of: beside) - 1 : 0)
        }
    }

    /// What stands around it, for going on from there.
    func row(of source: CueSource) -> [UUID] { source == chosen ? chosenRow : row }

    /// Past those that were deleted meanwhile: the first of them ended the row.
    private func neighbour(of id: UUID, _ step: Int, in row: [UUID], isThere: (UUID) -> Bool) -> UUID? {
        guard var place = row.firstIndex(of: id) else { return nil }
        repeat { place += step } while row.indices.contains(place) && !isThere(row[place])
        return row.indices.contains(place) ? row[place] : nil
    }

    /// Slides or pictures of a page were moved or added: what comes next is
    /// counted in the order that is seen there. `page` and `old`: all of them,
    /// whatever the filter shows. New ones belong to a row that was the whole
    /// page; one that was filtered, or a single file from the search, only
    /// changes its order. It became the page as soon as that was opened, and
    /// looking around changed what comes next.
    func reorder(_ page: [UUID], was old: [UUID]) {
        let places = Dictionary(page.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        func inOrder(_ row: [UUID]) -> [UUID] {
            if row == old { return page }
            var moved = row.compactMap { places[$0] }.sorted().makeIterator()
            return row.map { places[$0] == nil ? $0 : moved.next().map { page[$0] } ?? $0 }
        }
        let rows = (inOrder(row), inOrder(chosenRow))
        if rows.0 != row { row = rows.0 }
        if rows.1 != chosenRow { chosenRow = rows.1 }
        for (id, own) in pm.screens.own { pm.screens.reorder(inOrder(own.row.filter { !own.gone.contains($0) }), on: id) }
    }

    /// The quiet button beside the next slide: back to what follows, when
    /// something else was chosen, or on to the next item of the service.
    enum Jump {
        /// `resume`: to the service, from something that is not of it.
        case back(CueSource), resume(CueSource), on(CueSource)
        var source: CueSource { switch self { case .back(let source), .resume(let source), .on(let source): source } }
    }

    var jump: Jump? {
        if chosen != nil, let following, following != next { return .back(following) }
        if let due, due != next { return .resume(due) }
        guard let (id, place) = next?.service, let schedule = schedule(id),
              let item = runner.firstPlace(after: place.item, in: schedule, context: context) else { return nil }
        return .on(.service(id, item))
    }

    // MARK: - Choosing

    /// `slide`: of a song, to find it again; `row`: what it stands among.
    func choose(_ source: CueSource?, slide: SongSlide? = nil, among row: [UUID]? = nil) {
        let source = source.map(named)
        // The second click of a double click shows the slide, and is a click on
        // it too.
        if let source, let lastShown, lastShown.source == source, lastShown.at.duration(to: .now) < .seconds(NSEvent.doubleClickInterval) { return }
        // One that was found by a step from the one before is of the same row.
        let among = row ?? (source?.ownID.map { chosenRow.contains($0) } == true ? chosenRow : self.row)
        chosen = source == runner.answering { following } ? nil : source
        chosenRow = among
        remember(source, slide: slide)
        isOffered = false
        choices += 1
    }

    private func remember(_ source: CueSource?, slide: SongSlide?) {
        (chosenSlide, chosenSong, chosenVerse) = (nil, nil, nil)
        switch source {
        case .song(let id, let version, let place)?:
            guard let song = song(id) else { return }
            let slides = slides(of: song, version)
            (chosenSlide, chosenSong) = (slide ?? (slides.indices.contains(place) ? slides[place] : nil), id)
        case .service(let id, let place)?:
            guard let item = schedule(id)?.items.first(where: { $0.id == place.item }) else { return }
            switch SessionService.resolve(item, context: context) {
            case .song(let song, let version):
                let slides = SongSlideCache.slides(for: song, version: version ?? song.activeVersion)
                (chosenSlide, chosenSong) = (slides.indices.contains(place.slide) ? slides[place.slide] : nil, song.id)
            case .bible(let passage):
                let slides = pm.slides(of: passage)
                chosenVerse = slides.indices.contains(place.slide) ? slides[place.slide].firstNumber : nil
            default: break
            }
        default: break
        }
    }

    /// A song that is chosen without saying which arrangement is the one it
    /// opens with, by its name: the pages compare.
    private func named(_ source: CueSource) -> CueSource {
        guard case .song(let id, nil, let slide) = source, let song = song(id), let version = song.activeVersion else { return source }
        return .song(id, version: version.id, slide: slide)
    }

    /// Back or on with the keys while nothing is on the screen: whoever
    /// prepares does not put it on the projector.
    func moveChoice(by step: Int) {
        guard let beside = runner.answering({ next.flatMap { slide(beside: $0, by: step) } }) else { return }
        choose(beside)
    }

    /// A page with nothing on the screen and nothing chosen offers its first
    /// slide.
    func offer(_ source: CueSource, slide: SongSlide? = nil, among row: [UUID]? = nil) {
        guard current == nil, due == nil, chosen == nil || isOffered else { return }
        choose(source, slide: slide, among: row)
        isOffered = true
        choices -= 1
    }

    /// The page of a service offers the first slide of it. After "End the
    /// service" nothing is next, and its last slide is live.
    func offer(_ service: ServiceSchedule) {
        if pm.nextContent.isLive, pm.nextContent.cue?.service?.schedule == service.id { return }
        if let place = runner.following(in: service, context: context) { offer(.service(service.id, place)) } else { offerNothing() }
    }

    /// The page that is open has nothing to show. What the one before it offered
    /// is not next any more: it stayed so after the first words were written.
    func offerNothing() {
        guard current == nil, due == nil, chosen != nil, isOffered else { return }
        choose(nil)
        choices -= 1
    }

    /// The library changed, and with it perhaps what a page begins with. Nobody
    /// touched the page: what another one offered stays, and what is live is
    /// not gone on from.
    func offerAgain(_ service: ServiceSchedule) {
        guard mayOfferAgain, pm.hidden?.cue?.service?.schedule != service.id, next == nil || next?.service?.schedule == service.id else { return }
        offer(service)
    }

    func offerAgain(_ song: UUID, version: UUID?, slide: SongSlide) {
        func isOfIt(_ source: CueSource) -> Bool { if case .song(song, _, _) = source { true } else { false } }
        guard mayOfferAgain, next.map(isOfIt) ?? true else { return }
        offer(.song(song, version: version, slide: 0), slide: slide)
    }

    private var mayOfferAgain: Bool { !pm.nextContent.isLive }

    /// The same place in another translation. What a page only offered is still
    /// no more than that.
    func exchange(_ source: CueSource) {
        let wasOffered = isOffered
        choose(source)
        isOffered = wasOffered
    }

    // MARK: - Showing

    /// Space, Return, → and the button.
    func showNext() {
        guard let next = runner.answering({ next }) else { return }
        // The chosen one may be gone from the library: what follows is shown
        // then, and that stands in the row of the one on the screen.
        show(next, among: chosen.flatMap(exists) == nil ? nil : chosenRow)
    }

    /// ← and the button.
    func showPreceding() {
        guard let preceding = runner.answering({ canGoBack ? preceding : nil }) else { return }
        show(preceding, among: nil)
    }

    /// Now, whatever was next: a double click, ⌘⏎ in the search. It ends black,
    /// freeze and hidden words: what is shown is to be seen.
    @discardableResult
    func show(_ source: CueSource, among row: [UUID]? = nil) -> Bool {
        let source = named(source), isSound = isSound(source), before = self.row
        // A sound changes nothing on the screen, nor what stands beside the
        // slide that is there.
        if let row, !isSound { self.row = row }
        if pm.isFrozen, !isSound { pm.setFrozen(false) }
        pm.cueBeingShown = source
        defer { pm.cueBeingShown = nil }
        guard present(source) else {
            self.row = before
            return false
        }
        lastShown = (source, .now)
        chosen = nil
        chosenRow = []
        remember(nil, slide: nil)
        return true
    }

    private func isSound(_ source: CueSource) -> Bool {
        if case .media(let id, _) = source { return media(id)?.mediaType == MediaKind.audio.rawValue }
        guard let (id, place) = source.service, let item = schedule(id)?.items.first(where: { $0.id == place.item }),
              case .media(let file) = SessionService.resolve(item, context: context) else { return false }
        return file.mediaType == MediaKind.audio.rawValue
    }

    private func present(_ source: CueSource) -> Bool {
        switch source {
        case .service(let id, let place):
            guard let schedule = schedule(id) else { return false }
            return runner.show(place, of: schedule, context: context)
        case .song(let id, let version, let slide):
            guard let song = song(id) else { return false }
            let arrangement = arrangement(of: song, version), slides = SongSlideCache.slides(for: song, version: arrangement)
            guard !slides.isEmpty else {
                AppNotices.shared.refused(String(localized: "Acest cântec nu are versuri.", comment: "Empty"), song.title)
                return false
            }
            pm.show(slides[min(max(slide, 0), slides.count - 1)], of: song, version: arrangement)
        case .verses(let anchor):
            guard let passage = pm.passage(of: anchor, in: home(of: anchor))?.passage else { return false }
            pm.show(passage, anchor: anchor)
        case .slide(let id):
            guard let slide = customSlide(id) else { return false }
            let place = row.firstIndex(of: id) ?? 0
            pm.presentCustomSlide(title: slide.title, subtitle: slide.subtitle, content: slide.content, slideID: id, slideIndex: place,
                                  slideCount: max(row.count, 1), brought: slide.extras, context: tokens)
        case .media(let id, let page):
            guard let item = media(id) else { return false }
            guard MediaPresenter.present(item, pm: pm, video: video, audio: audio, page: page) else {
                MediaPresenter.reportUnavailable(item)
                return false
            }
        }
        return true
    }

    /// With its live data in them.
    func words(of slide: PresentationSlide) -> FilledSlides.Words {
        FilledSlides.shared.words(.init(title: slide.title, subtitle: slide.subtitle, content: slide.content), context: tokens)
    }

    /// What it is called where it is seen: with the date in its title.
    func title(of slide: PresentationSlide) -> String {
        let name = name(of: slide)
        return name.isEmpty ? slide.displayTitle : name
    }

    /// Empty: it has no words.
    private func name(of slide: PresentationSlide) -> String {
        FilledSlides.shared.name(.init(title: slide.title, subtitle: slide.subtitle, content: slide.content), context: tokens)
    }

    func wordsChanged(of slide: PresentationSlide) {
        pm.refreshLiveSlide(slide.id, title: slide.title, subtitle: slide.subtitle, content: slide.content, brought: slide.extras, context: tokens)
        // The text of a service that was made from it has words of its own, and
        // the look and the notes of the slide. It is live under its own name, or
        // on its way with live data.
        for cue in [last?.cue, pm.fillingCue] {
            guard case .service(let id, let place)? = cue, let item = schedule(id)?.items.first(where: { $0.id == place.item }),
                  item.itemType == "text", SessionService.payload(for: item).slideID == slide.id.uuidString else { continue }
            pm.refreshLiveSlide(item.id, brought: slide.extras)
        }
    }

    /// Where a slide takes its live data from.
    private var tokens: SlideTokenContext? { runner.searchIndex.map { SlideTokenContext(index: $0, modelContext: context) } }

    /// The words go and the background stays; again, and they are back.
    func toggleHidden() {
        if pm.nextContent.isLive || pm.isBlackScreen { return pm.clearOutput() }
        // Black or a sound of a service came after the words that come back: the
        // service goes on after that one still.
        let wasSilent = isAtSilentItem
        if pm.showHidden() {
            if wasSilent { runner.staysAtSilentItem() }
            return
        }
        // A video has to be played again. With nothing taken off there is nothing
        // to put back: the keys showed the black of a service once more.
        if let hidden = pm.hidden, let video = hidden.cue ?? current { show(video) }
    }

    /// Nothing is chosen, and nothing follows from what was shown before.
    func forget() {
        chosen = nil
        remember(nil, slide: nil)
        (row, chosenRow) = ([], [])
        pm.forgetHidden()
    }

    /// The service is over: what comes next is not taken from it any more. The
    /// picture stays.
    func endService() {
        runner.stop()
        if chosen?.service != nil { chosen = nil }
    }

    // MARK: - How a slide looks

    var nextCue: Cue? { next.flatMap(cue) }

    /// Verses that are drawn smaller than the size that is set.
    func isTooLong(_ source: CueSource?) -> Bool { if case .verses(let anchor)? = source { pm.isTooLong(source, in: home(of: anchor)) } else { false } }
    /// "As many as fit" is one, all through the chapter.
    func holdsOneVerse(_ source: CueSource?) -> Bool { if case .verses(let anchor)? = source { pm.holdsOneVerse(source, in: home(of: anchor)) } else { false } }

    /// Two lines of it at most, and no more of a verse than can be read at once.
    private var wordsOfNext: String {
        guard let cue = nextCue, cue.kind == .slide else { return "" }
        let words = cue.values.mainText.isEmpty ? cue.title : cue.values.mainText
        let start = words.split(separator: "\n").prefix(2).joined(separator: "\n")
        return start.count > 110 ? start.prefix(110).trimmingCharacters(in: .whitespaces) + "…" : start
    }

    func cue(_ source: CueSource) -> Cue? {
        switch source {
        case .service(let id, let place):
            guard let item = schedule(id)?.items.first(where: { $0.id == place.item }) else { return nil }
            return runner.cue(of: item, slide: place.slide, in: id, context: context)
        case .song(let id, let version, let slide):
            guard let song = song(id) else { return nil }
            let slides = slides(of: song, version)
            return slides.indices.contains(slide) ? Cue(source, slides[slide], of: song, version: arrangement(of: song, version)) : nil
        case .verses(let anchor):
            return pm.passage(of: anchor, in: home(of: anchor)).map { Cue(source, $0.passage, layout: pm.bibleMultiVerse) }
        case .slide(let id):
            guard let slide = customSlide(id) else { return nil }
            return Cue(source: source, key: "text", values: .init(words(of: slide), slide.extras), title: name(of: slide), position: row(of: source).firstIndex(of: id).map { Cue.position($0, of: row(of: source).count) } ?? "")
        case .media(let id, let page):
            return media(id).map { Cue(source, $0, page: page, contents: runner.contents(of: $0)) }
        }
    }

    /// Where a song stands among its own slides, from wherever it was shown,
    /// also after its words were taken off: the next chorus is the one after it.
    func lastPlace(of song: Song, version: SongVersion?, in slides: [SongSlide]) -> Int? {
        guard let last, case .song(let id, let arrangement) = last.source, id == song.id, arrangement == version?.id else { return nil }
        return slides.place(of: last.songSlide)
    }

    /// The part a key stands for, seen from where the song is. False: none does.
    func choosePart(_ key: String, of song: Song, version: SongVersion?) -> Bool {
        let slides = SongSlideCache.slides(for: song, version: version)
        guard let slide = slides.next(forKey: key, after: lastPlace(of: song, version: version, in: slides)) else { return false }
        choose(.song(song.id, version: version?.id, slide: slide), slide: slides[slide])
        return true
    }

    /// The same, only while people can see it.
    func livePlace(of song: Song, version: SongVersion?, in slides: [SongSlide]) -> Int? {
        pm.nextContent.isLive ? lastPlace(of: song, version: version, in: slides) : nil
    }

    /// Which of its slides comes next, chosen on its page or due in a service.
    func nextPlace(of song: Song, version: SongVersion?) -> Int? {
        switch next {
        case .song(song.id, version?.id, let slide): return slide
        case .service(let id, let place):
            guard let item = schedule(id)?.items.first(where: { $0.id == place.item }),
                  case .song(let found, let arrangement) = SessionService.resolve(item, context: context), found.id == song.id,
                  (arrangement ?? found.activeVersion)?.id == version?.id else { return nil }
            return place.slide
        default: return nil
        }
    }

    // MARK: - The library

    /// A chosen slide whose song or file is gone is not next any more; one of a
    /// song that was cut anew is found by its words.
    private func exists(_ source: CueSource) -> CueSource? {
        switch source {
        case .song(let id, let version, let slide):
            guard let song = song(id) else { return nil }
            let slides = slides(of: song, version)
            if let chosenSlide { return slides.place(of: chosenSlide).map { .song(id, version: version, slide: $0) } }
            return slides.indices.contains(slide) ? source : nil
        case .service(let id, let place):
            guard let item = schedule(id)?.items.first(where: { $0.id == place.item }) else { return nil }
            switch SessionService.resolve(item, context: context) {
            case .song(let song, let version):
                guard let chosenSlide, let slide = SongSlideCache.slides(for: song, version: version ?? song.activeVersion).place(of: chosenSlide) else { break }
                return .service(id, .init(item: place.item, slide: slide))
            case .bible(let passage):
                guard let chosenVerse, let slide = pm.slides(of: passage).firstIndex(where: { $0.lastNumber >= chosenVerse }) else { break }
                return .service(id, .init(item: place.item, slide: slide))
            default: break
            }
            return place.slide < runner.slideCount(of: item, context: context) ? source : nil
        case .verses(let anchor): return pm.cutAnew(anchor, block: block, in: home(of: anchor)).map(CueSource.verses)
        case .slide(let id): return customSlide(id) == nil ? nil : source
        case .media(let id, _): return media(id) == nil ? nil : source
        }
    }

    /// A file was written over these songs: their parts have other names.
    func songsWereReplaced(_ songs: Set<UUID>) {
        if let chosenSong, songs.contains(chosenSong) { chosenSlide?.place.forgetPart() }
    }

    private func arrangement(of song: Song, _ version: UUID?) -> SongVersion? {
        version.flatMap { id in song.versions.first { $0.id == id } } ?? song.activeVersion
    }
    private func slides(of song: Song, _ version: UUID?) -> [SongSlide] { SongSlideCache.slides(for: song, version: arrangement(of: song, version)) }

    private func song(_ id: UUID) -> Song? { row(id) }
    private func media(_ id: UUID) -> MediaItem? { row(id) }
    private func customSlide(_ id: UUID) -> PresentationSlide? { row(id) }
    func deck(ofSlide id: UUID) -> UUID? { customSlide(id)?.deckID }
    private func schedule(_ id: UUID) -> ServiceSchedule? { row(id) }

    /// What was read last. The next slide is asked for many times while a window
    /// is drawn, and each time was a question to the store.
    @ObservationIgnored private var rows: [UUID: any PersistentModel] = [:]
    /// Goes up with every change of the library: what comes next may look
    /// another way, or be gone.
    private(set) var revision = 0

    private func row<T: IdentifiableByUUID>(_ id: UUID) -> T? {
        _ = revision
        if let known = rows[id] as? T, known.modelContext != nil, !known.isDeleted { return known }
        let found = context.model(T.self, id: id) ?? guests().lazy.compactMap { $0.model(T.self, id: id) }.first
        rows[id] = found
        return found
    }

    /// The store of its translation.
    /// Where its translation is: the library, or a file that is open.
    private func home(of anchor: BibleLiveAnchor) -> ModelContext {
        // With no file open no row is read: a verse was the one thing next that
        // heard of no change.
        _ = revision
        let guests = guests()
        guard !guests.isEmpty, let id = anchor.moduleID, let module: BibleModule = row(id) else { return context }
        return module.modelContext ?? context
    }

    /// A file was opened or closed.
    func guestsChanged() {
        rows.removeAll()
        revision &+= 1
    }

    @ObservationIgnored private var watching: [any NSObjectProtocol] = []

    // MARK: - Before it is asked for

    /// The picture that comes next: a photo, or a page of a document.
    private var pictureOfNext: (url: URL, kind: String, page: Int)? {
        let file: MediaItem?, page: Int
        switch next {
        case .media(let id, let place)?: (file, page) = (media(id), place)
        case .service(let id, let place)?:
            guard let item = schedule(id)?.items.first(where: { $0.id == place.item }), item.itemType == "media",
                  case .media(let found) = SessionService.resolve(item, context: context) else { return nil }
            (file, page) = (found, place.slide)
        default: return nil
        }
        guard let file, let url = file.resolvedURL else { return nil }
        return (url, file.mediaType, page)
    }

    /// Read and drawn away from the main thread as soon as it is next. Show read
    /// the photo, or drew the page, while everybody waited for it.
    private func prepareNext() {
        let picture = withObservationTracking { pictureOfNext } onChange: { [weak self] in
            Task { @MainActor in self?.prepareNext() }
        }
        preparing?.cancel()
        guard let picture else { return }
        preparing = Task {
            // Not each page the arrows pass: Show waited for all of them.
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            switch MediaKind(rawValue: picture.kind) {
            case .image?: await Photos.prepared(picture.url)
            case .document?: await DocumentPages.prepared(url: picture.url, page: picture.page)
            default: break
            }
        }
    }
    @ObservationIgnored private var preparing: Task<Void, Never>?

    /// Once, for the one of the app. Rows are let go of before they are deleted
    /// or written again.
    func startWatching() {
        guard watching.isEmpty else { return }
        prepareNext()
        watching.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                let now = VerseCut.storedBlock
                if let self, self.block != now { self.block = now }
            }
        })
        for name in [Notification.Name.libraryDidChange, .libraryWillDelete, .songsWillBeReplaced, .bibleWillBeReplaced] {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.rows.removeAll()
                    self?.revision &+= 1
                }
            })
        }
    }

    isolated deinit { watching.forEach(NotificationCenter.default.removeObserver) }
}

extension LiveContent {
    /// As it was cut when it was shown.
    var songSlide: SongSlide {
        SongSlide(label: slide.subtitle, type: slide.sectionType, text: slide.mainText, index: slide.slideIndex, total: slide.slideCount, place: slide.place,
                  part: slide.part, language: slide.songLanguage)
    }
}

extension String {
    /// The first with words, without the sign of a list before it.
    nonisolated var firstLine: String {
        for line in split(whereSeparator: \.isNewline) {
            let words = line.drop { $0.isWhitespace || "•◦▪▫‣○●■□➢➤✓✔".contains($0) }
            if !words.isEmpty { return String(words) }
        }
        return ""
    }
}
