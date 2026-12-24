//
//  VerseSlides.swift
//  TopPresenter
//
//  A chapter cut into slides: one verse on each, a number of them, or as many
//  as the box holds. The page of the Bible draws the cuts, and a step goes from
//  one to the next: they ask here, both, or the text would show other slides
//  than the ones that come.
//

import Foundation
import SwiftData

/// How the verses of a chapter are cut.
struct VerseCut: Hashable {
    /// How many go on a slide; 0: as many as the box holds.
    var block = 1
    /// The verse the reading begins at. What is before it is cut from the first
    /// verse of the chapter.
    var from: Int?
    /// The verse it ends at.
    var until: Int?
    /// One slide put together by hand.
    var chosen: VerseNumbers?

    /// 0 for "as many as fit", else how many.
    static let blockKey = "bible_versesPerSlide"
    static var storedBlock: Int { UserDefaults.standard.object(forKey: blockKey) as? Int ?? 1 }
}

extension PresentationManager {
    /// The slides, each as the places its verses have in `verses`. `picked`:
    /// which they are, when they are not the whole chapter.
    func slides(of verses: [BibleVerse], cut: VerseCut, picked: VerseNumbers? = nil) -> [[Int]] {
        guard let chapter = verses.first?.chapter?.id else { return [] }
        let key = VerseSlideCache.Key(chapter: chapter, count: verses.count, picked: picked, cut: cut, box: cut.block == 0 ? verseBoxMeasure : nil)
        if let known = verseSlides.known[key] { return known }
        func place(of number: Int?) -> Int? { number.flatMap { number in verses.firstIndex { $0.lastNumber >= number } } }
        let begin = place(of: cut.chosen?.first ?? cut.from) ?? 0
        let end = max(cut.until.flatMap { until in verses.lastIndex { $0.verseNumber <= until } }.map { $0 + 1 } ?? verses.count, begin)
        var slides = pieces(of: verses, 0..<begin, block: cut.block)
        var rest = begin
        if let chosen = cut.chosen {
            let picked = verses.indices.filter { chosen.includes(verses[$0]) }
            if let last = picked.last {
                slides.append(picked)
                rest = last + 1
            }
        }
        if rest < end { slides += pieces(of: verses, rest..<end, block: cut.block) }
        slides += pieces(of: verses, max(rest, end)..<verses.count, block: cut.block)
        verseSlides.keep(slides, for: key)
        return slides
    }

    private func pieces(of verses: [BibleVerse], _ range: Range<Int>, block: Int) -> [[Int]] {
        guard !range.isEmpty else { return [] }
        if block > 0 { return stride(from: range.lowerBound, to: range.upperBound, by: block).map { Array($0..<min($0 + block, range.upperBound)) } }
        let box = verseBoxMeasure
        var pieces: [[Int]] = [], words = BiblePassage.Words(verses: [], reference: "")
        for index in range {
            words.verses.append(.init(number: verses[index].numberLabel, text: verses[index].text))
            // One that is too long for the box is a slide all the same.
            if words.verses.count > 1, !box.fits(words) {
                words.verses.removeFirst(words.verses.count - 1)
                pieces.append([index])
            } else if words.verses.count == 1 {
                pieces.append([index])
            } else {
                pieces[pieces.count - 1].append(index)
            }
        }
        return pieces
    }

    /// A passage of a service as slides that can be read: fourteen verses on one
    /// were too small for the back of the hall.
    func slides(of passage: BiblePassage) -> [BiblePassage] {
        guard passage.verses.count > 1, !verseBoxMeasure.fits(passage.words) else { return [passage] }
        return slides(of: passage.verses, cut: .init(block: 0), picked: passage.numbers).compactMap { places in
            BiblePassage(module: passage.module, book: passage.book, chapter: passage.chapter, verses: places.map { passage.verses[$0] })
        }
    }

    /// The first slide of a reading: from that verse to `until`, or to the end
    /// of the chapter.
    func reading(from first: Int, until: Int?, in chapter: BibleChapter, block: Int) -> CueSource? {
        let verses = chapter.sortedVerses
        guard let place = verses.firstIndex(where: { $0.lastNumber >= first }),
              let slide = slides(of: verses, cut: VerseCut(block: block, from: first, until: until)).first(where: { $0.contains(place) }),
              let passage = BiblePassage(module: chapter.book?.module, book: chapter.book, chapter: chapter, verses: slide.map { verses[$0] }) else { return nil }
        var anchor = anchor(of: passage, block: block)
        (anchor.numbers, anchor.from, anchor.until) = (nil, first, until)
        return .verses(anchor)
    }

    /// "Luke 2:8" is read to the end of the chapter, "Luke 2:8-14" to 14;
    /// "Luke 2:8,10" is one slide.
    func reading(of passage: BiblePassage, block: Int) -> CueSource? {
        let numbers = passage.numbers
        guard numbers.hasGap else {
            return reading(from: numbers.first, until: numbers.last > numbers.first ? numbers.last : nil, in: passage.chapter, block: block)
        }
        var anchor = anchor(of: passage, block: block)
        anchor.numbers = numbers
        return .verses(anchor)
    }

    /// The verses of a slide, read from the library. nil: it is not there.
    func passage(of anchor: BibleLiveAnchor, in context: ModelContext) -> (found: BibleNavigator.Passage, passage: BiblePassage)? {
        let library = BibleNavigator.shared
        let module = anchor.moduleID.map { library.module(id: $0, in: context) } ?? library.module(abbreviation: anchor.translation, in: context)
        guard let module, let here = library.passage(moduleID: module.id, bookNumber: anchor.bookNumber, chapter: anchor.chapter, in: context) else { return nil }
        let numbers = anchor.numbers ?? VerseNumbers([anchor.verseStart...max(anchor.verseStart, anchor.verseEnd)])!
        guard let passage = BiblePassage(module: module, book: here.book, chapter: here.chapter, verses: here.verses.filter(numbers.includes)) else { return nil }
        return (here, passage)
    }

