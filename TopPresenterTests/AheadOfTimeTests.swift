//
//  AheadOfTimeTests.swift
//  TopPresenterTests
//
//  Files are read before they are asked for: a view does not wait for them, and
//  a key is answered right all the same.
//

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Observation
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import TopPresenter

@MainActor
@Suite("Ahead of time — documents, photos and what a page asks the library", .serialized)
struct AheadOfTimeTests {
    private func pdf(_ pages: Int, at url: URL? = nil) throws -> URL {
        let url = url ?? FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 150)
        let pdf = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<pages { pdf.beginPDFPage(nil); pdf.endPDFPage() }
        pdf.closePDF()
        return url
    }

    private func photo(_ width: Int, _ height: Int, shade: CGFloat = 1) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        try write(width, height, shade, to: url)
        return url
    }

    private func write(_ width: Int, _ height: Int, _ shade: CGFloat, to url: URL) throws {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: shade, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage()), file = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(file, image, nil)
        #expect(CGImageDestinationFinalize(file))
    }

    private func until(_ isTrue: () -> Bool) async throws {
        for _ in 0..<400 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) }
    }

    /// A page that counts the slides of a file is told when it was read.
    @Test func aViewDoesNotWaitForAFile() async throws {
        let container = try memoryContainer(), context = container.mainContext, file = try pdf(3)
        defer { try? FileManager.default.removeItem(at: file) }
        let media = MediaItem(name: "Anunțuri", filePath: file.path, mediaType: MediaKind.document.rawValue), runner = SessionRunner()
        context.insert(media)
        var isTold = false
        let first = withObservationTracking { runner.pageCount(of: media) } onChange: { MainActor.assumeIsolated { isTold = true } }
        #expect(first == 1)
        try await until { isTold }
        #expect(isTold)
        try await until { runner.pageCount(of: media) == 3 }
        #expect(runner.pageCount(of: media) == 3)
    }

    /// Back into a file that nobody has read yet: its last page, not its first.
    @Test func aKeyFindsTheRightPageOfAFileThatWasNotRead() throws {
        let container = try memoryContainer(), context = container.mainContext, file = try pdf(4)
        defer { try? FileManager.default.removeItem(at: file) }
        let media = MediaItem(name: "Studiu", filePath: file.path, mediaType: MediaKind.document.rawValue)
        context.insert(media)
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        _ = try #require(SessionService.append(.media(media), to: schedule, context: context))
        let text = try #require(SessionService.append(.text(title: "Bun venit", content: "Pace", subtitle: "", slide: nil), to: schedule, context: context))
        let cues = makeCues(context)
        #expect(cues.show(.service(schedule.id, .init(item: text.id, slide: 0))))
        #expect(DocumentPages.known(file) == nil)
        cues.showPreceding()
        #expect(cues.pm.liveDocument?.page == 3)
        cues.showNext()
        #expect(cues.pm.liveContent.mainText == "Pace")
    }

    /// Written again, a file is what it was until it is read again.
    @Test func aFileWrittenAgainIsReadAgain() async throws {
        let file = try pdf(2)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(DocumentPages.contents(of: file).pageCount == 2)
        #expect(DocumentPages.known(file)?.isCurrent == true)
        _ = try pdf(5, at: file)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: file.path)
        let known = try #require(DocumentPages.known(file))
        #expect(known.contents.pageCount == 2)
        #expect(!known.isCurrent)
        #expect(DocumentPages.contents(of: file).pageCount == 5)
    }

    /// "Slide before here" on a screen of its own, and a slide that is chosen
    /// while the file on the screen has pages nobody has counted yet.
    @Test func aClickCountsThePagesOfAFileToo() throws {
        let container = try memoryContainer(), context = container.mainContext, file = try pdf(4)
        defer { try? FileManager.default.removeItem(at: file) }
        let media = MediaItem(name: "Studiu", filePath: file.path, mediaType: MediaKind.document.rawValue)
        context.insert(media)
        let schedule = ServiceSchedule(name: "Duminică")
        context.insert(schedule)
        let pages = try #require(SessionService.append(.media(media), to: schedule, context: context))
        let text = try #require(SessionService.append(.text(title: "Bun venit", content: "Pace", subtitle: "", slide: nil), to: schedule, context: context))
        let cues = makeCues(context), after = CueSource.service(schedule.id, .init(item: text.id, slide: 0))
        #expect(DocumentPages.known(file) == nil)
        #expect(cues.pm.screens.following?(after, -1, [], true)?.source == .service(schedule.id, .init(item: pages.id, slide: 3)))
        // The last page is on the screen, and the file is exported again with more.
        #expect(cues.show(.service(schedule.id, .init(item: pages.id, slide: 3))))
        _ = try pdf(6, at: file)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: file.path)
        cues.choose(after)
        #expect(cues.runner.answering { cues.next } == after)
    }

    /// Passed by with the arrows: Show would wait for it.
    @Test func aPageNobodyWantsAnyMoreIsNotDrawn() throws {
        let file = try pdf(2)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(DocumentPages.picture(url: file, page: 1, isWanted: { false }) == nil)
        #expect(DocumentPages.picture(url: file, page: 1) != nil)
        // It is there: nothing has to be drawn for it.
        #expect(DocumentPages.picture(url: file, page: 1, isWanted: { false }) != nil)
    }

    /// The pictures of cards stay after their page was closed: a sum of them, and
    /// the one looked at last is among them.
    @Test func thePicturesOfCardsHaveALimit() async throws {
        // 6.5 MB each: 38 of them fit.
        let pictures = PagePictures.shared, files = try (0..<48).map { try photo(1280, 1280, shade: CGFloat($0) / 48) }
        defer { for file in files { try? FileManager.default.removeItem(at: file) } }
        // All at once, as a wall does: each is told when its own is there, also
        // those that wait while the first ones fill the place.
        var told: Set<URL> = []
        for file in files {
            withObservationTracking { _ = pictures.picture(ofFile: file) } onChange: { MainActor.assumeIsolated { _ = told.insert(file) } }
        }
        try await until { told.count == files.count }
        #expect(told.count == files.count)
        #expect(pictures.bytes <= PagePictures.mostBytes)
        #expect(pictures.bytes > PagePictures.mostBytes / 2)
    }

    @Test func aPhotoIsNoLargerThanTheOutputNeeds() async throws {
        let large = try photo(8000, 1000), small = try photo(300, 200)
        defer { for file in [large, small] { try? FileManager.default.removeItem(at: file) } }
        #expect(!Photos.isPrepared(large))
        await Photos.prepared(large)
        #expect(Photos.isPrepared(large))
        let shown = try #require(Photos.picture(at: large)?.representations.first), whole = try #require(Photos.picture(at: small)?.representations.first)
        #expect(shown.pixelsWide == Photos.maxPixels)
        #expect(abs(shown.pixelsHigh - Photos.maxPixels / 8) <= 1)
        #expect("\(whole.pixelsWide)×\(whole.pixelsHigh)" == "300×200")
        #expect(Photos.picture(at: URL(filePath: "/tmp/not there.jpg")) == nil)
    }

    /// By the same URL, as the library keeps it: read away from the main thread,
    /// its date stayed in it.
    @Test func aPhotoWrittenAgainIsAnotherOne() async throws {
        let file = try photo(300, 200)
        defer { try? FileManager.default.removeItem(at: file) }
        await Photos.prepared(file)
        try write(500, 200, 0.5, to: file)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: file.path)
        #expect(Photos.picture(at: file)?.representations.first?.pixelsWide == 500)
    }

    /// Chosen, and read before anybody presses Show.
    @Test func whatComesNextIsReadAtOnce() async throws {
        let container = try memoryContainer(), context = container.mainContext, file = try photo(300, 200)
        defer { try? FileManager.default.removeItem(at: file) }
        let media = MediaItem(name: "Afiș", filePath: file.path, mediaType: MediaKind.image.rawValue)
        context.insert(media)
        try context.save()
        let cues = makeCues(context)
        cues.startWatching()
        #expect(!Photos.isPrepared(file))
        cues.choose(.media(media.id, page: 0))
        try await until { Photos.isPrepared(file) }
        #expect(Photos.isPrepared(file))
        #expect(cues.pm.liveContent.isLive == false)
    }

    /// A library of an earlier version gets the indexes too, and the questions
    /// of the page of presentations use them.
    @Test func theSlidesOfAPresentationAreFoundByAnIndex() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        defer { for end in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + end) } }
        let container = try ModelContainer(for: Schema(versionedSchema: SchemaV2.self), configurations: ModelConfiguration(schema: Schema(versionedSchema: SchemaV2.self), url: url))
        let context = ModelContext(container), deck = UUID()
        for order in 0..<3 {
            let slide = PresentationSlide(title: "\(order)", order: order)
            slide.deckID = deck
            context.insert(slide)
        }
        try context.save()
        let store = try SQLiteDatabase(url: url, readOnly: false)
        func indexes() throws -> [String] {
            var names: [String] = []
            try store.each("select name from sqlite_master where type = 'index' and tbl_name = 'ZPRESENTATIONSLIDE' and name like '%SwiftDataIndex%' order by name") { names.append($0.string(0)) }
            return names
        }
        let own = try indexes()
        #expect(own.count == 2)
        for name in own { try store.execute("drop index \(name)") }
        for _ in 0..<2 { SlideDecks.addIndexes(to: url) }
        #expect(try indexes() == own)
        #expect(SlideDecks.count(of: deck, in: context) == 3)
        #expect(SlideDecks.count(of: UUID(), in: context) == 0)
    }

    @Test func songsForASlideAreFoundByTheirTitleFirst() async throws {
        let container = try memoryContainer(), context = container.mainContext
        for title in ["Vino la Isus", "Isus e viu", "Ce mare ești", "Isus Domnul"] {
            let song = SongFactory.create(title: title, context: context)
            if title == "Ce mare ești" { song.author = "Isus Popa" }
            song.rebuildFlattenedCache(in: context)
        }
        try context.save()
        let index = SearchIndex()
        index.configure(container: container)
        await index.rebuildNow()
        #expect(await index.searchSongs("isus").map(\.title) == ["Isus Domnul", "Isus e viu", "Vino la Isus", "Ce mare ești"])
        #expect(await index.searchSongs("isus", limit: 1).map(\.title) == ["Isus Domnul"])
        #expect(await index.searchSongs("isus", limit: 3).map(\.title) == ["Isus Domnul", "Isus e viu", "Vino la Isus"])
        #expect(await index.searchSongs("nimic").isEmpty)
    }

    /// The button is grey, and a second click begins nothing, until the files
    /// are there.
    @Test func aRecordingBeginsOnce() async throws {
        let broadcast = Broadcast(defaults: makeTestDefaults()), engine = StreamEngine(), folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        engine.run([.wide: PictureFormat(width: 320, height: 180, rate: 10, bits: 400_000)])
        async let first: Void = broadcast.record([.wide], into: folder, named: "Unu", with: engine)
        async let second: Void = broadcast.record([.wide], into: folder, named: "Doi", with: engine)
        _ = await (first, second)
        #expect(broadcast.isRecording)
        #expect(broadcast.beginning.isEmpty)
        #expect(broadcast.recordings.count == 1)
        // Ended before its first picture there is no file, and that is said.
        func files() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }
        try await until { !files().isEmpty }
        await broadcast.endRecording(with: engine)
        engine.run([:])
        #expect(broadcast.recordingFault == nil)
        #expect(files() == broadcast.recordings.values.map(\.lastPathComponent))
        // A shape that is not drawn cannot be recorded, and that is said.
        await broadcast.record([.tall], into: folder, named: "Trei", with: engine)
        #expect(!broadcast.isRecording)
        #expect(broadcast.beginning.isEmpty)
        let reason = try #require(broadcast.recordingFault)
        // Nor are both then, and what is said is why, not that the other file is
        // empty.
        engine.run([.wide: PictureFormat(width: 320, height: 180, rate: 10, bits: 400_000)])
        await broadcast.record([.wide, .tall], into: folder, named: "Patru", with: engine)
        engine.run([:])
        #expect(!broadcast.isRecording)
        #expect(broadcast.recordingFault == reason)
    }
}
