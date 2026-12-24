//
//  WindowTitle.swift
//  TopPresenter
//
//  The title of a main window and of its tab.
//

import SwiftUI

enum WindowTitle {
    /// Automatic tab title: the section type plus the active selection, e.g.
    /// "Bible - (EDC100) Ediția Dumitru Cornilescu Centenară",
    /// "Songs - Înaintea Ta venim", "Media - Image · banner.jpg".
    static func title(of module: AppState.SidebarItem, in libraryManager: LibraryManager, collections: [SongCollection]) -> String {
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
            return titled(collections.first { $0.id == libraryManager.songCollectionFilter }?.name)
        case .media:
            guard let item = libraryManager.selectedMediaItem else { return section }
            return titled("\(mediaTypeLabel(item.mediaType)) · \(item.name)")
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

    /// Friendly, localized label for a media item's type.
    private static func mediaTypeLabel(_ type: String) -> String {
        switch type {
        case "image": return String(localized: "Image", comment: "Media type")
        case "audio": return String(localized: "Audio", comment: "Media type")
        case "video": return String(localized: "Video", comment: "Media type")
        default: return type.capitalized
        }
    }
}
