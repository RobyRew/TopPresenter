//
//  BiblePreviewPanel.swift
//  TopPresenter
//

import SwiftUI

struct BiblePreviewPanel: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var library

    var body: some View {
        PresenterPanel(module: .bible) {
            PresentationPreviewCard(key: "bible", next: library.selectedPassage.map { .init($0, layout: pm.bibleMultiVerse) })
        } transport: {
            VerseSlideControlsBar()
        } extra: {
            StyleQuickSettings(sections: [.bible])
        }
    }
}
