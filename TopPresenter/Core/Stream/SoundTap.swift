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
    private let timebase: CMTimebase?
    private var format: AVAudioFormat?

    private init(_ mixer: SoundMixer, _ line: UUID, _ timebase: CMTimebase?) { (self.mixer, self.line, self.timebase) = (mixer, line, timebase) }

    /// Before it begins to play: the way of the sound is laid then.
    @MainActor
    static func attach(to item: AVPlayerItem, _ mixer: SoundMixer, as line: UUID) async {
        guard let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return }
        let own = SoundTap(mixer, line, item.timebase)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: Unmanaged.passRetained(own).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in Unmanaged<SoundTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release() },
            prepare: { tap, _, format in SoundTap.of(tap).format = AVAudioFormat(streamDescription: format) },
            unprepare: { tap in SoundTap.of(tap).format = nil },
            process: { tap, count, _, buffers, countOut, flagsOut in
                var range = CMTimeRange.invalid
                guard MTAudioProcessingTapGetSourceAudio(tap, count, buffers, flagsOut, &range, countOut) == noErr else { return }
                SoundTap.of(tap).hear(buffers, Int(countOut.pointee), range)
            })
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(nil, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap) == noErr, let tap else {
            return Unmanaged.passUnretained(own).release()
        }
        let settings = AVMutableAudioMixInputParameters(track: track)
        settings.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [settings]
        item.audioMix = mix
    }

    private static func of(_ tap: MTAudioProcessingTap) -> SoundTap { Unmanaged<SoundTap>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue() }

    private func hear(_ buffers: UnsafeMutablePointer<AudioBufferList>, _ count: Int, _ range: CMTimeRange) {
        guard count > 0, let format, let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return }
        sound.frameLength = AVAudioFrameCount(count)
        let from = UnsafeMutableAudioBufferListPointer(buffers), to = UnsafeMutableAudioBufferListPointer(sound.mutableAudioBufferList)
        for index in 0..<min(from.count, to.count) {
            guard let source = from[index].mData, let target = to[index].mData else { continue }
            memcpy(target, source, Int(min(from[index].mDataByteSize, to[index].mDataByteSize)))
        }
        // The player reads ahead: its own time says when this will be heard.
        let time = timebase.map { $0.convertTime(range.start, to: CMClock.hostTimeClock).seconds } ?? .nan
        mixer.add(sound, at: time.isFinite ? time : CACurrentMediaTime(), to: line)
    }
}
