//
//  MediaPreviewPanel.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 04/04/2026.
//

import SwiftUI
import SwiftData
import AVKit

/// Right-side panel for Media — mirrors the Bible/Songs panel anatomy:
/// header → preview card → navigation/present controls → transport → quick
/// settings → theme footer. Selection lives on LibraryManager, and prev/next
/// steps the SAME filtered ordering the grid shows (MediaLibrary.filter).
struct MediaPreviewPanel: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(AudioPlayerManager.self) private var audioPlayerManager
    @Environment(VideoPlayerService.self) private var videoPlayerService
    @Environment(LibraryManager.self) private var libraryManager

    @Query(sort: \MediaItem.importDate, order: .reverse) private var allMedia: [MediaItem]
    @AppStorage("mediaTypeFilter") private var kindFilterRaw: String = "all"

    private var selectedItem: MediaItem? { libraryManager.selectedMediaItem }

    /// The grid's exact ordering — stepping can never disagree with what's shown.
    private var orderedItems: [MediaItem] {
        MediaLibrary.filter(allMedia, kindRaw: kindFilterRaw, query: libraryManager.mediaLibraryQuery)
    }

    private var pendingMedia: PresentationPreviewCard.PendingMedia? {
        guard let item = selectedItem else { return nil }
        // The frame under the audition scrubber wins over the stored thumbnail,
        // so the preview follows the video instead of sitting on frame zero
        // while the operator scrubs through the clip in the main view.
        let thumb = libraryManager.mediaScrubFrame
            ?? item.thumbnailData.flatMap { NSImage(data: $0) }
        return .init(thumbnail: thumb, kindRaw: item.mediaType, name: item.name,
                     url: item.resolvedURL)
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(contentType: .media)

            Divider()

            // Preview: the media profile, rendered exactly as it will project —
            // theme background, casete in their own order, the selection (or the
            // live clip) inside the live casetă. The hint was "text", so this
            // panel previewed the SLIDES layout while showing media.
            PresentationPreviewCard(formatHint: "media", pendingMedia: pendingMedia)
                .padding()

            Divider()

            // Prev / Present / Next — the media counterpart of the verse controls.
            MediaControlsBar(orderedItems: orderedItems)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)

            Divider()

            // Presentation controls (Black, Freeze, Clear)
            PresentationControlsBar()
                .padding(.horizontal)
                .padding(.vertical, 8)

            Divider()

            // Audio controls (if audio playing)
            if !audioPlayerManager.currentFileName.isEmpty {
                AudioControlsView()
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                Divider()
            }

            // Video controls (if a video is loaded)
            if videoPlayerService.player != nil {
                VideoControlsView()
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                Divider()
            }

            // Media output prefs (loop, fit/fill) + output hardware
            StyleQuickSettings(sections: [.media, .output])

            Divider()

            // Theme switcher + Layout Editor access
            PanelFooter(format: "media")
        }
        .background(.background)
    }
}

// MARK: - Media Controls Bar (prev / present / next)

struct MediaControlsBar: View {
    let orderedItems: [MediaItem]

    @Environment(AppState.self) private var appState
    @Environment(PresentationManager.self) private var pm
    @Environment(AudioPlayerManager.self) private var audioPlayerManager
    @Environment(VideoPlayerService.self) private var videoPlayerService
    @Environment(LibraryManager.self) private var libraryManager

    private var selectedItem: MediaItem? { libraryManager.selectedMediaItem }
    private var liveMediaShowing: Bool {
        pm.liveContent.isLive && pm.liveContent.contentType == .media
    }

