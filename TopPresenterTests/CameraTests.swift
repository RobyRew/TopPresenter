//
//  CameraTests.swift
//  TopPresenterTests
//
//  Cameras that are moved and set. No real one is asked: small servers on this
//  Mac answer as the papers of VISCA and ONVIF say.
//

import CoreImage
import Foundation
import Network
import Testing
@testable import TopPresenter

/// Listens on a port of this Mac and gives the answers it was made with.
nonisolated private final class Stand: @unchecked Sendable {
    private let listener: NWListener
    private let lock = NSLock()
    private var all: [Data] = []
    private var lines: [NWConnection] = []
    /// Everything it was told.
    var heard: [Data] { lock.withLock { all } }
    private(set) var port: UInt16 = 0

    /// `answer`: takes what it can use out of the data, and says something.
    init(_ parameters: NWParameters, _ answer: @escaping @Sendable (inout Data, (Data) -> Void) -> [Data]) async throws {
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] line in
            self?.lock.withLock { self?.lines.append(line) }
            line.start(queue: .global())
            self?.listen(line, Data(), parameters.defaultProtocolStack.transportProtocol is NWProtocolUDP.Options, answer)
        }
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            let once = Once(done)
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: once.resume(.success(()))
                case .failed(let fault): once.resume(.failure(fault))
                default: break
                }
            }
            listener.start(queue: .global())
        }
        port = listener.port?.rawValue ?? 0
    }

    private func listen(_ line: NWConnection, _ rest: Data, _ isLoose: Bool, _ answer: @escaping @Sendable (inout Data, (Data) -> Void) -> [Data]) {
        let take: @Sendable (Data?, NWConnection.ContentContext?, Bool, NWError?) -> Void = { [weak self] data, _, isOver, fault in
            guard let self else { return }
            var rest = rest
            if let data { rest += data }
            for one in answer(&rest, { new in self.lock.withLock { self.all.append(new) } }) { line.send(content: one, completion: .idempotent) }
            if fault == nil, isLoose || !isOver { listen(line, rest, isLoose, answer) }
        }
        if isLoose { line.receiveMessage(completion: take) } else { line.receive(minimumIncompleteLength: 1, maximumLength: 65_536, completion: take) }
    }

    func stop() {
        listener.cancel()
        lock.withLock { lines }.forEach { $0.cancel() }
    }
}

/// Another camera for each test, without a line.
private actor PretendCamera: CameraControl {
    var log: [String] = []
    var refuses = false
    /// So many of the next commands are not answered.
    var misses = 0
    func refuse(_ isOn: Bool) { refuses = isOn }
    func miss(_ count: Int) { misses = count }

    func open() async throws -> CameraPowers {
        var out = CameraPowers(moves: true, zooms: true, focuses: true, remembers: true)
        out.dials = [.iris: .init(low: 0, high: 20), .saturation: .init(low: 0, high: 14)]
        (out.switches, out.model) = ([.autoFocus, .autoExposure], "Probe")
        return out
    }
    func status() async throws -> CameraStatus { CameraStatus(dials: [.iris: 7, .saturation: 4], switches: [.autoExposure: false, .autoFocus: true]) }
    private func say(_ text: String) throws {
        if misses > 0 { misses -= 1; throw CameraFault(kind: .silent) }
        if refuses { throw CameraFault(kind: .refused) }
        log.append(text)
    }
    func move(pan: Double, tilt: Double) async throws { try say("move \(pan) \(tilt)") }
    func zoom(_ speed: Double) async throws { try say("zoom \(speed)") }
    func focus(_ speed: Double) async throws { try say("focus \(speed)") }
    func home() async throws { try say("home") }
    func set(_ dial: CameraDial, _ value: Double) async throws { try say("\(dial.rawValue) \(value)") }
    func turn(_ which: CameraSwitch, _ isOn: Bool) async throws { try say("\(which.rawValue) \(isOn)") }
    func push(_ push: CameraPush) async throws { try say("push \(push.rawValue)") }
    func remember(_ slot: Int, over old: CameraPlace?) async throws -> CameraPlace {
        try say("remember \(slot)")
        return .memory(slot)
    }
    func go(to place: CameraPlace, speed: Double) async throws { try say("go \(place) \(speed)") }
    func known() async throws -> [(name: String, place: CameraPlace)] { [("Amvon", .token("1")), ("Cor", .memory(1))] }
    func close() async { log.append("close") }
}

