//
//  Cameras.swift
//  TopPresenter
//
//  The cameras and microphones this Mac can see, and one feed for each that is
//  in use. However many screens show a camera, it is opened once.
//

import AppKit
import AVFoundation
import CoreImage
import Observation

/// A camera, a phone, a capture card, a microphone or a mixing desk.
nonisolated struct CaptureDevice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    /// An iPhone near by: it lies on a table for most of the week, and its
    /// picture stops when somebody rings.
    var isPhone = false
    /// It comes over the network, and nobody has to be asked for it.
    var isNetwork = false
    /// Of a microphone or a desk.
    var channels = 1
}

/// Where the picture of a network camera is to be had.
nonisolated struct NetworkPicture: Equatable, Sendable {
    var name = ""
    var url: URL
    var login = DeviceLogin(name: "", password: "")
}

@Observable
@MainActor
final class CaptureDevices {
    enum Access { case unasked, granted, denied }

    private var attached: [CaptureDevice] = []
    /// By their ids. The desk of the cameras knows them.
    var networks: [String: NetworkPicture] = [:] {
        didSet {
            // Its first address, another one, or another password.
            for (id, network) in networks where oldValue[id] != network { feeds[id]?.feed?.resume(network) }
        }
    }
    var cameras: [CaptureDevice] { attached + networks.sorted { ($0.value.name, $0.key) < ($1.value.name, $1.key) }.map { CaptureDevice(id: $0.key, name: $0.value.name, isNetwork: true) } }
    /// How the picture of each is changed.
    @ObservationIgnored private var looks: [String: CameraLook] = [:]
    /// The cameras were looked for once. Until then none is known, and none is
    /// missing.
    private(set) var hasLooked = false
    private(set) var microphones: [CaptureDevice] = []
    private(set) var cameraAccess = access(.video)
    private(set) var microphoneAccess = access(.audio)

    /// Those that are in use. Whoever shows one holds it; with the last of them
    /// the camera goes off, and so does its light.
    @ObservationIgnored private var feeds: [String: Weak] = [:]
    private struct Weak { weak var feed: CameraFeed? }
    @ObservationIgnored private var microphoneFeeds: [String: WeakMicrophone] = [:]
    private struct WeakMicrophone { weak var feed: MicrophoneFeed? }
    @ObservationIgnored private var watching: [any NSObjectProtocol] = []
    @ObservationIgnored private var returning: (any NSObjectProtocol)?

    init() {
        // The cameras can be allowed in the settings of the Mac meanwhile.
        returning = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.returned() }
        }
    }

    /// Compared first: asking for the list wakes the phones near by.
    private func returned() {
        let now = (Self.access(.video), Self.access(.audio))
        guard now != (cameraAccess, microphoneAccess) else { return }
        if watching.isEmpty, now.0 == .granted || now.1 == .granted { watch() } else { read() }
    }

    /// Only from the moment the operator has to do with cameras: asking for the
    /// list wakes the phones near by.
    func watch() {
        guard watching.isEmpty else { return }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.read() }
            })
        }
        read()
    }

    /// The answer can also be changed in the settings of the Mac while the app
    /// runs.
    func read() {
        (cameraAccess, microphoneAccess) = (Self.access(.video), Self.access(.audio))
        guard !isAsking else { return asksAgain = true }
        isAsking = true
        Task {
            repeat {
                asksAgain = false
                // Asking for the cameras wakes the phones near by, also those of
                // a house that only uses microphones.
                if cameraAccess == .granted {
                    let new = await Self.found(.video, [.builtInWideAngleCamera, .external, .continuityCamera])
                    if new != attached { attached = new }
                    if !hasLooked { hasLooked = true }
                }
                let new = await Self.found(.audio, [.microphone, .external])
                if new != microphones { microphones = new }
                for (id, feed) in feeds where networks[id] == nil { feed.feed?.resume() }
                for feed in microphoneFeeds.values { feed.feed?.resume() }
            } while asksAgain
            isAsking = false
        }
    }
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var asksAgain = false

    /// Once it was refused only the operator can change it, there.
    static func openSettings(_ kind: AVMediaType) {
        guard let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(kind == .video ? "Privacy_Camera" : "Privacy_Microphone")") else { return }
        NSWorkspace.shared.open(page)
    }

    /// macOS asks the operator, once.
    func ask(_ kind: AVMediaType) async {
        _ = await AVCaptureDevice.requestAccess(for: kind)
        if watching.isEmpty, Self.access(kind) == .granted { watch() } else { read() }
    }

    func microphone(_ device: String, into mixer: SoundMixer) -> MicrophoneFeed {
        // Plugged in again it is another device, and has to be opened anew.
        if microphoneAccess == .granted { watch() }
        let feed = MicrophoneFeed(device, into: mixer)
        microphoneFeeds[device] = WeakMicrophone(feed: feed)
        return feed
    }

    func feed(_ id: String) -> CameraFeed {
        if let feed = feeds[id]?.feed { return feed }
        let feed = CameraFeed(id)
        feeds[id] = Weak(feed: feed)
        if let look = looks[id] { feed.look = look }
        feed.resume(networks[id])
        return feed
    }

    /// It can be shown: those that are plugged in only with leave.
    func mayShow(_ id: String) -> Bool { cameraAccess == .granted || networks[id] != nil }

    func look(_ id: String) -> CameraLook { looks[id] ?? CameraLook() }

    /// At once, or on a way of `length` seconds.
    func change(_ id: String, to framing: Framing, _ grade: Grade, isUpsideDown: Bool, over length: Double = 0) {
        var look = look(id)
        look.isUpsideDown = isUpsideDown
        look.go(to: framing, grade, over: length, at: CACurrentMediaTime())
        looks[id] = look
        feeds[id]?.feed?.look = look
    }

    private static func access(_ kind: AVMediaType) -> Access {
        switch AVCaptureDevice.authorizationStatus(for: kind) {
        case .authorized: .granted
        case .notDetermined: .unasked
        default: .denied
        }
    }

    /// Not on the main thread: the first time macOS starts its services for
    /// cameras, which took two seconds.
    @concurrent private nonisolated static func found(_ kind: AVMediaType, _ types: [AVCaptureDevice.DeviceType]) async -> [CaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: kind, position: .unspecified).devices
            .map { device in
                let channels = kind == .audio ? device.formats.compactMap { $0.formatDescription.audioStreamBasicDescription.map { Int($0.mChannelsPerFrame) } }.max() ?? 1 : 1
                return CaptureDevice(id: device.uniqueID, name: device.localizedName, isPhone: device.deviceType == .continuityCamera, channels: channels)
            }
    }
}

