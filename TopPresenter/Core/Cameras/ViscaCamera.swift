//
//  ViscaCamera.swift
//  TopPresenter
//
//  VISCA over the network: Sony, PTZOptics and most of the others. Sony puts
//  eight bytes before each command; the rest send the bare commands over TCP or
//  UDP.
//

import Foundation
import Network

/// The commands themselves, without a camera: they can be looked at.
nonisolated enum Visca {
    static let panSpeeds = 1...0x18, tiltSpeeds = 1...0x14

    /// Four bits in each byte.
    static func nibbles(_ value: Int, _ count: Int) -> [UInt8] { (0..<count).reversed().map { UInt8((value >> ($0 * 4)) & 0xF) } }
    static func value(_ bytes: some Sequence<UInt8>) -> Int { bytes.reduce(0) { $0 << 4 | Int($1 & 0xF) } }
    /// Places left of and below the middle are below zero, in 16 bits.
    static func signed(_ value: Int) -> Int { value > 0x7FFF ? value - 0x10000 : value }

    /// Slow near the middle of the stick, where a face is followed.
    static func speed(_ part: Double, _ range: ClosedRange<Int>) -> Int {
        let part = min(abs(part), 1)
        return range.lowerBound + Int((pow(part, 1.6) * Double(range.upperBound - range.lowerBound)).rounded())
    }

    static func drive(pan: Double, tilt: Double) -> [UInt8] {
        let across: UInt8 = pan > 0.02 ? 2 : pan < -0.02 ? 1 : 3, up: UInt8 = tilt > 0.02 ? 1 : tilt < -0.02 ? 2 : 3
        return [0x81, 0x01, 0x06, 0x01, UInt8(speed(pan, panSpeeds)), UInt8(speed(tilt, tiltSpeeds)), across, up, 0xFF]
    }
    static let home: [UInt8] = [0x81, 0x01, 0x06, 0x04, 0xFF]
    static func place(pan: Int, tilt: Int, speed part: Double) -> [UInt8] {
        [0x81, 0x01, 0x06, 0x02, UInt8(speed(part, panSpeeds)), UInt8(speed(part, tiltSpeeds))] + nibbles(pan & 0xFFFF, 4) + nibbles(tilt & 0xFFFF, 4) + [0xFF]
    }
    static func zoom(_ part: Double) -> [UInt8] { [0x81, 0x01, 0x04, 0x07, lens(part), 0xFF] }
    /// 2 is closer for the zoom, and further away for this one.
    static func focus(_ part: Double) -> [UInt8] { [0x81, 0x01, 0x04, 0x08, lens(-part), 0xFF] }
    /// Whether the compensation is used at all is said apart from how much.
    static let compensates: [UInt8] = [0x81, 0x01, 0x04, 0x3E, 0x02, 0xFF]
    /// Closer and further away have eight speeds.
    private static func lens(_ part: Double) -> UInt8 {
        guard abs(part) > 0.02 else { return 0 }
        return (part > 0 ? 0x20 : 0x30) | UInt8((min(abs(part), 1) * 7).rounded())
    }
    static func zoom(to value: Int) -> [UInt8] { [0x81, 0x01, 0x04, 0x47] + nibbles(value, 4) + [0xFF] }
    static func focus(to value: Int) -> [UInt8] { [0x81, 0x01, 0x04, 0x48] + nibbles(value, 4) + [0xFF] }
    static func memory(_ slot: Int, sets: Bool) -> [UInt8] { [0x81, 0x01, 0x04, 0x3F, sets ? 1 : 2, UInt8(clamping: slot), 0xFF] }
    static func ask(_ group: UInt8, _ what: UInt8) -> [UInt8] { [0x81, 0x09, group, what, 0xFF] }

    /// How a dial is set and asked for: its number, and the range that is usual.
    /// The makers differ in how far it goes; a camera refuses what is too much.
    static func dial(_ dial: CameraDial) -> (code: UInt8, range: ClosedRange<Double>)? {
        switch dial {
        case .compensation: (0x4E, 0...14)
        case .bright: (0x4D, 0...31)
        case .iris: (0x4B, 0...20)
        case .shutter: (0x4A, 1...21)
        case .gain: (0x4C, 0...15)
        case .redGain: (0x43, 0...255)
        case .blueGain: (0x44, 0...255)
        case .saturation: (0x49, 0...14)
        case .hue: (0x4F, 0...14)
        case .sharpness: (0x42, 0...15)
        case .brightness: (0xA1, 0...14)
        case .contrast: (0xA2, 0...14)
        case .temperature, .focus: nil
        }
    }
    static func set(_ dial: CameraDial, _ value: Int) -> [UInt8]? {
        guard let code = Self.dial(dial)?.code else { return nil }
        return [0x81, 0x01, 0x04, code, 0, 0] + nibbles(value, 2) + [0xFF]
    }

    static func turn(_ which: CameraSwitch, _ isOn: Bool) -> [UInt8] {
        switch which {
        case .autoFocus: [0x81, 0x01, 0x04, 0x38, isOn ? 2 : 3, 0xFF]
        case .autoExposure: [0x81, 0x01, 0x04, 0x39, isOn ? 0 : 3, 0xFF]
        case .autoWhite: [0x81, 0x01, 0x04, 0x35, isOn ? 0 : 5, 0xFF]
        case .backlight: [0x81, 0x01, 0x04, 0x33, isOn ? 2 : 3, 0xFF]
        }
    }
    static func push(_ push: CameraPush) -> [[UInt8]] {
        switch push {
        case .focus: [[0x81, 0x01, 0x04, 0x18, 0x01, 0xFF]]
        // Only in this mode does it take the white that it sees.
        case .white: [[0x81, 0x01, 0x04, 0x35, 0x03, 0xFF], [0x81, 0x01, 0x04, 0x10, 0x05, 0xFF]]
        }
    }

    enum Answer: Equatable {
        /// It was heard, and it is done; with the number of the place in the
        /// camera where it is kept until then.
        case taken(UInt8), done(UInt8)
        case value([UInt8])
        case fault(UInt8)

        /// One message, from its first byte to the 0xFF.
        init?(_ bytes: [UInt8]) {
            guard bytes.count >= 3, bytes[0] & 0x80 != 0, bytes.last == 0xFF else { return nil }
            switch bytes[1] >> 4 {
            case 4: self = .taken(bytes[1] & 0xF)
            case 5: self = bytes.count == 3 ? .done(bytes[1] & 0xF) : .value(Array(bytes[2..<(bytes.count - 1)]))
            case 6: self = .fault(bytes.count > 3 ? bytes[2] : 0)
            default: return nil
            }
        }
    }

    // MARK: - Sony's envelope

    enum Envelope {
        static let reset = Data([0x02, 0x00, 0x00, 0x01, 0, 0, 0, 0, 0x01])
        static func wrap(_ bytes: [UInt8], _ number: UInt32) -> Data {
            let isQuestion = bytes.count > 1 && bytes[1] == 0x09
            var out: [UInt8] = [0x01, isQuestion ? 0x10 : 0x00, UInt8(bytes.count >> 8), UInt8(bytes.count & 0xFF)]
            withUnsafeBytes(of: number.bigEndian) { out += $0 }
            return Data(out + bytes)
        }
        /// nil: it is about the numbers, and `isLost` says that they do not fit.
        static func open(_ data: Data) -> (bytes: [UInt8]?, isLost: Bool)? {
            let all = Array(data)
            guard all.count > 8 else { return nil }
            let body = Array(all[8...].prefix(Int(all[2]) << 8 | Int(all[3])))
            return all[0] == 1 ? (body, false) : (nil, body.first == 0x0F)
        }
    }
}

