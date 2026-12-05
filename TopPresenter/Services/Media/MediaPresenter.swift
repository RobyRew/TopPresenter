//
//  MediaPresenter.swift
//  TopPresenter
//
//  THE one way a MediaItem goes live — used by the Media grid (double-click/Enter),
//  the right panel's Proiectează button, and the session runner. Handles security
//  scope, the loop default, and kind dispatch: image/video claim the visual output;
//  audio plays through AudioPlayerManager and leaves the output untouched.
//

import Foundation
import AVFoundation

enum MediaPresenter {
    /// Present a media item on the live output (image/video) or play it (audio).
    /// `page`: for a PDF, the zero-based page to show (a session steps them).
    /// Returns false when the file cannot be opened (moved, deleted, not
    /// playable). It used to return nothing, and a missing file did nothing
    /// at all: no message, and the old item stayed on the output.
    @discardableResult
    static func present(_ item: MediaItem,
                        pm: PresentationManager,
                        video: VideoPlayerService,
                        audio: AudioPlayerManager,
                        page: Int = 0) -> Bool {
        let kind = MediaKind(rawValue: item.mediaType) ?? .image
        // A freeze holds the output as it is. A video used to be loaded and
        // played before showMedia's freeze check, which swapped a frozen clip
        // for the new one, or played its sound under a frozen slide. Audio
        // never takes the output, so it still plays.
        if pm.isFrozen, kind != .audio { return true }
        guard let url = item.resolvedURL else { return false }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        // Another file starts at 100%, centred: the zoom and pan set for the
        // previous photo carried over (and survived relaunch). Re-presenting
        // the same file keeps its framing.
        if kind != .audio, pm.liveContent.mediaURL != url { pm.resetMediaFraming() }

        switch kind {
        case .image:
            pm.showMedia(kind: "image", url: url)
        case .video:
            video.loadVideo(url: url)
            video.isLooping = pm.videoLoopsByDefault
            video.play()
            pm.showMedia(kind: "video", url: url)
        case .audio:
            guard audio.loadAudio(url: url) else { return false }
            audio.play()
        case .document:
            pm.showDocument(url: url, page: page)
        }
        backfillDurationIfNeeded(item, url: url)
        return true
    }

    /// The alert for a file that could not be presented.
    static func reportUnavailable(_ item: MediaItem, in appState: AppState) {
        appState.showError(
            String(localized: "Media file not available", comment: "Alert title"),
            message: String(localized: "“\(item.name)” could not be opened. The file may have been moved or deleted.",
                            comment: "Alert message"))
    }

    /// Use an image (or GIF/video) as the global output background.
    static func setAsBackground(_ item: MediaItem, pm: PresentationManager) {
        guard let url = item.resolvedURL else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        pm.setBackgroundMedia(from: url)
    }

    /// Lazily fill `durationSeconds` for video/audio imported before the field
    /// existed (or when import-time probing failed). Fire-and-forget.
    static func backfillDurationIfNeeded(_ item: MediaItem, url: URL) {
        guard item.durationSeconds <= 0, item.mediaType != "image" else { return }
        Task { @MainActor in
            let asset = AVURLAsset(url: url)
            if let duration = try? await asset.load(.duration) {
                let seconds = CMTimeGetSeconds(duration)
                if seconds.isFinite, seconds > 0 { item.durationSeconds = seconds }
            }
        }
    }
}
