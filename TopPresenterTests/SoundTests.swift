//
//  SoundTests.swift
//  TopPresenterTests
//
//  What the sound chain does to tones whose result can be worked out.
//

import AVFoundation
import Foundation
import Testing
@testable import TopPresenter

@MainActor
@Suite("Sound")
struct SoundTests {
    private static let rate = 44_100.0

    private func tone(_ frequency: Double, _ height: Double, _ seconds: Double) -> [Float] {
        (0 ..< Int(Self.rate * seconds)).map { Float(height * sin(2 * .pi * frequency * Double($0) / Self.rate)) }
    }
    private func decibels(_ part: ArraySlice<Float>) -> Double {
        let mean = part.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(part.count)
        return mean > 0 ? 10 * log10(mean) : -200
    }

    /// In blocks, as the mixer does it.
    private func run(_ sound: [Float], _ step: (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>, Int) -> Void) -> [Float] {
        var left = sound, right = sound, place = 0
        while place + SoundMixer.block <= left.count {
            left.withUnsafeMutableBufferPointer { one in
                right.withUnsafeMutableBufferPointer { other in step(one.baseAddress! + place, other.baseAddress! + place, SoundMixer.block) }
            }
            place += SoundMixer.block
        }
        return Array(left.prefix(place))
    }

    /// What stands beside the mix in words. A pause is no fault.
    @Test func theLoudnessIsSaidInWords() {
        func verdict(_ short: Double, _ whole: Double) -> Loudness.Verdict { Loudness(short: short, lately: whole).verdict(-14) }
        #expect(verdict(Loudness.silence, Loudness.silence) == .silent && verdict(Loudness.silence, -14) == .silent)
        #expect(verdict(-40, -14) == .good && verdict(-14, -16.9) == .good && verdict(-14, -11.1) == .good)
        #expect(verdict(-14, -18) == .low && verdict(-14, -10) == .high)
    }

    /// Two minutes too quiet, then as it should be: half a minute later nobody is
    /// told to turn it up.
    @Test func theWordsFollowTheHand() {
        let rate = 8000.0, meter = LoudnessMeter(rate: rate)
        func hear(_ height: Double, _ seconds: Double) {
            let sound = (0 ..< Int(rate * seconds)).map { Float(height * sin(2 * .pi * 1000 * Double($0) / rate)) }
            sound.withUnsafeBufferPointer { meter.hear($0.baseAddress!, $0.baseAddress!, sound.count, peak: -20) }
        }
        hear(0.05, 120)
        #expect(meter.value.verdict(-14) == .low)
        hear(0.2, 31)
        #expect(meter.value.verdict(-14) == .good && meter.value.whole < -17, "the average of all is still low")
        // A pause is not heard as quiet.
        hear(0, 20)
        #expect(meter.value.verdict(-14) == .silent)
        hear(0.2, 4)
        #expect(meter.value.verdict(-14) == .good)
    }

    /// The fader of the mix goes as far as those of the inputs, and is off there.
    @Test func theMixAllTheWayDownIsOff() {
        #expect(MasterSetting.least == SoundInput.gains.lowerBound)
        #expect(MasterSetting(gain: MasterSetting.least).factor == 0 && MasterSetting().factor == 1)
        let chain = MasterChain(rate: Self.rate)
        chain.setting = MasterSetting(gain: MasterSetting.least, keepsLoudness: false)
        let out = run(tone(1000, 0.5, 1)) { chain.run($0, $1, $2) }
        #expect(out.suffix(10_000).allSatisfy { $0 == 0 })
    }

    /// The name of a ready-made setting stays when only the level of the room was
    /// set, and goes with anything else.
    @Test func anInputSaysWhatItIsMadeFor() {
        for start in StripStart.allCases {
            var strip = start.setting
            #expect(StripStart.allCases.filter { $0.fits(strip) } == [start])
            strip.trim = 12
            #expect(start.fits(strip))
            strip.bands[1].gain += 1
            #expect(!start.fits(strip))
        }
    }

    /// How much louder a tone comes out of a strip, once it has settled.
    private func gain(_ setting: StripSetting, _ frequency: Double, _ height: Double = 0.1) -> Double {
        let strip = ChannelStrip(rate: Self.rate), sound = tone(frequency, height, 1.5)
        strip.set(setting)
        let out = run(sound) { strip.run($0, $1, $2) }
        return decibels(out.suffix(22_050)) - decibels(sound.prefix(out.count).suffix(22_050))
    }

