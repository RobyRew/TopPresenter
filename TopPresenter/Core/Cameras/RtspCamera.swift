//
//  RtspCamera.swift
//  TopPresenter
//
//  The picture of a camera on the network: asked for over RTSP, taken over the
//  same line, and decoded by the video chip.
//

import CoreMedia
import CoreVideo
import Foundation
import Network
import VideoToolbox

nonisolated enum VideoCoding: Equatable, Sendable { case h264, hevc }

/// What the camera says about its picture before it sends it.
nonisolated struct RtspTrack: Equatable, Sendable {
    var coding: VideoCoding
    var payload: UInt8
    var control = ""
    /// What a decoder has to know first, when it is told here already.
    var sets: [Data] = []

    init?(_ description: String) {
        // The address and the sets may stand before the line that says what it is.
        var isVideo = false, found: RtspTrack?, held = (control: "", sets: [Data]())
        for line in description.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("m=") {
                if found != nil { break }
                isVideo = line.hasPrefix("m=video")
            } else if isVideo, let match = line.wholeMatch(of: /a=rtpmap:(\d+) ([A-Za-z0-9]+)\/90000.*/), let payload = UInt8(match.1) {
                switch match.2.uppercased() {
                case "H264": found = Self(coding: .h264, payload: payload)
                case "H265", "HEVC": found = Self(coding: .hevc, payload: payload)
                default: break
                }
                found?.control = held.control
                found?.sets = held.sets
            } else if isVideo, line.hasPrefix("a=control:") {
                let control = String(line.dropFirst(10))
                if found == nil { held.control = control } else { found?.control = control }
            } else if isVideo, line.hasPrefix("a=fmtp:") {
                let sets = line.matches(of: /sprop-(?:parameter-sets|vps|sps|pps)=([^;\s]+)/).flatMap { $0.1.split(separator: ",") }.compactMap { Data(base64Encoded: Self.padded(String($0))) }
                if found == nil { held.sets = sets } else { found?.sets = sets }
            }
        }
        guard let found else { return nil }
        self = found
    }

    private init(coding: VideoCoding, payload: UInt8) { (self.coding, self.payload) = (coding, payload) }
    private static func padded(_ text: String) -> String { text + String(repeating: "=", count: (4 - text.count % 4) % 4) }
}

