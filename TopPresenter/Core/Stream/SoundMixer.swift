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
        fileprivate var target: Float { isMuted ? 0 : gain }
    }

    /// 1 is the loudest there is.
    struct Level: Equatable, Sendable {
        var peak: Float = 0
        var mean: Float = 0
        static let silence = Level()
    }

    static let block = 1024
    let format: AVAudioFormat
    private let rate: Double
    private let lock = NSLock()
    private var lines: [UUID: Line] = [:]
    private var hold: Float = 1

    init(rate: Int) {
        self.rate = Double(rate)
        format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2)!
    }

    /// One input: three seconds of it, each sample at its place.
    private final class Line {
        static let seconds = 3
        var setting = Setting()
        var left: [Float], right: [Float]
        /// Where the next piece belongs if nothing was lost.
        var next: Int?
        /// Up to here it was read.
        var read = 0
        var gain: Float = 0
        var level = Level.silence
        var converter: AVAudioConverter?
        init(_ rate: Double) {
            left = [Float](repeating: 0, count: Int(rate) * Self.seconds)
            right = left
        }
    }

    // MARK: - Which there are

    func set(_ setting: Setting, for id: UUID) {
        lock.withLock {
            let line = lines[id] ?? Line(rate)
            line.setting = setting
            lines[id] = line
        }
    }

    func remove(_ id: UUID) { lock.withLock { lines[id] = nil } }

    /// How loud each was in the last block, before its fader: a microphone that
    /// is muted still shows that somebody speaks into it.
    func levels() -> [UUID: Level] { lock.withLock { lines.mapValues(\.level) } }

    // MARK: - In

    /// `time`: seconds on the clock of this Mac when its first sample was heard.
    func add(_ sound: AVAudioPCMBuffer, at time: Double, to id: UUID) {
        let converter = lock.withLock { () -> AVAudioConverter?? in
            guard let line = lines[id] else { return nil }
            if sound.format == format { return .some(nil) }
            if line.converter?.inputFormat != sound.format {
                line.converter = AVAudioConverter(from: sound.format, to: format)
                // The sound of one microphone on both sides, and of a desk with
                // many channels the first two.
                if sound.format.channelCount == 1 { line.converter?.channelMap = [0, 0] }
                else if sound.format.channelCount > 2 { line.converter?.channelMap = [0, 1] }
            }
            return .some(line.converter)
        }
        guard let converter else { return }
        guard let ready = converter.map({ convert(sound, with: $0) }) ?? sound, let samples = ready.floatChannelData, ready.frameLength > 0 else { return }
        lock.withLock {
            guard let line = lines[id] else { return }
            place(samples, Int(ready.frameLength), at: Int(((time + line.setting.delay) * rate).rounded()), on: line)
        }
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

    private func place(_ samples: UnsafePointer<UnsafeMutablePointer<Float>>, _ count: Int, at start: Int, on line: Line) {
        let size = line.left.count
        var begin = start, count = count
        // Two clocks are never quite alike. While they agree to a fiftieth of a
        // second the pieces follow each other without a gap, one sample longer
        // or shorter until they meet; further apart, something was lost.
        var stretch = 0
        if let next = line.next, abs(start - next) < Int(rate / 50) {
            begin = next
            if start - next > 8 { stretch = 1 } else if next - start > 8, count > 1 { stretch = -1 }
        }
        let made = count + stretch
        defer { line.next = begin + made }
        // Too late to be heard, or so far ahead that it would write over what is
        // still to be read.
        guard begin + made > line.read, begin + made <= line.read + size || line.read == 0 else { return }
        if line.read == 0 { line.read = begin }
        let step = made == count ? 1 : Float(count - 1) / Float(max(made - 1, 1))
        count = min(count, size)
        for index in 0..<min(made, size) {
            let position = Float(index) * step, low = min(Int(position), count - 1), high = min(low + 1, count - 1), part = position - Float(low)
            let place = (begin + index) %% size
            guard begin + index >= line.read else { continue }
            line.left[place] = samples[0][low] + (samples[0][high] - samples[0][low]) * part
            line.right[place] = samples[1][low] + (samples[1][high] - samples[1][low]) * part
        }
    }

    // MARK: - Out

    /// The number of the block that begins at a time.
    func block(at time: Double) -> Int { Int((time * rate / Double(Self.block)).rounded(.down)) }
    func time(of block: Int) -> Double { Double(block * Self.block) / rate }

    /// Everything that belongs to one block, put together. Blocks are taken in
    /// their order; what was read is gone.
    func mix(_ block: Int) -> (sound: AVAudioPCMBuffer, level: Level)? {
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.block)), let samples = out.floatChannelData else { return nil }
        out.frameLength = AVAudioFrameCount(Self.block)
        let count = vDSP_Length(Self.block)
        vDSP_vclr(samples[0], 1, count)
        vDSP_vclr(samples[1], 1, count)
        var left = [Float](repeating: 0, count: Self.block), right = left
        lock.withLock {
            for line in lines.values {
                let begin = block * Self.block, size = line.left.count
                for index in 0..<Self.block {
                    let place = (begin + index) %% size
                    let isThere = begin + index >= line.read
                    left[index] = isThere ? line.left[place] : 0
                    right[index] = isThere ? line.right[place] : 0
                    if isThere { (line.left[place], line.right[place]) = (0, 0) }
                }
                line.read = max(line.read, begin + Self.block)
                line.level = Self.level(left, right)
                // The fader moves over the length of the block: in one step it
                // is heard as a click.
                let target = line.setting.target
                var step = (target - line.gain) / Float(Self.block), first = line.gain, second = line.gain
                vDSP_vrampmuladd(left, 1, &first, &step, samples[0], 1, count)
                vDSP_vrampmuladd(right, 1, &second, &step, samples[1], 1, count)
                line.gain = target
            }
        }
        limit(samples[0], samples[1])
        let level = Self.level(UnsafeBufferPointer(start: samples[0], count: Self.block), UnsafeBufferPointer(start: samples[1], count: Self.block))
        return (out, level)
    }

    /// Several loud ones together are more than there is room for: it is turned
    /// down at once, and comes back within a second.
    private func limit(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        let count = vDSP_Length(Self.block)
        var one: Float = 0, two: Float = 0
        vDSP_maxmgv(left, 1, &one, count)
        vDSP_maxmgv(right, 1, &two, count)
        let peak = max(one, two), most: Float = 0.89 // -1 dB
        let wanted = min(1, peak > 0 ? most / peak : 1)
        let new = wanted < hold ? wanted : min(wanted, hold + 0.02)
        if hold < 1 || new < 1 {
            var step = (new - hold) / Float(Self.block), first = hold, second = hold
            // Down at once: a ramp would let the first peak through.
            if new < hold { (step, first, second) = (0, new, new) }
            vDSP_vrampmul(left, 1, &first, &step, left, 1, count)
            vDSP_vrampmul(right, 1, &second, &step, right, 1, count)
        }
        hold = new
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
