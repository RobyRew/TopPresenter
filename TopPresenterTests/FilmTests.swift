//
//  FilmTests.swift
//  TopPresenterTests
//

import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import TopPresenter

@MainActor
@Suite(.serialized)
struct FilmTests {
    /// `sounds`: their lengths, each in a track of its own.
    private func film(turn: CGAffineTransform = .identity, sounds: [Double] = [], _ use: (URL) async throws -> Void) async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(sounds.isEmpty ? "mp4" : "mov")")
        defer { try? FileManager.default.removeItem(at: file) }
        try await writeFilm(to: file, turn: turn, sounds: sounds)
        try await use(file)
    }

    /// Every round had a black end, as long as the sound went on after the picture.
    @Test func aLongerSoundKeepsTheLastPicture() async throws {
        try await film(sounds: [1.5]) { file in
            let heard = await FilmRounds.of(file)
            #expect(heard.count > 1)
            #expect(abs(heard.length.seconds - 1.5) < 0.05)
            let track = try #require(await heard.asset.loadTracks(withMediaType: .video).first), pieces = try await track.load(.segments)
            #expect(!pieces.isEmpty && !pieces.contains(where: \.isEmpty))
            let silent = await FilmRounds.of(file, sound: false)
            #expect(silent.count > 1)
            #expect(abs(silent.length.seconds - 1) < 0.05, "what plays without its sound is as long as its picture")
        }
    }

    /// The speech on one track and the music on another: only the first was heard.
    @Test func allSoundsOfAFilmArePlayed() async throws {
        try await film(turn: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 180, ty: 0), sounds: [1, 1]) { file in
            let rounds = await FilmRounds.of(file)
            #expect(rounds.count == 1)
            #expect(rounds.turn != nil, "and it is upright all the same")
            #expect(await FilmRounds.of(file, sound: false).count > 1)
            let mixer = SoundMixer(rate: 44_100), item = rounds.item()
            await SoundTap.attach(to: item, mixer, as: UUID(), from: 1)
            #expect(item.audioMix?.inputParameters.count == 2)
        }
    }

    private func wait(_ seconds: Double = 8, until isTrue: () -> Bool) async -> Bool {
        let end = Date.now.addingTimeInterval(seconds)
        while !isTrue(), Date.now < end { try? await Task.sleep(for: .milliseconds(10)) }
        return isTrue()
    }

    @Test func playedOnceItStandsAtItsEndAndBeginsAnew() async throws {
        try await film { file in
            let player = FilmPlayer(file, repeats: false)
            var ends = 0
            player.ended = { ends += 1 }
            player.play()
            await player.loaded()
            #expect(abs(player.length - 1) < 0.05)
            #expect(await wait { player.hasEnded })
            #expect(player.place == player.length)
            #expect(player.player.rate == 0)
            player.play()
            #expect(!player.hasEnded)
            #expect(await wait { player.place > 0.1 && player.place < 0.9 })
            #expect(await wait { ends == 2 })
        }
    }

    /// Told while it plays, in both directions.
    @Test func itCanBeToldToRepeatAndToEnd() async throws {
        try await film { file in
            let player = FilmPlayer(file, repeats: false)
            player.play()
            #expect(await wait { player.place > 0.2 })
            player.repeats = true
            #expect(await wait { player.player.currentTime().seconds > 2.3 }, "it goes on after its end")
            #expect(!player.hasEnded)
            #expect(player.place < 1)
            player.repeats = false
            #expect(await wait { player.hasEnded })
            #expect(player.player.rate == 0)
            // In the last picture of a round, not in the first of the next.
            let stands = player.player.currentTime().seconds.truncatingRemainder(dividingBy: player.length)
            #expect(stands > 0.9)
        }
    }

    @Test func aPlaceIsSoughtInTheRoundItIsIn() async throws {
        try await film { file in
            let player = FilmPlayer(file, repeats: true)
            player.play()
            #expect(await wait { player.player.currentTime().seconds > 1.2 })
            player.player.pause()
            player.seek(to: 0.5)
            #expect(await wait { abs(player.place - 0.5) < 0.02 })
            #expect(player.player.currentTime().seconds > 1)
            player.seek(to: 7)
            #expect(await wait { player.place > 0.9 })
        }
    }

    /// Held upright, a telephone stores the picture on its side and says so. In
    /// the hall it stood upright, on the stream and in the small pictures it lay.
    @Test func aFilmOfATelephoneIsUpright() async throws {
        try await film(turn: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 180, ty: 0)) { file in
            let rounds = await FilmRounds.of(file)
            #expect(rounds.turn?.renderSize == CGSize(width: 180, height: 320))
            let player = FilmPlayer(file, repeats: true)
            await player.loaded()
            let picture = try #require(VideoPicture(player.player))
            player.play()
            #expect(await wait { picture.buffer() != nil })
            let buffer = try #require(picture.buffer())
            #expect(CVPixelBufferGetWidth(buffer) == 180)
            #expect(CVPixelBufferGetHeight(buffer) == 320)
        }
        try await film { file in
            let rounds = await FilmRounds.of(file)
            #expect(rounds.isPlayable)
            #expect(rounds.turn == nil, "one that lies as it is seen is given as it is")
        }
    }

    /// One in the Room and one in the foyer, both drawn in the app.
    @Test func twoFilmsAreMirroredAtOnce() async throws {
        try await film { file in
            let one = FilmPlayer(file, repeats: true), two = FilmPlayer(file, repeats: true)
            one.play()
            two.play()
            #expect(await wait { VideoPictures.shared.picture(of: one.player) != nil })
            #expect(await wait { VideoPictures.shared.picture(of: two.player) != nil })
            #expect(VideoPictures.shared.picture(of: one.player) != nil)
        }
    }

    private func item(_ file: URL, in context: ModelContext) -> MediaItem {
        let item = MediaItem(name: "Film.mp4", filePath: file.path, mediaType: MediaKind.video.rawValue)
        context.insert(item)
        return item
    }

    /// The film is there a moment after its player: the stream had drawn its
    /// picture without it by then, and drew no other until the next slide.
    @Test func aFilmShownDuringAStreamIsSeenThere() async throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), pm = cues.pm, engine = try StreamEngine()
        try await film { file in
            let film = item(file, in: context)
            pm.videoService = cues.video
            pm.videoLoopsByDefault = true
            pm.screens.addStream(.wide)
            pm.presentCustomSlide(title: "", content: "Slavă", context: nil)
            let format = PictureFormat(width: 320, height: 180, rate: 30, bits: 500_000)
            engine.run([.wide: format])
            let painter = StreamPainter(.wide, format, pm, engine)
            painter.start()
            defer {
                painter.stop()
                engine.run([:])
                cues.video.stop()
            }
            #expect(await wait { engine.picture(.wide) != nil })
            #expect(cues.show(.media(film.id, page: 0)))
            var seen: Set<UInt8> = []
            #expect(await wait {
                guard let picture = engine.picture(.wide) else { return false }
                CVPixelBufferLockBaseAddress(picture, .readOnly)
                defer { CVPixelBufferUnlockBaseAddress(picture, .readOnly) }
                seen.insert(CVPixelBufferGetBaseAddressOfPlane(picture, 0)!.load(fromByteOffset: 90 * CVPixelBufferGetBytesPerRowOfPlane(picture, 0) + 160, as: UInt8.self))
                return seen.count > 5
            }, "it gets brighter with every picture")
        }
    }

    /// On a screen that goes on by itself it is repeated, by hand it is shown
    /// once, and "Next slide here" shows it again.
    @Test func aFilmAloneOnAScreen() async throws {
        let context = ModelContext(try memoryContainer()), cues = makeCues(context), screens = cues.pm.screens
        try await film { file in
            let film = item(file, in: context), foyer = screens.add(.foyer)
            screens.change(foyer.id) { $0.pace = 1 }
            cues.show(.media(film.id, page: 0), on: foyer.id)
            let player = try #require(screens.shown(on: foyer)?.player)
            #expect(await wait { player.currentTime().seconds > 2.2 })
            #expect(screens.shown(on: foyer)?.player === player, "it is not loaded anew for every round")
            screens.change(foyer.id) { $0.pace = 0 }
            #expect(await wait { player.rate == 0 })
            screens.turn(foyer.id)
            #expect(player.rate == 1)
            #expect(await wait { player.rate == 0 })
            screens.link(foyer.id)
        }
    }

    @Test func fromItsEndItBeginsAnew() async throws {
        try await film { file in
            let player = FilmPlayer(file, repeats: false)
            await player.loaded()
            player.seek(to: player.length)
            #expect(await wait { player.place > 0.9 })
            player.play()
            #expect(await wait { player.place > 0.1 && player.place < 0.8 })
        }
    }

    /// It stays what it was: played once, and an answer instead of waiting.
    @Test func whatIsNoFilmHasNoLength() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        try Data("no film".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let rounds = await FilmRounds.of(file)
        #expect(rounds.count == 1)
        #expect(!rounds.isPlayable)
        #expect(rounds.place(of: CMTime(value: 3, timescale: 1)) == 3)
        let player = FilmPlayer(file, repeats: true)
        player.play()
        await player.loaded()
        #expect(player.length == 0)
    }
}