/// One camera, plugged in or on the network. Everybody who shows it takes the
/// same pictures, changed in the same way.
nonisolated final class CameraFeed: NSObject, PictureSource, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let id: String
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera", qos: .userInitiated)
    private let lock = NSLock()
    private var last: (picture: CVPixelBuffer, time: Double)?
    private var made: CameraLook = CameraLook()
    private var reading: Task<Void, Never>?
    private var words: String?
    private var pictures = 0
    /// For the views: the picture with its changes, drawn once for all of them.
    private var pool: (size: CGSize, pool: CVPixelBufferPool)?
    private var shown: CVPixelBuffer?
    private var lookers = 0

    fileprivate init(_ id: String) {
        self.id = id
        super.init()
    }

    deinit {
        reading?.cancel()
        nonisolated(unsafe) let session = session
        // Stopping waits for the camera.
        queue.async { session.stopRunning() }
    }

    var look: CameraLook {
        get { lock.withLock { made } }
        set {
            lock.withLock { made = newValue }
            // A picture that stands still is changed as well.
            queue.async { [weak self] in self?.develop() }
        }
    }

    /// Why there is no picture.
    var fault: String? { lock.withLock { words } }
    /// How large it is, and how many there have been.
    var size: CGSize? { lock.withLock { last.map { CGSize(width: CVPixelBufferGetWidth($0.picture), height: CVPixelBufferGetHeight($0.picture)) } } }
    var count: Int { lock.withLock { pictures } }

    /// Opens it, or opens it again after it was unplugged.
    fileprivate func resume(_ network: NetworkPicture?) {
        guard let network else { return resume() }
        let task = Task { [weak self] in
            var pause = 2.0
            while !Task.isCancelled {
                do {
                    try await RtspCamera.read(network.url, network.login) { [weak self] in self?.tell(nil) } take: { [weak self] in self?.take($0) }
                } catch {
                    guard !Task.isCancelled, let self else { return }
                    tell(error.localizedDescription)
                    // Another password is not found by asking again.
                    if (error as? CameraFault)?.kind == .password { return }
                    if count > 0 { pause = 2 }
                }
                try? await Task.sleep(for: .seconds(pause))
                pause = min(pause * 2, 30)
            }
        }
        lock.withLock {
            reading?.cancel()
            reading = task
        }
    }

    private func tell(_ new: String?) { lock.withLock { words = new } }

    fileprivate func resume() {
        queue.async { [weak self] in
            guard let self, AVCaptureDevice.authorizationStatus(for: .video) == .authorized, let device = AVCaptureDevice(uniqueID: id), device.isConnected else { return }
            if (session.inputs.first as? AVCaptureDeviceInput)?.device !== device {
                guard let input = try? AVCaptureDeviceInput(device: device) else { return }
                session.beginConfiguration()
                session.inputs.forEach(session.removeInput)
                if session.canAddInput(input) { session.addInput(input) }
                session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
                if session.outputs.isEmpty {
                    let output = AVCaptureVideoDataOutput()
                    output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                                            kCVPixelBufferMetalCompatibilityKey as String: true]
                    output.alwaysDiscardsLateVideoFrames = true
                    output.setSampleBufferDelegate(self, queue: queue)
                    if session.canAddOutput(output) { session.addOutput(output) }
                }
                session.commitConfiguration()
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let picture = sample.imageBuffer else { return }
        keep(picture)
        develop()
    }

    /// From the decoder, on whatever thread it has.
    private func take(_ picture: CVPixelBuffer) {
        keep(picture)
        queue.async { [weak self] in self?.develop() }
    }

    private func keep(_ picture: CVPixelBuffer) {
        lock.withLock {
            last = (picture, CACurrentMediaTime())
            pictures += 1
        }
    }

    // MARK: - For the views

    func look(_ isLooking: Bool) {
        lock.withLock {
            lookers += isLooking ? 1 : -1
            if lookers == 0 { (shown, pool) = (nil, nil) }
        }
    }

    /// The picture as it is to be seen now.
    func developed() -> CVPixelBuffer? {
        lock.withLock {
            guard let last, CACurrentMediaTime() - last.time < 2 else { return nil }
            return made.isPlain(at: CACurrentMediaTime()) ? last.picture : shown
        }
    }

    /// Only while a view shows it, and only when there is something to change.
    private func develop() {
        let now = CACurrentMediaTime()
        let (picture, look) = lock.withLock { (lookers > 0 && !made.isPlain(at: now) ? last?.picture : nil, made) }
        guard let picture else { return }
        let image = look.applied(to: CIImage(plain: picture), at: now), size = CGSize(width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
        guard let pool = lock.withLock({ pool(size) }) else { return }
        var new: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &new) == kCVReturnSuccess, let new else { return }
        CVBufferPropagateAttachments(picture, new)
        let target = CIRenderDestination(pixelBuffer: new), scale = CGAffineTransform(scaleX: size.width / image.extent.width, y: size.height / image.extent.height)
        target.colorSpace = nil
        target.alphaMode = .none
        guard (try? PictureComposer.sharedContext.startTask(toRender: image.transformed(by: scale), to: target).waitUntilCompleted()) != nil else { return }
        lock.withLock { shown = new }
    }

    private func pool(_ size: CGSize) -> CVPixelBufferPool? {
        if let pool, pool.size == size { return pool.pool }
        let kind: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferWidthKey: Int(size.width), kCVPixelBufferHeightKey: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var new: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, nil, kind as CFDictionary, &new)
        pool = new.map { (size, $0) }
        return new
    }

    // MARK: - For the stream

    /// Unplugged, or a call came in: after two seconds there is nothing, and not
    /// the last face for the rest of the service.
    func picture() -> CIImage? {
        let now = CACurrentMediaTime()
        let (picture, look) = lock.withLock { (last.flatMap { now - $0.time < 2 ? $0.picture : nil }, made) }
        return picture.map { look.applied(to: CIImage(plain: $0), at: now) }
    }
}

