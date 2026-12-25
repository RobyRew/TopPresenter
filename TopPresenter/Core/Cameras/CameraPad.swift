//
//  CameraPad.swift
//  TopPresenter
//
//  A game controller as the stick for the camera that is chosen: left to turn
//  it, right to come closer, the four buttons for the first four places.
//

import GameController
import Observation

@Observable
@MainActor
final class CameraPad {
    /// What is connected; nil: nothing.
    private(set) var name: String?
    @ObservationIgnored private let desk: CameraDesk
    /// Which camera it moves.
    @ObservationIgnored var camera: () -> UUID? = { nil }
    @ObservationIgnored private var watching: [any NSObjectProtocol] = []
    /// The camera that was moved last. It is let go when another one is chosen.
    @ObservationIgnored private var moved: UUID?

    init(_ desk: CameraDesk) { self.desk = desk }

    /// Only from the page of the cameras on: a pad that lies on a sofa moves
    /// nothing.
    func watch() {
        guard watching.isEmpty else { return }
        // Off by itself: a stick that is let go while another app is in front
        // would not be heard, and the camera would turn on.
        GCController.shouldMonitorBackgroundEvents = true
        for event in [NSNotification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            watching.append(NotificationCenter.default.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.take() } })
        }
        take()
    }

    private func take() {
        // A pad whose battery is empty says no more that its stick was let go.
        if name != nil { pull { $0 = .init() } }
        let found = GCController.controllers().first { $0.extendedGamepad != nil }
        name = found.map { $0.vendorName ?? $0.productCategory }
        guard let pad = found?.extendedGamepad else { return }
        func value(_ raw: Float) -> Double { abs(raw) < 0.12 ? 0 : Double(raw) }
        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in Task { @MainActor in self?.pull { ($0.pan, $0.tilt) = (value(x), value(y)) } } }
        pad.rightThumbstick.valueChangedHandler = { [weak self] _, _, y in Task { @MainActor in self?.pull { $0.zoom = value(y) } } }
        pad.leftTrigger.valueChangedHandler = { [weak self] _, by, _ in Task { @MainActor in self?.pull { $0.focus = -value(by) } } }
        pad.rightTrigger.valueChangedHandler = { [weak self] _, by, _ in Task { @MainActor in self?.pull { $0.focus = value(by) } } }
        for (index, button) in [pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY].enumerated() {
            button.pressedChangedHandler = { [weak self] _, _, isDown in if isDown { Task { @MainActor in self?.go(index) } } }
        }
    }

    private func pull(_ change: (inout CameraDesk.Pull) -> Void) {
        let id = camera()
        if let moved, moved != id { desk.pull(moved) { $0 = .init() } }
        moved = id
        if let id { desk.pull(id, change) }
    }
    private func go(_ index: Int) {
        guard let id = camera(), let presets = desk[id]?.presets, presets.indices.contains(index) else { return }
        desk.go(id, to: presets[index].id)
    }
}
