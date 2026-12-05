//
//  SessionService.swift
//  TopPresenter
//
//  Session CRUD + reference resolution. Resolution runs through a registry of
//  per-itemType resolvers so future kinds (countdown, slide decks, …) plug in by
//  conforming to SessionItemResolving and registering — no switch to grow.
//

import Foundation
import SwiftData

// MARK: - Resolver protocol (extension point for future item kinds)

protocol SessionItemResolving {
    /// The ScheduleItem.itemType this resolver owns.
    var itemType: String { get }
    func resolve(_ payload: SessionItemPayload, item: ScheduleItem,
                 context: ModelContext) -> SessionResolution
}

// MARK: - Service

enum SessionService {
    /// itemType → resolver. Registered once; extend for new kinds.
    static let resolvers: [String: any SessionItemResolving] = {
        let all: [any SessionItemResolving] = [
            BibleItemResolver(), SongItemResolver(), MediaItemResolver(),
            TextItemResolver(), BlankItemResolver(),
        ]
        return Dictionary(uniqueKeysWithValues: all.map { ($0.itemType, $0) })
    }()

    static func payload(for item: ScheduleItem) -> SessionItemPayload {
        SessionItemPayload.decode(fromJSON: item.payloadJSON)
    }

    // MARK: Per-row memo
    //
    // Every render of the session panel resolved every row, and a song that
    // was no longer in the library fell through to a lookup per row per render.
    // What a row resolves to is remembered here, checked against the row's
    // payload, and forgotten on every library change.

    private static var songMatches: [UUID: (payload: String, songID: UUID?)] = [:]
    private static var missingVerdicts: [UUID: (payload: String, missing: Bool)] = [:]
    private static let memoReset: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: .libraryDidChange, object: nil, queue: .main
    ) { _ in
        MainActor.assumeIsolated {
            songMatches.removeAll()
            missingVerdicts.removeAll()
        }
    }

    /// The song a row resolved to before (`.some(nil)` = it was missing), or
    /// nil when the row has not been resolved since the last library change.
    static func rememberedSong(for item: ScheduleItem) -> UUID?? {
        _ = memoReset
        guard let hit = songMatches[item.id], hit.payload == item.payloadJSON else { return nil }
        return .some(hit.songID)
    }

    static func rememberSong(_ id: UUID?, for item: ScheduleItem) {
        _ = memoReset
        songMatches[item.id] = (item.payloadJSON, id)
    }

    /// Whether a row has nothing to present, remembered until the library changes.
    ///
    /// Not remembered for media: whether a media row can be shown depends on
    /// its FILE being there, which no library change announces. A session
    /// opened with the drive unplugged kept its rows marked missing after the
    /// drive came back, and a file deleted later kept a normal-looking row.
    static func isMissing(_ item: ScheduleItem, context: ModelContext) -> Bool {
        _ = memoReset
        let remembered = item.itemType != "media"
        if remembered, let hit = missingVerdicts[item.id], hit.payload == item.payloadJSON { return hit.missing }
        let missing = resolve(item, context: context).isMissing
        if remembered { missingVerdicts[item.id] = (item.payloadJSON, missing) }
        return missing
    }

    /// Resolve an item's stable reference back to presentable library content.
    static func resolve(_ item: ScheduleItem, context: ModelContext) -> SessionResolution {
        guard let resolver = resolvers[item.itemType] else {
            // Unknown kind (from a newer app version) → present the snapshot text.
            return .text(title: item.title, content: item.content)
        }
        return resolver.resolve(payload(for: item), item: item, context: context)
    }

    /// Create a session; empty name gets a dated default („Sesiune – duminică, 6 iul.").
    @discardableResult
    static func createSession(name: String, date: Date = .now, context: ModelContext) -> ServiceSchedule {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = String(localized: "Sesiune", comment: "Default session name prefix")
            + " – " + date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        let schedule = ServiceSchedule(name: trimmed.isEmpty ? fallback : trimmed, date: date)
        context.insert(schedule)
        try? context.save()
        Notification.Name.postLibraryChange(.session)
        return schedule
    }

    /// Append a draft to a session: stamps the stable payload + a display snapshot
    /// (title/content/subtitle) so the running order stays readable even if the
    /// referenced content is later deleted.
    @discardableResult
    static func append(_ draft: SessionItemDraft, to schedule: ServiceSchedule,
                       context: ModelContext) -> ScheduleItem {
        let nextOrder = (schedule.items.map(\.order).max() ?? -1) + 1
        var payload = SessionItemPayload()
        let item: ScheduleItem

        switch draft {
        case let .bible(translation, bookNumber, bookName, chapter, verseStart, verseEnd,
                        displayReference, snapshotText, moduleID):
            payload.translation = translation
            payload.moduleID = moduleID?.uuidString ?? ""
            payload.bookNumber = bookNumber
            payload.bookName = bookName
            payload.chapter = chapter
            payload.verseStart = verseStart
            payload.verseEnd = verseEnd
            item = ScheduleItem(title: displayReference, itemType: "bible",
                                content: snapshotText, subtitle: displayReference, order: nextOrder)

        case let .song(song, version):
            payload.songKey = HistoryStore.songKey(ccli: song.ccliNumber, title: song.title,
                                                   source: song.collection?.sourceFormat ?? "")
            payload.songTitle = song.title
            payload.songID = song.id.uuidString
            payload.versionID = version?.id.uuidString ?? ""
            payload.versionName = version?.name ?? ""
            let subtitle = [song.author, version?.name ?? ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")
            item = ScheduleItem(title: song.title, itemType: "song",
                                content: "", subtitle: subtitle, order: nextOrder)

        case let .media(media):
            payload.mediaID = media.id.uuidString
            payload.mediaName = media.name
            item = ScheduleItem(title: media.name, itemType: "media",
                                content: "", subtitle: media.mediaType.capitalized, order: nextOrder)

        case let .text(title, content):
            item = ScheduleItem(title: title, itemType: "text",
                                content: content, subtitle: "", order: nextOrder)

        case .blank:
            item = ScheduleItem(title: String(localized: "Ecran negru", comment: "Blank session item"),
                                itemType: "blank", content: "", subtitle: "", order: nextOrder)
        }

        item.payloadJSON = payload.encodedJSON()
        item.schedule = schedule
        context.insert(item)
        try? context.save()
        return item
    }
}

