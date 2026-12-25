//
//  MediaItemPage.swift
//  TopPresenter
//
//  One picture, video or sound, large: to look at and listen to before it is
//  shown, and to place it in its box.
//

import AVFoundation
import SwiftUI

struct MediaItemPage: View {
    let item: MediaItem
    /// In the order of the cards.
    let among: [MediaItem]
    let delete: () -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm
    @Environment(AudioPlayerManager.self) private var audio
    @Environment(VideoPlayerService.self) private var video
    @Environment(Cues.self) private var cues

    /// Only of this page. The one on the output is another: a player is drawn by
    /// one surface.
    @State private var player: AVPlayer?
    @State private var playhead = Playhead()
    @State private var picture: NSImage?
    /// Held while the player reads the file.
    @State private var scoped: URL?

    /// Where the player is. An object and not values of the page: the time
    /// changes five times a second, and with it all of the page was drawn again,
    /// picture included.
    @Observable
    fileprivate final class Playhead {
        var time = 0.0
        var duration = 0.0
        var isPlaying = false
        var isScrubbing = false
    }

    private var kind: MediaKind { MediaKind(rawValue: item.mediaType) ?? .image }
    private var source: CueSource { .media(item.id, page: 0) }

    var body: some View {
        Stage { header } content: { _ in
            VStack(spacing: 14) {
                large
                if kind != .image { Transport(playhead: playhead, toggle: toggle, seek: seek).disabled(player == nil) }
                if kind != .audio, let url = item.resolvedURL { FramingControls(url: url) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: 900)
            .padding(24)
        }
        .task(id: item.id) {
            await load()
            await follow()
        }
        // What was started for the room ends the listening here: two copies
        // played at once.
        .onChange(of: audio.isPlaying) { _, isPlaying in if isPlaying { pause() } }
        .onChange(of: video.isPlaying) { _, isPlaying in if isPlaying { pause() } }
        .onDisappear(perform: end)
        .pageKeys(PageKeys(step: { by, _ in open(by) }, delete: delete))
    }

    private var header: some View {
        StageHeader(title: item.title) {
            BackButton(title: String(localized: "All files", comment: "Title — pictures, videos and sounds")) { library.openMedia = nil }
            FactLine([kind.filterLabel, item.durationBadge ?? ""]).padding(.leading, 8)
        } actions: {
            NeighbourButtons(canGoBack: neighbour(-1) != nil, canGoOn: neighbour(1) != nil, go: open)
            MoreMenu { MediaMenu(item: item, row: among.map(\.id), delete: delete) }
        } tile: {
            HStack(spacing: 8) {
                Button(String(localized: "Make it next", comment: "Menu — the first slide of an item")) { cues.choose(source, among: among.map(\.id)) }
                    .buttonStyle(.smallTile).disabled(cues.next == source)
                AddToServiceButton { .media(item) }
            }
        }
    }

    // MARK: - The file, large

    @ViewBuilder private var large: some View {
        if kind == .audio {
            ZStack {
                RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Palette.raised)
                if let cover = item.thumbnail {
                    Image(nsImage: cover).resizable().scaledToFit().frame(maxHeight: 220).clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
                } else {
                    Image(systemName: "waveform").font(.system(size: 56)).foregroundStyle(Palette.secondary)
                }
            }
            .frame(maxHeight: 300)
        } else {
            // Drawn as the output does, in the boxes of the look for media.
            FramingPicture(url: item.resolvedURL, slide: .init(item, picture: picture), player: player)
                .overlay { SlideRing(state: cues.live == source ? .live : cues.next == source ? .next : .idle) }
        }
    }

    // MARK: - The files beside it

    private func neighbour(_ step: Int) -> MediaItem? {
        guard let place = among.firstIndex(where: { $0.id == item.id }), among.indices.contains(place + step) else { return nil }
        return among[place + step]
    }

    private func open(_ step: Int) { if let beside = neighbour(step) { library.openMedia = beside.id } }

    // MARK: - Playing it here

    private func load() async {
        end()
        guard let url = item.resolvedURL else { return }
        if url.startAccessingSecurityScopedResource() { scoped = url }
        switch kind {
        case .image, .document:
            // Read off the main thread; a picture of AppKit does not cross
            // threads, so it is made here.
            let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
            // Another one may be open meanwhile: a read that has begun runs to
            // its end.
            guard !Task.isCancelled else { return }
            picture = data.flatMap { NSImage(data: $0) }
        case .video, .audio:
            let player = AVPlayer(url: url)
            // The room is not to hear a video that is only looked at.
            player.isMuted = kind == .video
            self.player = player
            guard let duration = try? await AVURLAsset(url: url).load(.duration), !Task.isCancelled else { return }
            let seconds = CMTimeGetSeconds(duration)
            playhead.duration = seconds.isFinite ? seconds : 0
        }
    }

