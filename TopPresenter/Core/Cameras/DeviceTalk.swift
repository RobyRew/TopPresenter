//
//  DeviceTalk.swift
//  TopPresenter
//
//  Requests as HTTP and RTSP write them, to a device in the same house. Without
//  URLSession: it refuses what is not encrypted, and cameras have no
//  certificates.
//

import CryptoKit
import Foundation
import Network

/// Hands its result to whoever waits, once: a line can be ready and fail.
nonisolated final class Once<T, E: Error>: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: CheckedContinuation<T, E>?
    init(_ waiting: CheckedContinuation<T, E>) { self.waiting = waiting }

    func resume(_ result: sending Result<T, E>) {
        let waiting = lock.withLock {
            defer { self.waiting = nil }
            return self.waiting
        }
        waiting?.resume(with: result)
    }
}

nonisolated struct TextAnswer: Sendable {
    var status: Int
    /// By their names in small letters.
    var heads: [String: [String]]
    var body: Data

    subscript(_ name: String) -> String? { heads[name]?.first }

    /// Takes the first whole answer out of what came; nil: there is more to
    /// come. `isOver`: nothing more will.
    static func read(from data: inout Data, isOver: Bool = false) -> TextAnswer? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[data.startIndex..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        guard let status = lines.first?.split(separator: " ").dropFirst().first.flatMap({ Int($0) }) else { return nil }
        var heads: [String: [String]] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            heads[line[..<colon].lowercased(), default: []].append(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces))
        }
        let rest = data[end.upperBound...]
        if heads["transfer-encoding"]?.first?.lowercased().contains("chunked") == true {
            guard let (body, after) = chunks(rest) else { return nil }
            data = Data(data[after...])
            return TextAnswer(status: status, heads: heads, body: body)
        }
        if let length = heads["content-length"]?.first.flatMap(Int.init) {
            guard length >= 0, length < 16_000_000, rest.count >= length else { return nil }
            let body = Data(rest.prefix(length))
            data = Data(rest.dropFirst(length))
            return TextAnswer(status: status, heads: heads, body: body)
        }
        // Neither is said: HTTP ends with the line, RTSP has no body then.
        let isRTSP = lines.first?.hasPrefix("RTSP") == true
        guard isOver || isRTSP else { return nil }
        let body = isRTSP ? Data() : Data(rest)
        data = isRTSP ? Data(rest) : Data()
        return TextAnswer(status: status, heads: heads, body: body)
    }

    private static func chunks(_ data: Data) -> (Data, Data.Index)? {
        var out = Data(), at = data.startIndex
        while let line = data[at...].range(of: Data("\r\n".utf8)) {
            let size = String(decoding: data[at..<line.lowerBound], as: UTF8.self).split(separator: ";").first.flatMap { Int($0.trimmingCharacters(in: .whitespaces), radix: 16) }
            guard let size, size >= 0, size < 16_000_000, data.distance(from: line.upperBound, to: data.endIndex) >= size + 2 else { return nil }
            if size == 0 { return (out, data.index(line.upperBound, offsetBy: 2)) }
            out.append(data[line.upperBound..<data.index(line.upperBound, offsetBy: size)])
            at = data.index(line.upperBound, offsetBy: size + 2)
        }
        return nil
    }
}