// MARK: - Built-in resolvers

private struct BibleItemResolver: SessionItemResolving {
    let itemType = "bible"

    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        // Legacy free-form bible items (no payload) → present the snapshot.
        guard !p.translation.isEmpty, p.bookNumber > 0, p.chapter > 0 else {
            if !item.content.isEmpty { return .bible(text: item.content, reference: item.subtitle, translationName: "", moduleID: nil) }
            return .missing(String(localized: "Referință biblică incompletă", comment: "Missing session item reason"))
        }
        // What was saved with the item, for when the library cannot give the
        // passage: a session from another Mac whose translation is not
        // installed here was skipped although every reading carried its text.
        func snapshot(_ reason: String) -> SessionResolution {
            item.content.isEmpty
                ? .missing(reason)
                : .bible(text: item.content, reference: item.subtitle, translationName: p.translation, moduleID: nil)
        }
        let nav = BibleNavigator.shared
        let byID = UUID(uuidString: p.moduleID).flatMap { nav.module(id: $0, in: context) }
        guard let module = byID ?? nav.module(abbreviation: p.translation, in: context) else {
            return snapshot(String(localized: "Traducerea \(p.translation) nu e în bibliotecă", comment: "Missing session item reason"))
        }
        // Targeted fetches, ONE relationship hop each (a predicate may not
        // traverse two). Walking `module.books` → `book.chapters` →
        // `chapter.verses` on every render of the session panel pinned whole
        // modules in the main context.
        let moduleID = module.id, bookNumber = p.bookNumber, chapterNumber = p.chapter
        var bookQuery = FetchDescriptor<BibleBook>(
            predicate: #Predicate { $0.module?.id == moduleID && $0.bookNumber == bookNumber })
        bookQuery.fetchLimit = 1
        guard let book = (try? context.fetch(bookQuery))?.first else {
            return snapshot(String(localized: "Pasajul \(p.bookName) \(p.chapter) lipsește din \(p.translation)", comment: "Missing session item reason"))
        }
        let bookID = book.id
        var chapterQuery = FetchDescriptor<BibleChapter>(
            predicate: #Predicate { $0.book?.id == bookID && $0.chapterNumber == chapterNumber })
        chapterQuery.fetchLimit = 1
        guard let chapter = (try? context.fetch(chapterQuery))?.first else {
            return snapshot(String(localized: "Pasajul \(p.bookName) \(p.chapter) lipsește din \(p.translation)", comment: "Missing session item reason"))
        }
        let end = max(p.verseEnd, p.verseStart)
        let chapterID = chapter.id, start = p.verseStart
        let verseQuery = FetchDescriptor<BibleVerse>(
            predicate: #Predicate { $0.chapter?.id == chapterID && $0.verseNumber >= start && $0.verseNumber <= end },
            sortBy: [SortDescriptor(\.verseNumber)])
        let verses = (try? context.fetch(verseQuery)) ?? []
        guard !verses.isEmpty else {
            return snapshot(String(localized: "Versetele \(p.verseStart)-\(end) lipsesc", comment: "Missing session item reason"))
        }
        let text = verses.map(\.text).joined(separator: " ")
        let range = p.verseStart == end ? "\(p.verseStart)" : "\(p.verseStart)-\(end)"
        // The translation's language — this is projected, not read by the operator.
        let reference = "\(book.presentationName) \(p.chapter):\(range)"
        return .bible(text: text, reference: reference, translationName: module.abbreviation, moduleID: module.id)
    }
}

private struct SongItemResolver: SessionItemResolving {
    let itemType = "song"

    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        // Legacy free-form song items → present the snapshot text.
        guard !p.songKey.isEmpty else {
            if !item.content.isEmpty { return .text(title: item.title, content: item.content) }
            return .missing(String(localized: "Cântec fără referință", comment: "Missing session item reason"))
        }
        let song: Song?
        if let remembered = SessionService.rememberedSong(for: item) {
            song = remembered.flatMap { Self.song(id: $0, in: context) }
        } else {
            song = Self.find(p, in: context)
            SessionService.rememberSong(song?.id, for: item)
        }
        guard let song else {
            return .missing(String(localized: "„\(p.songTitle)” nu mai e în bibliotecă", comment: "Missing session item reason"))
        }
        // Arrangement: exact id → name match → active version.
        var version: SongVersion? = nil
        if !p.versionID.isEmpty { version = song.versions.first { $0.id.uuidString == p.versionID } }
        if version == nil, !p.versionName.isEmpty { version = song.versions.first { $0.name == p.versionName } }
        return .song(song, version: version ?? song.activeVersion)
    }

