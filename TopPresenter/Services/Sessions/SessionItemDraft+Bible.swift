//
//  SessionItemDraft+Bible.swift
//  TopPresenter
//
//  Verses as an item of a session: from the verse list, ⌘K and the composer.
//

import Foundation

extension SessionItemDraft {
    /// The reference is what the session projects, so it is in the language of
    /// the translation.
    static func bible(_ passage: BiblePassage) -> SessionItemDraft? {
        guard let module = passage.module else { return nil }
        return .bible(translation: module.abbreviation, bookNumber: passage.book.bookNumber, bookName: passage.book.name,
                      chapter: passage.chapter.chapterNumber, verseStart: passage.firstNumber, verseEnd: passage.lastNumber,
                      displayReference: passage.reference, snapshotText: passage.text(), moduleID: module.id, verses: passage.numbers)
    }
}
