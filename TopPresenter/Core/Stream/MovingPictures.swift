//
//  MovingPictures.swift
//  TopPresenter
//
//  Videos and GIFs for the stream. Each is asked for the picture it is at,
//  whenever one is drawn.
//

import AppKit
import AVFoundation
import CoreImage
import os

/// What a player is at. Another view may show the same player: the pictures are
/// read beside it.
nonisolated final class VideoPicture: PictureSource, @unchecked Sendable {
    /// One output, and the last picture it gave.
    private final class Reader: @unchecked Sendable {
        /// The pictures as the decoder makes them. Any other kind is turned by a
        /// part of the Mac that was seen to wait without end, and the interface
        /// with it.
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey as String: true, kCVPixelBufferIOSurfacePropertiesKey as String: [String: String](),
        ])
        private let lock = NSLock()
        private var last: CVPixelBuffer?

        func buffer() -> CVPixelBuffer? {
            lock.withLock {
                let time = output.itemTime(forHostTime: CACurrentMediaTime())
                // A paused video has no new one: the last stays.
                if output.hasNewPixelBuffer(forItemTime: time), let new = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) { last = new }
                return last
            }
        }
    }
    /// Another takes its place when a picture of it does not get drawn: it can
    /// be held up itself.
    private let reader = OSAllocatedUnfairLock(initialState: Reader())
    private weak let item: AVPlayerItem?

    @MainActor
    init?(_ player: AVPlayer) {
        guard let item = player.currentItem else { return nil }
        self.item = item
        item.add(reader.withLock(\.output))
    }

    deinit {
        nonisolated(unsafe) let item = item
        let output = reader.withLock(\.output)
        Task { @MainActor in item?.remove(output) }
    }

    func buffer() -> CVPixelBuffer? { reader.withLock { $0 }.buffer() }
    func picture() -> CIImage? { buffer().map { CIImage(plain: $0) } }

    /// A new output gives the picture of a paused video once more.
    func forget() {
        let new = Reader(), old = reader.withLock { reader in
            defer { reader = new }
            return reader
        }
        Task { @MainActor in
            item?.add(new.output)
            item?.remove(old.output)
        }
    }
}

/// A video that plays by itself, again and again and without sound: behind the
/// words, or in a box.
nonisolated final class LoopingVideo: PictureSource, @unchecked Sendable {
    private let picture_: VideoPicture
    private let stop: @Sendable @MainActor () -> Void

    @MainActor
    init?(_ file: URL) {
        let isOpen = file.startAccessingSecurityScopedResource(), player = AVPlayer(url: file)
        player.isMuted = true
        player.actionAtItemEnd = .none
        guard let picture = VideoPicture(player) else { return nil }
        picture_ = picture
        let end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak player] _ in
            Task { @MainActor in player?.seek(to: .zero) }
        }
        nonisolated(unsafe) let watching = end
        stop = {
            NotificationCenter.default.removeObserver(watching)
            player.pause()
            if isOpen { file.stopAccessingSecurityScopedResource() }
        }
        player.play()
    }

    deinit {
        let stop = stop
        Task { @MainActor in stop() }
    }

    func picture() -> CIImage? { picture_.picture() }
    func forget() { picture_.forget() }
}

/// A GIF, by the clock: every screen is at the same picture of it.
nonisolated final class GIFPicture: PictureSource, @unchecked Sendable {
    private let frames: NSBitmapImageRep
    private let ends: [Double]
    private let lock = NSLock()
    private var last: (index: Int, image: CIImage)?

    /// nil: it does not move.
    init?(_ image: NSImage) {
        guard let frames = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first?.copy() as? NSBitmapImageRep,
              let count = frames.value(forProperty: .frameCount) as? Int, count > 1 else { return nil }
        var ends: [Double] = [], end = 0.0
        for index in 0..<count {
            frames.setProperty(.currentFrame, withValue: index)
            end += max((frames.value(forProperty: .currentFrameDuration) as? Double) ?? 0.1, 0.02)
            ends.append(end)
        }
        (self.frames, self.ends) = (frames, ends)
    }

    func picture() -> CIImage? {
        lock.withLock {
            let time = CACurrentMediaTime().truncatingRemainder(dividingBy: ends.last ?? 1), index = ends.firstIndex { time < $0 } ?? 0
            if let last, last.index == index { return last.image }
            frames.setProperty(.currentFrame, withValue: index)
            guard let picture = frames.cgImage else { return last?.image }
            let image = CIImage(plain: picture)
            last = (index, image)
            return image
        }
    }
}
