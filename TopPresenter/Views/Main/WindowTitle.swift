//
//  WindowTitle.swift
//  TopPresenter
//
//  The title of a main window and of its tab.
//

import SwiftData
import SwiftUI

/// The window says which page it is and what is on it. Its tab says what is
/// open there: with four of them, "Songs" four times tells nothing apart.
struct PageTitle: ViewModifier {
    let page: AppState.SidebarItem
    @Environment(LibraryManager.self) private var library
    @Environment(OpenedFiles.self) private var opened
    @Environment(\.modelContext) private var context
    @State private var window: NSWindow?
    @State private var detail = ""

    func body(content: Content) -> some View {
        // The title of the open song may be another one now.
        let _ = library.songRevision
        let tab = WindowTitle.title(of: page, in: library, collection: collection, file: file, slides: file == nil ? slides : nil, opened: opened.current?.name)
        content
            .navigationTitle(page == .schedule ? library.selectedSchedule?.name ?? String(localized: "Services", comment: "Sidebar section") : page == .opened ? opened.current?.name ?? page.localizedName : page.localizedName)
            .navigationSubtitle(detail)
            .onPreferenceChange(PageDetail.self) { detail = $0 }
            .background(WindowReader(window: $window))
            .onChange(of: tab, initial: true) { window?.tab.title = tab }
            .onChange(of: window) { window?.tab.title = tab }
    }
}

extension PageTitle {
    /// The name of the collection the songs are filtered by. Asked for by
    /// itself: a query for all of them ran on each change of page, whichever it
    /// was.
    private var collection: String? {
        guard page == .songs, library.selectedSong == nil, let id = library.songCollectionFilter else { return nil }
        return context.model(SongCollection.self, id: id)?.name
    }

    /// The picture, video, sound or presentation that is open.
    private var file: MediaItem? {
        let open = page == .media ? library.openMedia : page == .customSlides ? library.openDeck : nil
        return open.flatMap { context.model(MediaItem.self, id: $0) }
    }

    /// The name of the presentation made of slides that is open.
    private var slides: String? {
        guard page == .customSlides, let open = library.openDeck else { return nil }
        return SlideDecks.slides(of: open, in: context).first?.deckName
    }
}

/// The line under the title of the window: how many there are.
struct PageDetail: PreferenceKey {
    static let defaultValue = ""
    static func reduce(value: inout String, nextValue: () -> String) { if value.isEmpty { value = nextValue() } }
}

extension View {
    func pageDetail(_ text: String) -> some View { preference(key: PageDetail.self, value: text) }
}

enum WindowTitle {
    /// Automatic tab title: the section type plus the active selection, e.g.
    /// "Bible - (EDC100) Ediția Dumitru Cornilescu Centenară",
    /// "Songs - Înaintea Ta venim", "Media - Image · banner.jpg".
    static func title(of module: AppState.SidebarItem, in libraryManager: LibraryManager, collection: String? = nil, file: MediaItem? = nil, slides: String? = nil, opened: String? = nil) -> String {
        let section = module.localizedName
        func titled(_ detail: String?) -> String {
            guard let detail, !detail.isEmpty else { return section }
            return "\(section) - \(detail)"
        }

        switch module {
        case .bible:
            guard let m = libraryManager.selectedBibleModule else { return section }
            let abbr = m.abbreviation.trimmingCharacters(in: .whitespaces)
            let name = m.name.trimmingCharacters(in: .whitespaces)
            let lang = m.language.trimmingCharacters(in: .whitespaces).uppercased()
            let versionBase = !abbr.isEmpty ? abbr : name
            // Bible - (RO) EDC100 - <Book Ch:Vv>  (lang prefix + reference when selected)
            let version = lang.isEmpty ? versionBase : "(\(lang)) \(versionBase)"
            let ref = BibleBookLocalization
                .localizedReference(libraryManager.selectedPassage?.reference ?? "")
                .trimmingCharacters(in: .whitespaces)
            let detail = ref.isEmpty ? version : "\(version) - \(ref)"
            return titled(detail)
        case .songs:
            if let song = libraryManager.selectedSong { return titled(song.title) }
            return titled(collection)
        case .media:
            return titled(file.map { "\((MediaKind(rawValue: $0.mediaType) ?? .image).filterLabel) · \($0.title)" })
        case .customSlides:
            return titled(file?.title ?? slides)
        case .opened: return opened ?? section
        case .schedule:
            guard let s = libraryManager.selectedSchedule else { return section }
            return titled(scheduleTabDetail(name: s.name, date: s.date))
        default:
            return section
        }
    }

    /// "Sesiune Duminică – duminică, 6 iul. 2026" — the schedule tab detail.
    /// Pure + static so it's unit-testable.
    static func scheduleTabDetail(name: String, date: Date) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).year())
        return trimmed.isEmpty ? day : "\(trimmed) – \(day)"
    }
}