/// Puts the pieces of a picture together again.
nonisolated struct RtpPictures {
    let coding: VideoCoding
    private var units: [Data] = []
    private var part: Data?
    private var time: UInt32?
    private var last: UInt16?
    /// Something was lost: until the next whole picture there is nothing to be
    /// decoded.
    private(set) var isBroken = true

    init(_ coding: VideoCoding) { self.coding = coding }

    struct Picture: Equatable {
        /// Without their lengths.
        var units: [Data]
        var isKey: Bool
        /// Ninety thousand a second.
        var time: UInt32
    }

    static func kind(_ unit: Data, _ coding: VideoCoding) -> Int {
        guard let first = unit.first else { return -1 }
        return coding == .h264 ? Int(first & 0x1F) : Int(first >> 1 & 0x3F)
    }
    static func isKey(_ kind: Int, _ coding: VideoCoding) -> Bool { coding == .h264 ? kind == 5 : (16...21).contains(kind) }
    static func isSet(_ kind: Int, _ coding: VideoCoding) -> Bool { coding == .h264 ? kind == 7 || kind == 8 : (32...34).contains(kind) }

    mutating func take(_ packet: Data, payload: UInt8) -> [Picture] {
        let packet = Data(packet)
        guard packet.count > 12, packet[0] >> 6 == 2, packet[1] & 0x7F == payload else { return [] }
        let isLast = packet[1] & 0x80 != 0, number = UInt16(packet[2]) << 8 | UInt16(packet[3]), now = packet[4..<8].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        var begin = 12 + Int(packet[0] & 0x0F) * 4, end = packet.count
        if packet[0] & 0x10 != 0 {
            guard packet.count >= begin + 4 else { return [] }
            begin += 4 + (Int(packet[begin + 2]) << 8 | Int(packet[begin + 3])) * 4
        }
        if packet[0] & 0x20 != 0 { end -= Int(packet[packet.count - 1]) }
        guard end > begin else { return [] }
        var out: [Picture] = []
        // Some never mark the last piece: the next picture ends this one.
        if let time, time != now, let picture = close() { out.append(picture) }
        if let last, number != last &+ 1 { (isBroken, part, units) = (true, nil, []) }
        (last, time) = (number, now)
        open(packet[begin..<end])
        if isLast, let picture = close() { out.append(picture) }
        return out
    }

    private mutating func open(_ body: Data) {
        let kind = Self.kind(body, coding), begin = body.startIndex
        switch (coding, kind) {
        case (.h264, 24), (.hevc, 48):
            // Several small ones, each after its length.
            var at = begin + (coding == .h264 ? 1 : 2)
            while at + 2 <= body.endIndex {
                let size = Int(body[at]) << 8 | Int(body[at + 1])
                guard size > 0, at + 2 + size <= body.endIndex else { break }
                units.append(Data(body[(at + 2)..<(at + 2 + size)]))
                at += 2 + size
            }
        case (.h264, 28):
            guard body.count > 2 else { return }
            piece(body[begin + 1], Data([body[begin] & 0xE0 | body[begin + 1] & 0x1F]), body[(begin + 2)...])
        case (.hevc, 49):
            guard body.count > 3 else { return }
            piece(body[begin + 2], Data([body[begin] & 0x81 | (body[begin + 2] & 0x3F) << 1, body[begin + 1]]), body[(begin + 3)...])
        default: units.append(Data(body))
        }
    }

    /// A large one, cut into pieces.
    private mutating func piece(_ mark: UInt8, _ head: Data, _ body: Data) {
        if mark & 0x80 != 0 { part = head }
        guard part != nil else { return }
        part?.append(body)
        if mark & 0x40 != 0, let whole = part {
            units.append(whole)
            part = nil
        }
    }

    private mutating func close() -> Picture? {
        defer { (units, part) = ([], nil) }
        guard !units.isEmpty, let time else { return nil }
        let isKey = units.contains { Self.isKey(Self.kind($0, coding), coding) }
        if isKey { isBroken = false }
        // The sets alone, before the picture they belong to.
        let isSets = units.allSatisfy { Self.isSet(Self.kind($0, coding), coding) }
        guard !isBroken || isSets else { return nil }
        return Picture(units: units, isKey: isKey, time: time)
    }
}

/// Decodes in the order they come, and gives each picture at once.
nonisolated final class PictureDecoder {
    private let coding: VideoCoding
    private let take: @Sendable (CVPixelBuffer) -> Void
    private var sets: [Int: Data] = [:]
    private var format: CMVideoFormatDescription?
    private var session: VTDecompressionSession?

    init(_ coding: VideoCoding, sets: [Data], take: @escaping @Sendable (CVPixelBuffer) -> Void) {
        (self.coding, self.take) = (coding, take)
        for set in sets { self.sets[RtpPictures.kind(set, coding)] = set }
    }

    deinit { if let session { VTDecompressionSessionInvalidate(session) } }

    func decode(_ picture: RtpPictures.Picture) {
        for unit in picture.units {
            let kind = RtpPictures.kind(unit, coding)
            guard RtpPictures.isSet(kind, coding), sets[kind] != unit else { continue }
            sets[kind] = unit
            // Another size.
            (format, session) = (nil, nil)
        }
        let units = picture.units.filter { !RtpPictures.isSet(RtpPictures.kind($0, coding), coding) }
        guard !units.isEmpty, let session = ready(), let format else { return }
        var data = Data()
        for unit in units {
            data.append(contentsOf: (0..<4).reversed().map { UInt8(truncatingIfNeeded: unit.count >> ($0 * 8)) })
            data.append(unit)
        }
        guard let block = try? CMBlockBuffer(length: data.count), (try? data.withUnsafeBytes { try block.replaceDataBytes(with: $0) }) != nil else { return }
        var sample: CMSampleBuffer?, size = data.count
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(value: CMTimeValue(picture.time), timescale: 90_000), decodeTimeStamp: .invalid)
        guard CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                        sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample) == noErr, let sample else { return }
        let take = take
        let status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [._1xRealTimePlayback], infoFlagsOut: nil) { status, _, picture, _, _ in
            if status == noErr, let picture { take(picture) }
        }
        // After the Mac slept the session is gone.
        if status == kVTInvalidSessionErr { self.session = nil }
    }

    private func ready() -> VTDecompressionSession? {
        if let session { return session }
        let kinds = coding == .h264 ? [7, 8] : [32, 33, 34], all = kinds.compactMap { sets[$0] }
        guard all.count == kinds.count else { return nil }
        // They have to lie still while the description is made.
        let bytes = all.map { data -> UnsafeMutablePointer<UInt8> in
            let place = UnsafeMutablePointer<UInt8>.allocate(capacity: data.count)
            data.copyBytes(to: place, count: data.count)
            return place
        }
        defer { bytes.forEach { $0.deallocate() } }
        let pointers = bytes.map { UnsafePointer($0) }, sizes = all.map(\.count)
        var made: CMVideoFormatDescription?
        let status = coding == .h264
            ? CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: all.count, parameterSetPointers: pointers, parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &made)
            : CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: nil, parameterSetCount: all.count, parameterSetPointers: pointers, parameterSetSizes: sizes, nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &made)
        guard status == noErr, let made else { return nil }
        let picture: [CFString: Any] = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferMetalCompatibilityKey: true,
                                        kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary]
        var new: VTDecompressionSession?
        guard VTDecompressionSessionCreate(allocator: nil, formatDescription: made, decoderSpecification: nil, imageBufferAttributes: picture as CFDictionary, outputCallback: nil,
                                           decompressionSessionOut: &new) == noErr, let new else { return nil }
        VTSessionSetProperty(new, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        (format, session) = (made, new)
        return new
    }
}

