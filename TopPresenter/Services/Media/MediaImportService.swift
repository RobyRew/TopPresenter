//
//  MediaImportService.swift
//  TopPresenter
//
//  The one way media enters the library.
//
//  There were two, and they disagreed about what importing media means. The
//  drop handler made a bitmap thumbnail for images and nothing for video or
//  audio, and never read a duration. The Media tab's own picker used the async
//  thumbnail factory (which handles all three) and backfilled durations. So a
//  clip dragged in and the same clip picked from the panel produced different
//  library rows.
//
//  Neither checked whether the file was already there. Media was the only kind
//  with no duplicate check at all, so the same photo could be imported without
//  limit — and each copy carried its own thumbnail, so the grid filled with
//  identical tiles.
//
//  Files are REFERENCED, never copied: a security-scoped bookmark plus the
//  path. That is why "Reveal in Finder" is the export story for media, and why
//  identity is (path, name, size) rather than a content hash — hashing multi-GB
//  video on import would beach-ball the app.
//

import AVFoundation
import Foundation
import SwiftData

@MainActor
enum MediaImportService {

    struct SkippedItem: Sendable {
        let url: URL
        let matchedOn: String
    }

    struct Outcome {
        var imported: [MediaItem] = []
        var skipped: [SkippedItem] = []
        /// Files whose extension is not media at all. Never silently swallowed.
        var unsupported: [URL] = []
        var failures: [(url: URL, reason: String)] = []
        var wasCancelled = false

        var isEmpty: Bool { imported.isEmpty && skipped.isEmpty && unsupported.isEmpty && failures.isEmpty }
    }

