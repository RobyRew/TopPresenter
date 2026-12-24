//
//  MediaThumbnailFactory.swift
//  TopPresenter
//
//  The small pictures of media files, made at import.
//

import AVFoundation
import AppKit
import Foundation
import UniformTypeIdentifiers

/// `nonisolated`: thumbnails are built OFF the main thread. They were decoded
/// on it at full resolution (a 24-megapixel photo per file), stretched to
/// 16:10 and stored as uncompressed TIFF, about 190 KB each.
nonisolated enum MediaThumbnailFactory {
    /// Longest edge of a stored thumbnail, in pixels.
    static let maxPixels = 640

    /// Import-time thumbnail: image → downsampled bitmap (its own aspect ratio);
    /// video → first-second frame; audio → embedded artwork if present.
    /// Returns nil when unavailable.
    static func thumbnailData(for url: URL, kind: MediaKind) async -> Data? {
        switch kind {
        case .image:
            if let cg = image(at: url, maxPixels: maxPixels) { return encoded(cg) }
            // Formats ImageIO does not read (SVG): AppKit's renderer.
            guard let image = NSImage(contentsOf: url),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            return encoded(cg)
        case .video:
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: maxPixels, height: maxPixels)
            guard let cg = try? await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
            else { return nil }
            return encoded(cg)
        case .audio:
            let asset = AVURLAsset(url: url)
            guard let metadata = try? await asset.load(.commonMetadata) else { return nil }
            for meta in metadata where meta.commonKey == .commonKeyArtwork {
                if let data = try? await meta.load(.dataValue) { return data }
            }
            return nil
        case .document:
            guard let cg = PDFPageRenderer.thumbnail(url: url)?
                .cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            return encoded(cg)
        }
    }

    /// A picture no longer than `maxPixels` on its longer side. ImageIO reads
    /// only as much of the file as that needs.
    static func image(at url: URL, maxPixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }

    /// JPEG, or PNG when the image has transparency (a logo keeps its alpha).
    static func encoded(_ image: CGImage) -> Data? {
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let type = (opaque ? UTType.jpeg : UTType.png).identifier as CFString
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image,
                                   [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
