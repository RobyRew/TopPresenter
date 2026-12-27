//
//  CameraControl.swift
//  TopPresenter
//
//  What can be done with a camera, whatever language it speaks: VISCA over the
//  network, ONVIF, or the controls of a USB camera.
//

import Foundation

/// Something with a value. A camera has those it answers for.
nonisolated enum CameraDial: String, Codable, CaseIterable, Sendable {
    case compensation, bright, iris, shutter, gain
    case temperature, redGain, blueGain
    case brightness, contrast, saturation, hue, sharpness
    case focus
}

nonisolated enum CameraSwitch: String, Codable, CaseIterable, Sendable { case autoFocus, autoExposure, autoWhite, backlight }

/// Done once, at the touch of a button.
nonisolated enum CameraPush: String, Sendable { case focus, white }

nonisolated struct CameraPowers: Equatable, Sendable {
    struct Range: Equatable, Sendable {
        var low: Double, high: Double
        var step = 1.0
        var standard: Double?
    }
    var moves = false
    var zooms = false
    var focuses = false
    /// It goes back to a place it was told to remember.
    var remembers = false
    /// It can say which places it has.
    var listsPlaces = false
    var dials: [CameraDial: Range] = [:]
    var switches: Set<CameraSwitch> = []
    var pushes: Set<CameraPush> = []
    /// What it calls itself.
    var model = ""
    /// Its own picture, for a camera on the network.
    var stream: URL?
}

nonisolated struct CameraStatus: Equatable, Sendable {
    var dials: [CameraDial: Double] = [:]
    var switches: [CameraSwitch: Bool] = [:]
}

/// Where a camera looks: read out of it, or kept by it.
nonisolated enum CameraPlace: Codable, Equatable, Sendable {
    case position(pan: Int, tilt: Int, zoom: Int, focus: Int?)
    /// One of the places in the camera itself.
    case memory(Int)
    case token(String)
}

nonisolated struct CameraFault: LocalizedError, Equatable {
    enum Kind: Sendable {
        /// Nobody answers there.
        case silent
        /// It was there, and its plug is out.
        case unplugged
        case password
        /// It does not do this, or not now: the iris while it is automatic.
        case refused
        case unsuitable
    }
    let kind: Kind
    var text = ""
    var isGone: Bool { kind == .silent || kind == .unplugged }

    var errorDescription: String? {
        if !text.isEmpty { return text }
        return switch kind {
        case .silent, .unplugged: String(localized: "The camera does not answer.", comment: "Error — control of a camera")
        case .password: String(localized: "The camera wants another name or password.", comment: "Error — control of a camera")
        case .refused: String(localized: "The camera does not do this now.", comment: "Error — control of a camera")
        case .unsuitable: String(localized: "This camera cannot be controlled.", comment: "Error — control of a camera")
        }
    }
}

/// Speeds are from -1 to 1: right, up and closer are positive, 0 stops.
nonisolated protocol CameraControl: Actor {
    func open() async throws -> CameraPowers
    func status() async throws -> CameraStatus
    func move(pan: Double, tilt: Double) async throws
    func zoom(_ speed: Double) async throws
    func focus(_ speed: Double) async throws
    func home() async throws
    func set(_ dial: CameraDial, _ value: Double) async throws
    func turn(_ switch: CameraSwitch, _ isOn: Bool) async throws
    func push(_ push: CameraPush) async throws
    /// `slot`: for one that remembers by itself. `old`: what is kept there in
    /// place of it.
    func remember(_ slot: Int, over old: CameraPlace?) async throws -> CameraPlace
    /// `speed`: from 0 to 1.
    func go(to place: CameraPlace, speed: Double) async throws
    /// Those that are in it already, with their names.
    func known() async throws -> [(name: String, place: CameraPlace)]
    func close() async
}

nonisolated extension CameraControl {
    func known() async throws -> [(name: String, place: CameraPlace)] { [] }
}
