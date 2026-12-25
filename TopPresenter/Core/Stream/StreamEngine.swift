//
//  StreamEngine.swift
//  TopPresenter
//
//  Draws the wide and the tall picture at an even pace, encodes each once, and
//  hands the result to everybody who takes it. It knows nothing of slides or
//  platforms.
//

import AVFoundation

nonisolated enum StreamShape: String, Codable, CaseIterable, Sendable { case wide, tall }

/// Sound and pictures in the order they belong. The sound arrives a little
/// later than the picture it goes with; a platform reads them one after the
/// other.
nonisolated struct StreamOrder {
    private var pictures: [StreamPacket] = [], sounds: [StreamPacket] = []
    /// Longer than this nothing waits for the other: two seconds of pictures.
    private let most: Int
    init(rate: Int) { most = rate * 2 }

    mutating func take(_ packet: StreamPacket) -> [StreamPacket] {
        if case .picture = packet { pictures.append(packet) } else { sounds.append(packet) }
        var out: [StreamPacket] = []
        while let picture = pictures.first, let sound = sounds.first { out.append(picture.time <= sound.time ? pictures.removeFirst() : sounds.removeFirst()) }
        if pictures.count > most { out.append(pictures.removeFirst()) }
        if sounds.count > most * 2 { out.append(sounds.removeFirst()) }
        return out
    }
}

