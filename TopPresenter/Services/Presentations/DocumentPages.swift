//
//  DocumentPages.swift
//  TopPresenter
//
//  The pages of a document as pictures: of a PDF with PDFKit, of a PowerPoint
//  file with `DeckPainter`. A slide that brings its lines one click at a time
//  has a page for each click, so that everything that turns pages (Show, Back,
//  a service, a screen of its own) turns those too.
//
//  Drawn into a CGContext and not with `NSImage.lockFocus()`: that is a drawing
//  session of AppKit, and small pictures are made off the main thread. A page is
//  filled with white first: a PDF has no background of its own, and black
//  letters on nothing came to the projector as black on black.
//

import AppKit
import PDFKit

nonisolated enum DocumentPages {

    /// Files with slides of their own.
    static let presentations: Set<String> = ["pptx", "ppt", "ppsx", "pps", "pptm", "ppsm"]

    static func isPresentation(_ url: URL) -> Bool { presentations.contains(url.pathExtension.lowercased()) }

    /// What the operator sees as one: a page of a PDF, or a slide with all its
    /// clicks.
    struct Sheet: Equatable, Sendable {
        var pages: Range<Int>
        var notes = ""
        var clicks: Int { pages.count - 1 }
    }

    /// All there is to say about a file.
    struct Contents: Equatable, Sendable {
        var sheets: [Sheet] = []
        var isPresentation = false
        /// Letters this Mac does not have: others stand in for them.
        var missingFonts: [String] = []
        var leftOut: Set<DeckGap> = []

        var pageCount: Int { sheets.last?.pages.upperBound ?? 0 }
        func sheet(of page: Int) -> Int? { sheets.firstIndex { $0.pages.contains(page) } }

        /// "Page 3", "Slide 3", "Slide 3, click 2".
        func title(of page: Int) -> String {
            guard isPresentation else { return String(localized: "Page \(page + 1)", comment: "Caption — of a PDF") }
            guard let sheet = sheet(of: page) else { return "" }
            let click = page - sheets[sheet].pages.lowerBound
            return click == 0 ? String(localized: "Slide \(sheet + 1)", comment: "A slide without a name, by its number")
                : String(localized: "Slide \(sheet + 1), click \(click)", comment: "A slide of a PowerPoint file after some of its lines were brought in")
        }

        @MainActor func position(of page: Int) -> String { sheet(of: page).map { Cue.position($0, of: sheets.count) } ?? "" }
    }

    private enum Document {
        case pdf(PDFDocument)
        case deck(Deck, Contents)

        var contents: Contents {
            switch self {
            case .pdf(let document): Contents(sheets: (0 ..< document.pageCount).map { Sheet(pages: $0 ..< $0 + 1) })
            case .deck(_, let contents): contents
            }
        }
    }

    /// The two documents last asked for, kept open: a live one is paged through
    /// one page at a time, and every turn used to open and parse the file again.
    /// Two, so selecting another in the library (its preview comes through here)
    /// does not close the live one.
    ///
    /// The lock is held for the whole of `body`, drawing included: a
    /// `PDFDocument` is not safe to draw from two threads at once, and the grid
    /// renders previews off the main thread while the live page is rendered on
    /// it.
    ///
    /// Kept by path AND modification date: media is referenced in place, and a
    /// deck exported again over the same file kept showing its old pages.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var open: [(url: URL, modified: Date?, document: Document)] = []

    private static func withDocument<T>(at url: URL, _ body: (Document) -> T?) -> T? {
        lock.lock(); defer { lock.unlock() }
        let modified = url.lastWritten
        if let hit = open.firstIndex(where: { $0.url == url }) {
            let entry = open.remove(at: hit)
            if entry.modified == modified {
                open.insert(entry, at: 0)
                return body(entry.document)
            }
        }
        guard let document = read(url) else { return nil }
        open.insert((url, modified, document), at: 0)
        if open.count > 2 { open.removeLast() }
        return body(document)
    }

    private static func read(_ url: URL) -> Document? {
        guard isPresentation(url) else { return PDFDocument(url: url).map(Document.pdf) }
        guard let deck = try? Deck(contentsOf: url) else { return nil }
        var place = 0
        let sheets = deck.slides.map { slide in
            defer { place += slide.builds.count + 1 }
            return Sheet(pages: place ..< place + slide.builds.count + 1, notes: slide.notes)
        }
        return .deck(deck, Contents(sheets: sheets, isPresentation: true, missingFonts: deck.fonts.filter { !DeckFonts.isHere($0) }.sorted(),
                                    leftOut: deck.slides.reduce(into: []) { $0.formUnion($1.leftOut) }))
    }

    /// Without pages if the file will not open.
    static func contents(of url: URL) -> Contents {
        if let known = known(url), known.isCurrent { return known.contents }
        let modified = url.lastWritten, found = withDocument(at: url) { $0.contents } ?? Contents()
        // Not of a file that could not be read: it may be back in a moment.
        if found.pageCount > 0 {
            knownLock.withLock {
                if contentsRead.count > 600 { contentsRead.removeAll() }
                contentsRead[url] = (modified, found)
            }
        }
        return found
    }

    /// What was read of the files, under a lock of its own: the one of the open
    /// documents is held while a page is drawn, and a window that only asked for
    /// the number of pages waited for that.
    nonisolated(unsafe) private static var contentsRead: [URL: (modified: Date?, contents: Contents)] = [:]
    private static let knownLock = NSLock()

    /// nil: it was not read yet. `isCurrent`: not written again since.
    static func known(_ url: URL) -> (contents: Contents, isCurrent: Bool)? {
        let modified = url.lastWritten
        return knownLock.withLock { contentsRead[url].map { ($0.contents, $0.modified == modified) } }
    }

    /// The same, away from the main thread: a list asks for every file it has.
    @concurrent static func contents(ofFileAt url: URL) async -> Contents {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        return contents(of: url)
    }

    /// The pages drawn last, as large as the output takes them.
    private struct Drawn { var url: URL, modified: Date?, page: Int, pixels: CGFloat, image: CGImage, size: NSSize }
    nonisolated(unsafe) private static var drawn: [Drawn] = []
    private static let drawnLock = NSLock()

    /// The page as it was drawn before, or drawn now. A slide with pictures takes
    /// a moment, and Show waited for it. `isWanted` is asked when it is its turn.
    static func picture(url: URL, page: Int, maxPixels: CGFloat = 2400, isWanted: () -> Bool = { true }) -> NSImage? {
        let modified = url.lastWritten
        func isIt(_ item: Drawn) -> Bool { item.url == url && item.page == page && item.pixels == maxPixels && item.modified == modified }
        func known() -> NSImage? { drawnLock.withLock { drawn.first(where: isIt) }.map { NSImage(cgImage: $0.image, size: $0.size) } }
        return known() ?? withDocument(at: url) { document in
            // Show came while it was being drawn: that picture, and not a second one.
            if let known = known() { return known }
            guard isWanted() else { return nil }
            guard let image = render(document, page: page, maxPixels: maxPixels), let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            drawnLock.withLock {
                drawn.append(Drawn(url: url, modified: modified, page: page, pixels: maxPixels, image: bitmap, size: image.size))
                if drawn.count > 4 { drawn.removeFirst() }
            }
            return image
        }
    }

    /// Draws a page before it is asked for.
    static func prepare(url: URL, page: Int) { Task.detached(priority: .userInitiated) { await prepared(url: url, page: page) } }

    /// The same, for as long as whoever asks is not cancelled.
    @concurrent static func prepared(url: URL, page: Int) async {
        let opened = url.startAccessingSecurityScopedResource()
        defer { if opened { url.stopAccessingSecurityScopedResource() } }
        _ = picture(url: url, page: page) { !Task.isCancelled }
    }

    /// Render one page, scaled so its LONG edge is `maxPixels`.
    ///
    /// - Parameter page: zero-based.
    /// - Returns: nil when the file cannot be read, the page does not exist, or
    ///   the bitmap could not be allocated.
    static func render(url: URL, page: Int, maxPixels: CGFloat = 2400) -> NSImage? {
        withDocument(at: url) { render($0, page: page, maxPixels: maxPixels) }
    }

    private static func render(_ document: Document, page index: Int, maxPixels: CGFloat) -> NSImage? {
        switch document {
        case .pdf(let document):
            guard index >= 0, index < document.pageCount else { return nil }
            return document.page(at: index).flatMap { render(page: $0, maxPixels: maxPixels) }
        case .deck(let deck, let contents):
            guard let slide = contents.sheet(of: index) else { return nil }
            return render(deck, slide, step: index - contents.sheets[slide].pages.lowerBound, maxPixels: maxPixels)
        }
    }

    /// `step`: nil is all that is on it.
    private static func render(_ deck: Deck, _ slide: Int, step: Int?, maxPixels: CGFloat) -> NSImage? {
        let long = max(deck.size.width, deck.size.height)
        guard long > 0, deck.slides.indices.contains(slide) else { return nil }
        let width = Int((deck.size.width * maxPixels / long).rounded())
        return DeckPainter.image(of: deck.slides[slide], size: deck.size, pixels: width, step: step).map { NSImage(cgImage: $0, size: deck.size) }
    }

    private static func render(page: PDFPage, maxPixels: CGFloat) -> NSImage? {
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

    /// Of the first page, for the library.
    ///
    /// On a document of its own: a grid of them would otherwise take the kept
    /// document away from the live one, tile after tile.
    static func thumbnail(url: URL) -> NSImage? {
        switch read(url) {
        case .pdf(let document): document.page(at: 0).flatMap { render(page: $0, maxPixels: 640) }
        case .deck(let deck, _): render(deck, 0, step: nil, maxPixels: 640)
        case nil: nil
        }
    }
}

nonisolated extension Deck {
    /// Told from the content: a .pptx saved under the name .ppt is common.
    init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        self = try data.starts(with: [0x50, 0x4B]) ? OpenXMLDeck.read(data) : BinaryDeck.read(data)
    }
}