actor ViscaCamera: CameraControl {
    enum Line: String, Codable, CaseIterable, Sendable {
        case tcp, udp, sony
        var port: UInt16 { switch self { case .tcp: 5678; case .udp: 1259; case .sony: 52_381 } }
    }

    private let host: String
    private let port: UInt16
    private let line: Line
    private var connection: NWConnection?
    private var rest: [UInt8] = []
    private var number: UInt32 = 0
    /// Answers in the order the questions were asked: a camera has one mouth.
    private var waiting: (isQuestion: Bool, done: CheckedContinuation<[UInt8], any Error>)?
    private var turn: Task<Void, Never>?
    private var asked = 0
    /// Commands that were heard and are not done yet, by their places.
    private var underWay: [UInt8: Int] = [:]
    private var isCompensating = false

    init(host: String, port: UInt16? = nil, line: Line) {
        (self.host, self.line) = (host.trimmingCharacters(in: .whitespaces), line)
        self.port = port ?? line.port
    }

    deinit { connection?.cancel() }

    // MARK: - The line

    private func connect() async throws {
        if let connection, case .ready = connection.state { return }
        do { try await dial() } catch {
            // The port of this side is let go a moment after the old line.
            guard line == .sony else { throw error }
            try await Task.sleep(for: .milliseconds(250))
            try await dial()
        }
    }

    private func dial() async throws {
        connection?.cancel()
        fail(.init(kind: .silent))
        let parameters: NWParameters
        if line == .tcp {
            let tcp = NWProtocolTCP.Options()
            (tcp.noDelay, tcp.connectionTimeout, tcp.enableKeepalive) = (true, 4, true)
            parameters = NWParameters(tls: nil, tcp: tcp)
        } else {
            parameters = .udp
            // Older ones of Sony answer to this port, whoever asks.
            if line == .sony {
                parameters.allowLocalEndpointReuse = true
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.any), port: .init(integerLiteral: Line.sony.port))
            }
        }
        let new = NWConnection(host: .init(host), port: .init(rawValue: port) ?? 5678, using: parameters)
        connection = new
        (rest, number, isCompensating, underWay) = ([], 0, false, [:])
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            let once = Once(done)
            new.stateUpdateHandler = { state in
                switch state {
                case .ready: once.resume(.success(()))
                case .waiting, .failed, .cancelled: once.resume(.failure(CameraFault(kind: .silent)))
                default: break
                }
            }
            new.start(queue: .global(qos: .userInitiated))
        }
        listen(new)
        if line == .sony { new.send(content: Visca.Envelope.reset, completion: .idempotent) }
    }

    private nonisolated func listen(_ connection: NWConnection) {
        let isStream = line == .tcp
        let heard: @Sendable (Data?, Bool, NWError?) -> Void = { [weak self] data, isOver, fault in
            guard let self else { return connection.cancel() }
            Task {
                if let data { await self.take(data, from: connection) }
                if fault != nil || isOver { await self.lost(connection) } else { self.listen(connection) }
            }
        }
        if isStream { connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, isOver, fault in heard(data, isOver, fault) } } else {
            connection.receiveMessage { data, _, _, fault in heard(data, false, fault) }
        }
    }

    private func lost(_ old: NWConnection) {
        guard old === connection else { return }
        connection = nil
        old.cancel()
        fail(.init(kind: .silent))
    }

    private func fail(_ fault: CameraFault) {
        waiting?.done.resume(throwing: fault)
        waiting = nil
    }

    private func take(_ data: Data, from old: NWConnection) {
        guard old === connection else { return }
        if line == .sony {
            guard let (bytes, isLost) = Visca.Envelope.open(data) else { return }
            if isLost {
                number = 0
                old.send(content: Visca.Envelope.reset, completion: .idempotent)
            }
            if let bytes { rest += bytes }
        } else { rest += data }
        while let end = rest.firstIndex(of: 0xFF) {
            let answer = Visca.Answer(Array(rest[...end]))
            rest.removeFirst(end + 1)
            hear(answer)
        }
    }

    private func hear(_ answer: Visca.Answer?) {
        guard let answer else { return }
        // Of one that was heard before: it says nothing about the one that waits
        // now, which was taken for answered.
        if case .done(let place) = answer, let count = underWay[place], count > 0 {
            underWay[place] = count - 1
            return
        }
        if case .taken(let place) = answer { underWay[place, default: 0] += 1 }
        guard let waiting else { return }
        switch answer {
        case .value(let bytes) where waiting.isQuestion: waiting.done.resume(returning: bytes)
        // Whether it has arrived there is not waited for: a camera can take ten
        // seconds for its way.
        case .taken where !waiting.isQuestion, .done where !waiting.isQuestion: waiting.done.resume(returning: [])
        // Given up for a later one: of a command that was heard before.
        case .fault(4): return
        case .fault: waiting.done.resume(throwing: CameraFault(kind: .refused))
        default: return
        }
        self.waiting = nil
    }

    /// One after the other. `patience`: a stop has to come through soon.
    @discardableResult
    private func say(_ bytes: [UInt8], patience: Double = 1.2) async throws -> [UInt8] {
        let before = turn
        let mine = Task { () async -> Result<[UInt8], any Error> in
            await before?.value
            do { return .success(try await self.tell(bytes, patience)) } catch { return .failure(error) }
        }
        turn = Task { _ = await mine.value }
        return try await mine.value.get()
    }

    private func tell(_ bytes: [UInt8], _ patience: Double) async throws -> [UInt8] {
        try await connect()
        guard let connection else { throw CameraFault(kind: .silent) }
        asked += 1
        let mine = asked
        number &+= 1
        let data = line == .sony ? Visca.Envelope.wrap(bytes, number) : Data(bytes)
        let late = Task {
            try await Task.sleep(for: .seconds(patience))
            self.tooLate(mine)
        }
        defer { late.cancel() }
        return try await withCheckedThrowingContinuation { done in
            waiting = (bytes.count > 1 && bytes[1] == 0x09, done)
            connection.send(content: data, completion: .contentProcessed { _ in })
        }
    }

    private func tooLate(_ which: Int) { if which == asked { fail(.init(kind: .silent)) } }

    // MARK: - What it can do

    func open() async throws -> CameraPowers {
        try await connect()
        var out = CameraPowers()
        // The first question tells whether somebody is there.
        do {
            _ = try await say(Visca.ask(0x04, 0x47), patience: 3)
            (out.zooms, out.focuses) = (true, true)
        } catch let fault as CameraFault where fault.kind == .refused {}
        out.moves = (try? await say(Visca.ask(0x06, 0x12))) != nil
        // It takes the commands even when it does not tell where it is.
        out.remembers = true
        for dial in CameraDial.allCases {
            guard let (code, range) = Visca.dial(dial), let answer = try? await say(Visca.ask(0x04, code), patience: 0.6), !answer.isEmpty else { continue }
            let now = Double(Visca.value(answer.suffix(2)))
            out.dials[dial] = .init(low: range.lowerBound, high: max(range.upperBound, now))
        }
        for (which, code) in Self.switches where (try? await say(Visca.ask(0x04, code), patience: 0.6)) != nil { out.switches.insert(which) }
        out.pushes = out.switches.contains(.autoWhite) ? [.white] : []
        if out.switches.contains(.autoFocus) { out.pushes.insert(.focus) }
        return out
    }

    private static let switches: [(CameraSwitch, UInt8)] = [(.autoFocus, 0x38), (.autoExposure, 0x39), (.autoWhite, 0x35), (.backlight, 0x33)]

    func status() async throws -> CameraStatus {
        var out = CameraStatus()
        for dial in CameraDial.allCases {
            guard let code = Visca.dial(dial)?.code, let answer = try? await say(Visca.ask(0x04, code)), !answer.isEmpty else { continue }
            out.dials[dial] = Double(Visca.value(answer.suffix(2)))
        }
        // Switched off its number means nothing: 7 is the middle.
        if out.dials[.compensation] != nil, let mode = try? await say(Visca.ask(0x04, 0x3E), patience: 0.6), mode.last == 3 { out.dials[.compensation] = 7 }
        for (which, code) in Self.switches {
            guard let answer = try? await say(Visca.ask(0x04, code)).last else { continue }
            out.switches[which] = switch which { case .autoFocus, .backlight: answer == 2; case .autoExposure: answer == 0; case .autoWhite: answer == 0 || answer == 4 }
        }
        return out
    }

    // MARK: - Doing it

    func move(pan: Double, tilt: Double) async throws {
        try await order(Visca.drive(pan: pan, tilt: tilt), isStop: abs(pan) < 0.02 && abs(tilt) < 0.02)
    }
    func zoom(_ speed: Double) async throws {
        try await order(Visca.zoom(speed), isStop: abs(speed) < 0.02)
    }
    func focus(_ speed: Double) async throws {
        try await order(Visca.focus(speed), isStop: abs(speed) < 0.02)
    }
    /// Over UDP a stop can be lost, and the camera would turn to its end: it is
    /// said twice, also when nobody has answered the first time.
    private func order(_ bytes: [UInt8], isStop: Bool) async throws {
        if isStop, line != .tcp { _ = try? await say(bytes, patience: 0.5) }
        try await say(bytes, patience: 0.5)
    }
    func home() async throws { try await say(Visca.home) }
    func set(_ dial: CameraDial, _ value: Double) async throws {
        guard let bytes = Visca.set(dial, Int(value.rounded())) else { throw CameraFault(kind: .refused) }
        // Once for each line, and not every camera knows it.
        if dial == .compensation, !isCompensating {
            _ = try? await say(Visca.compensates)
            isCompensating = true
        }
        try await say(bytes)
    }
    func turn(_ which: CameraSwitch, _ isOn: Bool) async throws { try await say(Visca.turn(which, isOn)) }
    func push(_ push: CameraPush) async throws { for bytes in Visca.push(push) { try await say(bytes) } }

    /// Its places are read, so that those in the camera stay as they are for the
    /// remote control in the drawer.
    func remember(_ slot: Int, over old: CameraPlace?) async throws -> CameraPlace {
        if let place = try? await say(Visca.ask(0x06, 0x12)), place.count == 8, let zoom = try? await say(Visca.ask(0x04, 0x47)), zoom.count == 4 {
            // Only one that was set by hand is worth keeping.
            var focus: Int?
            if let mode = try? await say(Visca.ask(0x04, 0x38)), mode.last == 3, let answer = try? await say(Visca.ask(0x04, 0x48)), answer.count == 4 { focus = Visca.value(answer) }
            return .position(pan: Visca.signed(Visca.value(place[0..<4])), tilt: Visca.signed(Visca.value(place[4..<8])), zoom: Visca.value(zoom), focus: focus)
        }
        try await say(Visca.memory(slot, sets: true))
        return .memory(slot)
    }

    func go(to place: CameraPlace, speed: Double) async throws {
        switch place {
        case .position(let pan, let tilt, let zoom, let focus):
            try await say(Visca.place(pan: pan, tilt: tilt, speed: speed))
            try await say(Visca.zoom(to: zoom))
            if let focus {
                try await say(Visca.turn(.autoFocus, false))
                try await say(Visca.focus(to: focus))
            } else {
                // The place before it may have been focused by hand. One that
                // has no autofocus refuses.
                _ = try? await say(Visca.turn(.autoFocus, true))
            }
        case .memory(let slot): try await say(Visca.memory(slot, sets: false))
        case .token: throw CameraFault(kind: .refused)
        }
    }

    func close() {
        connection?.cancel()
        connection = nil
        fail(.init(kind: .silent))
    }
}
