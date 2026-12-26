//
//  SoundMixer.swift
//  TopPresenter
//
//  Puts the sound of several devices together into one, for the stream and the
//  recording. Every piece of sound comes with the time it was heard, and has
//  its place on one long line of samples: a device that starts late, stops or
//  runs a little fast does not push the others about.
//

import Accelerate
import AVFoundation

nonisolated final class SoundMixer: @unchecked Sendable {
    struct Setting: Equatable, Sendable {
        /// 1 leaves it as it is.
        var gain: Float = 1
        var isMuted = false
        /// Seconds. The picture of a camera comes later than the sound.
        var delay = 0.0
        var strip = StripSetting()
        /// -1 left, 1 right.
        var pan = 0.0
        /// Which two channels of the device; one and the same is heard on both
        /// sides.
        var channels: [Int]?
        /// Quieter while somebody speaks into one that leads.
        var yields = false
        var leads = false
        /// The middle is as loud as before.
        fileprivate var sides: (left: Float, right: Float) {
            let gain = isMuted ? 0 : gain
            return (gain * Float(min(1 - pan, 1)), gain * Float(min(1 + pan, 1)))
        }
    }

    /// 1 is the loudest there is.
    struct Level: Equatable, Sendable {
        var peak: Float = 0
        var mean: Float = 0
        /// Decibels the compressor holds back.
        var held = 0.0
        /// The gate is shut.
        var isGated = false
        static let silence = Level()
    }

    static let block = 1024
    let format: AVAudioFormat
    private let rate: Double
    private let lock = NSLock()
    private var lines: [UUID: Line] = [:]
    private let master: MasterChain
    /// What is heard on the headphones: nil nothing, none of them the mix.
    private var listened: Set<UUID>?
    /// How far those that yield are turned down now.
    private var yielding: Float = 1, spoken = 0

    init(rate: Int) {
        self.rate = Double(rate)
        master = MasterChain(rate: Double(rate))
        format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2)!
    }

    /// What comes from one place: three seconds of it, each sample where it
    /// belongs.
    private final class Source {
        static let seconds = 3
        var left: [Float], right: [Float]
        /// Where the next piece belongs if nothing was lost.
        var next: Int?
        /// Samples it is put after its place, because it came too late for that,
        /// and how many have come in time since.
        var behind = 0, inTime = 0
        var converter: AVAudioConverter?
        var mapped: [Int]?
        init(_ rate: Double) {
            left = [Float](repeating: 0, count: Int(rate) * Self.seconds)
            right = left
        }
    }

    /// One input, with one strip and one fader.
    private final class Line {
        var setting = Setting()
        /// A device is one; the app plays a video and a song at the same time,
        /// and neither may take the place of the other.
        var sources: [Int: Source] = [:]
        /// Up to here it was read.
        var read = 0
        var gain: (left: Float, right: Float) = (0, 0)
        var level = Level.silence
        let strip: ChannelStrip
        /// The block that is being mixed.
        var leftBlock = [Float](repeating: 0, count: SoundMixer.block), rightBlock = [Float](repeating: 0, count: SoundMixer.block)
        init(_ rate: Double) { strip = ChannelStrip(rate: rate) }
    }

    // MARK: - Which there are

    func set(_ setting: Setting, for id: UUID) {
        lock.withLock {
            let line = lines[id] ?? Line(rate)
            line.setting = setting
            line.strip.set(setting.strip)
            lines[id] = line
        }
    }

    func remove(_ id: UUID) { lock.withLock { lines[id] = nil } }

    /// How loud each was in the last block, before its fader: a microphone that
    /// is muted still shows that somebody speaks into it.
    func levels() -> [UUID: Level] { showing.withLock { shown.levels } }

    /// Of the whole mix.
    var masterSetting: MasterSetting {
        get { lock.withLock { master.setting } }
        set { lock.withLock { master.setting = newValue } }
    }

    struct Master: Equatable, Sendable {
        var loudness = Loudness()
        /// Decibels: what the limiter holds back, and what is added to keep the
        /// loudness.
        var held = 0.0
        var ride = 0.0
    }
    func masterState() -> Master { showing.withLock { shown.master } }
    /// The loudness since now.
    func measureAnew() { lock.withLock { master.meter.reset() } }

    /// The input whose sound is looked at, as it comes out of its strip.
    private var watched: UUID?, seen = [Float](repeating: 0, count: 2048)
    func watch(_ id: UUID?) {
        lock.withLock {
            guard watched != id else { return }
            (watched, seen) = (id, [Float](repeating: 0, count: 2048))
        }
    }
    /// Only one's own: the page of the next input is there before that of the
    /// last one has gone.
    func unwatch(_ id: UUID) { lock.withLock { if watched == id { watched = nil } } }
    func isWatched(_ id: UUID) -> Bool { lock.withLock { watched == id } }
    /// The last 2048 samples of it.
    func watchedSound() -> [Float] { showing.withLock { shown.seen } }

    /// What the pages read, as it was after the last block. Under a lock of its
    /// own, held for as long as it is copied: the other one is held while a block
    /// is computed, and thirty times a second the interface stood in line for it.
    private struct Shown { var levels: [UUID: Level] = [:], master = Master(), seen = [Float](repeating: 0, count: 2048) }
    private let showing = NSLock()
    private var shown = Shown()

    /// For the headphones: these inputs, before their faders; none: the mix.
    func listen(to ids: Set<UUID>?) { lock.withLock { listened = ids } }

    /// Seconds what comes out of `mix` is later than its block.
    var delay: Double { master.delay }

    // MARK: - In

    /// `time`: seconds on the clock of this Mac when its first sample was heard.
    /// `source`: which of those that share the line. `speed`: of a player; a
    /// second of a song at twice the speed is half a second of the stream.
    func add(_ sound: AVAudioPCMBuffer, at time: Double, to id: UUID, from source: Int = 0, speed: Double = 1) {
        let converter = lock.withLock { () -> AVAudioConverter?? in
            guard let line = lines[id] else { return nil }
            let from = line.sources[source] ?? Source(rate)
            line.sources[source] = from
            // The sound of one microphone on both sides, and of a desk with many
            // channels those that were chosen. A film has its channels by their
            // places, and speech in the middle one: they are folded together.
            let count = Int(sound.format.channelCount), folds = count > 2 && line.setting.channels == nil && Self.hasPlaces(sound.format)
            let chosen = folds ? [] : (line.setting.channels ?? [0, 1]).map { min($0, count - 1) }
            if sound.format == format, chosen == [0, 1] { return .some(nil) }
            if from.converter?.inputFormat != sound.format || from.mapped != chosen {
                from.converter = AVAudioConverter(from: sound.format, to: format)
                from.mapped = chosen
                if folds { from.converter?.downmix = true } else if count != 2 || chosen != [0, 1] { from.converter?.channelMap = chosen.map { NSNumber(value: $0) } }
            }
            return .some(from.converter)
        }
        guard let converter else { return }
        guard let ready = converter.map({ convert(sound, with: $0) }) ?? sound, let samples = ready.floatChannelData, ready.frameLength > 0 else { return }
        lock.withLock {
            guard let line = lines[id], let from = line.sources[source] else { return }
            place(samples, Int(ready.frameLength), speed, at: Int(((time + line.setting.delay) * rate).rounded()), from, on: line)
        }
    }

    /// Its channels are left, right, middle …, and not only numbered.
    private static func hasPlaces(_ format: AVAudioFormat) -> Bool {
        guard let tag = format.channelLayout?.layoutTag else { return false }
        return tag & 0xFFFF_0000 != kAudioChannelLayoutTag_DiscreteInOrder && tag & 0xFFFF_0000 != kAudioChannelLayoutTag_Unknown
    }

    private func convert(_ sound: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let room = AVAudioFrameCount(Double(sound.frameLength) * rate / sound.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return nil }
        nonisolated(unsafe) var given: AVAudioPCMBuffer? = sound
        var fault: NSError?
        converter.convert(to: out, error: &fault) { _, status in
            defer { given = nil }
            status.pointee = given == nil ? .noDataNow : .haveData
            return given
        }
        return fault == nil ? out : nil
    }

    /// What comes too late for its place is put where it can still be heard, and
    /// what follows it as much later. A Mac that is too busy gives the sound of a
    /// film a tenth of a second late, and does not make up for it: the stream had
    /// none of it until the film was over. After ten seconds in time it goes back:
    /// each way is heard as a cut.
    private func shift(of source: Source, _ start: Int, _ count: Int, on line: Line) -> Int {
        guard line.read > 0 else { return 0 }
        source.inTime = start >= line.read ? source.inTime + count : 0
        if Double(source.inTime) > 10 * rate { source.behind = 0 }
        let late = line.read - (start + source.behind)
        // More than all it holds is not late but from somewhere else.
        if late > 0, late < source.left.count { source.behind += late + Int(rate / 20) }
        return source.behind
    }

    private func place(_ samples: UnsafePointer<UnsafeMutablePointer<Float>>, _ count: Int, _ speed: Double, at start: Int, _ source: Source, on line: Line) {
        let size = source.left.count
        let start = start + shift(of: source, start, count, on: line)
        var begin = start, count = count
        // Two clocks are never quite alike. While they agree to a fiftieth of a
        // second the pieces follow each other without a gap, one sample longer
        // or shorter until they meet; further apart, something was lost.
        var stretch = 0
        if let next = source.next, abs(start - next) < Int(rate / 50) {
            begin = next
            if start - next > 8 { stretch = 1 } else if next - start > 8, count > 1 { stretch = -1 }
        }
        let made = (speed == 1 ? count : Int((Double(count) / speed).rounded())) + stretch
        defer { source.next = begin + made }
        // Neither too late to be heard, nor so far ahead that it would write over
        // what is still to be read.
        guard begin + made > line.read, begin + made <= line.read + size || line.read == 0 else { return }
        if line.read == 0 { line.read = begin }
        let step = made == count ? 1 : Float(count - 1) / Float(max(made - 1, 1))
        count = min(count, size)
        for index in 0..<min(made, size) {
            let position = Float(index) * step, low = min(Int(position), count - 1), high = min(low + 1, count - 1), part = position - Float(low)
            let place = (begin + index) %% size
            guard begin + index >= line.read else { continue }
            source.left[place] = samples[0][low] + (samples[0][high] - samples[0][low]) * part
            source.right[place] = samples[1][low] + (samples[1][high] - samples[1][low]) * part
        }
    }

    // MARK: - Out

    /// The block that was mixed last.
    private var last = 0

    /// The number of the block that begins at a time.
    func block(at time: Double) -> Int { Int((time * rate / Double(Self.block)).rounded(.down)) }
    func time(of block: Int) -> Double { Double(block * Self.block) / rate }

    struct Mixed {
        let sound: AVAudioPCMBuffer
        let level: Level
        /// For the headphones.
        let heard: AVAudioPCMBuffer?
    }

    /// Blocks nobody has time for any more. A Mac that mixes slower than the
    /// sound goes came later with every minute, and after five of them the
    /// viewers heard what they had seen two and a half minutes before.
    func missed(from block: Int, at now: Double) -> Range<Int> { time(of: block) < now - 0.5 ? block..<self.block(at: now) : block..<block }

    /// In the place of a block that was missed: with none there, a player puts
    /// what follows too early.
    func silence() -> Mixed? { buffer().map { Mixed(sound: $0, level: .silence, heard: nil) } }

    /// Everything that belongs to one block, put together. Blocks are taken in
    /// their order; what was read is gone.
    func mix(_ block: Int) -> Mixed? {
        guard let out = buffer(), let samples = out.floatChannelData else { return nil }
        let count = vDSP_Length(Self.block)
        return lock.withLock {
            let alone = listened.flatMap { $0.isEmpty ? nil : buffer() }
            for line in lines.values { take(block, from: line) }
            if block != last + 1 { master.forget() }
            last = block
            if let watched, let line = lines[watched] {
                seen.removeFirst(Self.block)
                seen.append(contentsOf: zip(line.leftBlock, line.rightBlock).lazy.map { ($0 + $1) / 2 })
            }
            // Speech has to be there for a tenth of a second: a cough does not
            // turn down the music. It comes back when it was quiet for a second.
            let isSpoken = lines.values.contains { $0.setting.leads && !$0.setting.isMuted && $0.setting.gain > 0 && !$0.level.isGated && $0.level.mean > 0.0126 }
            let second = Int(rate) / Self.block
            spoken = isSpoken ? (spoken >= 3 ? second : spoken + 1) : max(spoken - 1, 0)
            yielding = spoken >= 4 ? max(yielding * 0.85, 0.25) : min(yielding * 1.03, 1)
            for (id, line) in lines {
                if let alone, listened?.contains(id) == true, let into = alone.floatChannelData {
                    vDSP_vadd(line.leftBlock, 1, into[0], 1, into[0], 1, count)
                    vDSP_vadd(line.rightBlock, 1, into[1], 1, into[1], 1, count)
                }
                // The fader moves over the length of the block: in one step it
                // is heard as a click.
                var target = line.setting.sides
                let begin = line.gain
                if line.setting.yields { (target.left, target.right) = (target.left * yielding, target.right * yielding) }
                add(line.leftBlock, begin.left, target.left, to: samples[0])
                add(line.rightBlock, begin.right, target.right, to: samples[1])
                line.gain = target
            }
            master.run(samples[0], samples[1], Self.block)
            let level = Self.level(UnsafeBufferPointer(start: samples[0], count: Self.block), UnsafeBufferPointer(start: samples[1], count: Self.block))
            let now = Shown(levels: lines.mapValues(\.level), master: Master(loudness: master.meter.value, held: master.reduction, ride: master.ride), seen: seen)
            showing.withLock { shown = now }
            return Mixed(sound: out, level: level, heard: listened == nil ? nil : alone ?? out)
        }
    }

    private func buffer() -> AVAudioPCMBuffer? {
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.block)), let samples = out.floatChannelData else { return nil }
        out.frameLength = AVAudioFrameCount(Self.block)
        vDSP_vclr(samples[0], 1, vDSP_Length(Self.block))
        vDSP_vclr(samples[1], 1, vDSP_Length(Self.block))
        return out
    }

    /// One block out of a line, through its strip.
    private func take(_ block: Int, from line: Line) {
        let begin = block * Self.block
        vDSP.clear(&line.leftBlock)
        vDSP.clear(&line.rightBlock)
        for source in line.sources.values {
            // Nobody listened for a while: what was put there since is of then.
            if begin > line.read, line.read > 0 {
                for index in line.read ..< min(begin, line.read + source.left.count) {
                    let place = index %% source.left.count
                    (source.left[place], source.right[place]) = (0, 0)
                }
            }
            for index in max(line.read - begin, 0) ..< max(Self.block, line.read - begin) where index < Self.block {
                let place = (begin + index) %% source.left.count
                line.leftBlock[index] += source.left[place]
                line.rightBlock[index] += source.right[place]
                (source.left[place], source.right[place]) = (0, 0)
            }
        }
        line.read = max(line.read, begin + Self.block)
        line.leftBlock.withUnsafeMutableBufferPointer { left in
            line.rightBlock.withUnsafeMutableBufferPointer { right in line.strip.run(left.baseAddress!, right.baseAddress!, Self.block) }
        }
        line.level = Self.level(line.leftBlock, line.rightBlock)
        (line.level.held, line.level.isGated) = (line.strip.reduction, line.strip.isGated)
    }

    private func add(_ samples: [Float], _ from: Float, _ to: Float, to sum: UnsafeMutablePointer<Float>) {
        guard from != 0 || to != 0 else { return }
        var step = (to - from) / Float(Self.block), first = from
        vDSP_vrampmuladd(samples, 1, &first, &step, sum, 1, vDSP_Length(Self.block))
    }

    private static func level(_ left: some AccelerateBuffer<Float>, _ right: some AccelerateBuffer<Float>) -> Level {
        Level(peak: max(vDSP.maximumMagnitude(left), vDSP.maximumMagnitude(right)), mean: max(vDSP.rootMeanSquare(left), vDSP.rootMeanSquare(right)))
    }
}

