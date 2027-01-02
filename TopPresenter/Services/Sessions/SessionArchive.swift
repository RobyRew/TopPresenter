//
//  SessionArchive.swift
//  TopPresenter
//
//  .tpschedule import/export — a FLAT versioned JSON file (not a package):
//  sessions are lists of stable REFERENCES, so media is not embedded; a
//  `requiredMedia` manifest tells the receiving operator what to import, and
//  unresolved items degrade to the existing `.missing` handling. Same resilience
//  rules as the GOAT formats: schemaVersion + decodeIfPresent everywhere.
//

import Foundation
import SwiftData

// MARK: - Archive format

struct SessionArchive: Codable {
    var schemaVersion = 1
    var format = "TopPresenter Session"
    /// Stable identity, so a session opened twice is recognised rather than
    /// duplicated. Empty on files written before it existed.
    var sessionID = ""
    var name = ""
    var dateISO = ""
    var notes = ""
    var items: [Item] = []
    var requiredMedia: [MediaRef] = []

    struct Item: Codable {
        var itemType = "text"
        var title = ""
        var content = ""
        var subtitle = ""
        var order = 0
        var payload = SessionItemPayload()

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            itemType = try c.decodeIfPresent(String.self, forKey: .itemType) ?? "text"
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
            content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
            subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
            order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
            payload = try c.decodeIfPresent(SessionItemPayload.self, forKey: .payload) ?? SessionItemPayload()
        }
    }

    struct MediaRef: Codable {
        var name = ""
        var mediaType = ""

        init(name: String, mediaType: String) {
            self.name = name
            self.mediaType = mediaType
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            mediaType = try c.decodeIfPresent(String.self, forKey: .mediaType) ?? ""
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? "TopPresenter Session"
        sessionID = try c.decodeIfPresent(String.self, forKey: .sessionID) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        dateISO = try c.decodeIfPresent(String.self, forKey: .dateISO) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
        requiredMedia = try c.decodeIfPresent([MediaRef].self, forKey: .requiredMedia) ?? []
    }
}

// MARK: - Export / Import service

/// What importing one session file did.
enum SessionImportOutcome: Equatable { case imported, replaced, skipped }

enum SessionArchiveService {
    /// nonisolated: an immutable constant that `ImportCatalog` derives its
    /// session entry from, so the extension is written down exactly once.
    nonisolated static let fileExtension = "tpschedule"

    /// Serialize a session (pretty + sorted keys, like the GOAT exports).
    static func export(_ schedule: ServiceSchedule) throws -> Data {
        var archive = SessionArchive()
        archive.sessionID = schedule.portableID
        archive.name = schedule.name
        archive.dateISO = ISO8601DateFormatter().string(from: schedule.date)
        archive.notes = schedule.notes
        archive.items = schedule.sortedItems.map { item in
            var a = SessionArchive.Item()
            a.itemType = item.itemType
            a.title = item.title
            a.content = item.content
            a.subtitle = item.subtitle
            a.order = item.order
            a.payload = SessionService.payload(for: item)
            // An item from before the place was kept, for a library where the
            // arrangement has another id.
            if a.payload.versionPlace == nil, !a.payload.versionName.isEmpty, let context = item.modelContext,
               case .song(_, let version) = SessionService.resolve(item, context: context) {
                a.payload.versionPlace = version?.order
            }
            return a
        }
        // Manifest: what media the receiving library needs for full resolution.
        archive.requiredMedia = archive.items
            .filter { $0.itemType == "media" }
            .map { SessionArchive.MediaRef(name: $0.payload.mediaName.isEmpty ? $0.title : $0.payload.mediaName,
                                           mediaType: $0.subtitle.lowercased()) }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }

    /// The identity of a session already in the library.
    static func identity(of schedule: ServiceSchedule) -> SessionIdentity {
        let items = schedule.sortedItems
        return SessionIdentity(
            sessionID: schedule.portableID,
            name: schedule.name,
            dateISO: ISO8601DateFormatter().string(from: schedule.date),
            itemCount: items.count,
            itemTypes: items.map(\.itemType),
            itemsDigest: itemsDigest(items.map { ($0.itemType, $0.title, $0.subtitle, $0.content) }),
            notes: schedule.notes
        )
    }

