//
//  SongLibrary.swift
//  TopPresenter
//
//  How an import reads and writes the songs of the library.
//
//  A library on disk is written with Core Data objects over the same file
//  (`SwiftDataModelBridge`), a fresh context per batch: about seven times the
//  rows per second of SwiftData, and nothing of an earlier batch is still in
//  memory. The import used to hold every song it had met until the end, and
//  opened every song of the target collection to add one. A library in memory
//  (tests, previews) has no file, and goes through its `ModelContext`.
//
//  A batch is one transaction: all of it is in the library, or none.
//

import CoreData
import Foundation
import SwiftData

nonisolated enum SongChange: Sendable {
    case add(id: UUID, SongRecord)
    /// More arrangements of a song, after the ones it has.
    case append(song: UUID, [SongRecord.Version], searchText: String)
    /// The same song with new content. Its id stays, and with it its place in
    /// sessions and its history.
    case replace(song: UUID, SongRecord)
    /// The lines (with chords) of an arrangement whose words are these.
    case setLines(song: UUID, version: Int, [[SongLine]])
}

nonisolated protocol SongLibrary {
    /// The songs with these ids, with what comparing needs of their lyrics.
    func songs(_ ids: [UUID]) throws -> [KnownSong]
    /// Candidates for being the same as `records`.
    func lookalikes(of records: [SongRecord]) async throws -> [UUID]
    /// Writes a batch into the collection with this name, made when missing.
    func write(_ changes: [SongChange], collection: String) throws
}

// MARK: - On disk

