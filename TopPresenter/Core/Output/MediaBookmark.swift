//
//  MediaBookmark.swift
//  TopPresenter
//
//  The files a look or a slide shows, kept as bookmarks: a sandboxed app may
//  open them again after a restart only through these.
//

import Foundation
import Synchronization

extension PresentationManager {
    /// Creates a bookmark, preferring security-scoped (user-selected files);
    /// falls back to a plain bookmark (app-container files don't need scope).
    nonisolated static func makeBookmark(for url: URL) -> Data? {
        if let data = try? url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            return data
        }
        return try? url.bookmarkData()
    }

    /// A resolved bookmark plus, when the stored one had gone stale, a rebuilt
    /// bookmark for whoever owns the storage to write back.
    struct BookmarkResolution {
        let url: URL
        /// Non-nil ⇒ the stored bookmark was stale and MUST be replaced with this.
        let refreshed: Data?
    }

    /// Resolves a bookmark, trying security-scoped first, then plain.
    /// Opens scoped access when applicable, once per file (`holdScope`), and
    /// keeps it: media renders continuously.
    ///
    /// A stale bookmark still resolves *today* but is living on borrowed time: once
    /// it stops resolving, the background or media box silently renders nothing and
    /// the user is told nothing. So rebuild it here, while access is open, and hand
    /// it back — the caller knows where the bookmark lives, this function doesn't.
    static func resolveBookmarkRefreshing(_ data: Data) -> BookmarkResolution? {
        var isStale = false
        if let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) {
            holdScope(of: url)
            return BookmarkResolution(url: url, refreshed: isStale ? makeBookmark(for: url) : nil)
        }
        if let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) {
            return BookmarkResolution(url: url, refreshed: isStale ? makeBookmark(for: url) : nil)
        }
        return nil
    }

    /// Paths whose security scope this process holds open.
    nonisolated private static let heldScopes = Mutex<Set<String>>([])

    /// Opens the scope of a resolved bookmark once per file and keeps it.
    /// Every resolution used to open another one that nothing closed: a theme
    /// hover resolves up to five bookmarks per edge and a media box resolves on
    /// every mount, so a long service leaked scopes without bound. One per
    /// distinct file is bounded by the files in use.
    nonisolated private static func holdScope(of url: URL) {
        let path = url.standardizedFileURL.path
        guard !heldScopes.withLock({ $0.contains(path) }) else { return }
        if url.startAccessingSecurityScopedResource() {
            let first = heldScopes.withLock { $0.insert(path).inserted }
            // Two threads resolved the same file at once: give the second back.
            if !first { url.stopAccessingSecurityScopedResource() }
        }
    }

    /// Resolution for callers that don't own the bookmark's storage.
    static func resolveBookmark(_ data: Data) -> URL? {
        resolveBookmarkRefreshing(data)?.url
    }

    /// Resolves for ONE synchronous use and releases the scope afterwards.
    /// Use this for copies/exports — the long-lived `resolveBookmark` deliberately
    /// keeps its scope open for continuously rendering media, which would otherwise
    /// leak one open scope per exported asset.
    nonisolated static func withScopedBookmark<T>(_ data: Data, _ body: (URL) throws -> T) rethrows -> T? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            guard let plain = try? URL(resolvingBookmarkData: data, options: [],
                                       relativeTo: nil, bookmarkDataIsStale: &isStale) else { return nil }
            return try body(plain)
        }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        return try body(url)
    }

    /// "image" | "gif" | "video" from a file extension.
    static func mediaType(forExtension ext: String) -> String {
        let lower = ext.lowercased()
        if lower == "gif" { return "gif" }
        // MediaKind's table, the one list of what a file is. This had a
        // shorter list of its own, so a .wmv or .mpg set as a background was
        // loaded as a still image and showed nothing.
        return MediaKind.classify(extension: lower) == .video ? "video" : "image"
    }
}
