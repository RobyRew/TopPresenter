//
//  UsbCamera.swift
//  TopPresenter
//
//  The controls of a USB camera, as the USB Video Class describes them. macOS
//  shows its picture and hides the rest; the questions go beside the picture,
//  over the line every USB device has for them.
//

import Foundation
import IOKit
import IOKit.usb

/// What is asked and answered, without a camera.
nonisolated enum Uvc {
    /// One thing that can be set: where it lives, its number, how it is written.
    struct Control: Equatable, Sendable {
        enum Unit: Sendable { case camera, processing }
        var unit: Unit
        var selector: UInt8
        /// Its place in the list of what the unit can do.
        var bit: Int
        var size: Int
        var isSigned = false
    }

    static let autoExposure = Control(unit: .camera, selector: 0x02, bit: 1, size: 1)
    static let autoFocus = Control(unit: .camera, selector: 0x08, bit: 17, size: 1)
    static let autoWhite = Control(unit: .processing, selector: 0x0B, bit: 12, size: 1)
    static let zoom = Control(unit: .camera, selector: 0x0B, bit: 9, size: 2)
    static let zoomSpeed = Control(unit: .camera, selector: 0x0C, bit: 10, size: 3)
    static let place = Control(unit: .camera, selector: 0x0D, bit: 11, size: 8, isSigned: true)
    static let placeSpeed = Control(unit: .camera, selector: 0x0E, bit: 12, size: 4)

    static func control(_ dial: CameraDial) -> Control? {
        switch dial {
        case .shutter: .init(unit: .camera, selector: 0x04, bit: 3, size: 4)
        case .focus: .init(unit: .camera, selector: 0x06, bit: 5, size: 2)
        case .iris: .init(unit: .camera, selector: 0x09, bit: 7, size: 2)
        case .brightness: .init(unit: .processing, selector: 0x02, bit: 0, size: 2, isSigned: true)
        case .contrast: .init(unit: .processing, selector: 0x03, bit: 1, size: 2)
        case .hue: .init(unit: .processing, selector: 0x06, bit: 2, size: 2, isSigned: true)
        case .saturation: .init(unit: .processing, selector: 0x07, bit: 3, size: 2)
        case .sharpness: .init(unit: .processing, selector: 0x08, bit: 4, size: 2)
        case .temperature: .init(unit: .processing, selector: 0x0A, bit: 6, size: 2)
        case .gain: .init(unit: .processing, selector: 0x04, bit: 9, size: 2)
        case .compensation, .bright, .redGain, .blueGain: nil
        }
    }

    static func number(_ bytes: some Collection<UInt8>, isSigned: Bool) -> Int {
        let raw = bytes.reversed().reduce(0) { $0 << 8 | Int($1) }, bits = bytes.count * 8
        return isSigned && raw >> (bits - 1) & 1 == 1 ? raw - 1 << bits : raw
    }
    static func bytes(_ value: Int, _ size: Int) -> [UInt8] { (0..<size).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }

    /// The units of the camera, out of what it tells about itself.
    struct Units: Equatable, Sendable {
        var interface: UInt8 = 0
        var camera: UInt8 = 0, processing: UInt8 = 0
        var cameraCan = 0, processingCan = 0

        func has(_ control: Control) -> Bool { (control.unit == .camera ? cameraCan : processingCan) >> control.bit & 1 == 1 && id(control) != 0 }
        func id(_ control: Control) -> UInt8 { control.unit == .camera ? camera : processing }

        /// Every description begins with its length and its kind.
        init?(configuration: [UInt8]) {
            var at = 0, isVideoControl = false, isFound = false
            while at + 2 <= configuration.count {
                let length = Int(configuration[at]), kind = configuration[at + 1]
                guard length >= 2, at + length <= configuration.count else { break }
                let part = Array(configuration[at..<(at + length)])
                if kind == 0x04, length >= 9 {
                    // Of several cameras in one device, the first.
                    isVideoControl = part[5] == 0x0E && part[6] == 0x01 && !isFound
                    if isVideoControl { (interface, isFound) = (part[2], true) }
                } else if kind == 0x24, isVideoControl, length >= 4 {
                    switch part[2] {
                    case 0x02 where length > 14 && part[4] == 0x01 && part[5] == 0x02:
                        camera = part[3]
                        cameraCan = Uvc.number(part[15...].prefix(Int(part[14])), isSigned: false)
                    case 0x05 where length > 7:
                        processing = part[3]
                        processingCan = Uvc.number(part[8...].prefix(Int(part[7])), isSigned: false)
                    default: break
                    }
                }
                at += length
            }
            guard isFound, camera != 0 || processing != 0 else { return nil }
        }
    }

    /// The name AVFoundation has for a USB camera: its place on the bus, its
    /// maker and its kind, in hexadecimal.
    static func device(in id: String) -> (location: UInt32, maker: UInt16, kind: UInt16)? {
        guard id.lowercased().hasPrefix("0x"), let number = UInt64(id.dropFirst(2), radix: 16) else { return nil }
        return (UInt32(truncatingIfNeeded: number >> 32), UInt16(truncatingIfNeeded: number >> 16), UInt16(truncatingIfNeeded: number))
    }
}