nonisolated extension SoundMixer.Level {
    /// In decibels, -60 at the least.
    static func decibels(_ value: Float) -> Double { value > 0.001 ? Double(20 * log10(value)) : -60 }
}

/// Never negative.
infix operator %%: MultiplicationPrecedence
private nonisolated func %% (a: Int, b: Int) -> Int { let rest = a % b; return rest < 0 ? rest + b : rest }

/// Blocks of sound into AAC, once for everybody.
nonisolated final class SoundEncoder {
    enum Fault: LocalizedError {
        case unavailable
        var errorDescription: String? { String(localized: "This Mac cannot make the sound of the stream.", comment: "Error") }
    }

    private let converter: AVAudioConverter
    private let out: AVAudioFormat
    private let setup: Data
    /// What the recording needs to know about the packets.
    let description: CMFormatDescription
    private let rate: Double
    /// The encoder looks ahead: what comes out belongs to samples that went in
    /// this much earlier.
    private let ahead: Double
    /// When the block that is due begins.
    private var due: Double?

    init(_ format: SoundFormat, from source: AVAudioFormat) throws {
        var stream = AudioStreamBasicDescription(mSampleRate: Double(format.rate), mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0, mBytesPerPacket: 0,
                                                 mFramesPerPacket: UInt32(SoundMixer.block), mBytesPerFrame: 0, mChannelsPerFrame: UInt32(format.channels), mBitsPerChannel: 0, mReserved: 0)
        guard let out = AVAudioFormat(streamDescription: &stream), let converter = AVAudioConverter(from: source, to: out) else { throw Fault.unavailable }
        converter.bitRate = format.bits
        (self.converter, self.out, rate) = (converter, out, Double(format.rate))
        ahead = Double(converter.primeInfo.leadingFrames > 0 ? Int(converter.primeInfo.leadingFrames) : 2112) / Double(format.rate)
        // AAC-LC: five bits for the kind, four for the rate, four for the
        // channels.
        let rates = [96_000, 88_200, 64_000, 48_000, 44_100, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8000]
        guard let index = rates.firstIndex(of: format.rate) else { throw Fault.unavailable }
        let bits = UInt16(2) << 11 | UInt16(index) << 7 | UInt16(format.channels) << 3
        setup = Data([UInt8(bits >> 8), UInt8(bits & 0xFF)])
        var description: CMFormatDescription?
        let cookie = converter.magicCookie ?? Data()
        _ = cookie.withUnsafeBytes { bytes in
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &stream, layoutSize: 0, layout: nil, magicCookieSize: bytes.count, magicCookie: bytes.baseAddress,
                                           extensions: nil, formatDescriptionOut: &description)
        }
        guard let description else { throw Fault.unavailable }
        self.description = description
    }

    /// `time`: of the first sample of the block.
    func encode(_ block: AVAudioPCMBuffer, at time: Double) -> [(CMSampleBuffer, StreamPacket)] {
        // Nobody took it for a while: what it still holds belongs to back then.
        if let due, abs(time - due) > 0.5 * Double(SoundMixer.block) / rate { converter.reset() }
        due = time + Double(block.frameLength) / rate
        let into = AVAudioCompressedBuffer(format: out, packetCapacity: 4, maximumPacketSize: converter.maximumOutputPacketSize)
        nonisolated(unsafe) var given: AVAudioPCMBuffer? = block
        var fault: NSError?
        converter.convert(to: into, error: &fault) { _, status in
            defer { given = nil }
            status.pointee = given == nil ? .noDataNow : .haveData
            return given
        }
        guard fault == nil, let packets = into.packetDescriptions else { return [] }
        return (0..<Int(into.packetCount)).compactMap { index in
            let packet = packets[index], time = time - ahead + Double(index * SoundMixer.block) / rate
            let data = Data(bytes: into.data + Int(packet.mStartOffset), count: Int(packet.mDataByteSize))
            guard let sample = sample(data, at: time) else { return nil }
            return (sample, .sound(data, setup: setup, time: time))
        }
    }

    private func sample(_ data: Data, at time: Double) -> CMSampleBuffer? {
        guard let block = try? CMBlockBuffer(length: data.count), (try? data.withUnsafeBytes { try block.replaceDataBytes(with: $0) }) != nil else { return nil }
        var sample: CMSampleBuffer?
        var packet = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(data.count))
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: 1,
                                                             presentationTimeStamp: CMTime(seconds: time, preferredTimescale: CMTimeScale(rate)), packetDescriptions: &packet, sampleBufferOut: &sample)
        return sample
    }
}
