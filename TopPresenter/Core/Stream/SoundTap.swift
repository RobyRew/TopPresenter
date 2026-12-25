//
//  SoundTap.swift
//  TopPresenter
//
//  Listens to what a player plays and gives it to the mixer as well: a video
//  shown in the hall is heard on the stream, without a microphone and as loud
//  as its own fader says, however loud it is in the hall.
//

import AVFoundation
import MediaToolbox

nonisolated final class SoundTap: @unchecked Sendable {
    private let mixer: SoundMixer
    private let line: UUID
    private let source: Int
    private let timebase: CMTimebase?
    /// Which channel is which, as the file says it.
    private let layout: AVAudioChannelLayout?
    private var format: AVAudioFormat?
    /// Made before it plays, and used again: on the thread of the player nothing
    /// should be made.
    private let lock = NSLock()
    private var free: [AVAudioPCMBuffer] = []
    /// Of all taps: the mixer takes its time, and the player in the hall does
    /// not wait for it.
    private static let queue = DispatchQueue(label: "taps", qos: .userInteractive)
    /// Read before it plays. The clock of the player stands then and says no
    /// time; all of it at "now" is one piece written over the other. Only on the
    /// queue.
    private var waiting: [(sound: AVAudioPCMBuffer, start: CMTime)] = []
    private var clock: NSObjectProtocol?

    init(_ mixer: SoundMixer, _ line: UUID, _ source: Int, _ timebase: CMTimebase?, _ layout: AVAudioChannelLayout?) {
        (self.mixer, self.line, self.source, self.timebase, self.layout) = (mixer, line, source, timebase, layout)
        guard let timebase else { return }
        clock = NotificationCenter.default.addObserver(forName: Notification.Name(kCMTimebaseNotification_EffectiveRateChanged as String), object: timebase, queue: nil) { [weak self] _ in
            Self.queue.async { [weak self] in self?.give() }
        }
    }

    deinit { if let clock { NotificationCenter.default.removeObserver(clock) } }

    /// Before it begins to play: the way of the sound is laid then.
    @MainActor
    static func attach(to item: AVPlayerItem, _ mixer: SoundMixer, as line: UUID, from source: Int) async {
        guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio), !tracks.isEmpty else { return }
        // A camera writes each microphone into a track of its own. Those of the
        // languages that are not chosen are never asked for.
        var heard: [AVMutableAudioMixInputParameters] = []
        for (number, track) in tracks.enumerated() { if let one = await parameters(for: track, item, mixer, line, source + number * 100) { heard.append(one) } }
        let mix = AVMutableAudioMix()
        mix.inputParameters = heard
        item.audioMix = mix
    }

    @MainActor
    private static func parameters(for track: AVAssetTrack, _ item: AVPlayerItem, _ mixer: SoundMixer, _ line: UUID, _ source: Int) async -> AVMutableAudioMixInputParameters? {
        var size = 0
        let layout = (try? await track.load(.formatDescriptions).first).flatMap { CMAudioFormatDescriptionGetChannelLayout($0, sizeOut: &size) }.map { AVAudioChannelLayout(layout: $0) }
        let own = SoundTap(mixer, line, source, item.timebase, layout)
        var callbacks = callbacks(for: own)
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(nil, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap) == noErr, let tap else {
            Unmanaged.passUnretained(own).release()
            return nil
        }
        let settings = AVMutableAudioMixInputParameters(track: track)
        settings.audioTapProcessor = tap
        return settings
    }

    /// Apart from `attach`: written there, they belong to the main actor as it
    /// does, and the player calls them on a thread of its own. Swift ends the app
    /// for that, at the first sound of a film.
    private static func callbacks(for own: SoundTap) -> MTAudioProcessingTapCallbacks {
        MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: Unmanaged.passRetained(own).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<SoundTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, count, format in SoundTap.of(tap).prepare(Int(count), format) },
            unprepare: { tap in SoundTap.of(tap).format = nil },
            process: { tap, count, _, buffers, countOut, flagsOut in
                var range = CMTimeRange.invalid
                guard MTAudioProcessingTapGetSourceAudio(tap, count, buffers, flagsOut, &range, countOut) == noErr else { return }
                SoundTap.of(tap).hear(buffers, Int(countOut.pointee), range)
            })
    }

    private static func of(_ tap: MTAudioProcessingTap) -> SoundTap { Unmanaged<SoundTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue() }

    private func hear(_ buffers: UnsafeMutablePointer<AudioBufferList>, _ count: Int, _ range: CMTimeRange) {
        guard count > 0, let format, let sound = lock.withLock({ free.popLast() }) ?? AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), Int(sound.frameCapacity) >= count else { return }
        sound.frameLength = AVAudioFrameCount(count)
        let from = UnsafeMutableAudioBufferListPointer(buffers), to = UnsafeMutableAudioBufferListPointer(sound.mutableAudioBufferList)
        for index in 0..<min(from.count, to.count) {
            guard let source = from[index].mData, let target = to[index].mData else { continue }
            memcpy(target, source, Int(min(from[index].mDataByteSize, to[index].mDataByteSize)))
        }
        take(sound, from: range.start)
    }

    /// `start`: on the clock of the player.
    func take(_ sound: AVAudioPCMBuffer, from start: CMTime) {
        nonisolated(unsafe) let made = sound
        Self.queue.async { [self] in
            // After a leap what was read before it is not heard any more.
            if let last = waiting.last, abs(start.seconds - last.start.seconds - Double(last.sound.frameLength) / last.sound.format.sampleRate) > 0.05 { waiting = [] }
            waiting.append((made, start))
            if waiting.count > 40 { waiting.removeFirst() }
            give()
        }
    }

    /// The player reads ahead: its own time says when each piece will be heard.
    private func give() {
        let rate = timebase.map(CMTimebaseGetRate) ?? 1, speed = (0.1 ... 10).contains(rate) ? rate : 1
        guard rate != 0 else { return }
        for (sound, start) in waiting {
            let time = timebase.map { $0.convertTime(start, to: CMClock.hostTimeClock).seconds } ?? .nan
            mixer.add(sound, at: time.isFinite ? time : CACurrentMediaTime(), to: line, from: source, speed: speed)
            lock.withLock { if sound.format == format, free.count < 8 { free.append(sound) } }
        }
        waiting = []
    }

    private func prepare(_ most: Int, _ stream: UnsafePointer<AudioStreamBasicDescription>) {
        let count = stream.pointee.mChannelsPerFrame
        if count <= 2 { format = AVAudioFormat(streamDescription: stream) } else {
            // Without a layout no format is made for more than two. Most films
            // have six, in the order of AAC.
            let known = layout.flatMap { $0.channelCount == count ? $0 : nil }
            let own = known ?? AVAudioChannelLayout(layoutTag: count == 6 ? kAudioChannelLayoutTag_AAC_5_1 : kAudioChannelLayoutTag_DiscreteInOrder | count)
            format = own.flatMap { AVAudioFormat(streamDescription: stream, channelLayout: $0) }
        }
        let made = format.map { format in (0 ..< 4).compactMap { _ in AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(most)) } } ?? []
        lock.withLock { free = made }
    }
}
