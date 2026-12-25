//
//  CameraSearch.swift
//  TopPresenter
//
//  Asks the network which cameras there are (WS-Discovery, the way of ONVIF).
//  Those that speak VISCA only do not answer: their address is typed.
//

import Foundation
import Darwin

nonisolated struct FoundCamera: Identifiable, Hashable, Sendable {
    var host: String
    var port: UInt16
    var name = ""
    var id: String { "\(host):\(port)" }
}

nonisolated enum CameraSearch {
    static func question(_ id: UUID) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?><s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:a="http://schemas.xmlsoap.org/ws/2004/08/addressing" \
        xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery" xmlns:dn="http://www.onvif.org/ver10/network/wsdl"><s:Header>\
        <a:MessageID>uuid:\(id.uuidString.lowercased())</a:MessageID><a:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</a:To>\
        <a:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</a:Action></s:Header><s:Body><d:Probe><d:Types>dn:NetworkVideoTransmitter</d:Types></d:Probe></s:Body></s:Envelope>
        """.utf8)
    }

    /// `host`: who has sent the answer. A camera can name several addresses, and
    /// some name one of another network.
    static func read(_ answer: Data, from host: String) -> FoundCamera? {
        let text = String(decoding: answer, as: UTF8.self)
        guard let list = text.firstMatch(of: /<(?:[A-Za-z0-9_\-]+:)?XAddrs[^>]*>([^<]*)</) else { return nil }
        let links = list.1.split(whereSeparator: \.isWhitespace).compactMap { URLComponents(string: String($0)) }.filter { $0.host != nil }
        guard let link = links.first(where: { $0.host == host }) ?? links.first else { return nil }
        let scopes = text.firstMatch(of: /<(?:[A-Za-z0-9_\-]+:)?Scopes[^>]*>([^<]*)</).map { $0.1.split(whereSeparator: \.isWhitespace).map(String.init) } ?? []
        func scope(_ kind: String) -> String? {
            for scope in scopes {
                guard let start = scope.range(of: "onvif.org/\(kind)/")?.upperBound, let name = String(scope[start...]).removingPercentEncoding, !name.isEmpty else { continue }
                return name.replacingOccurrences(of: "_", with: " ")
            }
            return nil
        }
        return FoundCamera(host: host, port: link.port.flatMap(UInt16.init(exactly:)) ?? 80, name: scope("name") ?? scope("hardware") ?? "")
    }

    /// On every network this Mac is in: the way out to the internet is not the
    /// one the cameras are on.
    @concurrent
    static func run(for seconds: Double = 3) async -> [FoundCamera] {
        let found = await withTaskGroup(of: [FoundCamera].self) { group in
            for address in own() { group.addTask { ask(from: address, seconds) } }
            return await group.reduce(into: Set<FoundCamera>()) { $0.formUnion($1) }
        }
        return found.sorted { ($0.name, $0.host) < ($1.name, $1.host) }
    }

    /// The addresses of this Mac.
    private static func own() -> [in_addr] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        return sequence(first: first, next: { $0?.pointee.ifa_next }).compactMap { entry in
            guard let entry = entry?.pointee, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  Int32(entry.ifa_flags) & (IFF_UP | IFF_MULTICAST) == IFF_UP | IFF_MULTICAST, Int32(entry.ifa_flags) & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0 else { return nil }
            return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        }
    }

    private static func ask(from address: in_addr, _ seconds: Double) -> [FoundCamera] {
        let line = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard line >= 0 else { return [] }
        defer { close(line) }
        var way = address, hops = UInt8(2), patience = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(line, IPPROTO_IP, IP_MULTICAST_IF, &way, socklen_t(MemoryLayout<in_addr>.size))
        setsockopt(line, IPPROTO_IP, IP_MULTICAST_TTL, &hops, 1)
        setsockopt(line, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        func place(_ port: UInt16, _ address: in_addr) -> sockaddr_in {
            sockaddr_in(sin_len: UInt8(MemoryLayout<sockaddr_in>.size), sin_family: sa_family_t(AF_INET), sin_port: port.bigEndian, sin_addr: address, sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
        }
        func with<T>(_ place: inout sockaddr_in, _ use: (UnsafeMutablePointer<sockaddr>) -> T) -> T {
            withUnsafeMutablePointer(to: &place) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, use) }
        }
        var here = place(0, address), there = place(3702, in_addr(s_addr: inet_addr("239.255.255.250")))
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        guard with(&here, { bind(line, $0, size) }) == 0 else { return [] }
        let question = question(UUID()), begin = Date.now
        var found: Set<FoundCamera> = [], asked = 0, room = [UInt8](repeating: 0, count: 65_536)
        while -begin.timeIntervalSinceNow < seconds {
            // A packet can be lost: twice.
            if asked < 2, -begin.timeIntervalSinceNow >= Double(asked) * 0.5 {
                asked += 1
                _ = question.withUnsafeBytes { bytes in with(&there) { sendto(line, bytes.baseAddress, bytes.count, 0, $0, size) } }
            }
            var who = place(0, in_addr()), length = size
            let count = with(&who) { recvfrom(line, &room, room.count, 0, $0, &length) }
            guard count > 0 else { continue }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN)), sender = who.sin_addr
            guard inet_ntop(AF_INET, &sender, &text, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            if let camera = read(Data(room[0..<count]), from: String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)) { found.insert(camera) }
        }
        return Array(found)
    }
}

/// Which language a camera speaks, found out by asking: the operator knows its
/// address, and rarely more.
nonisolated enum CameraFinder {
    struct Found: Sendable {
        var reach: StudioCamera.Reach
        var powers: CameraPowers
    }

    /// ONVIF first: it tells where the picture is as well. A wrong password is
    /// told, since the camera is there then.
    @concurrent
    static func ask(_ host: String, port: UInt16?, _ login: DeviceLogin) async throws -> Found {
        try await withThrowingTaskGroup(of: (Int, Result<Found, any Error>).self) { group in
            func add(_ rank: Int, _ reach: StudioCamera.Reach, _ make: @escaping @Sendable () throws -> any CameraControl) {
                group.addTask {
                    do {
                        let camera = try make()
                        do {
                            let powers = try await camera.open()
                            await camera.close()
                            return (rank, .success(Found(reach: reach, powers: powers)))
                        } catch {
                            await camera.close()
                            throw error
                        }
                    } catch { return (rank, .failure(error)) }
                }
            }
            // The makers of small cameras like other ports for ONVIF.
            let ports: [UInt16] = port.map { [$0] } ?? [80, 8080, 8899, 2020]
            for (index, port) in ports.enumerated() { add(index, .onvif(host: host, port: port)) { try OnvifCamera(host: host, port: port, login: login) } }
            for (index, line) in ViscaCamera.Line.allCases.enumerated() { add(10 + index, .visca(host: host, port: port, line: line)) { ViscaCamera(host: host, port: port, line: line) } }
            var best: (rank: Int, found: Found)?, fault: (any Error)?
            for try await (rank, answer) in group {
                switch answer {
                case .success(let found): if best == nil || rank < best!.rank { best = (rank, found) }
                case .failure(let error): if (error as? CameraFault)?.kind == .password { fault = error }
                }
                // Nothing better can follow.
                if let best, best.rank < 10 {
                    group.cancelAll()
                    break
                }
            }
            if let best { return best.found }
            throw fault ?? CameraFault(kind: .silent)
        }
    }
}