    /// What a session's items say, in order. Payloads are left out: a media
    /// payload is re-linked to the local library on import, so it never
    /// matches the sender's.
    static func itemsDigest(_ items: [(type: String, title: String, subtitle: String, content: String)]) -> String {
        items.map { [$0.type, $0.title, $0.subtitle, $0.content].joined(separator: "\u{1F}") }
            .joined(separator: "\u{1E}")
    }

    /// Import a .tpschedule: recreates the session + items, re-linking media
    /// payloads to the LOCAL library (by id, else by name). Returns the new
    /// session and the media names that did NOT resolve (for the user alert).
    /// - Parameter run: shared caches for a BATCH. Without one this reads every
    ///   session AND the entire media library per file — see `ImportRun`.
    /// - Parameter policy: what to do with a session that is already here
    ///   with other items: `.replace` rewrites its items, `.skip` keeps it,
    ///   `.keepBoth` adds a separate copy. The import sheet's choice used to be
    ///   ignored.
    @discardableResult
    static func importSession(_ data: Data, context: ModelContext, run: ImportRun? = nil,
                              policy: DuplicatePolicy = .replace)
        throws -> (schedule: ServiceSchedule, unresolvedMedia: [String], outcome: SessionImportOutcome) {
        // Identity check FIRST, strictly: the resilient archive decoder defaults
        // missing keys, so it would happily "decode" foreign JSON. The format
        // marker must actually be present (same keying as the Bible/Song imports).
        struct FormatProbe: Codable { var format: String? }
        let probe = try JSONDecoder().decode(FormatProbe.self, from: data)
        guard probe.format == "TopPresenter Session" else {
            throw NSError(domain: "TopPresenter.SessionArchive", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "Fișierul nu este o sesiune TopPresenter.",
                                                  comment: "Import error"),
            ])
        }
        let archive = try JSONDecoder().decode(SessionArchive.self, from: data)

        let date = ISO8601DateFormatter().date(from: archive.dateISO) ?? .now

        // Is this session already here? `context.insert(schedule)` used to run
        // unconditionally, with no identity check of ANY kind, so opening the
        // same .tpschedule twice simply gave you it twice — and nothing said so.
        // Primed once per run and maintained below, so the second copy of a
        // session in one batch is recognised as the duplicate it is.
        if let run, run.knownSessions == nil {
            let all = (try? context.fetch(FetchDescriptor<ServiceSchedule>())) ?? []
            run.knownSessions = all
            run.knownSessionIdentities = all.map(identity(of:))
        }
        let existing: [ServiceSchedule]
        let existingIdentities: [SessionIdentity]
        if let run, let cached = run.knownSessions {
            existing = cached
            existingIdentities = run.knownSessionIdentities
        } else {
            existing = (try? context.fetch(FetchDescriptor<ServiceSchedule>())) ?? []
            existingIdentities = existing.map(identity(of:))
        }
        // By `order`, the file's own sequence breaking ties. A file whose
        // items share an `order` (or have none: it decodes as 0) was imported
        // with those values, and equal items are then sorted by their new
        // random ids: the running order came out shuffled, and the same file
        // imported again never matched itself.
        let ordered = archive.items.enumerated()
            .sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }
            .map(\.element)
        let incoming = SessionIdentity(
            sessionID: archive.sessionID,
            name: archive.name,
            dateISO: archive.dateISO,
            itemCount: archive.items.count,
            itemTypes: ordered.map(\.itemType),
            itemsDigest: itemsDigest(ordered.map { ($0.itemType, $0.title, $0.subtitle, $0.content) }),
            notes: archive.notes
        )
        let verdict = DuplicateResolver.verdict(for: incoming, against: existingIdentities)
        var replacing: ServiceSchedule?
        var keepingBoth = false
        switch verdict {
        case .identical(let match):
            return (existing[match.existingIndex], [], .skipped)
        case .sameIdentityDifferentContent(let match):
            switch policy {
            case .skip, .ask: return (existing[match.existingIndex], [], .skipped)
            case .keepBoth: keepingBoth = true
            case .replace, .merge, .addAsVersion: replacing = existing[match.existingIndex]
            }
        case .unique, .probable:
            break
        }

        let name = archive.name.isEmpty
            ? String(localized: "Sesiune importată", comment: "Default imported session name")
            : archive.name
        let schedule: ServiceSchedule
        // Those of the session that is replaced, until they are found again.
        var old: [ScheduleItem] = []
        if let target = replacing {
            // Same session, new running order: it keeps its id and its place in
            // the list, and so does every item that is still in it. The service
            // may be running: made anew, all of them were others, and it went on
            // from the number of the item it had been at.
            old = target.sortedItems
            target.name = name
            target.date = date
            target.notes = archive.notes
            schedule = target
        } else {
            schedule = ServiceSchedule(
                name: name, date: date, notes: archive.notes,
                // Carry the sender's identity, so this session stays ONE session
                // no matter how many libraries it passes through. A copy kept
                // beside the original takes its own, or later imports would
                // match whichever of the two was fetched first.
                sourceSessionID: keepingBoth ? "" : archive.sessionID
            )
            context.insert(schedule)
        }

        if let run, run.localMedia == nil {
            run.localMedia = (try? context.fetch(FetchDescriptor<MediaItem>())) ?? []
        }
        let localMedia = run?.localMedia ?? (try? context.fetch(FetchDescriptor<MediaItem>())) ?? []
        var unresolved: [String] = []

        for (position, archived) in ordered.enumerated() {
            let kept = old.firstIndex { $0.itemType == archived.itemType && $0.title == archived.title && $0.subtitle == archived.subtitle }
                ?? old.firstIndex { $0.itemType == archived.itemType && $0.title == archived.title }
            let item = kept.map { old.remove(at: $0) } ?? ScheduleItem(title: archived.title, itemType: archived.itemType, content: archived.content,
                                                                       subtitle: archived.subtitle, order: position)
            (item.content, item.subtitle, item.order) = (archived.content, archived.subtitle, position)
            var payload = archived.payload

            // Re-link media to THIS library: exact id, else name match.
            if archived.itemType == "media" {
                let name = payload.mediaName.isEmpty ? archived.title : payload.mediaName
                if let byID = localMedia.first(where: { $0.id.uuidString == payload.mediaID }) {
                    payload.mediaID = byID.id.uuidString
                    payload.mediaName = byID.name
                } else if let byName = localMedia.first(where: { $0.name == name }) {
                    payload.mediaID = byName.id.uuidString
                    payload.mediaName = byName.name
                } else {
                    unresolved.append(name)
                }
            }

            // By its id, or by its name: the presentation as it is here.
            if archived.itemType == "slides" {
                let name = payload.deckName.isEmpty ? archived.title : payload.deckName
                if let here = SlideDecks.find(UUID(uuidString: payload.deckID), named: name, in: context).first {
                    (payload.deckID, payload.deckName) = (here.deckID?.uuidString ?? "", here.deckName)
                } else {
                    unresolved.append(name)
                }
            }

            // A slide by itself: without it here, only its words are left.
            if archived.itemType == "text", let slide = UUID(uuidString: payload.slideID),
               (try? context.fetchCount(FetchDescriptor<PresentationSlide>(predicate: #Predicate { $0.id == slide }))) == 0 { unresolved.append(archived.title) }

            item.payloadJSON = payload.encodedJSON()
            guard kept == nil else { continue }
            schedule.add(item, in: context)
        }
        if !old.isEmpty { schedule.remove(old, in: context) }

        // Maintain the cache, or the next file in the batch compares against a
        // library that predates this session and imports it a second time. The
        // identity has to be taken HERE, after the items are attached: it counts
        // them and lists their types.
        if let run {
            if replacing != nil, let i = run.knownSessions?.firstIndex(where: { $0.id == schedule.id }),
               i < run.knownSessionIdentities.count {
                run.knownSessionIdentities[i] = identity(of: schedule)
            } else {
                run.knownSessions?.append(schedule)
                run.knownSessionIdentities.append(identity(of: schedule))
            }
        }

        try context.save()
        return (schedule, unresolved, replacing == nil ? .imported : .replaced)
    }
}
