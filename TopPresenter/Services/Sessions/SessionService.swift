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
                        displayReference, snapshotText):
            payload.translation = translation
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
            if !item.content.isEmpty { return .bible(text: item.content, reference: item.subtitle, translationName: "") }
            return .missing(String(localized: "Referință biblică incompletă", comment: "Missing session item reason"))
        }
        let wanted = p.translation.lowercased()
        let modules = (try? context.fetch(FetchDescriptor<BibleModule>())) ?? []
        guard let module = modules.first(where: { $0.abbreviation.lowercased() == wanted }) else {
            return .missing(String(localized: "Traducerea \(p.translation) nu e în bibliotecă", comment: "Missing session item reason"))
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
            return .missing(String(localized: "Pasajul \(p.bookName) \(p.chapter) lipsește din \(p.translation)", comment: "Missing session item reason"))
        }
        let bookID = book.id
        var chapterQuery = FetchDescriptor<BibleChapter>(
            predicate: #Predicate { $0.book?.id == bookID && $0.chapterNumber == chapterNumber })
        chapterQuery.fetchLimit = 1
        guard let chapter = (try? context.fetch(chapterQuery))?.first else {
            return .missing(String(localized: "Pasajul \(p.bookName) \(p.chapter) lipsește din \(p.translation)", comment: "Missing session item reason"))
        }
        let end = max(p.verseEnd, p.verseStart)
        let chapterID = chapter.id, start = p.verseStart
        let verseQuery = FetchDescriptor<BibleVerse>(
            predicate: #Predicate { $0.chapter?.id == chapterID && $0.verseNumber >= start && $0.verseNumber <= end },
            sortBy: [SortDescriptor(\.verseNumber)])
        let verses = (try? context.fetch(verseQuery)) ?? []
        guard !verses.isEmpty else {
            return .missing(String(localized: "Versetele \(p.verseStart)-\(end) lipsesc", comment: "Missing session item reason"))
        }
        let text = verses.map(\.text).joined(separator: " ")
        let range = p.verseStart == end ? "\(p.verseStart)" : "\(p.verseStart)-\(end)"
        // The translation's language — this is projected, not read by the operator.
        let reference = "\(book.presentationName) \(p.chapter):\(range)"
        return .bible(text: text, reference: reference, translationName: module.abbreviation)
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
        // The song's own id first — indexed, one row, and it survives renames.
        var song: Song?
        if let id = UUID(uuidString: p.songID) {
            var d = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            song = (try? context.fetch(d))?.first
        }
        func matchesKey(_ s: Song) -> Bool {
            HistoryStore.songKey(ccli: s.ccliNumber, title: s.title,
                                 source: s.collection?.sourceFormat ?? "") == p.songKey
        }
        // FAST PATH: "ccli:NNN" keys resolve via an indexed predicate — a 60k-song
        // library must never be fetched wholesale just to find one song.
        if song != nil {
            // found by id
        } else if p.songKey.hasPrefix("ccli:") {
            let ccli = String(p.songKey.dropFirst(5))
            var d = FetchDescriptor<Song>(predicate: #Predicate { $0.ccliNumber == ccli })
            d.fetchLimit = 8
            song = ((try? context.fetch(d)) ?? []).first {
                HistoryStore.songKey(ccli: $0.ccliNumber, title: $0.title,
                                     source: $0.collection?.sourceFormat ?? "") == p.songKey
            }
        } else {
            // The stored title, exactly — `title` is indexed. The session panel
            // resolves every row on every render, and this used to fetch the
            // WHOLE library (40 000 songs, a regular expression each) per row.
            let title = p.songTitle
            var d = FetchDescriptor<Song>(predicate: #Predicate { $0.title == title })
            d.fetchLimit = 16
            song = ((try? context.fetch(d)) ?? []).first(where: matchesKey)
            if song == nil {
                // Last resort, for a title that changed since: the normalized scan.
                song = ((try? context.fetch(FetchDescriptor<Song>())) ?? []).first(where: matchesKey)
            }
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
}

private struct MediaItemResolver: SessionItemResolving {
    let itemType = "media"

    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        if let id = UUID(uuidString: p.mediaID) {
            var d = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            if let byID = (try? context.fetch(d))?.first { return .media(byID) }
        }
        let name = p.mediaName.isEmpty ? item.title : p.mediaName
        var byNameQuery = FetchDescriptor<MediaItem>(predicate: #Predicate { $0.name == name })
        byNameQuery.fetchLimit = 1
        if let byName = (try? context.fetch(byNameQuery))?.first { return .media(byName) }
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
