//
//  LibraryManager.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import SwiftData
import Observation

@Observable
final class LibraryManager {
    // MARK: - Bible State
    var selectedBibleModule: BibleModule? { didSet { bibleReadDate = selectedBibleModule?.importDate } }
    var selectedBook: BibleBook?
    var selectedChapter: BibleChapter? { didSet { refreshCachedVerses() } }
    var selectedVerses: [BibleVerse] = [] {
        didSet { selectedVerseIDs = Set(selectedVerses.map(\.id)) }
    }
    /// O(1) row-selection lookups — a chapter's rows must never scan the
    /// selection array per render (Psalmi 119 = 176 rows × every click).
    private(set) var selectedVerseIDs: Set<UUID> = []
    /// Cached sorted verses for the current chapter — avoids re-sorting on every access.
    private(set) var cachedSortedVerses: [BibleVerse] = []

    /// Whether a chapter exists on either side of the open one.
    ///
    /// STORED, not computed. Answering it means reading `module.books` and each
    /// candidate book's `chapters` — two to-many faults that materialise the
    /// whole translation's spine. The preview panel asks four times per render
    /// (button label, tint, disabled state, tooltip), so as computed properties
    /// they re-faulted that spine on every frame. They depend only on which
    /// chapter is open, so they are answered once, here, when that changes.
    private(set) var hasChapterAfter = false
    private(set) var hasChapterBefore = false

    private func refreshCachedVerses() {
        cachedSortedVerses = selectedChapter?.verses.sorted { $0.verseNumber < $1.verseNumber } ?? []
        hasChapterAfter = hasChapter(direction: 1)
        hasChapterBefore = hasChapter(direction: -1)
    }

    /// Goes up when the open translation was written behind this window.
    private(set) var bibleRevision = 0
    /// Its date when this window last read it (see `songRead`).
    @ObservationIgnored private var bibleReadDate: Date?