    // MARK: - A strip

    @Test func theLowCutTakesTheRumbleAndLeavesTheVoice() {
        var setting = StripSetting()
        #expect(setting.isPlain && abs(gain(setting, 1000)) < 0.05)
        setting.lowCut = .init(isOn: true, frequency: 100)
        #expect(gain(setting, 50) < -20 && abs(gain(setting, 100) + 3) < 0.5 && abs(gain(setting, 1000)) < 0.1)
    }

    /// The curve on the page is the one that is heard.
    @Test(arguments: [60.0, 1000, 4000, 16_000]) func theEqualizerDoesWhatItsCurveShows(_ frequency: Double) {
        var setting = StripSetting()
        setting.bands[1] = .init(frequency: 1000, gain: 6, width: 1)
        setting.bands[3].gain = -6
        let drawn = setting.bands.reduce(0) { $0 + Biquad.Shape.of($1, rate: Self.rate).decibels(at: frequency, rate: Self.rate) }
        #expect(abs(gain(setting, frequency) - drawn) < 0.2)
        setting.hasEqualizer = false
        #expect(abs(gain(setting, frequency)) < 0.05)
    }

    @Test func theCompressorHoldsBackOnlyWhatIsLoud() {
        var setting = StripSetting()
        setting.compressor = .init(isOn: true, threshold: -20, ratio: 4, attack: 0.005, release: 0.1, makeUp: 0)
        #expect((-16 ... -12).contains(gain(setting, 1000, 1)) && abs(gain(setting, 1000, 0.05)) < 0.5)
    }

    @Test func theGateTurnsTheRoomDownAndNotTheVoice() {
        var setting = StripSetting()
        setting.gate = .init(isOn: true, threshold: -40, range: 20, release: 0.1)
        #expect(abs(gain(setting, 500, 0.001) + 20) < 1 && abs(gain(setting, 500, 0.1)) < 0.5)
    }

    @Test func theSoftenerTakesSharpSoundsOnly() {
        var setting = StripSetting()
        setting.softener = .init(isOn: true, frequency: 6000, threshold: -30)
        #expect(gain(setting, 9000, 0.5) < -5 && abs(gain(setting, 1000, 0.5)) < 0.5 && abs(gain(setting, 9000, 0.02)) < 0.5)
    }

    @Test(arguments: StripStart.allCases) func aReadyMadeSettingStaysWithinItsDials(_ start: StripStart) {
        let setting = start.setting
        #expect(StripSetting.lowCuts.contains(setting.lowCut.frequency) && StripSetting.gates.contains(setting.gate.threshold) && StripSetting.ratios.contains(setting.compressor.ratio))
        #expect(StripSetting.thresholds.contains(setting.compressor.threshold) && StripSetting.makeUps.contains(setting.compressor.makeUp))
        #expect(setting.bands.count == StripSetting.flat.count && setting.bands.allSatisfy { StripSetting.gains.contains($0.gain) && StripSetting.frequencies.contains($0.frequency) && StripSetting.widths.contains($0.width) })
    }

    /// A switch is heard as a click when the sound jumps from one sample to the
    /// next.
    @Test func aSwitchUnderSoundDoesNotClick() {
        let strip = ChannelStrip(rate: Self.rate), sound = tone(100, 0.2, 1)
        var loud = StripStart.speech.setting, blocks = 0
        loud.gate.isOn = false
        loud.bands[0].gain = 12
        let out = run(sound) {
            strip.set((20 ..< 30).contains(blocks) ? loud : StripSetting())
            strip.run($0, $1, $2)
            blocks += 1
        }
        let jumps = zip(out.dropFirst(), out).map { abs($0 - $1) }, most = jumps.max()!
        // The steepest a tone of this height is by itself, four times as loud.
        #expect(most < Float(0.2 * 4 * 2 * .pi * 100 / Self.rate), "a jump of \(most)")
        #expect(abs(decibels(out.suffix(8820)) - decibels(sound.prefix(out.count).suffix(8820))) < 0.1, "off again it leaves nothing behind")
    }

    // MARK: - All of it

