//
//  RTMPMessages.swift
//  TopPresenter
//
//  The parts of RTMP a sender needs: values written as AMF0, and messages cut
//  into chunks and put together again. Nothing here touches the network.
//

import Foundation

/// A value as Flash wrote it (AMF0).
nonisolated enum AMFValue: Equatable, Sendable {
    struct Field: Equatable, Sendable {
        var name: String
        var value: AMFValue
        init(_ name: String, _ value: AMFValue) { (self.name, self.value) = (name, value) }
    }
    case number(Double)
    case bool(Bool)
    case string(String)
    case object([Field])
    /// An object that says how many fields it has: what `onMetaData` carries.
    case list([Field])
    case null

    subscript(_ name: String) -> AMFValue? {
        switch self {
        case .object(let fields), .list(let fields): fields.first { $0.name == name }?.value
        default: nil
        }
    }
    var text: String? { if case .string(let text) = self { text } else { nil } }
    var number: Double? { if case .number(let number) = self { number } else { nil } }

    func write(into data: inout Data) {
        switch self {
        case .number(let number):
            data.append(0)
            data.append(bigEndian: number.bitPattern)
        case .bool(let bool): data.append(contentsOf: [1, bool ? 1 : 0])
        case .string(let text):
            if text.utf8.count > Int(UInt16.max) {
                data.append(12)
                data.append(bigEndian: UInt32(text.utf8.count))
                data.append(contentsOf: text.utf8)
            } else {
                data.append(2)
                Self.write(name: text, into: &data)
            }
        case .object(let fields):
            data.append(3)
            Self.write(fields, into: &data)
        case .list(let fields):
            data.append(8)
            data.append(bigEndian: UInt32(fields.count))
            Self.write(fields, into: &data)
        case .null: data.append(5)
        }
    }

    private static func write(name: String, into data: inout Data) {
        let bytes = Array(name.utf8.prefix(Int(UInt16.max)))
        data.append(bigEndian: UInt16(bytes.count))
        data.append(contentsOf: bytes)
    }

    private static func write(_ fields: [Field], into data: inout Data) {
        for field in fields {
            write(name: field.name, into: &data)
            field.value.write(into: &data)
        }
        data.append(contentsOf: [0, 0, 9])
    }

    static func data(_ values: [AMFValue]) -> Data {
        var data = Data()
        for value in values { value.write(into: &data) }
        return data
    }

    /// As many as can be read: a kind that is not known ends the list.
    static func read(_ data: Data) -> [AMFValue] {
        var reader = ByteReader(data), values: [AMFValue] = []
        while let value = read(&reader, depth: 0) { values.append(value) }
        return values
    }

    private static func read(_ reader: inout ByteReader, depth: Int) -> AMFValue? {
        guard depth < 16, let kind = reader.byte() else { return nil }
        switch kind {
        case 0: return reader.integer(UInt64.self).map { .number(Double(bitPattern: $0)) }
        case 1: return reader.byte().map { .bool($0 != 0) }
        case 2: return reader.integer(UInt16.self).flatMap { reader.text(Int($0)) }.map { .string($0) }
        case 3: return fields(&reader, depth: depth).map { .object($0) }
        case 5, 6: return .null
        case 8:
            guard reader.integer(UInt32.self) != nil else { return nil }
            return fields(&reader, depth: depth).map { .list($0) }
        case 10:
            guard let count = reader.integer(UInt32.self) else { return nil }
            var items: [Field] = []
            for index in 0..<count {
                guard let value = read(&reader, depth: depth + 1) else { return nil }
                items.append(Field(String(index), value))
            }
            return .list(items)
        case 11: // A date: milliseconds, and a zone nobody uses.
            guard let bits = reader.integer(UInt64.self), reader.integer(UInt16.self) != nil else { return nil }
            return .number(Double(bitPattern: bits))
        case 12: return reader.integer(UInt32.self).flatMap { reader.text(Int($0)) }.map { .string($0) }
        default: return nil
        }
    }

    private static func fields(_ reader: inout ByteReader, depth: Int) -> [Field]? {
        var fields: [Field] = []
        while let length = reader.integer(UInt16.self) {
            if length == 0 {
                // An empty name with a 9 behind it is the end.
                return reader.byte() == 9 ? fields : nil
            }
            guard let name = reader.text(Int(length)), let value = read(&reader, depth: depth + 1) else { return nil }
            fields.append(Field(name, value))
        }
        return nil
    }
}

nonisolated struct ByteReader {
    private let data: Data
    private var place: Data.Index
    init(_ data: Data) { (self.data, place) = (data, data.startIndex) }

    var left: Int { data.endIndex - place }

    mutating func byte() -> UInt8? {
        guard left > 0 else { return nil }
        defer { place += 1 }
        return data[place]
    }

    mutating func bytes(_ count: Int) -> Data? {
        guard count >= 0, left >= count else { return nil }
        defer { place += count }
        return data[place..<place + count]
    }

    mutating func integer<T: FixedWidthInteger & UnsignedInteger>(_: T.Type) -> T? {
        bytes(T.bitWidth / 8).map { $0.reduce(T.zero) { ($0 << 8) | T($1) } }
    }

    mutating func text(_ count: Int) -> String? { bytes(count).map { String(decoding: $0, as: UTF8.self) } }
}

