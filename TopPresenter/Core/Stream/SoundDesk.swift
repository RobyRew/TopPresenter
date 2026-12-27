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
    /// -1 left, 1 right.
    var pan = 0.0
    /// Which channels of the device, counted from 0; nil: the first two.
    var channels: [Int]?
    var strip = StripSetting()
    /// Quieter while somebody speaks into one that leads.
    var yields = false
    var leads = false

    static let gains = -40.0...12.0, delays = 0.0...1000.0
    /// All the way down is off.
    var setting: SoundMixer.Setting {
        .init(gain: gain <= Self.gains.lowerBound ? 0 : Float(pow(10, gain / 20)), isMuted: isMuted, delay: delay / 1000, strip: strip, pan: pan, channels: channels, yields: yields, leads: leads)
    }
}

extension SoundInput {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ other: T) -> T { (try? c.decode(T.self, forKey: key)) ?? other }
        self.init()
        id = try c.decode(UUID.self, forKey: .id)
        device = try? c.decode(String.self, forKey: .device)
        (name, gain, isMuted, delay, pan) = (read(.name, ""), read(.gain, 0), read(.isMuted, false), read(.delay, 0), read(.pan, 0))
        channels = try? c.decode([Int].self, forKey: .channels)
        (strip, yields, leads) = (read(.strip, StripSetting()), read(.yields, false), read(.leads, false))
    }
}

/// A setting with a name, for the next microphone of the same kind.
struct SoundRecipe: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var strip: StripSetting
}

@Observable
@MainActor
final class SoundDesk {
    /// The line of what the app plays.
    static let app = UUID(uuidString: "00000000-0000-4000-8000-0000000C0002")!

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "stream_sound", masterKey = "stream_master", recipesKey = "stream_recipes", outputKey = "stream_headphones", outputNameKey = "stream_headphones_name"
    private(set) var inputs: [SoundInput] { didSet { if inputs != oldValue { keep(inputs, Self.key) } } }
    var master: MasterSetting {
        didSet {
            guard master != oldValue else { return }
            mixer?.masterSetting = master
            keep(master, Self.masterKey)
        }
    }
    private(set) var recipes: [SoundRecipe] { didSet { if recipes != oldValue { keep(recipes, Self.recipesKey) } } }
    @ObservationIgnored private var mixer: SoundMixer?
    @ObservationIgnored private var devices: CaptureDevices?
    /// By device: two channels of one desk come over one line.
    @ObservationIgnored private var feeds: [String: MicrophoneFeed] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        func read<T: Decodable>(_ key: String) -> T? { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        let known: [SoundInput] = read(Self.key) ?? []
        inputs = known.contains { $0.id == Self.app } ? known : [SoundInput(id: Self.app)] + known
        master = read(Self.masterKey) ?? MasterSetting()
        recipes = read(Self.recipesKey) ?? []
        output = defaults.string(forKey: Self.outputKey)
    }

