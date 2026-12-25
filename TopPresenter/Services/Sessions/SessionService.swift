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
            TextItemResolver(), SlidesItemResolver(), BlankItemResolver(),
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
    ) { note in
        let kinds = note.userInfo?[Notification.Name.changedKindsKey] as? [String]
        MainActor.assumeIsolated {
            // An edit of a session says so too, and moved nothing in the
            // library: every missing row was looked for again after each one.
            if kinds == [ImportKind.session.rawValue] { return }
            missingVerdicts.removeAll()
            guard kinds?.contains(ImportKind.song.rawValue) ?? true else { return }
            // Only what the row names by its id is certain. One found by its
            // number or title is looked for again: a song of the same name was
            // projected on after the right one had been imported.
            songMatches = songMatches.filter { _, hit in hit.songID.map { hit.payload.contains($0.uuidString) } ?? false }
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
        let missing = locate(item, context: context).isMissing
        if remembered { missingVerdicts[item.id] = (item.payloadJSON, missing) }
        return missing
    }

    /// Resolve an item's stable reference back to presentable library content.
    static func resolve(_ item: ScheduleItem, context: ModelContext) -> SessionResolution {
        let found = locate(item, context: context)
        if case .song(let song, _) = found { context.currentSong(song.id) }
        return found
    }

    private static func locate(_ item: ScheduleItem, context: ModelContext) -> SessionResolution {
        guard let resolver = resolvers[item.itemType] else {
            // Unknown kind (from a newer app version) → present the snapshot text.
            return .text(title: item.title, content: item.content)
        }
        return resolver.resolve(payload(for: item), item: item, context: context)
    }

    /// What the slide a text was added from brings besides its words, while it is
    /// in the library.
    static func extras(of item: ScheduleItem, context: ModelContext) -> SlideExtras {
        guard item.itemType == "text", item.payloadJSON.contains("slideID"), let id = UUID(uuidString: payload(for: item).slideID) else { return .init() }
        var one = FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.id == id })
        one.fetchLimit = 1
        return (try? context.fetch(one))?.first?.extras ?? .init()
    }

    /// „Sesiune – duminică, 6 iul."
    static func defaultName(for date: Date) -> String {
        String(localized: "Sesiune", comment: "Default session name prefix") + " – " + date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    /// The next one, from today on; else the last there was.
    static func upcoming(in context: ModelContext) -> ServiceSchedule? {
        let today = Calendar.current.startOfDay(for: .now)
        var next = FetchDescriptor<ServiceSchedule>(predicate: #Predicate { $0.date >= today }, sortBy: [SortDescriptor(\.date)])
        var last = FetchDescriptor<ServiceSchedule>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        (next.fetchLimit, last.fetchLimit) = (1, 1)
        return (try? context.fetch(next))?.first ?? (try? context.fetch(last))?.first
    }

    /// Without a name it is called after its date.
    @discardableResult
    static func createSession(name: String, date: Date = .now, notes: String = "", context: ModelContext) -> ServiceSchedule {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let schedule = ServiceSchedule(name: trimmed.isEmpty ? defaultName(for: date) : trimmed, date: date, notes: notes)
        context.insert(schedule)
        context.saveOrReport()
        Notification.Name.postLibraryChange(.session)
        return schedule
    }

    /// Append a draft to a session: stamps the stable payload + a display snapshot
    /// (title/content/subtitle) so the running order stays readable even if the
    /// referenced content is later deleted.
    ///
    /// nil when it could not be saved: the operator has been told, and the
    /// session does not have it.
    @discardableResult
    static func append(_ draft: SessionItemDraft, to schedule: ServiceSchedule,
                       context: ModelContext) -> ScheduleItem? {
        let nextOrder = (schedule.items.map(\.order).max() ?? -1) + 1
        var payload = SessionItemPayload()
        let item: ScheduleItem

        switch draft {
        case let .bible(translation, bookNumber, bookName, chapter, verseStart, verseEnd,
                        displayReference, snapshotText, moduleID, verses):
            payload.translation = translation
            payload.moduleID = moduleID?.uuidString ?? ""
            payload.bookNumber = bookNumber
            payload.bookName = bookName
            payload.chapter = chapter
            payload.verseStart = verseStart
            payload.verseEnd = verseEnd
            if let verses, verses.hasGap { payload.verses = verses.text }
            item = ScheduleItem(title: displayReference, itemType: "bible",
                                content: snapshotText, subtitle: displayReference, order: nextOrder)

        case let .song(song, version):
            payload.songKey = song.chordKey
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
                                content: "", subtitle: media.kindName, order: nextOrder)

        case let .text(title, content, subtitle, slide):
            payload.slideID = slide?.uuidString ?? ""
            item = ScheduleItem(title: title, itemType: "text",
                                content: content, subtitle: subtitle, order: nextOrder)

        case let .slides(deck):
            payload.deckID = deck.id.uuidString
            payload.deckName = deck.name
            // The words of its first slide, for a version that knows no
            // presentations.
            item = ScheduleItem(title: deck.name, itemType: "slides", content: deck.slides.first?.content ?? "", subtitle: "", order: nextOrder)

        case .blank:
            item = ScheduleItem(title: String(localized: "Ecran negru", comment: "Blank session item"),
                                itemType: "blank", content: "", subtitle: "", order: nextOrder)
        }

        item.payloadJSON = payload.encodedJSON()
        item.schedule = schedule
        context.insert(item)
        guard context.saveOrReport() else {
            // A deleted object stays in the relationship until a save.
            schedule.items.removeAll { $0.id == item.id }
            context.delete(item)
            return nil
        }
        return item
    }
}

