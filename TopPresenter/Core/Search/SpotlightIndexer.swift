//
//  SpotlightIndexer.swift
//  TopPresenter
//
//  Publishes songs + sessions to the SYSTEM Spotlight index so they're
//  findable outside the app (⌘Space). Reindexing piggybacks on SearchIndex
//  rebuilds (already debounced, fired only on .libraryDidChange) — no extra
//  invalidation plumbing. Clicking a result deep-links back via
//  NSUserActivity (CSSearchableItemActionType), handled in TopPresenterApp.
//  Native CoreSpotlight only — no entitlements required.
//

import Foundation
import CoreSpotlight

nonisolated enum SpotlightIndexer {
    static let songDomain = "songs"
    static let sessionDomain = "sessions"

    /// Replace the given domains with fresh projections, in batches. A nil
    /// argument leaves that domain alone: a session edit used to delete and
    /// re-push all 40 000 songs as well.
    ///
    /// The caller runs this on a detached task and chains each push behind the
    /// previous one (`SearchIndex.pushSpotlight`); cancellation stops it between
    /// batches.
    static func reindex(songs: [SongIndexEntry]?, sessions: [SessionIndexEntry]?) async {
        let index = CSSearchableIndex.default()
        var domains: [String] = []
        if songs != nil { domains.append(songDomain) }
        if sessions != nil { domains.append(sessionDomain) }
        guard !domains.isEmpty else { return }
        try? await index.deleteSearchableItems(withDomainIdentifiers: domains)

        var items: [CSSearchableItem] = []
        items.reserveCapacity((songs?.count ?? 0) + (sessions?.count ?? 0))
        for s in songs ?? [] { items.append(songItem(s)) }
        for s in sessions ?? [] {
            let attr = CSSearchableItemAttributeSet(contentType: .text)
            attr.title = s.name
            attr.contentDescription = s.date.formatted(date: .complete, time: .omitted)
            items.append(CSSearchableItem(uniqueIdentifier: "session:\(s.id.uuidString)",
                                          domainIdentifier: sessionDomain, attributeSet: attr))
        }

        await push(items, to: index)
    }

    /// Replace the items of the given songs (same identifier, so an edited song
    /// overwrites its old item) and drop the removed ones. A named edit, delete
    /// or small import goes through here; before, Spotlight saw a song edit only
    /// at the next full rebuild.
    static func update(songs: [SongIndexEntry], removing removed: [UUID]) async {
        let index = CSSearchableIndex.default()
        if !removed.isEmpty {
            try? await index.deleteSearchableItems(withIdentifiers: removed.map { "song:\($0.uuidString)" })
        }
        await push(songs.map(songItem), to: index)
    }

    private static func songItem(_ s: SongIndexEntry) -> CSSearchableItem {
        let attr = CSSearchableItemAttributeSet(contentType: .text)
        attr.title = s.title
        attr.contentDescription = s.author.isEmpty ? s.firstLine : s.author
        attr.keywords = [s.songbookName, s.language, s.collectionName].filter { !$0.isEmpty }
        return CSSearchableItem(uniqueIdentifier: "song:\(s.id.uuidString)",
                                domainIdentifier: songDomain, attributeSet: attr)
    }

    /// In batches of 1000; cancellation stops it between batches.
    private static func push(_ items: [CSSearchableItem], to index: CSSearchableIndex) async {
        var start = 0
        while start < items.count {
            if Task.isCancelled { return }
            let end = min(start + 1000, items.count)
            try? await index.indexSearchableItems(Array(items[start..<end]))
            start = end
        }
    }

    /// "song:<uuid>" / "session:<uuid>" → (kind, id). nil for anything else.
    static func parse(identifier: String) -> (kind: String, id: UUID)? {
        let parts = identifier.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              parts[0] == "song" || parts[0] == "session",
              let id = UUID(uuidString: String(parts[1])) else { return nil }
        return (String(parts[0]), id)
    }
}