nonisolated final class StoredSongLibrary: SongLibrary {
    private let coordinator: NSPersistentStoreCoordinator
    private let catalog: SongCatalog
    private let storeURL: URL

    /// Throws for a store that has no file.
    init(container: ModelContainer) async throws {
        guard let catalog = SongCatalog(container: container), let url = container.configurations.first?.url else {
            throw SwiftDataModelBridge.StoreAccessError.inMemoryStore
        }
        // A container that has saved nothing yet has no file.
        coordinator = try SwiftDataModelBridge.coordinator(for: container)
        self.catalog = catalog
        storeURL = url
    }

    func lookalikes(of records: [SongRecord]) async throws -> [UUID] {
        // The songs the batch before this one wrote have to be found too.
        try await catalog.follow()
        return try await catalog.lookalikes(
            titleKeys: Set(records.map { SongText.key($0.title) }), cclis: Set(records.map(\.ccliNumber)),
            digests: Set(records.flatMap { $0.versions.compactMap { SongText.digest($0.text) } }))
    }

    func songs(_ ids: [UUID]) throws -> [KnownSong] {
        guard !ids.isEmpty else { return [] }
        let store = try SQLiteDatabase(url: storeURL, readOnly: true)
        let song = try store.prepare("""
        select s.Z_PK, s.ZTITLE, s.ZCCLINUMBER, c.ZNAME from ZSONG s left join ZSONGCOLLECTION c on c.Z_PK = s.ZCOLLECTION
        where s.ZID = ?
        """)
        let sections = try store.prepare("""
        select v.Z_PK, s.ZPLAINTEXT, (length(s.ZLINESJSON) - length(replace(s.ZLINESJSON, '"sym"', ''))) / 5
        from ZSONGVERSION v left join ZSONGSECTION s on s.ZVERSION = v.Z_PK where v.ZSONG = ?
        order by v.ZORDER, v.Z_PK, s.ZORDER
        """)
        var out: [KnownSong] = []
        for id in ids {
            try song.bind([.blob(id.sqliteBlob)])
            defer { song.reset() }
            guard try song.step() else { continue }
            var versions: [(texts: [String], chords: Int)] = []
            var current: Int64 = -1
            try sections.bind([.int(song.int(0))])
            while try sections.step() {
                if sections.int(0) != current { current = sections.int(0); versions.append(([], 0)) }
                guard !sections.isNull(1) else { continue }
                versions[versions.count - 1].texts.append(sections.string(1))
                versions[versions.count - 1].chords += Int(sections.int(2))
            }
            sections.reset()
            out.append(KnownSong(id: id, title: song.string(1), ccli: SongText.ccli(song.string(2)), collection: song.string(3),
                                 versions: versions.map { .init(sections: $0.texts, chords: $0.chords) }))
        }
        return out
    }

    func write(_ changes: [SongChange], collection name: String) throws {
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        context.undoManager = nil
        try context.performAndWait {
            func one(_ entity: String, _ key: String, _ value: CVarArg) throws -> NSManagedObject? {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.predicate = NSPredicate(format: "%K == %@", key, value)
                request.fetchLimit = 1
                return try context.fetch(request).first
            }
            func new(_ entity: String, _ columns: [String: Any], id: UUID = UUID()) -> NSManagedObject {
                let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
                row.setValuesForKeys(columns)
                row.setValue(id, forKey: "id")
                return row
            }
            var books: [String: NSManagedObject] = [:]
            func songbook(_ book: SongRecord.Songbook) throws -> NSManagedObject {
                if let known = books[book.name] { return known }
                let row = try one("Songbook", "name", book.name) ?? new("Songbook", [
                    "name": book.name, "publisher": book.publisher, "language": book.language, "year": book.year])
                books[book.name] = row
                return row
            }
            var target: NSManagedObject?
            func collection() throws -> NSManagedObject {
                if let target { return target }
                let row = try one("SongCollection", "name", name) ?? new("SongCollection", [
                    "name": name, "collectionDescription": "", "sourceFormat": "mixed", "importDate": Date.now])
                target = row
                return row
            }
            var made: [UUID: NSManagedObject] = [:]
            func song(_ id: UUID) throws -> NSManagedObject? { try made[id] ?? one("Song", "id", id as NSUUID) }

            func ordered(_ relation: String, of owner: NSManagedObject) -> [NSManagedObject] {
                (owner.value(forKey: relation) as? Set<NSManagedObject> ?? [])
                    .sorted { ($0.value(forKey: "order") as? Int ?? 0) < ($1.value(forKey: "order") as? Int ?? 0) }
            }
            /// `relation` holds these rows afterwards. The ones it has are
            /// written over in order: a replaced song kept its id, but a window
            /// showing it, or a session row naming its arrangement, was left
            /// with arrangements that were gone.
            @discardableResult
            func set(_ relation: String, of owner: NSManagedObject, to entity: String, _ columns: [[String: Any]]) -> [NSManagedObject] {
                let old = ordered(relation, of: owner)
                for extra in old.dropFirst(columns.count) { context.delete(extra) }
                let rows = columns.enumerated().map { index, columns in
                    guard old.indices.contains(index) else { return new(entity, columns) }
                    old[index].setValuesForKeys(columns)
                    return old[index]
                }
                owner.setValue(NSSet(array: rows), forKey: relation)
                return rows
            }
            func setSections(of version: NSManagedObject, _ sections: [SongRecord.Section]) {
                set("sections", of: version, to: "SongSection", sections.enumerated().map { $1.columns(order: $0) })
            }
            func fill(_ song: NSManagedObject, with record: SongRecord) throws {
                song.setValuesForKeys(record.columns())
                song.setValue(try record.songbook.map(songbook), forKey: "songbook")
                let rows = set("versions", of: song, to: "SongVersion", record.versions.enumerated().map { $1.columns(order: $0) })
                for (row, version) in zip(rows, record.versions) { setSections(of: row, version.sections) }
                let first = rows.indices.contains(record.original) ? rows[record.original].value(forKey: "id") as? UUID : nil
                song.setValue(first?.uuidString ?? "", forKey: "originalVersionID")
                // The flattened copy of the original, which the projector,
                // sessions and the index read.
                let original = record.versions.indices.contains(record.original) ? record.versions[record.original].sections : []
                set("verses", of: song, to: "SongVerse", original.enumerated().map { order, section in
                    ["label": section.label, "verseType": section.type, "text": section.plainText, "order": order]
                })
            }

            for change in changes {
                switch change {
                case .add(let id, let record):
                    let row = new("Song", ["modifiedDate": Date.now, "editLogJSON": "[]", "originalVersionID": ""], id: id)
                    row.setValue(try collection(), forKey: "collection")
                    try fill(row, with: record)
                    made[id] = row
                case .append(let id, let added, let text):
                    guard let song = try song(id) else { continue }
                    let base = (ordered("versions", of: song).last?.value(forKey: "order") as? Int ?? -1) + 1
                    for (offset, version) in added.enumerated() {
                        var version = version
                        if version.name.isEmpty { version.name = "Versiunea \(base + offset + 1)" }
                        let row = new("SongVersion", version.columns(order: base + offset))
                        row.setValue(song, forKey: "song")
                        setSections(of: row, version.sections)
                    }
                    song.setValue((song.value(forKey: "searchText") as? String ?? "") + " " + text, forKey: "searchText")
                    song.setValue(Date.now, forKey: "modifiedDate")
                case .replace(let id, let record):
                    guard let song = try song(id) else { continue }
                    try fill(song, with: record)
                    song.setValue(Date.now, forKey: "modifiedDate")
                case .setLines(let id, let index, let lines):
                    guard let song = try song(id) else { continue }
                    let rows = ordered("versions", of: song)
                    guard rows.indices.contains(index) else { continue }
                    let sections = ordered("sections", of: rows[index])
                    guard sections.count == lines.count else { continue }
                    for (section, lines) in zip(sections, lines) {
                        section.setValue(tpEncodeJSON(lines, fallback: "[]"), forKey: "linesJSON")
                        section.setValue(lines.map(\.text).joined(separator: "\n"), forKey: "plainText")
                    }
                    // The number the catalogue watches is the song's own row's.
                    song.setValue(Date.now, forKey: "modifiedDate")
                }
            }
            try context.save()
        }
    }
}