    /// A slide that waits, as the chapter is cut now: from its first verse on,
    /// with the number of verses and the letters of this moment. One put
    /// together by hand keeps its verses.
    func cutAnew(_ anchor: BibleLiveAnchor, block: Int, in context: ModelContext) -> BibleLiveAnchor? {
        guard let (here, _) = passage(of: anchor, in: context) else { return nil }
        var anchor = anchor
        anchor.block = block
        guard anchor.numbers == nil, let place = here.verses.firstIndex(where: { $0.lastNumber >= anchor.verseStart }) else { return anchor }
        func slide(from first: Int) -> [Int]? { slides(of: here.verses, cut: VerseCut(block: block, from: first, until: anchor.until)).first { $0.contains(place) } }
        var found = slide(from: anchor.from ?? anchor.verseStart)
        if found?.first != place {
            anchor.from = anchor.verseStart
            found = slide(from: anchor.verseStart)
        }
        if let found, let first = found.first, let last = found.last {
            anchor.verseStart = here.verses[first].verseNumber
            anchor.verseEnd = here.verses[last].lastNumber
        }
        return anchor
    }

    /// More words than the box holds at the size that is set: they are drawn
    /// smaller.
    func isTooLong(_ source: CueSource?, in context: ModelContext) -> Bool {
        guard case .verses(let anchor)? = source, let passage = passage(of: anchor, in: context)?.passage else { return false }
        return !verseBoxMeasure.fits(passage.words)
    }

    /// "As many as fit" is one verse at this size, all through the chapter.
    func holdsOneVerse(_ source: CueSource?, in context: ModelContext) -> Bool {
        guard case .verses(let anchor)? = source, let here = passage(of: anchor, in: context)?.found, here.verses.count > 1 else { return false }
        return slides(of: here.verses, cut: VerseCut(block: 0)).allSatisfy { $0.count == 1 }
    }

    /// The slide after those verses, or before them, across chapters and books.
    /// It reads the one chapter it needs, and the library keeps it: a step
    /// inside a chapter reads nothing from the store.
    func verses(beside anchor: BibleLiveAnchor, by direction: Int, in context: ModelContext) -> BibleLiveAnchor? {
        guard let (here, _) = passage(of: anchor, in: context) else { return nil }
        var cut = VerseCut(block: anchor.block, from: anchor.from, until: anchor.until, chosen: anchor.numbers)
        let its = here.verses.indices.filter { here.verses[$0].lastNumber >= anchor.verseStart && here.verses[$0].verseNumber <= anchor.verseEnd }
        // Since it was shown the letters were made larger, or another number of
        // verses goes on a slide: the rest is cut from behind it, or verses
        // would be left out.
        if cut.chosen == nil, !slides(of: here.verses, cut: cut).contains(its) { cut.chosen = VerseNumbers([anchor.verseStart...max(anchor.verseStart, anchor.verseEnd)]) }
        let slides = slides(of: here.verses, cut: cut)
        func isHere(_ slide: [Int]) -> Bool { slide.contains(where: its.contains) }
        guard let place = slides.firstIndex(where: isHere) else { return nil }
        let wanted = direction > 0 ? (slides.lastIndex(where: isHere) ?? place) + 1 : place - 1
        if slides.indices.contains(wanted) {
            let verses = slides[wanted].map { here.verses[$0] }
            // "2:8-14" was asked for: verse 15 does not follow, but the
            // operator can go back before 8.
            if direction > 0, let until = anchor.until, verses[0].verseNumber > until { return nil }
            var next = anchor
            next.numbers = nil
            // Cut from the same place as before; after a slide put together by
            // hand, from behind it.
            if cut.chosen != nil { next.from = direction > 0 ? verses[0].verseNumber : nil }
            next.verseStart = verses[0].verseNumber
            next.verseEnd = verses[verses.count - 1].lastNumber
            return next
        }
        if direction > 0, anchor.until != nil { return nil }
        let library = BibleNavigator.shared
        guard let next = library.adjacentChapter(moduleID: here.module.id, bookNumber: here.book.bookNumber, chapter: here.chapter.chapterNumber,
                                                 direction: direction, in: context),
              let there = library.passage(moduleID: here.module.id, bookNumber: next.bookNumber, chapter: next.chapter, in: context),
              let slide = self.slides(of: there.verses, cut: .init(block: anchor.block)).suffix(direction > 0 ? .max : 1).first else { return nil }
        library.prefetchNeighbours(moduleID: here.module.id, bookNumber: next.bookNumber, chapter: next.chapter, in: context)
        return BibleLiveAnchor(translation: here.module.abbreviation, moduleID: here.module.id, bookNumber: next.bookNumber, chapter: next.chapter,
                               verseStart: there.verses[slide[0]].verseNumber, verseEnd: there.verses[slide[slide.count - 1]].lastNumber, block: anchor.block)
    }
}

/// The last chapters that were cut: the page, the next slide and the arrows ask
/// for the same one again and again, and "as many as fit" sets the text once
/// for every verse.
final class VerseSlideCache {
    struct Key: Hashable {
        let chapter: UUID, count: Int
        /// Two readings of one chapter can be of the same length.
        let picked: VerseNumbers?
        let cut: VerseCut
        let box: VerseBoxMeasure?
    }
    private(set) var known: [Key: [[Int]]] = [:]

    func keep(_ slides: [[Int]], for key: Key) {
        if known.count > 24 { known.removeAll() }
        known[key] = slides
    }
}
