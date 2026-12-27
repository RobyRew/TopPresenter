//
//  EditorSample.swift
//  TopPresenter
//
//  What the look editor draws: the slide on the screen or the one that comes
//  next, when it is of the presenter that is edited; else an example.
//

import SwiftUI

enum EditorSample {
    static func slide(for key: String, pm: PresentationManager, next: Cue?, picture: MediaItem?) -> PresentationManager.SlideValues {
        let live = pm.liveContent
        if live.isLive, PresentationManager.contentKey(for: live.contentType) == key { return withChords(live.slide, key) }
        if let next, next.key == key { return withChords(next.values, key) }
        switch key {
        case "song":
            let part = SongPartName(kind: .verse, count: 4, language: SongPartWords.current == .app ? "" : songLanguage)
            var slide = PresentationManager.SlideValues(mainText: exampleLines.map(\.text).joined(separator: "\n"),
                                                        reference: String(localized: "Ce mare ești Tu", comment: "Layout editor sample song title"),
                                                        subtitle: part.text(), slideCount: 4)
            (slide.part, slide.songLanguage) = (part, songLanguage)
            return withChords(slide, key)
        case "text":
            return .init(mainText: String(localized: "Bine ați venit!\nVă așteptăm duminică la ora 10:00.", comment: "Layout editor sample slide text"),
                         reference: String(localized: "Anunțuri", comment: "Layout editor sample slide title"),
                         subtitle: String(localized: "Subtitlu", comment: "Layout editor sample slide subtitle"), slideCount: 4)
        case "media": return picture.map { .init($0, picture: $0.picture(page: 0)) } ?? .init()
        default:
            let text = String(localized: "Fiindcă atât de mult a iubit Dumnezeu lumea, că a dat pe singurul Lui Fiu, pentru ca oricine crede în El să nu piară, ci să aibă viața veșnică.", comment: "Layout editor sample verse")
            // Jesus says it, so their colour can be seen.
            return .init(mainText: text, reference: String(localized: "Ioan 3:16", comment: "Layout editor sample reference"),
                         translationName: "VDC", mainRuns: [VerseRun(text: text, kind: "woc")])
        }
    }

    /// The box of the chords has to be placed and coloured also when the song
    /// has none.
    private static func withChords(_ slide: PresentationManager.SlideValues, _ key: String) -> PresentationManager.SlideValues {
        guard key == "song", !slide.hasChords else { return slide }
        var slide = slide
        slide.songLines = exampleLines
        return slide
    }

    /// The words of the example are those of the app.
    static let songLanguage = BibleBookLocalization.uiLanguage

    private static let exampleLines = [
        line(String(localized: "Ce mare ești Tu, Doamne!", comment: "Layout editor sample song — first line"), "G", "D"),
        line(String(localized: "Cât de minunate sunt lucrările Tale,", comment: "Layout editor sample song — second line"), "Em", "C"),
        line(String(localized: "Întreg pământul cântă slava Ta.", comment: "Layout editor sample song — third line"), "G", "D", "G"),
    ]

    /// The first chord over the first word, the others over words spread evenly.
    private static func line(_ text: String, _ chords: String...) -> SongLine {
        let words = text.split(separator: " "), places = words.map { text.distance(from: text.startIndex, to: $0.startIndex) }
        return SongLine(text: text, chords: chords.enumerated().map { index, chord in
            SongChord(sym: chord, pos: places[min(index * words.count / chords.count, places.count - 1)])
        })
    }
}