    /// EBU Tech 3341: a tone of -23 dBFS on both sides is -23 LUFS.
    @Test func theLoudnessIsThatOfTheStandard() {
        let chain = MasterChain(rate: Self.rate)
        chain.setting.keepsLoudness = false
        _ = run(tone(997, pow(10, -23.0 / 20), 6)) { chain.run($0, $1, $2) }
        #expect(abs(chain.meter.value.whole + 23) < 0.2 && abs(chain.meter.value.short + 23) < 0.2 && abs(chain.meter.value.now + 23) < 0.2)
    }

    @Test func nothingGoesOverTheCeiling() {
        let chain = MasterChain(rate: Self.rate)
        chain.setting.keepsLoudness = false
        var sound = tone(997, 2, 1)
        for place in 20_000 ..< 20_400 { sound[place] = Float(3 * sin(Double(place) * 0.9)) }
        sound[30_000] = 4
        let out = run(sound) { chain.run($0, $1, $2) }
        #expect(out.map(abs).max()! <= Float(pow(10, -1.0 / 20)) && chain.meter.value.whole > -10, "held, and not silenced")
    }

    @Test func aQuietServiceIsRaisedSlowlyToItsLoudness() {
        let chain = MasterChain(rate: Self.rate)
        chain.setting.target = -16
        var early = 0.0, blocks = 0
        _ = run(tone(997, pow(10, -24.0 / 20), 30)) {
            chain.run($0, $1, $2)
            blocks += 1
            if blocks == 43 { early = chain.ride }
        }
        #expect(early < 3 && abs(chain.meter.value.short + 16) < 1)
    }

    /// Evened out, the fader did nothing after a few seconds.
    @Test func theFaderCountsAlsoWhileTheLoudnessIsKept() {
        let chain = MasterChain(rate: Self.rate)
        (chain.setting.target, chain.setting.gain) = (-20, -6)
        let out = run(tone(997, pow(10, -20.0 / 20), 20)) { chain.run($0, $1, $2) }
        #expect(abs(chain.ride) < 1 && abs(decibels(out.suffix(44_100)) + 23 + 6) < 1)
    }

