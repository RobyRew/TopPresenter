//
//  SoundMonitor.swift
//  TopPresenter
//
//  The headphones of whoever mixes: the mix, or single inputs, on an output of
//  this Mac that is chosen here. What it plays changes nothing on the stream.
//

import AudioToolbox
import AVFoundation

nonisolated struct SoundOutput: Identifiable, Hashable, Sendable {
    /// The one macOS keeps for it.
    var id: String
    var name: String

    /// Those that are connected and play something.
    static func all() -> [SoundOutput] {
        devices().compactMap { device in
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain), size = UInt32(0)
            guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0, let id = text(device, kAudioDevicePropertyDeviceUID), let name = text(device, kAudioObjectPropertyName) else { return nil }
            return SoundOutput(id: id, name: name)
        }
    }

    /// The one macOS plays on, whatever that is now.
    static func usual() -> AudioObjectID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), out = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &out) == noErr ? out : 0
    }

    /// One was plugged in or out: told for as long as the app runs.
    static func watch(_ changed: @escaping @Sendable () -> Void) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { _, _ in changed() }
    }

    static func device(_ id: String) -> AudioObjectID? { devices().first { text($0, kAudioDevicePropertyDeviceUID) == id } }

    private static func devices() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var out = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &out) == noErr ? out : []
    }

    private static func text(_ device: AudioObjectID, _ what: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: what, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), found: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &found) == noErr else { return nil }
        return found?.takeRetainedValue() as String?
    }
}

nonisolated final class SoundMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "monitor", qos: .userInteractive)
    private let format: AVAudioFormat
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var output: String?
    /// The one macOS used when it began, where none was chosen.
    private var usual: AudioObjectID = 0
    private var watching: (any NSObjectProtocol)?
    /// It does not play: the headphones that were chosen are not there, or macOS
    /// has gone to another output. On the loudspeakers of the hall a microphone
    /// would whistle.
    var stopped: (@Sendable () -> Void)?
    /// Handed over and not played yet.
    private var waiting = 0

    init(_ format: AVAudioFormat) { self.format = format }
    deinit {
        if let watching { NotificationCenter.default.removeObserver(watching) }
        engine?.stop()
    }

    /// nil: the output that macOS uses.
    func start(on output: String?) {
        queue.async { [self] in
            guard engine?.isRunning != true || self.output != output else { return }
            usual = SoundOutput.usual()
            if !open(output) { stopped?() }
        }
    }

    private func open(_ output: String?) -> Bool {
        end()
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        if let output {
            guard var device = SoundOutput.device(output), let unit = engine.outputNode.audioUnit,
                  AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, UInt32(MemoryLayout<AudioObjectID>.size)) == noErr else { return false }
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        guard (try? engine.start()) != nil else { return false }
        player.play()
        (self.engine, self.player, self.output, waiting) = (engine, player, output, 0)
        // It stops by itself when its output changes. In the message itself it
        // may not be let go.
        watching = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            guard let self else { return }
            queue.async { self.begin() }
        }
        return true
    }

    /// Again, on the same output and no other.
    private func begin() {
        guard engine != nil, engine?.isRunning == false else { return }
        if output == nil, SoundOutput.usual() != usual { end() } else if open(output) { return }
        stopped?()
    }

    func stop() { queue.async { [self] in end() } }

    private func end() {
        if let watching { NotificationCenter.default.removeObserver(watching) }
        watching = nil
        player?.stop()
        engine?.stop()
        (engine, player, waiting) = (nil, nil, 0)
    }

    func play(_ sound: AVAudioPCMBuffer) {
        nonisolated(unsafe) let sound = sound
        queue.async { [self] in
            // Its clock runs a little slower than the Mac's: what piles up is
            // left out, or the headphones fall behind.
            guard let player, engine?.isRunning == true, waiting < 6 else { return }
            waiting += 1
            player.scheduleBuffer(sound, completionCallbackType: .dataConsumed) { [weak self] _ in
                guard let self else { return }
                queue.async { self.waiting = max(self.waiting - 1, 0) }
            }
        }
    }
}
