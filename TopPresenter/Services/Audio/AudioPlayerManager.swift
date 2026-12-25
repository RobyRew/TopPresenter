//
//  AudioPlayerManager.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//
//  Plays a sound file. With `AVPlayer` and not `AVAudioPlayer`: only what that
//  one plays can be listened to for the stream.
//

import AVFoundation
import Observation

// Written out: `isolated deinit` needs it when a release build is read by the
// tests, which do not share the app's default isolation.
@Observable
@MainActor
final class AudioPlayerManager {
    // MARK: - State
    var isPlaying: Bool = false
    var isMuted: Bool = false
    var volume: Float = 1.0
    var playbackSpeed: Float = 1.0
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var currentFileName: String = ""

    /// A file is there to be played, and does not play yet.
    @ObservationIgnored var loaded: ((AVPlayerItem) -> Void)?
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: (any NSObjectProtocol)?
    /// Open for as long as it may be played: the player reads on in it.
    @ObservationIgnored private var scopedURL: URL?

    var item: AVPlayerItem? { player?.currentItem }

    // MARK: - Computed
    var progress: Double {
        guard duration > 0 else { return 0 }
        return currentTime / duration
    }

    var formattedCurrentTime: String { formatTime(currentTime) }
    var formattedDuration: String { formatTime(duration) }

    // MARK: - Playback Controls

    /// Load a file for playback. Returns false when it cannot be opened.
    @discardableResult
    func loadAudio(url: URL) -> Bool {
        // What was there goes first: it used to survive a failed load, so the
        // play() that followed restarted the last song.
        unload()
        let isOpen = url.startAccessingSecurityScopedResource()
        // Read at once: a player says only later that it cannot play a file.
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else {
            if isOpen { url.stopAccessingSecurityScopedResource() }
            return false
        }
        scopedURL = isOpen ? url : nil
        let item = AVPlayerItem(url: url)
        // Faster or slower, and as high as it was.
        item.audioTimePitchAlgorithm = .spectral
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = false
        player.volume = isMuted ? 0 : volume
        self.player = player
        duration = Double(file.length) / file.processingFormat.sampleRate
        currentFileName = url.lastPathComponent

        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, isPlaying else { return }
                currentTime = min(time.seconds, duration)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.stop() }
        }
        loaded?(item)
        return true
    }

    func play() {
        player?.playImmediately(atRate: playbackSpeed)
        isPlaying = true
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    /// It stays there, and begins again from its start.
    func stop() {
        player?.pause()
        player?.seek(to: .zero)
        isPlaying = false
        currentTime = 0
    }

    private func unload() {
        stop()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        (player, timeObserver, endObserver) = (nil, nil, nil)
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        duration = 0
        currentFileName = ""
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to time: TimeInterval) {
        player?.seek(to: CMTime(seconds: time, preferredTimescale: 44_100), toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = time
    }

    func seekToProgress(_ progress: Double) { seek(to: progress * duration) }

    func setVolume(_ newVolume: Float) {
        volume = max(0, min(1, newVolume))
        if !isMuted { player?.volume = volume }
    }

    func toggleMute() {
        isMuted.toggle()
        player?.volume = isMuted ? 0 : volume
    }

    func setPlaybackSpeed(_ speed: Float) {
        playbackSpeed = max(0.5, min(2.0, speed))
        if isPlaying { player?.rate = playbackSpeed }
    }

    func skipForward(seconds: TimeInterval = 10) { seek(to: min(currentTime + seconds, duration)) }
    func skipBackward(seconds: TimeInterval = 10) { seek(to: max(currentTime - seconds, 0)) }

    // MARK: - Private Methods

    private func formatTime(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    // isolated deinit (SE-0371, native Swift 6.1+): runs ON the main actor, where
    // the player and its observers belong.
    isolated deinit {
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        scopedURL?.stopAccessingSecurityScopedResource()
    }
}