    private func keep(_ value: some Encodable, _ key: String) { if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) } }

    var microphones: [SoundInput] { inputs.filter { $0.device != nil } }
    subscript(_ id: SoundInput.ID?) -> SoundInput? { inputs.first { $0.id == id } }

    /// The same device again takes its next channels.
    @discardableResult
    func add(_ device: CaptureDevice) -> SoundInput.ID? {
        let used = inputs.filter { $0.device == device.id }
        var new = SoundInput(device: device.id, name: device.name)
        if !used.isEmpty {
            let next = (used.flatMap { $0.channels ?? [0, 1] }.max() ?? -1) + 1
            guard next < device.channels else { return nil }
            new.channels = [next, next]
            new.name = "\(device.name) \(next + 1)"
        }
        inputs.append(new)
        open(new)
        return new.id
    }

    func change(_ id: UUID, _ change: (inout SoundInput) -> Void) {
        guard let place = inputs.firstIndex(where: { $0.id == id }) else { return }
        change(&inputs[place])
        mixer?.set(inputs[place].setting, for: id)
    }

    func remove(_ id: UUID) {
        guard id != Self.app, let input = self[id] else { return }
        mixer?.remove(id)
        inputs.removeAll { $0.id == id }
        soloed.remove(id)
        if let device = input.device { settle(device) }
    }

    func move(_ id: UUID, before other: UUID) {
        guard id != other, let from = inputs.firstIndex(where: { $0.id == id }) else { return }
        let moved = inputs.remove(at: from)
        inputs.insert(moved, at: inputs.firstIndex { $0.id == other } ?? inputs.count)
    }

    // MARK: - Ready-made settings

    /// What is set by hand for the room (its level, its place) stays.
    func apply(_ start: StripStart, to id: UUID) {
        change(id) { input in
            let trim = input.strip.trim
            input.strip = start.setting
            input.strip.trim = trim
            input.leads = start == .speech
            // Leading and yielding at once, a voice would turn itself down.
            if input.leads { input.yields = false }
        }
    }
    func apply(_ recipe: SoundRecipe, to id: UUID) { change(id) { $0.strip = recipe.strip } }
    func keepRecipe(of id: UUID, named name: String) { if let input = self[id] { recipes.append(SoundRecipe(name: name, strip: input.strip)) } }
    func removeRecipe(_ id: SoundRecipe.ID) { recipes.removeAll { $0.id == id } }

    // MARK: - Headphones

    var isListening = false {
        didSet {
            guard isListening != oldValue else { return }
            isWaiting = false
            // Nobody hears it any more, and the next one that is pressed is
            // meant alone.
            if !isListening { soloed = [] }
            listen()
        }
    }
    /// The headphones that were chosen are not there; it goes on when they are.
    private(set) var isWaiting = false
    private(set) var outputs: [SoundOutput] = []
    @ObservationIgnored private var isWatching = false
    /// Heard alone there; none: the mix.
    private(set) var soloed: Set<UUID> = [] { didSet { if soloed != oldValue { listen() } } }
    /// nil: the output that macOS uses.
    var output: String? {
        didSet {
            defaults.set(output, forKey: Self.outputKey)
            if let name = outputs.first(where: { $0.id == output })?.name { defaults.set(name, forKey: Self.outputNameKey) }
            isWaiting = false
            listen()
        }
    }
    /// Its name, also while it is not connected.
    var outputName: String { outputs.first { $0.id == output }?.name ?? defaults.string(forKey: Self.outputNameKey) ?? "" }
    @ObservationIgnored var monitor: SoundMonitor?

    /// From the page on which they are chosen.
    func watchOutputs() {
        outputs = SoundOutput.all()
        guard !isWatching else { return }
        isWatching = true
        SoundOutput.watch { [weak self] in Task { @MainActor in self?.outputsChanged(SoundOutput.all()) } }
    }

    func outputsChanged(_ new: [SoundOutput]) {
        outputs = new
        guard isWaiting, new.contains(where: { $0.id == output }) else { return }
        isWaiting = false
        listen()
    }

    /// The headphones do not play.
    func monitorStopped() {
        guard isListening else { return }
        if output != nil { isWaiting = true } else {
            isListening = false
            AppNotices.shared.failed(String(localized: "Listening has ended", comment: "Notice — the headphones"), String(localized: "This Mac plays its sound on another output now. Press Listen again when it is the right one.", comment: "Notice — the headphones"))
        }
    }

    func solo(_ id: UUID, _ isOn: Bool) {
        if isOn { soloed.insert(id) } else { soloed.remove(id) }
        // Whoever wants to hear one wants to hear.
        if isOn { isListening = true }
    }

    private func listen() {
        mixer?.listen(to: isListening ? soloed : nil)
        if isListening, mixer != nil { monitor?.start(on: output) } else { monitor?.stop() }
    }

    // MARK: - Open

    /// The microphones are open only while somebody hears them or looks at
    /// their level.
    func open(into mixer: SoundMixer, _ devices: CaptureDevices) {
        guard self.mixer !== mixer else { return }
        (self.mixer, self.devices) = (mixer, devices)
        mixer.masterSetting = master
        inputs.forEach(open)
        listen()
    }

    func close() {
        isListening = false
        (mixer, devices) = (nil, nil)
        feeds = [:]
    }

    private func open(_ input: SoundInput) {
        guard let mixer else { return }
        mixer.set(input.setting, for: input.id)
        if let device = input.device { settle(device) }
    }

    private func settle(_ device: String) {
        guard let mixer, let devices else { return }
        let lines = Set(inputs.filter { $0.device == device }.map(\.id))
        guard !lines.isEmpty else { return feeds[device] = nil }
        let feed = feeds[device] ?? devices.microphone(device, into: mixer)
        feed.lines = lines
        feeds[device] = feed
    }
}
