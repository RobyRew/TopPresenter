//
//  FilmPlayer.swift
//  TopPresenter
//
//  Plays one film, once or again and again: in the hall, behind the words, in a
//  box of a slide, on a screen of its own and on the page of the file.
//

import AVFoundation
import Observation

@Observable
@MainActor
final class FilmPlayer {
    /// Plays as soon as its film is there, if it was told to before.
    @ObservationIgnored let player = AVPlayer()
    /// For whoever draws it. Pictures are read from what is played, and that
    /// comes a moment after the player: they are told then. A film shown during
    /// a stream was heard there and not seen.
    var drawn: AVPlayer {
        _ = isReady
        return player
    }
    private var isReady = false
    /// The film is there, and can have begun.
    @ObservationIgnored var ready: ((AVPlayerItem) -> Void)?
    /// It stands on its last picture.
    @ObservationIgnored var ended: (() -> Void)?
    @ObservationIgnored private(set) var hasEnded = false
    /// It could not be read, or macOS does not know how it is stored.
    @ObservationIgnored private(set) var isPlayable = true
    /// In seconds. 0 as long as nobody knows.
    @ObservationIgnored private(set) var length = 0.0
    @ObservationIgnored var repeats: Bool { didSet { if repeats != oldValue { follow() } } }

    @ObservationIgnored private let file: URL
    @ObservationIgnored private let isOpen: Bool
    @ObservationIgnored private var rounds: FilmRounds?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var watching: (any NSObjectProtocol)?
    /// Where it is stopped after it was repeated.
    @ObservationIgnored private var stopping: Any?

    init(_ file: URL, repeats: Bool, isMuted: Bool = true) {
        self.file = file
        self.repeats = repeats
        isOpen = file.startAccessingSecurityScopedResource()
        player.isMuted = isMuted
        player.actionAtItemEnd = atTheEnd
        loading = Task { [weak self] in
            let rounds = await FilmRounds.of(file, sound: !isMuted)
            if !Task.isCancelled { self?.begin(rounds) }
        }
    }

    isolated deinit {
        loading?.cancel()
        player.pause()
        if let stopping { player.removeTimeObserver(stopping) }
        if let watching { NotificationCenter.default.removeObserver(watching) }
        if isOpen { file.stopAccessingSecurityScopedResource() }
    }

    /// One that begins again never stops: macOS would let go of the sound, and
    /// needs up to half a second to take it up again.
    private var atTheEnd: AVPlayer.ActionAtItemEnd { repeats ? .none : .pause }

    private func begin(_ rounds: FilmRounds) {
        let item = rounds.item()
        self.rounds = rounds
        length = rounds.length.isNumeric ? rounds.length.seconds : 0
        isPlayable = rounds.isPlayable
        watching = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reachedTheEnd() }
        }
        setEnd(of: item, rounds)
        player.replaceCurrentItem(with: item)
        isReady = true
        ready?(item)
    }

    /// It stood black on the screen, and nothing said why.
    func tellIfUnplayable() {
        guard !isPlayable else { return }
        AppNotices.shared.refused(
            String(localized: "“\(file.deletingPathExtension().lastPathComponent)” cannot be played", comment: "Alert title — a film"),
            String(localized: "macOS does not know how it is stored. Convert it to MP4 first.", comment: "Alert message — a film"))
    }

    /// Its film is read, or cannot be.
    func loaded() async { await loading?.value }

    // MARK: - Where it is

    /// Of the film, whichever round it is in.
    func place(at time: CMTime) -> Double { hasEnded ? length : rounds?.place(of: time) ?? 0 }
    var place: Double { place(at: player.currentTime()) }

    func play() {
        // The slider was put to its end, too: it played a moment and stood again.
        if hasEnded || (!repeats && length > 0.2 && place > length - 0.1) { seek(to: 0) }
        player.playImmediately(atRate: 1)
    }

    func seek(to time: Double) {
        guard let rounds, let item = player.currentItem else { return }
        let round = hasEnded ? 0 : rounds.round(at: player.currentTime())
        if hasEnded {
            hasEnded = false
            setEnd(of: item, rounds)
        }
        // The last picture, and not the first of the next round.
        let place = min(max(time, 0), max(length - 0.05, 0))
        go(to: CMTimeAdd(rounds.start(of: round), CMTime(seconds: place, preferredTimescale: 600)))
    }

    private func go(to time: CMTime) { player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) }

    // MARK: - Its end

    /// Only while it does not play: one whose end is moved stands still for a
    /// quarter of a second.
    private func setEnd(of item: AVPlayerItem, _ rounds: FilmRounds) {
        dropStop()
        item.forwardPlaybackEndTime = repeats || rounds.count == 1 ? .invalid : rounds.start(of: 1)
    }

    private func reachedTheEnd() {
        guard repeats else { return finish() }
        guard let item = player.currentItem, item.forwardPlaybackEndTime.isNumeric else { return go(to: .zero) }
        // It was to be played once when it began. The next round follows.
        item.forwardPlaybackEndTime = .invalid
    }

    private func finish() {
        hasEnded = true
        ended?()
    }

    /// It is to be repeated, or not any more, while it plays.
    private func follow() {
        player.actionAtItemEnd = atTheEnd
        dropStop()
        guard !repeats, !hasEnded, let rounds, rounds.count > 1, let item = player.currentItem, !item.forwardPlaybackEndTime.isNumeric else { return }
        let round = rounds.round(at: CMTimeAdd(player.currentTime(), CMTime(value: 1, timescale: 20))), end = rounds.start(of: round + 1)
        stopping = player.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTimeSubtract(end, CMTime(value: 18, timescale: 600)))], queue: .main) { [weak self] in
            MainActor.assumeIsolated { self?.stop(at: end) }
        }
    }

    private func stop(at end: CMTime) {
        dropStop()
        player.pause()
        // Told late, it shows the next round by now.
        if player.currentTime() >= end { go(to: CMTimeSubtract(end, CMTime(value: 1, timescale: 50))) }
        finish()
    }

    private func dropStop() {
        if let stopping { player.removeTimeObserver(stopping) }
        stopping = nil
    }
}
