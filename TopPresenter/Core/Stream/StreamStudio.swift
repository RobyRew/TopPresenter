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
    let accounts: LiveAccounts
    let chat: ChatDesk
    let audience: Audience
    let polls: PollDesk
    let cameras: CameraDesk
    let pad: CameraPad
    /// The camera that is chosen on its page: sticks and keys move it.
    var chosenCamera: UUID?
    /// Titles that are being written, and not sent yet.
    var titles: [StreamPlatform: String] = [:]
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
    @ObservationIgnored private var late: [Int] = []
    private(set) var lateLately = 0
    /// Seconds without their sound, in the same time.
    private(set) var silentLately = 0.0
    @ObservationIgnored private var silent: [Double] = []

    init(pm: PresentationManager, video: VideoPlayerService, audio: AudioPlayerManager, defaults: UserDefaults = .standard, keys: StreamKeys = .keychain, load: @escaping LiveLoad = LiveNet.load,
         folder: URL = .applicationSupportDirectory.appending(path: "CameraPlaces", directoryHint: .isDirectory)) {
        (self.pm, self.video, self.audio, self.defaults) = (pm, video, audio, defaults)
        broadcast = Broadcast(defaults: defaults, keys: keys)
        sound = SoundDesk(defaults: defaults)
        accounts = LiveAccounts(defaults: defaults, keys: keys, load: load)
        chat = ChatDesk(accounts)
        audience = Audience(accounts)
        polls = PollDesk(accounts, chat, defaults: defaults)
        cameras = CameraDesk(pm.devices, defaults: defaults, keys: keys, folder: folder)
        pad = CameraPad(cameras)
        messageScreens = (defaults.stringArray(forKey: "chat_screens") ?? []).reduce(into: []) { $0.formUnion(UUID(uuidString: $1).map { [$0] } ?? []) }
        recordsTall = defaults.bool(forKey: "stream_recordsTall")
        broadcast.changed = { [weak self] in self?.settle() }
        video.loaded = { [weak self] in self?.hear($0, from: 1) }
        audio.loaded = { [weak self] in self?.hear($0, from: 2) }
        chat.takenAway = { [weak self] in if self?.onPicture?.id == $0 { self?.put(nil) } }
        accounts.changed = { [weak self] platform in
            guard let self else { return }
            if let platform = ChatPlatform(platform) {
                chat.refresh(platform)
                // Signed in while the stream runs: nobody presses “Go live” again.
                if broadcast.isOnAir, chat.isSetUp(platform), !chat.state(platform).isTrying {
                    chat.start(platform)
                    withStream.insert(platform)
                }
            }
            audience.forget(platform)
            Task { await self.audience.ask() }
        }
        chat.turned = { [weak self] in _ = self?.withStream.remove($0) }
        polls.changed = { [weak self] in self?.showPoll() }
        pm.scenes.send = { [weak self] in self?.cameras.go($0, to: $1) }
        pm.scenes.isAt = { [weak self] in self?.cameras.places[$0] == $1 }
        pad.camera = { [weak self] in self?.chosenCamera }
        Self.current = self
    }

    // MARK: - On the air

    /// The shapes that go out with what is switched on.
    var isReady: Bool { !broadcast.ready.isEmpty }

    func goLive() {
        guard let engine = draw(broadcast.shapes) else { return }
        farewell?.cancel()
        // Those of the last stream still read its chat.
        withStream.forEach(chat.stop)
        audience.begin()
        broadcast.begin(with: engine)
        withStream = chat.startAll()
    }

    /// The chats that were switched on by the stream, and are switched off after
    /// it: each question costs a part of the day's allowance.
    @ObservationIgnored private var withStream: Set<ChatPlatform> = []
    @ObservationIgnored private var farewell: Task<Void, Never>?
    @ObservationIgnored private var wasOnAir = false

    /// Viewers still write for a while after the last word.
    private func sayFarewell() {
        farewell?.cancel()
        farewell = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled, let self, !broadcast.isOnAir else { return }
            withStream.forEach(chat.stop)
            withStream = []
        }
    }

    /// One more, while the others are on the air.
    func begin(_ destination: StreamDestination) {
        guard let engine = draw([destination.shape]) else { return }
        broadcast.begin(destination, with: engine)
    }

    // MARK: - A message on the picture

    /// Besides the pictures of the stream.
    var messageScreens: Set<UUID> { didSet { defaults.set(messageScreens.map(\.uuidString), forKey: "chat_screens"); if let onPicture { put(onPicture) } else { showPoll() } } }
    private(set) var onPicture: ChatMessage?

    /// The shapes of the stream that a message must stay off, and for whom.
    func refusals(of message: ChatMessage) -> [StreamShape: String] { refusals(of: [message.platform]) }

    private func refusals(of platforms: Set<ChatPlatform>) -> [StreamShape: String] {
        var out: [StreamShape: String] = [:]
        for destination in broadcast.destinations where destination.platform.refusesOtherChats && platforms.contains(where: { $0.stream != destination.platform }) {
            if broadcast.isOnAir ? broadcast.state(destination.id).isTrying : destination.isOn { out[destination.shape] = destination.platform.name }
        }
        return out
    }

    /// It stays until it is taken away, or another takes its place.
    func put(_ message: ChatMessage?) {
        (onPicture, pollIsOnPicture) = (message, false)
        guard let message else { return pm.layers.show(nil) }
        let refused = refusals(of: message)
        let screens = messageScreens.union(StreamShape.allCases.filter { refused[$0] == nil }.compactMap { pm.screens.stream($0)?.id })
        let card = Layer.ChatCard(author: message.author, source: message.platform.name, text: message.text)
        pm.layers.show(.init(id: message.id, layer: Layer(id: pm.layers.message?.id == message.id ? pm.layers.message!.layer.id : UUID(), content: .message(card)), screens: screens))
    }

    /// How a question stands, in place of a message.
    private(set) var pollIsOnPicture = false
    @ObservationIgnored private let board = UUID()
    /// Where it is not shown, and for whom.
    var pollRefusals: [StreamShape: String] { polls.running.map { refusals(of: Set($0.ways.keys)) } ?? [:] }

    func putPoll(_ isOn: Bool) {
        (pollIsOnPicture, onPicture) = (isOn, nil)
        if isOn { showPoll() } else { pm.layers.show(nil) }
    }

    private func showPoll() {
        guard pollIsOnPicture else { return }
        guard let running = polls.running else { return putPoll(false) }
        let votes = running.votes(), refused = pollRefusals
        let isByNumber = running.ways.values.contains { if case .counted = $0 { true } else { false } }
        let card = Layer.PollCard(question: running.poll.question, options: zip(running.poll.answers, votes).map { .init(text: $0, votes: $1) }, isOpen: running.isOpen, isByNumber: isByNumber)
        let screens = messageScreens.union(StreamShape.allCases.filter { refused[$0] == nil }.compactMap { pm.screens.stream($0)?.id })
        pm.layers.show(.init(id: "poll", layer: Layer(id: board, content: .poll(card)), screens: screens))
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
    func chooseFolder() async -> Bool {
        let panel = NSOpenPanel()
        (panel.canChooseFiles, panel.canChooseDirectories, panel.canCreateDirectories) = (false, true, true)
        panel.message = String(localized: "Recordings are kept in this folder.", comment: "Message in a file panel")
        panel.prompt = String(localized: "Choose", comment: "Button in a file panel")
        guard await panel.answered(), let new = panel.url else { return false }
        folder = new
        return true
    }

    func record() {
        guard folder != nil else {
            Task { if await chooseFolder(), folder != nil { record() } }
            return
        }
        guard !broadcast.isRecording, let folder, let engine = draw(recordsTall ? [.wide, .tall] : [.wide]) else { return }
        let name = "TopPresenter \(Date.now.formatted(.iso8601.year().month().day().timeZoneSeparator(.omitted))) \(Date.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)).replacing(":", with: "."))"
        opened = folder.startAccessingSecurityScopedResource() ? folder : nil
        broadcast.record(recordsTall ? [.wide, .tall] : [.wide], into: folder, named: name, with: engine)
        guard !broadcast.isRecording else { return }
        AppNotices.shared.failed(String(localized: "The recording cannot begin", comment: "Notice"), broadcast.recordingFault ?? "")
        opened?.stopAccessingSecurityScopedResource()
        opened = nil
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
        run(sizes(shapes.union(broadcast.shapesInUse)), engine)
        return engine
    }

    /// A shape that is sent keeps its size: platforms end the stream when it
    /// changes.
    private func sizes(_ shapes: Set<StreamShape>) -> [StreamShape: PictureFormat] {
        let inUse = broadcast.shapesInUse
        return Dictionary(uniqueKeysWithValues: shapes.map { ($0, (inUse.contains($0) ? formats[$0] : nil) ?? broadcast.quality.format($0)) })
    }

    private func ready() -> StreamEngine? {
        if let engine { return engine }
        do {
            let new = try StreamEngine()
            engine = new
            new.monitor.stopped = { [weak self] in Task { @MainActor in self?.sound.monitorStopped() } }
            sound.monitor = new.monitor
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
        if wasOnAir, !broadcast.isOnAir { sayFarewell() }
        wasOnAir = broadcast.isOnAir
        // One that allows no other chat may have joined.
        if let onPicture { put(onPicture) } else { showPoll() }
        audience.watch(broadcast.isOnAir, because: "stream")
        guard let engine else { return }
        run(sizes(broadcast.shapesInUse), engine)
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
            if let item = video.player?.currentItem { hear(item, from: 1) }
            if let item = audio.item { hear(item, from: 2) }
        } else {
            sound.close()
        }
    }

    /// What the app plays goes into the mix as well: a video and a song each from
    /// a source of its own, over the same fader.
    private func hear(_ item: AVPlayerItem, from source: Int) {
        guard let engine, lookers > 0 || !formats.isEmpty, item.audioMix == nil else { return }
        Task { await SoundTap.attach(to: item, engine.mixer, as: SoundDesk.app, from: source) }
    }

    /// Nobody in the hall hears that the stream is silent.
    private func watchForSilence(_ isBusy: Bool) {
        guard isBusy else {
            listening?.cancel()
            (listening, silentSince, late, lateLately, silent, silentLately) = (nil, nil, [], 0, [], 0)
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
                // It is told now, and not after two hours.
                if broadcast.isRecording, engine.recordingFault != nil { await endRecording() }
                // How many pictures this Mac did not manage in the last ten
                // seconds.
                late = Array((late + [engine.late]).suffix(20))
                let new = (late.last ?? 0) - (late.first ?? 0)
                if lateLately != new { lateLately = new }
                silent = Array((silent + [engine.silent]).suffix(20))
                let gap = (silent.last ?? 0) - (silent.first ?? 0)
                if silentLately != gap { silentLately = gap }
            }
        }
    }

    // MARK: - The end of the app

    /// Also while the platforms are being told that it is over.
    var isWorking: Bool { !broadcast.shapesOnAir.isEmpty || broadcast.isRecording }

    /// The platforms are told, or they wait for more and show the last picture;
    /// the file is closed, or its last seconds are missing.
    func close() async {
        await broadcast.end(within: .seconds(3))
        if broadcast.isRecording { await endRecording() }
    }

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
