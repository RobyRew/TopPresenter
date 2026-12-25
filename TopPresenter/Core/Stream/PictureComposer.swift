//
//  PictureComposer.swift
//  TopPresenter
//
//  Lays pictures over each other: the slide and its background, cameras, a
//  video, logos. The same pieces make the wide and the tall picture, each with
//  its own places. What does not move is drawn once by SwiftUI and kept; what
//  moves is asked for its picture each time.
//

import CoreImage
import CoreVideo
import Foundation
import Metal
import os

/// Something that moves: a camera, a video.
nonisolated protocol PictureSource: AnyObject, Sendable {
    /// The one that is to be seen now, nil while there is none.
    func picture() -> CIImage?
    /// The graphics chip did not come to an end with the last ones: they are
    /// not given again.
    func forget()
}

nonisolated extension PictureSource { func forget() {} }

nonisolated struct PicturePiece: Sendable {
    enum Content: Sendable {
        /// Drawn once.
        case still(CIImage)
        case moving(any PictureSource)
        case colour(red: Double, green: Double, blue: Double)
    }
    /// The same piece in the next picture stays where it is while others fade.
    var id: String
    var content: Content
    /// Parts of the picture, from the top left.
    var frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    /// Covers its frame and is cut at its edges; otherwise it is seen whole.
    var fills = true
    var isMirrored = false
    var opacity = 1.0
    /// Larger than its frame, and moved in it, in parts of the frame.
    var zoom = 1.0
    var pan = CGSize.zero
    /// As large as the frame, for round corners and soft edges: what is clear in
    /// it is not seen.
    var mask: CIImage?
}

nonisolated extension CIImage {
    /// Without colour management: see `PictureComposer.sharedContext`.
    convenience init(plain buffer: CVPixelBuffer) { self.init(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()]) }
    convenience init(plain image: CGImage) { self.init(cgImage: image, options: [.colorSpace: NSNull()]) }

    /// In memory of its own, in the colours of the stream. What SwiftUI draws
    /// lies on a surface that macOS takes back once the renderer is gone: Core
    /// Image then gives no picture at all ("volatile backing surface"), and the
    /// stream was black. `most`: the longer side; a photo of a camera has ten
    /// times the points that are seen.
    static func copied(_ image: CGImage, most: Int = 3840) -> CIImage? {
        let scale = min(Double(most) / Double(max(image.width, image.height, 1)), 1), width = max(Int(Double(image.width) * scale), 1), height = max(Int(Double(image.height) * scale), 1)
        let kind: [CFString: Any] = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true]
        var made: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, kind as CFDictionary, &made) == kCVReturnSuccess, let made else { return nil }
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(made), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        context.clear(whole)
        context.interpolationQuality = .high
        context.draw(image, in: whole)
        return CIImage(plain: made)
    }
}