    var body: some View {
        VStack(spacing: 6) {
            if let item = selectedItem {
                HStack(spacing: 6) {
                    Image(systemName: (MediaKind(rawValue: item.mediaType) ?? .image).systemImage)
                        .font(.caption)
                        .foregroundStyle(appAccent)
                    Text(item.name)
                        .font(.caption.bold())
                        .foregroundStyle(appAccent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if stepsPagesInstead {
                        Text(verbatim: "\(pm.documentPage + 1) / \(pm.documentPageCount)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(appAccent)
                    } else if let badge = item.durationBadge {
                        Text(badge)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack(spacing: 8) {
                Button { step(-1) } label: {
                    // Same chevrons in both modes on purpose. The obvious
                    // "paging" symbols (arrow.left.doc.text and friends) simply
                    // do not exist in SF Symbols — Image(systemName:) fails
                    // SILENTLY at runtime, so they ship as blank buttons — and
                    // chevron.left.2 already means "cross a chapter boundary"
                    // elsewhere in the app. The page counter above, in accent,
                    // is what says which mode these are in.
                    Image(systemName: "chevron.left")
                        .frame(width: 34, height: 34)
                }
                .disabled(!canStep(-1))
                .help(stepHelp(-1))

                if liveMediaShowing {
                    Button { pm.clearOutput() } label: {
                        Label(String(localized: "Ascunde", comment: "Button — hide live media"),
                              systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                } else {
                    Button { presentSelected() } label: {
                        Label(String(localized: "Proiectează", comment: "Button — present media"),
                              systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedItem == nil)
                }

                Button { step(+1) } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 34, height: 34)
                }
                .disabled(!canStep(1))
                .help(stepHelp(1))
            }
            .buttonStyle(.bordered)
            .lineLimit(1)

            if selectedItem == nil {
                Text(String(localized: "Selectează un fișier media în galerie.", comment: "Placeholder"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// Is the live output a PDF that these arrows should be paging?
    private var stepsPagesInstead: Bool {
        pm.isPresentingDocument && pm.documentURL == selectedItem?.resolvedURL
    }

    /// Step INSIDE the live item when it has an inside; otherwise step to the
    /// neighbouring item in the grid.
    ///
    /// Paging beats skipping while a document is live. Arrows next to a Present
    /// button read as "next thing to show", and once a twelve-page PDF is on the
    /// wall the next thing to show is page two — not whatever photo happens to
    /// sit beside it in the library. Jumping the whole document off the screen
    /// mid-service is the one outcome nobody wanted.
    private func step(_ direction: Int) {
        if stepsPagesInstead {
            pm.turnDocumentPage(by: direction)
            return
        }
        guard let next = MediaLibrary.neighbor(of: selectedItem, in: orderedItems, direction: direction),
              next.id != selectedItem?.id else { return }
        libraryManager.selectedMediaItem = next
        if liveMediaShowing, next.mediaType != "audio" {
            presentSelected()
        }
    }

    /// Whether stepping in this direction would do anything.
    private func canStep(_ direction: Int) -> Bool {
        if stepsPagesInstead {
            let target = pm.documentPage + direction
            return target >= 0 && target < pm.documentPageCount
        }
        return !orderedItems.isEmpty
    }

    private func stepHelp(_ direction: Int) -> String {
        if stepsPagesInstead {
            return direction < 0
                ? String(localized: "Previous page", comment: "PDF control")
                : String(localized: "Next page", comment: "PDF control")
        }
        return direction < 0
            ? String(localized: "Media anterioară", comment: "Tooltip")
            : String(localized: "Media următoare", comment: "Tooltip")
    }

    private func presentSelected() {
        guard let item = selectedItem else { return }
        if !MediaPresenter.present(item, pm: pm, video: videoPlayerService, audio: audioPlayerManager) {
            MediaPresenter.reportUnavailable(item, in: appState)
        }
    }
}

// MARK: - Video Controls
/// Transport controls for the video playing on the output window.
struct VideoControlsView: View {
    @Environment(VideoPlayerService.self) private var video
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        @Bindable var videoBinding = video

        VStack(spacing: 8) {
            HStack {
                Text(video.currentFileName)
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("\(video.formattedCurrentTime) / \(video.formattedDuration)")
                    .font(.caption.monospacedDigit())
            }

            // Progress bar
            Slider(
                value: Binding(
                    get: { video.progress },
                    set: { video.seek(to: $0 * video.duration) }
                ),
                in: 0...1
            )
            .controlSize(.small)

            HStack(spacing: 12) {
                Button { video.togglePlayPause() } label: {
                    Image(systemName: video.isPlaying ? "pause.fill" : "play.fill")
                }
                .help(video.isPlaying
                    ? String(localized: "Pause", comment: "Video control tooltip")
                    : String(localized: "Play", comment: "Video control tooltip"))

                Button {
                    pm.clearOutput()
                } label: {
                    Image(systemName: "stop.fill")
                }
                .help(String(localized: "Stop and clear output", comment: "Video control tooltip"))

                Toggle(isOn: $videoBinding.isLooping) {
                    Image(systemName: "repeat")
                }
                .toggleStyle(.button)
                .help(String(localized: "Loop video", comment: "Video control tooltip"))

                Spacer()

                Button { video.toggleMute() } label: {
                    Image(systemName: video.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                }
                .help(String(localized: "Mute", comment: "Video control tooltip"))

                Slider(
                    value: Binding(
                        get: { video.volume },
                        set: { video.setVolume($0) }
                    ),
                    in: 0...1
                )
                .frame(width: 80)
                .controlSize(.small)
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
    }
}