    /// A loop and not `addPeriodicTimeObserver`, whose callback would have to
    /// reach back into the state of this view. It ends with the page.
    private func follow() async {
        guard kind == .video || kind == .audio else { return }
        while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            guard let player else { continue }
            let seconds = CMTimeGetSeconds(player.currentTime())
            if seconds.isFinite, !playhead.isScrubbing { playhead.time = seconds }
            // It stops by itself at the end; the button went on saying Pause.
            if playhead.isPlaying, player.timeControlStatus == .paused { playhead.isPlaying = false }
        }
    }

    private func seek(to seconds: Double) {
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func toggle() {
        guard let player else { return }
        if playhead.isPlaying {
            player.pause()
        } else {
            if playhead.duration > 0, playhead.time >= playhead.duration - 0.1 { seek(to: 0) }
            player.play()
        }
        playhead.isPlaying.toggle()
    }

    private func pause() {
        player?.pause()
        playhead.isPlaying = false
    }

    private func end() {
        pause()
        player = nil
        picture = nil
        (playhead.time, playhead.duration, playhead.isScrubbing) = (0, 0, false)
        scoped?.stopAccessingSecurityScopedResource()
        scoped = nil
    }
}

private struct Transport: View {
    @Bindable var playhead: MediaItemPage.Playhead
    let toggle: () -> Void
    let seek: (Double) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(playhead.isPlaying ? String(localized: "Pause", comment: "Video control tooltip") : String(localized: "Play", comment: "Video control tooltip"),
                   systemImage: playhead.isPlaying ? "pause.fill" : "play.fill", action: toggle)
                .labelStyle(.iconOnly).contentTransition(.symbolEffect(.replace)).buttonStyle(.smallTile)
                .help(String(localized: "Only here, not on the screen", comment: "Tooltip — plays a file to look at it"))
            Text(verbatim: timecode(playhead.time)).frame(minWidth: 34, alignment: .trailing)
            Slider(value: Binding(get: { playhead.time }, set: { playhead.time = $0; seek($0) }), in: 0...max(playhead.duration, 0.1), onEditingChanged: { playhead.isScrubbing = $0 })
                .controlSize(.small).disabled(playhead.duration <= 0)
            Text(verbatim: timecode(playhead.duration)).frame(minWidth: 34, alignment: .leading)
        }
        .font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.secondary)
    }

    private func timecode(_ seconds: Double) -> String {
        Duration.seconds(seconds.isFinite ? max(seconds, 0) : 0).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

// MARK: - Its place in the box

/// A picture larger than its box is moved by dragging it.
struct FramingPicture: View {
    let url: URL?
    let slide: PresentationManager.SlideValues
    var player: AVPlayer?
    @Environment(PresentationManager.self) private var pm
    @State private var size = CGSize.zero
    /// Its place when the drag began.
    @State private var start: PresentationManager.MediaFraming?

    var body: some View {
        SlidePicture(key: "media", slide: slide, player: player)
            .aspectRatio(pm.displays.picture.aspectRatio, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Corner.slide, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Corner.slide, style: .continuous).strokeBorder(Palette.hairline) }
            .contentShape(.rect)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .gesture(DragGesture(minimumDistance: 2)
                .onChanged { drag in
                    guard let url, size.width > 0, size.height > 0 else { return }
                    let from = start ?? pm.framing(of: url)
                    start = from
                    guard from.zoom > 1.01 else { return }
                    var new = from
                    new.panX += drag.translation.width / size.width
                    new.panY += drag.translation.height / size.height
                    pm.framings[url] = new.within
                }
                .onEnded { _ in start = nil })
    }
}

struct FramingControls: View {
    let url: URL
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let framing = pm.framing(of: url)
        HStack(spacing: 10) {
            Text(String(localized: "Zoom", comment: "Setting — of a picture in its box")).font(.system(size: 13))
            Slider(value: Binding(get: { framing.zoom }, set: { zoom in
                var new = framing
                new.zoom = zoom
                pm.framings[url] = new.within
            }).snapped(0.05), in: 1...3)
            .controlSize(.small).frame(maxWidth: 240)
            Text(verbatim: "\(Int(framing.zoom * 100))%").font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary).frame(width: 40, alignment: .trailing)
            Button(String(localized: "Whole picture", comment: "Setting value")) { pm.framings[url] = nil }.buttonStyle(.quiet).disabled(framing == .init())
            Spacer(minLength: 0)
            if framing.zoom > 1.01 { Text(String(localized: "Drag the picture to move it", comment: "Hint — a picture larger than its box")).font(.system(size: 12)).foregroundStyle(Palette.secondary) }
        }
    }
}

// MARK: - In the head of a page that was opened from a wall

struct BackButton: View {
    /// Of where it leads.
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label(title, systemImage: "chevron.left") }.buttonStyle(.quiet).padding(.leading, -9)
    }
}

struct NeighbourButtons: View {
    let canGoBack: Bool
    let canGoOn: Bool
    let go: (Int) -> Void

    var body: some View {
        Button(String(localized: "The one before", comment: "Button — an item beside this one"), systemImage: "chevron.left") { go(-1) }.labelStyle(.iconOnly).disabled(!canGoBack)
        Button(String(localized: "The one after", comment: "Button — an item beside this one"), systemImage: "chevron.right") { go(1) }.labelStyle(.iconOnly).disabled(!canGoOn)
    }
}
