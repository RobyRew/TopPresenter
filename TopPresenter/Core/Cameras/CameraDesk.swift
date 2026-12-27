//
//  CameraDesk.swift
//  TopPresenter
//
//  The cameras of the house: where each picture comes from, how each is
//  controlled, and the places it goes to with one click.
//

import AppKit
import CoreImage
import Observation

struct CameraPreset: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    /// Where the camera itself looks. nil: it has no motor, or is not
    /// controlled.
    var place: CameraPlace?
    var framing = Framing.whole
    var grade = Grade.plain
    /// Light and white by hand, where they were kept with the place.
    var dials: [CameraDial: Double]?
    var switches: [CameraSwitch: Bool]?
}

struct StudioCamera: Identifiable, Codable, Equatable {
    /// How it is controlled.
    enum Reach: Codable, Equatable {
        case none
        /// Over the line its picture comes on.
        case usb
        case visca(host: String, port: UInt16?, line: ViscaCamera.Line)
        case onvif(host: String, port: UInt16?)
    }

    var id = UUID()
    var name = ""
    /// The id macOS has for it; nil: its picture comes over the network.
    var device: String?
    /// Of the picture, without a password.
    var address = ""
    var user = ""
    var reach = Reach.none
    var isUpsideDown = false
    var framing = Framing.whole
    var grade = Grade.plain
    var presets: [CameraPreset] = []
    /// How fast it goes to a place, from 0 to 1, and the seconds a part of the
    /// picture takes to become another.
    var speed = 0.6
    var length = 1.5

    /// The name layers and scenes know it by.
    var source: String { device ?? "net:" + id.uuidString }
    var isPlain: Bool { framing == .whole && grade == .plain && !isUpsideDown }
}

extension StudioCamera {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ other: T) -> T { (try? c.decode(T.self, forKey: key)) ?? other }
        self.init()
        id = try c.decode(UUID.self, forKey: .id)
        name = read(.name, "")
        device = try? c.decode(String.self, forKey: .device)
        address = read(.address, "")
        user = read(.user, "")
        reach = read(.reach, .none)
        isUpsideDown = read(.isUpsideDown, false)
        framing = read(.framing, .whole)
        grade = read(.grade, .plain)
        presets = read(.presets, [])
        speed = read(.speed, 0.6)
        length = read(.length, 1.5)
    }
}

@Observable
@MainActor
final class CameraDesk {
    enum Link: Equatable {
        case none, asking
        case ready(CameraPowers)
        case failed(String)

        var powers: CameraPowers? { if case .ready(let powers) = self { powers } else { nil } }
    }

    /// What the stick asks for; 0 is still.
    struct Pull: Equatable {
        var pan = 0.0, tilt = 0.0, zoom = 0.0, focus = 0.0
        var isStill: Bool { self == Pull() }
    }

    @ObservationIgnored private let devices: CaptureDevices
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keys: StreamKeys
    /// Small pictures of the places.
    @ObservationIgnored private let folder: URL
    /// Another one stands in for the cameras in tests.
    @ObservationIgnored var reach: @MainActor (StudioCamera, DeviceLogin) throws -> (any CameraControl)? = CameraDesk.control

    private static let key = "cameras"
    private(set) var cameras: [StudioCamera] {
        didSet { if cameras != oldValue, let data = try? JSONEncoder().encode(cameras) { defaults.set(data, forKey: Self.key) } }
    }
    private(set) var links: [UUID: Link] = [:]
    private(set) var statuses: [UUID: CameraStatus] = [:]
    /// The place each went to last; nil once it was moved by hand.
    private(set) var places: [UUID: CameraPreset.ID] = [:]
    /// What did not succeed last, in words.
    private(set) var faults: [UUID: String] = [:]
    /// Counted up when a picture of a place was taken anew.
    private(set) var pictures = 0