nonisolated final class StreamEngine: @unchecked Sendable {
    /// What one shape is made with. All of it belongs to `queue`, but for the
    /// composer, which has a lock of its own.
    private final class Line: @unchecked Sendable {
        let composer: PictureComposer
        var encoder: PictureEncoder?
        var order: StreamOrder
        var takers: [UUID: AsyncStream<StreamPacket>.Continuation] = [:]
        var recorder: StreamRecorder?
        init(_ format: PictureFormat) { (composer, order) = (PictureComposer(format), StreamOrder(rate: format.rate)) }
    }

    let mixer: SoundMixer
    private let sound: SoundFormat
    private let voice: SoundEncoder
    private let queue = DispatchQueue(label: "stream.pictures", qos: .userInteractive)
    /// Waits for the graphics chip, so that the next picture can be begun.
    private let finishing = DispatchQueue(label: "stream.finishing", qos: .userInteractive)
    private let soundQueue = DispatchQueue(label: "stream.sound", qos: .userInteractive)
    /// Where packets are put in order and handed on.
    private let handing = DispatchQueue(label: "stream.packets", qos: .userInitiated)
    private let lock = NSLock()
    private var lines: [StreamShape: Line] = [:]
    private var clock: (any DispatchSourceTimer)?, soundClock: (any DispatchSourceTimer)?
    private var begin = 0.0, last = -1, rate = 30
    private var block: Int?
    private var level = SoundMixer.Level.silence
    private var pictures: [StreamShape: CVPixelBuffer] = [:]
    private var lateCount = 0
    private var isListening = false
    let monitor: SoundMonitor

    init(sound: SoundFormat = SoundFormat()) throws {
        self.sound = sound
        mixer = SoundMixer(rate: sound.rate)
        monitor = SoundMonitor(mixer.format)
        voice = try SoundEncoder(sound, from: mixer.format)
    }

    deinit {
        clock?.cancel()
        soundClock?.cancel()
    }

    // MARK: - Drawing

    /// The shapes that are drawn, and how. Changing the size of one that is sent
    /// is not possible: platforms end the stream then.
    func run(_ formats: [StreamShape: PictureFormat]) {
        lock.withLock {
            for (shape, format) in formats where lines[shape]?.composer.format != format { lines[shape] = Line(format) }
            for shape in lines.keys where formats[shape] == nil { (lines[shape], pictures[shape]) = (nil, nil) }
            rate = formats.values.map(\.rate).max() ?? 30
        }
        formats.isEmpty ? stopDrawing() : startDrawing()
        settleSound()
    }

    /// The mixer runs without a picture too: to see on the page of the sound
    /// whether a microphone is there.
    func listen(_ isOn: Bool) {
        lock.withLock { isListening = isOn }
        settleSound()
    }

    private func settleSound() { lock.withLock { isListening || !lines.isEmpty } ? startSound() : stopSound() }

    private func startDrawing() {
        queue.async { [self] in
            clock?.cancel()
            begin = CACurrentMediaTime()
            last = -1
            let clock = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
            clock.schedule(deadline: .now(), repeating: 1 / Double(rate), leeway: .milliseconds(1))
            clock.setEventHandler { [weak self] in self?.draw() }
            clock.resume()
            self.clock = clock
        }
    }

    private func startSound() {
        soundQueue.async { [self] in
            guard soundClock == nil else { return }
            block = nil
            let clock = DispatchSource.makeTimerSource(flags: .strict, queue: soundQueue)
            clock.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
            clock.setEventHandler { [weak self] in self?.hear() }
            clock.resume()
            soundClock = clock
        }
    }

    private func stopDrawing() {
        queue.async { [self] in
            clock?.cancel()
            clock = nil
        }
    }

    private func stopSound() {
        soundQueue.async { [self] in
            soundClock?.cancel()
            soundClock = nil
        }
        lock.withLock { level = .silence }
    }

    func show(_ pieces: [PicturePiece], as shape: StreamShape, over length: Double) {
        lock.withLock { lines[shape] }?.composer.show(pieces, over: length, at: CACurrentMediaTime())
    }

    /// The last one that was drawn, for the small picture in the app.
    func picture(_ shape: StreamShape) -> CVPixelBuffer? { lock.withLock { pictures[shape] } }

    /// Of the mix, and of each input.
    func levels() -> (mix: SoundMixer.Level, inputs: [UUID: SoundMixer.Level]) { (lock.withLock { level }, mixer.levels()) }

    /// Pictures that were not drawn because the Mac was busy.
    var late: Int { lock.withLock { lateCount } }

    private func draw() {
        // By the clock and not by counting: a timer that comes late now and then
        // would leave the pictures behind the sound for the rest of the service.
        let number = Int(((CACurrentMediaTime() - begin) * Double(rate)).rounded(.down))
        guard number > last else { return }
        if last >= 0, number > last + 1 { lock.withLock { lateCount += number - last - 1 } }
        let time = begin + Double(number) / Double(rate)
        for (shape, line) in lock.withLock({ lines }) {
            // A shape with fewer pictures a second takes every second one.
            let every = max(rate / line.composer.format.rate, 1)
            guard last < 0 || number / every != last / every else { continue }
            guard let drawing = line.composer.draw(at: time) else {
                lock.withLock { lateCount += 1 }
                continue
            }
            let encoder = line.encoder
            finishing.async { [weak self] in
                guard let picture = drawing.finished() else { return }
                self?.lock.withLock { self?.pictures[shape] = picture }
                encoder?.encode(picture, at: time)
            }
        }
        last = number
    }

    private func hear() {
        let now = CACurrentMediaTime() - 0.12
        var next = block ?? mixer.block(at: now)
        while mixer.time(of: next + 1) <= now {
            let time = mixer.time(of: next)
            next += 1
            guard let mixed = mixer.mix(next - 1) else { continue }
            lock.withLock { level = mixed.level }
            if let heard = mixed.heard { monitor.play(heard) }
            // The limiter looks ahead: what it gives was heard that much earlier.
            let made = voice.encode(mixed.sound, at: time - mixer.delay)
            guard !made.isEmpty else { continue }
            nonisolated(unsafe) let packets = made
            handing.async { [self] in
                for line in lock.withLock({ Array(lines.values) }) where line.encoder != nil {
                    for (sample, packet) in packets {
                        line.recorder?.addSound(sample)
                        hand(packet, line)
                    }
                }
            }
        }
        block = next
    }

    private func hand(_ packet: StreamPacket, _ line: Line) {
        for packet in line.order.take(packet) { for taker in line.takers.values { taker.yield(packet) } }
    }

    // MARK: - Encoding

    /// Everything a shape is, encoded, from the next whole picture on. The
    /// encoder runs while somebody takes it.
    func packets(_ shape: StreamShape) throws -> AsyncStream<StreamPacket> {
        let line = try encoding(shape), id = UUID()
        let (stream, pour) = AsyncStream.makeStream(of: StreamPacket.self, bufferingPolicy: .bufferingNewest(1200))
        handing.async { line.takers[id] = pour }
        pour.onTermination = { [weak self] _ in
            self?.handing.async { [weak self] in
                line.takers[id] = nil
                self?.rest(line)
            }
        }
        return stream
    }

    func record(_ shape: StreamShape, into file: URL) throws {
        let line = try encoding(shape), recorder = try StreamRecorder(file, sound: voice.description)
        handing.async { line.recorder = recorder }
    }

    /// The disk is full, or was pulled out: nothing is written any more.
    var recordingFault: (any Error)? {
        let all = lock.withLock { Array(lines.values) }
        return handing.sync { all.lazy.compactMap { $0.recorder?.fault }.first }
    }

    /// nil: the file is whole.
    func endRecording(_ shape: StreamShape) async -> (any Error)? {
        guard let line = lock.withLock({ lines[shape] }) else { return nil }
        let recorder = await withCheckedContinuation { (done: CheckedContinuation<StreamRecorder?, Never>) in
            handing.async { [self] in
                let recorder = line.recorder
                line.recorder = nil
                rest(line)
                done.resume(returning: recorder)
            }
        }
        do { try await recorder?.finish() } catch { return error }
        return nil
    }

    private func encoding(_ shape: StreamShape) throws -> Line {
        guard let line = lock.withLock({ lines[shape] }) else { throw PictureEncoder.Fault.unavailable(0) }
        try queue.sync {
            guard line.encoder == nil else { return }
            line.encoder = try PictureEncoder(line.composer.format) { [weak self, weak line] sample, packet in
                nonisolated(unsafe) let sample = sample
                self?.handing.async { [weak self, weak line] in
                    guard let self, let line, case .picture(_, _, _, let isKey) = packet else { return }
                    line.recorder?.addPicture(sample, isKey: isKey)
                    self.hand(packet, line)
                }
            }
        }
        return line
    }

    /// Nobody takes it any more.
    private func rest(_ line: Line) {
        guard line.takers.isEmpty, line.recorder == nil else { return }
        queue.async { line.encoder = nil }
    }
}
