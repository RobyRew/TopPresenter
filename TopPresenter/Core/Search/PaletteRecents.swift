//
//  PaletteRecents.swift
//  TopPresenter
//
//  What was last opened or shown from ⌘K.
//

import Foundation

struct PaletteRecent: Codable, Equatable, Identifiable {
    var kind: String              // "song" | "media" | "session" | "verse" | "reference"
    var uuid: UUID?               // song / media / session
    var bookNumber: Int = 0       // verse / reference
    var chapter: Int = 0
    var verseStart: Int = 0
    var verseEnd: Int = 0
    var title: String
    var subtitle: String
    /// "16-18,20"; nil in the recents of an earlier version.
    var verses: String?
    /// The book's place in the canon: translations number their books each in
    /// its own way, and the number alone led to another book after a switch.
    var canon: Int?

    var id: String { "\(kind):\(uuid?.uuidString ?? "\(bookNumber):\(chapter):\(verseNumbers?.text ?? "")")" }

    /// nil for a whole chapter, and for what is not a passage.
    var verseNumbers: VerseNumbers? {
        verses.flatMap { VerseNumbers($0) } ?? (verseStart > 0 ? VerseNumbers([verseStart...max(verseStart, verseEnd)]) : nil)
    }
}

/// Last 10 items opened/presented from the palette — shown on empty query.
@Observable
final class PaletteRecentsStore {
    static let shared = PaletteRecentsStore()
    private static let key = "palette_recents_v1"

    private(set) var items: [PaletteRecent] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode([PaletteRecent].self, from: data) {
            items = decoded
        }
    }

    func record(_ recent: PaletteRecent) {
        items.removeAll { $0.id == recent.id }
        items.insert(recent, at: 0)
        if items.count > 10 { items.removeLast(items.count - 10) }
        keep()
    }

    /// What it is called now.
    func name(_ id: PaletteRecent.ID, _ title: String, _ subtitle: String) {
        guard let place = items.firstIndex(where: { $0.id == id }), items[place].title != title || items[place].subtitle != subtitle else { return }
        (items[place].title, items[place].subtitle) = (title, subtitle)
        keep()
    }

    private func keep() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// Advanced settings ▸ „Golește recentele ⌘K".
    func clear() {
        items = []
        UserDefaults.standard.removeObject(forKey: Self.key)
    }
}
