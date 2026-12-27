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
struct BibleLiveAnchor: Hashable {
    var translation: String
    /// The abbreviation alone can be empty, shared by two Bibles, or that of a
    /// deleted one: another translation's text was projected, or nothing.
    var moduleID: UUID?
    var bookNumber: Int
    var chapter: Int
    var verseStart: Int
    var verseEnd: Int
    /// How many verses a step moves by; 0: as many as the box holds. Not the
    /// length of the range: a short rest at the end of a chapter made every step
    /// after it as short.
    var block = 1
    /// The ones chosen, when they do not follow each other.
    var numbers: VerseNumbers?
    /// The verse the reading began at. The slides of the chapter are counted
    /// from it, and those before it from the first one.
    var from: Int?
    /// The verse it ends at: "Luke 2:8-14". nil: it goes on.
    var until: Int?
}

extension PresentationManager {
    /// `anchor`: where → and ← go on from; without one, from these verses by as
    /// many as they are.
    func show(_ passage: BiblePassage, anchor: BibleLiveAnchor? = nil, index: Int = 0, count: Int = 1) {
        show(verses: SlideValues(passage, layout: bibleMultiVerse, index: index, count: count), place: anchor ?? self.anchor(of: passage), words: passage.words,
             bookName: passage.book.name)
    }

    func anchor(of passage: BiblePassage, block: Int? = nil) -> BibleLiveAnchor {
        let numbers = passage.numbers
        return BibleLiveAnchor(translation: passage.module?.abbreviation ?? "", moduleID: passage.module?.id, bookNumber: passage.book.bookNumber,
                               chapter: passage.chapter.chapterNumber, verseStart: passage.firstNumber, verseEnd: passage.lastNumber,
                               block: block ?? passage.verses.count, numbers: numbers.hasGap ? numbers : nil, from: passage.firstNumber)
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
}