@MainActor
@Suite("Cameras")
struct CameraTests {
    // MARK: - VISCA

    @Test func theCommandsAreThoseOfThePapers() {
        #expect(Visca.drive(pan: 1, tilt: 0) == [0x81, 1, 6, 1, 0x18, 1, 2, 3, 0xFF], "to the right, as fast as it goes")
        #expect(Visca.drive(pan: -1, tilt: 1) == [0x81, 1, 6, 1, 0x18, 0x14, 1, 1, 0xFF])
        #expect(Visca.drive(pan: 0, tilt: 0) == [0x81, 1, 6, 1, 1, 1, 3, 3, 0xFF], "it stops")
        #expect(Visca.zoom(1) == [0x81, 1, 4, 7, 0x27, 0xFF] && Visca.zoom(-0.5) == [0x81, 1, 4, 7, 0x34, 0xFF] && Visca.zoom(0) == [0x81, 1, 4, 7, 0, 0xFF])
        #expect(Visca.place(pan: -1, tilt: 0x123, speed: 1) == [0x81, 1, 6, 2, 0x18, 0x14, 0xF, 0xF, 0xF, 0xF, 0, 1, 2, 3, 0xFF])
        #expect(Visca.set(.iris, 0x11) == [0x81, 1, 4, 0x4B, 0, 0, 1, 1, 0xFF] && Visca.set(.temperature, 1) == nil)
        #expect(Visca.focus(1) == [0x81, 1, 4, 8, 0x37, 0xFF], "closer is 3 here, and 2 for the zoom")
        #expect(Visca.memory(3, sets: true) == [0x81, 1, 4, 0x3F, 1, 3, 0xFF])
        #expect(Visca.signed(Visca.value([0xF, 0xF, 0xF, 0xE])) == -2)
    }

    @Test func theAnswersAreRead() {
        #expect(Visca.Answer([0x90, 0x41, 0xFF]) == .taken(1) && Visca.Answer([0x90, 0x52, 0xFF]) == .done(2))
        #expect(Visca.Answer([0x90, 0x50, 1, 2, 0xFF]) == .value([1, 2]) && Visca.Answer([0x90, 0x61, 0x41, 0xFF]) == .fault(0x41))
        #expect(Visca.Answer([0x90]) == nil && Visca.Answer([0x90, 0x50, 1]) == nil)
        let wrapped = Visca.Envelope.wrap(Visca.ask(4, 0x47), 258)
        #expect(Array(wrapped.prefix(8)) == [1, 0x10, 0, 5, 0, 0, 1, 2])
        #expect(Visca.Envelope.open(wrapped)?.bytes == Visca.ask(4, 0x47))
        #expect(Visca.Envelope.open(Data([2, 0, 0, 2, 0, 0, 0, 0, 0x0F, 1]))?.isLost == true)
    }

    /// Answers as a camera with a motor does: heard at once, done a little later.
    nonisolated private static func visca(_ bytes: [UInt8]) -> [Data] {
        guard bytes.count > 4, bytes[0] == 0x81 else { return [] }
        guard bytes[1] == 9 else { return [Data([0x90, 0x41, 0xFF]), Data([0x90, 0x51, 0xFF])] }
        switch (bytes[2], bytes[3]) {
        case (6, 0x12): return [Data([0x90, 0x50, 0xF, 0xF, 0xF, 0xE, 0, 0, 1, 0, 0xFF])]
        case (4, 0x47): return [Data([0x90, 0x50, 0, 4, 0, 0, 0xFF])]
        case (4, 0x4B): return [Data([0x90, 0x50, 0, 0, 0, 9, 0xFF])]
        case (4, 0x38), (4, 0x39): return [Data([0x90, 0x50, 2, 0xFF])]
        // The white was measured once; its brightness is at 9, and not used.
        case (4, 0x35), (4, 0x3E): return [Data([0x90, 0x50, 3, 0xFF])]
        case (4, 0x4E): return [Data([0x90, 0x50, 0, 0, 0, 9, 0xFF])]
        default: return [Data([0x90, 0x60, 2, 0xFF])]
        }
    }