nonisolated extension Data {
    mutating func append(bigEndian value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
    /// The lower 24 bits.
    mutating func append(three value: UInt32) {
        append(contentsOf: [UInt8(truncatingIfNeeded: value >> 16), UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)])
    }
}

nonisolated struct RTMPMessage: Equatable, Sendable {
    enum Kind {
        static let chunkSize: UInt8 = 1, acknowledged: UInt8 = 3, control: UInt8 = 4, window: UInt8 = 5, bandwidth: UInt8 = 6
        static let sound: UInt8 = 8, picture: UInt8 = 9, data: UInt8 = 18, command: UInt8 = 20
    }
    var kind: UInt8
    var time: UInt32 = 0
    var stream: UInt32 = 0
    /// The lane it goes on: 2 for the protocol itself, 3 for commands.
    var lane: UInt8 = 3
    var body: Data

    /// Cut into pieces of `size`, each with its header.
    func chunks(of size: Int) -> Data {
        var out = Data(capacity: body.count + 32 + body.count / size * 5)
        let isLate = time >= 0xFFFFFF
        out.append(lane)
        out.append(three: isLate ? 0xFFFFFF : time)
        out.append(three: UInt32(body.count))
        out.append(kind)
        // The only number that is written the other way round.
        Swift.withUnsafeBytes(of: stream.littleEndian) { out.append(contentsOf: $0) }
        if isLate { out.append(bigEndian: time) }
        var place = body.startIndex
        while true {
            let end = Swift.min(place + size, body.endIndex)
            out.append(body[place..<end])
            place = end
            guard place < body.endIndex else { return out }
            out.append(0xC0 | lane)
            if isLate { out.append(bigEndian: time) }
        }
    }
}

/// Puts the chunks of the other side together.
nonisolated struct RTMPReader {
    private struct Lane {
        var time: UInt32 = 0, step: UInt32 = 0
        var length = 0
        var kind: UInt8 = 0
        var stream: UInt32 = 0
        var isLate = false
        var body = Data()
    }
    private var waiting = Data()
    private var lanes: [Int: Lane] = [:]
    private var size = 128
    /// Longer than anything a server has to say to a sender.
    private static let longest = 1 << 20

    enum Fault: Error { case tooLong }

    mutating func take(_ data: Data) throws -> [RTMPMessage] {
        waiting.append(data)
        var messages: [RTMPMessage] = []
        while let message = try next() {
            if let message { messages.append(message) }
        }
        return messages
    }

    /// nil: not enough yet. `.some(nil)`: a piece of a longer message.
    private mutating func next() throws -> RTMPMessage?? {
        var reader = ByteReader(waiting)
        guard let first = reader.byte() else { return nil }
        var id = Int(first & 0x3F)
        if id == 0 {
            guard let more = reader.byte() else { return nil }
            id = Int(more) + 64
        } else if id == 1 {
            guard let low = reader.byte(), let high = reader.byte() else { return nil }
            id = Int(high) * 256 + Int(low) + 64
        }
        let form = first >> 6
        var lane = lanes[id] ?? Lane()
        let isNew = lane.body.isEmpty
        if form < 3 {
            guard let head = reader.bytes(form == 0 ? 11 : form == 1 ? 7 : 3) else { return nil }
            var fields = ByteReader(head)
            var time = Self.three(&fields)
            if form < 2 {
                lane.length = Int(Self.three(&fields))
                lane.kind = fields.byte() ?? 0
            }
            if form == 0 { lane.stream = (fields.integer(UInt32.self) ?? 0).byteSwapped }
            lane.isLate = time == 0xFFFFFF
            if lane.isLate {
                guard let long = reader.integer(UInt32.self) else { return nil }
                time = long
            }
            if form == 0 { (lane.time, lane.step) = (time, 0) } else { (lane.time, lane.step) = (lane.time &+ time, time) }
        } else {
            if lane.isLate, reader.integer(UInt32.self) == nil { return nil }
            if isNew { lane.time &+= lane.step }
        }
        guard lane.length <= Self.longest else { throw Fault.tooLong }
        guard let piece = reader.bytes(Swift.min(size, lane.length - lane.body.count)) else { return nil }
        lane.body.append(piece)
        waiting = Data(waiting.suffix(reader.left))
        guard lane.body.count >= lane.length else {
            lanes[id] = lane
            return .some(nil)
        }
        let message = RTMPMessage(kind: lane.kind, time: lane.time, stream: lane.stream, lane: UInt8(truncatingIfNeeded: id), body: lane.body)
        lane.body = Data()
        lanes[id] = lane
        if message.kind == RTMPMessage.Kind.chunkSize {
            var body = ByteReader(message.body)
            if let new = body.integer(UInt32.self), new > 0 { size = Int(new & 0x7FFFFFFF) }
        }
        return message
    }

    private static func three(_ reader: inout ByteReader) -> UInt32 {
        (0..<3).reduce(UInt32(0)) { sum, _ in (sum << 8) | UInt32(reader.byte() ?? 0) }
    }
}
