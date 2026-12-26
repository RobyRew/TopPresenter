//
//  Broadcast.swift
//  TopPresenter
//
//  On the air: which destinations there are, how each of them is doing, and the
//  recording. One that fails is tried again by itself; the others do not notice.
//

import Foundation
import Observation

@Observable
@MainActor
final class Broadcast {
    enum State: Equatable {
        case off, connecting
        case live
        /// It was there, or nobody answered: it is tried again.
        case retrying(times: Int)
        /// The platform said no, in its own words. Trying again would not help.
        case refused(String)

        var isTrying: Bool {
            switch self {
            case .connecting, .live, .retrying: true
            case .off, .refused: false
            }
        }
    }

    /// How large the pictures are. The sizes lie inside what the platforms say
    /// they take, so that one encoding does for all of them.
    enum Quality: String, CaseIterable, Codable {
        case full60, full, half
        func format(_ shape: StreamShape) -> PictureFormat {
            switch (self, shape) {
            case (.full60, .wide): PictureFormat(width: 1920, height: 1080, rate: 60, bits: 6_000_000)
            case (.full, .wide): PictureFormat(width: 1920, height: 1080, rate: 30, bits: 5_000_000)
            case (.half, .wide): PictureFormat(width: 1280, height: 720, rate: 30, bits: 3_000_000)
            // What Instagram takes, and more than a phone shows.
            case (_, .tall): PictureFormat(width: 720, height: 1280, rate: 30, bits: 4_000_000)
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored let keys: StreamKeys
    /// Something began or ended.
    @ObservationIgnored var changed: (() -> Void)?
    @ObservationIgnored private let sound = SoundFormat()
    private static let key = "stream_destinations", qualityKey = "stream_quality"

    private(set) var destinations: [StreamDestination] {
        didSet { if destinations != oldValue, let data = try? JSONEncoder().encode(destinations) { defaults.set(data, forKey: Self.key) } }
    }
    var quality: Quality { didSet { defaults.set(quality.rawValue, forKey: Self.qualityKey) } }

    private(set) var states: [UUID: State] = [:]
    /// How each line is doing. It stays to be read after the end.
    private(set) var lines: [UUID: LineStatistics] = [:]
    /// Since when; nil: off the air.
    private(set) var since: Date?
    private(set) var recordingSince: Date?
    private(set) var recordings: [StreamShape: URL] = [:]
    /// Those whose files and encoders are being made.
    private(set) var beginning: Set<StreamShape> = []
    /// Those that wait until macOS has been told that this app may read the key.
    private(set) var askedForKey: Set<UUID> = []
    /// The file could not be written, or not to its end.
    private(set) var recordingFault: String?

    /// With the shape it was begun with: the setting may change meanwhile.
    private var running: [UUID: StreamShape] = [:]
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    init(defaults: UserDefaults, keys: StreamKeys = .keychain) {
        (self.defaults, self.keys) = (defaults, keys)
        destinations = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([StreamDestination].self, from: $0) } ?? []
        quality = defaults.string(forKey: Self.qualityKey).flatMap(Quality.init) ?? .full
        withKey = Set(destinations.map(\.id).filter(keys.isThere))
    }

    var isOnAir: Bool { since != nil }
    var isRecording: Bool { recordingSince != nil }
    /// The shapes somebody is sent.
    var shapesOnAir: Set<StreamShape> { Set(running.values) }
    /// Those that have to be drawn.
    var shapesInUse: Set<StreamShape> { shapesOnAir.union(beginning).union(isRecording ? Set(recordings.keys) : []) }
    func state(_ id: UUID) -> State { states[id] ?? .off }

    // MARK: - Which there are

    @discardableResult
    func add(_ platform: StreamPlatform) -> StreamDestination {
        let new = StreamDestination(platform)
        keep(new)
        return new
    }

    /// Changed, or one more.
    func keep(_ destination: StreamDestination) {
        if let place = destinations.firstIndex(where: { $0.id == destination.id }) { destinations[place] = destination } else { destinations.append(destination) }
    }

    func change(_ id: UUID, _ change: (inout StreamDestination) -> Void) {
        guard let place = destinations.firstIndex(where: { $0.id == id }) else { return }
        change(&destinations[place])
    }

    func remove(_ id: UUID) {
        end(id)
        setKey("", for: id)
        destinations.removeAll { $0.id == id }
        (states[id], lines[id]) = (nil, nil)
    }

    /// The shapes that are sent with what is switched on.
    var shapes: Set<StreamShape> { Set(ready.map(\.shape)) }
    /// Bits a second the internet has to carry away, for all of them together.
    var upload: Int { ready.reduce(0) { $0 + quality.format($1.shape).bits + sound.bits } }
    /// Those that go on the air together.
    var ready: [StreamDestination] { destinations.filter { $0.isOn && missing($0) == nil } }

    /// Which have a key: known here, or every drawing of the page would ask the
    /// keychain.
    private var withKey: Set<UUID> = []
    func hasKey(_ id: UUID) -> Bool { withKey.contains(id) }

    /// False: it was not taken.
    @discardableResult
    func setKey(_ key: String, for id: UUID) -> Bool {
        guard keys.write(key, id) else { return false }
        keys.questions.forget(id)
        if key.isEmpty { withKey.remove(id) } else { withKey.insert(id) }
        return true
    }

    /// Why one cannot begin; nil: it can.
    enum Missing { case address, key }
    func missing(_ destination: StreamDestination) -> Missing? {
        if RTMPAddress(destination.address, key: "key") == nil { return .address }
        return hasKey(destination.id) ? nil : .key
    }

    // MARK: - On the air

    func begin(with engine: StreamEngine) {
        let ready = ready
        guard !ready.isEmpty else { return }
        for destination in ready { open(destination, with: engine) }
        // Once, when all of them are there: said after the first, the picture of
        // another shape was cleared away before its line had begun.
        changed?()
    }

    /// One more while the others are on the air already.
    func begin(_ destination: StreamDestination, with engine: StreamEngine) {
        open(destination, with: engine)
        changed?()
    }

    private func open(_ destination: StreamDestination, with engine: StreamEngine) {
        guard running[destination.id] == nil, missing(destination) == nil else { return }
        since = since ?? .now
        let format = quality.format(destination.shape), sound = sound, id = destination.id, shape = destination.shape
        states[id] = .connecting
        lines[id] = LineStatistics(goal: Double(format.bits + sound.bits))
        running[id] = shape
        tasks[id] = Task { [weak self, keys] in
            let question = Task { [weak self] in
                try await Task.sleep(for: .seconds(2))
                self?.askedForKey.insert(id)
            }
            let key = await keys.wanted(id)
            question.cancel()
            self?.askedForKey.remove(id)
            // Ended before there was a key: it said "Connecting" for as long as the
            // question stood, and could not be begun again.
            guard let key else { self?.ended(id); return }
            if key.isEmpty {
                self?.tell(id, .refused(String(localized: "macOS did not give the key out of the keychain. Enter it once more.", comment: "Error — why a stream could not begin")), nil, 0)
            } else if !Task.isCancelled, let address = RTMPAddress(destination.address, key: key) {
                await Self.run(address, format, sound, packets: { try engine.packets(shape) }) { [weak self] state, sample, bytes in
                    await self?.tell(id, state, sample, bytes)
                }
            }
            self?.ended(id)
        }
    }

    func end(_ id: UUID) { tasks[id]?.cancel() }

    /// All of them. The recording goes on.
    func end() {
        for task in tasks.values { task.cancel() }
        since = nil
    }

    /// And waits until each platform has been told, but not for one that does
    /// not answer.
    func end(within limit: Duration) async {
        end()
        let last = ContinuousClock.now + limit
        while !running.isEmpty, ContinuousClock.now < last { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private func tell(_ id: UUID, _ state: State, _ sample: LineStatistics.Sample?, _ bytes: Int) {
        guard running[id] != nil else { return }
        // It was there and is not any more.
        if case .retrying = state, states[id] == .live {
            lines[id]?.breaks += 1
            lines[id]?.isBroken = true
        }
        if states[id] != state {
            if state == .live { lines[id]?.since = .now }
            states[id] = state
        }
        if let sample { lines[id]?.add(sample) }
        lines[id]?.bytes += bytes
    }

    private func ended(_ id: UUID) {
        running[id] = nil
        tasks[id] = nil
        // What it was refused for stays to be read.
        if case .refused = state(id) {} else { states[id] = .off }
        if running.isEmpty { since = nil }
        changed?()
    }

    /// Until it is cancelled or the platform says no.
    @concurrent
    private nonisolated static func run(_ address: RTMPAddress, _ format: PictureFormat, _ sound: SoundFormat, packets: @Sendable () throws -> AsyncStream<StreamPacket>,
                                        tell: @escaping @Sendable (State, LineStatistics.Sample?, Int) async -> Void) async {
        var times = 0, wasLive = false
        while !Task.isCancelled {
            await tell(times == 0 ? .connecting : .retrying(times: times), nil, 0)
            // A new one each time: a connection that broke cannot be used again.
            let sender = RTMPSender(address, bits: format.bits + sound.bits)
            do {
                try await sender.open(format, sound)
                let stream = try packets()
                (wasLive, times) = (true, 0)
                await tell(.live, nil, 0)
                let sending = Task { for await packet in stream { await sender.send(packet) } }
                let watching = Task { await watch(sender) { await tell(.live, $0, $1) } }
                defer {
                    sending.cancel()
                    watching.cancel()
                }
                try await withTaskCancellationHandler { try await sender.untilEnd() } onCancel: { Task { await sender.close() } }
            } catch RTMPSender.Fault.refused(let reason) where !wasLive {
                // After a break a platform can still hold the old connection and
                // refuse the new one for a while: only the first no is a no.
                return await tell(.refused(reason), nil, 0)
            } catch let fault as PictureEncoder.Fault where !wasLive {
                // Nothing on the line is at fault, and the next try has no picture either.
                await sender.close()
                return await tell(.refused(fault.localizedDescription), nil, 0)
            } catch let fault as SoundEncoder.Fault where !wasLive {
                await sender.close()
                return await tell(.refused(fault.localizedDescription), nil, 0)
            } catch {}
            await sender.close()
            guard !Task.isCancelled else { return }
            times += 1
            await tell(.retrying(times: times), nil, 0)
            try? await Task.sleep(for: .seconds(min(pow(2, Double(times - 1)), 30)))
        }
    }

    private nonisolated static func watch(_ sender: RTMPSender, _ tell: @Sendable (LineStatistics.Sample, Int) async -> Void) async {
        var sent = await sender.sent, dropped = await sender.dropped, time = ContinuousClock.now
        _ = await sender.measured()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            let now = (sent: await sender.sent, dropped: await sender.dropped, time: ContinuousClock.now), line = await sender.measured()
            guard !Task.isCancelled else { return }
            let length = max((now.time - time) / .seconds(1), 0.1)
            await tell(.init(speed: Double(now.sent - sent) * 8 / length, dropped: now.dropped - dropped, trip: line.trip, resent: line.resent, waiting: line.waiting), now.sent - sent)
            (sent, dropped, time) = now
        }
    }

    // MARK: - Recording

    /// A file for each shape, in the folder.
    func record(_ shapes: Set<StreamShape>, into folder: URL, named name: String, with engine: StreamEngine) async {
        guard !isRecording, beginning.isEmpty else { return }
        // The upright one of last time is not drawn again.
        (recordingFault, recordings, beginning) = (nil, [:], shapes)
        do {
            for shape in shapes {
                let file = Self.unused(folder, shapes.count > 1 ? "\(name) \(shape == .wide ? "16-9" : "9-16")" : name)
                try await Self.begin(shape, into: file, with: engine)
                recordings[shape] = file
            }
            (recordingSince, beginning) = (.now, [])
            changed?()
        } catch {
            beginning = []
            await endRecording(with: engine)
            // After it: the file that had begun is empty, and that was said.
            recordingFault = error.localizedDescription
        }
    }

    /// A file and an encoder take a moment, and the page stood still for it.
    @concurrent private nonisolated static func begin(_ shape: StreamShape, into file: URL, with engine: StreamEngine) async throws { try engine.record(shape, into: file) }

    func endRecording(with engine: StreamEngine) async {
        // Quit in this moment, the app was gone before the end was written.
        let finish = RunningExports.begin()
        defer { finish() }
        recordingSince = nil
        for shape in recordings.keys {
            if let fault = await engine.endRecording(shape) { recordingFault = fault.localizedDescription }
        }
        changed?()
    }

    private static func unused(_ folder: URL, _ name: String) -> URL {
        let first = folder.appending(path: name + ".mov")
        guard FileManager.default.fileExists(atPath: first.path) else { return first }
        return (2...).lazy.map { folder.appending(path: "\(name) (\($0)).mov") }.first { !FileManager.default.fileExists(atPath: $0.path) } ?? first
    }
}