nonisolated struct DeviceLogin: Equatable, Sendable {
    var name: String
    var password: String

    var isEmpty: Bool { name.isEmpty && password.isEmpty }

    /// The answer to what the device asks for. `nonce`: for tests.
    func answer(to asked: [String], method: String, path: String, own: String = UUID().uuidString.replacing("-", with: "").lowercased()) -> String? {
        guard !isEmpty else { return nil }
        // The better one of those that are offered.
        for ask in asked where ask.lowercased().hasPrefix("digest") {
            let parts = Self.parts(String(ask.dropFirst(6)))
            guard let realm = parts["realm"], let nonce = parts["nonce"] else { continue }
            let kind = parts["algorithm"]?.uppercased() ?? "MD5"
            guard ["MD5", "SHA-256"].contains(kind) else { continue }
            func hash(_ text: String) -> String {
                let data = Data(text.utf8)
                let bytes: [UInt8] = kind == "MD5" ? Array(Insecure.MD5.hash(data: data)) : Array(SHA256.hash(data: data))
                return bytes.map { String(format: "%02x", $0) }.joined()
            }
            let who = hash("\(name):\(realm):\(password)"), what = hash("\(method):\(path)")
            var out = "Digest username=\"\(name)\", realm=\"\(realm)\", nonce=\"\(nonce)\", uri=\"\(path)\""
            if parts["qop"]?.split(separator: ",").contains(where: { $0.trimmingCharacters(in: .whitespaces) == "auth" }) == true {
                out += ", qop=auth, nc=00000001, cnonce=\"\(own)\", response=\"\(hash("\(who):\(nonce):00000001:\(own):auth:\(what)"))\""
            } else {
                out += ", response=\"\(hash("\(who):\(nonce):\(what)"))\""
            }
            if parts["algorithm"] != nil { out += ", algorithm=\(kind)" }
            if let opaque = parts["opaque"] { out += ", opaque=\"\(opaque)\"" }
            return out
        }
        if asked.contains(where: { $0.lowercased().hasPrefix("basic") }) { return "Basic " + Data("\(name):\(password)".utf8).base64EncodedString() }
        return nil
    }

    /// `realm="a, b", nonce="…", stale=false`
    static func parts(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for match in text.matches(of: /([A-Za-z0-9_-]+)\s*=\s*(?:"([^"]*)"|([^\s,]+))/) { out[match.1.lowercased()] = String(match.2 ?? match.3 ?? "") }
        return out
    }
}

nonisolated enum DeviceTalk {
    static func connect(_ host: String, _ port: UInt16, within seconds: Int = 5) async throws -> NWConnection {
        let tcp = NWProtocolTCP.Options()
        (tcp.noDelay, tcp.connectionTimeout, tcp.enableKeepalive, tcp.keepaliveIdle) = (true, seconds, true, 5)
        let connection = NWConnection(host: .init(host), port: .init(rawValue: port) ?? 80, using: NWParameters(tls: nil, tcp: tcp))
        do { try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            let once = Once(done)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.resume(.success(()))
                case .waiting, .failed, .cancelled: once.resume(.failure(CameraFault(kind: .silent)))
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
        } } catch {
            // Left alone it waits for another network for ever, and takes one
            // of the camera's few places when it comes.
            connection.cancel()
            throw error
        }
        return connection
    }

    /// What came; nil: the line is closed.
    static func receive(_ connection: NWConnection) async throws -> Data? {
        try await withCheckedThrowingContinuation { done in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { data, _, isOver, fault in
                if let data, !data.isEmpty { done.resume(returning: data) } else if isOver { done.resume(returning: nil) } else { done.resume(throwing: fault ?? .posix(.ECONNRESET)) }
            }
        }
    }

    /// One request over HTTP, on a line of its own.
    @concurrent
    static func post(_ url: URL, _ body: Data, heads: [String: String]) async throws -> TextAnswer {
        guard let host = url.host() else { throw CameraFault(kind: .silent) }
        let connection = try await connect(host, UInt16(exactly: url.port ?? 80) ?? 80)
        // Whatever it does with the line: after eight seconds nobody waits.
        let late = Task {
            try await Task.sleep(for: .seconds(8))
            connection.cancel()
        }
        defer {
            late.cancel()
            connection.cancel()
        }
        var text = "POST \(path(url)) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nContent-Length: \(body.count)\r\n"
        for (name, value) in heads.sorted(by: { $0.key < $1.key }) { text += "\(name): \(value)\r\n" }
        connection.send(content: Data((text + "\r\n").utf8) + body, completion: .idempotent)
        var data = Data()
        while true {
            let new = try await receive(connection)
            if let new { data.append(new) }
            if let answer = TextAnswer.read(from: &data, isOver: new == nil) { return answer }
            if new == nil || data.count > 16_000_000 { throw CameraFault(kind: .silent) }
        }
    }

    static func path(_ url: URL) -> String { (url.path(percentEncoded: true).isEmpty ? "/" : url.path(percentEncoded: true)) + (url.query(percentEncoded: true).map { "?" + $0 } ?? "") }
}
