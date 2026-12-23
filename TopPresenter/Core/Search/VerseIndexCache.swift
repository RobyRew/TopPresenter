//
//  VerseIndexCache.swift
//  TopPresenter
//
//  On-disk cache of ONE translation's built verse index (books + verses +
//  token index). Built once — right after import, the first time the module
//  is selected — then every later version switch decodes this file OFF-main
//  with ZERO SwiftData traffic.
//
//  Why it exists: the old per-switch rebuild walked ~31k rows through the
//  @ModelActor builder while the main thread faulted the newly selected
//  module's books/chapters/verses for display. Both share one persistent-store
//  coordinator, so the main thread queued behind the rebuild storm = the
//  version-switch rainbow cursor. A pure file read can't contend with anything.
//

import Foundation
import SwiftData

nonisolated struct VerseIndexCache: Codable, Sendable {
    /// Bump when BookIndexEntry / VerseIndexEntry / TokenIndex change shape —
    /// stale files are silently ignored and rebuilt, never migrated.
    /// 2: carries `stamp`. 3: verses printed together.
    static let currentFormat = 3

    var format: Int = VerseIndexCache.currentFormat
    let moduleID: UUID
    /// The module's `importDate` when this index was built. Merging verses
    /// into a module keeps its id but stamps a new `importDate`, so a file
    /// built before the merge no longer matches and is rebuilt instead of
    /// serving the old verses.
    let stamp: Double
    let books: [BookIndexEntry]
    let verses: [VerseIndexEntry]
    let tokens: TokenIndex

    // MARK: Disk locations

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TopPresenter/VerseIndex", isDirectory: true)
    }

    static func fileURL(moduleID: UUID) -> URL {
        directory.appendingPathComponent("\(moduleID.uuidString).plist")
    }

    // MARK: IO — pure file + Codable, safe from any executor

    static func load(moduleID: UUID, stamp: Double) -> VerseIndexCache? {
        guard let data = try? Data(contentsOf: fileURL(moduleID: moduleID)),
              let cache = try? PropertyListDecoder().decode(VerseIndexCache.self, from: data),
              cache.format == currentFormat,
              cache.moduleID == moduleID,
              cache.stamp == stamp,
              !cache.verses.isEmpty
        else { return nil }
        return cache
    }

    /// The current stamp of a module, nil when it no longer exists. One row.
    static func stamp(moduleID: UUID, in context: ModelContext) -> Double? {
        var d = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == moduleID })
        d.fetchLimit = 1
        return (try? context.fetch(d))?.first.map { $0.importDate.timeIntervalSinceReferenceDate }
    }

    func save() {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(self) else { return }
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL(moduleID: moduleID), options: .atomic)
    }

    static func delete(moduleID: UUID) {
        try? FileManager.default.removeItem(at: fileURL(moduleID: moduleID))
    }

    /// Files of Bibles the library does not have.
    static func sweep(keeping modules: Set<UUID>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [] where name.hasSuffix(".plist") {
            guard let id = UUID(uuidString: String(name.dropLast(6))), !modules.contains(id) else { continue }
            delete(moduleID: id)
        }
    }

    /// Advanced settings ▸ reindex / delete-all-bibles: wipe every cached index.
    static func deleteAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
