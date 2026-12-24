//
//  MediaCells.swift
//  TopPresenter
//
//  A media file in the list and in the grid.
//

import AppKit
import SwiftUI

/// The picture of a file, or its kind where it has none. Decoded once per file:
/// a list row and a grid tile made the image anew on every redraw.
struct MediaThumbnail: View {
    let item: MediaItem
    var glyph: Font = .title2

    private static let decoded = NSCache<NSString, NSImage>()

    private var image: NSImage? {
        guard let data = item.thumbnailData else { return nil }
        let key = "\(item.id)-\(data.count)" as NSString
        if let hit = Self.decoded.object(forKey: key) { return hit }
        guard let image = NSImage(data: data) else { return nil }
        Self.decoded.setObject(image, forKey: key)
        return image
    }

    var body: some View {
        let kind = MediaKind(rawValue: item.mediaType) ?? .image
        // The shape comes from the caller's frame: the picture lies over it
        // and is cropped, so a portrait photo and a wide video take the same
        // room.
        Color.clear.overlay {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    kind.placeholderTint.opacity(0.2)
                    Image(systemName: kind.systemImage).font(glyph).foregroundStyle(kind.placeholderTint)
                }
            }
        }
        .clipped()
    }
}

struct MediaListRow: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 9) {
            MediaThumbnail(item: item, glyph: .caption)
                .frame(width: 44, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(item.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            if let badge = item.durationBadge { Text(badge).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            Image(systemName: (MediaKind(rawValue: item.mediaType) ?? .image).systemImage).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// Every tile has the same height: the name keeps two lines whether it needs
/// them or not, or one long name makes its whole row taller.
struct MediaCard: View {
    let item: MediaItem
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 0) {
            MediaThumbnail(item: item)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    if let badge = item.durationBadge { Badge(badge, tint: .black.opacity(0.65), isSolid: true).padding(5) }
                }
                .overlay(alignment: .bottomLeading) {
                    // Without a picture the kind is all there is to see.
                    if item.thumbnailData != nil, let kind = MediaKind(rawValue: item.mediaType) {
                        Image(systemName: kind.systemImage).font(.caption2).foregroundStyle(.white)
                            .padding(4).background(.black.opacity(0.65), in: Circle()).padding(5)
                    }
                }
            Text(item.name)
                .font(.caption).lineLimit(2, reservesSpace: true).truncationMode(.middle).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(6)
        }
        .libraryTile(isSelected: isSelected)
        .help(item.name)
    }
}

extension MediaKind {
    /// Soft placeholder tint per kind (cards without a thumbnail).
    var placeholderTint: Color {
        switch self {
        case .image: return .teal
        case .video: return .indigo
        case .audio: return .pink
        case .document: return .orange
        }
    }
}
