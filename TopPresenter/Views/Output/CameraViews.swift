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
            if pm.devices.mayShow(box.device) { CameraView(feed: pm.devices.feed(box.device), fills: box.fills, isMirrored: box.isMirrored) }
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

/// A camera as it is, with the changes that are made to its picture.
struct CameraView: NSViewRepresentable {
    let feed: CameraFeed
    var fills = true
    var isMirrored = false

    func makeNSView(context: Context) -> LivePixels { LivePixels(most: 60) }

    func updateNSView(_ view: LivePixels, context: Context) {
        view.fills = fills
        view.isMirrored = isMirrored
        guard view.owner !== feed else { return }
        // The camera is on for as long as somebody holds it.
        (view.owner as? CameraFeed)?.look(false)
        feed.look(true)
        view.owner = feed
        view.picture = { [weak feed] in feed?.developed() }
    }

    static func dismantleNSView(_ view: LivePixels, coordinator: ()) {
        (view.owner as? CameraFeed)?.look(false)
        view.owner = nil
        view.stop()
    }
}

/// What is sent, drawn by the engine: not a second drawing of the same slide,
/// which could look right while the stream does not.
struct EnginePicture: NSViewRepresentable {
    let engine: StreamEngine
    let shape: StreamShape

    func makeNSView(context: Context) -> LivePixels {
        let view = LivePixels(most: 30)
        view.picture = { [weak engine] in engine?.picture(shape) }
        return view
    }
    func updateNSView(_ view: LivePixels, context: Context) {}
    static func dismantleNSView(_ view: LivePixels, coordinator: ()) { view.stop() }
}

/// Shows pictures as they come. It asks at the pace of the display and draws
/// only a new one.
final class LivePixels: NSView {
    var picture: () -> CVPixelBuffer? = { nil }
    /// Who the pictures come from.
    var owner: AnyObject?
    var fills = false { didSet { display.videoGravity = fills ? .resizeAspectFill : .resizeAspect } }
    var isMirrored = false { didSet { if isMirrored != oldValue { needsLayout = true } } }

    private let display = AVSampleBufferDisplayLayer()
    private let most: Float
    private var link: CADisplayLink?
    private var last: CVPixelBuffer?
    private var isEmpty = true

    init(most: Float) {
        self.most = most
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        layer?.masksToBounds = true
        display.videoGravity = .resizeAspect
        layer?.addSublayer(display)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        display.setAffineTransform(.identity)
        display.frame = bounds
        display.setAffineTransform(isMirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity)
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(draw(at:)))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: most, preferred: most)
        link?.add(to: .main, forMode: .common)
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func draw(at link: CADisplayLink) {
        guard let picture = picture() else {
            // Unplugged: not its last picture for the rest of the service.
            if !isEmpty { display.sampleBufferRenderer.flush(removingDisplayedImage: true) }
            (isEmpty, last) = (true, nil)
            return
        }
        guard picture !== last, let format = try? CMVideoFormatDescription(imageBuffer: picture) else { return }
        (last, isEmpty) = (picture, false)
        let time = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClock.hostTimeClock.time, decodeTimeStamp: .invalid)
        guard let sample = try? CMSampleBuffer(imageBuffer: picture, formatDescription: format, sampleTiming: time) else { return }
        if let settings = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            settings.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        if display.sampleBufferRenderer.status == .failed { display.sampleBufferRenderer.flush() }
        display.sampleBufferRenderer.enqueue(sample)
    }
}
