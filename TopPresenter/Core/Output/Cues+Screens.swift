//
//  Cues+Screens.swift
//  TopPresenter
//
//  Slides for one screen only. What comes next in the Room does not change with
//  them.
//

import Foundation

extension Cues {
    /// `row`: the slides or pictures of the page it is taken from.
    func show(_ source: CueSource, on screen: OutputScreen.ID, among row: [UUID] = []) {
        guard let cue = cue(source) else { return }
        guard cue.kind != .sound else {
            AppNotices.shared.refused(String(localized: "A sound cannot be shown on a screen", comment: "Notice"), cue.title)
            return
        }
        pm.screens.show(cue, among: row, on: screen)
    }

    /// The slide so many steps from this one, wherever the service itself is.
    func cue(from source: CueSource, by step: Int, in row: [UUID]) -> Cue? {
        step == 0 ? cue(source) : place(from: source, by: step, in: row).flatMap(cue)
    }

    /// What was dragged somewhere, by its first slide.
    func source(of draft: SessionItemDraft) -> CueSource? {
        switch draft {
        case .song(let song, let version): .song(song.id, version: (version ?? song.activeVersion)?.id, slide: 0)
        case .media(let item): .media(item.id, page: 0)
        case .bible(let translation, let book, _, let chapter, let first, let last, _, _, let module, let verses):
            .verses(BibleLiveAnchor(translation: translation, moduleID: module, bookNumber: book, chapter: chapter, verseStart: first, verseEnd: last, numbers: verses))
        case .slides(let deck): deck.slides.first.map { .slide($0.id) }
        case .text(_, _, _, let slide): slide.map(CueSource.slide)
        case .blank: nil
        }
    }
}
