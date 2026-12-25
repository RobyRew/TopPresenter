//
//  PlaceButton.swift
//  TopPresenter
//
//  The way back after looking around: a click on what people see, or on what
//  comes next, opens the page it is on. Neither of them changes.
//

import SwiftData
import SwiftUI

struct PlaceButton<Content: View>: View {
    let source: CueSource?
    @ViewBuilder let content: () -> Content
    @Environment(AppState.self) private var appState
    @Environment(LibraryManager.self) private var library
    @Environment(OpenedFiles.self) private var opened: OpenedFiles?
    @Environment(\.modelContext) private var context

    var body: some View {
        Button(action: open, label: content)
            .buttonStyle(PlaceButtonStyle())
            .disabled(source == nil)
            .help(source == nil ? "" : String(localized: "Open the page it is on", comment: "Tooltip — on the slide people see and on the next one"))
    }

    private func open() {
        if opened?.show(theFileOf: source) == true { return appState.selectedSidebarItem = .opened }
        switch source {
        case .service(let service, let place):
            library.openService(service, in: context)
            library.serviceItemToOpen = place.item
            appState.selectedSidebarItem = .schedule
        case .song(let id, let version, _):
            guard let song = context.model(Song.self, id: id) else { return }
            library.openSong(song)
            if let version = song.versions.first(where: { $0.id == version }) { library.selectSongVersion(version) }
            appState.selectedSidebarItem = .songs
        case .verses(let anchor):
            let navigator = BibleNavigator.shared
            guard let module = anchor.moduleID.flatMap({ navigator.module(id: $0, in: context) }) ?? navigator.module(abbreviation: anchor.translation, in: context),
                  let passage = navigator.passage(moduleID: module.id, bookNumber: anchor.bookNumber, chapter: anchor.chapter, in: context) else { return }
            library.openVerses(anchor.numbers ?? VerseNumbers([anchor.verseStart...max(anchor.verseStart, anchor.verseEnd)]), in: passage.chapter)
            appState.selectedSidebarItem = .bible
        case .slide(let id):
            // Not of a file that was closed.
            guard let slide = context.model(PresentationSlide.self, id: id) else { return }
            (library.openDeck, library.openSlide) = (slide.deckID, nil)
            appState.selectedSidebarItem = .customSlides
        case .media(let id, _):
            guard let item = context.model(MediaItem.self, id: id) else { return }
            library.open(item)
            appState.selectedSidebarItem = item.mediaType == MediaKind.document.rawValue ? .customSlides : .media
        case nil: break
        }
    }
}

/// It stays the picture it is: no shape, and not grey with nothing to open.
private struct PlaceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).opacity(configuration.isPressed ? 0.8 : 1)
    }
}