    /// After a change of the library: the open chapter as it is now. "Correct"
    /// wrote its verses and the names of the books, and the page went on with
    /// the old letters.
    func rereadSelectedBible() {
        guard let module = selectedBibleModule, let context = module.modelContext else { return }
        let id = module.id, before = bibleReadDate
        var descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let found = try? context.fetch(descriptor) else { return }
        guard let now = found.first else { return clearBibleSelection() }
        guard now.importDate != before else { return }
        bibleReadDate = now.importDate
        // What is fetched again has what the store has now.
        let books = now.books.map(\.id), verses = cachedSortedVerses.map(\.id)
        _ = try? context.fetch(FetchDescriptor<BibleBook>(predicate: #Predicate { books.contains($0.id) }))
        _ = try? context.fetch(FetchDescriptor<BibleVerse>(predicate: #Predicate { verses.contains($0.id) }))
        if let chapter = selectedChapter?.id { _ = try? context.fetch(FetchDescriptor<BibleChapter>(predicate: #Predicate { $0.id == chapter })) }
        VerseRunsCache.shared.forget()
        refreshCachedVerses()
        bibleRevision &+= 1
    }

    // MARK: - Dropping selections before a bulk delete
    //
    // These exist because a bulk delete runs as SQL (`delete(model:where:)`),
    // which never touches the objects it removes. Fetches see the change at
    // once, so `@Query` and the sidebars are fine — but a selection held HERE
    // is a strong reference to a row that no longer exists, and reading a
    // property off it afterwards is undefined at best.
    //
    // Always call these BEFORE the delete starts, while the objects are still
    // valid. `LibraryTaskRunner` does exactly that, so no call site has to
    // remember to.

    /// Forget whatever Bible passage is open.
    func clearBibleSelection() {
        selectedVerses = []
        selectedChapter = nil
        selectedBook = nil
        selectedBibleModule = nil
    }

    /// Forget whatever song is open. Not the editor: a song that is open in one
    /// is never deleted, and a new song in it is not the selected one. Closing
    /// it here threw away what was typed when another window deleted the song
    /// selected in this one.
    func clearSongSelection() {
        selectedSongVersion = nil
        selectedSong = nil
    }

    // MARK: - Song State
    var selectedSong: Song?
    var selectedSongVersion: SongVersion?
    /// The song-LIBRARY browser's live filter text (global search lives in ⌘K).
    /// Shared so that a click on the author in the detail searches for it.
    var songLibraryQuery: String = ""
    /// The list shows only songs that have this.
    var songTrait: SongTrait?

    /// Lists the songs that have something in common with the selected one. As
    /// words to search for, a theme or a songbook found nothing: the words of
    /// a song are its lyrics, titles and authors.
    func listSongs(with trait: SongTrait) {
        songLibraryQuery = ""
        songTrait = trait
    }

    /// When set, the window opens the song editor.
    var songEditor: SongEditRequest?
    /// The new songs this window asked for: once saved, they are opened here.
    @ObservationIgnored private var newSongs: Set<UUID> = []

    func newSong() {
        let request = SongEditRequest(collection: songCollectionFilter)
        newSongs.insert(request.id)
        songEditor = request
    }

    func songWasMade(_ song: UUID, for request: UUID, in context: ModelContext) {
        guard newSongs.remove(request) != nil, let song = context.currentSong(song) else { return }
        openSong(song)
    }

    // MARK: - Presentations and media

    /// The PDF or PowerPoint file that is open among the presentations, or the
    /// presentation made of slides; nil: one's own slides.
    var openDeck: UUID?
    /// The slide that is open to be changed.
    var openSlide: UUID?
    /// The picture, video or sound that is open; nil: all of them.
    var openMedia: UUID?
    var mediaLibraryQuery = ""

    /// PDFs and PowerPoint files are presentations, the rest is media.
    func open(_ item: MediaItem) {
        if item.mediaType == MediaKind.document.rawValue { openDeck = item.id; openSlide = nil } else { openMedia = item.id }
    }

    /// The collection the Songs list shows (nil = all of them).
    var songCollectionFilter: UUID?

    // MARK: - Schedule State
    /// The session highlighted in the Schedule view — drives the tab title.
    var selectedSchedule: ServiceSchedule?

    /// The item its page is asked to go to.
    var serviceItemToOpen: UUID?

    /// By its id, in the store of this window.
    func openService(_ id: UUID, in context: ModelContext) {
        if selectedSchedule?.id != id { selectedSchedule = context.model(ServiceSchedule.self, id: id) }
    }

    // MARK: - Bible Navigation
    /// Switch translation while staying on the same passage where possible.
    /// Fallback chain: same book+chapter+verse → same book, first verse →
    /// first book, first verse. Missing pieces in the new module are dropped.
    func selectModule(_ module: BibleModule) {
        let wantBook = selectedBook?.bookNumber
        let wantCanon = selectedBook?.canonicalNumber
        let wantChapter = selectedChapter?.chapterNumber
        // What one translation prints as 16 and 17 is "16-17" in another.
        let wantVerses = VerseNumbers(selectedVerses.map(\.numbers))

        selectedBibleModule = module

        let books = module.books.sorted { $0.bookNumber < $1.bookNumber }
        guard !books.isEmpty else {
            selectedBook = nil; selectedChapter = nil; selectedVerses = []
            return
        }
        // The same BOOK, identified by name (see BibleBook.canonicalNumber);
        // the raw number only when the book cannot be identified. Else the
        // first book.
        let match = module.book(canon: wantCanon, number: wantBook)
        let book = match ?? books[0]
        let keptBook = match != nil
        selectedBook = book

        let chapters = book.sortedChapters
        guard !chapters.isEmpty else {
            selectedChapter = nil; selectedVerses = []
            return
        }
        // Same chapter only if we kept the same book, else first chapter.
        let chapter = (keptBook ? chapters.first { $0.chapterNumber == wantChapter } : nil) ?? chapters[0]
        let keptChapter = keptBook && (chapter.chapterNumber == wantChapter)
        selectedChapter = chapter

        let verses = chapter.sortedVerses
        // Those that were marked, where it has them. Where none was, none is: with
        // the first one marked, "Add to the service" took that instead of the
        // chapter.
        selectedVerses = keptChapter ? wantVerses.map { verses.filter($0.includes) } ?? [] : []
    }

    /// The translation that was open last, whatever the window starts with:
    /// ⌘K found no passage in a window that had not shown the Bible yet.
    func openRememberedTranslation(in context: ModelContext, defaults: UserDefaults = .standard) {
        guard selectedBibleModule == nil, defaults.object(forKey: "rememberLastModule") as? Bool ?? true,
              let name = defaults.string(forKey: "defaultBibleModuleName"), !name.isEmpty else { return }
        var remembered = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.name == name })
        remembered.fetchLimit = 1
        if let module = (try? context.fetch(remembered))?.first { selectModule(module) }
    }

    func selectBook(_ book: BibleBook) {
        selectedBook = book
        selectedChapter = nil
        selectedVerses = []
    }

    func selectChapter(_ chapter: BibleChapter) {
        selectedChapter = chapter
        selectedVerses = []
    }

    func toggleVerseSelection(_ verse: BibleVerse) {
        if let index = selectedVerses.firstIndex(where: { $0.id == verse.id }) {
            selectedVerses.remove(at: index)
        } else {
            selectedVerses.append(verse)
        }
        // Keep sorted by verse number
        selectedVerses.sort { $0.verseNumber < $1.verseNumber }
        verseAnchor = verse.id
    }

    /// Where ⇧ extends the selection from: the verse last chosen on its own.
    /// One that is no longer selected does not count (`anchorIndex`).
    private var verseAnchor: UUID?

    private func anchorIndex(in verses: [BibleVerse]) -> Int? {
        let anchor = selectedVerses.first { $0.id == verseAnchor } ?? selectedVerses.first
        return verses.firstIndex { $0.id == anchor?.id }
    }

    /// ⇧-click: everything from there to this verse.
    func extendVerseSelection(to verse: BibleVerse) {
        let verses = cachedSortedVerses
        guard let to = verses.firstIndex(where: { $0.id == verse.id }), let from = anchorIndex(in: verses) else { return selectVerse(verse) }
        verseAnchor = verses[from].id
        selectedVerses = Array(verses[min(from, to)...max(from, to)])
    }

    /// ↑ and ↓, with ⇧ moving the end that is not the anchor. The verse that
    /// was moved to.
    func moveVerseSelection(_ delta: Int, extending: Bool) -> BibleVerse? {
        let verses = cachedSortedVerses
        guard !verses.isEmpty else { return nil }
        let last = verses.firstIndex { $0.id == selectedVerses.last?.id }
        let isUpwards = extending && last != nil && anchorIndex(in: verses) == last
        let end = isUpwards ? verses.firstIndex { $0.id == selectedVerses.first?.id } : last
        let verse = verses[min(max((end ?? -1) + delta, 0), verses.count - 1)]
        if extending { extendVerseSelection(to: verse) } else { selectVerse(verse) }
        return verse
    }

    func selectVerse(_ verse: BibleVerse) {
        selectedVerses = [verse]
        verseAnchor = verse.id
    }

    func clearVerseSelection() {
        selectedVerses = []
    }

    /// The selected verses as the output would show them.
    var selectedPassage: BiblePassage? {
        BiblePassage(module: selectedBibleModule, book: selectedBook, chapter: selectedChapter, verses: selectedVerses)
    }

    // MARK: - Cross-Chapter Navigation

    /// Whether a chapter exists on `direction`'s side of the open one — in the
    /// same book, else in the neighbouring book.
    ///
    /// Called only from `refreshCachedVerses`, i.e. once per chapter change.
    private func hasChapter(direction: Int) -> Bool {
        guard let chapter = selectedChapter, let book = chapter.book else { return false }
        let chapters = book.sortedChapters
        if let idx = chapters.firstIndex(where: { $0.id == chapter.id }) {
            let next = idx + direction
            if next >= 0, next < chapters.count { return true }
        }
        guard let module = book.module else { return false }
        let books = module.books.sorted { $0.bookNumber < $1.bookNumber }
        guard let bookIdx = books.firstIndex(where: { $0.id == book.id }) else { return false }
        let neighbour = bookIdx + direction
        guard neighbour >= 0, neighbour < books.count else { return false }
        return !books[neighbour].chapters.isEmpty
    }

    /// The chapter after the open one, or before it, across the books.
    func openChapter(_ direction: Int) {
        guard let chapter = selectedChapter, let book = chapter.book else { return }
        let chapters = book.sortedChapters
        if let place = chapters.firstIndex(where: { $0.id == chapter.id }), chapters.indices.contains(place + direction) {
            return selectChapter(chapters[place + direction])
        }
        let books = (book.module?.books ?? []).sorted { $0.bookNumber < $1.bookNumber }
        guard let place = books.firstIndex(where: { $0.id == book.id }), books.indices.contains(place + direction) else { return }
        let beside = books[place + direction].sortedChapters
        guard let next = direction > 0 ? beside.first : beside.last else { return }
        selectedBook = books[place + direction]
        selectChapter(next)
    }

    /// Verses found somewhere else (the search, the field above the books, a
    /// cross reference): their chapter is opened and they are marked in it.
    /// The first that was asked for, where the chapter has none of them.
    func openVerses(_ numbers: VerseNumbers?, in chapter: BibleChapter) {
        guard let book = chapter.book else { return }
        if let module = book.module, module.id != selectedBibleModule?.id { selectedBibleModule = module }
        selectedBook = book
        selectChapter(chapter)
        if let numbers { selectedVerses = cachedSortedVerses.filter(numbers.includes) }
        verseAnchor = selectedVerses.first?.id
        verseRevealSerial &+= 1
    }
    /// Goes up to bring the marked verses into view.
    private(set) var verseRevealSerial = 0

    // MARK: - Song Navigation
    /// Open the editor on a song: on its original arrangement and first
    /// section, unless others are named.
    func editSong(_ song: Song, version: SongVersion? = nil, section: String? = nil) {
        songEditor = SongEditRequest(song: song.id, version: version?.id, section: section)
    }

    /// Bumped by `openSong`: the Songs list scrolls to the selection on every
    /// bump, including when the song opened is the one already selected (the
    /// selection does not change then, so nothing else tells the list).
    private(set) var songRevealSerial = 0
    /// Until the list has taken it: the page may not be there yet.
    @ObservationIgnored var songToReveal: UUID?

    /// Select a song from OUTSIDE the Songs list (⌘K, Spotlight, a file) and
    /// have the list bring it into view.
    func openSong(_ song: Song) {
        selectSong(song)
        songToReveal = song.id
        songRevealSerial &+= 1
    }

    /// Goes up when the open song was written behind this window. SwiftUI is
    /// not told of that, so what shows the song is made again.
    private(set) var songRevision = 0
    /// The open song as this window last read it. The windows share the song
    /// object: read again for the first of them, it is the new one already when
    /// the next one compares.
    @ObservationIgnored private var songRead: SongReading?

    /// Not its date alone: "Correct" and "Move all songs to" leave that as it
    /// is.
    private struct SongReading: Equatable {
        let date: Date, names: [String], collection: UUID?, words: Int

        init(_ song: Song, _ version: SongVersion?) {
            (date, names, collection) = (song.modifiedDate, [song.title, song.author, song.songbook?.name ?? ""], song.collection?.id)
            words = SongSlideCache.contentHash(song: song, version: version)
        }
    }

    /// After a change of the library: the open song as it is now.
    func rereadSelectedSong() {
        guard let song = selectedSong else { return }
        let shown = selectedSongVersion?.id, before = songRead
        guard song.modelContext?.currentSong(song.id) != nil else { return clearSongSelection() }
        let version = song.versions.first { $0.id == shown }, now = SongReading(song, version ?? song.activeVersion)
        guard version == nil || now != before else { return }
        songRead = now
        selectedSongVersion = version ?? song.activeVersion
        songRevision &+= 1
    }

    func selectSong(_ song: Song) {
        song.modelContext?.currentSong(song.id)
        selectedSong = song
        selectedSongVersion = song.activeVersion
        songRead = SongReading(song, selectedSongVersion)
    }

    func selectSongVersion(_ version: SongVersion) {
        selectedSongVersion = version
        if let selectedSong { songRead = SongReading(selectedSong, version) }
    }

    /// The song to take again after an import wrote over it, and which of its
    /// arrangements was open.
    @ObservationIgnored private var songBeingReplaced: (song: UUID, version: UUID?)?

    /// An import is about to write over these songs: the rows of the open one
    /// are let go of until that is done.
    func songsWillBeReplaced(_ songs: Set<UUID>) {
        guard let song = selectedSong, songs.contains(song.id) else { return }
        songBeingReplaced = (song.id, selectedSongVersion?.id)
        clearSongSelection()
    }

    /// The same song, arrangement and slide as before. Selected anew it was back
    /// on its first slide, and → put the second one on the projector.
    func songsWereReplaced(in context: ModelContext) {
        guard let kept = songBeingReplaced else { return }
        songBeingReplaced = nil
        guard selectedSong == nil, let song = context.currentSong(kept.song) else { return }
        selectedSong = song
        selectedSongVersion = song.versions.first { $0.id == kept.version } ?? song.activeVersion
        songRead = SongReading(song, selectedSongVersion)
        songRevision &+= 1
    }
}
