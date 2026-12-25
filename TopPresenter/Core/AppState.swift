//
//  AppState.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import Observation

@Observable
final class AppState {
    init() {
        if let start = SidebarItem(setting: UserDefaults.standard.string(forKey: SidebarItem.startKey)) { selectedSidebarItem = start }
    }

    // MARK: - Navigation
    var selectedSidebarItem: SidebarItem = .schedule
    /// An action that waits for the module it belongs to: that module was not
    /// on screen when it was asked for, and takes it when it appears.
    var pendingAction: LibraryAction?
    /// Keys that mean something else on every page.
    @ObservationIgnored var pageKeys = PageKeys()
    /// The service that what is found in the search is added to; nil: it is
    /// shown, or opened.
    private(set) var addsTo: ServiceSchedule?

    func searchAdds(to service: ServiceSchedule) {
        addsTo = service
        NotificationCenter.default.post(name: .quickSearch, object: nil)
    }
    func searchIsClosed() { addsTo = nil }

    // MARK: - Pages
    enum SidebarItem: String, CaseIterable, Identifiable {
        case bible = "Bible"
        case songs = "Songs"
        case media = "Media"
        case schedule = "Schedule"
        case customSlides = "Custom Slides"
        case history = "History"
        case screens = "Screens"
        case stream = "Stream"
        case cameras = "Cameras"
        case sound = "Sound"
        case opened = "Opened"

        var id: String { rawValue }

        /// The setting for the section a window opens with.
        static let startKey = "startupSection"

        /// Earlier versions kept "songs" and "schedule".
        init?(setting: String?) {
            guard let setting, let item = Self.allCases.first(where: { $0.rawValue.lowercased() == setting.lowercased() }) else { return nil }
            self = item
        }

        /// The layout profile this module edits, or nil when it has none.
        ///
        /// Lives here, next to the cases, so adding a module forces the question
        /// "which profile?" to be answered once instead of in every `switch` that
        /// happens to map it. Media was added as a profile long after the two
        /// call-site switches were written and neither picked it up, so opening the
        /// Theme Editor from Media edited whichever profile was last touched.
        /// Schedule genuinely has none — it mixes content types and each item
        /// renders with its own profile.
        var layoutProfileKey: String? {
            switch self {
            case .bible: return "bible"
            case .songs: return "song"
            case .customSlides: return "text"
            case .media: return "media"
            case .schedule, .history, .screens, .stream, .cameras, .sound, .opened: return nil
            }
        }

        /// Screens, stream, cameras, sound: nothing on them has a look.
        var isStudio: Bool { [.screens, .stream, .cameras, .sound].contains(self) }

        /// What slides are taken from.
        static let library: [SidebarItem] = [.songs, .bible, .customSlides, .media]
        /// ⌘1 to ⌘5, as they always were.
        static let numbered: [SidebarItem] = [.bible, .songs, .media, .schedule, .customSlides]

        var localizedName: String {
            switch self {
            case .bible: return String(localized: "Bible", comment: "Sidebar item")
            case .songs: return String(localized: "Songs", comment: "Sidebar item")
            case .media: return String(localized: "Media", comment: "Sidebar item")
            case .schedule: return String(localized: "Services", comment: "Sidebar item")
            case .customSlides: return String(localized: "Presentations", comment: "Sidebar item")
            case .history: return String(localized: "History", comment: "Sidebar item")
            case .screens: return String(localized: "Screens", comment: "Sidebar item")
            case .stream: return String(localized: "Live", comment: "Sidebar item — the control room of the stream")
            case .cameras: return String(localized: "Cameras", comment: "Sidebar item")
            case .sound: return String(localized: "Sound", comment: "Sidebar item")
            case .opened: return String(localized: "Opened files", comment: "Sidebar item — files that are not in the library")
            }
        }

        var systemImage: String {
            switch self {
            case .bible: return "book"
            case .songs: return "music.note.list"
            case .media: return "photo.on.rectangle"
            case .schedule: return "calendar"
            case .customSlides: return "rectangle.stack"
            case .history: return "clock.arrow.circlepath"
            case .screens: return "display.2"
            case .stream: return "dot.radiowaves.left.and.right"
            case .cameras: return "web.camera"
            case .sound: return "slider.vertical.3"
            case .opened: return "doc"
            }
        }
    }
}

/// What a page does with keys that belong to nobody else, wherever the focus is.
struct PageKeys {
    /// Makes a part of the song that is open the next slide: "c" for its chorus,
    /// "2" for the second verse. False: there is none.
    var choosePart: ((String) -> Bool)?
    /// Up and down through the list of the page; true with ⇧.
    var step: ((Int, Bool) -> Void)?
    /// ⌥← and ⌥→: a chapter back or on; true with ⌥↑ and ⌥↓: a book.
    var turn: ((Int, Bool) -> Void)?
    var delete: (() -> Void)?
    /// Of the page it was set by.
    var owner: UUID?
}

struct PageKeysModifier: ViewModifier {
    let keys: PageKeys
    @Environment(AppState.self) private var appState
    @State private var owner = UUID()

    func body(content: Content) -> some View {
        // Set while it is drawn: what the keys act on changes with the page.
        let _ = take()
        // The page that comes may be there before this one goes.
        content.onDisappear { if appState.pageKeys.owner == owner { appState.pageKeys = PageKeys() } }
    }

    private func take() {
        var keys = keys
        keys.owner = owner
        appState.pageKeys = keys
    }
}

extension View {
    func pageKeys(_ keys: PageKeys) -> some View { modifier(PageKeysModifier(keys: keys)) }
}
