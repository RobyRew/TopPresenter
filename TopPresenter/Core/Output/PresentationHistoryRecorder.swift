//
//  PresentationHistoryRecorder.swift
//  TopPresenter
//
//  Writes down what was projected, for how long, and in which session.
//

import Foundation

final class PresentationHistoryRecorder {
    /// What is on the output, until something else takes its place.
    struct Item {
        var contentType: String
        /// What makes the next item part of the same session: the song, the book.
        var sessionKey: String
        var songKey = "", songTitle = "", versionName = "", verseLabel = ""
        var slideIndex = 0
        var translation = "", translationName = "", bookName = "", reference = ""
        var bookNumber = 0, chapter = 0, verseStart = 0, verseEnd = 0
    }

    var store: HistoryStore?

    private var current: (item: Item, since: Date)?
    private var session = UUID()
    private var sessionKey = ""
    private var lastShownAt = Date.distantPast

    /// Shorter than this it was passed over, not shown.
    static let shortestShow: TimeInterval = 4
    /// After a longer pause it is another session.
    static let longestPause: TimeInterval = 1800

    /// `item` is on the output from now on; what was there is written down.
    func begin(_ item: Item, at now: Date = .now) {
        end(at: now)
        if item.sessionKey != sessionKey || now.timeIntervalSince(lastShownAt) > Self.longestPause {
            session = UUID()
            sessionKey = item.sessionKey
        }
        current = (item, now)
        lastShownAt = now
    }

    /// What was on the output is not any more.
    func end(at now: Date = .now) {
        guard let (item, since) = current else { return }
        current = nil
        let seconds = now.timeIntervalSince(since)
        guard seconds >= Self.shortestShow, let store else { return }
        store.record(PresentationEvent(
            timestamp: since, sessionID: session, dwellSeconds: seconds, contentType: item.contentType,
            songKey: item.songKey, songTitle: item.songTitle, versionName: item.versionName,
            verseLabel: item.verseLabel, slideIndex: item.slideIndex,
            translation: item.translation, translationName: item.translationName, bookNumber: item.bookNumber,
            bookName: item.bookName, chapter: item.chapter, verseStart: item.verseStart, verseEnd: item.verseEnd,
            reference: item.reference))
    }

    /// The output was cleared: whatever comes next begins another session.
    func endSession() {
        end()
        sessionKey = ""
    }
}
