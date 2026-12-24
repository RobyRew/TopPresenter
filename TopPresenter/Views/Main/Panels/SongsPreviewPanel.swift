//
//  SongsPreviewPanel.swift
//  TopPresenter
//

import SwiftUI

struct SongsPreviewPanel: View {
    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm
    private let settings = SongSlideSettings()

    private var song: Song? { library.selectedSong }
    private var version: SongVersion? { library.selectedSongVersion ?? song?.activeVersion }
    private var slides: [SongSlide] {
        settings.observe()
        _ = library.songRevision
        return song.map { SongSlideCache.slides(for: $0, version: version) } ?? []
    }

    var body: some View {
        let slides = slides
        let current = library.songSlidePosition(in: slides)
        PresenterPanel(module: .songs) {
            PresentationPreviewCard(key: "song", next: preview(slides, current))
        } transport: {
            transport(slides, current)
        } extra: {
            StyleQuickSettings(sections: [.songOptions])
        }
    }

    private func preview(_ slides: [SongSlide], _ current: Int?) -> PresentationManager.SlideValues? {
        guard let song, let current else { return nil }
        return .init(slides[current], of: song, version: version)
    }

    /// The output shows this song in this arrangement: a step then goes to the
    /// projector as well.
    private var isLive: Bool {
        guard let song, pm.liveContent.isLive, !pm.isBlackScreen, pm.liveContent.contentType == .song,
              pm.liveSongID == song.id else { return false }
        return pm.liveSongVersionID == nil || pm.liveSongVersionID == version?.id
    }

    private func show(_ slides: [SongSlide], _ index: Int, present: Bool) {
        guard let song, slides.indices.contains(index) else { return }
        let follows = isLive
        library.select(slides[index])
        if present || follows { pm.show(slides[index], of: song, version: version) }
    }

    @ViewBuilder
    private func transport(_ slides: [SongSlide], _ current: Int?) -> some View {
        VStack(spacing: 8) {
            SlideGalleryStrip(items: slides.map { .init(id: $0.id, label: $0.label, text: $0.text) },
                              currentIndex: current ?? -1,
                              onSelect: { show(slides, $0, present: false) },
                              onPresent: { show(slides, $0, present: true) })
            if let song {
                TransportTitle(title: song.title, systemImage: "music.note") {
                    if let current {
                        Badge(slides[current].label, tint: appAccent, isSolid: true)
                        Text(verbatim: "\(current + 1)/\(slides.count)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            }
            TransportBar(
                back: .init(isEnabled: (current ?? 0) > 0, help: String(localized: "Previous slide", comment: "Tooltip")) {
                    show(slides, (current ?? 0) - 1, present: false)
                },
                main: .init(isEnabled: current != nil) { show(slides, current ?? 0, present: true) },
                forward: .init(isEnabled: current.map { $0 + 1 < slides.count } ?? false, help: String(localized: "Next slide", comment: "Tooltip")) {
                    show(slides, (current ?? 0) + 1, present: false)
                })
        }
    }
}