nonisolated enum RtspCamera {
    /// The address without a name and a password in it, and those by
    /// themselves.
    static func address(_ text: String) -> (url: URL, login: DeviceLogin?)? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: text.contains("://") ? text : "rtsp://" + text), parts.scheme?.lowercased() == "rtsp", parts.host?.isEmpty == false else { return nil }
        let login = parts.user.map { DeviceLogin(name: $0, password: parts.password ?? "") }
        (parts.user, parts.password) = (nil, nil)
        return parts.url.map { ($0, login) }
    }

    /// Sends pictures until the line breaks or it is cancelled.
    @concurrent
    static func read(_ url: URL, _ login: DeviceLogin, begun: @escaping @Sendable () -> Void, take: @escaping @Sendable (CVPixelBuffer) -> Void) async throws {
        guard let host = url.host() else { throw CameraFault(kind: .silent) }
        let connection = try await DeviceTalk.connect(host, UInt16(exactly: url.port ?? 554) ?? 554)
        defer { connection.cancel() }
        let heard = Moment()
        let watch = Task {
            // A camera without power says nothing at all, and one that has no
            // place left takes the line and does not answer.
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(2))
                if heard.value.timeIntervalSinceNow < -6 {
                    heard.isOver = true
                    return connection.cancel()
                }
            }
        }
        defer { watch.cancel() }
        do { try await read(url, login, connection, heard, begun: begun, take: take) } catch { throw heard.isOver ? CameraFault(kind: .silent) : error }
    }

    private static func read(_ url: URL, _ login: DeviceLogin, _ connection: NWConnection, _ heard: Moment, begun: @escaping @Sendable () -> Void, take: @escaping @Sendable (CVPixelBuffer) -> Void) async throws {
        try await withTaskCancellationHandler {
            var talk = Talk(connection, login)
            let about = try await talk.ask("DESCRIBE", url.absoluteString, ["Accept": "application/sdp"])
            heard.value = .now
            guard let track = RtspTrack(String(decoding: about.body, as: UTF8.self)) else {
                throw CameraFault(kind: .unsuitable, text: String(localized: "This camera sends no picture in H.264 or H.265.", comment: "Error — picture of a camera"))
            }
            let base = about["content-base"] ?? about["content-location"] ?? url.absoluteString
            let control = track.control.lowercased().hasPrefix("rtsp://") ? track.control : track.control.isEmpty || track.control == "*" ? base : (base.hasSuffix("/") ? base : base + "/") + track.control
            let set = try await talk.ask("SETUP", control, ["Transport": "RTP/AVP/TCP;unicast;interleaved=0-1"])
            heard.value = .now
            // `12345678;timeout=60`
            let session = set["session"]?.split(separator: ";").first.map(String.init) ?? "", patience = set["session"]?.firstMatch(of: /timeout=(\d+)/).flatMap { Double($0.1) } ?? 60
            _ = try await talk.ask("PLAY", base, ["Session": session, "Range": "npt=0.000-"])
            var pictures = RtpPictures(track.coding), told = Date.now
            heard.value = .now
            let decoder = PictureDecoder(track.coding, sets: track.sets, take: take)
            begun()
            while !Task.isCancelled {
                while let packet = talk.packet() { if packet.channel == 0 { for picture in pictures.take(packet.data, payload: track.payload) { decoder.decode(picture) } } }
                if told.timeIntervalSinceNow < -min(patience / 2, 25) {
                    told = .now
                    talk.tell("GET_PARAMETER", base, ["Session": session])
                }
                try await talk.more()
                heard.value = .now
            }
        } onCancel: { connection.cancel() }
    }

    /// When something came last, for the one that watches.
    private final class Moment: @unchecked Sendable {
        private let lock = NSLock()
        private var time = Date.now
        private var ended = false
        /// The line was cut for its silence.
        var isOver: Bool {
            get { lock.withLock { ended } }
            set { lock.withLock { ended = newValue } }
        }
        var value: Date {
            get { lock.withLock { time } }
            set { lock.withLock { time = newValue } }
        }
    }

    struct Talk {
        private let connection: NWConnection
        private let login: DeviceLogin
        private var data = Data()
        private var number = 0
        private var challenge: [String]?

        init(_ connection: NWConnection, _ login: DeviceLogin) { (self.connection, self.login) = (connection, login) }

        mutating func tell(_ method: String, _ url: String, _ heads: [String: String]) {
            number += 1
            var text = "\(method) \(url) RTSP/1.0\r\nCSeq: \(number)\r\nUser-Agent: TopPresenter\r\n"
            if let challenge, let answer = login.answer(to: challenge, method: method, path: url) { text += "Authorization: \(answer)\r\n" }
            for (name, value) in heads.sorted(by: { $0.key < $1.key }) { text += "\(name): \(value)\r\n" }
            connection.send(content: Data((text + "\r\n").utf8), completion: .idempotent)
        }

        mutating func ask(_ method: String, _ url: String, _ heads: [String: String]) async throws -> TextAnswer {
            tell(method, url, heads)
            while true {
                // Pictures can come before the answer to PLAY.
                if data.first == UInt8(ascii: "$") {
                    if packet() == nil { try await more() }
                    continue
                }
                guard let answer = TextAnswer.read(from: &data) else {
                    try await more()
                    continue
                }
                if answer.status == 401, challenge == nil, let asked = answer.heads["www-authenticate"], !login.isEmpty {
                    challenge = asked
                    tell(method, url, heads)
                    continue
                }
                if answer.status == 401 { throw CameraFault(kind: .password) }
                guard answer.status == 200 else {
                    throw CameraFault(kind: .refused, text: String(localized: "The camera does not give this picture (\(answer.status)).", comment: "Error — picture of a camera, with a number"))
                }
                return answer
            }
        }

        mutating func more() async throws {
            guard let new = try await DeviceTalk.receive(connection) else { throw CameraFault(kind: .silent) }
            data.append(new)
            guard data.count < 16_000_000 else { throw CameraFault(kind: .silent) }
        }

        /// `$`, the channel, the length, the piece. Between them, answers.
        mutating func packet() -> (channel: UInt8, data: Data)? {
            while let first = data.first {
                guard first == UInt8(ascii: "$") else {
                    if TextAnswer.read(from: &data) == nil { return nil }
                    continue
                }
                let begin = data.startIndex
                guard data.count >= 4 else { return nil }
                let size = Int(data[begin + 2]) << 8 | Int(data[begin + 3])
                guard data.count >= 4 + size else { return nil }
                let out = (data[begin + 1], Data(data[(begin + 4)..<(begin + 4 + size)]))
                data = data.dropFirst(4 + size)
                return out
            }
            // What was read is given back.
            data = Data()
            return nil
        }
    }
}
