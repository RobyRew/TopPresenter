//
//  PagePictures.swift
//  TopPresenter
//
//  What the cards of a PDF or PowerPoint file, of the files and of the slides with live data show:
//  made when a card asks for it, and kept.
//

import AppKit
import Observation

/// The pages of the documents, small.
@MainActor
final class PagePictures {
    static let shared = PagePictures()

    /// One page. Observed on its own: a page that arrives draws its card again
    /// and not the other forty.
    @Observable
    final class Page {
        fileprivate(set) var picture: NSImage?
        fileprivate(set) var isMade = false
        @ObservationIgnored fileprivate var bytes = 0
    }

    private struct Key: Hashable { let url: URL, written: Date?, page: Int }
    private var pages: [Key: Page] = [:]
    private var order: [Key] = []
    /// The last one asked for is made first: it is the one being looked at.
    private var waiting: [Key] = []
    private var isWorking = false
    private static let cap = 140
    /// They stay after their page was closed.
    static let mostBytes = 240 << 20
    var bytes: Int { pages.values.reduce(0) { $0 + $1.bytes } }

    /// Of a picture behind a slide, or in a box of it.
    func picture(ofFile url: URL) -> NSImage? { picture(of: url, page: Self.whole) }
    /// It was tried, and is no picture.
    func isUnreadable(file url: URL) -> Bool { pages[Key(url: url, written: url.lastWritten, page: Self.whole)].map { $0.isMade && $0.picture == nil } ?? false }
    nonisolated private static let whole = -1

    func picture(of url: URL, page: Int) -> NSImage? {
        let key = Key(url: url, written: url.lastWritten, page: page)
        if let known = pages[key] {
            // The one looked at longest ago goes first.
            if order.last != key, let place = order.firstIndex(of: key) { order.append(order.remove(at: place)) }
            return known.picture
        }
        let new = Page()
        pages[key] = new
        order.append(key)
        if order.count > Self.cap { forgetOldest(but: key) }
        waiting.append(key)
        work()
        return new.picture
    }

    /// Only one that is made. One that waits for its picture frees nothing, and
    /// its card, which looks at it, stayed empty.
    @discardableResult private func forgetOldest(but key: Key) -> Bool {
        guard let place = order.firstIndex(where: { $0 != key && pages[$0]?.picture != nil }) else { return false }
        pages[order.remove(at: place)] = nil
        return true
    }

    private func work() {
        guard !isWorking, let key = waiting.popLast() else { return }
        isWorking = true
        Task {
            // A picture of AppKit does not cross threads; the bitmap does.
            let bitmap = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                let opened = key.url.startAccessingSecurityScopedResource()
                defer { if opened { key.url.stopAccessingSecurityScopedResource() } }
                if key.page == Self.whole { return MediaThumbnailFactory.image(at: key.url, maxPixels: 1280) }
                return DocumentPages.render(url: key.url, page: key.page, maxPixels: 900)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }.value
            // What ImageIO does not read (SVG) is drawn by AppKit.
            pages[key]?.picture = bitmap.map { NSImage(cgImage: $0, size: .zero) } ?? (key.page == Self.whole ? NSImage(contentsOf: key.url) : nil)
            pages[key]?.isMade = true
            pages[key]?.bytes = bitmap.map { $0.bytesPerRow * $0.height } ?? 0
            while bytes > Self.mostBytes, forgetOldest(but: key) {}
            isWorking = false
            work()
        }
    }
}

extension MediaItem {
    nonisolated(unsafe) private static let decoded = NSCache<NSString, NSImage>()

    /// The small picture that was made when it was imported, decoded once.
    @MainActor var thumbnail: NSImage? {
        guard let data = thumbnailData else { return nil }
        let key = "\(id)-\(data.count)" as NSString
        if let hit = Self.decoded.object(forKey: key) { return hit }
        guard let image = NSImage(data: data) else { return nil }
        Self.decoded.setObject(image, forKey: key)
        return image
    }

    /// What a card shows of it.
    @MainActor func picture(page: Int) -> NSImage? {
        guard mediaType == MediaKind.document.rawValue, let url = resolvedURL else { return thumbnail }
        return PagePictures.shared.picture(of: url, page: page) ?? (page == 0 ? thumbnail : nil)
    }
}

/// The words of a slide with its live data in them, as they were at most a
/// minute ago. The output reads them anew when the slide is shown.
@MainActor
final class FilledSlides {
    static let shared = FilledSlides()

    struct Words: Hashable { var title: String, subtitle: String, content: String }

    @Observable
    final class Filled {
        fileprivate(set) var words: Words
        @ObservationIgnored fileprivate var read = Date.distantPast
        @ObservationIgnored fileprivate var reading: Task<Void, Never>?
        fileprivate init(_ words: Words) { self.words = words }
    }

    private var filled: [Words: Filled] = [:]

    func words(_ raw: Words, context: SlideTokenContext?) -> Words {
        guard let context, [raw.title, raw.subtitle, raw.content].contains(where: SlideTemplate.containsTokens) else { return raw }
        if filled.count > 200 { filled.removeAll() }
        // Until it was read, a verse stands there by its name.
        let known = filled[raw] ?? Filled(.init(title: SlideTemplate.withoutBraces(raw.title), subtitle: SlideTemplate.withoutBraces(raw.subtitle), content: SlideTemplate.withoutBraces(raw.content)))
        filled[raw] = known
        if known.read.timeIntervalSinceNow < -60 {
            known.read = .now
            known.reading = Task {
                defer { known.reading = nil }
                let new = await SlideTokenResolver.resolveSlide(title: raw.title, subtitle: raw.subtitle, content: raw.content, context: context)
                let words = Words(title: new.title, subtitle: new.subtitle, content: new.content)
                if known.words != words { known.words = words }
            }
        }
        return known.words
    }

    /// These words are not up to date yet: what ends when they are. A screen
    /// takes the words of its slide once, and kept the ones without the verse.
    func reading(_ words: Words) -> Task<Void, Never>? {
        filled.values.first { $0.reading != nil && $0.words == words }?.reading
    }

    /// What a slide is called where it is seen: as in a list, with the date in it.
    /// Read by itself, or it changed with each letter of the text.
    func name(_ raw: Words, context: SlideTokenContext?) -> String {
        let template = SlideTemplate.nameTemplate(title: raw.title, content: raw.content)
        let read = context == nil || !SlideTemplate.containsTokens(template) ? "" : words(.init(title: template, subtitle: "", content: ""), context: context).title
        // Not read yet, or there is nothing to read.
        return read.isEmpty || read == SlideTemplate.withoutBraces(template) ? SlideTemplate.name(title: template, content: "") : read.firstLine
    }
}
