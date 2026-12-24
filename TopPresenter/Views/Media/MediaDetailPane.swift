//
//  MediaDetailPane.swift
//  TopPresenter
//
//  The selected media file: preview, transport and framing.
//

import AVFoundation
import AVKit
import SwiftUI

/// The selected item, previewed for REAL: video and audio play here through
/// their OWN AVPlayer (never the live `VideoPlayerService` — auditioning a
/// clip must not touch what the congregation sees), images render at full
/// resolution. Underneath, the FRAMING controls drive the live output:
/// fit/fill, a zoom slider and drag-to-pan, all applied to whatever media is
/// currently on screen.
///
/// The visual preview goes through the SAME card the projector and the right
/// panel use: the media theme's background, then the media profile's casete in
/// their stacking order, with this pane's own player inside the live casetă. It
/// used to be a bare full-bleed surface on a grey plate, which meant the one
/// place an operator sizes and frames media was the one place that showed
/// neither the theme nor the casetă the media actually lands in.
struct MediaDetailPane: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var pm
    @Environment(AudioPlayerManager.self) private var audioPlayerManager
    @Environment(VideoPlayerService.self) private var videoPlayerService

    /// Preview-only player (video + audio). Separate from the live services.
    @State private var previewPlayer: AVPlayer?
    @State private var playhead = Playhead()
    @State private var fullImage: NSImage?
    /// Security scope held while the preview player reads the file.
    @State private var scopedURL: URL?
    /// The place of the picture when the drag began.
    @State private var panStart: PresentationManager.MediaFraming?
    @State private var previewSize = CGSize.zero

    /// Page count of the selected PDF, so the panel can say "1 / 12" before it
    /// is live (once live, `PresentationManager` is the authority).
    @State private var previewPageCount = 0
    /// The video the scrub frames come from. The URL and not a stored
    /// `AVAssetImageGenerator`: the generator is not `Sendable`, and one held in
    /// view state cannot be handed to the async extraction without Swift 6
    /// flagging it. Built fresh per extraction, uniquely owned, exactly like
    /// `MediaThumbnailer` does.
    @State private var frameSourceURL: URL?

    /// Where the file played here is. The preview draws a chromeless surface (it
    /// has to match the projector), so the transport is under it.
    ///
    /// An object and not values of this view: the time changes five times a
    /// second, and with it all of the panel was drawn again, picture included.
    @Observable
    fileprivate final class Playhead {
        var time: Double = 0
        var duration: Double = 0
        var isPlaying = false
        var isScrubbing = false
    }

    var body: some View {
        if let item = libraryManager.selectedMediaItem {
            let kind = MediaKind(rawValue: item.mediaType) ?? .image
            VStack(spacing: 12) {
                preview(item: item, kind: kind)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if kind == .video || kind == .audio {
                    PreviewTransport(playhead: playhead, toggle: togglePreviewPlayback, seek: seekPreview)
                        .disabled(previewPlayer == nil)
                }

                VStack(spacing: 3) {
                    Text(item.name).font(.title3.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                    HStack(spacing: 6) {
                        Label(kind.filterLabel, systemImage: kind.systemImage)
                        if let badge = item.durationBadge { Text(badge) }
                        if kind == .document, previewPageCount > 1 { Text(String(localized: "\(previewPageCount) pagini", comment: "Pages of a PDF")) }
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }

                if kind != .audio, let url = item.resolvedURL { FramingControls(url: url) }

                // Showing it, and turning the pages of a PDF, is in the panel,
                // as in every module.
            }
            .padding(18)
            // Rebuild the preview whenever the selection changes; the tracking
            // loop lives in the same task so cancellation stops it too.
            .task(id: item.id) {
                await loadPreview(item: item, kind: kind)
                await trackPreviewTime(item: item, kind: kind)
            }
            // Live playback (this file presented from the grid, the panel or a
            // session) stops the local audition; it used to keep playing, so
            // two copies played at once.
            .onChange(of: audioPlayerManager.isPlaying) { _, playing in if playing { pausePreview() } }
            .onChange(of: videoPlayerService.isPlaying) { _, playing in if playing { pausePreview() } }
            .onDisappear(perform: teardownPreview)
        } else {
            ContentUnavailableView {
                Label(String(localized: "Nimic selectat", comment: "Media detail empty"),
                      systemImage: "photo.on.rectangle")
            } description: {
                Text(String(localized: "Alege un fișier din stânga pentru previzualizare.", comment: "Media detail empty message"))
            }
            .onDisappear(perform: teardownPreview)
        }
    }

    // MARK: Preview surfaces

    @ViewBuilder
    private func preview(item: MediaItem, kind: MediaKind) -> some View {
        ZStack {
            switch kind {
            // A PDF page is already a still image by the time it reaches here,
            // so it previews through the same card as a photo.
            case .video, .image, .document:
                // Drawn as the projector does, in the boxes of the media layout.
                PresentationPreviewCard(key: "media", next: .init(item, picture: fullImage), followsOutput: false, player: previewPlayer)
            case .audio:
                // Audio never claims the visual output, so there is no casetă to
                // render it into — artwork on a plate is the honest preview.
                RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
                    .fill(.black.opacity(0.35))
                if let data = item.thumbnailData, let artwork = NSImage(data: data) {
                    Image(nsImage: artwork)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 200)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                } else {
                    Image(systemName: "waveform")
                        .font(.system(size: 54))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { previewSize = $0 }
        // Moves a picture that is larger than its box.
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { drag in
                guard kind != .audio, let url = item.resolvedURL, previewSize.width > 0, previewSize.height > 0 else { return }
                let start = panStart ?? pm.framing(of: url)
                panStart = start
                guard start.zoom > 1.01 else { return }
                var new = start
                new.panX += drag.translation.width / previewSize.width
                new.panY += drag.translation.height / previewSize.height
                pm.framings[url] = new.within
            }
            .onEnded { _ in panStart = nil })
    }

    // MARK: Preview lifecycle

    private func loadPreview(item: MediaItem, kind: MediaKind) async {
        teardownPreview()
        guard let url = item.resolvedURL else { return }
        // Hold the security scope for as long as the preview reads the file.
        if url.startAccessingSecurityScopedResource() { scopedURL = url }

        switch kind {
        case .image:
            // Read bytes off-main (Data is Sendable — NSImage is NOT, so it
            // is decoded here on the main actor).
            let data = await Task.detached(priority: .userInitiated) {
                try? Data(contentsOf: url)
            }.value
            // Another item may have been selected meanwhile, and its preview is
            // up: a read that has begun runs to its end.
            guard !Task.isCancelled else { return }
            fullImage = data.flatMap { NSImage(data: $0) }
        case .video:
            let player = AVPlayer(url: url)
            player.isMuted = true          // auditioning must stay silent by default
            previewPlayer = player
            await readDuration(of: url)
            guard !Task.isCancelled else { return }
            frameSourceURL = url
            await refreshScrubFrame(at: 0)
        case .audio:
            previewPlayer = AVPlayer(url: url)
            await readDuration(of: url)
        case .document:
            // Page one at preview size. Rasterising happens off-main because a
            // dense page is real work and this runs on selection — NSImage is
            // not Sendable, so the CGImage crosses back and is wrapped here.
            let rendered = await Task.detached(priority: .userInitiated) {
                PDFPageRenderer.render(url: url, page: 0, maxPixels: 1400)?
                    .cgImage(forProposedRect: nil, context: nil, hints: nil)
            }.value
            guard !Task.isCancelled else { return }
            fullImage = rendered.map { NSImage(cgImage: $0, size: .zero) }
            let pages = await Task.detached(priority: .utility) { PDFPageRenderer.pageCount(of: url) }.value
            guard !Task.isCancelled else { return }
            previewPageCount = pages
        }
    }

    private func readDuration(of url: URL) async {
        guard let duration = try? await AVURLAsset(url: url).load(.duration), !Task.isCancelled else { return }
        let seconds = CMTimeGetSeconds(duration)
        playhead.duration = seconds.isFinite ? seconds : 0
    }

    /// Drives the scrubber for as long as this item is selected, and keeps the
    /// right panel's preview on the same frame.
    ///
    /// A polling loop rather than `addPeriodicTimeObserver`: the observer's
    /// callback is `@Sendable` and would have to reach back into this view's
    /// `@State`, and it needs explicit teardown. `.task(id:)` cancels this on its
    /// own. The scrubber itself is skipped while the operator is dragging, so the
    /// thumb doesn't fight them — the PREVIEW still follows, which is the whole
    /// point of dragging.
    private func trackPreviewTime(item: MediaItem, kind: MediaKind) async {
        guard kind == .video || kind == .audio else { return }
        var lastFrameAt: Double = -1
        while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard let player = previewPlayer else { continue }
            let seconds = CMTimeGetSeconds(player.currentTime())
            guard seconds.isFinite else { continue }
            if !playhead.isScrubbing { playhead.time = seconds }
            // It stops by itself at the end; the button went on saying Pause.
            if playhead.isPlaying, player.timeControlStatus == .paused { playhead.isPlaying = false }
            guard kind == .video else { continue }

            // Frame extraction is far too costly per tick. Refresh only when the
            // position has actually moved by something the eye would notice.
            let target = playhead.isScrubbing ? playhead.time : seconds
            if abs(target - lastFrameAt) >= 0.4 {
                lastFrameAt = target
                await refreshScrubFrame(at: target)
            }
        }
    }

    /// One still at `seconds`, handed to the panel through LibraryManager.
    ///
    /// Generous tolerance on purpose: an exact frame means decoding from the
    /// preceding keyframe, which is an order of magnitude slower and buys
    /// nothing at preview size.
    private func refreshScrubFrame(at seconds: Double) async {
        guard let url = frameSourceURL else { return }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 400)
        // Snap to the nearest available frame instead of decoding forward from a
        // keyframe — at preview size the difference is invisible, the cost is not.
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)

        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        guard let cg = try? await generator.image(at: time).image, !Task.isCancelled else { return }
        libraryManager.mediaScrubFrame = NSImage(cgImage: cg, size: .zero)
    }

    private func seekPreview(to seconds: Double) {
        previewPlayer?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                            toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func togglePreviewPlayback() {
        guard let previewPlayer else { return }
        if playhead.isPlaying {
            previewPlayer.pause()
        } else {
            if playhead.duration > 0, playhead.time >= playhead.duration - 0.1 { seekPreview(to: 0) }
            previewPlayer.play()
        }
        playhead.isPlaying.toggle()
    }

    private func pausePreview() {
        previewPlayer?.pause()
        playhead.isPlaying = false
    }

    private func teardownPreview() {
        previewPlayer?.pause()
        previewPlayer = nil
        playhead.isPlaying = false
        playhead.time = 0
        playhead.duration = 0
        previewPageCount = 0
        playhead.isScrubbing = false
        frameSourceURL = nil
        // Leaving the last frame behind would have the panel previewing a clip
        // that is no longer selected.
        libraryManager.mediaScrubFrame = nil
        fullImage = nil
        if let scopedURL {
            scopedURL.stopAccessingSecurityScopedResource()
            self.scopedURL = nil
        }
    }
}

