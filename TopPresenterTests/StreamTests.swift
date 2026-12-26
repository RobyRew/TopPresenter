//
//  StreamTests.swift
//  TopPresenterTests
//

import AVFoundation
import CoreGraphics
import CoreImage
import CoreVideo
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
        var all: StreamKeys { StreamKeys(read: { self.read($0) }, write: { self.write($0, $1) }, isThere: { id in self.lock.withLock { self.keys[id] != nil } }) }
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

    /// macOS asks the person about every key after an update. Ended meanwhile, the
    /// line said "Connecting" until the question was answered, and could not be
    /// begun again.
    @Test(.timeLimit(.minutes(1))) func aQuestionOfMacOSHoldsNoStreamUp() async throws {
        let answered = DispatchSemaphore(value: 0), drawer = Drawer()
        defer { for _ in 0..<3 { answered.signal() } }
        let keys = StreamKeys(read: { id in answered.wait(); return drawer.read(id) }, write: { drawer.write($0, $1) }, isThere: { _ in true })
        let broadcast = Broadcast(defaults: makeTestDefaults(), keys: keys), engine = StreamEngine()
        let own = broadcast.add(.own)
        broadcast.change(own.id) { $0.address = "rtmp://127.0.0.1:1/live" }
        broadcast.setKey("abcd", for: own.id)
        for _ in 0..<2 {
            broadcast.begin(with: engine)
            #expect(broadcast.state(own.id) == .connecting)
            broadcast.end()
            while broadcast.state(own.id) != .off { try await Task.sleep(for: .milliseconds(5)) }
            #expect(!broadcast.isOnAir)
        }
        broadcast.begin(with: engine)
        while !broadcast.askedForKey.contains(own.id) { try await Task.sleep(for: .milliseconds(20)) }
        await broadcast.end(within: .seconds(5))
        #expect(broadcast.askedForKey.isEmpty && broadcast.state(own.id) == .off)
    }

    /// Ended and begun again while macOS asks: the answer is for both, and it is
    /// not asked a second time.
    @Test(.timeLimit(.minutes(1))) func macOSIsAskedOnceForAKey() async throws {
        let answered = DispatchSemaphore(value: 0), drawer = Drawer(), id = UUID()
        defer { for _ in 0..<3 { answered.signal() } }
        _ = drawer.write("abcd", id)
        let keys = StreamKeys(read: { id in answered.wait(); return drawer.read(id) }, write: { drawer.write($0, $1) }, isThere: { _ in true })
        let first = Task { await keys.wanted(id) }
        for _ in 0..<5 { await Task.yield() }
        first.cancel()
        #expect(await first.value == nil)
        let second = Task { await keys.wanted(id) }, third = Task { await keys.wanted(id) }
        for _ in 0..<5 { await Task.yield() }
        answered.signal()
        #expect(await second.value == "abcd")
        #expect(await third.value == "abcd")
        #expect(drawer.reads == 1)
        // The next time it is asked anew.
        answered.signal()
        #expect(await keys.wanted(id) == "abcd")
        #expect(drawer.reads == 2)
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
        // macOS may ask the person about every key that is read, and the start of
        // the app waited for the answer without a window.
        #expect(drawer.reads == 0)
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
        mixer.masterSetting.keepsLoudness = false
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
        return StreamPainter(.wide, small, pm, StreamEngine())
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

    /// The stream began with the background alone when a page of a file stood
    /// there already: it has no words, and in place of an empty picture came the
    /// one drawn before.
    @Test func whatStandsThereAlreadyIsInTheFirstPicture() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        var box = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let pdf = try #require(CGContext(file as CFURL, mediaBox: &box, nil))
        pdf.beginPDFPage(nil)
        pdf.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        pdf.fill(box)
        pdf.endPDFPage()
        pdf.closePDF()
        defer { try? FileManager.default.removeItem(at: file) }

        let pm = makeTestManager(), engine = StreamEngine()
        #expect(pm.showDocument(url: file, page: 0))
        pm.screens.addStream(.wide)
        let painter = StreamPainter(.wide, small, pm, engine), pieces = painter.paint().pieces
        #expect(pieces.contains { $0.id.hasPrefix("slide") })
        #expect(pixel(pieces, 160, 90)[0] > 220, "\(pieces.map { piece in "\(piece.id.prefix(40)) \(pixel([piece], 160, 90)) \(piece.frame) \(piece.opacity)" })")

        // And as the app begins it: a painter that starts beside a clock that
        // runs already.
        engine.run([.wide: small])
        let other = StreamPainter(.wide, small, pm, engine)
        other.start()
        defer { other.stop(); engine.run([:]) }
        var light = 0
        for _ in 0..<40 where light < 200 {
            try await Task.sleep(for: .milliseconds(50))
            guard let picture = engine.picture(.wide) else { continue }
            CVPixelBufferLockBaseAddress(picture, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
            let row = CVPixelBufferGetBytesPerRowOfPlane(picture, 0)
            light = Int(CVPixelBufferGetBaseAddressOfPlane(picture, 0)!.load(fromByteOffset: 90 * row + 160, as: UInt8.self))
        }
        #expect(light > 200)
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

    /// The words that everybody saw already faded into themselves.
    @Test func anEditOfAnotherPartLeavesThePictureAsItIs() throws {
        let pm = makeTestManager(), painter = try painter(pm), container = try memoryContainer(), context = container.mainContext
        let song = SongFactory.create(title: "Mare ești Tu", context: context), version = try #require(song.activeVersion)
        version.sortedSections.first?.lines = [SongLine(text: "întâi")]
        let chorus = version.addSection(.chorus)
        chorus.lines = [SongLine(text: "cor")]
        pm.show(try #require(SongSlideCache.slides(for: song, version: version).first), of: song, version: version)
        let first = painter.paint().pieces.map(\.id)
        #expect(!first.isEmpty)
        for change in [{ chorus.lines = [SongLine(text: "cor nou")] }, { version.addSection(.bridge).lines = [SongLine(text: "pod")] }] {
            change()
            song.modifiedDate = song.modifiedDate.addingTimeInterval(5)
            pm.refreshLiveSong(song)
            #expect(!pm.isOutOfDate)
            #expect(painter.paint().pieces.map(\.id) == first)
        }

        // The number of the slide, as a layer: it comes, and the words stay.
        let wide = try #require(pm.screens.stream(.wide))
        var box = pm.addCustomTextBox(in: "song")
        box.sourceRaw = "slideNumber"
        pm.updateCustomTextBox(box, in: "song")
        let number = pm.layers.add(try #require(pm.layer(from: .custom(box.id), in: "song")))
        pm.removeCustomTextBox(id: box.id, in: "song")
        pm.updateScreen()
        let before = painter.paint().pieces.map(\.id)
        pm.layers.set(number.id, true, on: wide.id)
        let numbered = painter.paint()
        #expect(numbered.pieces.count == before.count + 1)
        #expect(numbered.pieces.map(\.id).filter { !$0.hasPrefix("layer") } == before)
        #expect(numbered.length == 0.3)

        version.sortedSections.first?.lines = [SongLine(text: "întâi, corectat")]
        song.modifiedDate = song.modifiedDate.addingTimeInterval(5)
        pm.refreshLiveSong(song)
        pm.updateScreen()
        #expect(painter.paint().pieces.map(\.id) != first)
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

    /// Page, chat, output: who gives way when the window is not wide.
    @Test func theChatStandsBesideTheOutput() {
        func room(_ inside: CGFloat, output: Bool = true, chat: Bool = true, wanted: CGFloat = 320) -> RightSide.Room { .init(inside: inside, output: 372, chat: wanted, hasOutput: output, hasChat: chat) }
        let wide = room(1400)
        #expect(wide.output == 372 && wide.chat == 320)
        // The window as it comes: both, and the page keeps its least.
        let usual = room(1200)
        #expect(usual.output == 372 && usual.chat == 308)
        // Not all three: the output is the bar at the foot.
        let narrow = room(1100)
        #expect(narrow.output == 0 && narrow.chat == 320)
        #expect(room(1100, chat: false).output == 372 && room(1100, chat: false).chat == 0)
        #expect(room(1200, output: false).output == 0 && room(1200, output: false).chat == 320)
        // However wide the chat was made, the buttons under the page have their
        // room. A window is at least 1100 wide.
        for inside in stride(from: 1040.0, through: 2000, by: 7) {
            for (output, wanted) in [(true, 320.0), (true, 480), (false, 320), (false, 480)] {
                let room = room(inside, output: output, wanted: wanted)
                #expect(inside - room.output - room.chat >= (room.output == 0 ? RightSide.Room.bar : RightSide.Room.page) && room.chat >= RightSide.Room.chat && (room.output == 0 || room.output >= Column.outputNarrow), "\(inside) \(output) \(wanted)")
            }
        }
        #expect(RightSide.Room(inside: 1100, output: 0, chat: 480, hasOutput: false, hasChat: true, hasBar: false).chat == 480)
    }

    /// What decides over the layout is the width a view is given. By the width its
    /// content takes, page, chat and output changed places without an end.
    @Test func aRowThatIsTooWideSaysTheWidthItWasGiven() {
        var given: [CGFloat] = []
        let view = NSHostingView(rootView: Color.clear.frame(width: 900, height: 20).onWidthGiven { given.append($0) }.frame(width: 500))
        view.frame = CGRect(x: 0, y: 0, width: 500, height: 40)
        view.layoutSubtreeIfNeeded()
        view.display()
        #expect(given == [500])
    }

    /// The pages are drawn, not only their logic: with nothing set up, and with
    /// everything.
    @Test func thePagesOfTheStudioAreDrawn() throws {
        let context = try memoryContainer().mainContext, cues = makeCues(context), pm = cues.pm, drawer = Drawer()
        let studio = StreamStudio(pm: pm, video: cues.video, audio: cues.audio, defaults: makeTestDefaults(), keys: drawer.all, folder: try libraryFolder("places"))
        // Each width has its own order of the parts.
        func draw(_ page: some View) {
            for width in [620.0, 1000, 1500] {
                let view = NSHostingView(rootView: page.environment(pm).environment(cues).environment(studio).environment(AppState())
                    .environment(LibraryManager()).environment(cues.video).environment(cues.audio).environment(SearchIndex()).environment(LiveDesk()).frame(width: width, height: 800))
                view.frame = CGRect(x: 0, y: 0, width: width, height: 800)
                view.layoutSubtreeIfNeeded()
                view.display()
            }
        }
        draw(LivePage())
        draw(CamerasPage())
        let youtube = studio.broadcast.add(.youtube)
        _ = studio.broadcast.add(.instagram)
        studio.broadcast.setKey("k", for: youtube.id)
        _ = pm.scenes.add(.cameraWithWords, camera)
        _ = pm.scenes.add(.slides, nil)
        studio.sound.add(CaptureDevice(id: "desk", name: "Mixing desk"))
        pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
        #expect(studio.accounts.set(LivePass(client: "c", access: "a", login: "biserica", user: "1"), for: .twitch))
        studio.chat.take(.messages([ChatMessage(id: "twitch 1", platform: .twitch, author: "Ana", text: "Amin")]), from: .twitch)
        #expect(studio.cameras.add(StudioCamera(name: "Laptop")))
        studio.chosenCamera = studio.cameras.cameras[0].id
        draw(LivePage())
        draw(LiveWindow())
        draw(LiveSide(width: 340))
        draw(LiveSettings())
        draw(DestinationEditor(youtube))
        // Every line of the sound, and every part of an input.
        for line in ["", "mix"] + studio.sound.inputs.map(\.id.uuidString) {
            UserDefaults.standard.set(line, forKey: "soundLine")
            for part in ["tones", "peaks", "source"] {
                UserDefaults.standard.set(part, forKey: "soundPart")
                draw(SoundPage())
            }
        }
        for key in ["soundLine", "soundPart"] { UserDefaults.standard.removeObject(forKey: key) }
        draw(CamerasPage())
        draw(CameraEditor(camera: studio.cameras.cameras[0]))
        // Every line of the column, and the column beside every page.
        for part in ["", "sound", "screens", "layers", "look", "slides"] {
            UserDefaults.standard.set(part, forKey: "openDockPart")
            for page in [AppState.SidebarItem.songs, .bible, .media, .stream] { draw(OutputColumn(page: page, width: 340, isLow: false)) }
        }
        UserDefaults.standard.removeObject(forKey: "openDockPart")
        for page in [AppState.SidebarItem.songs, .stream, .screens, .sound] { draw(OutputBar(page: page)) }
        draw(MenuBarPanel())
        let pointer = PicturePointer()
        pointer.isOver = true
        for id in pm.screens.pictures { draw(PictureInWindow(id: id, pointer: pointer)) }
    }

    /// The second line found no picture: when the first had begun, every shape
    /// that nobody was sent yet had been put away.
    @Test func aWideAndAnUprightPictureGoOutTogether() async throws {
        let drawer = Drawer()
        let studio = StreamStudio(pm: makeTestManager(), video: VideoPlayerService(), audio: AudioPlayerManager(), defaults: makeTestDefaults(), keys: drawer.all, folder: try libraryFolder("places"))
        for shape in StreamShape.allCases {
            let new = studio.broadcast.add(.own)
            // Nobody answers there: it is tried again and again.
            studio.broadcast.change(new.id) { ($0.address, $0.shape) = ("rtmp://127.0.0.1:9/live", shape) }
            studio.broadcast.setKey("a", for: new.id)
        }
        studio.goLive()
        let engine = try #require(studio.engine)
        #expect(studio.broadcast.shapesOnAir == [.wide, .tall])
        #expect(Set(studio.formats.keys) == [.wide, .tall])
        for shape in StreamShape.allCases {
            var isPicture = false
            for await packet in try engine.packets(shape) {
                if case .picture = packet { isPicture = true; break }
            }
            #expect(isPicture)
        }
        studio.broadcast.end()
        while studio.broadcast.destinations.contains(where: { studio.broadcast.state($0.id).isTrying }) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(studio.formats.isEmpty, "what nobody takes is not drawn")
    }

    /// Quitting waits for the platforms, but not for one that does not answer.
    @Test func quittingEndsTheLinesFirst() async throws {
        let drawer = Drawer()
        let studio = StreamStudio(pm: makeTestManager(), video: VideoPlayerService(), audio: AudioPlayerManager(), defaults: makeTestDefaults(), keys: drawer.all, folder: try libraryFolder("places"))
        #expect(!studio.isWorking)
        let new = studio.broadcast.add(.own)
        studio.broadcast.change(new.id) { $0.address = "rtmp://127.0.0.1:9/live" }
        studio.broadcast.setKey("a", for: new.id)
        studio.goLive()
        #expect(studio.isWorking)
        let begin = ContinuousClock.now
        await studio.close()
        #expect(!studio.isWorking)
        // Three seconds in the app. macOS itself gives a line up after 75.
        #expect(ContinuousClock.now - begin < .seconds(40))
    }

    @Test func quittingWaitsForWhatIsBeingWritten() async {
        await RunningExports.finished()
        let one = RunningExports.begin(), other = RunningExports.begin()
        var isDone = false
        let waiting = Task { await RunningExports.finished(); isDone = true }
        one()
        one()
        await Task.yield()
        #expect(!isDone, "said twice, it counts once")
        other()
        await waiting.value
        #expect(isDone)
    }

    /// ⌘Q ended it in the middle, and the folder looked like a whole export.
    @Test func quittingWaitsForAJobOfTheLibrary() async throws {
        await RunningExports.finished()
        let container = try memoryContainer(), folder = FileManager.default.temporaryDirectory.appending(path: "export-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for title in ["Întâi", "Apoi"] { container.mainContext.insert(Song(title: title)) }
        try container.mainContext.save()
        let tasks = LibraryTaskRunner(container: container)
        #expect(LibraryTaskRunner.ofApp === tasks)
        #expect(tasks.mayQuit(), "nothing runs: nothing is asked")
        #expect(tasks.exportSongs(collections: nil, to: folder))
        #expect(!RunningExports.isEmpty)
        await RunningExports.finished()
        #expect(!tasks.isBusy)
        #expect(tasks.lastNote.contains("2"))
    }

    /// A second of a slide into a file, with the engine as it runs in the app.
    @Test func aRecordingIsAFilmOfThePicture() async throws {
        let pm = makeTestManager(), engine = StreamEngine()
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

// MARK: - A drawing that does not end

/// The graphics chip is made to wait for something that does not come, as it was
/// seen to do when a film began again.
private final class StandingFilter: CIImageProcessorKernel {
    nonisolated(unsafe) static var never: (any MTLEvent)?
    override class func process(with inputs: [any CIImageProcessorInput]?, arguments: [String: Any]?, output: any CIImageProcessorOutput) throws {
        guard let commands = output.metalCommandBuffer else { return }
        if never == nil { never = commands.device.makeSharedEvent() }
        if let never { commands.encodeWaitForEvent(never, value: 1) }
    }
}

private final class StandingFilm: PictureSource, @unchecked Sendable {
    private let lock = NSLock()
    private var stands = false, forgotten = 0
    var timesForgotten: Int { lock.withLock { forgotten } }
    func stand() { lock.withLock { stands = true } }
    func forget() { lock.withLock { (stands, forgotten) = (false, forgotten + 1) } }
    func picture() -> CIImage? {
        let whole = CGRect(x: 0, y: 0, width: 320, height: 180), plain = CIImage(color: .green).cropped(to: whole)
        return lock.withLock { stands } ? (try? StandingFilter.apply(withExtent: whole, inputs: [plain], arguments: nil)) ?? plain : plain
    }
}

@Suite(.serialized) struct StandingStreamTests {
    @Test func theStreamGoesOnWhenADrawingDoesNotEnd() async throws {
        let engine = StreamEngine(), film = StandingFilm()
        engine.run([.wide: PictureFormat(width: 320, height: 180, rate: 30, bits: 400_000)])
        engine.show([PicturePiece(id: "film", content: .moving(film))], as: .wide, over: 0)
        let stream = try engine.packets(.wide)
        let times = Task {
            var times: [Double] = []
            for await packet in stream { if case .picture = packet { times.append(packet.time) } }
            return times
        }
        try await Task.sleep(for: .seconds(1))
        film.stand()
        try await Task.sleep(for: .seconds(4))
        engine.run([:])
        times.cancel()
        let all = await times.value, gaps = zip(all, all.dropFirst()).map { $1 - $0 }
        #expect(film.timesForgotten >= 1)
        #expect(all == all.sorted(), "the time does not go back")
        let longest = try #require(gaps.max())
        #expect(longest > 1.5, "the drawing stood")
        // macOS gives such a drawing up by itself after five seconds.
        #expect(longest < 4.5, "and did not hold the others up for longer")
        #expect((all.last ?? 0) - (all.first ?? 0) > 3.4)
    }

    /// Its pictures are read by another output then, and a paused film gives an
    /// output no new ones by itself.
    @MainActor
    @Test func aPausedFilmIsSeenAgainAfterItsPicturesWereDropped() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        try await writeFilm(to: file)
        let player = AVPlayer(url: file), picture = try #require(VideoPicture(player))
        player.pause()
        await player.seek(to: CMTime(value: 10, timescale: 30), toleranceBefore: .zero, toleranceAfter: .zero)
        #expect(await isSeen(picture))
        picture.forget()
        #expect(await isSeen(picture))
    }

    @MainActor
    private func isSeen(_ picture: VideoPicture) async -> Bool {
        for _ in 0..<100 {
            if picture.buffer() != nil { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
