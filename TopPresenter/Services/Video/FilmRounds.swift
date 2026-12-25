//
//  FilmRounds.swift
//  TopPresenter
//
//  A film that stands in what is played many times, one after the other. A
//  player that is set back to the start plays nothing for up to half a second,
//  in the hall and on the stream. Here the next round is what comes next.
//

import AVFoundation

nonisolated struct FilmRounds: @unchecked Sendable {
    /// The film itself where it cannot be put together, or has something to
    /// choose: a player that repeats it sets it back to its start.
    let asset: AVAsset
    /// Only where the pictures are not stored as they are to be seen.
    let turn: AVVideoComposition?
    /// Of one round: without its sound, a film is as long as its picture. Not
    /// numeric: nobody knows.
    let length: CMTime
    let count: Int
    var isPlayable = true

    /// A player needs longer to begin, the more rounds there are: with 17,000 of
    /// them three seconds.
    private static let most = (rounds: 2000.0, seconds: 3.0 * 3600)

    @concurrent
    static func of(_ file: URL, sound: Bool = true) async -> FilmRounds {
        let film = AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        var length = (try? await film.load(.duration)) ?? .invalid
        if !sound, let picture = try? await first(film.loadTracks(withMediaType: .video)), let range = try? await picture.load(.timeRange), range.isValid { length = range.end }
        let choice = sound ? await hasChoice(film) : false
        guard !choice, length.isNumeric, length.seconds > 0, let (rounds, count) = try? await together(film, length, sound), count > 0 else {
            return FilmRounds(asset: film, turn: await turn(film, film), length: length, count: 1, isPlayable: await isPlayable(film))
        }
        return FilmRounds(asset: rounds, turn: await turn(film, rounds), length: length, count: count, isPlayable: await isPlayable(film))
    }

    /// Several languages, words under the picture, or a track for each
    /// microphone: macOS chooses by its settings and plays them together, and
    /// that only from the file itself.
    private static func hasChoice(_ film: AVURLAsset) async -> Bool {
        var sounds = 0
        for track in (try? await film.loadTracks(withMediaType: .audio)) ?? [] where (try? await track.load(.isEnabled)) == true { sounds += 1 }
        if sounds > 1 { return true }
        if let spoken = try? await film.loadMediaSelectionGroup(for: .audible), spoken.options.count > 1 { return true }
        return (try? await film.loadMediaSelectionGroup(for: .legible)) != nil
    }

    /// The one that is seen, or heard.
    private static func first(_ tracks: [AVAssetTrack]) async throws -> AVAssetTrack? {
        for each in tracks where try await each.load(.isEnabled) { return each }
        return tracks.first
    }

    private static func isPlayable(_ film: AVURLAsset) async -> Bool { (try? await film.load(.isPlayable)) ?? false }

    private static func together(_ film: AVURLAsset, _ length: CMTime, _ sound: Bool) async throws -> (AVComposition, Int) {
        let rounds = AVMutableComposition()
        for kind in sound ? [AVMediaType.video, .audio] : [.video] {
            guard let track = try await first(film.loadTracks(withMediaType: kind)), let own = rounds.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let (range, turn) = try await track.load(.timeRange, .preferredTransform)
            own.preferredTransform = turn
            try own.insertTimeRange(range, of: track, at: range.start)
            // Many films sound a little longer than they are seen. Their last
            // picture stays for that long: nothing there is black, at the end of
            // every round.
            guard kind == .video, range.end < length else { continue }
            let (least, rate) = try await track.load(.minFrameDuration, .nominalFrameRate)
            let picture = least.isNumeric && least.seconds > 0 ? least : CMTime(seconds: 1 / Double(rate > 0 ? rate : 30), preferredTimescale: 90_000)
            guard picture < range.duration else { continue }
            own.scaleTimeRange(CMTimeRange(start: range.end - picture, end: range.end), toDuration: length - range.end + picture)
        }
        guard !rounds.tracks.isEmpty else { return (rounds, 0) }
        let wanted = Int(min(most.rounds, (most.seconds / length.seconds).rounded(.up)))
        var count = 1
        while count < wanted {
            let more = min(count, wanted - count)
            guard let made = rounds.copy() as? AVComposition else { break }
            try await rounds.insertTimeRange(CMTimeRange(start: .zero, duration: CMTimeMultiply(length, multiplier: Int32(more))), of: made, at: CMTimeMultiply(length, multiplier: Int32(count)))
            count += more
        }
        return (rounds.copy() as? AVComposition ?? rounds, count)
    }

    /// A telephone held upright films lying on its side and writes down how it
    /// is to be turned; old cameras have pixels that are not square. A player
    /// view knows that. What is read for the stream and the small pictures comes
    /// as it is stored.
    private static func turn(_ film: AVURLAsset, _ played: AVAsset) async -> AVVideoComposition? {
        guard let track = try? await first(film.loadTracks(withMediaType: .video)), let own = played === film ? track : try? await played.loadTracks(withMediaType: .video).first,
              let duration = try? await played.load(.duration),
              let (turn, kinds) = try? await track.load(.preferredTransform, .formatDescriptions), let kind = kinds.first else { return nil }
        let stored = CMVideoFormatDescriptionGetDimensions(kind), seen = CMVideoFormatDescriptionGetPresentationDimensions(kind, usePixelAspectRatio: true, useCleanAperture: true)
        let isStraight = turn.a == 1 && turn.b == 0 && turn.c == 0 && turn.d == 1
        guard !isStraight || abs(seen.width - Double(stored.width)) > 2 || abs(seen.height - Double(stored.height)) > 2 else { return nil }
        // Of one round, and then for all: asked about two thousand of them, macOS
        // took nine seconds.
        guard let all = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: film), let one = all.instructions.first as? AVVideoCompositionInstruction else { return nil }
        let layers = one.layerInstructions.compactMap { $0.mutableCopy() as? AVMutableVideoCompositionLayerInstruction }
        for layer in layers { layer.trackID = own.trackID }
        let round = AVMutableVideoCompositionInstruction()
        round.timeRange = CMTimeRange(start: .zero, duration: duration)
        round.layerInstructions = layers
        all.instructions = [round]
        all.sourceTrackIDForFrameTiming = own.trackID
        return all.copy() as? AVVideoComposition
    }

    // MARK: - Time

    @MainActor
    func item() -> AVPlayerItem {
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = turn
        return item
    }

    func start(of round: Int) -> CMTime { round == 0 ? .zero : CMTimeMultiply(length, multiplier: Int32(round)) }

    func round(at time: CMTime) -> Int {
        guard count > 1, time.isNumeric else { return 0 }
        // Rounded to the clock of another track, the start of a round can come a
        // moment before it.
        return min(max(Int((time.seconds + 0.001) / length.seconds), 0), count - 1)
    }

    /// Where the film is, whichever round it is in.
    func place(of time: CMTime) -> Double { max(0, (time - start(of: round(at: time))).seconds) }
}
