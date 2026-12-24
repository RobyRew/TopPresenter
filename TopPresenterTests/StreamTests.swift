//
//  StreamTests.swift
//  TopPresenterTests
//

import AVFoundation
import CoreImage
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import TopPresenter

@MainActor
@Suite("The stream")
struct StreamTests {
    /// Keys in memory: a test puts nothing into the keychain of this Mac.
    private final class Drawer: @unchecked Sendable {
        private let lock = NSLock()
        private var keys: [UUID: String] = [:]
        var reads = 0
        func read(_ id: UUID) -> String { lock.withLock { reads += 1; return keys[id] ?? "" } }
        func write(_ key: String, _ id: UUID) -> Bool { lock.withLock { keys[id] = key.isEmpty ? nil : key; return true } }
        var all: StreamKeys { StreamKeys(read: { self.read($0) }, write: { self.write($0, $1) }) }
    }

    // MARK: - Destinations

    @Test func aDestinationIsReadyOnceItHasAnAddressAndAKey() {
        let drawer = Drawer(), broadcast = Broadcast(defaults: makeTestDefaults(), keys: drawer.all)
        let own = broadcast.add(.own), youtube = broadcast.add(.youtube)
        #expect(broadcast.missing(own) == .address)
        #expect(broadcast.missing(youtube) == .key, "its address is the same for everybody")
        #expect(broadcast.ready.isEmpty)
        broadcast.setKey("abcd", for: youtube.id)
        #expect(broadcast.ready.map(\.id) == [youtube.id])
        #expect(broadcast.shapes == [.wide])
        broadcast.change(youtube.id) { $0.isOn = false }
        #expect(broadcast.ready.isEmpty)
        broadcast.setKey("", for: youtube.id)
        #expect(broadcast.missing(youtube) == .key)
    }

    @Test func aKeyIsNeverWrittenToTheSettings() throws {
        let store = makeTestDefaults(), drawer = Drawer(), broadcast = Broadcast(defaults: store, keys: drawer.all)
        let twitch = broadcast.add(.twitch)
        broadcast.setKey("live_very-secret", for: twitch.id)
        let written = store.dictionaryRepresentation().values.compactMap { $0 as? Data }.map { String(decoding: $0, as: UTF8.self) }
        #expect(written.contains { $0.contains("twitch") })
        #expect(!written.contains { $0.contains("very-secret") })
        let again = Broadcast(defaults: store, keys: drawer.all)
        #expect(again.destinations.map(\.id) == [twitch.id])
        #expect(again.hasKey(twitch.id))
        again.remove(twitch.id)
        #expect(drawer.read(twitch.id).isEmpty, "a destination that is gone leaves no key behind")
    }

    @Test func thePageDoesNotAskTheKeychainAgainAndAgain() {
        let drawer = Drawer(), broadcast = Broadcast(defaults: makeTestDefaults(), keys: drawer.all), one = broadcast.add(.kick)
        broadcast.change(one.id) { $0.address = "rtmps://example.org/app" }
        broadcast.setKey("k", for: one.id)
        let before = drawer.reads
        for _ in 0 ..< 50 { _ = broadcast.ready }
        #expect(drawer.reads == before)
    }

    // MARK: - Words of the protocol

    @Test func anAnswerCutIntoPiecesIsReadWhole() throws {
        let values: [AMFValue] = [.string("connect"), .number(1), .object([.init("app", .string("live2")), .init("ok", .bool(true)), .init("nothing", .null)])]
        let body = AMFValue.data(values)
        #expect(AMFValue.read(body) == values)
        let long = RTMPMessage(kind: RTMPMessage.Kind.command, time: 17, body: body + Data(repeating: 5, count: 500)), wire = long.chunks(of: 128)
        var reader = RTMPReader(), read: [RTMPMessage] = []
        for byte in wire { read += try reader.take(Data([byte])) }
        #expect(read.count == 1)
        #expect(read.first?.body == long.body)
        #expect(read.first?.time == 17)
    }

