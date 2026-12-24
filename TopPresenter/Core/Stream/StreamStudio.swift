//
//  StreamStudio.swift
//  TopPresenter
//
//  Between the screens and the stream: it has the pictures drawn that are sent
//  or recorded, for as long as somebody needs them, and no longer.
//

import AppKit
import AVFoundation
import Observation

@Observable
@MainActor
final class StreamStudio {
    /// For the app delegate, which macOS asks before the app ends.
    static private(set) weak var current: StreamStudio?

    let broadcast: Broadcast
    let sound: SoundDesk
    let chat: ChatDesk
    @ObservationIgnored private let pm: PresentationManager
    @ObservationIgnored private let video: VideoPlayerService
    @ObservationIgnored private let audio: AudioPlayerManager
    @ObservationIgnored private let defaults: UserDefaults

    /// Made when it is needed first.
    private(set) var engine: StreamEngine?
    /// What is drawn now.
    private(set) var formats: [StreamShape: PictureFormat] = [:]
    /// Why it cannot begin.
    private(set) var fault: String?
    @ObservationIgnored private var painters: [StreamShape: StreamPainter] = [:]
    /// The Mac stays awake and gives the app its time.
    @ObservationIgnored private var awake: (any NSObjectProtocol)?
    /// Pages that look at the levels.
    @ObservationIgnored private var lookers = 0
    /// Since when nothing is heard while the stream runs.
    private(set) var silentSince: Date?
    @ObservationIgnored private var listening: Task<Void, Never>?

    init(pm: PresentationManager, video: VideoPlayerService, audio: AudioPlayerManager, defaults: UserDefaults = .standard, keys: StreamKeys = .keychain) {
        (self.pm, self.video, self.audio, self.defaults) = (pm, video, audio, defaults)
        broadcast = Broadcast(defaults: defaults, keys: keys)
        sound = SoundDesk(defaults: defaults)
        chat = ChatDesk(defaults: defaults, keys: keys)
        messageScreens = (defaults.stringArray(forKey: "chat_screens") ?? []).reduce(into: []) { $0.formUnion(UUID(uuidString: $1).map { [$0] } ?? []) }
        recordsTall = defaults.bool(forKey: "stream_recordsTall")
        broadcast.changed = { [weak self] in self?.settle() }
        video.loaded = { [weak self] in self?.hear($0) }
        audio.loaded = { [weak self] in self?.hear($0) }
        chat.takenAway = { [weak self] in if self?.pm.layers.message?.id == $0 { self?.put(nil) } }
        Self.current = self
    }

    // MARK: - On the air

    /// The shapes that go out with what is switched on.
    var isReady: Bool { !broadcast.ready.isEmpty }

    func goLive() {
        guard let engine = draw(broadcast.shapes) else { return }
        broadcast.begin(with: engine)
        chat.startAll()
    }

    /// One more, while the others are on the air.
    func begin(_ destination: StreamDestination) {
        guard let engine = draw([destination.shape]) else { return }
        broadcast.begin(destination, with: engine)
    }

    // MARK: - A message on the picture

    /// Besides the pictures of the stream.
    var messageScreens: Set<UUID> { didSet { defaults.set(messageScreens.map(\.uuidString), forKey: "chat_screens"); if let onPicture { put(onPicture) } } }
    private(set) var onPicture: ChatMessage?

    /// The shapes of the stream that a message must stay off, and for whom.
    func refusals(of message: ChatMessage) -> [StreamShape: String] {
        var out: [StreamShape: String] = [:]
        for destination in broadcast.destinations where destination.platform.refusesOtherChats && destination.platform != message.platform.stream {
            if broadcast.isOnAir ? broadcast.state(destination.id).isTrying : destination.isOn { out[destination.shape] = destination.platform.name }
        }
        return out
    }

    /// It stays until it is taken away, or another takes its place.
    func put(_ message: ChatMessage?) {
        onPicture = message
        guard let message else { return pm.layers.show(nil) }
        let refused = refusals(of: message)
        let screens = messageScreens.union(StreamShape.allCases.filter { refused[$0] == nil }.compactMap { pm.screens.stream($0)?.id })
        let card = Layer.ChatCard(author: message.author, source: message.platform.name, text: message.text)
        pm.layers.show(.init(id: message.id, layer: Layer(id: pm.layers.message?.id == message.id ? pm.layers.message!.layer.id : UUID(), content: .message(card)), screens: screens))
    }

    // MARK: - Recording

    /// The upright picture as well.
    var recordsTall: Bool { didSet { defaults.set(recordsTall, forKey: "stream_recordsTall") } }

    /// Where recordings go. Chosen once by the operator: the app may write
    /// nowhere else.
    private(set) var folder: URL? {
        get {
            access(keyPath: \.folder)
            return defaults.data(forKey: "stream_folder").flatMap(PresentationManager.resolveBookmark)
        }
        set { withMutation(keyPath: \.folder) { defaults.set(newValue.flatMap(PresentationManager.makeBookmark), forKey: "stream_folder") } }
    }

    @discardableResult
    func chooseFolder() -> Bool {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        panel.message = String(localized: "Recordings are kept in this folder.", comment: "Message in a file panel")
        panel.prompt = String(localized: "Choose", comment: "Button in a file panel")
        guard panel.runModal() == .OK, let new = panel.url else { return false }
        folder = new
        return true
    }