nonisolated final class PictureComposer: @unchecked Sendable {
    let format: PictureFormat
    private let lock = NSLock()
    private var context: CIContext
    private var pieces: [PicturePiece] = []
    /// What was there before, while the new pieces come.
    private var old: [PicturePiece] = []
    private var fade: (begin: Double, length: Double)?
    private var pool: CVPixelBufferPool?
    private let size: CGSize

    /// One for all formats: each opens its own way to the graphics chip.
    static var sharedContext: CIContext { shared.withLock { $0 } }
    private static let shared = OSAllocatedUnfairLock(initialState: makeContext())

    private static func makeContext() -> CIContext {
        // Without colour management, as the views of the app are blended: with
        // it, a half transparent white came out lighter on the stream than in
        // the hall.
        let options: [CIContextOption: Any] = [.workingColorSpace: NSNull(), .cacheIntermediates: false, .name: "stream"]
        return MTLCreateSystemDefaultDevice().map { CIContext(mtlDevice: $0, options: options) } ?? CIContext(options: options)
    }

    init(_ format: PictureFormat, context: CIContext = PictureComposer.sharedContext) {
        (self.format, self.context) = (format, context)
        size = CGSize(width: format.width, height: format.height)
        pool = Self.pool(format)
    }

    private static func pool(_ format: PictureFormat) -> CVPixelBufferPool? {
        // The kind the encoder takes: it would have to turn any other into it.
        let picture: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelBufferWidthKey: format.width,
            kCVPixelBufferHeightKey: format.height, kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferMetalCompatibilityKey: true,
        ]
        var pool: CVPixelBufferPool?
        CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey: 4] as CFDictionary, picture as CFDictionary, &pool)
        return pool
    }

    /// Another way to the graphics chip, and other memory. A context waits for
    /// its drawings one after the other: behind one that never ends, no other
    /// ends either.
    func startAnew() {
        let (stuck, moving) = lock.withLock { (context, (pieces + old).compactMap { if case .moving(let source) = $0.content { source } else { nil } }) }
        // The first of two shapes makes it, and the second takes the same.
        let new = Self.shared.withLock { shared in
            if shared === stuck { shared = Self.makeContext() }
            return shared
        }
        lock.withLock { (context, pool) = (new, Self.pool(format)) }
        for source in moving { source.forget() }
    }

    /// `length`: seconds until the new ones are there. Pieces that are in both
    /// do not fade: a camera behind the words would become darker with every
    /// slide.
    /// Without a length the pieces are taken at once, and one that is on its way
    /// goes on: a clock does not cut a slide short that comes in.
    func show(_ new: [PicturePiece], over length: Double, at time: Double) {
        lock.withLock {
            if length > 0 {
                // In the middle of a change: what was half there goes from where
                // it is. Taken as whole, it flashed with every quick step.
                let part = fade.map { min(max((time - $0.begin) / $0.length, 0), 1) } ?? 1, stayed = Set(old.map(\.id))
                old = part >= 1 ? pieces : pieces.map { piece in
                    var piece = piece
                    if !stayed.contains(piece.id) { piece.opacity *= part }
                    return piece
                }
                fade = (time, length)
            }
            pieces = new
        }
    }

    /// A picture the graphics chip is at. The next one can be begun meanwhile.
    struct Drawing: @unchecked Sendable {
        fileprivate let buffer: CVPixelBuffer
        fileprivate let task: CIRenderTask

        func finished() -> CVPixelBuffer? { (try? task.waitUntilCompleted()).map { _ in buffer } }
    }

    func draw(at time: Double) -> Drawing? {
        let (context, pool) = lock.withLock { (self.context, self.pool) }
        guard let pool else { return nil }
        var made: CVPixelBuffer?
        // A limit: with a Mac that cannot follow, pictures are left out and do
        // not pile up in its memory.
        guard CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, [kCVPixelBufferPoolAllocationThresholdKey: 12] as CFDictionary, &made) == kCVReturnSuccess,
              let made else { return nil }
        for (key, value) in [(kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2), (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
                             (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2)] { CVBufferSetAttachment(made, key, value, .shouldPropagate) }
        let target = CIRenderDestination(pixelBuffer: made)
        target.colorSpace = nil
        target.alphaMode = .none
        return (try? context.startTask(toRender: image(at: time), to: target)).map { Drawing(buffer: made, task: $0) }
    }

    func image(at time: Double) -> CIImage {
        let (new, old, part) = lock.withLock { () -> ([PicturePiece], [PicturePiece], Double) in
            guard let fade else { return (pieces, [], 1) }
            let part = min(max((time - fade.begin) / fade.length, 0), 1)
            if part >= 1 { (self.old, self.fade) = ([], nil) }
            return (pieces, part < 1 ? self.old : [], part)
        }
        var out = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        let stays = Set(new.map(\.id)).intersection(old.map(\.id))
        let leaving = old.filter { !stays.contains($0.id) }
        // What goes lies directly over what stays under it; what comes, over
        // both.
        var isUnder = true
        for piece in new {
            if isUnder, !stays.contains(piece.id) {
                isUnder = false
                for piece in leaving { out = lay(piece, piece.opacity * (1 - part), over: out) }
            }
            out = lay(piece, piece.opacity * (stays.contains(piece.id) ? 1 : part), over: out)
        }
        if isUnder { for piece in leaving { out = lay(piece, piece.opacity * (1 - part), over: out) } }
        return out
    }

    private func lay(_ piece: PicturePiece, _ opacity: Double, over under: CIImage) -> CIImage {
        guard opacity > 0.001 else { return under }
        // Its own zero is at the bottom.
        let frame = CGRect(x: piece.frame.minX * size.width, y: (1 - piece.frame.maxY) * size.height, width: piece.frame.width * size.width, height: piece.frame.height * size.height)
        guard frame.width > 0, frame.height > 0 else { return under }
        var image: CIImage
        switch piece.content {
        case .colour(let red, let green, let blue): image = CIImage(color: CIColor(red: red, green: green, blue: blue)).cropped(to: frame)
        case .still(let still): image = fit(still, into: frame, piece)
        case .moving(let source):
            guard let picture = source.picture() else { return under }
            image = fit(picture, into: frame, piece)
        }
        if opacity < 0.999 {
            image = image.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: opacity, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: opacity, z: 0, w: 0),
                                                                      "inputBVector": CIVector(x: 0, y: 0, z: opacity, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: opacity)])
        }
        return image.composited(over: under)
    }

    private func fit(_ image: CIImage, into frame: CGRect, _ piece: PicturePiece) -> CIImage {
        let own = image.extent
        guard own.width > 0, own.height > 0 else { return image }
        let across = frame.width / own.width, up = frame.height / own.height, scale = (piece.fills ? max(across, up) : min(across, up)) * piece.zoom
        // Down is down in the frame, and up here.
        var place = CGAffineTransform(translationX: frame.midX + piece.pan.width * frame.width, y: frame.midY - piece.pan.height * frame.height).scaledBy(x: piece.isMirrored ? -scale : scale, y: scale)
        place = place.translatedBy(x: -own.midX, y: -own.midY)
        // Exactly the right size already, as a slide is: no smoothing over it.
        let placed = abs(scale - 1) < 0.0005 && !piece.isMirrored && piece.pan == .zero ? image.transformed(by: CGAffineTransform(translationX: frame.minX - own.minX, y: frame.minY - own.minY))
            : image.transformed(by: place, highQualityDownsample: scale < 0.6)
        let cut = placed.cropped(to: frame)
        guard let mask = piece.mask, mask.extent.width > 0, mask.extent.height > 0 else { return cut }
        let over = mask.transformed(by: CGAffineTransform(translationX: frame.minX, y: frame.minY).scaledBy(x: frame.width / mask.extent.width, y: frame.height / mask.extent.height)
            .translatedBy(x: -mask.extent.minX, y: -mask.extent.minY))
        return cut.applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: over])
    }
}
