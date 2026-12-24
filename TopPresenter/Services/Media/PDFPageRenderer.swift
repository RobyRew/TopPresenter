//
//  PDFPageRenderer.swift
//  TopPresenter
//
//  Turning a PDF page into something the output can show.
//
//  WHY PDF AND NOT POWERPOINT
//
//  There is no macOS API that renders a .pptx slide. Quick Look gives one
//  thumbnail of the first page with no per-slide control; driving Keynote over
//  AppleScript needs Keynote installed and is hostile to the sandbox; rendering
//  DrawingML properly is a graphics engine, not a feature. PDF, by contrast, is
//  PDFKit — a system framework, no dependency, and every one of those tools
//  exports to it in two clicks.
//
//  HOW IT DRAWS
//
//  Into a raw CGContext rather than via `NSImage.lockFocus()`, because focus
//  locking is an AppKit drawing session that does not belong on a background
//  thread — and thumbnails are generated off the main thread on purpose.
//
//  The page is filled WHITE first. PDF pages have no background of their own,
//  so a page whose text is black composites onto transparency and arrives at
//  the projector as black-on-black.
//

import Foundation
import PDFKit

nonisolated enum PDFPageRenderer {

    /// The two documents last asked for, kept open: a live PDF is paged through
    /// one page at a time, and every turn used to open and parse the file again.
    /// Two, so selecting another PDF in the library (its preview comes through
    /// here) does not close the live one.
    ///
    /// The lock is held for the whole of `body`, drawing included: a
    /// `PDFDocument` is not safe to draw from two threads at once, and the
    /// media grid renders previews off the main thread while the live page is
    /// rendered on it.
    private static let lock = NSLock()
    ///
    /// Kept by path AND modification date: media is referenced in place, and a
    /// deck exported again over the same file kept showing its old pages.
    nonisolated(unsafe) private static var open: [(url: URL, modified: Date?, document: PDFDocument)] = []

    private static func withDocument<T>(at url: URL, _ body: (PDFDocument) -> T?) -> T? {
        lock.lock(); defer { lock.unlock() }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let hit = open.firstIndex(where: { $0.url == url }) {
            let entry = open.remove(at: hit)
            if entry.modified == modified {
                open.insert(entry, at: 0)
                return body(entry.document)
            }
        }
        guard let document = PDFDocument(url: url) else { return nil }
        open.insert((url, modified, document), at: 0)
        if open.count > 2 { open.removeLast() }
        return body(document)
    }

    /// How many pages, or 0 if the file will not open as a PDF.
    static func pageCount(of url: URL) -> Int {
        withDocument(at: url) { $0.pageCount } ?? 0
    }

    /// The same, away from the main thread: a list asks for every file it has.
    @concurrent static func pages(of url: URL) async -> Int {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        return pageCount(of: url)
    }

    /// Render one page, scaled so its LONG edge is `maxPixels`.
    ///
    /// - Parameter page: zero-based.
    /// - Returns: nil when the file is not a PDF, the page does not exist, or
    ///   the bitmap could not be allocated.
    static func render(url: URL, page index: Int, maxPixels: CGFloat = 2400) -> NSImage? {
        withDocument(at: url) { document in
            guard index >= 0, index < document.pageCount,
                  let page = document.page(at: index) else { return nil }
            return render(page: page, maxPixels: maxPixels)
        }
    }

    static func render(page: PDFPage, maxPixels: CGFloat) -> NSImage? {
        let box = PDFDisplayBox.cropBox   // what a reader shows, not the full sheet
        let bounds = page.bounds(for: box)
        guard bounds.width > 0, bounds.height > 0 else { return nil }

        // A rotated page reports its UNROTATED bounds, so the output size has to
        // swap width and height itself — otherwise landscape scans come out
        // squashed into a portrait bitmap.
        let quarterTurned = abs(page.rotation / 90) % 2 == 1
        let visible = quarterTurned
            ? CGSize(width: bounds.height, height: bounds.width)
            : bounds.size

        let scale = min(maxPixels / max(visible.width, visible.height), 4)
        let pixelWidth = Int((visible.width * scale).rounded())
        let pixelHeight = Int((visible.height * scale).rounded())
        guard pixelWidth > 0, pixelHeight > 0 else { return nil }

        guard let context = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        context.scaleBy(x: scale, y: scale)
        // `drawPage` applies the page's own rotation and box origin; the context
        // just has to be the right size and scale for it.
        page.draw(with: box, to: context)

        guard let cgImage = context.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: visible.width, height: visible.height))
    }

    /// Grid-sized render of page one, for the library tile.
    ///
    /// On a document of its own: a grid of PDFs would otherwise take the kept
    /// document away from the live one, tile after tile.
    static func thumbnail(url: URL) -> NSImage? {
        guard let page = PDFDocument(url: url)?.page(at: 0) else { return nil }
        return render(page: page, maxPixels: 640)
    }
}