    @Test func broadcastAddressesAreRead() {
        #expect(RTMPAddress("rtmps://a.rtmps.youtube.com/live2", key: "k") != nil)
        #expect(RTMPAddress("rtmp://127.0.0.1:1935/live/", key: "k") != nil)
        for wrong in ["", "https://youtube.com", "rtmp://", "youtube"] { #expect(RTMPAddress(wrong, key: "k") == nil, "\(wrong)") }
    }

    // MARK: - Sound

    private func tone(_ mixer: SoundMixer, _ value: Float, blocks: Int = 4) -> AVAudioPCMBuffer {
        let sound = AVAudioPCMBuffer(pcmFormat: mixer.format, frameCapacity: AVAudioFrameCount(SoundMixer.block * blocks))!
        sound.frameLength = sound.frameCapacity
        for channel in 0 ..< 2 { for place in 0 ..< Int(sound.frameLength) { sound.floatChannelData![channel][place] = value } }
        return sound
    }

    @Test func twoInputsAreAddedAndAMutedOneIsNotHeard() throws {
        let mixer = SoundMixer(rate: 44_100), one = UUID(), two = UUID(), first = mixer.block(at: 100)
        mixer.set(.init(), for: one)
        mixer.set(.init(gain: 0.5), for: two)
        for id in [one, two] { mixer.add(tone(mixer, 0.2, blocks: 8), at: mixer.time(of: first), to: id) }
        _ = mixer.mix(first)
        let both = try #require(mixer.mix(first + 1))
        #expect(abs(both.sound.floatChannelData![0][500] - 0.3) < 0.01)
        mixer.set(.init(isMuted: true), for: one)
        _ = mixer.mix(first + 2)
        let alone = try #require(mixer.mix(first + 3))
        #expect(abs(alone.sound.floatChannelData![0][500] - 0.1) < 0.01)
        #expect(mixer.levels()[one]!.peak > 0.19, "it still shows that somebody speaks into it")
    }

    @Test func aFaderAllTheWayDownIsOff() {
        #expect(SoundInput(gain: 0).setting.gain == 1)
        #expect(abs(SoundInput(gain: -20).setting.gain - 0.1) < 0.001)
        #expect(SoundInput(gain: SoundInput.gains.lowerBound).setting.gain == 0)
        #expect(SoundInput(delay: 120).setting.delay == 0.12)
    }

    @Test func theDeskIsThereAgainAfterAStart() {
        let store = makeTestDefaults(), desk = SoundDesk(defaults: store)
        #expect(desk.inputs.map(\.id) == [SoundDesk.app], "what the app plays is always there")
        desk.add(CaptureDevice(id: "desk", name: "Mixing desk"))
        desk.add(CaptureDevice(id: "desk", name: "Mixing desk"))
        #expect(desk.microphones.count == 1, "one device once")
        desk.change(desk.microphones[0].id) { ($0.gain, $0.delay) = (-6, 80) }
        desk.remove(SoundDesk.app)
        let again = SoundDesk(defaults: store)
        #expect(again.inputs == desk.inputs)
        #expect(again.inputs.count == 2)
        #expect(again.microphones[0].delay == 80)
    }

    // MARK: - Scenes

    private let camera = CaptureDevice(id: "cam", name: "Camera")

    @Test func aSceneIsPutOnWideAndUprightAtOnce() throws {
        let pm = makeTestManager()
        pm.screens.addStream(.wide)
        pm.screens.addStream(.tall)
        let screens = StreamShape.allCases.compactMap(pm.screens.stream)
        #expect(screens.count == 2)
        let words = try #require(pm.scenes.add(.cameraWithWords, camera)), slides = try #require(pm.scenes.add(.slides, nil))
        #expect(pm.scenes.add(.camera, nil) == nil, "not without a camera")
        pm.scenes.show(words, on: screens)
        for screen in screens {
            #expect(pm.layers.layers(on: screen.id).map(\.isBehind) == [true])
            #expect(pm.scenes.isOn(words, try #require(pm.screens[screen.id])))
        }
        pm.scenes.show(slides, on: screens)
        #expect(pm.layers.layers(on: screens[0].id).isEmpty)
        #expect(pm.screens[screens[0].id]?.looks.isEmpty == true)
        #expect(pm.layers.layers(on: Layers.room).isEmpty, "the hall does not change with the stream")
    }

    @Test func theSameCameraIsOneLayerInTwoScenes() throws {
        let pm = makeTestManager()
        let first = try #require(pm.scenes.add(.cameraWithWords, camera)), second = try #require(pm.scenes.add(.camera, camera)), small = try #require(pm.scenes.add(.slidesWithCamera, camera))
        #expect(first.layers == second.layers)
        #expect(small.layers != first.layers)
        #expect(pm.layers.all.count == 2)
        #expect(second.hidesWords)
    }

    @Test func scenesAreThereAgainAfterAStart() throws {
        let store = makeTestDefaults(), pm = makeTestManager(store)
        pm.screens.addStream(.wide)
        let wide = try #require(pm.screens.stream(.wide)), clock = pm.layers.add(Layer(.clock))
        pm.layers.set(clock.id, true, on: wide.id)
        pm.scenes.keep(wide, named: "Clock")
        #expect(makeTestManager(store).scenes.all == pm.scenes.all)
        #expect(pm.scenes.all.first?.layers == [clock.id])
    }

    // MARK: - The picture

    private let small = PictureFormat(width: 320, height: 180, rate: 30, bits: 500_000)

    private func painter(_ pm: PresentationManager) throws -> StreamPainter {
        pm.screens.addStream(.wide)
        return StreamPainter(.wide, small, pm, try StreamEngine())
    }

    /// The whole picture, from the top left.
    private func pixels(_ pieces: [PicturePiece]) -> [UInt8] {
        let composer = PictureComposer(small)
        composer.show(pieces, over: 0, at: 0)
        var out = [UInt8](repeating: 0, count: small.width * small.height * 4)
        PictureComposer.sharedContext.render(composer.image(at: 1), toBitmap: &out, rowBytes: small.width * 4, bounds: CGRect(x: 0, y: 0, width: small.width, height: small.height), format: .RGBA8, colorSpace: nil)
        return out
    }

    private func pixel(_ pieces: [PicturePiece], _ x: Int, _ y: Int) -> [UInt8] {
        let all = pixels(pieces), place = (y * small.width + x) * 4
        return Array(all[place ..< place + 4])
    }

    @Test func aSlideIsABackgroundAndWords() throws {
        let pm = makeTestManager(), painter = try painter(pm)
        pm.applyTheme(id: UUID(uuidString: "00000000-0000-4000-8000-00000000A003")!)
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        let picture = painter.paint()
        #expect(picture.pieces.count == 2)
        #expect(picture.tick == nil, "nothing in it moves")
        // Paper: light at the edge, and dark letters somewhere in the middle.
        #expect(pixel(picture.pieces, 4, 4)[0] > 220)
        let all = pixels(picture.pieces)
        #expect(stride(from: 0, to: all.count, by: 4).lazy.map { all[$0] }.min()! < 120, "the words are in it")
    }

    @Test func theSamePictureIsNotDrawnTwice() throws {
        let pm = makeTestManager(), painter = try painter(pm)
        // One with a colour behind the words: on a first start there is none.
        pm.applyTheme(id: UUID(uuidString: "00000000-0000-4000-8000-00000000A003")!)
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        let first = painter.paint().pieces.map(\.id)
        #expect(painter.paint().pieces.map(\.id) == first)
        pm.presentCustomSlide(title: "", content: "Aleluia", context: nil)
        let second = painter.paint().pieces.map(\.id)
        #expect(second.first == first.first, "the background stays where it is")
        #expect(second.last != first.last)
    }

    @Test func blackSendsAnEmptyPicture() throws {
        let pm = makeTestManager(), painter = try painter(pm)
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        #expect(!painter.paint().pieces.isEmpty)
        let wide = try #require(pm.screens.stream(.wide))
        pm.screens.toggleBlack(wide.id)
        #expect(painter.paint().pieces.isEmpty)
    }

    @Test func aCameraLiesUnderTheWordsAndASmallOneOverThem() throws {
        let pm = makeTestManager(), painter = try painter(pm), wide = try #require(pm.screens.stream(.wide))
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        let behind = pm.layers.add(Layer(camera: camera, isSmall: false)), over = pm.layers.add(Layer(camera: camera, isSmall: true))
        for layer in [behind, over] { pm.layers.set(layer.id, true, on: wide.id) }
        let ids = painter.paint().pieces.map(\.id)
        let first = try #require(ids.firstIndex(of: "camera \(behind.id)")), last = try #require(ids.firstIndex(of: "camera \(over.id)"))
        let words = try #require(ids.firstIndex { $0.hasPrefix("slide") })
        #expect(first < words)
        #expect(words < last)
    }

    @Test func aClockIsPaintedEveryMinuteAndTakesItsOwnPlace() throws {
        let pm = makeTestManager(), painter = try painter(pm), wide = try #require(pm.screens.stream(.wide)), clock = pm.layers.add(Layer(.clock))
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        pm.layers.set(clock.id, true, on: wide.id)
        let now = Date(timeIntervalSinceReferenceDate: 60 * 60 * 24 * 1000), first = painter.paint(now: now)
        #expect(first.tick == 60 || first.tick == 1)
        let second = painter.paint(now: now.addingTimeInterval(60))
        #expect(first.pieces.map(\.id) == second.pieces.map(\.id), "a new minute does not fade")
    }

    /// The pages are drawn, not only their logic: with nothing set up, and with
    /// everything.
    @Test func thePagesOfTheStudioAreDrawn() throws {
        let context = try memoryContainer().mainContext, cues = makeCues(context), pm = cues.pm, drawer = Drawer()
        let studio = StreamStudio(pm: pm, video: cues.video, audio: cues.audio, defaults: makeTestDefaults(), keys: drawer.all)
        func draw(_ page: some View) {
            let view = NSHostingView(rootView: page.environment(pm).environment(cues).environment(studio).environment(AppState()).frame(width: 1000, height: 800))
            view.frame = CGRect(x: 0, y: 0, width: 1000, height: 800)
            view.layoutSubtreeIfNeeded()
            view.display()
        }
        draw(StreamPage())
        let youtube = studio.broadcast.add(.youtube)
        _ = studio.broadcast.add(.instagram)
        studio.broadcast.setKey("k", for: youtube.id)
        _ = pm.scenes.add(.cameraWithWords, camera)
        _ = pm.scenes.add(.slides, nil)
        studio.sound.add(CaptureDevice(id: "desk", name: "Mixing desk"))
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        draw(StreamPage())
        draw(DestinationEditor(id: youtube.id))
        draw(SoundPage())
        draw(SoundDock())
    }

    /// A second of a slide into a file, with the engine as it runs in the app.
    @Test func aRecordingIsAFilmOfThePicture() async throws {
        let pm = makeTestManager(), engine = try StreamEngine()
        pm.screens.addStream(.wide)
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        engine.run([.wide: small])
        let painter = StreamPainter(.wide, small, pm, engine)
        painter.start()
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mov")
        defer { try? FileManager.default.removeItem(at: file) }
        try engine.record(.wide, into: file)
        let begin = ContinuousClock.now
        try await Task.sleep(for: .seconds(3))
        #expect(await engine.endRecording(.wide) == nil)
        // A busy Mac wakes a test late: the film is as long as it really ran.
        let ran = Double((ContinuousClock.now - begin) / .seconds(1))
        engine.run([:])
        painter.stop()
        let film = AVURLAsset(url: file), length = try await film.load(.duration).seconds
        #expect(length > 1)
        #expect(length < ran + 1)
        #expect(try await film.loadTracks(withMediaType: .video).first?.load(.naturalSize) == CGSize(width: 320, height: 180))
        #expect(try await film.loadTracks(withMediaType: .audio).count == 1)
    }
}

// MARK: - The chat

@MainActor
@Suite("The chat of the stream")
struct ChatTests {
    /// What a platform would answer, one after the other; what it was asked is
    /// kept.
    private final class Platform: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [(String, Int)]
        private var requests: [URLRequest] = []
        var asked: [URLRequest] { lock.withLock { requests } }

