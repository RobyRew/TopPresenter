//
//  OnvifCamera.swift
//  TopPresenter
//
//  ONVIF: what most cameras on a network speak, whoever made them. It moves
//  them, sets their picture, keeps their places, and tells where their picture
//  is to be had.
//

import CryptoKit
import Foundation

nonisolated enum Onvif {
    static let prefixes = """
    xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:tds="http://www.onvif.org/ver10/device/wsdl" xmlns:trt="http://www.onvif.org/ver10/media/wsdl" \
    xmlns:tptz="http://www.onvif.org/ver20/ptz/wsdl" xmlns:timg="http://www.onvif.org/ver20/imaging/wsdl" xmlns:tt="http://www.onvif.org/ver10/schema"
    """

    static func escaped(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;").replacing("\"", with: "&quot;")
    }

    /// The hash of a password with the time and a number used once.
    static func digest(_ password: String, _ nonce: Data, _ created: String) -> String {
        Data(Insecure.SHA1.hash(data: nonce + Data(created.utf8) + Data(password.utf8))).base64EncodedString()
    }

    static func envelope(_ body: String, _ login: DeviceLogin?, at time: Date) -> Data {
        var head = ""
        if let login, !login.isEmpty {
            let nonce = Data((0..<16).map { _ in UInt8.random(in: 0...255) }), created = time.formatted(.iso8601), base = "http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-"
            head = """
            <s:Header><wsse:Security s:mustUnderstand="1" xmlns:wsse="\(base)wssecurity-secext-1.0.xsd" xmlns:wsu="\(base)wssecurity-utility-1.0.xsd"><wsse:UsernameToken>\
            <wsse:Username>\(escaped(login.name))</wsse:Username><wsse:Password Type="\(base)username-token-profile-1.0#PasswordDigest">\(digest(login.password, nonce, created))</wsse:Password>\
            <wsse:Nonce EncodingType="\(base)soap-message-security-1.0#Base64Binary">\(nonce.base64EncodedString())</wsse:Nonce><wsu:Created>\(created)</wsu:Created></wsse:UsernameToken></wsse:Security></s:Header>
            """
        }
        return Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><s:Envelope \(prefixes)>\(head)<s:Body>\(body)</s:Body></s:Envelope>".utf8)
    }

    /// An answer, asked by the names of its parts alone: every maker has other
    /// prefixes.
    struct Answer {
        let root: XMLNode
        init(_ data: Data) throws { root = try XMLDocument(data: data, options: [.nodeLoadExternalEntitiesNever]) }
        init(_ node: XMLNode) { root = node }

        func all(_ path: String...) -> [Answer] {
            let steps = path.map { "*[local-name()='\($0)']" }.joined(separator: "/")
            return ((try? root.nodes(forXPath: ".//" + steps)) ?? []).map(Answer.init)
        }
        func text(_ path: String...) -> String? {
            let steps = path.map { "*[local-name()='\($0)']" }.joined(separator: "/")
            return ((try? root.nodes(forXPath: ".//" + steps)) ?? []).first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func number(_ path: String...) -> Double? {
            let steps = path.map { "*[local-name()='\($0)']" }.joined(separator: "/")
            return ((try? root.nodes(forXPath: ".//" + steps)) ?? []).first?.stringValue.flatMap { Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        func attribute(_ name: String) -> String? { (root as? XMLElement)?.attribute(forName: name)?.stringValue }
    }

    static func decimal(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...4)).grouping(.never).locale(Locale(identifier: "en_US_POSIX"))) }
}

