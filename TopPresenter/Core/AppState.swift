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
    var selectedSidebarItem: SidebarItem = .bible {
        didSet {
            // The advanced settings unlock is PER-VISIT: leaving the Settings
            // section locks it again (10 clicks re-open it).
            if oldValue == .settings && selectedSidebarItem != .settings {
                advancedSettingsUnlocked = false
            }
        }
    }
    /// Session-scoped easter-egg unlock for Settings ▸ Avansat (10 quick
    /// clicks on the sidebar Settings row). NOT persisted on purpose.
    var advancedSettingsUnlocked: Bool = false
    /// One-shot request: SettingsContentView switches to this tab id and
    /// clears it (the 10-click unlock auto-opens „Avansat").
    var settingsTabRequest: String?
    /// An action that waits for the module it belongs to: that module was not
    /// on screen when it was asked for, and takes it when it appears.
    var pendingAction: LibraryAction?

    // MARK: - Sidebar Items
    enum SidebarItem: String, CaseIterable, Identifiable {
        case bible = "Bible"
        case songs = "Songs"
        case media = "Media"
        case schedule = "Schedule"
        case customSlides = "Custom Slides"
        case history = "History"
        case settings = "Settings"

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
            case .schedule, .history, .settings: return nil
            }
        }

        /// Content sections (top of the sidebar).
        static let contentItems: [SidebarItem] = [.bible, .songs, .media, .schedule, .customSlides]
        /// Utility destinations pinned to the bottom of the sidebar.
        static let utilityItems: [SidebarItem] = [.history, .settings]

        /// Shown beside the preview and its controls.
        var hasPanel: Bool { Self.contentItems.contains(self) }

        var localizedName: String {
            switch self {
            case .bible: return String(localized: "Bible", comment: "Sidebar item")
            case .songs: return String(localized: "Songs", comment: "Sidebar item")
            case .media: return String(localized: "Media", comment: "Sidebar item")
            case .schedule: return String(localized: "Schedule", comment: "Sidebar item")
            case .customSlides: return String(localized: "Custom Slides", comment: "Sidebar item")
            case .history: return String(localized: "History", comment: "Sidebar item")
            case .settings: return String(localized: "Settings", comment: "Sidebar item")
            }
        }

        var systemImage: String {
            switch self {
            case .bible: return "book.fill"
            case .songs: return "music.note.list"
            case .media: return "photo.on.rectangle"
            case .schedule: return "list.bullet.rectangle"
            case .customSlides: return "rectangle.stack.fill"
            case .history: return "clock.arrow.circlepath"
            case .settings: return "gearshape"
            }
        }
    }
}
