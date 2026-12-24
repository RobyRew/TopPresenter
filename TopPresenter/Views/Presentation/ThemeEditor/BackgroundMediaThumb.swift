//
//  BackgroundMediaThumb.swift
//  TopPresenter
//

import SwiftUI

/// The chosen background, small.
struct BackgroundMediaThumb: View {
    let bookmark: Data?
    let mediaType: String
    let opacity: Double
    @State private var picture: NSImage?

    var body: some View {
        ZStack {
            Color.black
            if let picture { Image(nsImage: picture).resizable().scaledToFill().opacity(opacity) }
            if mediaType != "image" {
                Image(systemName: mediaType == "video" ? "play.fill" : "photo.stack").foregroundStyle(.white).shadow(radius: 2)
            }
        }
        .frame(width: 80, height: 45)
        .clipShape(RoundedRectangle(cornerRadius: Corner.small))
        .task(id: bookmark) { picture = await MediaThumbnailer.thumbnail(forBookmark: bookmark, mediaType: mediaType) }
    }
}
