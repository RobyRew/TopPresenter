//
//  RTMPSender.swift
//  TopPresenter
//
//  One connection to one platform. It lives until it breaks or is closed;
//  whoever holds it makes a new one to try again.
//

import Foundation
import Network

/// Where a stream goes: the address a platform gives, and the key.
nonisolated struct RTMPAddress: Equatable, Sendable {
    var isSecure: Bool
    var host: String
    var port: UInt16
    var app: String
    var key: String

    /// The address without its key, as the server wants to hear it.
    var url: String {
        let usual: UInt16 = isSecure ? 443 : 1935
        return "\(isSecure ? "rtmps" : "rtmp")://\(host)\(port == usual ? "" : ":\(port)")/\(app)"
    }

    /// Without a key of its own, the last part of the address is taken for it:
    /// some give both in one line.
    init?(_ address: String, key: String) {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines), key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URLComponents(string: address), let scheme = url.scheme?.lowercased(), ["rtmp", "rtmps"].contains(scheme),
              let host = url.host, !host.isEmpty else { return nil }
        isSecure = scheme == "rtmps"
        self.host = host
        port = url.port.flatMap(UInt16.init(exactly:)) ?? (isSecure ? 443 : 1935)
        var path = url.path.split(separator: "/").map(String.init)
        let query = url.percentEncodedQuery.map { "?" + $0 } ?? ""
        if key.isEmpty {
            guard path.count > 1, let last = path.popLast() else { return nil }
            self.key = last + query
            app = path.joined(separator: "/")
        } else {
            self.key = key
            app = path.joined(separator: "/") + query
        }
        guard !app.isEmpty else { return nil }
    }
}