/// Plays the file HERE, not on the output.
private struct PreviewTransport: View {
    @Bindable var playhead: MediaDetailPane.Playhead
    let toggle: () -> Void
    let seek: (Double) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(playhead.isPlaying ? String(localized: "Pause", comment: "Video control tooltip") : String(localized: "Play", comment: "Video control tooltip"),
                   systemImage: playhead.isPlaying ? "pause.fill" : "play.fill", action: toggle)
                .labelStyle(.iconOnly)
                .contentTransition(.symbolEffect(.replace))
                .buttonBorderShape(.circle)
                .help(String(localized: "Redă local (nu iese pe ecran)", comment: "Tooltip"))
            Slider(value: Binding(get: { playhead.time }, set: { playhead.time = $0; seek($0) }),
                   in: 0...max(playhead.duration, 0.1), onEditingChanged: { playhead.isScrubbing = $0 })
                .controlSize(.small)
                .disabled(playhead.duration <= 0)
            Text(verbatim: "\(timecode(playhead.time)) / \(timecode(playhead.duration))")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    private func timecode(_ seconds: Double) -> String {
        Duration.seconds(seconds.isFinite ? max(seconds, 0) : 0).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// How this file lies in its box, on the output too while it is there.
private struct FramingControls: View {
    @Environment(PresentationManager.self) private var pm
    let url: URL

    var body: some View {
        @Bindable var pmBinding = pm
        let framing = pm.framing(of: url)
        VStack(spacing: 8) {
            // Bound to the casetă that actually renders the media, not to the
            // legacy full-screen flag it used to write to.
            Picker(String(localized: "Încadrare media", comment: "Setting label"), selection: $pmBinding.liveMediaFillRaw) {
                Text(String(localized: "Încadrează", comment: "Media fit")).tag("fit")
                Text(String(localized: "Umple", comment: "Media fill")).tag("fill")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help(String(localized: "Încadrează arată tot fișierul; Umple acoperă caseta și taie surplusul. Zoom-ul de mai jos se aplică peste această alegere.", comment: "Tooltip — fit/fill"))
            // The layout has no box it could be said of.
            .disabled(pm.canAddLiveMediaBox(in: "media"))

            HStack(spacing: 8) {
                Image(systemName: "minus.magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: Binding(get: { framing.zoom }, set: { zoom in
                    var new = framing
                    new.zoom = zoom
                    pm.framings[url] = new.within
                }).snapped(0.05), in: 1...3)
                Image(systemName: "plus.magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(verbatim: "\(Int(framing.zoom * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 42, alignment: .trailing)
                Button {
                    pm.framings[url] = nil
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                }
                .controlSize(.small)
                .help(String(localized: "Resetează încadrarea", comment: "Tooltip"))
                .disabled(framing == .init())
            }

            Text(framing.zoom > 1.01
                 ? String(localized: "Trage în previzualizare pentru a repoziționa imaginea pe ecran.", comment: "Framing hint")
                 : String(localized: "Încadrarea se aplică live pe ecranul de proiecție.", comment: "Framing hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
