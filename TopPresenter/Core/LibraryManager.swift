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
    var selectedBibleModule: BibleModule?
    var selectedBook: BibleBook?
    var selectedChapter: BibleChapter? {
        didSet {
            if selectedChapter?.id != oldValue?.id { autoFillPageStarts.removeAll() }
            refreshCachedVerses()
        }
    }
    /// First verses of the auto-fill pages stepped forward from in this
    /// chapter, so ← returns to the page that was shown. Stepping back by the
    /// CURRENT page's size refilled a page that had never been shown.
    @ObservationIgnored private var autoFillPageStarts: [UUID] = []
    var selectedVerses: [BibleVerse] = [] {
        didSet { selectedVerseIDs = Set(selectedVerses.map(\.id)) }
    }
    /// O(1) row-selection lookups — a chapter's rows must never scan the
    /// selection array per render (Psalmi 119 = 176 rows × every click).
    private(set) var selectedVerseIDs: Set<UUID> = []
    /// When true, verse selection auto-updates when presentation settings change.
    var isAutoFillActive: Bool = false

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
    private(set) var canAdvanceToNextChapter = false
    private(set) var canReturnToPreviousChapter = false

    private func refreshCachedVerses() {
        cachedSortedVerses = selectedChapter?.verses.sorted { $0.verseNumber < $1.verseNumber } ?? []
        canAdvanceToNextChapter = hasChapter(direction: 1)
        canReturnToPreviousChapter = hasChapter(direction: -1)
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
        isAutoFillActive = false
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

    /// When set, the Songs view presents the song editor.
    var songEditor: SongEditRequest?

    // Selected slide (version-aware; drives the sidebar preview + projection from the filmstrip).
    /// nil: none, which is not the same as one without words.
    private(set) var selectedSongSlide: SongSlide?

    /// The custom slide being edited, by id: a position goes stale when one is
    /// deleted or added.
    var selectedSlideID: UUID?

    // MARK: - Media State
    /// The media item highlighted in the Media view — drives the tab title and
    /// the right panel's preview + prev/next stepping.
    var selectedMediaItem: MediaItem?
    /// Media grid search — on the manager so the panel steps the SAME filtered
    /// ordering the grid shows (mirrors songLibraryQuery).
    var mediaLibraryQuery: String = ""
    /// The frame under the audition scrubber, for the right panel's preview.
    ///
    /// The panel cannot simply show the audition player: only the most recently
    /// created `AVPlayerLayer` for a given `AVPlayer` actually draws, so a second
    /// surface would blank the one the operator is scrubbing. A still generated
    /// at the scrub position is the honest way to keep the preview in step —
    /// otherwise it sits on the poster frame while the video moves underneath it.
    /// Nil whenever there is nothing auditioning.
    var mediaScrubFrame: NSImage?

    /// The collection the Songs list shows (nil = all of them).
    var songCollectionFilter: UUID?

    // MARK: - Schedule State
    /// The session highlighted in the Schedule view — drives the tab title.
    var selectedSchedule: ServiceSchedule?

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
        isAutoFillActive = false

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
        if keptChapter, let wantVerses {
            let kept = verses.filter(wantVerses.includes)
            selectedVerses = kept.isEmpty ? Array(verses.prefix(1)) : kept
        } else {
            // Different book/chapter → land on the first available verse.
            selectedVerses = Array(verses.prefix(1))
        }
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
        isAutoFillActive = false
    }

    func selectChapter(_ chapter: BibleChapter) {
        selectedChapter = chapter
        selectedVerses = []
        isAutoFillActive = false
    }

    func toggleVerseSelection(_ verse: BibleVerse) {
        isAutoFillActive = false
        autoFillPageStarts.removeAll()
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
        isAutoFillActive = false
        autoFillPageStarts.removeAll()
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

    /// A selection made by hand ends the run of auto-fill pages: the page
    /// starts remembered for ← belong to that run. Kept, a click on verse 20
    /// followed by auto-fill and ← went back to a page from before the click.
    func selectVerse(_ verse: BibleVerse) {
        isAutoFillActive = false
        autoFillPageStarts.removeAll()
        selectedVerses = [verse]
        verseAnchor = verse.id
    }

    func clearVerseSelection() {
        isAutoFillActive = false
        autoFillPageStarts.removeAll()
        selectedVerses = []
    }

    /// The selected verses as the output would show them.
    var selectedPassage: BiblePassage? {
        BiblePassage(module: selectedBibleModule, book: selectedBook, chapter: selectedChapter, verses: selectedVerses)
    }

    /// Navigate to previous/next verse in the current chapter.
    /// When auto-fill is active, jumps by the full block size (number of selected verses).
    func navigateVerse(direction: Int) {
        guard selectedChapter != nil else { return }
        let sorted = cachedSortedVerses
        guard !sorted.isEmpty else { return }

        if isAutoFillActive {
            let blockSize = max(selectedVerses.count, 1)
            guard let firstVerse = selectedVerses.first,
                  let startIdx = sorted.firstIndex(where: { $0.id == firstVerse.id }) else { return }

            let newStart: Int
            if direction > 0 {
                newStart = startIdx + blockSize
                // Past end of chapter — caller should handle cross-chapter via
                // canAdvanceToNextChapter / advanceToNextChapter
                if newStart >= sorted.count { return }
                autoFillPageStarts.append(sorted[startIdx].id)
            } else {
                // Before start of chapter — caller should handle via
                // canReturnToPreviousChapter / returnToPreviousChapter. Only
                // from the FIRST verse: a page starting at verse 3 used to
                // cross into the previous chapter, and 1-2 could not be reached.
                guard startIdx > 0 else { return }
                var previous: Int?
                while let id = autoFillPageStarts.popLast() {
                    if let i = sorted.firstIndex(where: { $0.id == id }), i < startIdx { previous = i; break }
                }
                newStart = previous ?? max(startIdx - blockSize, 0)
            }
            selectedVerses = [sorted[newStart]]
            // Don't clear isAutoFillActive — the view re-runs autoFill after this
        } else {
            let anchor = direction > 0 ? selectedVerses.last : selectedVerses.first
            guard let anchorVerse = anchor,
                  let currentIndex = sorted.firstIndex(where: { $0.id == anchorVerse.id }) else {
                if let first = sorted.first, direction > 0 {
                    selectedVerses = [first]
                } else if let last = sorted.last, direction < 0 {
                    selectedVerses = [last]
                }
                return
            }

            let newIndex = currentIndex + direction
            guard newIndex >= 0, newIndex < sorted.count else { return }
            selectedVerses = [sorted[newIndex]]
        }
    }

    func canNavigateVerse(direction: Int) -> Bool {
        guard selectedChapter != nil else { return false }
        let sorted = cachedSortedVerses
        guard !sorted.isEmpty else { return false }

        if isAutoFillActive {
            let blockSize = max(selectedVerses.count, 1)
            guard let firstVerse = selectedVerses.first,
                  let startIdx = sorted.firstIndex(where: { $0.id == firstVerse.id }) else { return false }
            return direction > 0 ? startIdx + blockSize < sorted.count : startIdx > 0
        }

        let anchor = direction > 0 ? selectedVerses.last : selectedVerses.first
        guard let anchorVerse = anchor,
              let currentIndex = sorted.firstIndex(where: { $0.id == anchorVerse.id }) else {
            return true
        }
        let newIndex = currentIndex + direction
        return newIndex >= 0 && newIndex < sorted.count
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

    /// Advance to the first verse of the next chapter (same book or next book).
    /// Keeps isAutoFillActive so the view can re-run autoFill.
    func advanceToNextChapter() {
        guard let chapter = selectedChapter, let book = chapter.book else { return }
        let chapters = book.sortedChapters

        if let idx = chapters.firstIndex(where: { $0.id == chapter.id }), idx + 1 < chapters.count {
            let next = chapters[idx + 1]
            selectedChapter = next
            selectedVerses = cachedSortedVerses.first.map { [$0] } ?? []
            // Keep isAutoFillActive — view will re-run autoFill
            return
        }
        // Next book's first chapter
        if let module = book.module {
            let books = module.books.sorted { $0.bookNumber < $1.bookNumber }
            if let bookIdx = books.firstIndex(where: { $0.id == book.id }),
               bookIdx + 1 < books.count {
                let nextBook = books[bookIdx + 1]
                selectedBook = nextBook
                if let firstChapter = nextBook.sortedChapters.first {
                    selectedChapter = firstChapter
                    selectedVerses = cachedSortedVerses.first.map { [$0] } ?? []
                }
            }
        }
    }

    /// Return to the last verse(s) of the previous chapter.
    /// Keeps isAutoFillActive so the view can re-run autoFill.
    func returnToPreviousChapter() {
        guard let chapter = selectedChapter, let book = chapter.book else { return }
        let chapters = book.sortedChapters

        // The last PAGE, not the last verse alone: auto-fill refills forward
        // from the selection, so starting at the last verse showed one verse.
        let block = max(selectedVerses.count, 1)
        func selectLastPage() {
            let verses = cachedSortedVerses
            selectedVerses = verses.isEmpty ? [] : [verses[max(verses.count - block, 0)]]
        }
        if let idx = chapters.firstIndex(where: { $0.id == chapter.id }), idx - 1 >= 0 {
            let prev = chapters[idx - 1]
            selectedChapter = prev
            selectLastPage()
            return
        }
        // Previous book's last chapter
        if let module = book.module {
            let books = module.books.sorted { $0.bookNumber < $1.bookNumber }
            if let bookIdx = books.firstIndex(where: { $0.id == book.id }),
               bookIdx - 1 >= 0 {
                let prevBook = books[bookIdx - 1]
                selectedBook = prevBook
                if let lastChapter = prevBook.sortedChapters.last {
                    selectedChapter = lastChapter
                    selectLastPage()
                }
            }
        }
    }

    /// Selects as many verses as go into the box, from the first one selected.
    func autoFillVerses(in box: VerseBoxMeasure) {
        let verses = cachedSortedVerses
        guard selectedChapter != nil, !verses.isEmpty else { return }
        let start = firstSelectedIndex(in: verses)
        selectedVerses = Array(verses[start..<min(start + max(versesThatFit(box), 1), verses.count)])
        isAutoFillActive = true
    }

    /// How many verses go into the box, from the first one selected.
    func versesThatFit(_ box: VerseBoxMeasure) -> Int {
        let verses = cachedSortedVerses
        guard let chapter = selectedChapter, !verses.isEmpty else { return 0 }
        let start = firstSelectedIndex(in: verses)
        // Asked several times while the panel is drawn, and each answer sets
        // the text once per verse.
        let key = FitKey(chapter: chapter.id, start: start, count: verses.count, box: box)
        if let fitCache, fitCache.key == key { return fitCache.value }
        var words = BiblePassage.Words(verses: [], reference: "")
        var fitting = 0
        for verse in verses[start...] {
            words.verses.append(.init(number: verse.numberLabel, text: verse.text))
            guard box.fits(words) else { break }
            fitting = words.verses.count
        }
        fitCache = (key, fitting)
        return fitting
    }

    private func firstSelectedIndex(in verses: [BibleVerse]) -> Int {
        selectedVerses.first.flatMap { first in verses.firstIndex { $0.id == first.id } } ?? 0
    }

    private struct FitKey: Hashable {
        let chapter: UUID
        let start: Int, count: Int
        let box: VerseBoxMeasure
    }
    @ObservationIgnored private var fitCache: (key: FitKey, value: Int)?

    // MARK: - Song Navigation
    /// Open the editor on a song: on its original arrangement and first
    /// section, unless others are named.
    func editSong(_ song: Song, version: SongVersion? = nil, section: String? = nil) {
        guard !SongEditing.refusesChange(of: song.id) else { return }
        songEditor = SongEditRequest(song: song.id, version: version?.id, section: section)
    }

    /// Bumped by `openSong`: the Songs list scrolls to the selection on every
    /// bump, including when the song opened is the one already selected (the
    /// selection does not change then, so nothing else tells the list).
    private(set) var songRevealSerial = 0

    /// Select a song from OUTSIDE the Songs list (⌘K, Spotlight, a file) and
    /// have the list bring it into view.
    func openSong(_ song: Song) {
        selectSong(song)
        songRevealSerial &+= 1
    }

    /// Goes up when the open song was written behind this window. SwiftUI is
    /// not told of that, so what shows the song is made again.
    private(set) var songRevision = 0
    /// The date of the open song when this window last read it. The windows
    /// share the song object: read again for the first of them, it has the new
    /// date already when the next one compares.
    @ObservationIgnored private var songReadDate: Date?

    /// After a change of the library: the open song as it is now.
    func rereadSelectedSong() {
        guard let song = selectedSong else { return }
        let shown = selectedSongVersion?.id, before = songReadDate
        guard song.modelContext?.currentSong(song.id) != nil else { return clearSongSelection() }
        let version = song.versions.first { $0.id == shown }
        guard version == nil || song.modifiedDate != before else { return }
        songReadDate = song.modifiedDate
        selectedSongVersion = version ?? song.activeVersion
        songRevision &+= 1
    }

    func selectSong(_ song: Song) {
        song.modelContext?.currentSong(song.id)
        selectedSong = song
        songReadDate = song.modifiedDate
        selectedSongVersion = song.activeVersion
        selectedSongSlide = nil
    }

    func selectSongVersion(_ version: SongVersion) {
        selectedSongVersion = version
        selectedSongSlide = nil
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
        songReadDate = song.modifiedDate
        selectedSongVersion = song.versions.first { $0.id == kept.version } ?? song.activeVersion
        selectedSongSlide?.place.forgetPart()
        songRevision &+= 1
    }

    /// Select a built slide (from the filmstrip) for preview/projection.
    func select(_ slide: SongSlide?) { selectedSongSlide = slide }

    /// Which of `slides` is the selected one; nil without slides, the first
    /// with nothing selected.
    func songSlidePosition(in slides: [SongSlide]) -> Int? {
        guard let selectedSongSlide else { return slides.isEmpty ? nil : 0 }
        return slides.place(of: selectedSongSlide)
    }

    // MARK: - Private Helpers
}
