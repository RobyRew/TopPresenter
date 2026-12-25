//
//  StreamRecorder.swift
//  TopPresenter
//
//  Writes what the stream sends into a file, without encoding it once more. A
//  piece is finished every few seconds, so that a file is there up to that
//  point when the Mac loses its power.
//

import AVFoundation

/// Whoever uses it keeps to one queue.
nonisolated final class StreamRecorder: @unchecked Sendable {
    let file: URL
    private let writer: AVAssetWriter
    private var picture: AVAssetWriterInput?
    private let sound: AVAssetWriterInput
    private var begin: CMTime?
    private(set) var left = 0

    init(_ file: URL, sound format: CMFormatDescription) throws {
        self.file = file
        writer = try AVAssetWriter(outputURL: file, fileType: .mov)
        writer.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
        sound = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: format)
        sound.expectsMediaDataInRealTime = true
        writer.add(sound)
    }

    enum Fault: LocalizedError {
        case empty
        var errorDescription: String? { String(localized: "No picture came, so there is no file.", comment: "Error — a recording") }
    }

    var fault: (any Error)? { writer.status == .failed ? writer.error : nil }

    func addPicture(_ sample: CMSampleBuffer, isKey: Bool) {
        // The first one says what the pictures are like, and has to be a whole
        // one.
        if picture == nil {
            // After a fault it takes no input any more, and says so with an
            // exception.
            guard writer.status == .unknown else { return left += 1 }
            guard isKey, let format = sample.formatDescription else { return }
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: sample.presentationTimeStamp)
            (picture, begin) = (input, sample.presentationTimeStamp)
        }
        write(sample, to: picture)
    }

    func addSound(_ sample: CMSampleBuffer) {
        guard let begin, sample.presentationTimeStamp >= begin else { return }
        write(sample, to: sound)
    }

    private func write(_ sample: CMSampleBuffer, to input: AVAssetWriterInput?) {
        guard writer.status == .writing, let input, input.isReadyForMoreMediaData, input.append(sample) else { return left += 1 }
    }

    /// The file is whole when this ends.
    func finish() async throws {
        guard writer.status == .writing else {
            if writer.status == .failed, let error = writer.error { throw error }
            writer.cancelWriting()
            throw Fault.empty
        }
        picture?.markAsFinished()
        sound.markAsFinished()
        // Not `await writer.finishWriting()`. The compiler makes a helper for it,
        // and another one, of the same name and with other contents, where a file
        // calls `AVAssetExportSession.export(to:as:)`. The linker keeps one of
        // them, and whoever called the other ends the program (Swift 6.2.4).
        await withCheckedContinuation { done in writer.finishWriting { done.resume() } }
        if let error = writer.error { throw error }
    }
}