// MARK: - In memory

nonisolated final class ModelSongLibrary: SongLibrary {
    private let context: ModelContext

    init(context: ModelContext) { self.context = context }

    func lookalikes(of records: [SongRecord]) async throws -> [UUID] {
        // A library in memory is small: every song is a candidate.
        try context.fetch(FetchDescriptor<Song>()).map(\.id)
    }

    func songs(_ ids: [UUID]) throws -> [KnownSong] {
        try ids.compactMap { id in
            try song(id).map { song in
                KnownSong(id: id, title: song.title, ccli: SongText.ccli(song.ccliNumber), collection: song.collection?.name ?? "",
                          versions: song.sortedVersions.map { version in
                    .init(sections: version.sortedSections.map(\.plainText),
                          chords: version.sections.reduce(0) { $0 + $1.lines.reduce(0) { $0 + $1.chords.count } })
                })
            }
        }
    }

    private func song(_ id: UUID) throws -> Song? {
        var descriptor = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func write(_ changes: [SongChange], collection name: String) throws {
        do {
            for change in changes {
                switch change {
                case .add(let id, let record):
                    let row = Song(title: record.title)
                    row.id = id
                    context.insert(row)
                    row.collection = try collection(name)
                    row.fill(with: record, in: context)
                case .append(let id, let added, let text):
                    guard let song = try song(id) else { continue }
                    let base = (song.sortedVersions.last?.order ?? -1) + 1
                    for (offset, version) in added.enumerated() {
                        let row = SongVersion(version, order: base + offset)
                        if row.name.isEmpty { row.name = "Versiunea \(base + offset + 1)" }
                        row.song = song
                    }
                    song.searchText += " " + text
                    song.modifiedDate = .now
                case .replace(let id, let record):
                    try song(id)?.fill(with: record, in: context)
                case .setLines(let id, let index, let lines):
                    guard let song = try song(id), song.sortedVersions.indices.contains(index) else { continue }
                    let sections = song.sortedVersions[index].sortedSections
                    guard sections.count == lines.count else { continue }
                    for (section, lines) in zip(sections, lines) { section.lines = lines }
                    song.modifiedDate = .now
                }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private func collection(_ name: String) throws -> SongCollection {
        if let known = try context.fetch(FetchDescriptor<SongCollection>(predicate: #Predicate { $0.name == name })).first { return known }
        let made = SongCollection(name: name, sourceFormat: "mixed")
        context.insert(made)
        return made
    }
}

nonisolated extension SongVersion {
    convenience init(_ record: SongRecord.Version, order: Int) {
        self.init(name: record.name, order: order, language: record.language, key: record.key, capo: record.capo,
                  tempo: record.tempo, timeSignature: record.timeSignature, copyright: record.copyright,
                  ccliNumber: record.ccliNumber, source: record.source)
        displayTitle = record.displayTitle
        author = record.author
        titlesJSON = tpEncodeJSON(record.titles, fallback: "[]")
        authorWords = record.authorWords
        authorMusic = record.authorMusic
        authorTranslation = record.authorTranslation
        style = record.style
        songbookNumber = record.songbookNumber
        themesJSON = tpEncodeJSON(record.themes, fallback: "[]")
        notes = record.notes
        songbookName = record.songbookName
        repeatStyle = record.repeatStyle
        overridesMetadata = record.overridesMetadata
        arrangementJSON = tpEncodeJSON(record.arrangement, fallback: "[]")
        for (index, section) in record.sections.enumerated() {
            let row = SongSection(sectionKey: section.key, type: section.type, label: section.label, order: index,
                                  repeatCount: section.repeatCount, lines: section.lines)
            row.version = self
        }
    }
}

nonisolated extension Song {
    /// Gives the song this content: every field, and new arrangements in place
    /// of the ones it has. `versionIDs`: the ids to give them, in order — an
    /// editor's revert restores the SAME arrangements, which sessions point at.
    func fill(with record: SongRecord, versionIDs: [UUID] = [], in context: ModelContext) {
        title = record.title
        author = record.author
        copyright = record.copyright
        ccliNumber = record.ccliNumber
        key = record.key
        tempo = record.tempo
        songNumber = record.songNumber
        tags = record.tags
        titlesJSON = tpEncodeJSON(record.titles, fallback: "[]")
        language = record.language
        themesJSON = tpEncodeJSON(record.themes, fallback: "[]")
        style = record.style
        songbookNumber = record.songbookNumber
        authorWords = record.authorWords
        authorMusic = record.authorMusic
        authorTranslation = record.authorTranslation
        notes = record.notes
        verified = record.verified
        if !record.sourceFile.isEmpty { sourceFile = record.sourceFile }
        extensionsJSON = record.extensionsJSON
        mediaJSON = record.mediaJSON
        if let book = record.songbook {
            let name = book.name
            songbook = (try? context.fetch(FetchDescriptor<Songbook>(predicate: #Predicate { $0.name == name })))?.first ?? {
                let made = Songbook(name: book.name, publisher: book.publisher, language: book.language, year: book.year)
                context.insert(made)
                return made
            }()
        } else {
            songbook = nil
        }

        // DETACH first: a deleted object stays in the relationship until the
        // save, and everything below reads `versions` — the original could
        // otherwise resolve to the version being deleted, which is what
        // happened when a revert reused its id.
        let oldVersions = versions
        versions = []
        for version in oldVersions { context.delete(version) }
        let made = record.versions.enumerated().map { SongVersion($1, order: $0) }
        if versionIDs.count == made.count { for (version, id) in zip(made, versionIDs) { version.id = id } }
        for version in made { version.song = self }
        originalVersionID = made.indices.contains(record.original) ? made[record.original].id.uuidString : ""
        rebuildFlattenedCache(in: context)
    }
}
