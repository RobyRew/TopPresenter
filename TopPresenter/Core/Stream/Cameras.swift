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
}

@Observable
@MainActor
final class CaptureDevices {
    enum Access { case unasked, granted, denied }

    private(set) var cameras: [CaptureDevice] = []
    private(set) var microphones: [CaptureDevice] = []
    private(set) var cameraAccess = access(.video)
    private(set) var microphoneAccess = access(.audio)

    /// Those that are in use. Whoever shows one holds it; with the last of them
    /// the camera goes off, and so does its light.
    @ObservationIgnored private var feeds: [String: Weak] = [:]
    private struct Weak { weak var feed: CameraFeed? }
    @ObservationIgnored private var microphoneFeeds: [UUID: WeakMicrophone] = [:]
    private struct WeakMicrophone { weak var feed: MicrophoneFeed? }
    @ObservationIgnored private var watching: [any NSObjectProtocol] = []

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
        cameras = Self.found(.video, [.builtInWideAngleCamera, .external, .continuityCamera])
        microphones = Self.found(.audio, [.microphone, .external])
        for feed in feeds.values { feed.feed?.resume() }
        for feed in microphoneFeeds.values { feed.feed?.resume() }
    }

    /// Once it was refused only the operator can change it, there.
    static func openSettings(_ kind: AVMediaType) {
        guard let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(kind == .video ? "Privacy_Camera" : "Privacy_Microphone")") else { return }
        NSWorkspace.shared.open(page)
    }

    /// macOS asks the operator, once.
    func ask(_ kind: AVMediaType) async {
        _ = await AVCaptureDevice.requestAccess(for: kind)
        read()
    }

    func microphone(_ device: String, into mixer: SoundMixer, as line: UUID) -> MicrophoneFeed {
        let feed = MicrophoneFeed(device, into: mixer, as: line)
        microphoneFeeds[line] = WeakMicrophone(feed: feed)
        return feed
    }

    func feed(_ id: String) -> CameraFeed {
        if let feed = feeds[id]?.feed { return feed }
        let feed = CameraFeed(id)
        feeds[id] = Weak(feed: feed)
        feed.resume()
        return feed
    }

    private static func access(_ kind: AVMediaType) -> Access {
        switch AVCaptureDevice.authorizationStatus(for: kind) {
        case .authorized: .granted
        case .notDetermined: .unasked
        default: .denied
        }
    }

    private static func found(_ kind: AVMediaType, _ types: [AVCaptureDevice.DeviceType]) -> [CaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: kind, position: .unspecified).devices
            .map { CaptureDevice(id: $0.uniqueID, name: $0.localizedName, isPhone: $0.deviceType == .continuityCamera) }
    }
}

/// One camera. Its session can be drawn directly, and the last picture is there
/// for the stream.
nonisolated final class CameraFeed: NSObject, PictureSource, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let id: String
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera", qos: .userInitiated)
    private let lock = NSLock()
    private var last: (picture: CVPixelBuffer, time: Double)?

    fileprivate init(_ id: String) {
        self.id = id
        super.init()
    }

    deinit {
        nonisolated(unsafe) let session = session
        // Stopping waits for the camera.
        queue.async { session.stopRunning() }
    }

    /// Opens it, or opens it again after it was unplugged.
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
        lock.withLock { last = (picture, CACurrentMediaTime()) }
    }

    /// Unplugged, or a call came in: after two seconds there is nothing, and not
    /// the last face for the rest of the service.
    func picture() -> CIImage? {
        lock.withLock {
            guard let last, CACurrentMediaTime() - last.time < 2 else { return nil }
            return CIImage(plain: last.picture)
        }
    }
}

/// One microphone or desk, fed into the mixer.
nonisolated final class MicrophoneFeed: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let device: String
    private let line: UUID
    private let mixer: SoundMixer
    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "microphone", qos: .userInitiated)

    init(_ device: String, into mixer: SoundMixer, as line: UUID) {
        (self.device, self.mixer, self.line) = (device, mixer, line)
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
        mixer.add(sound, at: time.seconds, to: line)
    }
}
