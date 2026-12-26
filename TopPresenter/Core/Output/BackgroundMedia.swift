//
//  BackgroundMedia.swift
//  TopPresenter
//
//  The picture or video behind the slides, opened and ready to draw.
//

import SwiftUI

extension PresentationManager {
    /// The file of a background. It is opened through its bookmark, once, and
    /// stays open for as long as it may be drawn.
    struct BackgroundMedia: Equatable {
        var bookmark: Data
        var url: URL
        /// "image", "gif" or "video", by the file itself: themes of the first
        /// versions say "image" of a video, and it was not seen.
        var mediaType: String
        /// A still picture, read. A GIF or a video plays from its file.
        var image: NSImage?

        /// nil when the file is gone or may not be read. `renewed` takes the
        /// place of a bookmark that still leads to the file but has gone stale.
        static func open(_ config: BackgroundConfig) -> (media: BackgroundMedia, renewed: Data?)? {
            guard let bookmark = config.imageBookmark, let file = resolveBookmarkRefreshing(bookmark) else { return nil }
            let type = PresentationManager.mediaType(forExtension: file.url.pathExtension)
            // Five are opened together, seen or not. Unpacked is what was read
            // ahead; the others are when they are drawn.
            let image = type != "image" ? nil : Photos.isPrepared(file.url) ? Photos.picture(at: file.url) : NSImage(contentsOf: file.url)
            return (BackgroundMedia(bookmark: file.refreshed ?? bookmark, url: file.url, mediaType: type, image: image), file.refreshed)
        }
    }

    /// The common background goes by this name among those of the presenters.
    static let commonBackground = "common"

    /// What is drawn behind a slide.
    struct ActiveBackground: Equatable {
        var config: BackgroundConfig
        var media: BackgroundMedia?

        var showColor: Bool { config.showColor }
        var colors: [Color] { config.colors }
        var opacity: Double { config.opacity }
        var useMedia: Bool { config.useImage && media != nil }
        var mediaType: String { media?.mediaType ?? config.mediaTypeRaw }
        var mediaURL: URL? { media?.url }
        var image: NSImage? { media?.image }
        /// Nothing: whatever is on that display can be seen.
        var isTransparent: Bool { !showColor && !useMedia }
    }
}