    @ObservationIgnored private var controls: [UUID: any CameraControl] = [:]
    @ObservationIgnored private var opening: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var pulls: [UUID: Pull] = [:]
    @ObservationIgnored private var pulling: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var turning: [UUID: [CameraDial: Double]] = [:]
    /// Answers in a row that did not come.
    @ObservationIgnored private var silences: [UUID: Int] = [:]
    /// Plugged out while they were connected.
    @ObservationIgnored private var unplugged: Set<UUID> = []
    @ObservationIgnored private var stills = NSCache<NSUUID, NSImage>()

    init(_ devices: CaptureDevices, defaults: UserDefaults, keys: StreamKeys = .keychain, folder: URL = .applicationSupportDirectory.appending(path: "CameraPlaces", directoryHint: .isDirectory)) {
        (self.devices, self.defaults, self.keys, self.folder) = (devices, defaults, keys, folder)
        cameras = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([StudioCamera].self, from: $0) } ?? []
        for camera in cameras {
            settle(camera)
            reachPicture(camera)
        }
    }

    subscript(_ id: UUID?) -> StudioCamera? { cameras.first { $0.id == id } }
    func camera(of source: String) -> StudioCamera? { cameras.first { $0.source == source } }

    // MARK: - Which there are

    /// Every camera that is plugged in has its place here, without being added.
    func meet() {
        for device in devices.cameras where !device.isNetwork {
            if let place = cameras.firstIndex(where: { $0.device == device.id }) {
                if cameras[place].name.isEmpty { cameras[place].name = device.name }
            } else {
                var new = StudioCamera()
                (new.name, new.device) = (device.name, device.id)
                // A webcam has its own controls; a phone or the camera in the
                // lid has none.
                new.reach = Uvc.device(in: device.id) == nil ? .none : .usb
                cameras.append(new)
            }
        }
        // The same camera in the same socket is another device to macOS.
        for camera in cameras where camera.device != nil {
            if !isThere(camera) {
                if controls[camera.id] != nil { unplugged.insert(camera.id); disconnect(camera.id) }
            } else if unplugged.remove(camera.id) != nil { connect(camera.id) }
        }
    }

    func isThere(_ camera: StudioCamera) -> Bool { camera.device.map { id in devices.cameras.contains { $0.id == id } } ?? true }

    func isAway(_ camera: StudioCamera) -> Bool { devices.hasLooked && !isThere(camera) }

    /// `password`: nil leaves the one that is there.
    @discardableResult
    func add(_ camera: StudioCamera, password: String? = nil) -> Bool {
        if let password, !keys.write(password, camera.id) { return false }
        if let place = cameras.firstIndex(where: { $0.id == camera.id }) { cameras[place] = camera } else { cameras.append(camera) }
        settle(camera)
        reachPicture(camera)
        disconnect(camera.id)
        return true
    }

    func remove(_ id: UUID) {
        guard let camera = self[id] else { return }
        disconnect(id)
        _ = keys.write("", id)
        for preset in camera.presets { try? FileManager.default.removeItem(at: file(preset.id)) }
        devices.networks[camera.source] = nil
        cameras.removeAll { $0.id == id }
    }

    func change(_ id: UUID, over length: Double = 0, _ change: (inout StudioCamera) -> Void) {
        guard let place = cameras.firstIndex(where: { $0.id == id }) else { return }
        change(&cameras[place])
        cameras[place].framing = cameras[place].framing.kept
        settle(cameras[place], over: length)
    }

    /// What everybody who shows it has to know.
    private func settle(_ camera: StudioCamera, over length: Double = 0) {
        if !camera.isPlain || devices.look(camera.source) != CameraLook() { devices.change(camera.source, to: camera.framing, camera.grade, isUpsideDown: camera.isUpsideDown, over: length) }
    }

    /// Only when its address or its password can be another one: this asks the
    /// keychain, and a stick changes the camera sixty times a second.
    private func reachPicture(_ camera: StudioCamera) {
        guard camera.device == nil else { return }
        let url = RtspCamera.address(camera.address)?.url
        func show(_ login: DeviceLogin) { devices.networks[camera.source] = url.map { NetworkPicture(name: camera.name, url: $0, login: login) } }
        guard url != nil, !camera.user.isEmpty else { return show(DeviceLogin(name: camera.user, password: "")) }
        Task {
            let login = await login(camera)
            guard let now = self[camera.id], (now.address, now.user, now.name) == (camera.address, camera.user, camera.name) else { return }
            show(login)
        }
    }

    private func login(_ camera: StudioCamera) async -> DeviceLogin { DeviceLogin(name: camera.user, password: camera.user.isEmpty ? "" : await password(of: camera.id)) }

    func password(of id: UUID) async -> String { await keys.secret(id) }

    // MARK: - Control

    static func control(_ camera: StudioCamera, _ login: DeviceLogin) throws -> (any CameraControl)? {
        switch camera.reach {
        case .none: nil
        case .usb: camera.device.flatMap(UsbCamera.of)
        case .visca(let host, let port, let line): ViscaCamera(host: host, port: port, line: line)
        case .onvif(let host, let port): try OnvifCamera(host: host, port: port, login: login)
        }
    }

    func link(_ id: UUID) -> Link { links[id] ?? .none }

    /// Asks the camera what it can do. Again after a failure.
    func connect(_ id: UUID) {
        guard let camera = self[id], camera.reach != .none, opening[id] == nil, link(id).powers == nil else { return }
        links[id] = .asking
        faults[id] = nil
        opening[id] = Task { [weak self] in
            guard let self else { return }
            do {
                guard let control = try reach(camera, await login(camera)) else { throw CameraFault(kind: .unsuitable) }
                let powers = try await control.open(), status = (try? await control.status()) ?? CameraStatus()
                guard !Task.isCancelled else { return await control.close() }
                (controls[id], links[id], statuses[id]) = (control, .ready(powers), status)
            } catch {
                guard !Task.isCancelled else { return }
                // Many cameras in a lid and capture cards are USB and have
                // nothing to be set: that is no fault.
                links[id] = camera.reach == .usb ? Link.none : .failed(error.localizedDescription)
            }
            opening[id] = nil
        }
    }

    func disconnect(_ id: UUID) {
        let isMoving = pulls[id]?.isStill == false
        opening[id]?.cancel()
        pulling[id]?.cancel()
        (opening[id], pulling[id], pulls[id], links[id], statuses[id], faults[id], silences[id]) = (nil, nil, nil, nil, nil, nil, nil)
        guard let control = controls.removeValue(forKey: id) else { return }
        Task {
            if isMoving {
                try? await control.move(pan: 0, tilt: 0)
                try? await control.zoom(0)
                try? await control.focus(0)
            }
            await control.close()
        }
    }

    private func tell(_ id: UUID, _ error: any Error) {
        guard !Task.isCancelled else { return }
        faults[id] = error.localizedDescription
        guard let fault = error as? CameraFault, fault.isGone else { return silences[id] = nil }
        // One answer can be lost on the way; after three nobody is there. Asked
        // anew with the next touch.
        silences[id, default: 0] += 1
        guard fault.kind == .unplugged || silences[id, default: 0] >= 3 else { return }
        silences[id] = nil
        links[id] = .failed(error.localizedDescription)
        // Who is moving it says stop first.
        if let control = controls.removeValue(forKey: id), pulling[id] == nil { Task { await control.close() } }
    }

    private func run(_ id: UUID, _ what: @escaping (any CameraControl) async throws -> Void) {
        guard let control = controls[id] else { return }
        Task {
            do {
                try await what(control)
                silences[id] = nil
                if faults[id] != nil { faults[id] = nil }
            } catch { tell(id, error) }
        }
    }

    // MARK: - The stick

    /// The camera's own motor, or without one the part of its picture.
    func hasMotor(_ id: UUID) -> Bool { link(id).powers?.moves == true }
    private func hasLens(_ id: UUID) -> Bool { link(id).powers?.zooms == true }

    func pull(_ id: UUID, _ change: (inout Pull) -> Void) {
        var pull = pulls[id] ?? Pull()
        let wasStill = pull.isStill
        change(&pull)
        pulls[id] = pull
        // Once for each touch: a camera with another password would be asked at
        // every step of the hand, and lock the account.
        if wasStill, !pull.isStill, case .failed = link(id) { connect(id) }
        if !pull.isStill { places[id] = nil }
        guard pulling[id] == nil else { return }
        pulling[id] = Task { [weak self] in await self?.follow(id) }
    }

    /// The camera is told what has changed, and never more than it can answer:
    /// what the hand did meanwhile is left out.
    private func follow(_ id: UUID) async {
        // NaN: nobody knows whether it heard.
        var told = Pull(), time = Date.now, spoke = Date.now, tries = 0
        // The one that was told to move is told to stop, whatever has become of
        // the connection.
        var mover: (any CameraControl)?

        /// Whether it knows. A movement it refuses is not asked for again at
        /// each step; a stop has to be taken.
        func order(isStop: Bool, _ what: (any CameraControl) async throws -> Void) async -> Bool {
            guard let control = isStop ? mover ?? controls[id] : controls[id] else { return isStop }
            if !isStop { mover = control }
            do {
                try await what(control)
                (silences[id], spoke) = (nil, .now)
                if faults[id] != nil { faults[id] = nil }
                return true
            } catch {
                tell(id, error)
                return !isStop && (error as? CameraFault)?.isGone != true
            }
        }

        while !Task.isCancelled, let pull = pulls[id] {
            let step = min(-time.timeIntervalSinceNow, 0.1)
            time = .now
            // Said again now and then: a camera on ONVIF stops by itself.
            let isOld = spoke.timeIntervalSinceNow < -2, isStill = pull.pan == 0 && pull.tilt == 0
            if hasMotor(id) || told.pan != 0 || told.tilt != 0, pull.pan != told.pan || pull.tilt != told.tilt || (isOld && !isStill) {
                let isKnown = await order(isStop: isStill) { try await $0.move(pan: pull.pan, tilt: pull.tilt) }
                (told.pan, told.tilt) = isKnown ? (pull.pan, pull.tilt) : (.nan, .nan)
            }
            if hasLens(id) || told.zoom != 0, pull.zoom != told.zoom || (isOld && pull.zoom != 0) {
                told.zoom = await order(isStop: pull.zoom == 0) { try await $0.zoom(pull.zoom) } ? pull.zoom : .nan
            }
            if controls[id] != nil || told.focus != 0, pull.focus != told.focus || (isOld && pull.focus != 0) {
                told.focus = await order(isStop: pull.focus == 0) { try await $0.focus(pull.focus) } ? pull.focus : .nan
            }
            // The part of the picture, only where there is no motor at all: a
            // camera that misses one answer would be enlarged on the air.
            let isCropped = switch link(id) { case .none, .ready: true; case .asking, .failed: false }
            let crops = isCropped && !hasMotor(id) && !isStill, grows = isCropped && !hasLens(id) && pull.zoom != 0
            if crops || grows {
                change(id) { camera in
                    if grows { camera.framing.zoom = min(max(camera.framing.zoom * pow(2.2, pull.zoom * step), Framing.zooms.lowerBound), Framing.zooms.upperBound) }
                    if crops {
                        camera.framing.x += pull.pan * step * 0.6 / camera.framing.zoom
                        camera.framing.y -= pull.tilt * step * 0.6 / camera.framing.zoom
                    }
                }
            }
            if pull.isStill, pulls[id] == pull {
                if told == pull || tries == 5 { break }
                tries += 1
            } else { tries = 0 }
            try? await Task.sleep(for: .milliseconds(crops || grows ? 16 : 60))
        }
        guard !Task.isCancelled else { return }
        pulling[id] = nil
        if let mover, mover !== controls[id] { await mover.close() }
    }

    func home(_ id: UUID) {
        places[id] = nil
        if case .failed = link(id) { connect(id) }
        run(id) { try await $0.home() }
        change(id, over: self[id]?.length ?? 0) { $0.framing = .whole }
    }

    // MARK: - Light, white, colours

    /// While a slider is pulled only the newest value is sent.
    func set(_ id: UUID, _ dial: CameraDial, _ value: Double) {
        statuses[id, default: CameraStatus()].dials[dial] = value
        let isBusy = turning[id] != nil
        turning[id, default: [:]][dial] = value
        guard !isBusy else { return }
        run(id) { [weak self] control in
            defer { self?.turning[id] = nil }
            while let next = self?.turning[id]?.first {
                self?.turning[id]?[next.key] = nil
                try await control.set(next.key, next.value)
            }
        }
    }

    func turn(_ id: UUID, _ which: CameraSwitch, _ isOn: Bool) {
        statuses[id, default: CameraStatus()].switches[which] = isOn
        run(id) { [weak self] control in
            try await control.turn(which, isOn)
            // By hand it begins with what the camera had found.
            if let new = try? await control.status() { self?.statuses[id] = new }
        }
    }

    func push(_ id: UUID, _ push: CameraPush) {
        run(id) { [weak self] control in
            try await control.push(push)
            if let new = try? await control.status() { self?.statuses[id] = new }
        }
    }

    // MARK: - Places

    /// `preset`: in place of this one. `withLight`: also what is set by hand.
    func keep(_ id: UUID, as preset: CameraPreset.ID? = nil, named name: String = "", withLight: Bool = false) async {
        guard let camera = self[id] else { return }
        var new = camera.presets.first { $0.id == preset } ?? CameraPreset()
        if !name.isEmpty { new.name = name }
        if new.name.isEmpty { new.name = String(localized: "Place \(camera.presets.count + 1)", comment: "Name of a place a camera goes to") }
        (new.framing, new.grade) = (camera.framing, camera.grade)
        if let control = controls[id], link(id).powers?.remembers == true {
            do { new.place = try await control.remember(slot(for: new, of: camera), over: new.place) } catch { return tell(id, error) }
        }
        if withLight, let status = try? await controls[id]?.status() {
            statuses[id] = status
            (new.dials, new.switches) = (status.dials, status.switches)
        } else if !withLight { (new.dials, new.switches) = (nil, nil) }
        take(new.id, of: camera)
        change(id) { camera in
            if let place = camera.presets.firstIndex(where: { $0.id == new.id }) { camera.presets[place] = new } else { camera.presets.append(new) }
        }
        places[id] = new.id
    }

    /// Its own number again, or the lowest that is free: counted by the cards,
    /// one that was taken away would give the number of another to the next.
    private func slot(for preset: CameraPreset, of camera: StudioCamera) -> Int {
        func number(_ preset: CameraPreset) -> Int? { if case .memory(let slot) = preset.place { slot } else { nil } }
        if let own = number(preset) { return own }
        let used = Set(camera.presets.compactMap(number))
        return (1...).first { !used.contains($0) } ?? 1
    }

    func go(_ id: UUID, to preset: CameraPreset.ID) {
        guard let camera = self[id], let goal = camera.presets.first(where: { $0.id == preset }) else { return }
        places[id] = preset
        change(id, over: camera.length) { ($0.framing, $0.grade) = (goal.framing, goal.grade) }
        guard controls[id] != nil || goal.place != nil else { return }
        if controls[id] == nil { connect(id) }
        Task {
            // A scene can ask for it before anybody has looked at the camera.
            await opening[id]?.value
            guard let control = controls[id], places[id] == preset else { return }
            do {
                if let place = goal.place {
                    try await control.go(to: place, speed: camera.speed)
                    if case .position(_, _, _, let focus) = place, statuses[id]?.switches[.autoFocus] != nil { statuses[id]?.switches[.autoFocus] = focus == nil }
                }
                for (which, isOn) in goal.switches ?? [:] where which != .autoFocus { try await control.turn(which, isOn) }
                let isAuto = goal.switches ?? [:]
                for (dial, value) in goal.dials ?? [:] where dial != .focus {
                    // What the camera finds by itself is not told to it.
                    switch dial {
                    case .iris, .shutter, .gain, .bright: if isAuto[.autoExposure] == true { continue }
                    case .temperature, .redGain, .blueGain: if isAuto[.autoWhite] == true { continue }
                    default: break
                    }
                    try? await control.set(dial, value)
                }
                if goal.dials != nil, let new = try? await control.status() { statuses[id] = new }
                (faults[id], silences[id]) = (nil, nil)
            } catch { tell(id, error) }
        }
    }

    func change(_ id: UUID, preset: CameraPreset.ID, _ edit: (inout CameraPreset) -> Void) {
        change(id) { camera in if let place = camera.presets.firstIndex(where: { $0.id == preset }) { edit(&camera.presets[place]) } }
    }

    func remove(_ id: UUID, preset: CameraPreset.ID) {
        change(id) { $0.presets.removeAll { $0.id == preset } }
        try? FileManager.default.removeItem(at: file(preset))
        if places[id] == preset { places[id] = nil }
    }

    func move(_ id: UUID, preset: CameraPreset.ID, before other: CameraPreset.ID) {
        change(id) { camera in
            guard preset != other, let from = camera.presets.firstIndex(where: { $0.id == preset }) else { return }
            let moved = camera.presets.remove(at: from)
            camera.presets.insert(moved, at: camera.presets.firstIndex { $0.id == other } ?? camera.presets.count)
        }
    }

    /// Those that are in the camera already, by its remote control or another
    /// program.
    func adopt(_ id: UUID) async {
        guard let control = controls[id] else { return }
        let found: [(name: String, place: CameraPlace)]
        do { found = try await control.known().map { ($0.name, $0.place) } } catch { return tell(id, error) }
        // It answered: what was said of the time before is over.
        (faults[id], silences[id]) = (nil, nil)
        guard !found.isEmpty else {
            return AppNotices.shared.refused(String(localized: "The camera has no places of its own", comment: "Notice"), self[id]?.name ?? "")
        }
        change(id) { camera in
            for one in found where !camera.presets.contains(where: { $0.place == one.place }) { camera.presets.append(CameraPreset(name: one.name, place: one.place)) }
        }
    }

    // MARK: - Small pictures of the places

    private func file(_ preset: CameraPreset.ID) -> URL { folder.appending(path: preset.uuidString + ".jpg") }

    func picture(_ preset: CameraPreset.ID) -> NSImage? {
        _ = pictures
        if let known = stills.object(forKey: preset as NSUUID) { return known }
        guard let image = NSImage(contentsOf: file(preset)) else { return nil }
        stills.setObject(image, forKey: preset as NSUUID)
        return image
    }

    private func take(_ preset: CameraPreset.ID, of camera: StudioCamera) {
        guard devices.mayShow(camera.source), let image = devices.feed(camera.source).picture() else { return }
        let scale = 480 / max(image.extent.width, 1), small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let made = PictureComposer.sharedContext.createCGImage(small, from: small.extent), let data = NSBitmapImageRep(cgImage: made).representation(using: .jpeg, properties: [.compressionFactor: 0.8]) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(preset), options: .atomic)
        stills.removeObject(forKey: preset as NSUUID)
        pictures += 1
    }
}
