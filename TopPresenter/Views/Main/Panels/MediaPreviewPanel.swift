//
//  MediaPreviewPanel.swift
//  TopPresenter
//

import SwiftUI
import SwiftData

struct MediaPreviewPanel: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(AudioPlayerManager.self) private var audio
    @Environment(VideoPlayerService.self) private var video
    @Environment(LibraryManager.self) private var library

    @Query(sort: \MediaItem.importDate, order: .reverse) private var allMedia: [MediaItem]
    @AppStorage("mediaTypeFilter") private var kindFilterRaw = "all"

    private var item: MediaItem? { library.selectedMediaItem }
    private var kind: MediaKind { item.flatMap { MediaKind(rawValue: $0.mediaType) } ?? .image }

    /// In the order the grid shows them.
    private var ordered: [MediaItem] {
        MediaLibrary.filter(allMedia, kindRaw: kindFilterRaw, query: library.mediaLibraryQuery)
    }

    private var next: PresentationManager.SlideValues? {
        // The frame under the scrubber of the main view, else the thumbnail.
        item.map { .init($0, picture: library.mediaScrubFrame) }
    }

    /// The selected file is a PDF on the output: the arrows turn its pages. The
    /// next thing to show is then page two, not the photo beside it.
    private var pages: (url: URL, page: Int, count: Int)? { pm.liveDocument.flatMap { $0.url == item?.resolvedURL ? $0 : nil } }

    var body: some View {
        PresenterPanel(module: .media) {
            PresentationPreviewCard(key: "media", next: next)
        } transport: {
            VStack(spacing: 8) {
                if let item {
                    TransportTitle(title: item.name, systemImage: kind.systemImage) {
                        if let pages {
                            Text(verbatim: "\(pages.page + 1)/\(pages.count)").monospacedDigit()
                        } else if let badge = item.durationBadge {
                            Text(badge).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                TransportBar(
                    back: step(-1),
                    main: .init(title: kind == .audio ? String(localized: "Play", comment: "Video control tooltip")
                                                      : String(localized: "Show", comment: "Control button"),
                                isEnabled: item != nil, action: present),
                    forward: step(1))
            }
        } extra: {
            StyleQuickSettings(sections: [.media])
        }
    }

    private func neighbour(_ direction: Int) -> MediaItem? {
        MediaLibrary.neighbor(of: item, in: ordered, direction: direction).flatMap { $0.id == item?.id ? nil : $0 }
    }

    private func step(_ direction: Int) -> TransportStep {
        if let pages {
            return .init(isEnabled: (0..<pages.count).contains(pages.page + direction),
                         help: direction < 0 ? String(localized: "Previous page", comment: "PDF control")
                                             : String(localized: "Next page", comment: "PDF control")) {
                pm.turnDocumentPage(by: direction)
            }
        }
        let next = neighbour(direction)
        return .init(isEnabled: next != nil,
                     help: direction < 0 ? String(localized: "Media anterioară", comment: "Tooltip")
                                         : String(localized: "Media următoare", comment: "Tooltip")) {
            guard let next else { return }
            // While media is on the output a step shows the next one; a sound
            // is not started by stepping over it.
            let follows = pm.liveContent.isLive && !pm.isBlackScreen && pm.liveContent.contentType == .media
            library.selectedMediaItem = next
            if follows, next.mediaType != MediaKind.audio.rawValue { present() }
        }
    }

    private func present() {
        guard let item else { return }
        if !MediaPresenter.present(item, pm: pm, video: video, audio: audio) {
            MediaPresenter.reportUnavailable(item)
        }
    }
}
