//
//  LiveBible.swift
//  TopPresenter
//
//  The verses on the output, and the ones before and after them. What is
//  chosen in the Bible list is another matter: looking something up there does
//  not move what people are reading.
//

import Foundation
import SwiftData

/// Which verses are on the output.
struct BibleLiveAnchor: Equatable {
    var translation: String
    /// The abbreviation alone can be empty, shared by two Bibles, or that of a
    /// deleted one: another translation's text was projected, or nothing.
    var moduleID: UUID?
    var bookNumber: Int
    var chapter: Int
    var verseStart: Int
    var verseEnd: Int
    /// How many verses a step moves by. Not the length of the range: a short
    /// rest at the end of a chapter made every step after it as short.
    var block = 1
}

extension PresentationManager {
    /// The next verses, or those before, across chapters and books. False when
    /// there are none, or nothing to go on from.
    @discardableResult
    func stepBible(by direction: Int, context: ModelContext) -> Bool {
        guard let anchor = bibleLiveAnchor, !isFrozen else { return false }
        // Reads the one chapter it needs, and keeps it: a step inside a chapter
        // reads nothing from the store.
        let library = BibleNavigator.shared
        let module = anchor.moduleID.map { library.module(id: $0, in: context) }
            ?? library.module(abbreviation: anchor.translation, in: context)
        guard let module, let here = library.passage(moduleID: module.id, bookNumber: anchor.bookNumber, chapter: anchor.chapter, in: context),
              let first = here.verses.firstIndex(where: { $0.lastNumber >= anchor.verseStart }) else { return false }

        let block = max(anchor.block, 1)
        var place = here
        // After the last one that was shown: counted from the first, a selection
        // with a gap was gone through a second time.
        var start = direction > 0 ? here.verses.firstIndex { $0.verseNumber > anchor.verseEnd } ?? here.verses.count : first - block
        if direction > 0, start >= here.verses.count {
            guard let next = chapter(beside: here, in: module, direction: 1, context) else { return false }
            place = next
            start = 0
        } else if direction < 0, first == 0 {
            guard let previous = chapter(beside: here, in: module, direction: -1, context) else { return false }
            place = previous
            start = previous.verses.count - block
        }
        // Back from verse 3 with four at a time: the first verses of the
        // chapter come before the chapter before it.
        start = max(start, 0)
        let verses = Array(place.verses[start..<min(start + block, place.verses.count)])
        guard let passage = BiblePassage(module: module, book: place.book, chapter: place.chapter, verses: verses) else { return false }
        library.prefetchNeighbours(moduleID: module.id, bookNumber: place.book.bookNumber, chapter: place.chapter.chapterNumber, in: context)
        show(passage, block: block)
        return true
    }

    private func chapter(beside place: BibleNavigator.Passage, in module: BibleModule, direction: Int, _ context: ModelContext) -> BibleNavigator.Passage? {
        let library = BibleNavigator.shared
        guard let next = library.adjacentChapter(moduleID: module.id, bookNumber: place.book.bookNumber, chapter: place.chapter.chapterNumber,
                                                 direction: direction, in: context),
              let passage = library.passage(moduleID: module.id, bookNumber: next.bookNumber, chapter: next.chapter, in: context),
              !passage.verses.isEmpty else { return nil }
        return passage
    }

    /// `block`: how many verses → and ← move by, when not as many as are shown.
    func show(_ passage: BiblePassage, block: Int? = nil) {
        let translation = passage.module?.abbreviation ?? ""
        let anchor = BibleLiveAnchor(translation: translation, moduleID: passage.module?.id, bookNumber: passage.book.bookNumber,
                                     chapter: passage.chapter.chapterNumber, verseStart: passage.firstNumber, verseEnd: passage.lastNumber,
                                     block: block ?? passage.verses.count)
        show(verses: SlideValues(passage, layout: bibleMultiVerse), place: anchor, words: passage.words, bookName: passage.book.name)
    }

    /// Verses as they were stored in a session, whose Bible may be gone.
    func showBibleVerse(text: String, reference: String, translationName: String = "", runs: [VerseRun] = [],
                        bookNumber: Int = 0, bookName: String = "", chapter: Int = 0, verseStart: Int = 0, verseEnd: Int = 0,
                        translation: String = "", moduleID: UUID? = nil, block: Int? = nil) {
        var slide = SlideValues()
        slide.mainText = text
        slide.reference = reference
        slide.translationName = translationName
        slide.mainRuns = runs
        let end = max(verseEnd, verseStart)
        let place = BibleLiveAnchor(translation: translation, moduleID: moduleID, bookNumber: bookNumber, chapter: chapter,
                                     verseStart: verseStart, verseEnd: end, block: block ?? (end - verseStart + 1))
        show(verses: slide, place: place, words: nil, bookName: bookName)
    }

    private func show(verses slide: SlideValues, place: BibleLiveAnchor, words: BiblePassage.Words?, bookName: String) {
        var item = PresentationHistoryRecorder.Item(contentType: "bible", sessionKey: "\(place.translation):\(place.bookNumber):\(place.chapter)")
        item.translation = place.translation
        item.translationName = slide.translationName
        item.bookName = bookName
        item.reference = slide.reference
        item.bookNumber = place.bookNumber
        item.chapter = place.chapter
        item.verseStart = place.verseStart
        item.verseEnd = place.verseEnd
        // Verses whose Bible is not known have none after them to go on to.
        let isKnown = place.chapter > 0 && place.verseStart > 0 && (place.moduleID != nil || !place.translation.isEmpty)
        put(LiveContent(.bible(anchor: isKnown ? place : nil, words: words), slide), history: item)
    }

    /// How several verses stand together, as the theme for the Bible says.
    var bibleMultiVerse: BiblePassage.Layout {
        let options = look(in: "bible").options
        return .init(layout: options.multiVerseLayoutRaw, showNumbers: options.multiVerseShowNumbers,
                     customEnabled: options.multiVerseCustomEnabled, customText: options.multiVerseCustomText)
    }

    /// The theme changed how verses stand together: the ones on the output with
    /// it, in place. They were shown anew for any change of font or theme, which
    /// played the transition, wrote a second entry into the history and brought
    /// a window back that the operator had hidden.
    func layOutLiveVersesAgain() {
        guard !isFrozen, case .bible(_, let words?) = liveContent.source else { return }
        let text = words.text(bibleMultiVerse)
        if text != liveContent.mainText { replaceLiveText(with: text) }
    }
}
