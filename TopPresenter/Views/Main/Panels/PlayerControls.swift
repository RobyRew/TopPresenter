//
//  PlayerControls.swift
//  TopPresenter
//
//  The sound and the video that are loaded, wherever they were started from.
//  Only three of the five panels showed the sound, so a track started by a
//  session could not be stopped from the session.
//

import SwiftUI

struct PlayerControls: View {
    @Environment(AudioPlayerManager.self) private var audio
    @Environment(VideoPlayerService.self) private var video
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        if !audio.currentFileName.isEmpty {
            Divider()
            PlayerRow(
                name: audio.currentFileName, systemImage: "waveform",
                time: "\(audio.formattedCurrentTime) / \(audio.formattedDuration)",
                progress: Binding(get: { audio.progress }, set: { audio.seekToProgress($0) }),
                isPlaying: audio.isPlaying, playPause: audio.togglePlayPause,
                stopHelp: String(localized: "Stop", comment: "Button"), stop: audio.stop,
                isMuted: audio.isMuted, mute: audio.toggleMute,
                volume: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) })
            ) {
                Button(String(localized: "Back 10 seconds", comment: "Player tooltip"), systemImage: "gobackward.10") { audio.skipBackward() }
                Button(String(localized: "Forward 10 seconds", comment: "Player tooltip"), systemImage: "goforward.10") { audio.skipForward() }
                speed
            }
        }
        if video.player != nil {
            @Bindable var video = video
            Divider()
            PlayerRow(
                name: video.currentFileName, systemImage: "film",
                time: "\(video.formattedCurrentTime) / \(video.formattedDuration)",
                progress: Binding(get: { video.progress }, set: { video.seek(to: $0 * video.duration) }),
                isPlaying: video.isPlaying, playPause: video.togglePlayPause,
                stopHelp: String(localized: "Stop and clear output", comment: "Video control tooltip"), stop: { pm.clearOutput() },
                isMuted: video.isMuted, mute: video.toggleMute,
                volume: Binding(get: { Double(video.volume) }, set: { video.setVolume(Float($0)) })
            ) {
                Toggle(String(localized: "Loop video", comment: "Video control tooltip"), systemImage: "repeat", isOn: $video.isLooping)
                    .toggleStyle(.button)
                    .help(String(localized: "Loop video", comment: "Video control tooltip"))
            }
        }
    }

    private var speed: some View {
        Menu {
            Picker(String(localized: "Speed", comment: "Player menu"),
                   selection: Binding(get: { audio.playbackSpeed }, set: { audio.setPlaybackSpeed($0) })) {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { Text(verbatim: "\($0.formatted())×").tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Text(verbatim: "\(audio.playbackSpeed.formatted())×").monospacedDigit()
        }
        .menuStyle(.button)
        .fixedSize()
        .help(String(localized: "Speed", comment: "Player menu"))
    }
}

private struct PlayerRow<Extras: View>: View {
    let name: String, systemImage: String, time: String
    @Binding var progress: Double
    let isPlaying: Bool, playPause: () -> Void
    let stopHelp: String, stop: () -> Void
    let isMuted: Bool, mute: () -> Void
    @Binding var volume: Double
    @ViewBuilder let extras: () -> Extras

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Label(name, systemImage: systemImage).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(time).monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            Slider(value: $progress, in: 0...1).controlSize(.mini)
            HStack(spacing: 10) {
                Button(isPlaying ? String(localized: "Pause", comment: "Video control tooltip") : String(localized: "Play", comment: "Video control tooltip"),
                       systemImage: isPlaying ? "pause.fill" : "play.fill", action: playPause)
                    .contentTransition(.symbolEffect(.replace))
                Button(stopHelp, systemImage: "stop.fill", action: stop).help(stopHelp)
                extras()
                Spacer(minLength: 4)
                Button(String(localized: "Mute", comment: "Video control tooltip"),
                       systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", action: mute)
                Slider(value: $volume, in: 0...1).controlSize(.mini).frame(width: 76)
                    .accessibilityLabel(String(localized: "Volume", comment: "Accessibility label"))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
