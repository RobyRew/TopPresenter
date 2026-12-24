//
//  SongSortKey.swift
//  TopPresenter
//
//  How the song list is sorted.
//

import Foundation

/// `nonisolated`: the search index builds every ordering OFF the main actor and
/// keys them by this enum, so its Hashable conformance cannot be MainActor-bound.
nonisolated enum SongSortKey: String, CaseIterable, Identifiable, Sendable {
    case title, author, songbook, language, recent
    var id: String { rawValue }
    var label: String {
        switch self {
        case .title: return String(localized: "A-Z", comment: "Sort")
        case .author: return String(localized: "Artist", comment: "Sort")
        case .songbook: return String(localized: "Carte", comment: "Sort — by songbook")
        case .language: return String(localized: "Limbă", comment: "Sort — by language")
        case .recent: return String(localized: "Recente", comment: "Sort")
        }
    }
    var systemImage: String {
        switch self {
        case .title: return "textformat.abc"
        case .author: return "music.mic"
        case .songbook: return "book.closed"
        case .language: return "globe"
        case .recent: return "clock"
        }
    }
}
