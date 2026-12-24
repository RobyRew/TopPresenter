//
//  CameraViews.swift
//  TopPresenter
//
//  A camera on a screen of the hall, and the picture of the stream as it is
//  sent.
//

import AVFoundation
import SwiftUI

/// The camera of a layer in its place.
struct CameraPicture: View {
    let box: Layer.CameraBox
    let canvas: BoxCanvas
    let surface: SlideSurface
    var isUnseen = false
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let rect = box.frame.rect(in: canvas.size)
        ZStack {
            // In front of people there is nothing until the camera is there.
            if surface != .output { NoCamera(name: box.deviceName) }
            if pm.devices.cameraAccess == .granted { CameraView(feed: pm.devices.feed(box.device), fills: box.fills, isMirrored: box.isMirrored) }
        }
        .frame(width: rect.width, height: rect.height)
        .clipShape(.rect(cornerRadius: box.cornerRadius * canvas.fontScale))
        .opacity(isUnseen ? 0 : box.opacity)
        .position(x: rect.midX, y: rect.midY)
    }
}

private struct NoCamera: View {
    let name: String

    var body: some View {
        ZStack {
            Color(white: 0.16)
            VStack(spacing: 4) {
                Image(systemName: "video").font(.system(size: 14))
                Text(name).font(.system(size: 10)).lineLimit(1)
            }
            .foregroundStyle(.white.opacity(0.6))
        }
    }
}

private struct CameraView: NSViewRepresentable {
    let feed: CameraFeed
    let fills: Bool
    let isMirrored: Bool

    func makeNSView(context: Context) -> Picture { Picture() }

    func updateNSView(_ view: Picture, context: Context) {
        view.show(feed)
        view.preview.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        if let connection = view.preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = isMirrored
        }
    }

    final class Picture: NSView {
        let preview = AVCaptureVideoPreviewLayer()
        /// The camera is on for as long as somebody holds it.
        private var feed: CameraFeed?

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer = preview
        }

        required init?(coder: NSCoder) { nil }

        func show(_ new: CameraFeed) {
            guard new !== feed else { return }
            feed = new
            preview.session = new.session
        }
    }
}

/// What is sent, drawn by the engine: not a second drawing of the same slide,
/// which could look right while the stream does not.
struct EnginePicture: NSViewRepresentable {
    let engine: StreamEngine
    let shape: StreamShape

    func makeNSView(context: Context) -> Picture { Picture(engine, shape) }
    func updateNSView(_ view: Picture, context: Context) {}
    static func dismantleNSView(_ view: Picture, coordinator: ()) { view.stop() }

    final class Picture: NSView {
        private let engine: StreamEngine
        private let shape: StreamShape
        private let display = AVSampleBufferDisplayLayer()
        private var link: CADisplayLink?
        private var last: CVPixelBuffer?

        init(_ engine: StreamEngine, _ shape: StreamShape) {
            (self.engine, self.shape) = (engine, shape)
            super.init(frame: .zero)
            wantsLayer = true
            display.videoGravity = .resizeAspect
            layer = display
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            link = displayLink(target: self, selector: #selector(draw(at:)))
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            link?.add(to: .main, forMode: .common)
        }

        func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func draw(at link: CADisplayLink) {
            guard let picture = engine.picture(shape), picture !== last, let format = try? CMVideoFormatDescription(imageBuffer: picture) else { return }
            last = picture
            let time = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClock.hostTimeClock.time, decodeTimeStamp: .invalid)
            guard let sample = try? CMSampleBuffer(imageBuffer: picture, formatDescription: format, sampleTiming: time) else { return }
            if let settings = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
                settings.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
            }
            if display.sampleBufferRenderer.status == .failed { display.sampleBufferRenderer.flush() }
            display.sampleBufferRenderer.enqueue(sample)
        }
    }
}
