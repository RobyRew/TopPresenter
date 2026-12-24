//
//  EditorSample.swift
//  TopPresenter
//
//  The slide the boxes hold while a layout is edited: what is on the projector
//  when it belongs to the edited presenter, else what is chosen in its module,
//  else an example.
//

import SwiftUI

enum EditorSample {
    static func slide(for key: String, pm: PresentationManager, library: LibraryManager) -> PresentationManager.SlideValues {
        let live = pm.liveContent
        if live.isLive, PresentationManager.contentKey(for: live.contentType) == key { return withChords(live.slide, key) }
        switch key {
        case "song": return withChords(song(library), key)
        case "text":
            return .init(mainText: String(localized: "Bine ați venit!\nVă așteptăm duminică la ora 10:00.", comment: "Layout editor sample slide text"),
                         reference: String(localized: "Anunțuri", comment: "Layout editor sample slide title"),
                         subtitle: String(localized: "Subtitlu", comment: "Layout editor sample slide subtitle"), slideCount: 4)
        case "media": return library.selectedMediaItem.map { .init($0, picture: library.mediaScrubFrame) } ?? .init()
        default: return verse(pm, library)
        }
    }

    /// The box of the chords has to be placed and coloured also when the chosen
    /// song has none.
    private static func withChords(_ slide: PresentationManager.SlideValues, _ key: String) -> PresentationManager.SlideValues {
        guard key == "song", !slide.hasChords else { return slide }
        var slide = slide
        slide.songLines = exampleLines
        return slide
    }

    private static func song(_ library: LibraryManager) -> PresentationManager.SlideValues {
        if let song = library.selectedSong {
            let version = library.selectedSongVersion ?? song.activeVersion
            let slides = SongSlideCache.slides(for: song, version: version)
            if let place = library.songSlidePosition(in: slides) { return .init(slides[place], of: song, version: version) }
        }
        return .init(mainText: exampleLines.map(\.text).joined(separator: "\n"),
                     reference: String(localized: "Ce mare ești Tu", comment: "Layout editor sample song title"),
                     subtitle: String(localized: "Strofa 1", comment: "Layout editor sample subtitle"), slideCount: 4)
    }

    private static func verse(_ pm: PresentationManager, _ library: LibraryManager) -> PresentationManager.SlideValues {
        if let passage = library.selectedPassage { return .init(passage, layout: pm.bibleMultiVerse) }
        let text = String(localized: "Fiindcă atât de mult a iubit Dumnezeu lumea, că a dat pe singurul Lui Fiu, pentru ca oricine crede în El să nu piară, ci să aibă viața veșnică.", comment: "Layout editor sample verse")
        // Jesus says it, so their colour can be seen.
        return .init(mainText: text, reference: String(localized: "Ioan 3:16", comment: "Layout editor sample reference"),
                     translationName: library.selectedBibleModule?.abbreviation ?? "VDC", mainRuns: [VerseRun(text: text, kind: "woc")])
    }

    private static let exampleLines = [
        SongLine(text: "Ce mare ești Tu, Doamne!", chords: [SongChord(sym: "G", pos: 0), SongChord(sym: "D", pos: 11)]),
        SongLine(text: "Cât de minunate sunt lucrările Tale,", chords: [SongChord(sym: "Em", pos: 0), SongChord(sym: "C", pos: 17)]),
        SongLine(text: "Întreg pământul cântă slava Ta.", chords: [SongChord(sym: "G", pos: 0), SongChord(sym: "D", pos: 16), SongChord(sym: "G", pos: 23)]),
    ]
}