    /// What one file needs before it is a row: read from the disk, off the main
    /// thread. A folder of photos on a slow drive held the window for a stat, a
    /// bookmark and a comparison per file.
    private nonisolated struct Prepared: Sendable {
        var url: URL
        var kind: MediaKind?
        var identity: MediaIdentity
        var bookmark: Data?

        init(_ url: URL) {
            self.url = url
            kind = MediaKind.classify(extension: url.pathExtension)
            identity = MediaImportService.identity(of: url)
            guard kind != nil else { return }
            // Can fail in a sandbox: the item then goes by its path.
            bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    /// Import media files, skipping ones already in the library.
    ///
    /// `policy` accepts only `.skip` and `.keepBoth` (`DuplicatePolicy.allowed(for: .media)`):
    /// asking per photo would make a 200-file import unusable, and replacing a
    /// reference to a file that has not moved would mean nothing.
    ///
    /// In groups of 100: read off the main thread, written, saved. Stop is
    /// looked at between groups, and a save that fails costs its own group.
    /// - Parameter onUpdate: a file, by its place in `urls`.
    /// - Parameter isLibrary: false for the store of a file that is only open:
    ///   nobody has to read the library again for it.
    @discardableResult
    static func importMedia(
        urls: [URL],
        modelContext: ModelContext,
        policy: DuplicatePolicy = .skip,
        run: ImportRun? = nil,
        isLibrary: Bool = true,
        isCancelled: () -> Bool = { false },
        onProgress: (Double) -> Void = { _ in },
        onUpdate: (Int, ImportFileStatus) -> Void = { _, _ in }
    ) async -> Outcome {
        var outcome = Outcome()
        // Built once: the library's identities do not change while we import,
        // except for what we add, which is appended as we go. `run` adds a
        // hash-set superset test so the usual answer, "nothing matches", costs
        // one lookup; when it might match, the real scan below still decides.
        let batch = run ?? ImportRun()
        if batch.mediaIdentities == nil {
            // Without their small pictures, which are most of a row.
            var all = FetchDescriptor<MediaItem>()
            all.propertiesToFetch = [\.filePath, \.name]
            let known = ((try? modelContext.fetch(all)) ?? []).map { ($0.filePath, $0.name) }
            let library = await Task.detached(priority: .userInitiated) { known.map { identity(path: $0.0, name: $0.1) } }.value
            batch.mediaIdentities = []
            for item in library { batch.noteMedia(item) }
        }

        for start in stride(from: 0, to: urls.count, by: 100) {
            if isCancelled() { outcome.wasCancelled = true; break }
            onProgress(Double(start) / Double(urls.count))
            let group = Array(urls[start..<min(start + 100, urls.count)])
            let prepared = await Task.detached(priority: .userInitiated) { group.map(Prepared.init) }.value

            var added: [(index: Int, item: MediaItem, file: Prepared)] = []
            for (offset, file) in prepared.enumerated() {
                let index = start + offset
                guard let kind = file.kind else {
                    outcome.unsupported.append(file.url)
                    onUpdate(index, .failed(String(localized: "Not a picture, video, sound, PDF or PowerPoint file", comment: "Media import status")))
                    continue
                }
                if policy != .keepBoth, !batch.mediaCannotMatch(file.identity),
                   case .identical(let match) = DuplicateResolver.verdict(for: file.identity, against: batch.mediaIdentities ?? []) {
                    outcome.skipped.append(SkippedItem(url: file.url, matchedOn: match.matchedOn))
                    onUpdate(index, .success(String(localized: "\(file.url.lastPathComponent) — already in the library",
                                                    comment: "Media import status")))
                    continue
                }
                let item = MediaItem(name: file.url.lastPathComponent, filePath: file.url.path, mediaType: kind.rawValue)
                item.bookmarkData = file.bookmark
                modelContext.insert(item)
                batch.noteMedia(file.identity)
                added.append((index, item, file))
            }
            guard !added.isEmpty else { continue }
            do {
                try modelContext.save()
            } catch {
                // Out of the context, or the next group fails on them again.
                for (index, item, file) in added {
                    modelContext.delete(item)
                    outcome.failures.append((file.url, error.localizedDescription))
                    onUpdate(index, .failed(error.localizedDescription))
                }
                continue
            }
            outcome.imported += added.map(\.item)
            for (index, _, file) in added { onUpdate(index, .success(file.url.lastPathComponent)) }
            describe(added.map { ($0.item, Look(url: $0.file.url, kind: $0.file.kind, bookmark: $0.file.bookmark)) }, in: modelContext)
        }
        if isLibrary, !outcome.imported.isEmpty { Notification.Name.postLibraryChange(.media) }
        return outcome
    }

    // MARK: Pictures and lengths

    /// The groups still being looked into: one after another, so a folder of a
    /// thousand videos is not a thousand decoders.
    private static var description: Task<Void, Never>?

    private nonisolated struct Look: Sendable {
        var url: URL
        var kind: MediaKind?
        var bookmark: Data?
    }

    /// Those that have none. The app was quit before their group was done, and
    /// they had only a sign in the list for good: nothing else makes them, and
    /// imported again a file is left out as known.
    static func describeMissing(in context: ModelContext) async {
        // Those an import is at have none yet either.
        while let running = description {
            await running.value
            if running == description { break }
        }
        let kinds = [MediaKind.image, .video, .document].map(\.rawValue)
        let bare = (try? context.fetch(FetchDescriptor<MediaItem>(predicate: #Predicate { $0.thumbnailData == nil && kinds.contains($0.mediaType) }))) ?? []
        for start in stride(from: 0, to: bare.count, by: 100) {
            describe(bare[start ..< min(start + 100, bare.count)].map {
                ($0, Look(url: URL(filePath: $0.filePath), kind: MediaKind(rawValue: $0.mediaType), bookmark: $0.bookmarkData))
            }, in: context)
        }
    }

    /// Thumbnails and lengths, after the rows are in the library. Read through
    /// the item's OWN bookmark: the caller's security scope may be gone by then.
    private static func describe(_ items: [(MediaItem, Look)], in context: ModelContext) {
        let previous = description
        description = Task {
            await previous?.value
            let files = items.map(\.1)
            let found = await Task.detached(priority: .utility) {
                await withTaskGroup(of: (Int, Data?, Double?).self) { group in
                    var out: [(Int, Data?, Double?)] = []
                    for (index, file) in files.enumerated() {
                        if index >= 3, let done = await group.next() { out.append(done) }
                        group.addTask { await look(into: file, index: index) }
                    }
                    for await done in group { out.append(done) }
                    return out
                }
            }.value
            for (index, thumbnail, seconds) in found {
                let item = items[index].0
                guard !item.isDeleted, item.modelContext != nil else { continue }
                if let thumbnail { item.thumbnailData = thumbnail }
                if let seconds, seconds.isFinite, seconds > 0 { item.durationSeconds = seconds }
            }
            context.saveOrReport()
        }
    }

    nonisolated private static func look(into file: Look, index: Int) async -> (Int, Data?, Double?) {
        guard let kind = file.kind else { return (index, nil, nil) }
        var isStale = false
        let scoped = file.bookmark.flatMap {
            // Nobody asked for it: without a question about a server that is away.
            try? URL(resolvingBookmarkData: $0, options: [.withSecurityScope, .withoutMounting, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &isStale)
        }
        let source = scoped ?? file.url
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let thumbnail = await MediaThumbnailFactory.thumbnailData(for: source, kind: kind)
        guard kind == .video || kind == .audio else { return (index, thumbnail, nil) }
        return (index, thumbnail, try? await AVURLAsset(url: source).load(.duration).seconds)
    }

    // MARK: - Identity

    /// The one of the library that is this file: by its place, else by its name
    /// and size.
    static func known(_ url: URL, in context: ModelContext) -> MediaItem? {
        let path = url.path, name = url.lastPathComponent
        let alike = (try? context.fetch(FetchDescriptor<MediaItem>(predicate: #Predicate { $0.filePath == path || $0.name == name }))) ?? []
        let verdict = DuplicateResolver.verdict(for: identity(of: url), against: alike.map { identity(path: $0.filePath, name: $0.name) })
        if case .identical(let match) = verdict { return alike[match.existingIndex] }
        return nil
    }

    nonisolated static func identity(of url: URL) -> MediaIdentity { identity(path: url.path, name: url.lastPathComponent) }

    nonisolated private static func identity(path: String, name: String) -> MediaIdentity {
        MediaIdentity(resolvedPath: path, filename: name, byteSize: byteSize(atPath: path))
    }

    /// 0 when the file is gone. The path rule still matches on it; the
    /// name+size rule deliberately will not, since two missing files would
    /// otherwise look like the same one.
    nonisolated private static func byteSize(atPath path: String) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int ?? 0
    }
}
