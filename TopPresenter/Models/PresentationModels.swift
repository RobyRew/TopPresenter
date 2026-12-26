//
//  PresentationModels.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import Foundation
import SwiftData
import SwiftUI
import Synchronization

/// Bookmark → resolved URL. Resolving a security-scoped bookmark touches the
/// file system, and the media grid and panels read `resolvedURL` per tile and
/// several times per render.
nonisolated private let resolvedMediaURLs = Mutex<[Data: URL]>([:])

// MARK: - Presentation Slide
@Model
final class PresentationSlide {
    /// Presentations are read by it. A library that is there already gets these
    /// from `SlideDecks.addIndexes(to:)`.
    #Index<PresentationSlide>([\.deckID, \.order], [\.deckSource])
    @Attribute(.unique) var id: UUID
    var title: String
    var content: String
    var subtitle: String
    var slideType: String  // "bible", "song", "text", "media", "blank"
    var order: Int
    var createdDate: Date
    /// The look it brings with it, as `SlideDesign` reads it: a slide made from
    /// one of a PowerPoint file.
    var designData: Data?
    /// Shown with that; else with the look of the service.
    var wearsDesign: Bool = true
    /// The presentation it belongs to; nil: one of the slides written here.
    var deckID: UUID?
    var deckName: String = ""
    /// What the file said when the presentation was made from it, to know it
    /// again.
    var deckSource: String = ""
    /// For whoever speaks.
    var notes: String = ""

    init(
        title: String = "",
        content: String = "",
        subtitle: String = "",
        slideType: String = "text",
        order: Int = 0
    ) {
        self.id = UUID()
        self.title = title
        self.content = content
        self.subtitle = subtitle
        self.slideType = slideType
        self.order = order
        self.createdDate = Date()
    }
}

// MARK: - Media Item
@Model
final class MediaItem {
    @Attribute(.unique) var id: UUID
    var name: String
    var filePath: String
    var mediaType: String  // "image", "video", "audio"
    var importDate: Date
    @Attribute(.externalStorage) var thumbnailData: Data?
    /// Security-scoped bookmark data for persistent file access
    @Attribute(.externalStorage) var bookmarkData: Data?
    /// Playable length in seconds (video/audio; 0 = unknown/not applicable).
    /// Additive with inline default — lightweight migration, backfilled lazily.
    var durationSeconds: Double = 0

    init(name: String, filePath: String, mediaType: String) {
        self.id = UUID()
        self.name = name
        self.filePath = filePath
        self.mediaType = mediaType
        self.importDate = Date()
    }

    /// Resolves the file URL, preferring the security-scoped bookmark.
    /// Falls back to the stored filePath if bookmark resolution fails.
    var resolvedURL: URL? {
        if let data = bookmarkData {
            // Remembered while the file is still where it was resolved to.
            if let hit = resolvedMediaURLs.withLock({ $0[data] }),
               FileManager.default.fileExists(atPath: hit.path) {
                return hit
            }
            var isStale = false
            if let url = try? URL(
                resolvingBookmarkData: data,
                options: .withSecurityScope,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ) {
                if isStale {
                    // Bookmark is stale — try to refresh it
                    refreshBookmark(from: url)
                }
                resolvedMediaURLs.withLock { $0[bookmarkData ?? data] = url }
                return url
            }
        }
        // Fallback to raw path
        let url = URL(fileURLWithPath: filePath)
        return FileManager.default.fileExists(atPath: filePath) ? url : nil
    }

    /// Creates a security-scoped bookmark from a URL.
    func createBookmark(from url: URL) {
        do {
            bookmarkData = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            // Bookmark creation can fail in sandboxed contexts — fall back to filePath
        }
    }

    /// Refreshes a stale bookmark.
    private func refreshBookmark(from url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        defer { url.stopAccessingSecurityScopedResource() }
        createBookmark(from: url)
    }
}

// MARK: - Presentation Style
@Model
final class PresentationStyle {
    @Attribute(.unique) var id: UUID
    var name: String
    var fontName: String
    var fontSize: Double
    var textColorHex: String
    var backgroundColorHex: String
    var backgroundImagePath: String?
    var backgroundOpacity: Double
    var textAlignment: String  // "leading", "center", "trailing"
    var lineSpacing: Double
    var padding: Double
    var shadowEnabled: Bool
    var shadowRadius: Double
    var isDefault: Bool

    init(
        name: String = "Default",
        fontName: String = PresentationDefaults.fontName,
        fontSize: Double = PresentationDefaults.fontSize,
        textColorHex: String = PresentationDefaults.textColor,
        backgroundColorHex: String = PresentationDefaults.backgroundColor,
        backgroundImagePath: String? = nil,
        backgroundOpacity: Double = PresentationDefaults.backgroundOpacity,
        textAlignment: String = "center",
        lineSpacing: Double = PresentationDefaults.lineSpacing,
        padding: Double = PresentationDefaults.padding,
        shadowEnabled: Bool = true,
        shadowRadius: Double = 3.0,
        isDefault: Bool = false
    ) {
        self.id = UUID()
        self.name = name
        self.fontName = fontName
        self.fontSize = fontSize
        self.textColorHex = textColorHex
        self.backgroundColorHex = backgroundColorHex
        self.backgroundImagePath = backgroundImagePath
        self.backgroundOpacity = backgroundOpacity
        self.textAlignment = textAlignment
        self.lineSpacing = lineSpacing
        self.padding = padding
        self.shadowEnabled = shadowEnabled
        self.shadowRadius = shadowRadius
        self.isDefault = isDefault
    }