/// Asks a device a question. Another one stands in for it in tests.
nonisolated protocol UsbLine: Sendable {
    /// What it tells about itself.
    func configuration() -> [UInt8]?
    /// nil: it did not take it.
    func ask(_ request: UInt8, _ value: UInt16, _ index: UInt16, _ size: Int) -> [UInt8]?
    func tell(_ value: UInt16, _ index: UInt16, _ bytes: [UInt8]) -> Bool
    /// False once its plug is out, also when it is in again.
    var isThere: Bool { get }
}

actor UsbCamera: CameraControl {
    private let line: any UsbLine
    private var units: Uvc.Units?
    private var ranges: [CameraDial: CameraPowers.Range] = [:]
    /// Without speeds of its own it is moved step by step.
    private var isStepping: Task<Void, Never>?
    private var pace = (pan: 0.0, tilt: 0.0, zoom: 0.0, focus: 0.0)

    init(_ line: any UsbLine) { self.line = line }

    /// nil: it is not a USB camera.
    static func of(_ device: String) -> UsbCamera? { UsbDevice(device).map(UsbCamera.init) }

    private enum Ask { static let now: UInt8 = 0x81, least: UInt8 = 0x82, most: UInt8 = 0x83, step: UInt8 = 0x84, standard: UInt8 = 0x87 }

    private func get(_ control: Uvc.Control, _ what: UInt8 = Ask.now) -> [UInt8]? {
        guard let units, units.has(control) else { return nil }
        return line.ask(what, UInt16(control.selector) << 8, UInt16(units.id(control)) << 8 | UInt16(units.interface), control.size)
    }
    private func put(_ control: Uvc.Control, _ bytes: [UInt8]) throws {
        guard let units, units.has(control), line.tell(UInt16(control.selector) << 8, UInt16(units.id(control)) << 8 | UInt16(units.interface), bytes) else { throw CameraFault(kind: line.isThere ? .refused : .unplugged) }
    }
    private func value(_ control: Uvc.Control, _ what: UInt8 = Ask.now) -> Int? { get(control, what).map { Uvc.number($0, isSigned: control.isSigned) } }

    private func range(_ control: Uvc.Control) -> CameraPowers.Range? {
        guard let low = value(control, Ask.least), let high = value(control, Ask.most), high > low else { return nil }
        return .init(low: Double(low), high: Double(high), step: Double(max(value(control, Ask.step) ?? 1, 1)), standard: value(control, Ask.standard).map(Double.init))
    }

    func open() async throws -> CameraPowers {
        guard let found = line.configuration().flatMap(Uvc.Units.init) else { throw CameraFault(kind: .unsuitable) }
        units = found
        var out = CameraPowers()
        for dial in CameraDial.allCases { if let control = Uvc.control(dial), let range = range(control) { out.dials[dial] = range } }
        ranges = out.dials
        out.moves = get(Uvc.place) != nil || found.has(Uvc.placeSpeed)
        out.zooms = value(Uvc.zoom) != nil || found.has(Uvc.zoomSpeed)
        out.focuses = out.dials[.focus] != nil
        out.remembers = get(Uvc.place) != nil || value(Uvc.zoom) != nil
        for (which, control) in [(CameraSwitch.autoFocus, Uvc.autoFocus), (.autoExposure, Uvc.autoExposure), (.autoWhite, Uvc.autoWhite)] where value(control) != nil { out.switches.insert(which) }
        guard !out.dials.isEmpty || out.moves || out.zooms || !out.switches.isEmpty else { throw CameraFault(kind: .unsuitable) }
        return out
    }

    func status() async throws -> CameraStatus {
        var out = CameraStatus()
        for dial in ranges.keys { if let control = Uvc.control(dial), let now = value(control) { out.dials[dial] = Double(now) } }
        if let now = value(Uvc.autoFocus) { out.switches[.autoFocus] = now == 1 }
        // One of four ways, of which one alone is by hand.
        if let now = value(Uvc.autoExposure) { out.switches[.autoExposure] = now != 1 }
        if let now = value(Uvc.autoWhite) { out.switches[.autoWhite] = now == 1 }
        return out
    }

    func set(_ dial: CameraDial, _ new: Double) async throws {
        guard let control = Uvc.control(dial), let range = ranges[dial] else { throw CameraFault(kind: .refused) }
        try put(control, Uvc.bytes(Int(min(max(new, range.low), range.high).rounded()), control.size))
    }

    func turn(_ which: CameraSwitch, _ isOn: Bool) async throws {
        switch which {
        case .autoFocus: try put(Uvc.autoFocus, [isOn ? 1 : 0])
        case .autoWhite: try put(Uvc.autoWhite, [isOn ? 1 : 0])
        case .autoExposure:
            // Wholly automatic, or the time alone: a camera has one of the two.
            if isOn { do { try put(Uvc.autoExposure, [2]) } catch { try put(Uvc.autoExposure, [8]) } } else { try put(Uvc.autoExposure, [1]) }
        case .backlight: throw CameraFault(kind: .refused)
        }
    }
    func push(_ push: CameraPush) async throws { throw CameraFault(kind: .refused) }

    // MARK: - Moving

    func move(pan: Double, tilt: Double) async throws {
        if let units, units.has(Uvc.placeSpeed) {
            let most = get(Uvc.placeSpeed, Ask.most) ?? [0, 1, 0, 1]
            func one(_ part: Double, _ most: UInt8) -> [UInt8] { [part > 0.02 ? 1 : part < -0.02 ? 0xFF : 0, UInt8(max(1, (abs(part) * Double(max(most, 1))).rounded()))] }
            return try put(Uvc.placeSpeed, one(pan, most[1]) + one(tilt, most[3]))
        }
        (pace.pan, pace.tilt) = (pan, tilt)
        try step()
    }

    func zoom(_ speed: Double) async throws {
        if let units, units.has(Uvc.zoomSpeed), value(Uvc.zoom) == nil {
            let most = get(Uvc.zoomSpeed, Ask.most)?.last ?? 1
            return try put(Uvc.zoomSpeed, [speed > 0.02 ? 1 : speed < -0.02 ? 0xFF : 0, 0, UInt8(max(1, (abs(speed) * Double(max(most, 1))).rounded()))])
        }
        pace.zoom = speed
        try step()
    }

    /// Twenty times a second a little further, until the stick is let go.
    private func step() throws {
        guard line.isThere else { throw CameraFault(kind: .unplugged) }
        guard isStepping == nil else { return }
        isStepping = Task {
            while !Task.isCancelled, abs(pace.pan) > 0.02 || abs(pace.tilt) > 0.02 || abs(pace.zoom) > 0.02 || abs(pace.focus) > 0.02 {
                if abs(pace.pan) > 0.02 || abs(pace.tilt) > 0.02, let now = place(), let low = get(Uvc.place, Ask.least), let high = get(Uvc.place, Ask.most) {
                    // Across the whole way in three seconds.
                    func next(_ now: Int, _ from: Int, _ part: Double) -> Int {
                        let least = Uvc.number(low[from..<(from + 4)], isSigned: true), most = Uvc.number(high[from..<(from + 4)], isSigned: true)
                        return min(max(now + Int(part * Double(most - least) / 60), least), most)
                    }
                    try? put(Uvc.place, Uvc.bytes(next(now.pan, 0, pace.pan), 4) + Uvc.bytes(next(now.tilt, 4, pace.tilt), 4))
                }
                if abs(pace.zoom) > 0.02, let now = value(Uvc.zoom), let range = range(Uvc.zoom) {
                    let by = pace.zoom * (range.high - range.low) / 60, way = abs(by) < 1 ? (by > 0 ? 1 : -1) : by.rounded()
                    try? put(Uvc.zoom, Uvc.bytes(Int(min(max(Double(now) + way, range.low), range.high)), 2))
                }
                if abs(pace.focus) > 0.02, let range = ranges[.focus], let control = Uvc.control(.focus), let now = value(control) {
                    let by = pace.focus * (range.high - range.low) / 60, way = abs(by) < 1 ? (by > 0 ? 1 : -1) : by.rounded()
                    try? await set(.focus, Double(now) + way)
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            isStepping = nil
        }
    }

    func focus(_ speed: Double) async throws {
        pace.focus = speed
        try step()
    }

    func home() async throws {
        if get(Uvc.place) != nil { try put(Uvc.place, get(Uvc.place, Ask.standard) ?? [UInt8](repeating: 0, count: 8)) }
        if let range = range(Uvc.zoom) { try put(Uvc.zoom, Uvc.bytes(Int(range.standard ?? range.low), 2)) }
    }

    private func place() -> (pan: Int, tilt: Int)? {
        get(Uvc.place).map { (Uvc.number($0[0..<4], isSigned: true), Uvc.number($0[4..<8], isSigned: true)) }
    }

    func remember(_ slot: Int, over old: CameraPlace?) async throws -> CameraPlace {
        let place = place(), zoom = value(Uvc.zoom)
        guard place != nil || zoom != nil else { throw CameraFault(kind: .refused) }
        let focus = value(Uvc.autoFocus) == 1 ? nil : Uvc.control(.focus).flatMap { value($0) }
        return .position(pan: place?.pan ?? 0, tilt: place?.tilt ?? 0, zoom: zoom ?? 0, focus: focus)
    }

    func go(to place: CameraPlace, speed: Double) async throws {
        guard case .position(let pan, let tilt, let zoom, let focus) = place else { throw CameraFault(kind: .refused) }
        if get(Uvc.place) != nil { try put(Uvc.place, Uvc.bytes(pan, 4) + Uvc.bytes(tilt, 4)) }
        if value(Uvc.zoom) != nil { try put(Uvc.zoom, Uvc.bytes(zoom, 2)) }
        if let focus {
            try? await turn(.autoFocus, false)
            try await set(.focus, Double(focus))
        } else {
            // The place before it may have been focused by hand.
            try? await turn(.autoFocus, true)
        }
    }

    func close() async {
        isStepping?.cancel()
        pace = (0, 0, 0, 0)
    }
}

// MARK: - The device itself

/// Over IOKit. The device is not opened: macOS holds it for the picture, and
/// questions beside it are answered all the same.
nonisolated final class UsbDevice: UsbLine, @unchecked Sendable {
    private typealias Device = UnsafeMutablePointer<UnsafeMutablePointer<IOUSBDeviceInterface182>?>
    private let device: Device
    /// macOS gives it another number when it is plugged in again.
    private let number: UInt64
    private let lock = NSLock()

    /// Uuids of IOUSBLib.h, where they are macros.
    private static func uuid(_ b: [UInt8]) -> CFUUID {
        CFUUIDGetConstantUUIDWithBytes(nil, b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15])
    }
    nonisolated(unsafe) private static let client = uuid([0x9D, 0xC7, 0xB7, 0x80, 0x9E, 0xC0, 0x11, 0xD4, 0xA5, 0x4F, 0x00, 0x0A, 0x27, 0x05, 0x28, 0x61])
    nonisolated(unsafe) private static let plugIn = uuid([0xC2, 0x44, 0xE8, 0x58, 0x10, 0x9C, 0x11, 0xD4, 0x91, 0xD4, 0x00, 0x50, 0xE4, 0xC6, 0x42, 0x6F])
    nonisolated(unsafe) private static let interface = uuid([0x15, 0x2F, 0xC4, 0x96, 0x48, 0x91, 0x11, 0xD5, 0x9D, 0x52, 0x00, 0x0A, 0x27, 0x80, 0x1E, 0x86])

    init?(_ id: String) {
        guard let (location, maker, kind) = Uvc.device(in: id), let matching = IOServiceMatching("IOUSBHostDevice") else { return nil }
        var all: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &all) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(all) }
        var found: Device?, entry: UInt64 = 0
        while found == nil, case let service = IOIteratorNext(all), service != 0 {
            defer { IOObjectRelease(service) }
            func number(_ key: String) -> Int? { (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue }
            guard number("locationID") == Int(location), number("idVendor") == Int(maker), number("idProduct") == Int(kind) else { continue }
            found = Self.open(service)
            IORegistryEntryGetRegistryEntryID(service, &entry)
        }
        guard let found else { return nil }
        (device, number) = (found, entry)
    }

    var isThere: Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(number))
        guard service != 0 else { return false }
        IOObjectRelease(service)
        return true
    }

    private static func open(_ service: io_service_t) -> Device? {
        var plug: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?, score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(service, client, plugIn, &plug, &score) == KERN_SUCCESS, let plug, let inside = plug.pointee?.pointee else { return nil }
        defer { _ = inside.Release(plug) }
        var out: LPVOID?
        guard inside.QueryInterface(plug, CFUUIDGetUUIDBytes(interface), &out) == S_OK, let out else { return nil }
        return out.assumingMemoryBound(to: UnsafeMutablePointer<IOUSBDeviceInterface182>?.self)
    }

    deinit { _ = device.pointee?.pointee.Release(device) }

    func configuration() -> [UInt8]? {
        lock.withLock {
            var out: IOUSBConfigurationDescriptorPtr?
            guard device.pointee?.pointee.GetConfigurationDescriptorPtr(device, 0, &out) == kIOReturnSuccess, let out else { return nil }
            let length = Int(UInt16(littleEndian: out.pointee.wTotalLength))
            return Array(UnsafeRawBufferPointer(start: out, count: length))
        }
    }

    private func request(_ kind: UInt8, _ request: UInt8, _ value: UInt16, _ index: UInt16, _ data: UnsafeMutableRawPointer, _ size: Int) -> Int? {
        lock.withLock {
            var ask = IOUSBDevRequestTO(bmRequestType: kind, bRequest: request, wValue: value, wIndex: index, wLength: UInt16(size), pData: data, wLenDone: 0, noDataTimeout: 500, completionTimeout: 500)
            guard device.pointee?.pointee.DeviceRequestTO(device, &ask) == kIOReturnSuccess else { return nil }
            return Int(ask.wLenDone)
        }
    }

    func ask(_ what: UInt8, _ value: UInt16, _ index: UInt16, _ size: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: size)
        let done = bytes.withUnsafeMutableBytes { request(0xA1, what, value, index, $0.baseAddress!, size) }
        return done == size ? bytes : nil
    }

    func tell(_ value: UInt16, _ index: UInt16, _ bytes: [UInt8]) -> Bool {
        var bytes = bytes
        let size = bytes.count
        return bytes.withUnsafeMutableBytes { request(0x21, 0x01, value, index, $0.baseAddress!, size) } != nil
    }
}