/// One microphone or desk, fed into the mixer.
nonisolated final class MicrophoneFeed: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let device: String
    private let mixer: SoundMixer
    private let lock = NSLock()
    private var into: Set<UUID> = []
    /// Where it is heard: each takes its own channels out of it.
    var lines: Set<UUID> {
        get { lock.withLock { into } }
        set { lock.withLock { into = newValue } }
    }
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "microphone", qos: .userInitiated)

    init(_ device: String, into mixer: SoundMixer) {
        (self.device, self.mixer) = (device, mixer)
        super.init()
        resume()
    }

    deinit {
        nonisolated(unsafe) let session = session
        queue.async { session.stopRunning() }
    }

    func resume() {
        queue.async { [weak self] in
            guard let self, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, let found = AVCaptureDevice(uniqueID: device), found.isConnected else { return }
            if (session.inputs.first as? AVCaptureDeviceInput)?.device !== found {
                guard let input = try? AVCaptureDeviceInput(device: found) else { return }
                session.beginConfiguration()
                session.inputs.forEach(session.removeInput)
                if session.canAddInput(input) { session.addInput(input) }
                if session.outputs.isEmpty {
                    let output = AVCaptureAudioDataOutput()
                    output.setSampleBufferDelegate(self, queue: queue)
                    if session.canAddOutput(output) { session.addOutput(output) }
                }
                session.commitConfiguration()
            }
            if !session.isRunning { session.startRunning() }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let description = sample.formatDescription, let stream = description.audioStreamBasicDescription else { return }
        let format: AVAudioFormat?
        if stream.mChannelsPerFrame <= 2 {
            format = AVAudioFormat(cmAudioFormatDescription: description)
        } else {
            // More than two channels have no layout of their own, and without one
            // no format is made.
            var stream = stream
            let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | stream.mChannelsPerFrame)
            format = layout.flatMap { AVAudioFormat(streamDescription: &stream, channelLayout: $0) }
        }
        let count = CMSampleBufferGetNumSamples(sample)
        guard let format, count > 0, let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return }
        sound.frameLength = AVAudioFrameCount(count)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(count), into: sound.mutableAudioBufferList) == noErr else { return }
        // The device has a clock of its own.
        let time = session.synchronizationClock.map { $0.convertTime(sample.presentationTimeStamp, to: CMClock.hostTimeClock) } ?? sample.presentationTimeStamp
        for line in lines { mixer.add(sound, at: time.seconds, to: line) }
    }
}
