//
//  MediaBoxViews.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 11/06/2026.
//
//  Rendering for MediaBox overlays (logo / picture / GIF / looping video):
//  - MediaBoxContent: one box — clip, edge feather, opacity, fit/fill
//    (drawn by LayoutBox)
//  - AnimatedGIFView: NSImageView-backed so GIFs actually animate
//  - MediaBoxVideoView: muted, looping AVPlayerView without controls
//

import SwiftUI
import AppKit
import AVKit

// MARK: - Background Media View

/// Full-bleed background media: image, animated GIF, or looping muted video.
/// `plays == false` (preview card) shows a still thumbnail instead of playing.
struct BackgroundMediaView: View {
    let background: PresentationManager.ActiveBackground
    var plays: Bool = true

    @State private var videoThumb: NSImage?

    var body: some View {
        // Not a Group: it is empty until the thumbnail is there, and the task
        // of an empty view, which makes the thumbnail, never runs.
        ZStack {
            switch background.mediaType {
            case "gif":
                if let url = background.mediaURL {
                    AnimatedGIFView(url: url, fills: true)
                }
            case "video":
                if plays, let url = background.mediaURL {
                    MediaBoxVideoView(url: url, fills: true)
                } else if let videoThumb {
                    Image(nsImage: videoThumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            default:
                if let image = background.image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            }
        }
        .opacity(background.opacity)
        .task(id: background.mediaURL) {
            if !plays, background.mediaType == "video", let url = background.mediaURL {
                videoThumb = await MediaThumbnailer.thumbnail(for: url, mediaType: "video")
            }
        }
    }
}

// MARK: - Small pictures

/// The first frame of a video, or a picture at the size of a card. Every theme
/// card held its photo at full size, for a picture 108 points wide, and
/// nothing ever left the cache.
enum MediaThumbnailer {
    private static let cache = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    static func thumbnail(for url: URL, mediaType: String) async -> NSImage? {
        let key = url.path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image: CGImage?
        if mediaType == "video" {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            image = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
        } else {
            image = await Task.detached { MediaThumbnailFactory.image(at: url, maxPixels: 480) }.value
        }
        // What ImageIO does not read (SVG) is drawn by AppKit.
        guard let picture = image.map({ NSImage(cgImage: $0, size: .zero) }) ?? (mediaType == "video" ? nil : NSImage(contentsOf: url)) else { return nil }
        cache.setObject(picture, forKey: key)
        return picture
    }

    static func thumbnail(forBookmark bookmark: Data?, mediaType: String) async -> NSImage? {
        guard let bookmark, let url = PresentationManager.resolveBookmark(bookmark) else { return nil }
        return await thumbnail(for: url, mediaType: mediaType)
    }
}

// MARK: - Media Box Content

/// What is in one media box: a file of its own, or the photo, video or page of
/// the slide.
struct MediaBoxContent: View {
    let box: PresentationManager.MediaBox
    /// Of a live box: what it shows. nil: nothing now.
    let slide: PresentationManager.SlideValues?
    let canvas: BoxCanvas
    let surface: SlideSurface
    /// The video of the slide, where it may play. Only one surface can draw a
    /// player: a second one takes the video off the projector.
    var player: AVPlayer?
    let framing: PresentationManager.MediaFraming
    @Environment(\.mirrorsVideo) private var mirrorsVideo

    private struct OwnFile {
        var url: URL
        /// Of a picture, where it is drawn large.
        var image: NSImage?
        var isRead = false
    }
    @State private var own: OwnFile?
    /// The first frame of a video that does not play here.
    @State private var poster: NSImage?

    var body: some View {
        let rect = box.frame.rect(in: canvas.size)
        let cornerRadius = box.cornerRadius * canvas.fontScale, feather = box.edgeFeather * canvas.fontScale
        // The zoom is of the slide. A logo stays as it was placed.
        let framing = box.isLive ? framing : .init()
        // In front of people there is nothing here until the file is read, and
        // it was never read: the task of an empty view does not run.
        ZStack { content }
            .frame(width: rect.width, height: rect.height)
            .scaleEffect(framing.zoom)
            .offset(x: framing.panX * rect.width, y: framing.panY * rect.height)
            .frame(width: rect.width, height: rect.height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            // The border fades out: a smaller mask, blurred.
            .mask(RoundedRectangle(cornerRadius: cornerRadius).padding(feather).blur(radius: feather * 0.7))
            .opacity(box.opacity)
            .position(x: rect.midX, y: rect.midY)
            .task(id: box.bookmarkData) {
                own = box.isLive ? nil : box.resolvedURL().map { OwnFile(url: $0) }
                guard let file = own?.url, box.mediaTypeRaw == "image", surface != .preview else { return }
                await Photos.prepared(file)
                if !Task.isCancelled { own = OwnFile(url: file, image: Photos.picture(at: file), isRead: true) }
            }
            .task(id: posterSource) {
                poster = nil
                if let posterSource { poster = await MediaThumbnailer.thumbnail(for: posterSource, mediaType: "video") }
            }
    }

    private var posterSource: URL? {
        guard surface != .output, player == nil else { return nil }
        if box.isLive { return slide?.mediaKind == MediaKind.video.rawValue && slide?.mediaImage == nil ? slide?.mediaURL : nil }
        return box.mediaTypeRaw == "video" ? own?.url : nil
    }

    @ViewBuilder private var content: some View {
        if box.isLive { ofSlide } else { ofFile }
    }

    private var fills: Bool { box.contentModeRaw == "fill" }

    @ViewBuilder private var ofSlide: some View {
        let kind = slide.flatMap { MediaKind(rawValue: $0.mediaKind) }
        if kind == .video, let player {
            if mirrorsVideo { MirroredVideo(player: player, fills: fills) } else { OutputVideoView(player: player, fills: fills) }
        } else if kind == .image, let image = slide?.mediaImage, slide?.mediaURL?.pathExtension.lowercased() == "gif" {
            // As it was read when it was shown: the file may not be opened by now.
            AnimatedGIFView(image: image, fills: fills)
        } else if let image = slide?.mediaImage ?? poster {
            picture(image)
        } else if let kind {
            placeholder(kind.systemImage, slide?.reference ?? "")
        } else {
            placeholder("play.rectangle", String(localized: "Media în direct", comment: "Live media box placeholder"))
        }
    }

    @ViewBuilder private var ofFile: some View {
        if let own, box.mediaTypeRaw == "gif" {
            AnimatedGIFView(url: own.url, fills: fills)
        } else if let own, box.mediaTypeRaw == "video", surface == .output {
            MediaBoxVideoView(url: own.url, fills: fills)
        } else if let image = ownPicture ?? poster {
            picture(image)
        } else if !isWaiting {
            placeholder(own == nil ? "photo.badge.exclamationmark" : "film", box.fileName)
        }
    }

    /// A card takes the small one, read once for all of them: a wall of slides
    /// read and unpacked the whole file for each card.
    private var ownPicture: NSImage? {
        guard let own, box.mediaTypeRaw == "image", surface == .preview else { return own?.image }
        return PagePictures.shared.picture(ofFile: own.url)
    }

    private var isWaiting: Bool {
        guard let own, box.mediaTypeRaw == "image" else { return false }
        return surface == .preview ? !PagePictures.shared.isUnreadable(file: own.url) : !own.isRead
    }

    private func picture(_ image: NSImage) -> some View {
        Image(nsImage: image).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
    }

    /// Where boxes are placed or previewed an empty one can be seen, with what
    /// goes into it. Never in front of people: there it is not there.
    @ViewBuilder
    private func placeholder(_ systemImage: String, _ caption: String) -> some View {
        if surface != .output {
            ZStack {
                Rectangle().fill(.black.opacity(0.5))
                // In the small picture of a look the words were cut to two halves.
                // The name of a file is, in a card: its end tells two apart.
                ViewThatFits {
                    VStack(spacing: 4) {
                        Image(systemName: systemImage).font(.title3)
                        Text(caption).font(.caption2).lineLimit(1).truncationMode(.middle).padding(.horizontal, 4).frame(minWidth: 120, idealWidth: 120, maxWidth: .infinity)
                    }
                    Image(systemName: systemImage).font(.title3)
                }
                .foregroundStyle(.white.opacity(0.7))
            }
        }
    }
}

// MARK: - Moving GIF

/// SwiftUI's `Image` shows the first frame of a GIF; an image view plays it.
struct AnimatedGIFView: NSViewRepresentable {
    /// The file, or the picture read from it with all its frames.
    var url: URL?
    var image: NSImage?
    /// Covers the frame, instead of showing the whole picture inside it.
    var fills = false

    func makeNSView(context: Context) -> FillingImageView {
        let view = FillingImageView()
        view.animates = true
        updateNSView(view, context: context)
        return view
    }

    /// The view is reused for another file in the same place.
    func updateNSView(_ view: FillingImageView, context: Context) {
        view.fills = fills
        let shown = context.coordinator
        guard shown.url != url || shown.image !== image else { return }
        (shown.url, shown.image) = (url, image)
        // A copy: which frame it is at is kept in the picture, and the output
        // and the preview card would both move it on.
        view.image = image.map { $0.copy() as? NSImage ?? $0 } ?? url.flatMap(NSImage.init(contentsOf:))
    }

    /// As large as it is given, whatever the size of the picture.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FillingImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var url: URL?
        var image: NSImage?
    }

    /// An image view has no mode that covers its frame: this one draws the
    /// picture into a larger one of the same middle.
    final class FillingImageView: NSView {
        private let picture = NSImageView()
        var fills = false { didSet { if fills != oldValue { needsLayout = true } } }
        var animates: Bool { get { picture.animates } set { picture.animates = newValue } }
        var image: NSImage? { get { picture.image } set { picture.image = newValue; needsLayout = true } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            clipsToBounds = true
            picture.imageScaling = .scaleProportionallyUpOrDown
            addSubview(picture)
        }

        required init?(coder: NSCoder) { nil }

        override func layout() {
            super.layout()
            guard fills, let size = image?.size, size.width > 0, size.height > 0 else { picture.frame = bounds; return }
            let scale = max(bounds.width / size.width, bounds.height / size.height)
            let full = CGSize(width: size.width * scale, height: size.height * scale)
            picture.frame = CGRect(x: (bounds.width - full.width) / 2, y: (bounds.height - full.height) / 2, width: full.width, height: full.height)
        }
    }
}

// MARK: - Media Box Video View

/// Chromeless, muted, looping video for a media box (decorative overlay).
struct MediaBoxVideoView: NSViewRepresentable {
    let url: URL
    var fills: Bool = false

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        view.allowsPictureInPicturePlayback = false
        view.updatesNowPlayingInfoCenter = false
        // See OutputVideoView: a decorative looping overlay has even less use for
        // Live Text than the projector does.
        view.allowsVideoFrameAnalysis = false

        load(url, into: view, coordinator: context.coordinator)
        return view
    }

    /// A new file in the same place (another background, a replaced media
    /// box file): the view is reused, so the old clip kept looping until the
    /// player is rebuilt here.
    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        nsView.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        if context.coordinator.url != url {
            load(url, into: nsView, coordinator: context.coordinator)
        }
    }

    private func load(_ url: URL, into view: AVPlayerView, coordinator: Coordinator) {
        let film = FilmPlayer(url, repeats: true)
        (coordinator.film, coordinator.url) = (film, url)
        view.player = film.player
        film.play()
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: Coordinator) {
        coordinator.film = nil
        nsView.player = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var film: FilmPlayer?
        var url: URL?
    }
}
