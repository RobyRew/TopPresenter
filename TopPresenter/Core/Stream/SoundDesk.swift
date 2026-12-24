//
//  SoundDesk.swift
//  TopPresenter
//
//  What is heard on the stream and in the recording: what the app plays, and
//  the microphones and mixing desks that are plugged in. In the hall only the
//  app is heard, at the volume of this Mac: a microphone sent back into the
//  hall it stands in whistles.
//

import AVFoundation
import Observation

struct SoundInput: Identifiable, Codable, Equatable {
    var id = UUID()
    /// The id macOS has for it; nil: what the app plays.
    var device: String?
    var name = ""
    /// Decibels; 0 leaves it as it is.
    var gain = 0.0
    var isMuted = false
    /// Milliseconds. The picture of a camera comes later than the sound.
    var delay = 0.0

    static let gains = -40.0...12.0
    /// All the way down is off.
    var setting: SoundMixer.Setting {
        .init(gain: gain <= Self.gains.lowerBound ? 0 : Float(pow(10, gain / 20)), isMuted: isMuted, delay: delay / 1000)
    }
}

@Observable
@MainActor
final class SoundDesk {
    /// The line of what the app plays.
    static let app = UUID(uuidString: "00000000-0000-4000-8000-0000000C0002")!

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "stream_sound"
    private(set) var inputs: [SoundInput] {
        didSet { if inputs != oldValue, let data = try? JSONEncoder().encode(inputs) { defaults.set(data, forKey: Self.key) } }
    }
    @ObservationIgnored private var mixer: SoundMixer?
    @ObservationIgnored private var devices: CaptureDevices?
    @ObservationIgnored private var feeds: [UUID: MicrophoneFeed] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let known = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([SoundInput].self, from: $0) } ?? []
        inputs = known.contains { $0.id == Self.app } ? known : [SoundInput(id: Self.app)] + known
    }

    var microphones: [SoundInput] { inputs.filter { $0.device != nil } }

    func add(_ device: CaptureDevice) {
        guard !inputs.contains(where: { $0.device == device.id }) else { return }
        let new = SoundInput(device: device.id, name: device.name)
        inputs.append(new)
        open(new)
    }

    func change(_ id: UUID, _ change: (inout SoundInput) -> Void) {
        guard let place = inputs.firstIndex(where: { $0.id == id }) else { return }
        change(&inputs[place])
        mixer?.set(inputs[place].setting, for: id)
    }

    func remove(_ id: UUID) {
        guard id != Self.app else { return }
        feeds[id] = nil
        mixer?.remove(id)
        inputs.removeAll { $0.id == id }
    }

    // MARK: - Open

    /// The microphones are open only while somebody hears them or looks at
    /// their level.
    func open(into mixer: SoundMixer, _ devices: CaptureDevices) {
        guard self.mixer !== mixer else { return }
        (self.mixer, self.devices) = (mixer, devices)
        inputs.forEach(open)
    }

    func close() {
        (mixer, devices) = (nil, nil)
        feeds = [:]
    }

    private func open(_ input: SoundInput) {
        guard let mixer, let devices else { return }
        mixer.set(input.setting, for: input.id)
        if let device = input.device, feeds[input.id] == nil { feeds[input.id] = devices.microphone(device, into: mixer, as: input.id) }
    }
}
