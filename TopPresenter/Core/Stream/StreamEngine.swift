//
//  StreamEngine.swift
//  TopPresenter
//
//  Draws the wide and the tall picture at an even pace, encodes each once, and
//  hands the result to everybody who takes it. It knows nothing of slides or
//  platforms.
//

import AVFoundation
import os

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
    /// What one shape is made with. The encoder is read and set under `lock`; who
    /// takes the packets belongs to `handing`.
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
    /// Read and set under `lock`; nil until `opening` has made it.
    private var voice: Result<SoundEncoder, any Error>?
    /// Everything that draws. A drawing that never ends holds up what waits for
    /// it: then all of this is left behind, and another one goes on.
    private final class Drawer: @unchecked Sendable {
        let drawing = DispatchQueue(label: "stream.pictures", qos: .userInteractive)
        /// Waits for the graphics chip, so that the next picture can be begun.
        let finishing = DispatchQueue(label: "stream.finishing", qos: .userInteractive)
        var clock: (any DispatchSourceTimer)?
        /// When those began that have not ended yet, in their order.
        var underway: [Double] = []
    }
    /// Under `lock`, as is everything about the time.
    private var drawer: Drawer?
    /// How often a drawing did not end since the last one that did.
    private var stands = 0
    private var watcher: (any DispatchSourceTimer)?
    private let watching = DispatchQueue(label: "stream.watch", qos: .userInitiated)
    /// Where encoders are made and let go: neither may hold a picture up.
    private let opening = DispatchQueue(label: "stream.encoders", qos: .userInitiated)
    private let soundQueue = DispatchQueue(label: "stream.sound", qos: .userInteractive)
    /// Where packets are put in order and handed on.
    private let handing = DispatchQueue(label: "stream.packets", qos: .userInitiated)
    private let lock = NSLock()
    private var lines: [StreamShape: Line] = [:]
    private var soundClock: (any DispatchSourceTimer)?
    private var begin = 0.0, last = -1, rate = 30
    private var block: Int?
    private var level = SoundMixer.Level.silence
    private var pictures: [StreamShape: CVPixelBuffer] = [:]
    private var lateCount = 0
    /// Blocks of sound that were not mixed in time, and are silent.
    private var silentCount = 0
    private var isListening = false
    let monitor: SoundMonitor

    init(sound: SoundFormat = SoundFormat()) {
        self.sound = sound
        mixer = SoundMixer(rate: sound.rate)
        monitor = SoundMonitor(mixer.format)
        // The first one of a process waits while macOS lists its parts for sound.
        // Made here, the page of the stream stood still for that.
        opening.async { [weak self, format = mixer.format] in
            let made = Result { try SoundEncoder(sound, from: format) }
            self?.lock.withLock { self?.voice = made }
        }
    }

    /// Not from `opening` itself: it waits for it.
    private func soundEncoder() throws -> SoundEncoder {
        try opening.sync {
            if case .success(let known)? = lock.withLock({ voice }) { return known }
            // What failed once was the answer to every stream until the next start.
            let made = Result { try SoundEncoder(sound, from: mixer.format) }
            lock.withLock { voice = made }
            return try made.get()
        }
    }

    deinit {
        drawer?.clock?.cancel()
        watcher?.cancel()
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
        let clocks = lock.withLock {
            (begin, last) = (CACurrentMediaTime(), -1)
            let drawer = drawer ?? Drawer()
            self.drawer = drawer
            let clocks = [clock(for: drawer), watch()]
            return clocks.compactMap(\.self)
        }
        for clock in clocks { clock.resume() }
    }

    /// Under `lock`.
    private func clock(for drawer: Drawer) -> any DispatchSourceTimer {
        drawer.clock?.cancel()
        let clock = DispatchSource.makeTimerSource(flags: .strict, queue: drawer.drawing)
        clock.schedule(deadline: .now(), repeating: 1 / Double(rate), leeway: .milliseconds(1))
        clock.setEventHandler { [weak self, weak drawer] in
            guard let drawer else { return }
            self?.draw(drawer)
        }
        drawer.clock = clock
        return clock
    }

    /// Under `lock`.
    private func watch() -> (any DispatchSourceTimer)? {
        guard watcher == nil else { return nil }
        let clock = DispatchSource.makeTimerSource(queue: watching)
        clock.schedule(deadline: .now() + 0.5, repeating: 0.5)
        clock.setEventHandler { [weak self] in self?.startAnewIfStuck() }
        watcher = clock
        return clock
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
        lock.withLock {
            drawer?.clock?.cancel()
            watcher?.cancel()
            (drawer, watcher) = (nil, nil)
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

    /// Pictures that were not drawn, and sound that was not mixed, because the
    /// Mac was busy.
    var late: Int { lock.withLock { lateCount } }
    /// Seconds without its sound, since the beginning.
    var silent: Double { Double(lock.withLock { silentCount } * SoundMixer.block) / Double(SoundFormat().rate) }

    private func draw(_ drawer: Drawer) {
        let now = CACurrentMediaTime()
        let turn = lock.withLock { () -> (number: Int, before: Int, time: Double, rate: Int, lines: [StreamShape: Line])? in
            // By the clock and not by counting: a timer that comes late now and
            // then would leave the pictures behind the sound for the rest of the
            // service.
            let number = Int(((now - begin) * Double(rate)).rounded(.down)), before = last
            guard self.drawer === drawer, number > before else { return nil }
            if before >= 0 { lateCount += number - before - 1 }
            last = number
            return (number, before, begin + Double(number) / Double(rate), rate, lines)
        }
        guard let turn else { return }
        for (shape, line) in turn.lines {
            // A shape with fewer pictures a second takes every second one.
            let every = max(turn.rate / line.composer.format.rate, 1)
            guard turn.before < 0 || turn.number / every != turn.before / every else { continue }
            lock.withLock { drawer.underway.append(CACurrentMediaTime()) }
            guard let drawing = line.composer.draw(at: turn.time) else {
                lock.withLock {
                    drawer.underway.removeLast()
                    lateCount += 1
                }
                continue
            }
            let encoder = lock.withLock { line.encoder }
            drawer.finishing.async { [weak self] in
                let picture = drawing.finished()
                guard self?.ended(picture, shape, drawer) == true, let picture else { return }
                encoder?.encode(picture, at: turn.time)
            }
        }
    }

    /// False: it ended after all, long after others took its place. Sent now, it
    /// would turn the time back.
    private func ended(_ picture: CVPixelBuffer?, _ shape: StreamShape, _ drawer: Drawer) -> Bool {
        lock.withLock {
            guard self.drawer === drawer else { return false }
            drawer.underway.removeFirst()
            guard let picture else { return true }
            (pictures[shape], stands) = (picture, 0)
            return true
        }
    }

    /// A drawing is a matter of milliseconds. Core Image was seen to wait for
    /// one that did not come to an end, when a film began again: the stream
    /// stood still from then on. Each time in a row it is given twice as long:
    /// with a graphics chip that is gone, nothing is won by piling up threads.
    private func startAnewIfStuck() {
        let composers = lock.withLock { () -> [PictureComposer]? in
            guard let first = drawer?.underway.first, CACurrentMediaTime() - first > 2 * Double(1 << min(stands, 5)) else { return nil }
            stands += 1
            drawer?.clock?.cancel()
            drawer = Drawer()
            return lines.values.map(\.composer)
        }
        guard let composers else { return }
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: "Stream").error("A drawing did not end; the pictures go on without it")
        for composer in composers { composer.startAnew() }
        // Unless it was ended meanwhile.
        lock.withLock { drawer.map(clock) }?.resume()
    }

    private func hear() {
        let now = CACurrentMediaTime() - 0.12
        var next = block ?? mixer.block(at: now)
        let missed = mixer.missed(from: next, at: now)
        if !missed.isEmpty { lock.withLock { silentCount += missed.count } }
        while mixer.time(of: next + 1) <= now {
            let time = mixer.time(of: next)
            next += 1
            guard let mixed = missed.contains(next - 1) ? mixer.silence() : mixer.mix(next - 1) else { continue }
            lock.withLock { level = mixed.level }
            if let heard = mixed.heard { monitor.play(heard) }
            // Only for somebody who takes it; the page of the sound shows levels.
            guard let voice = lock.withLock({ lines.values.contains { $0.encoder != nil } ? try? voice?.get() : nil }) else { continue }
            // The limiter looks ahead: what it gives was heard that much earlier.
            let made = voice.encode(mixed.sound, at: time - mixer.delay)
            guard !made.isEmpty else { continue }
            nonisolated(unsafe) let packets = made
            handing.async { [self] in
                for line in lock.withLock({ lines.values.filter { $0.encoder != nil } }) {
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
        let line = try line(shape), id = UUID()
        _ = try soundEncoder()
        let (stream, pour) = AsyncStream.makeStream(of: StreamPacket.self, bufferingPolicy: .bufferingNewest(1200))
        // First who takes it, then the encoder: see `rest`.
        handing.sync { line.takers[id] = pour }
        pour.onTermination = { [weak self] _ in
            self?.handing.async { [weak self] in
                line.takers[id] = nil
                self?.rest(line)
            }
        }
        do { try encode(line) } catch {
            pour.finish()
            throw error
        }
        return stream
    }

    func record(_ shape: StreamShape, into file: URL) throws {
        let line = try line(shape), recorder = try StreamRecorder(file, sound: soundEncoder().description)
        handing.sync { line.recorder = recorder }
        do { try encode(line) } catch {
            handing.sync { line.recorder = nil }
            throw error
        }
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

    private func line(_ shape: StreamShape) throws -> Line {
        guard let line = lock.withLock({ lines[shape] }) else { throw PictureEncoder.Fault.unavailable(0) }
        return line
    }

    private func encode(_ line: Line) throws {
        try opening.sync {
            guard lock.withLock({ line.encoder }) == nil else { return }
            let new = try PictureEncoder(line.composer.format) { [weak self, weak line] sample, packet in
                nonisolated(unsafe) let sample = sample
                self?.handing.async { [weak self, weak line] in
                    guard let self, let line, case .picture(_, _, _, let isKey) = packet else { return }
                    line.recorder?.addPicture(sample, isKey: isKey)
                    self.hand(packet, line)
                }
            }
            lock.withLock { line.encoder = new }
        }
    }

    /// Nobody takes it any more.
    private func rest(_ line: Line) {
        guard line.takers.isEmpty, line.recorder == nil else { return }
        opening.async { [self] in
            // A recording that began meanwhile found this encoder and made none.
            guard handing.sync(execute: { line.takers.isEmpty && line.recorder == nil }) else { return }
            let old = lock.withLock {
                defer { line.encoder = nil }
                return line.encoder
            }
            withExtendedLifetime(old) {}
        }
    }
}