        init(_ answers: [(String, Int)]) { self.answers = answers }

        @Sendable func load(_ request: URLRequest) async throws -> (Data, Int) {
            try lock.withLock {
                requests.append(request)
                guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
                let next = answers.removeFirst()
                return (Data(next.0.utf8), next.1)
            }
        }
    }

    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [ChatEvent] = []
        var events: [ChatEvent] { lock.withLock { all } }
        @Sendable func take(_ event: ChatEvent) async { lock.withLock { all.append(event) } }
    }

    private static func message(_ id: String, _ platform: ChatPlatform = .youtube, at seconds: Double = 0, by author: String = "Ana") -> ChatMessage {
        ChatMessage(id: "\(platform) \(id)", platform: platform, author: author, text: "Amin", time: Date(timeIntervalSinceReferenceDate: seconds))
    }

    private static func studio(_ pm: PresentationManager) -> StreamStudio {
        StreamStudio(pm: pm, video: VideoPlayerService(), audio: AudioPlayerManager(), defaults: makeTestDefaults(),
                     keys: StreamKeys(read: { _ in "" }, write: { _, _ in true }))
    }

    @Test(arguments: ["dQw4w9WgXcQ", "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3", "youtu.be/dQw4w9WgXcQ?si=x", "https://youtube.com/live/dQw4w9WgXcQ?feature=share",
                      "https://studio.youtube.com/video/dQw4w9WgXcQ/livestreaming"])
    func theVideoIsFoundInALink(_ text: String) { #expect(YouTubeChat.video(in: text) == "dQw4w9WgXcQ") }

    @Test(arguments: ["", "https://example.com/watch?v=dQw4w9WgXcQ", "https://youtube.com.example.org/live/dQw4w9WgXcQ", "https://www.youtube.com/@channel"])
    func anotherLinkIsNotAVideo(_ text: String) { #expect(YouTubeChat.video(in: text) == nil) }

    @Test func youTubeIsReadToTheEndOfTheBroadcast() async throws {
        let platform = Platform([
            (#"{"items":[{"liveStreamingDetails":{"activeLiveChatId":"chat"}}]}"#, 200),
            (#"""
            {"offlineAt":"2026-12-24T10:00:00Z","nextPageToken":"n","items":[
            {"id":"1","snippet":{"type":"textMessageEvent","displayMessage":"Amin","publishedAt":"2026-12-24T09:59:00.5Z"},"authorDetails":{"displayName":"Ana","isChatOwner":false,"isChatModerator":true}},
            {"id":"2","snippet":{"type":"messageDeletedEvent","messageDeletedDetails":{"deletedMessageId":"0"}}}]}
            """#, 200),
        ]), heard = Heard()
        try await YouTubeChat(video: "v", key: "geheim", load: platform.load).read(heard.take)
        let events = heard.events
        #expect(events.count == 4 && events.first == .connected && events.last == .ended && events.contains(.removed("youtube 0")))
        let messages = events.flatMap { if case .messages(let all) = $0 { all } else { [ChatMessage]() } }
        #expect(messages.map(\.author) == ["Ana"] && messages.first?.role == .moderator && messages.first?.time.timeIntervalSince1970 == 1_798_106_340.5)
        // The key is in no address: addresses are written into logs.
        #expect(platform.asked.allSatisfy { $0.url?.absoluteString.contains("geheim") == false && $0.value(forHTTPHeaderField: "X-Goog-Api-Key") == "geheim" })
    }

    @Test func aBroadcastThatHasNotBegunIsWaitedForAndARefusalIsNot() async {
        let early = Platform([(#"{"items":[{"liveStreamingDetails":{}}]}"#, 200)])
        await #expect(throws: ChatNotYet.self) { try await YouTubeChat(video: "v", key: "k", load: early.load).read { _ in } }
        let refused = Platform([(#"{"error":{"message":"API key not valid.","errors":[{"reason":"badRequest"}]}}"#, 400)])
        do {
            try await YouTubeChat(video: "v", key: "k", load: refused.load).read { _ in }
            Issue.record("a refusal is an error")
        } catch { #expect(YouTubeChat.isFinal(error) && error.localizedDescription == "API key not valid.") }
        #expect(!YouTubeChat.isFinal(URLError(.timedOut)))
    }

    @Test func aMessageOfTwitchIsReadOutOfItsEnvelope() throws {
        func envelope(_ kind: String, _ event: String) throws -> ChatEvent? {
            let text = #"{"metadata":{"message_id":"m","message_type":"notification","message_timestamp":"t","subscription_type":"\#(kind)"},"payload":{"subscription":{"status":"enabled"},"event":\#(event)}}"#
            return try JSONDecoder().decode(TwitchChat.Envelope.self, from: Data(text.utf8)).chat
        }
        let event = try envelope("channel.chat.message", #"{"message_id":"7","chatter_user_name":"Ion","message":{"text":"\u0001ACTION face cu mâna\u0001"},"badges":[{"set_id":"broadcaster","id":"1","info":""}]}"#)
        guard case .messages(let all) = event else { Issue.record("no message"); return }
        #expect(all.map(\.id) == ["twitch 7"] && all[0].text == "face cu mâna" && all[0].role == .owner)
        #expect(try envelope("channel.chat.message_delete", #"{"message_id":"7"}"#) == .removed("twitch 7"))
    }

    @Test func theSignInWaitsForTheOperatorAndKeepsWhatItIsGiven() async throws {
        let platform = Platform([(#"{"status":400,"message":"authorization_pending"}"#, 400), (#"{"access_token":"a","refresh_token":"r","scope":["user:read:chat"]}"#, 200),
                                 (#"{"login":"biserica","user_id":"12"}"#, 200)])
        let code = TwitchSignIn.Code(device_code: "d", user_code: "ABCD", verification_uri: "https://www.twitch.tv/activate", interval: 1, expires_in: 60)
        let pass = try await TwitchSignIn(client: "c", load: platform.load).wait(for: code)
        #expect(pass == TwitchPass(client: "c", access: "a", refresh: "r", login: "biserica", user: "12"))
        #expect(platform.asked.count == 3)
    }

    @Test func theListIsInOrderHasNothingTwiceAndEnds() {
        let desk = ChatDesk(defaults: makeTestDefaults(), keys: StreamKeys(read: { _ in "" }, write: { _, _ in true }))
        desk.take(.connected, from: .youtube)
        desk.take(.messages([Self.message("2", at: 2), Self.message("1", at: 1)]), from: .youtube)
        desk.take(.messages([Self.message("2", at: 2), Self.message("1", .twitch, at: 1.5)]), from: .twitch)
        #expect(desk.messages.map(\.id) == ["youtube 1", "twitch 1", "youtube 2"] && desk.unread == 3 && desk.state(.youtube) == .reading)
        desk.isSeen = true
        desk.take(.removed("twitch 1"), from: .twitch)
        desk.take(.messages((10 ..< 700).map { Self.message("\($0)", at: Double($0)) }), from: .youtube)
        #expect(desk.unread == 0 && desk.messages.count == ChatDesk.most && desk.messages.last?.id == "youtube 699" && !desk.messages.contains { $0.id == "twitch 1" })
    }

    @Test func aMessageStaysOffAPictureThatGoesToTwitch() throws {
        let pm = makeTestManager(), studio = Self.studio(pm)
        let wide = try #require(pm.screens.addStream(.wide)), tall = try #require(pm.screens.addStream(.tall))
        let message = Self.message("1")
        studio.put(message)
        #expect(pm.layers.layers(on: wide.id).count == 1 && pm.layers.layers(on: tall.id).count == 1 && pm.layers.layers(on: Layers.room).isEmpty)

        studio.messageScreens = [Layers.room]
        #expect(pm.layers.layers(on: Layers.room).count == 1)

        _ = studio.broadcast.add(.twitch)
        studio.put(message)
        #expect(studio.refusals(of: message) == [.wide: "Twitch"])
        #expect(pm.layers.layers(on: wide.id).isEmpty && pm.layers.layers(on: tall.id).count == 1)
        // Its own are allowed there.
        studio.put(Self.message("2", .twitch))
        #expect(pm.layers.layers(on: wide.id).count == 1)

        // A moderator took it out of the chat.
        studio.chat.take(.removed("twitch 2"), from: .twitch)
        #expect(studio.onPicture == nil && pm.layers.message == nil && pm.layers.layers(on: Layers.room).isEmpty)
    }
}
