//
//  VideoPlayerService.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import AVKit
import Observation

@Observable
@MainActor
final class VideoPlayerService {
    /// The film of the Room.
    private var film: FilmPlayer?
    var player: AVPlayer? { film?.drawn }
    var isPlaying: Bool = false
    var isMuted: Bool = false
    var volume: Float = 1.0
    var isLooping: Bool = false { didSet { film?.repeats = isLooping } }
    var currentTime: TimeInterval = 0
    var duration: TimeInterval = 0
    var currentFileName: String = ""

    /// A video is there to be played.
    @ObservationIgnored var loaded: ((AVPlayerItem) -> Void)?
    @ObservationIgnored private var timeObserver: Any?

    // MARK: - Computed
    var progress: Double {
        guard duration > 0 else { return 0 }
        return currentTime / duration
    }

    // MARK: - Controls

    func loadVideo(url: URL) {
        stop()
        let film = FilmPlayer(url, repeats: isLooping, isMuted: false)
        film.player.volume = isMuted ? 0 : volume
        film.ready = { [weak self, unowned film] item in
            self?.duration = film.length
            self?.loaded?(item)
            film.tellIfUnplayable()
        }
        film.ended = { [weak self] in
            guard let self else { return }
            isPlaying = false
            currentTime = duration
        }
        timeObserver = film.player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self, weak film] time in
            MainActor.assumeIsolated {
                guard let self, let film else { return }
                self.currentTime = film.place(at: time)
            }
        }
        currentFileName = url.lastPathComponent
        self.film = film
    }

    func play() {
        film?.play()
        isPlaying = true
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func stop() {
        // Whoever draws it can hold it a moment longer.
        player?.pause()
        if let timeObserver { player?.removeTimeObserver(timeObserver) }
        timeObserver = nil
        film = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        currentFileName = ""
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func seek(to time: TimeInterval) {
        film?.seek(to: time)
        currentTime = time
    }

    func setVolume(_ newVolume: Float) {
        volume = max(0, min(1, newVolume))
        if !isMuted {
            player?.volume = volume
        }
    }

    func toggleMute() {
        isMuted.toggle()
        player?.volume = isMuted ? 0 : volume
    }
}
