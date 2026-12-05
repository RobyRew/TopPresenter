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

        var isEmpty: Bool { imported.isEmpty && skipped.isEmpty && unsupported.isEmpty }
    }

    /// Import media files, skipping ones already in the library.
    ///
    /// `policy` accepts only `.skip` and `.keepBoth` (`DuplicatePolicy.allowed(for: .media)`):
    /// asking per photo would make a 200-file import unusable, and replacing a
    /// reference to a file that has not moved would mean nothing.
    @discardableResult
    static func importMedia(
        urls: [URL],
        modelContext: ModelContext,
        policy: DuplicatePolicy = .skip,
        run: ImportRun? = nil,
        onUpdate: (URL, ImportFileStatus) -> Void = { _, _ in }
    ) -> Outcome {
        var outcome = Outcome()
        // Built once: the library's identities do not change while we import,
        // except for what we add, which is appended as we go.
        //
        // The list is right but reading it is a walk over everything imported so
        // far, per file — 2.03 ms a file at 250 and 3.44 ms at 2 000. `run` adds
        // a hash-set superset test so the usual answer, "nothing matches", costs
        // one lookup; when it might match, the real scan below still decides.
        let batch = run ?? ImportRun()
        if batch.mediaIdentities == nil {
            let library = (try? modelContext.fetch(FetchDescriptor<MediaItem>()))?.map(identity(of:)) ?? []
            batch.mediaIdentities = []
            for item in library { batch.noteMedia(item) }
        }

        var thumbnails: [Task<Void, Never>] = []
        for url in urls {
            guard let kind = MediaKind.classify(extension: url.pathExtension) else {
                outcome.unsupported.append(url)
                continue
            }
            onUpdate(url, .importing)

            let incoming = identity(of: url)
            if policy != .keepBoth, !batch.mediaCannotMatch(incoming) {
                let verdict = DuplicateResolver.verdict(for: incoming,
                                                       against: batch.mediaIdentities ?? [])
                if case .identical(let match) = verdict {
                    outcome.skipped.append(SkippedItem(url: url, matchedOn: match.matchedOn))
                    onUpdate(url, .success(String(localized: "\(url.lastPathComponent) — already in the library",
                                                  comment: "Media import status")))
                    continue
                }
            }

            let item = MediaItem(name: url.lastPathComponent, filePath: url.path, mediaType: kind.rawValue)
            modelContext.insert(item)
            item.createBookmark(from: url)

            // Thumbnails are built off the main thread, through the item's OWN
            // bookmark (the caller's security scope may be gone by then), and
            // the batch is saved once when they have all landed. Each used to
            // be decoded on the main actor and followed by a save of its own.
            let bookmark = item.bookmarkData
            thumbnails.append(Task { @MainActor in
                let data = await Task.detached(priority: .utility) {
                    await thumbnailData(for: url, kind: kind, bookmark: bookmark)
                }.value
                item.thumbnailData = data
            })
            MediaPresenter.backfillDurationIfNeeded(item, url: url)

            batch.noteMedia(incoming)
            outcome.imported.append(item)
            onUpdate(url, .success(url.lastPathComponent))
        }

        if !outcome.imported.isEmpty {
            try? modelContext.save()
            Notification.Name.postLibraryChange(.media)
            let pending = thumbnails
            Task { @MainActor in
                for task in pending { await task.value }
                try? modelContext.save()
            }
        }
        return outcome
    }

    /// The thumbnail for a file, read through its bookmark's own scope.
    nonisolated private static func thumbnailData(for url: URL, kind: MediaKind, bookmark: Data?) async -> Data? {
        var isStale = false
        let scoped = bookmark.flatMap {
            try? URL(resolvingBookmarkData: $0, options: .withSecurityScope, relativeTo: nil,
                     bookmarkDataIsStale: &isStale)
        }
        let source = scoped ?? url
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        return await MediaThumbnailFactory.thumbnailData(for: source, kind: kind)
    }

    // MARK: - Identity

    static func identity(of item: MediaItem) -> MediaIdentity {
        MediaIdentity(resolvedPath: item.filePath,
                      filename: item.name,
                      byteSize: byteSize(atPath: item.filePath))
    }

    static func identity(of url: URL) -> MediaIdentity {
        MediaIdentity(resolvedPath: url.path,
                      filename: url.lastPathComponent,
                      byteSize: byteSize(atPath: url.path))
    }

    /// 0 when the file is gone. The path rule still matches on it; the
    /// name+size rule deliberately will not, since two missing files would
    /// otherwise look like the same one.
    private static func byteSize(atPath path: String) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) as? Int ?? 0
    }
}
