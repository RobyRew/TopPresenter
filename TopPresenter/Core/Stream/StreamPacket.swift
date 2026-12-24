//
//  StreamPacket.swift
//  TopPresenter
//
//  A picture or a piece of sound after the encoder. It is made once for each
//  format and handed to everybody who takes that format: the destinations and
//  the recording.
//

import Foundation

/// The size of a picture, and what it may cost.
nonisolated struct PictureFormat: Codable, Hashable, Sendable {
    var width: Int
    var height: Int
    var rate: Int
    /// Bits a second.
    var bits: Int

    var isTall: Bool { height > width }
}

nonisolated struct SoundFormat: Codable, Hashable, Sendable {
    /// 44.1 kHz: the platforms that name a rate all take it.
    var rate = 44_100
    var channels = 2
    var bits = 128_000
}

nonisolated enum StreamPacket: Sendable {
    /// `setup`: what a decoder has to know first (avcC). `time` in seconds, on
    /// the clock of this Mac.
    case picture(Data, setup: Data, time: Double, isKey: Bool)
    case sound(Data, setup: Data, time: Double)

    var time: Double {
        switch self {
        case .picture(_, _, let time, _), .sound(_, _, let time): time
        }
    }
}