    private static func song(id: UUID, in context: ModelContext) -> Song? {
        var d = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return (try? context.fetch(d))?.first
    }

    /// The song a row names: its id, then its CCLI number, then its title,
    /// exactly and then normalized. The stored key also carries the collection's
    /// source format, which differs from library to library ("mixed",
    /// "openlyrics", "manual"), so a session imported from another Mac marked
    /// songs this library HAS as missing. A key match is preferred; any song
    /// with the title is accepted.
    private static func find(_ p: SessionItemPayload, in context: ModelContext) -> Song? {
        if let id = UUID(uuidString: p.songID), let byID = song(id: id, in: context) { return byID }
        func matchesKey(_ s: Song) -> Bool {
            HistoryStore.songKey(ccli: s.ccliNumber, title: s.title,
                                 source: s.collection?.sourceFormat ?? "") == p.songKey
        }
        if p.songKey.hasPrefix("ccli:") {
            let ccli = String(p.songKey.dropFirst(5))
            var d = FetchDescriptor<Song>(predicate: #Predicate { $0.ccliNumber == ccli })
            d.fetchLimit = 8
            if let byCCLI = ((try? context.fetch(d)) ?? []).first { return byCCLI }
        }
        let title = p.songTitle
        guard !title.isEmpty else { return nil }
        var exact = FetchDescriptor<Song>(predicate: #Predicate { $0.title == title })
        exact.fetchLimit = 16
        let sameTitle = (try? context.fetch(exact)) ?? []
        if let hit = sameTitle.first(where: matchesKey) ?? sameTitle.first { return hit }
        // A title that changed since (case, diacritics, punctuation): narrowed
        // in the store by its longest word, compared normalized here. This was
        // a fetch of every song in the library, with a regular expression each.
        let normalized = HistoryStore.songKey(ccli: "", title: title, source: "")
        let words = title.components(separatedBy: CharacterSet.alphanumerics.inverted)
        guard let word = words.max(by: { $0.count < $1.count }), word.count >= 3 else { return nil }
        var narrowed = FetchDescriptor<Song>(predicate: #Predicate { $0.title.localizedStandardContains(word) })
        narrowed.fetchLimit = 500
        return ((try? context.fetch(narrowed)) ?? []).first {
            HistoryStore.songKey(ccli: "", title: $0.title, source: "") == normalized
        }
    }
}

private struct MediaItemResolver: SessionItemResolving {
    let itemType = "media"

    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        let name = p.mediaName.isEmpty ? item.title : p.mediaName
        var found: MediaItem?
        if let id = UUID(uuidString: p.mediaID) {
            var d = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            found = (try? context.fetch(d))?.first
        }
        if found == nil {
            var byNameQuery = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.name == name })
            byNameQuery.fetchLimit = 1
            found = (try? context.fetch(byNameQuery))?.first
        }
        // In the library AND its file still there: an item whose file had been
        // moved or deleted resolved, so the runner stepped onto it, nothing
        // showed, and the previous item stayed on the output.
        if let found, found.resolvedURL != nil { return .media(found) }
        return .missing(String(localized: "Fișierul media „\(name)” lipsește", comment: "Missing session item reason"))
    }
}

private struct TextItemResolver: SessionItemResolving {
    let itemType = "text"
    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        .text(title: item.title, content: item.content)
    }
}

private struct BlankItemResolver: SessionItemResolving {
    let itemType = "blank"
    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        .blank
    }
}