actor RTMPSender {
    enum Fault: Error, Equatable {
        /// Nobody answered, or not in time.
        case unreachable
        /// The server said no: a wrong key, most of the time.
        case refused(String)
        /// It was there, and is not any more.
        case ended
    }

    private let address: RTMPAddress
    private let connection: NWConnection
    private var reader = RTMPReader()
    private var answers: [Double: CheckedContinuation<[AMFValue], any Error>] = [:]
    private var started: CheckedContinuation<Void, any Error>?
    private var ending: [CheckedContinuation<Void, any Error>] = []
    private var fault: Fault?
    private var number = 0.0
    private var stream: UInt32 = 0
    private var isPublishing = false

    /// What was read, for a server that wants to be told now and then.
    private var received = 0, told = 0, window = 0

    private static let size = 4096
    /// Handed to the network and not gone yet.
    private var waiting = 0
    /// Two seconds of picture: more than that, and people would see the past.
    private let most: Int
    private var begin: Double?
    private var sentPicture: Data?, sentSound: Data?
    private var needsKey = true

    /// Bytes on their way since the beginning, and pictures left out because the
    /// line was too slow.
    private(set) var sent = 0
    private(set) var dropped = 0

    init(_ address: RTMPAddress, bits: Int) {
        (self.address, self.bits) = (address, bits)
        most = max(bits / 8 * 2, 256_000)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        // While pictures are on their way nothing is asked: a cable that was
        // pulled would be noticed after minutes.
        tcp.connectionDropTime = 15
        connection = NWConnection(host: .init(address.host), port: .init(rawValue: address.port) ?? 1935,
                                  using: NWParameters(tls: address.isSecure ? .init() : nil, tcp: tcp))
    }

    // MARK: - Coming on

    /// Ends when the server takes the stream. `picture`, `sound`: told to it
    /// beforehand.
    func open(_ picture: PictureFormat, _ sound: SoundFormat) async throws {
        let late = Task {
            try await Task.sleep(for: .seconds(15))
            end(.unreachable)
        }
        defer { late.cancel() }
        try await withTaskCancellationHandler {
            try await connect()
            try await shakeHands()
            Task { await self.listen() }
            try await publish(picture, sound)
        } onCancel: { connection.cancel() }
    }

    private func connect() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            let once = Once(done)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.resume(.success(()))
                // Not there now: the one who holds this tries again by itself.
                case .waiting, .failed, .cancelled: once.resume(.failure(Fault.unreachable))
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: Task { await self?.end(.ended) }
            default: break
            }
        }
    }

    private func shakeHands() async throws {
        var hello = Data([3])
        hello.append(contentsOf: [UInt8](repeating: 0, count: 8))
        hello.append(contentsOf: (0..<1528).map { _ in UInt8.random(in: 0...255) })
        write(hello)
        var answer = Data()
        while answer.count < 3073 { answer.append(try await read()) }
        guard answer.first == 3 else { throw Fault.refused("RTMP \(answer.first ?? 0)") }
        // Theirs goes back to them as it came.
        write(Data(answer.dropFirst().prefix(1536)))
        if answer.count > 3073 { try take(Data(answer.dropFirst(3073))) }
    }

    private func publish(_ picture: PictureFormat, _ sound: SoundFormat) async throws {
        var size = Data()
        size.append(bigEndian: UInt32(Self.size))
        // Written while the other side still reads pieces of 128.
        write(RTMPMessage(kind: RTMPMessage.Kind.chunkSize, lane: 2, body: size).chunks(of: 128))
        _ = try await ask("connect", [.object([
            .init("app", .string(address.app)), .init("type", .string("nonprivate")),
            .init("flashVer", .string("FMLE/3.0 (compatible; TopPresenter)")), .init("tcUrl", .string(address.url)),
        ])])
        // Some servers free a name that is still taken by a connection that
        // broke; the others do not mind.
        tell("releaseStream", [.null, .string(address.key)])
        tell("FCPublish", [.null, .string(address.key)])
        let answer = try await ask("createStream", [.null])
        stream = UInt32(exactly: answer.dropFirst().first?.number ?? 1) ?? 1
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            if let fault { return done.resume(throwing: fault) }
            started = done
            tell("publish", [.null, .string(address.key), .string("live")], stream: stream, lane: 4)
        }
        send(RTMPMessage(kind: RTMPMessage.Kind.data, stream: stream, lane: 4, body: AMFValue.data([
            .string("@setDataFrame"), .string("onMetaData"),
            .list([
                .init("width", .number(Double(picture.width))), .init("height", .number(Double(picture.height))),
                .init("framerate", .number(Double(picture.rate))), .init("videocodecid", .number(7)),
                .init("videodatarate", .number(Double(picture.bits) / 1000)), .init("audiocodecid", .number(10)),
                .init("audiodatarate", .number(Double(sound.bits) / 1000)), .init("audiosamplerate", .number(Double(sound.rate))),
                .init("audiosamplesize", .number(16)), .init("stereo", .bool(sound.channels == 2)), .init("encoder", .string("TopPresenter")),
            ]),
        ])))
        isPublishing = true
    }

    // MARK: - Pictures and sound

    func send(_ packet: StreamPacket) {
        guard isPublishing, fault == nil else { return }
        switch packet {
        case .picture(let data, let setup, let time, let isKey):
            // The line does not keep up: everything until the next whole picture
            // is left out, since the ones between cannot be drawn without it.
            if waiting > most { needsKey = true }
            guard !needsKey || (isKey && waiting < most / 2) else { return dropped += begin == nil ? 0 : 1 }
            needsKey = false
            let begin = begin ?? time
            self.begin = begin
            if setup != sentPicture {
                sentPicture = setup
                sendMedia(RTMPMessage.Kind.picture, time - begin, [0x17, 0, 0, 0, 0], setup)
            }
            sendMedia(RTMPMessage.Kind.picture, time - begin, [isKey ? 0x17 : 0x27, 1, 0, 0, 0], data)
        case .sound(let data, let setup, let time):
            // Sound before the first picture would begin the stream in the dark.
            guard let begin, time >= begin, waiting < most * 2 else { return }
            if setup != sentSound {
                sentSound = setup
                sendMedia(RTMPMessage.Kind.sound, time - begin, [0xAF, 0], setup)
            }
            sendMedia(RTMPMessage.Kind.sound, time - begin, [0xAF, 1], data)
        }
    }

    private func sendMedia(_ kind: UInt8, _ time: Double, _ head: [UInt8], _ data: Data) {
        var body = Data(capacity: head.count + data.count)
        body.append(contentsOf: head)
        body.append(data)
        // 32 bits of milliseconds begin anew after 49 days.
        let time = UInt32(truncatingIfNeeded: Int64((max(time, 0) * 1000).rounded()))
        send(RTMPMessage(kind: kind, time: time, stream: stream, lane: kind == RTMPMessage.Kind.sound ? 5 : 6, body: body))
    }

    // MARK: - How it is doing

    private var report: NWConnection.PendingDataTransferReport?
    private let bits: Int

    /// Since it was asked last.
    func measured() async -> (trip: Double?, resent: Double, waiting: Double) {
        let waiting = Double(waiting * 8) / Double(max(bits, 1))
        guard fault == nil else { return (nil, 0, waiting) }
        let last = report
        report = connection.startDataTransferReport()
        guard let last else { return (nil, 0, waiting) }
        let found = await withCheckedContinuation { (done: CheckedContinuation<NWConnection.DataTransferReport, Never>) in last.collect(queue: .global(qos: .utility)) { done.resume(returning: $0) } }
        guard let path = found.pathReports.first else { return (nil, 0, waiting) }
        // Inside one Mac nothing is lost. What is sent again there are the
        // probes of macOS, when the answer of a busy Mac takes a moment.
        let sent = path.sentTransportByteCount, again = connection.currentPath?.usesInterfaceType(.loopback) == true ? 0 : path.retransmittedTransportByteCount
        return (path.transportSmoothedRTT > 0 ? path.transportSmoothedRTT : nil, sent > 0 ? min(Double(again) / Double(sent), 1) : 0, waiting)
    }

    // MARK: - Going off

    /// Ends when the connection does, and says why.
    func untilEnd() async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            if let fault { done.resume(throwing: fault) } else { ending.append(done) }
        }
    }

    /// Says goodbye, so that the platform does not wait for more.
    func close() async {
        if isPublishing, fault == nil {
            isPublishing = false
            tell("FCUnpublish", [.null, .string(address.key)])
            tell("deleteStream", [.null, .number(Double(stream))])
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                let once = Once(done)
                connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in once.resume(.success(())) })
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    once.resume(.success(()))
                }
            }
        }
        end(.ended)
    }

    private func end(_ fault: Fault) {
        guard self.fault == nil else { return }
        self.fault = fault
        isPublishing = false
        connection.cancel()
        for answer in answers.values { answer.resume(throwing: fault) }
        answers = [:]
        started?.resume(throwing: fault)
        started = nil
        for end in ending { end.resume(throwing: fault) }
        ending = []
    }

    // MARK: - Talking

    private func ask(_ name: String, _ values: [AMFValue]) async throws -> [AMFValue] {
        try await withCheckedThrowingContinuation { done in
            if let fault { return done.resume(throwing: fault) }
            tell(name, values)
            answers[number] = done
        }
    }

    private func tell(_ name: String, _ values: [AMFValue], stream: UInt32 = 0, lane: UInt8 = 3) {
        number += 1
        send(RTMPMessage(kind: RTMPMessage.Kind.command, stream: stream, lane: lane, body: AMFValue.data([.string(name), .number(number)] + values)))
    }

    private func send(_ message: RTMPMessage) { write(message.chunks(of: Self.size)) }

    private func write(_ data: Data) {
        waiting += data.count
        sent += data.count
        connection.send(content: data, completion: .contentProcessed { [weak self] _ in Task { await self?.went(data.count) } })
    }

    private func went(_ count: Int) { waiting -= count }

    private func read() async throws -> Data {
        let data: Data = try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isOver, fault in
                if let data, !data.isEmpty { done.resume(returning: data) } else { done.resume(throwing: fault == nil && !isOver ? Fault.unreachable : Fault.ended) }
            }
        }
        received += data.count
        return data
    }

    private func listen() async {
        do {
            while fault == nil {
                try take(try await read())
                if window > 0, received - told > window / 2 {
                    told = received
                    var body = Data()
                    body.append(bigEndian: UInt32(truncatingIfNeeded: received))
                    send(RTMPMessage(kind: RTMPMessage.Kind.acknowledged, lane: 2, body: body))
                }
            }
        } catch { end(.ended) }
    }

    private func take(_ data: Data) throws {
        for message in try reader.take(data) { hear(message) }
    }

    private func hear(_ message: RTMPMessage) {
        var body = ByteReader(message.body)
        switch message.kind {
        case RTMPMessage.Kind.window: window = Int(body.integer(UInt32.self) ?? 0)
        case RTMPMessage.Kind.control:
            // "Are you there?"
            guard body.integer(UInt16.self) == 6, let time = body.bytes(4) else { return }
            var answer = Data([0, 7])
            answer.append(time)
            send(RTMPMessage(kind: RTMPMessage.Kind.control, lane: 2, body: answer))
        case RTMPMessage.Kind.command: hear(AMFValue.read(message.body))
        default: break
        }
    }

    private func hear(_ values: [AMFValue]) {
        guard let name = values.first?.text else { return }
        switch name {
        case "_result", "_error":
            guard let number = values.dropFirst().first?.number, let answer = answers.removeValue(forKey: number) else { return }
            if name == "_result" { answer.resume(returning: Array(values.dropFirst(2))) } else { end(.refused(Self.reason(values)), answer) }
        case "onStatus":
            let status = values.last
            if status?["code"]?.text == "NetStream.Publish.Start" {
                started?.resume()
                started = nil
            } else if status?["level"]?.text == "error" {
                end(.refused(Self.reason(values)))
            }
        case "close": end(.ended)
        default: break
        }
    }

    private func end(_ fault: Fault, _ answer: CheckedContinuation<[AMFValue], any Error>) {
        answer.resume(throwing: fault)
        end(fault)
    }

    /// The server's own words: they name what is wrong better than anything that
    /// could be made up here.
    private static func reason(_ values: [AMFValue]) -> String {
        values.lazy.compactMap { $0["description"]?.text ?? $0["code"]?.text }.first ?? ""
    }
}