    @Test(arguments: [ViscaCamera.Line.tcp, .udp]) func aCameraOnTheNetworkIsMovedAndRemembers(_ line: ViscaCamera.Line) async throws {
        let stand = try await Stand(line == .tcp ? .tcp : .udp) { data, heard in
            var out: [Data] = []
            while let end = data.firstIndex(of: 0xFF) {
                let one = Data(data[...end])
                heard(one)
                data = Data(data[data.index(after: end)...])
                out += Self.visca(Array(one))
            }
            return out
        }
        defer { stand.stop() }
        let camera = ViscaCamera(host: "127.0.0.1", port: stand.port, line: line)
        let powers = try await camera.open()
        #expect(powers.moves && powers.zooms && powers.remembers)
        #expect(powers.dials.keys.sorted { $0.rawValue < $1.rawValue } == [.compensation, .iris] && powers.switches == [.autoFocus, .autoExposure, .autoWhite])
        let status = try await camera.status()
        #expect(status.switches[.autoWhite] == false && status.dials[.compensation] == 7)
        try await camera.move(pan: 1, tilt: 0)
        try await camera.move(pan: 0, tilt: 0)
        #expect(stand.heard.contains(Data(Visca.drive(pan: 1, tilt: 0))) && stand.heard.last == Data(Visca.drive(pan: 0, tilt: 0)))
        #expect(try await camera.remember(1, over: nil) == .position(pan: -2, tilt: 16, zoom: 0x400, focus: nil))
        try await camera.go(to: .position(pan: -2, tilt: 16, zoom: 0x400, focus: nil), speed: 1)
        #expect(stand.heard.suffix(3) == [Data(Visca.place(pan: -2, tilt: 16, speed: 1)), Data(Visca.zoom(to: 0x400)), Data(Visca.turn(.autoFocus, true))])
        for value in [3.0, 4] { try await camera.set(.compensation, value) }
        #expect(stand.heard.suffix(3) == [Data(Visca.compensates), Data(Visca.set(.compensation, 3)!), Data(Visca.set(.compensation, 4)!)])
        await camera.close()
    }

    @Test func nobodyThereIsSaidSoon() async throws {
        let stand = try await Stand(.udp) { data, _ in data = Data(); return [] }
        defer { stand.stop() }
        let begin = ContinuousClock.now
        await #expect(throws: CameraFault(kind: .silent)) { _ = try await ViscaCamera(host: "127.0.0.1", port: stand.port, line: .udp).open() }
        #expect(ContinuousClock.now - begin < .seconds(20))
    }

    // MARK: - ONVIF