actor OnvifCamera: CameraControl {
    private let device: URL
    private let login: DeviceLogin
    /// The clock of a camera is often wrong, and it refuses a time that is not
    /// its own.
    private var ahead = 0.0
    /// The newer way to sign in, once the camera has asked for it.
    private var usesHTTP = false
    private var media: URL?, motors: URL?, imaging: URL?
    private var profile = "", source = ""

    init(host: String, port: UInt16?, login: DeviceLogin) throws {
        let host = host.trimmingCharacters(in: .whitespaces)
        // What the search found is a whole address.
        if let whole = URL(string: host), whole.scheme == "http", whole.host() != nil { device = whole } else {
            var parts = URLComponents()
            (parts.scheme, parts.host, parts.port, parts.path) = ("http", host, port.map(Int.init), "/onvif/device_service")
            guard let url = parts.url, url.host()?.isEmpty == false else { throw CameraFault(kind: .silent) }
            device = url
        }
        self.login = login
    }

    // MARK: - Talking

    private func ask(_ url: URL, _ action: String, _ body: String, isOpen: Bool = false) async throws -> Onvif.Answer {
        for attempt in 0..<2 {
            let data = Onvif.envelope(body, isOpen || usesHTTP ? nil : login, at: .now.addingTimeInterval(ahead))
            var heads = ["Content-Type": "application/soap+xml; charset=utf-8; action=\"\(action)\""]
            if usesHTTP, let challenge, let answer = login.answer(to: challenge, method: "POST", path: DeviceTalk.path(url)) { heads["Authorization"] = answer }
            let answer = try await DeviceTalk.post(url, data, heads: heads)
            if answer.status == 401, let asked = answer.heads["www-authenticate"], attempt == 0, !login.isEmpty {
                (challenge, usesHTTP) = (asked, true)
                continue
            }
            if answer.status == 401 { throw CameraFault(kind: .password) }
            guard let xml = try? Onvif.Answer(answer.body) else { throw CameraFault(kind: .silent) }
            if answer.status != 200 || !xml.all("Fault").isEmpty {
                let words = xml.text("Reason", "Text") ?? "", code = xml.all("Subcode").map { $0.root.stringValue ?? "" }.joined()
                throw CameraFault(kind: code.contains("NotAuthorized") || code.contains("FailedAuthentication") ? .password : .refused, text: code.contains("NotAuthorized") ? "" : words)
            }
            return xml
        }
        throw CameraFault(kind: .password)
    }
    private var challenge: [String]?

    /// The path is the camera's, the address the one that was reached: behind a
    /// router it tells its inner one, and the port is another one there too.
    /// That of the picture is not the one of these questions, and stays.
    private func reachable(_ text: String?) -> URL? {
        guard let text, var parts = URLComponents(string: text), parts.host != nil else { return nil }
        if parts.host != device.host(), parts.scheme == "http" { parts.port = device.port }
        parts.host = device.host()
        return parts.url
    }

    func open() async throws -> CameraPowers {
        if let answer = try? await ask(device, "http://www.onvif.org/ver10/device/wsdl/GetSystemDateAndTime", "<tds:GetSystemDateAndTime/>", isOpen: true),
           let time = answer.all("UTCDateTime").first, let year = time.number("Year"), let month = time.number("Month"), let day = time.number("Day"),
           let hour = time.number("Hour"), let minute = time.number("Minute"), let second = time.number("Second") {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            if let date = calendar.date(from: DateComponents(year: Int(year), month: Int(month), day: Int(day), hour: Int(hour), minute: Int(minute), second: Int(second))) { ahead = date.timeIntervalSinceNow }
        }
        let can = try await ask(device, "http://www.onvif.org/ver10/device/wsdl/GetCapabilities", "<tds:GetCapabilities><tds:Category>All</tds:Category></tds:GetCapabilities>")
        media = reachable(can.text("Media", "XAddr"))
        motors = reachable(can.text("PTZ", "XAddr"))
        imaging = reachable(can.text("Imaging", "XAddr"))
        guard let media else { throw CameraFault(kind: .unsuitable) }
        let profiles = try await ask(media, "http://www.onvif.org/ver10/media/wsdl/GetProfiles", "<trt:GetProfiles/>").all("Profiles")
        guard let chosen = profiles.first(where: { !$0.all("PTZConfiguration").isEmpty }) ?? profiles.first, let token = chosen.attribute("token") else { throw CameraFault(kind: .unsuitable) }
        profile = token
        source = chosen.text("VideoSourceConfiguration", "SourceToken") ?? ""
        var out = CameraPowers()
        let isMotor = motors != nil && !chosen.all("PTZConfiguration").isEmpty
        (out.moves, out.zooms, out.remembers, out.listsPlaces) = (isMotor, isMotor, isMotor, isMotor)
        if let info = try? await ask(device, "http://www.onvif.org/ver10/device/wsdl/GetDeviceInformation", "<tds:GetDeviceInformation/>") {
            out.model = [info.text("Manufacturer"), info.text("Model")].compactMap { $0 }.joined(separator: " ")
        }
        let uri = try? await ask(media, "http://www.onvif.org/ver10/media/wsdl/GetStreamUri", """
        <trt:GetStreamUri><trt:StreamSetup><tt:Stream>RTP-Unicast</tt:Stream><tt:Transport><tt:Protocol>RTSP</tt:Protocol></tt:Transport></trt:StreamSetup>\
        <trt:ProfileToken>\(Onvif.escaped(profile))</trt:ProfileToken></trt:GetStreamUri>
        """)
        out.stream = reachable(uri?.text("MediaUri", "Uri"))
        guard let imaging, !source.isEmpty else { return out }
        let which = "<timg:VideoSourceToken>\(Onvif.escaped(source))</timg:VideoSourceToken>"
        if let options = try? await ask(imaging, "http://www.onvif.org/ver20/imaging/wsdl/GetOptions", "<timg:GetOptions>\(which)</timg:GetOptions>") {
            for (dial, path) in Self.dials {
                let found = path.count == 1 ? options.all(path[0]) : options.all(path[0], path[1])
                // The time of a picture and the gain have a lowest and a highest
                // besides, with names of their own.
                guard let range = found.first(where: { $0.number("Min") != nil }), let low = range.number("Min"), let high = range.number("Max"), high > low else { continue }
                out.dials[dial] = .init(low: low, high: high, step: (high - low) / 100)
            }
            for (which, path) in Self.switches where options.all(path[0], path[1]).count > 1 || !options.all(path[0]).isEmpty { out.switches.insert(which) }
        }
        out.focuses = (try? await ask(imaging, "http://www.onvif.org/ver20/imaging/wsdl/GetMoveOptions", "<timg:GetMoveOptions>\(which)</timg:GetMoveOptions>"))?.all("Continuous").isEmpty == false
        return out
    }

    private static let dials: [(CameraDial, [String])] = [
        (.brightness, ["Brightness"]), (.saturation, ["ColorSaturation"]), (.contrast, ["Contrast"]), (.sharpness, ["Sharpness"]), (.shutter, ["Exposure", "ExposureTime"]),
        (.gain, ["Exposure", "Gain"]), (.iris, ["Exposure", "Iris"]), (.redGain, ["WhiteBalance", "YrGain"]), (.blueGain, ["WhiteBalance", "YbGain"]),
    ]
    private static let switches: [(CameraSwitch, [String])] = [
        (.autoFocus, ["Focus", "AutoFocusModes"]), (.autoExposure, ["Exposure", "Mode"]), (.autoWhite, ["WhiteBalance", "Mode"]), (.backlight, ["BacklightCompensation", "Mode"]),
    ]

    func status() async throws -> CameraStatus {
        guard let imaging, !source.isEmpty else { return CameraStatus() }
        let answer = try await ask(imaging, "http://www.onvif.org/ver20/imaging/wsdl/GetImagingSettings",
                                   "<timg:GetImagingSettings><timg:VideoSourceToken>\(Onvif.escaped(source))</timg:VideoSourceToken></timg:GetImagingSettings>")
        var out = CameraStatus()
        for (dial, value) in [(CameraDial.brightness, answer.number("Brightness")), (.saturation, answer.number("ColorSaturation")), (.contrast, answer.number("Contrast")),
                              (.sharpness, answer.number("Sharpness")), (.shutter, answer.number("Exposure", "ExposureTime")), (.gain, answer.number("Exposure", "Gain")),
                              (.iris, answer.number("Exposure", "Iris")), (.redGain, answer.number("WhiteBalance", "CrGain")), (.blueGain, answer.number("WhiteBalance", "CbGain"))] {
            if let value { out.dials[dial] = value }
        }
        if let mode = answer.text("Focus", "AutoFocusMode") { out.switches[.autoFocus] = mode == "AUTO" }
        if let mode = answer.text("Exposure", "Mode") { out.switches[.autoExposure] = mode == "AUTO" }
        if let mode = answer.text("WhiteBalance", "Mode") { out.switches[.autoWhite] = mode == "AUTO" }
        if let mode = answer.text("BacklightCompensation", "Mode") { out.switches[.backlight] = mode == "ON" }
        return out
    }

    // MARK: - Doing it

    private func motor(_ name: String, _ inside: String) async throws -> Onvif.Answer {
        guard let motors else { throw CameraFault(kind: .refused) }
        return try await ask(motors, "http://www.onvif.org/ver20/ptz/wsdl/" + name, "<tptz:\(name)><tptz:ProfileToken>\(Onvif.escaped(profile))</tptz:ProfileToken>\(inside)</tptz:\(name)>")
    }

    /// With an end of its own: if this Mac falls asleep meanwhile, the camera
    /// does not turn on and on.
    func move(pan: Double, tilt: Double) async throws {
        if abs(pan) < 0.02, abs(tilt) < 0.02 { return _ = try await motor("Stop", "<tptz:PanTilt>true</tptz:PanTilt><tptz:Zoom>false</tptz:Zoom>") }
        _ = try await motor("ContinuousMove", "<tptz:Velocity><tt:PanTilt x=\"\(Onvif.decimal(pan))\" y=\"\(Onvif.decimal(tilt))\"/></tptz:Velocity><tptz:Timeout>PT5S</tptz:Timeout>")
    }
    func zoom(_ speed: Double) async throws {
        if abs(speed) < 0.02 { return _ = try await motor("Stop", "<tptz:PanTilt>false</tptz:PanTilt><tptz:Zoom>true</tptz:Zoom>") }
        _ = try await motor("ContinuousMove", "<tptz:Velocity><tt:Zoom x=\"\(Onvif.decimal(speed))\"/></tptz:Velocity><tptz:Timeout>PT5S</tptz:Timeout>")
    }
    func home() async throws { _ = try await motor("GotoHomePosition", "") }

    func focus(_ speed: Double) async throws {
        guard let imaging else { throw CameraFault(kind: .refused) }
        let which = "<timg:VideoSourceToken>\(Onvif.escaped(source))</timg:VideoSourceToken>"
        if abs(speed) < 0.02 { _ = try await ask(imaging, "http://www.onvif.org/ver20/imaging/wsdl/FocusStop", "<timg:Stop>\(which)</timg:Stop>") } else {
            _ = try await ask(imaging, "http://www.onvif.org/ver20/imaging/wsdl/Move", "<timg:Move>\(which)<timg:Focus><tt:Continuous><tt:Speed>\(Onvif.decimal(speed))</tt:Speed></tt:Continuous></timg:Focus></timg:Move>")
        }
    }

    private func set(_ inside: String) async throws {
        guard let imaging else { throw CameraFault(kind: .refused) }
        _ = try await ask(imaging, "http://www.onvif.org/ver20/imaging/wsdl/SetImagingSettings",
                          "<timg:SetImagingSettings><timg:VideoSourceToken>\(Onvif.escaped(source))</timg:VideoSourceToken><timg:ImagingSettings>\(inside)</timg:ImagingSettings><timg:ForcePersistence>true</timg:ForcePersistence></timg:SetImagingSettings>")
    }

    func set(_ dial: CameraDial, _ value: Double) async throws {
        let value = Onvif.decimal(value)
        let inside: String? = switch dial {
        case .brightness: "<tt:Brightness>\(value)</tt:Brightness>"
        case .saturation: "<tt:ColorSaturation>\(value)</tt:ColorSaturation>"
        case .contrast: "<tt:Contrast>\(value)</tt:Contrast>"
        case .sharpness: "<tt:Sharpness>\(value)</tt:Sharpness>"
        case .shutter: "<tt:Exposure><tt:Mode>MANUAL</tt:Mode><tt:ExposureTime>\(value)</tt:ExposureTime></tt:Exposure>"
        case .gain: "<tt:Exposure><tt:Mode>MANUAL</tt:Mode><tt:Gain>\(value)</tt:Gain></tt:Exposure>"
        case .iris: "<tt:Exposure><tt:Mode>MANUAL</tt:Mode><tt:Iris>\(value)</tt:Iris></tt:Exposure>"
        case .redGain: "<tt:WhiteBalance><tt:Mode>MANUAL</tt:Mode><tt:CrGain>\(value)</tt:CrGain></tt:WhiteBalance>"
        case .blueGain: "<tt:WhiteBalance><tt:Mode>MANUAL</tt:Mode><tt:CbGain>\(value)</tt:CbGain></tt:WhiteBalance>"
        default: nil
        }
        guard let inside else { throw CameraFault(kind: .refused) }
        try await set(inside)
    }

    func turn(_ which: CameraSwitch, _ isOn: Bool) async throws {
        let mode = isOn ? "AUTO" : "MANUAL"
        let inside = switch which {
        case .autoFocus: "<tt:Focus><tt:AutoFocusMode>\(mode)</tt:AutoFocusMode></tt:Focus>"
        case .autoExposure: "<tt:Exposure><tt:Mode>\(mode)</tt:Mode></tt:Exposure>"
        case .autoWhite: "<tt:WhiteBalance><tt:Mode>\(mode)</tt:Mode></tt:WhiteBalance>"
        case .backlight: "<tt:BacklightCompensation><tt:Mode>\(isOn ? "ON" : "OFF")</tt:Mode></tt:BacklightCompensation>"
        }
        try await set(inside)
    }

    func push(_ push: CameraPush) async throws { throw CameraFault(kind: .refused) }

    // MARK: - Places

    /// Over the old one by its token: it keeps its name in the camera. A new one
    /// gets a name nobody else has, as a camera refuses the same name again.
    func remember(_ slot: Int, over old: CameraPlace?) async throws -> CameraPlace {
        if case .token(let token) = old, (try? await motor("SetPreset", "<tptz:PresetToken>\(Onvif.escaped(token))</tptz:PresetToken>")) != nil { return .token(token) }
        let name = "TopPresenter " + UUID().uuidString.prefix(4)
        guard let token = try await motor("SetPreset", "<tptz:PresetName>\(name)</tptz:PresetName>").text("PresetToken"), !token.isEmpty else { throw CameraFault(kind: .refused) }
        return .token(token)
    }

    func go(to place: CameraPlace, speed: Double) async throws {
        guard case .token(let token) = place else { throw CameraFault(kind: .refused) }
        let speed = Onvif.decimal(max(speed, 0.05))
        _ = try await motor("GotoPreset", "<tptz:PresetToken>\(Onvif.escaped(token))</tptz:PresetToken><tptz:Speed><tt:PanTilt x=\"\(speed)\" y=\"\(speed)\"/><tt:Zoom x=\"\(speed)\"/></tptz:Speed>")
    }

    func known() async throws -> [(name: String, place: CameraPlace)] {
        try await motor("GetPresets", "").all("Preset").compactMap { preset in
            guard let token = preset.attribute("token") else { return nil }
            let name = preset.text("Name") ?? ""
            return (name.isEmpty ? token : name, .token(token))
        }
    }

    func close() {}
}