    private func buffer(_ sound: [Float], _ format: AVAudioFormat, on sides: Set<Int>? = nil) throws -> AVAudioPCMBuffer {
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sound.count)))
        buffer.frameLength = AVAudioFrameCount(sound.count)
        for side in 0 ..< Int(format.channelCount) { for (place, value) in sound.enumerated() { buffer.floatChannelData![side][place] = sides?.contains(side) == false ? 0 : value } }
        return buffer
    }

    /// Pieces of 1024 samples of what two players play, each at its speed.
    private func played(_ all: [(sound: [Float], speed: Double)]) throws -> [Float] {
        let mixer = SoundMixer(rate: 44_100), id = UUID(), first = mixer.block(at: 100)
        mixer.masterSetting.keepsLoudness = false
        mixer.set(.init(), for: id)
        var out: [Float] = [], given = [Int](repeating: 0, count: all.count)
        for step in 0 ..< 60 {
            for (index, one) in all.enumerated() {
                // As much as is heard until the end of the next block.
                while Double(given[index]) / one.speed < Double((step + 2) * SoundMixer.block), given[index] + SoundMixer.block <= one.sound.count {
                    let piece = Array(one.sound[given[index] ..< given[index] + SoundMixer.block])
                    mixer.add(try buffer(piece, mixer.format), at: mixer.time(of: first) + Double(given[index]) / one.speed / Self.rate, to: id, from: index, speed: one.speed)
                    given[index] += SoundMixer.block
                }
            }
            let mixed = try #require(mixer.mix(first + step)).sound
            out += UnsafeBufferPointer(start: mixed.floatChannelData![0], count: SoundMixer.block)
        }
        return Array(out.dropFirst(4 * SoundMixer.block))
    }

    /// A Mac that mixed slower than the sound goes fell behind by more and more:
    /// the sound of the stream stood at 138 seconds, its pictures at 290.
    @Test func whatWasNotMixedInTimeIsSilent() throws {
        let mixer = SoundMixer(rate: 44_100), id = UUID(), first = mixer.block(at: 100)
        mixer.set(.init(), for: id)
        #expect(mixer.missed(from: first, at: mixer.time(of: first) + 0.4).isEmpty, "a moment is made up for")
        let missed = mixer.missed(from: first, at: mixer.time(of: first) + 3)
        #expect(missed.lowerBound == first)
        #expect(mixer.missed(from: missed.upperBound, at: mixer.time(of: first) + 3).isEmpty)
        // For the encoder nothing is missing: the times of the sound stay in a row.
        let format = SoundFormat(), voice = try SoundEncoder(format, from: mixer.format)
        var times: [Double] = []
        for block in first ..< missed.upperBound + 4 {
            let sound = missed.contains(block) ? mixer.silence() : mixer.mix(block)
            for case (_, .sound(_, _, let time)) in voice.encode(try #require(sound).sound, at: mixer.time(of: block)) { times.append(time) }
        }
        #expect(times.count >= missed.count)
        #expect(zip(times, times.dropFirst()).allSatisfy { abs($1 - $0 - Double(SoundMixer.block) / 44_100) < 0.0001 })
    }

    /// The encoder rests while nobody takes the sound, and holds back a moment
    /// of what it was given last: that is not heard in the next stream.
    @Test func aStreamBeginsWithoutTheEndOfTheOneBefore() throws {
        let mixer = SoundMixer(rate: 44_100), first = mixer.block(at: 100), sound = tone(500, 0.5, 10)
        func packets(_ voice: SoundEncoder) throws -> [Data] {
            try (0 ..< 8).flatMap { step in
                voice.encode(try #require(mixer.silence()).sound, at: mixer.time(of: first + 500 + step)).compactMap { if case .sound(let data, _, _) = $0.1 { data } else { nil } }
            }
        }
        let used = try SoundEncoder(SoundFormat(), from: mixer.format)
        for step in 0 ..< 10 {
            let piece = Array(sound[step * SoundMixer.block ..< (step + 1) * SoundMixer.block])
            _ = used.encode(try buffer(piece, mixer.format), at: mixer.time(of: first + step))
        }
        let after = try packets(used), fresh = try packets(SoundEncoder(SoundFormat(), from: mixer.format))
        #expect(!fresh.isEmpty && after == fresh)
    }

    /// What came after its time was thrown away, and a film that had fallen
    /// behind once was not heard on the stream any more.
    @Test func whatComesTooLateIsHeardLate() throws {
        let mixer = SoundMixer(rate: 44_100), id = UUID(), first = mixer.block(at: 100), sound = tone(500, 0.1, 18)
        mixer.masterSetting.keepsLoudness = false
        mixer.set(.init(), for: id)
        var out: [Float] = [], given = 0
        for step in 0 ..< 640 {
            // One block ahead, then twenty late, then one ahead again.
            let last = (60 ..< 140).contains(step) ? step - 20 : step + 1
            while given <= last {
                let piece = Array(sound[given * SoundMixer.block ..< (given + 1) * SoundMixer.block])
                mixer.add(try buffer(piece, mixer.format), at: mixer.time(of: first + given), to: id)
                given += 1
            }
            let mixed = try #require(mixer.mix(first + step)).sound
            out += UnsafeBufferPointer(start: mixed.floatChannelData![0], count: SoundMixer.block)
        }
        func part(_ blocks: Range<Int>) -> [Float] { Array(out[blocks.lowerBound * SoundMixer.block ..< blocks.upperBound * SoundMixer.block]) }
        #expect(abs(strength(500, part(10 ..< 55)) + 20) < 0.3, "in time")
        #expect(decibels(part(64 ..< 78)[...]) < -60, "nothing came")
        #expect(abs(strength(500, part(90 ..< 138)) + 20) < 0.3, "late, and without a hole")
        #expect(abs(strength(500, part(590 ..< 638)) + 20) < 0.3, "in time again")
        // Where the tone stands says how late it is: at its own place again.
        let own = Array(sound[600 * SoundMixer.block ..< 638 * SoundMixer.block]), heard = part(600 ..< 638), shift = Int(mixer.delay * Self.rate)
        #expect(zip(heard.dropFirst(shift), own).allSatisfy { abs($0 - $1) < 0.02 })
    }

    /// What the player reads before it plays was all put at the same place, and
    /// the first tenths of a second of a film were a mixture.
    @Test func theBeginningOfAFilmIsHeardWhole() async throws {
        let mixer = SoundMixer(rate: 44_100), id = UUID(), sound = tone(500, 0.1, 2), clock = try CMTimebase(sourceClock: .hostTimeClock)
        mixer.masterSetting.keepsLoudness = false
        mixer.set(.init(), for: id)
        let tap = SoundTap(mixer, id, 1, clock, nil)
        func give(_ pieces: Range<Int>) throws {
            for piece in pieces { tap.take(try buffer(Array(sound[piece * SoundMixer.block ..< (piece + 1) * SoundMixer.block]), mixer.format), from: CMTime(value: Int64(piece * SoundMixer.block), timescale: 44_100)) }
        }
        try give(0 ..< 20)
        // From elsewhere, before a leap to the beginning.
        try give(60 ..< 64)
        try give(0 ..< 20)
        try await Task.sleep(for: .milliseconds(50))
        let begin = CACurrentMediaTime() + 1
        try clock.setRateAndAnchorTime(rate: 1, anchorTime: .zero, referenceTime: CMTime(seconds: begin, preferredTimescale: 1_000_000_000))
        try await Task.sleep(for: .milliseconds(50))
        try give(20 ..< 60)
        try await Task.sleep(for: .milliseconds(50))
        let first = mixer.block(at: begin) + 1
        var out: [Float] = []
        for step in 0 ..< 50 {
            // Kept while it is read: its memory goes with it.
            let mixed = try #require(mixer.mix(first + step))
            withExtendedLifetime(mixed) { out += UnsafeBufferPointer(start: mixed.sound.floatChannelData![0], count: SoundMixer.block) }
        }
        #expect(abs(strength(500, Array(out[2 * SoundMixer.block ..< 18 * SoundMixer.block])) + 20) < 0.3, "what was read before it played")
        #expect(abs(strength(500, Array(out[2 * SoundMixer.block ..< 48 * SoundMixer.block])) + 20) < 0.3, "and what follows")
    }

    /// The page was left while a song went on. Minutes later its last seconds
    /// were at the beginning of a recording.
    @Test func whatNobodyHeardIsGone() throws {
        let mixer = SoundMixer(rate: 44_100), id = UUID(), first = mixer.block(at: 100), sound = tone(500, 0.3, 4)
        mixer.set(.init(), for: id)
        func give(_ blocks: Range<Int>) throws {
            for block in blocks { mixer.add(try buffer(Array(sound[block * SoundMixer.block ..< (block + 1) * SoundMixer.block]), mixer.format), at: mixer.time(of: first + block), to: id) }
        }
        try give(0 ..< 4)
        for step in 0 ..< 4 { _ = mixer.mix(first + step) }
        try give(4 ..< 120)
        let later = first + 5000
        #expect((0 ..< 140).allSatisfy { (mixer.mix(later + $0)?.level.peak ?? 1) < 0.001 })
    }

    /// How much of a tone is in a sound, in decibels.
    private func strength(_ frequency: Double, _ sound: [Float]) -> Double {
        var one = 0.0, two = 0.0
        for (index, value) in sound.enumerated() {
            let angle = 2 * Double.pi * frequency * Double(index) / Self.rate
            (one, two) = (one + Double(value) * cos(angle), two + Double(value) * sin(angle))
        }
        return 20 * log10(max(2 * hypot(one, two) / Double(sound.count), 1e-9))
    }

    /// A video that is turned down in the hall cut holes into the song.
    @Test func aVideoAndASongAreHeardTogether() throws {
        let out = try played([(tone(500, 0.1, 3), 1), (tone(2000, 0.1, 3), 1)])
        #expect(abs(strength(500, out) + 20) < 0.3 && abs(strength(2000, out) + 20) < 0.3)
    }

    @Test(arguments: [0.75, 1.25]) func aSongAtAnotherSpeedHasNoHoles(_ speed: Double) throws {
        let out = try played([(tone(200, 0.1, 3), speed)])
        #expect(abs(strength(200 * speed, out) + 20) < 0.3, "all of it is there, a little higher or lower")
        #expect(abs(decibels(out[...]) + 23) < 0.3, "and nothing besides")
    }

    /// Speech of a film is in its middle channel, which is neither left nor right.
    @Test func theMiddleOfAFilmIsHeard() throws {
        let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_AAC_5_1)), film = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channelLayout: layout)
        let mixer = SoundMixer(rate: 44_100), id = UUID(), first = mixer.block(at: 100)
        mixer.set(.init(), for: id)
        for step in 0 ..< 8 {
            // C L R Ls Rs LFE
            mixer.add(try buffer(tone(1000, 0.2, 0.05).prefix(SoundMixer.block).map { $0 }, film, on: [0]), at: mixer.time(of: first + step), to: id)
            _ = mixer.mix(first + step)
        }
        #expect(try #require(mixer.levels()[id]).mean > 0.03)
    }

    @Test func aFaderThatIsDownTurnsNothingDown() throws {
        let mixer = SoundMixer(rate: 44_100), voice = UUID(), music = UUID(), first = mixer.block(at: 100)
        mixer.masterSetting.keepsLoudness = false
        mixer.set(.init(gain: 0, leads: true), for: voice)
        mixer.set(.init(yields: true), for: music)
        var heard: [Float] = []
        for step in 0 ..< 60 {
            for id in [voice, music] { mixer.add(try buffer(Array(tone(500, 0.2, 0.05).prefix(SoundMixer.block)), mixer.format), at: mixer.time(of: first + step), to: id) }
            heard.append(try #require(mixer.mix(first + step)).level.mean)
        }
        #expect(heard[55] > heard[5] * 0.95)
    }

    /// Through a real player, whose own thread asks for the sound: the calls it
    /// makes were tied to the main one, and the app ended with the first film.
    @Test(arguments: [2, 6]) func whatAPlayerPlaysReachesTheMixer(channels: Int) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: file) }
        let layout = try #require(AVAudioChannelLayout(layoutTag: channels == 2 ? kAudioChannelLayoutTag_Stereo : kAudioChannelLayoutTag_AAC_5_1))
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.rate, interleaved: false, channelLayout: layout)
        let samples = tone(440, 0.3, 8), sound = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
        sound.frameLength = sound.frameCapacity
        for channel in 0 ..< channels { samples.withUnsafeBufferPointer { sound.floatChannelData![channel].update(from: $0.baseAddress!, count: samples.count) } }
        do { try AVAudioFile(forWriting: file, settings: format.settings).write(from: sound) }

        let mixer = SoundMixer(rate: 44_100), line = UUID(), item = AVPlayerItem(url: file), player = AVPlayer(playerItem: item)
        mixer.set(.init(), for: line)
        await SoundTap.attach(to: item, mixer, as: line, from: 1)
        #expect(item.audioMix != nil)
        // The tap hears it before the player makes it quiet.
        player.volume = 0
        player.play()
        defer { player.pause() }
        var loudest: Float = 0, next = mixer.block(at: CACurrentMediaTime())
        for _ in 0 ..< 400 where loudest < 0.05 {
            try await Task.sleep(for: .milliseconds(20))
            while next < mixer.block(at: CACurrentMediaTime()) { loudest = max(loudest, mixer.mix(next)?.level.peak ?? 0); next += 1 }
        }
        #expect(loudest > 0.05)
    }

    /// It stopped at its end and was started anew. macOS had let go of the sound
    /// by then, and beside a camera it took half a second to have it back.
    @Test func whatIsRepeatedDoesNotStop() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).caf")
        defer { try? FileManager.default.removeItem(at: file) }
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        let samples = tone(440, 0.3, 1), sound = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
        sound.frameLength = sound.frameCapacity
        samples.withUnsafeBufferPointer { sound.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        do { try AVAudioFile(forWriting: file, settings: format.settings).write(from: sound) }

        let video = VideoPlayerService()
        video.toggleMute()
        video.isLooping = true
        video.loadVideo(url: file)
        video.play()
        defer { video.stop() }
        let player = try #require(video.player)
        for _ in 0 ..< 400 where !(player.currentTime().seconds >= 0.2) { try await Task.sleep(for: .milliseconds(10)) }
        // By the clock of the film: this thread can be late.
        let clock = try #require(player.currentItem?.timebase), from = (CACurrentMediaTime(), clock.time.seconds)
        var rounds = 0, stops = 0, last = 0.0
        for _ in 0 ..< 800 where rounds < 3 {
            try await Task.sleep(for: .milliseconds(10))
            if video.currentTime < last - 0.3 { rounds += 1 }
            if player.rate == 0 { stops += 1 }
            last = video.currentTime
        }
        let to = (CACurrentMediaTime(), clock.time.seconds)
        #expect(rounds == 3)
        #expect(stops == 0)
        #expect(abs((to.0 - from.0) - (to.1 - from.1)) < 0.1, "a tenth of a second was lost at the start of every round")
        video.isLooping = false
        for _ in 0 ..< 400 where video.isPlaying { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!video.isPlaying, "and ends when it is not to be repeated any more")
    }

    @Test func theSpectrumOfTheNextInputStays() {
        let mixer = SoundMixer(rate: 44_100), one = UUID(), two = UUID()
        mixer.set(.init(), for: two)
        mixer.watch(one)
        mixer.watch(two)
        mixer.unwatch(one)
        #expect(mixer.isWatched(two))
        mixer.unwatch(two)
        #expect(!mixer.isWatched(two))
    }

    @Test func musicGoesDownWhileSomebodySpeaks() throws {
        let mixer = SoundMixer(rate: 44_100), voice = UUID(), music = UUID()
        mixer.masterSetting.keepsLoudness = false
        // So quiet that only the music is measured in the sum.
        mixer.set(.init(gain: 0.0001, leads: true), for: voice)
        mixer.set(.init(yields: true), for: music)
        let song = tone(3000, 0.2, 0.05).prefix(SoundMixer.block), speech = tone(300, 0.2, 0.05).prefix(SoundMixer.block), pause = ArraySlice([Float](repeating: 0, count: SoundMixer.block))
        let first = mixer.block(at: 100)
        var heard: [Int: Double] = [:]
        for step in 0 ..< 200 {
            let time = mixer.time(of: first + step)
            mixer.add(try buffer(Array(song), mixer.format), at: time, to: music)
            mixer.add(try buffer(Array((61 ..< 100).contains(step) ? speech : pause), mixer.format), at: time, to: voice)
            heard[step] = 20 * log10(Double(try #require(mixer.mix(first + step)).level.mean))
        }
        let before = try #require(heard[58]), during = try #require(heard[95]), after = try #require(heard[190])
        #expect(during < before - 6 && abs(after - before) < 1)
    }

    // MARK: - The desk

    /// The headphones of last Sunday are not there: nothing is played on the
    /// loudspeakers in place of them, and it goes on once they are back.
    @Test func headphonesThatAreNotThereAreWaitedFor() {
        let desk = SoundDesk(defaults: makeTestDefaults())
        desk.outputsChanged([SoundOutput(id: "usb", name: "Căști")])
        desk.output = "usb"
        desk.isListening = true
        desk.outputsChanged([])
        desk.monitorStopped()
        #expect(desk.isListening && desk.isWaiting && desk.outputName == "Căști")
        desk.outputsChanged([SoundOutput(id: "usb", name: "Căști")])
        #expect(desk.isListening && !desk.isWaiting)
        desk.output = nil
        desk.monitorStopped()
        #expect(!desk.isListening, "macOS plays on something else now")
    }

    @Test func aVoiceDoesNotTurnItselfDown() throws {
        let desk = SoundDesk(defaults: makeTestDefaults()), id = try #require(desk.add(CaptureDevice(id: "usb", name: "Mixer")))
        desk.change(id) { $0.yields = true }
        desk.apply(.speech, to: id)
        #expect(desk[id]?.leads == true && desk[id]?.yields == false)
    }

    @Test func whatIsSetAtTheDeskIsThereTheNextTime() throws {
        let store = makeTestDefaults(), desk = SoundDesk(defaults: store)
        let id = try #require(desk.add(CaptureDevice(id: "usb", name: "Mixer")))
        desk.apply(.speech, to: id)
        desk.change(id) { ($0.gain, $0.channels, $0.delay, $0.leads) = (-3, [4, 5], 0.12, true) }
        desk.keepRecipe(of: id, named: "Predicator")
        desk.master.target = -16
        let again = SoundDesk(defaults: store)
        #expect(again.inputs == desk.inputs && again.master == desk.master && again.recipes == desk.recipes)
        #expect(again[id]?.strip == StripStart.speech.setting && again.recipes.map(\.name) == ["Predicator"])
        again.change(id) { $0.strip = StripSetting() }
        again.apply(again.recipes[0], to: id)
        #expect(again[id]?.strip == StripStart.speech.setting)
    }
}