    func record() {
        guard !broadcast.isRecording, folder != nil || chooseFolder(), let folder, let engine = draw(recordsTall ? [.wide, .tall] : [.wide]) else { return }
        let name = "TopPresenter \(Date.now.formatted(.iso8601.year().month().day().timeZoneSeparator(.omitted))) \(Date.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)).replacing(":", with: "."))"
        opened = folder.startAccessingSecurityScopedResource() ? folder : nil
        broadcast.record(recordsTall ? [.wide, .tall] : [.wide], into: folder, named: name, with: engine)
    }
    @ObservationIgnored private var opened: URL?

    func endRecording() async {
        guard let engine else { return }
        await broadcast.endRecording(with: engine)
        opened?.stopAccessingSecurityScopedResource()
        opened = nil
        if let fault = broadcast.recordingFault {
            AppNotices.shared.failed(String(localized: "The recording is not whole", comment: "Notice"), fault)
        } else if let file = broadcast.recordings.values.first {
            AppNotices.shared.done(String(localized: "Recorded: \(file.lastPathComponent)", comment: "Notice"))
        }
    }

    // MARK: - Drawing

    /// The engine, with these shapes besides those it draws already.
    private func draw(_ shapes: Set<StreamShape>) -> StreamEngine? {
        fault = nil
        guard let engine = ready() else { return nil }
        let all = shapes.union(broadcast.shapesInUse)
        // A shape that is sent keeps its size: platforms end the stream when it
        // changes.
        let new = Dictionary(uniqueKeysWithValues: all.map { ($0, broadcast.shapesInUse.contains($0) ? formats[$0] ?? broadcast.quality.format($0) : broadcast.quality.format($0)) })
        run(new, engine)
        return engine
    }

    private func ready() -> StreamEngine? {
        if let engine { return engine }
        do {
            let new = try StreamEngine()
            engine = new
            return new
        } catch {
            fault = error.localizedDescription
            AppNotices.shared.failed(String(localized: "The stream cannot begin", comment: "Notice"), error.localizedDescription)
            return nil
        }
    }

    private func run(_ new: [StreamShape: PictureFormat], _ engine: StreamEngine) {
        guard new != formats else { return openSound() }
        for shape in new.keys { pm.screens.addStream(shape) }
        engine.run(new)
        for (shape, painter) in painters where new[shape] != formats[shape] {
            painter.stop()
            painters[shape] = nil
        }
        formats = new
        for (shape, format) in new where painters[shape] == nil {
            let painter = StreamPainter(shape, format, pm, engine)
            painters[shape] = painter
            painter.start()
        }
        openSound()
    }

    /// Something began or ended: what nobody takes any more is not drawn.
    private func settle() {
        pm.onAir = broadcast.shapesOnAir
        // One that allows no other chat may have joined.
        if let onPicture { put(onPicture) }
        guard let engine else { return }
        run(formats.filter { broadcast.shapesInUse.contains($0.key) }, engine)
        let isBusy = !broadcast.shapesInUse.isEmpty
        if isBusy, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled], reason: "Streaming")
        } else if !isBusy, let was = awake {
            ProcessInfo.processInfo.endActivity(was)
            awake = nil
        }
        watchForSilence(isBusy)
    }

    // MARK: - Sound

    /// While a page shows the levels, the microphones are open too.
    func look(_ isLooking: Bool) {
        lookers += isLooking ? 1 : -1
        guard ready() != nil else { return }
        openSound()
    }

    private func openSound() {
        guard let engine else { return }
        engine.listen(lookers > 0)
        if lookers > 0 || !formats.isEmpty {
            sound.open(into: engine.mixer, pm.devices)
            [video.player?.currentItem, audio.item].compactMap { $0 }.forEach(hear)
        } else {
            sound.close()
        }
    }

    /// What the app plays goes into the mix as well.
    private func hear(_ item: AVPlayerItem) {
        guard let engine, lookers > 0 || !formats.isEmpty, item.audioMix == nil else { return }
        Task { await SoundTap.attach(to: item, engine.mixer, as: SoundDesk.app) }
    }

    /// Nobody in the hall hears that the stream is silent.
    private func watchForSilence(_ isBusy: Bool) {
        guard isBusy else {
            listening?.cancel()
            (listening, silentSince) = (nil, nil)
            return
        }
        guard listening == nil else { return }
        listening = Task { [weak self] in
            var heard = Date.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, let engine = self.engine else { return }
                if SoundMixer.Level.decibels(engine.levels().mix.peak) > -50 { heard = .now }
                let since = heard.timeIntervalSinceNow < -20 ? heard : nil
                if silentSince != since { silentSince = since }
            }
        }
    }

    // MARK: - The end of the app

    /// False: the operator wants to stay.
    func mayQuit() -> Bool {
        guard broadcast.isOnAir else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "The stream is on the air", comment: "Alert title — on quitting")
        alert.informativeText = String(localized: "It ends when TopPresenter quits.", comment: "Alert message — on quitting")
        alert.addButton(withTitle: String(localized: "Stay on the air", comment: "Alert button"))
        alert.addButton(withTitle: String(localized: "End the stream and quit", comment: "Alert button")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }
}
