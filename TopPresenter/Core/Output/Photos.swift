//
//  Photos.swift
//  TopPresenter
//
//  A photo as the output takes it: read, and unpacked, before it is asked for.
//

import AppKit

nonisolated enum Photos {
    /// Its longer side. More than a projector shows: a photo can be zoomed to
    /// three times its size, and an upright one fills the width as a background.
    static let maxPixels = 6144

    private struct Read { var url: URL, written: Date?, image: CGImage }
    /// The one on the screen, the next one, and the one before.
    nonisolated(unsafe) private static var read: [Read] = []
    private static let lock = NSLock()

    /// nil when the file cannot be read. A GIF keeps all its pictures, and what
    /// ImageIO does not read (SVG) is drawn by AppKit.
    static func picture(at url: URL) -> NSImage? {
        guard url.pathExtension.lowercased() != "gif", let image = image(at: url) else { return NSImage(contentsOf: url) }
        return NSImage(cgImage: image, size: .zero)
    }

    static func prepare(_ url: URL) {
        guard url.pathExtension.lowercased() != "gif" else { return }
        Task.detached(priority: .userInitiated) { await prepared(url) }
    }

    /// The same, for whoever waits for it.
    @concurrent static func prepared(_ url: URL) async {
        guard url.pathExtension.lowercased() != "gif" else { return }
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        _ = image(at: url)
    }

    static func isPrepared(_ url: URL) -> Bool { known(url, url.lastWritten) != nil }

    private static func known(_ url: URL, _ written: Date?) -> CGImage? { lock.withLock { read.first { $0.url == url && $0.written == written }?.image } }

    private static func image(at url: URL) -> CGImage? {
        let written = url.lastWritten
        if let known = known(url, written) { return known }
        guard let image = MediaThumbnailFactory.image(at: url, maxPixels: maxPixels) else { return nil }
        lock.withLock {
            read.removeAll { $0.url == url }
            read.append(Read(url: url, written: written, image: image))
            if read.count > 3 { read.removeFirst() }
        }
        return image
    }
}

extension URL {
    /// When the file was written last; nil when it is not there. Asked of the
    /// file each time: `resourceValues`, read once away from the main thread,
    /// stays in the URL, and a photo exported again under the same name was shown
    /// as it had been.
    nonisolated var lastWritten: Date? {
        var file = stat()
        guard stat(path, &file) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(file.st_mtimespec.tv_sec) + Double(file.st_mtimespec.tv_nsec) / 1e9)
    }
}