    var textColor: Color {
        Color(hex: textColorHex) ?? .white
    }

    var backgroundColor: Color {
        Color(hex: backgroundColorHex) ?? .black
    }

    var alignment: TextAlignment {
        switch textAlignment {
        case "leading": return .leading
        case "trailing": return .trailing
        default: return .center
        }
    }

}

// MARK: - Service Schedule
@Model
final class ServiceSchedule {
    @Attribute(.unique) var id: UUID
    var name: String
    var date: Date
    var notes: String
    /// Identity that travels with the session file.
    ///
    /// The local `id` cannot: a `.tpschedule` arriving in another library
    /// becomes a new `ServiceSchedule` with a new `id`, so re-importing it had
    /// nothing to recognise and simply made a second copy every time. This is
    /// the exporter's id, kept, so the same session stays one session wherever
    /// it lands. Empty for sessions created before this existed; the resolver
    /// falls back to name + date for those. Additive with an inline default —
    /// lightweight migration.
    var sourceSessionID: String = ""

    @Relationship(deleteRule: .cascade, inverse: \ScheduleItem.schedule)
    var items: [ScheduleItem] = []

    init(name: String, date: Date = Date(), notes: String = "", sourceSessionID: String = "") {
        self.id = UUID()
        self.name = name
        self.date = date
        self.notes = notes
        self.sourceSessionID = sourceSessionID
    }

    /// What an export writes as this session's identity — its own, until it has
    /// travelled, and then the identity it arrived with.
    var portableID: String {
        sourceSessionID.isEmpty ? id.uuidString : sourceSessionID
    }

    /// Ties broken by id: imported sessions can carry equal `order` values, and
    /// relationship arrays have no order of their own, so equal items swapped
    /// places between renders — and the runner's position moved with them.
    var sortedItems: [ScheduleItem] {
        items.sorted { $0.order != $1.order ? $0.order < $1.order : $0.id.uuidString < $1.id.uuidString }
    }

    /// Through the list, never by `item.schedule = self` or `context.delete`
    /// alone: SwiftData tells nobody who reads `items` of those, and the page of
    /// the service went on without the new item, or with the deleted one.
    func add(_ item: ScheduleItem, in context: ModelContext) {
        context.insert(item)
        items.append(item)
    }

    func remove(_ gone: [ScheduleItem], in context: ModelContext) {
        let ids = Set(gone.map(\.id))
        items.removeAll { ids.contains($0.id) }
        for item in gone { context.delete(item) }
    }
}

// MARK: - Schedule Item
@Model
final class ScheduleItem {
    @Attribute(.unique) var id: UUID
    var title: String
    var itemType: String  // "bible", "song", "text", "media", "blank"
    var content: String
    var subtitle: String
    var order: Int
    var referenceID: String?  // legacy, unused — kept for stored data compatibility
    /// Stable library reference (SessionItemPayload as JSON). "{}" for legacy
    /// free-form items. Additive with inline default — lightweight migration.
    /// title/content/subtitle stay as DISPLAY SNAPSHOTS captured at add-time.
    var payloadJSON: String = "{}"

    var schedule: ServiceSchedule?

    init(
        title: String,
        itemType: String,
        content: String = "",
        subtitle: String = "",
        order: Int = 0,
        referenceID: String? = nil
    ) {
        self.id = UUID()
        self.title = title
        self.itemType = itemType
        self.content = content
        self.subtitle = subtitle
        self.order = order
        self.referenceID = referenceID
    }
}

// MARK: - Color Extension
// nonisolated: pure hex math — used from nonisolated @Model accessors too.
nonisolated extension Color {
    init?(hex: String) {
        var hexSanitized = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        hexSanitized = hexSanitized.replacingOccurrences(of: "#", with: "")

        var rgb: UInt64 = 0
        guard Scanner(string: hexSanitized).scanHexInt64(&rgb) else { return nil }

        switch hexSanitized.count {
        case 6:
            self.init(
                red: Double((rgb & 0xFF0000) >> 16) / 255.0,
                green: Double((rgb & 0x00FF00) >> 8) / 255.0,
                blue: Double(rgb & 0x0000FF) / 255.0
            )
        case 8:
            self.init(
                red: Double((rgb & 0xFF000000) >> 24) / 255.0,
                green: Double((rgb & 0x00FF0000) >> 16) / 255.0,
                blue: Double((rgb & 0x0000FF00) >> 8) / 255.0,
                opacity: Double(rgb & 0x000000FF) / 255.0
            )
        default:
            return nil
        }
    }

    func toHex() -> String {
        // Normalize to sRGB first — picker colors can be P3 or grayscale, whose raw
        // CGColor components would map to the wrong hex channels.
        guard let nsColor = NSColor(self).usingColorSpace(.sRGB) else { return "FFFFFF" }
        let r = Int((nsColor.redComponent * 255).rounded())
        let g = Int((nsColor.greenComponent * 255).rounded())
        let b = Int((nsColor.blueComponent * 255).rounded())
        return String(format: "%02X%02X%02X", r, g, b)
    }

    /// 8-digit RRGGBBAA hex — used where the alpha matters (shadow color).
    func toHexWithAlpha() -> String {
        guard let nsColor = NSColor(self).usingColorSpace(.sRGB) else { return "000000B3" }
        let r = Int((nsColor.redComponent * 255).rounded())
        let g = Int((nsColor.greenComponent * 255).rounded())
        let b = Int((nsColor.blueComponent * 255).rounded())
        let a = Int((nsColor.alphaComponent * 255).rounded())
        return String(format: "%02X%02X%02X%02X", r, g, b, a)
    }
}
