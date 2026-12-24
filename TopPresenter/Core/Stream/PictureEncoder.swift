//
//  PictureEncoder.swift
//  TopPresenter
//
//  Pictures into H.264, by the hardware of the Mac. One encoder for each format,
//  however many destinations take it.
//

import CoreMedia
import Foundation
import VideoToolbox

nonisolated final class PictureEncoder: @unchecked Sendable {
    enum Fault: LocalizedError {
        case unavailable(OSStatus)
        var errorDescription: String? { String(localized: "This Mac cannot make the picture of the stream.", comment: "Error") }
    }

    let format: PictureFormat
    private let session: VTCompressionSession
    /// Called on a thread of the encoder, one picture after the other. The sample
    /// is what the recording writes, the packet what a platform is sent.
    private let made: @Sendable (CMSampleBuffer, StreamPacket) -> Void

    init(_ format: PictureFormat, made: @escaping @Sendable (CMSampleBuffer, StreamPacket) -> Void) throws {
        self.format = format
        self.made = made
        var session: VTCompressionSession?
        let status = VTCompressionSessionCreate(allocator: nil, width: Int32(format.width), height: Int32(format.height), codecType: kCMVideoCodecType_H264,
                                                encoderSpecification: [kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true] as CFDictionary,
                                                imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        guard status == noErr, let session else { throw Fault.unavailable(status) }
        self.session = session
        func set(_ key: CFString, _ value: CFTypeRef) -> Bool { VTSessionSetProperty(session, key: key, value: value) == noErr }
        _ = set(kVTCompressionPropertyKey_RealTime, kCFBooleanTrue)
        // Main, and no pictures that point forward: it lies inside what every
        // platform names, and what goes in first comes out first.
        _ = set(kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_Main_AutoLevel)
        _ = set(kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse)
        _ = set(kVTCompressionPropertyKey_MaxKeyFrameInterval, format.rate * 2 as CFNumber)
        _ = set(kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, 2 as CFNumber)
        for (key, value) in [(kVTCompressionPropertyKey_ColorPrimaries, kCVImageBufferColorPrimaries_ITU_R_709_2),
                             (kVTCompressionPropertyKey_TransferFunction, kCVImageBufferTransferFunction_ITU_R_709_2),
                             (kVTCompressionPropertyKey_YCbCrMatrix, kCVImageBufferYCbCrMatrix_ITU_R_709_2)] { _ = set(key, value) }
        // A slide that does not move needs next to nothing, and Kick and others
        // want an even stream: the encoder fills up. Where it cannot, a limit
        // for each second keeps the peaks down.
        if !set(kVTCompressionPropertyKey_ConstantBitRate, format.bits as CFNumber) {
            _ = set(kVTCompressionPropertyKey_AverageBitRate, format.bits as CFNumber)
            _ = set(kVTCompressionPropertyKey_DataRateLimits, [format.bits / 8 * 3 / 2, 1] as CFArray)
        }
        VTCompressionSessionPrepareToEncodeFrames(session)
    }

    deinit { VTCompressionSessionInvalidate(session) }

    /// `time` in seconds on the clock of this Mac.
    func encode(_ picture: CVPixelBuffer, at time: Double, isKey: Bool = false) {
        let options = isKey ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        let made = made
        VTCompressionSessionEncodeFrame(session, imageBuffer: picture, presentationTimeStamp: CMTime(seconds: time, preferredTimescale: 90_000),
                                        duration: CMTime(value: 1, timescale: CMTimeScale(format.rate)), frameProperties: options, infoFlagsOut: nil) { status, _, sample in
            guard status == noErr, let sample, let packet = Self.packet(sample) else { return }
            made(sample, packet)
        }
    }

    /// The pictures that are still inside.
    func finish() { VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) }

    private static func packet(_ sample: CMSampleBuffer) -> StreamPacket? {
        guard let block = sample.dataBuffer, let data = try? block.dataBytes(), let setup = sample.formatDescription.flatMap(setup) else { return nil }
        let notes = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        let isKey = notes?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
        return .picture(data, setup: setup, time: sample.presentationTimeStamp.seconds, isKey: isKey)
    }

    /// The `avcC` box, as it stands in a movie file and in the first message of a
    /// stream.
    private static func setup(_ format: CMFormatDescription) -> Data? {
        let atoms = CMFormatDescriptionGetExtension(format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any]
        return atoms?["avcC"] as? Data
    }
}
