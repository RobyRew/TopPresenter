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

    /// Forget whatever song is open, including anything the editor is holding.
    func clearSongSelection() {
        songToEdit = nil
        songEditIsNew = false
        songEditVersionID = nil
        songEditSectionKey = nil
        selectedSongVersion = nil
        selectedSong = nil
        selectedSongCollection = nil
    }

    // MARK: - Song State
    var selectedSongCollection: SongCollection?
    var selectedSong: Song?
    var selectedSongVersion: SongVersion?
    /// The song-LIBRARY browser's live filter text (global search lives in ⌘K).
    /// Shared so clickable chips in the detail can search by tag/source.
    var songLibraryQuery: String = ""

    /// When set, the Songs view presents the visual song editor for this song.
    var songToEdit: Song?
    /// When opening the editor from a specific slide, open this version and focus this section.
    var songEditVersionID: UUID?
    var songEditSectionKey: String?
    /// The song in `songToEdit` was created by „Cântec nou" and has never been
    /// saved by hand. Cancelling the editor DELETES it — reverting an empty song
    /// to its empty snapshot would leave a blank row in the library, which is
    /// how a cancelled creation silently becomes a permanent untitled song.
    var songEditIsNew = false

    // Selected slide (version-aware; drives the sidebar preview + projection from the filmstrip).
    var songSlideText: String = ""
    var songSlideLabel: String = ""
    var songSlideIndex: Int = 0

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
        let wantVerses = selectedVerses.map { $0.verseNumber }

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
        let match = wantCanon.map { canon in books.first { $0.canonicalNumber == canon } }
            ?? books.first { $0.bookNumber == wantBook }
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
        if keptChapter, !wantVerses.isEmpty {
            let kept = verses.filter { wantVerses.contains($0.verseNumber) }
            selectedVerses = kept.isEmpty ? Array(verses.prefix(1)) : kept
        } else {
            // Different book/chapter → land on the first available verse.
            selectedVerses = Array(verses.prefix(1))
        }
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
    }

    /// A selection made by hand ends the run of auto-fill pages: the page
    /// starts remembered for ← belong to that run. Kept, a click on verse 20
    /// followed by auto-fill and ← went back to a page from before the click.
    func selectVerse(_ verse: BibleVerse) {
        isAutoFillActive = false
        autoFillPageStarts.removeAll()
        selectedVerses = [verse]
    }

    func clearVerseSelection() {
        isAutoFillActive = false
        autoFillPageStarts.removeAll()
        selectedVerses = []
    }

    /// Formatted text for selected verses, respecting layout and prefix settings.
    /// When `customEnabled` and 2+ verses are selected, the joined verses are run
    /// through `customTemplate` (tokens: {verses} {ref} {n}); a template without
    /// {verses} gets the verses appended so they're never lost.
    func formattedSelectedVersesText(layout: String = "inline", showPrefix: Bool = false,
                                     customEnabled: Bool = false, customTemplate: String = "") -> String {
        if selectedVerses.isEmpty { return "" }
        let separator = layout == "newLine" ? "\n" : " "
        let joined = selectedVerses.map { v in
            showPrefix ? "(\(v.verseNumber)) \(v.text)" : v.text
        }.joined(separator: separator)

        guard customEnabled, selectedVerses.count > 1 else { return joined }
        let template = customTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !template.isEmpty else { return joined }
        var out = template
            .replacingOccurrences(of: "{verses}", with: joined)
            .replacingOccurrences(of: "{ref}", with: selectedVersesReference)
            .replacingOccurrences(of: "{n}", with: "\(selectedVerses.count)")
        if !template.contains("{verses}") { out += separator + joined }
        return out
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

    /// Automatically selects as many consecutive verses as can fit on the
    /// presentation screen, starting from the first currently selected verse
    /// (or verse 1 if none selected).
    func autoFillVerses(
        fontSize: Double,
        fontName: String,
        lineSpacing: Double,
        padding: Double,
        screenSize: CGSize,
        layout: String = "inline",
        showPrefix: Bool = false
    ) {
        guard selectedChapter != nil else { return }
        let sorted = cachedSortedVerses
        guard !sorted.isEmpty else { return }

        // Determine start index
        let startIndex: Int
        if let first = selectedVerses.first,
           let idx = sorted.firstIndex(where: { $0.id == first.id }) {
            startIndex = idx
        } else {
            startIndex = 0
        }

        let count = Self.versesCountThatFits(
            sorted: sorted,
            startIndex: startIndex,
            fontSize: fontSize,
            fontName: fontName,
            lineSpacing: lineSpacing,
            padding: padding,
            screenSize: screenSize,
            layout: layout,
            showPrefix: showPrefix
        )

        let endIndex = min(startIndex + max(count, 1), sorted.count)
        selectedVerses = Array(sorted[startIndex..<endIndex])
        isAutoFillActive = true
    }

    /// How many verses fit on screen starting from the first selected verse.
    /// Returns 0 if nothing is selected.
    func versesCountThatFits(
        fontSize: Double,
        fontName: String,
        lineSpacing: Double,
        padding: Double,
        screenSize: CGSize,
        layout: String = "inline",
        showPrefix: Bool = false
    ) -> Int {
        guard let chapter = selectedChapter else { return 0 }
        let sorted = cachedSortedVerses
        guard !sorted.isEmpty else { return 0 }

        let startIndex: Int
        if let first = selectedVerses.first,
           let idx = sorted.firstIndex(where: { $0.id == first.id }) {
            startIndex = idx
        } else {
            startIndex = 0
        }

        // The preview panel reads this up to four times per render, and each
        // answer lays out the verse text once per candidate verse — quadratic in
        // the passage. Remember the last answer for the same inputs.
        let key = FitKey(chapter: chapter.id, start: startIndex, verseCount: sorted.count,
                         fontSize: fontSize, fontName: fontName, lineSpacing: lineSpacing,
                         padding: padding, width: screenSize.width, height: screenSize.height,
                         layout: layout, showPrefix: showPrefix)
        if let cached = fitCache, cached.key == key { return cached.value }
        let value = Self.versesCountThatFits(
            sorted: sorted,
            startIndex: startIndex,
            fontSize: fontSize,
            fontName: fontName,
            lineSpacing: lineSpacing,
            padding: padding,
            screenSize: screenSize,
            layout: layout,
            showPrefix: showPrefix
        )
        fitCache = (key, value)
        return value
    }

    private struct FitKey: Hashable {
        let chapter: UUID
        let start: Int
        let verseCount: Int
        let fontSize: Double
        let fontName: String
        let lineSpacing: Double
        let padding: Double
        let width: Double
        let height: Double
        let layout: String
        let showPrefix: Bool
    }
    @ObservationIgnored private var fitCache: (key: FitKey, value: Int)?

    /// Pure calculation: how many consecutive verses from `startIndex` fit on screen.
    private static func versesCountThatFits(
        sorted: [BibleVerse],
        startIndex: Int,
        fontSize: Double,
        fontName: String,
        lineSpacing: Double,
        padding: Double,
        screenSize: CGSize,
        layout: String,
        showPrefix: Bool
    ) -> Int {
        // Resolve the NSFont
        let nsFont: NSFont
        if fontName == "System" || fontName.isEmpty {
            nsFont = NSFont.systemFont(ofSize: fontSize)
        } else {
            nsFont = NSFont(name: fontName, size: fontSize) ?? NSFont.systemFont(ofSize: fontSize)
        }

        // `screenSize` is the point size of the FIXED verse text box — the reference,
        // translation, and subtitle live in their own boxes and need no reserve here.
        // Match the output layout: .padding(.horizontal, padding) inside the box,
        // .lineSpacing(lineSpacing * fontSize * 0.1).
        let availableWidth = max(screenSize.width - padding * 2, 50)
        let availableHeight = max(screenSize.height * 0.98, 50)

        // Build paragraph style matching SwiftUI's .lineSpacing() modifier
        // SwiftUI .lineSpacing adds EXTRA spacing between lines (not a multiplier)
        let extraLineSpacing = lineSpacing * fontSize * 0.1
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = extraLineSpacing
        paragraphStyle.alignment = .center

        let attributes: [NSAttributedString.Key: Any] = [
            .font: nsFont,
            .paragraphStyle: paragraphStyle
        ]

        // For "newLine" layout, verses are separated by \n which creates a full line break.
        // For "inline", verses are separated by " " (space).
        let separator = layout == "newLine" ? "\n" : " "

        // Greedily add whole verses while they fit
        var fittingCount = 0
        for i in startIndex..<sorted.count {
            let candidateVerses = Array(sorted[startIndex...i])
            let text = candidateVerses.map { v in
                showPrefix ? "(\(v.verseNumber)) \(v.text)" : v.text
            }.joined(separator: separator)

            let boundingRect = (text as NSString).boundingRect(
                with: CGSize(width: availableWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attributes
            )

            // Add a small safety margin (5%) to account for SwiftUI vs NSString rendering differences
            let measuredHeight = boundingRect.height * 1.05

            if measuredHeight > availableHeight {
                break // This verse doesn't fit — stop before adding it
            }
            fittingCount = candidateVerses.count
        }

        return fittingCount
    }

    var selectedVersesText: String {
        selectedVerses.map { $0.text }.joined(separator: " ")
    }

    /// Red-letter runs for the live verse — only when a SINGLE verse is
    /// selected and it carries rich runs (multi-verse blocks stay plain).
    var selectedVersesRuns: [VerseRun] {
        guard selectedVerses.count == 1 else { return [] }
        return selectedVerses[0].runs
    }

    // MARK: Rich casete sources for the live verse(s)
    /// Footnotes of the selected verse(s), one per line ("marker text").
    var selectedVersesFootnotes: String {
        selectedVerses.flatMap { $0.footnotes }
            .map { $0.marker.isEmpty ? $0.text : "\($0.marker) \($0.text)" }
            .joined(separator: "\n")
    }
    /// Cross-reference targets of the selected verse(s), separated by "; ".
    var selectedVersesCrossRefs: String {
        selectedVerses.flatMap { $0.crossReferences }
            .flatMap { ref in [ref.label].compactMap { $0 } + ref.targets }
            .joined(separator: "; ")
    }
    /// Section heading(s) (pericope) sitting within the selected verse range.
    var selectedVersesHeading: String {
        guard let chapter = selectedChapter else { return "" }
        let nums = Set(selectedVerses.map { $0.verseNumber })
        let lo = nums.min() ?? 0, hi = nums.max() ?? 0
        return chapter.headings
            .filter { $0.beforeVerse >= lo && $0.beforeVerse <= hi }
            .map { $0.text }.joined(separator: "\n")
    }
    /// Interlinear gloss (e.g. English under a Hebrew/Greek verse).
    var selectedVersesGloss: String {
        selectedVerses.map { $0.gloss }.filter { !$0.isEmpty }.joined(separator: " ")
    }
    /// Strong's numbers of a single selected verse, space-separated.
    var selectedVersesStrongs: String {
        guard selectedVerses.count == 1 else { return "" }
        return selectedVerses[0].runs.compactMap { $0.strong }.joined(separator: " ")
    }

    var selectedVersesReference: String {
        guard let book = selectedBook, let chapter = selectedChapter else { return "" }
        let verseNumbers = selectedVerses.map { $0.verseNumber }
        if verseNumbers.isEmpty { return "" }

        let rangeString = formatVerseRange(verseNumbers)
        // The translation's own language — this string is what gets projected.
        return "\(book.presentationName) \(chapter.chapterNumber):\(rangeString)"
    }

    // MARK: - Song Navigation
    func selectCollection(_ collection: SongCollection) {
        selectedSongCollection = collection
        selectedSong = nil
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

    func selectSong(_ song: Song) {
        selectedSong = song
        selectedSongVersion = song.activeVersion
        songSlideText = ""
        songSlideLabel = ""
        songSlideIndex = 0
    }

    func selectSongVersion(_ version: SongVersion) {
        selectedSongVersion = version
        songSlideText = ""
        songSlideLabel = ""
    }

    /// Select a built slide (from the filmstrip) for preview/projection.
    func selectSongSlide(text: String, label: String, index: Int, count: Int) {
        songSlideText = text
        songSlideLabel = label
        songSlideIndex = index
    }

    // MARK: - Private Helpers

    private func formatVerseRange(_ numbers: [Int]) -> String {
        guard !numbers.isEmpty else { return "" }
        if numbers.count == 1 { return "\(numbers[0])" }

        var ranges: [String] = []
        var rangeStart = numbers[0]
        var rangeEnd = numbers[0]

        for i in 1..<numbers.count {
            if numbers[i] == rangeEnd + 1 {
                rangeEnd = numbers[i]
            } else {
                ranges.append(rangeStart == rangeEnd ? "\(rangeStart)" : "\(rangeStart)-\(rangeEnd)")
                rangeStart = numbers[i]
                rangeEnd = numbers[i]
            }
        }
        ranges.append(rangeStart == rangeEnd ? "\(rangeStart)" : "\(rangeStart)-\(rangeEnd)")

        return ranges.joined(separator: ",")
    }
}