// MARK: - Built-in resolvers

private struct BibleItemResolver: SessionItemResolving {
    let itemType = "bible"

    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        // Legacy free-form bible items (no payload) → present the snapshot.
        guard !p.translation.isEmpty || !p.moduleID.isEmpty, p.bookNumber > 0, p.chapter > 0 else {
            if !item.content.isEmpty { return .savedPassage(text: item.content, reference: item.subtitle, translation: "") }
            return .missing(String(localized: "Referință biblică incompletă", comment: "Missing session item reason"))
        }
        // What was saved with the item, for when the library cannot give the
        // passage: a session from another Mac whose translation is not
        // installed here was skipped although every reading carried its text.
        func snapshot(_ reason: String) -> SessionResolution {
            item.content.isEmpty
                ? .missing(reason)
                : .savedPassage(text: item.content, reference: item.subtitle, translation: p.translation)
        }
        let nav = BibleNavigator.shared
        let byID = UUID(uuidString: p.moduleID).flatMap { nav.module(id: $0, in: context) }
        guard let module = byID ?? (p.translation.isEmpty ? nil : nav.module(abbreviation: p.translation, in: context)) else {
            return snapshot(String(localized: "Traducerea \(p.translation) nu e în bibliotecă", comment: "Missing session item reason"))
        }
        guard let found = nav.passage(moduleID: module.id, bookNumber: p.bookNumber, chapter: p.chapter, in: context) else {
            return snapshot(String(localized: "Pasajul \(p.bookName) \(p.chapter) lipsește din \(p.translation)", comment: "Missing session item reason"))
        }
        let wanted = p.verseNumbers
        let verses = found.verses.filter { wanted?.includes($0) ?? false }
        guard let passage = BiblePassage(module: module, book: found.book, chapter: found.chapter, verses: verses) else {
            return snapshot(String(localized: "Versetele \(wanted?.text ?? "") lipsesc", comment: "Missing session item reason"))
        }
        return .bible(passage)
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
        var song: Song?
        let remembered = SessionService.rememberedSong(for: item)
        if let id = remembered ?? nil { song = Self.song(id: id, in: context) }
        // Not looked for yet, or deleted since.
        if song == nil, remembered != .some(nil) {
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

    /// The song a row names: its id, then its CCLI number with its title, then
    /// its title, exactly and then normalized, then the number alone. The stored key also carries the collection's
    /// source format, which differs from library to library ("mixed",
    /// "openlyrics", "manual"), so a session imported from another Mac marked
    /// songs this library HAS as missing. A key match is preferred; any song
    /// with the title is accepted.
    private static func find(_ p: SessionItemPayload, in context: ModelContext) -> Song? {
        if let id = UUID(uuidString: p.songID), let byID = song(id: id, in: context) { return byID }
        func matchesKey(_ song: Song) -> Bool { song.chordKey == p.songKey }
        // Letters of every script: by the key of the history, two titles in
        // Cyrillic were always the same one.
        let title = p.songTitle, wanted = SongText.key(title)
        func isCalledTheSame(_ song: Song) -> Bool { !wanted.isEmpty && SongText.key(song.title) == wanted }
        let written = p.songKey.hasPrefix("ccli:") ? String(p.songKey.dropFirst(5)) : "", ccli = SongText.ccli(written)
        var byNumber: Song?
        // Not "0", nor another text that is no number.
        if !ccli.isEmpty {
            // Its translations have the number too: the one that is called the
            // same, or the session went on with a song in another language. And
            // that one may be here without its number.
            var one = FetchDescriptor<Song>(predicate: #Predicate { ($0.ccliNumber == ccli || $0.ccliNumber == written) && $0.title == title })
            one.fetchLimit = 1
            if let song = (try? context.fetch(one))?.first { return song }
            var all = FetchDescriptor<Song>(predicate: #Predicate { $0.ccliNumber == ccli || $0.ccliNumber == written })
            all.fetchLimit = 50
            let songs = (try? context.fetch(all)) ?? []
            if let song = songs.first(where: isCalledTheSame) { return song }
            byNumber = songs.first
        }
        guard !title.isEmpty else { return byNumber }
        var exact = FetchDescriptor<Song>(predicate: #Predicate { $0.title == title })
        exact.fetchLimit = 16
        let sameTitle = (try? context.fetch(exact)) ?? []
        // Of the same title with another number: another song.
        if byNumber != nil { return sameTitle.first { SongText.ccli($0.ccliNumber).isEmpty } ?? byNumber }
        if let hit = sameTitle.first(where: matchesKey) ?? sameTitle.first { return hit }
        // A title that changed since (case, diacritics, punctuation): narrowed
        // in the store by its longest words, compared normalized here. By one
        // word and with a limit of 500 rows, "Domnul meu, Isus" was not found
        // in a library where 600 titles have "Domnul".
        let words = title.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
        guard let first = words.first else { return nil }
        let second = words.dropFirst().first ?? first, third = words.dropFirst(2).first ?? first
        var narrowed = FetchDescriptor<Song>(predicate: #Predicate {
            $0.title.localizedStandardContains(first) && $0.title.localizedStandardContains(second)
                && $0.title.localizedStandardContains(third)
        })
        narrowed.propertiesToFetch = [\.id, \.title]
        return ((try? context.fetch(narrowed)) ?? []).first(where: isCalledTheSame)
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

private struct SlidesItemResolver: SessionItemResolving {
    let itemType = "slides"
    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        let name = p.deckName.isEmpty ? item.title : p.deckName
        let slides = SlideDecks.find(UUID(uuidString: p.deckID), named: name, in: context)
        return slides.isEmpty ? .missing(String(localized: "“\(name)” is not in the library any more", comment: "Missing session item reason")) : .slides(slides)
    }
}

private struct BlankItemResolver: SessionItemResolving {
    let itemType = "blank"
    func resolve(_ p: SessionItemPayload, item: ScheduleItem, context: ModelContext) -> SessionResolution {
        .blank
    }
}