    /// The answers of a camera whose clock is wrong and that wants a password.
    nonisolated private static func onvif(_ request: String) -> String {
        let at = "http://10.0.0.1/onvif/"
        func soap(_ body: String) -> String { "<?xml version=\"1.0\"?><e:Envelope xmlns:e=\"http://www.w3.org/2003/05/soap-envelope\" xmlns:a=\"x\" xmlns:b=\"y\"><e:Body>\(body)</e:Body></e:Envelope>" }
        if request.contains("GetSystemDateAndTime") { return soap("<a:R><b:UTCDateTime><b:Time><b:Hour>1</b:Hour><b:Minute>2</b:Minute><b:Second>3</b:Second></b:Time><b:Date><b:Year>2020</b:Year><b:Month>5</b:Month><b:Day>6</b:Day></b:Date></b:UTCDateTime></a:R>") }
        guard request.contains("<wsse:Username>admin</wsse:Username>"), request.contains("<wsu:Created>2020-05-06T01:02:") else { return "" }
        if request.contains("GetCapabilities") {
            return soap("<a:C><b:Media><b:XAddr>\(at)media</b:XAddr></b:Media><b:PTZ><b:XAddr>\(at)ptz</b:XAddr></b:PTZ><b:Imaging><b:XAddr>\(at)img</b:XAddr></b:Imaging></a:C>")
        }
        if request.contains("GetProfiles") {
            return soap("<a:Profiles token=\"still\"/><a:Profiles token=\"p&amp;1\"><b:VideoSourceConfiguration><b:SourceToken>v0</b:SourceToken></b:VideoSourceConfiguration><b:PTZConfiguration token=\"z\"/></a:Profiles>")
        }
        if request.contains("GetDeviceInformation") { return soap("<a:R><a:Manufacturer>Proba</a:Manufacturer><a:Model>X1</a:Model></a:R>") }
        if request.contains("GetStreamUri") { return soap("<a:MediaUri><b:Uri>rtsp://10.0.0.1:554/s?a=1&amp;b=2</b:Uri></a:MediaUri>") }
        if request.contains("GetOptions") { return soap("<a:O><b:Brightness><b:Min>0</b:Min><b:Max>100</b:Max></b:Brightness><b:Exposure><b:Mode>AUTO</b:Mode><b:Mode>MANUAL</b:Mode><b:MinGain><b:Min>0</b:Min><b:Max>5</b:Max></b:MinGain><b:Gain><b:Min>0</b:Min><b:Max>30</b:Max></b:Gain></b:Exposure></a:O>") }
        if request.contains("SetPreset") { return soap("<a:R><a:PresetToken>7</a:PresetToken></a:R>") }
        return soap("<a:R/>")
    }

    @Test func aCameraOfAnyMakerTellsWhatItCanDo() async throws {
        let stand = try await Stand(.tcp) { data, heard in
            // The body is there as a whole once its length is.
            guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return [] }
            let head = String(decoding: data[..<end.lowerBound], as: UTF8.self)
            guard let length = head.firstMatch(of: /Content-Length: (\d+)/).flatMap({ Int($0.1) }), data.count - end.upperBound >= length else { return [] }
            let body = String(decoding: data[end.upperBound...], as: UTF8.self)
            heard(Data(body.utf8))
            data = Data()
            let answer = Self.onvif(body)
            return [Data((answer.isEmpty ? "HTTP/1.1 401 Unauthorized\r\nContent-Length: 0\r\n\r\n" : "HTTP/1.1 200 OK\r\nContent-Length: \(answer.utf8.count)\r\n\r\n" + answer).utf8)]
        }
        defer { stand.stop() }
        let camera = try OnvifCamera(host: "127.0.0.1", port: stand.port, login: DeviceLogin(name: "admin", password: "geheim"))
        let powers = try await camera.open()
        #expect(powers.moves && powers.remembers && powers.model == "Proba X1")
        #expect(powers.stream?.absoluteString == "rtsp://127.0.0.1:554/s?a=1&b=2", "at the address it was reached, not at its inner one")
        #expect(powers.dials[.gain]?.high == 30 && powers.dials[.brightness]?.high == 100 && powers.switches == [.autoExposure])
        try await camera.move(pan: 0.5, tilt: 0)
        #expect(stand.heard.last.map { String(decoding: $0, as: UTF8.self) }?.contains("<tptz:ProfileToken>p&amp;1</tptz:ProfileToken>") == true)
        #expect(try await camera.remember(1, over: nil) == .token("7"))
        _ = try await camera.remember(1, over: nil)
        let names = stand.heard.compactMap { String(decoding: $0, as: UTF8.self).firstMatch(of: /<tptz:PresetName>(.+?)</)?.1 }
        #expect(names.count == 2 && Set(names).count == 2, "a camera refuses the same name again")
        #expect(try await camera.remember(1, over: .token("7")) == .token("7"))
        #expect(stand.heard.last.map { String(decoding: $0, as: UTF8.self) }?.contains("<tptz:PresetToken>7</tptz:PresetToken>") == true)
        #expect(!stand.heard.contains { String(decoding: $0, as: UTF8.self).contains("geheim") }, "the password is never sent as it is")

        let stranger = try OnvifCamera(host: "127.0.0.1", port: stand.port, login: DeviceLogin(name: "", password: ""))
        await #expect(throws: CameraFault(kind: .password)) { _ = try await stranger.open() }
    }

    @Test func theAnswerToASearchIsRead() {
        let answer = """
        <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:d="http://schemas.xmlsoap.org/ws/2005/04/discovery"><s:Body><d:ProbeMatches><d:ProbeMatch>\
        <d:Types>dn:NetworkVideoTransmitter</d:Types><d:Scopes>onvif://www.onvif.org/name/Camera%20Amvon onvif://www.onvif.org/hardware/X1</d:Scopes>\
        <d:XAddrs>http://192.168.1.88:8080/onvif/device_service</d:XAddrs></d:ProbeMatch></d:ProbeMatches></s:Body></s:Envelope>
        """
        let found = CameraSearch.read(Data(answer.utf8), from: "192.168.1.88")
        #expect(found?.host == "192.168.1.88" && found?.port == 8080 && found?.name == "Camera Amvon")
        #expect(CameraSearch.read(Data("hello".utf8), from: "192.168.1.9") == nil)
        #expect(String(decoding: CameraSearch.question(UUID()), as: UTF8.self).contains("NetworkVideoTransmitter"))
    }

    // MARK: - USB

    /// A camera that turns, as its description says.
    nonisolated private final class Bus: UsbLine, @unchecked Sendable {
        private let lock = NSLock()
        private var told: [(UInt16, [UInt8])] = []
        private var isIn = true
        var last: (UInt16, [UInt8])? { lock.withLock { told.last } }
        var isThere: Bool { lock.withLock { isIn } }
        func unplug() { lock.withLock { isIn = false } }

        func configuration() -> [UInt8]? {
            [9, 2, 0, 0, 2, 1, 0, 0x80, 250] + [9, 4, 0, 0, 1, 0x0E, 1, 0, 0]
                // Its lens can turn (bits 11, 9 and 5), and focuses by itself (17).
                + [18, 0x24, 2, 1, 1, 2, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0x20, 0x0A, 0x02]
                // Brightness and white (bits 0, 6 and 12).
                + [11, 0x24, 5, 2, 1, 0, 0, 2, 0x41, 0x10, 0]
        }
        func ask(_ request: UInt8, _ value: UInt16, _ index: UInt16, _ size: Int) -> [UInt8]? {
            let number: Int = switch request { case 0x82: -36_000; case 0x83: 36_000; case 0x84: 3600; case 0x87: 0; default: 7200 }
            if size == 8 { return Uvc.bytes(number, 4) + Uvc.bytes(-number, 4) }
            let small: Int = switch request { case 0x82: 0; case 0x83: 100; case 0x84: 1; default: size == 1 ? 1 : 50 }
            return Uvc.bytes(small, size)
        }
        func tell(_ value: UInt16, _ index: UInt16, _ bytes: [UInt8]) -> Bool {
            lock.withLock { if isIn { told.append((value, bytes)) } }
            return isThere
        }
    }

    @Test func aUsbCameraIsReadFromItsDescription() async throws {
        let bus = Bus(), camera = UsbCamera(bus), powers = try await camera.open()
        #expect(powers.moves && powers.zooms && powers.focuses && powers.remembers)
        #expect(Set(powers.dials.keys) == [.focus, .brightness, .temperature] && powers.switches == [.autoFocus, .autoWhite])
        #expect(powers.dials[.brightness] == .init(low: 0, high: 100, step: 1, standard: 50))
        try await camera.set(.brightness, 70)
        #expect(bus.last?.0 == 0x0200 && bus.last?.1 == [70, 0])
        #expect(try await camera.remember(1, over: nil) == .position(pan: 7200, tilt: -7200, zoom: 50, focus: nil))
        bus.unplug()
        await #expect(throws: CameraFault(kind: .unplugged)) { try await camera.set(.brightness, 60) }
        await #expect(throws: CameraFault(kind: .unplugged)) { try await camera.move(pan: 1, tilt: 0) }
        await camera.close()
    }

    @Test func theNameOfAUsbCameraIsItsPlaceOnTheBus() {
        let found = Uvc.device(in: "0x1420000046d0893")
        #expect(found?.location == 0x1420000 && found?.maker == 0x046D && found?.kind == 0x0893)
        #expect(Uvc.device(in: "47B4B64B-7067-4B9C-AD2B-AE273A71F4B5") == nil)
        #expect(Uvc.number([0xFE, 0xFF], isSigned: true) == -2 && Uvc.number([0xFE, 0xFF], isSigned: false) == 0xFFFE)
    }

    // MARK: - A picture over the network

    private func packet(_ number: UInt16, _ time: UInt32, _ body: [UInt8], isLast: Bool) -> Data {
        var out: [UInt8] = [0x80, isLast ? 0xE0 : 0x60, UInt8(number >> 8), UInt8(number & 0xFF)]
        withUnsafeBytes(of: time.bigEndian) { out += $0 }
        out += [0, 0, 0, 1]
        return Data(out + body)
    }

    @Test func thePiecesOfAPictureComeTogether() {
        var pictures = RtpPictures(.h264)
        #expect(pictures.take(packet(1, 0, [0x41, 1], isLast: true), payload: 96).isEmpty, "nothing before the first whole picture")
        // Two sets in one packet, and a picture in two pieces.
        #expect(pictures.take(packet(2, 90, [24, 0, 2, 0x67, 1, 0, 2, 0x68, 2], isLast: false), payload: 96).isEmpty)
        #expect(pictures.take(packet(3, 90, [0x7C, 0x85, 9, 8], isLast: false), payload: 96).isEmpty)
        let whole = pictures.take(packet(4, 90, [0x7C, 0x45, 7], isLast: true), payload: 96)
        #expect(whole == [.init(units: [Data([0x67, 1]), Data([0x68, 2]), Data([0x65, 9, 8, 7])], isKey: true, time: 90)])
        #expect(pictures.take(packet(5, 180, [0x41, 1], isLast: true), payload: 96).count == 1)
        #expect(pictures.take(packet(7, 270, [0x41, 1], isLast: true), payload: 96).isEmpty, "one is missing: the next whole picture is waited for")
        #expect(pictures.take(packet(8, 360, [0x41, 1], isLast: true), payload: 97).isEmpty, "the sound is not a picture")
    }

    @Test func theDescriptionOfAPictureIsRead() throws {
        let track = try #require(RtspTrack("v=0\r\na=control:*\r\nm=audio 0 RTP/AVP 97\r\na=control:trackID=2\r\nm=video 0 RTP/AVP 96\r\na=rtpmap:96 H264/90000\r\na=fmtp:96 packetization-mode=1;sprop-parameter-sets=Z0IA,aM4\r\na=control:trackID=1\r\n"))
        #expect(track.coding == .h264 && track.payload == 96 && track.control == "trackID=1" && track.sets.first == Data([0x67, 0x42, 0x00]) && track.sets.count == 2)
        #expect(RtspTrack("m=video 0 RTP/AVP 26\r\na=rtpmap:26 JPEG/90000\r\n") == nil)
        #expect(RtspCamera.address("rtsp://admin:a%40b@192.168.1.88/1")?.login == DeviceLogin(name: "admin", password: "a@b"))
        #expect(RtspCamera.address("rtsp://admin:a%40b@192.168.1.88/1")?.url.absoluteString == "rtsp://192.168.1.88/1", "no password stays in an address")
        #expect(RtspCamera.address("https://example.com") == nil)
    }

    @Test func aDeviceIsAnsweredWithoutThePassword() {
        let login = DeviceLogin(name: "Mufasa", password: "Circle Of Life")
        // The example of RFC 2617.
        let answer = login.answer(to: ["Digest realm=\"testrealm@host.com\", qop=\"auth,auth-int\", nonce=\"dcd98b7102dd2f0e8b11d0f600bfb0c093\", opaque=\"5ccc069c403ebaf9f0171e9517f40e41\""],
                                  method: "GET", path: "/dir/index.html", own: "0a4f113b")
        #expect(answer?.contains("response=\"6629fae49393a05397450978507c4ef1\"") == true)
        #expect(DeviceLogin(name: "", password: "").answer(to: ["Basic realm=\"x\""], method: "GET", path: "/") == nil)
    }

    // MARK: - The desk

    private func desk(_ camera: PretendCamera, _ store: UserDefaults? = nil) throws -> CameraDesk {
        let store = store ?? makeTestDefaults(), desk = CameraDesk(CaptureDevices(), defaults: store, keys: StreamKeys(read: { _ in "" }, write: { _, _ in true }, isThere: { _ in false }), folder: try libraryFolder("places"))
        desk.reach = { _, _ in camera }
        return desk
    }

    private func until(_ what: () -> Bool) async throws {
        for _ in 0 ..< 400 where !what() { try await Task.sleep(for: .milliseconds(25)) }
        #expect(what())
    }

    @Test func aPlaceIsKeptWithItsLightAndGoneTo() async throws {
        let camera = PretendCamera(), store = makeTestDefaults(), desk = try desk(camera, store)
        #expect(desk.add(StudioCamera(name: "Cor", reach: .visca(host: "x", port: nil, line: .tcp))))
        let id = desk.cameras[0].id
        desk.connect(id)
        try await until { desk.link(id).powers != nil }
        #expect(desk.hasMotor(id) && desk.statuses[id]?.dials[.iris] == 7)

        await desk.keep(id, named: "Amvon", withLight: true)
        let preset = try #require(desk[id]?.presets.first)
        #expect(preset.name == "Amvon" && preset.place == .memory(1) && preset.dials?[.iris] == 7 && desk.places[id] == preset.id)

        desk.pull(id) { $0.pan = 1 }
        #expect(desk.places[id] == nil)
        for _ in 0 ..< 400 { if await camera.log.contains("move 1.0 0.0") { break }; try await Task.sleep(for: .milliseconds(25)) }
        desk.pull(id) { $0 = .init() }
        for _ in 0 ..< 400 { if await camera.log.contains("move 0.0 0.0") { break }; try await Task.sleep(for: .milliseconds(25)) }
        let moves = await camera.log
        #expect(moves.contains("move 1.0 0.0") && moves.last == "move 0.0 0.0", "let go, it stops")

        desk.go(id, to: preset.id)
        for _ in 0 ..< 400 { if await camera.log.contains("saturation 4.0") { break }; try await Task.sleep(for: .milliseconds(25)) }
        let log = await camera.log
        #expect(log.contains("go memory(1) 0.6") && log.contains("iris 7.0") && log.contains("autoExposure false"))
        #expect(desk.places[id] == preset.id)

        await desk.adopt(id)
        #expect(desk[id]?.presets.map(\.name) == ["Amvon", "Amvon"], "one that is there already is not taken twice")

        let again = CameraDesk(CaptureDevices(), defaults: store, keys: StreamKeys(read: { _ in "" }, write: { _, _ in true }, isThere: { _ in false }), folder: try libraryFolder("places"))
        #expect(again.cameras == desk.cameras)
    }

    /// The answer to a stop was lost, the camera was given up and turned on to
    /// its end.
    @Test func aStopIsSaidUntilItIsHeard() async throws {
        let camera = PretendCamera(), desk = try desk(camera)
        #expect(desk.add(StudioCamera(name: "Cor", reach: .visca(host: "x", port: nil, line: .udp))))
        let id = desk.cameras[0].id
        desk.connect(id)
        try await until { desk.link(id).powers != nil }
        desk.pull(id) { ($0.pan, $0.zoom) = (1, 1) }
        for _ in 0 ..< 400 { if await camera.log.contains("zoom 1.0") { break }; try await Task.sleep(for: .milliseconds(25)) }
        // The third silence in a row gives the camera up, but not the stop.
        await camera.miss(4)
        desk.pull(id) { $0 = .init() }
        for _ in 0 ..< 400 { if await camera.log.contains("zoom 0.0") { break }; try await Task.sleep(for: .milliseconds(25)) }
        let log = await camera.log
        #expect(log.contains("move 0.0 0.0") && log.contains("zoom 0.0"))
        #expect(desk[id]?.framing == .whole)

        // Not there, and not taken for a camera without a motor.
        try await until { desk.link(id) != .asking }
        #expect(desk.link(id).powers == nil)
        desk.reach = { _, _ in throw CameraFault(kind: .password) }
        desk.pull(id) { $0.zoom = 1 }
        try await until { desk.link(id) == .failed(CameraFault(kind: .password).localizedDescription) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(desk[id]?.framing == .whole, "a missed answer enlarged the picture on the air")
    }

    /// By the order of the cards, the third would have written over the second.
    @Test func aPlaceKeepsItsNumberInTheCamera() async throws {
        let camera = PretendCamera(), desk = try desk(camera)
        #expect(desk.add(StudioCamera(name: "Cor", reach: .visca(host: "x", port: nil, line: .tcp))))
        let id = desk.cameras[0].id
        desk.connect(id)
        try await until { desk.link(id).powers != nil }
        for name in ["Amvon", "Cor"] { await desk.keep(id, named: name) }
        let choir = try #require(desk[id]?.presets.last)
        desk.remove(id, preset: try #require(desk[id]?.presets.first).id)
        await desk.keep(id, as: choir.id)
        await desk.keep(id, named: "Pian")
        #expect(desk[id]?.presets.map(\.place) == [.memory(2), .memory(1)])
    }

    @Test func aRefusalIsShownAndTheNextSuccessTakesItAway() async throws {
        let camera = PretendCamera(), desk = try desk(camera)
        #expect(desk.add(StudioCamera(name: "Cor", reach: .onvif(host: "x", port: nil))))
        let id = desk.cameras[0].id
        desk.connect(id)
        try await until { desk.link(id).powers != nil }
        await camera.refuse(true)
        desk.set(id, .iris, 3)
        try await until { desk.faults[id] != nil }
        #expect(desk.link(id).powers != nil, "it is still there")
        await camera.refuse(false)
        desk.set(id, .iris, 4)
        try await until { desk.faults[id] == nil }
    }

    /// A camera without a motor is moved in its own picture.
    @Test func aPartOfThePictureIsMovedAndStaysInside() async throws {
        let desk = try desk(PretendCamera())
        #expect(desk.add(StudioCamera(name: "Laptop")))
        let id = desk.cameras[0].id
        #expect(!desk.hasMotor(id))
        await desk.keep(id, named: "Tot")
        desk.pull(id) { $0.zoom = 1 }
        try await until { (desk[id]?.framing.zoom ?? 1) > 1.3 }
        desk.pull(id) { ($0.zoom, $0.pan) = (0, 1) }
        try await until { (desk[id]?.framing.x ?? 0.5) > 0.5 }
        desk.pull(id) { $0 = .init() }
        let size = CGSize(width: 1920, height: 1080), rect = try #require(desk[id]).framing.rect(in: size)
        #expect(CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains(rect))
        #expect(abs(rect.width / rect.height - 16.0 / 9) < 0.001)
        desk.go(id, to: desk[id]!.presets[0].id)
        #expect(desk[id]?.framing == .whole)
    }

    @Test func theWayToAPlaceBeginsAndEndsSoftly() {
        var look = CameraLook()
        let near = Framing(zoom: 3, x: 0.7, y: 0.4)
        look.go(to: near, .plain, over: 2, at: 10)
        #expect(look.at(10).framing == .whole && look.at(12).framing == near && look.isMoving(at: 11) && !look.isMoving(at: 12.1))
        let first = look.at(10.2).framing.zoom - 1, middle = look.at(11.1).framing.zoom - look.at(10.9).framing.zoom
        #expect(first < middle, "slowly at the beginning")
        #expect(look.isPlain(at: 13) == false)
    }
}
