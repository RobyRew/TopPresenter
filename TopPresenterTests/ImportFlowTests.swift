//
//  ImportFlowTests.swift
//  TopPresenterTests
//
//  From a folder to the library: scanning, catalogue, duplicates, plan.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import CoreData
import SwiftUI
import SwiftData
@testable import TopPresenter

// MARK: - What the folder walk can see
//
// Three defects, all in `expandToImportableFiles`, all invisible to the
// operator: the drop simply does nothing and nothing says why.

@MainActor struct ImportScannerTests {

    private func makeTree(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("scan-\(UUID().uuidString)")
        for (relativePath, contents) in files {
            let url = root.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
        }
        return root
    }

    private static let openSongXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <song><title>Mare ești Tu</title><author>Anon</author>
        <lyrics>[V1]
        Mare ești Tu</lyrics></song>
        """

    /// Dropping a folder of photos imports nothing. The filter is Bible/Song
    /// extensions only (`DragDropImportHandler.swift:95-97`), and media is
    /// excluded on purpose — the comment cites multi-GB drone footage
    /// beach-balling the app, which is a real risk. So the fix is not "drop the
    /// filter" but "widen it to every kind we can import", which still never
    /// opens a file it cannot use.
    @Test
    func aFolderOfPhotosYieldsItsPhotos() throws {
        let root = try makeTree([
            "poze/fundal.jpg": "not really a jpeg",
            "poze/logo.png": "not really a png",
            "poze/clip.mp4": "not really a video",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let found = ImportScanner.scan([root]).files
        #expect(found.count == 3,
                "a folder of photos yielded \(found.map(\.lastPathComponent)) — dropping it does nothing at all")
    }

    /// OpenSong files have NO extension, which `isImportableFile` requires — even
    /// though `SongImportProtocol.swift:34-48` explicitly accepts extensionless
    /// files when handed them directly. Drop the file: it imports. Drop the
    /// folder containing it: nothing happens.
    @Test
    func aFolderOfExtensionlessOpenSongFilesYieldsThem() throws {
        let root = try makeTree([
            "cantari/MareEstiTu": Self.openSongXML,
            "cantari/CeMareEsti": Self.openSongXML,
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let found = ImportScanner.scan([root]).files
        #expect(found.count == 2,
                "extensionless OpenSong files were skipped by the folder walk, though dropping one directly imports it")
    }

    /// The depth cap is 3, and a real songbook tree is deeper than that —
    /// `Cântări/Tineret/2026/Vara/…` is four before a single file. The cap
    /// exists as beach-ball protection, which the extension filter already
    /// provides; Phase 2 replaces it with a budget that REPORTS truncation
    /// instead of silently stopping.
    @Test
    func theWalkReachesPastTheThirdLevel() throws {
        let root = try makeTree([
            "Cantari/Tineret/2026/Vara/cantec.chordpro": "{title: Mare ești Tu}\nMare ești Tu",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let found = ImportScanner.scan([root]).files
        #expect(found.count == 1,
                "a file four folders deep is invisible to the walk, and nothing tells the operator it was skipped")
    }

    /// Two media extension lists that do not agree, in a codebase where which
    /// one you happen to ask decides whether a file is importable at all.
    ///
    /// `DragDropImportHandler.MediaExtensions` knows svg, ico and flv;
    /// `MediaKind.classify` knows none of them and answers `.image` for all
    /// three via its fallback — so an `.flv` classified as video by one is an
    /// image to the other. Plan §6.A collapses them into `MediaKind`.
    @Test
    func bothMediaListsAgreeOnEveryExtension() throws {
        let root = try makeTree([
            "a.svg": "<svg/>", "b.ico": "icon", "c.flv": "flash", "d.mp4": "video", "e.jpg": "photo",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        for url in try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            guard case let .media(kindRaw) = DragDropImportHandler.classify(url) else { continue }
            let kind = MediaKind.classify(extension: url.pathExtension)
            #expect(kind?.rawValue == kindRaw,
                    "\(url.lastPathComponent): the drop handler says \(kindRaw), MediaKind says \(kind?.rawValue ?? "not media")")
        }
    }

    /// `MediaKind.classify` cannot say "this is not media" — it answers `.image`
    /// for anything it does not recognise. Harmless while only a media picker
    /// calls it; the moment the folder walk recurses (Phase 2) it would turn a
    /// stray `.docx` into a media item.
    @Test
    func anUnknownExtensionIsNotSilentlyAnImage() {
        #expect(MediaKind.classify(extension: "docx") != .image,
                "an unrecognised extension answers .image, so recursing a folder would import documents as photos")
    }
}

// MARK: - The format registry
//
// `ImportCatalog` is only worth having if it cannot drift from the enums it
// describes. These check that it is genuinely derived rather than a fourth
// hand-maintained list that happens to agree today.

@MainActor struct ImportCatalogTests {

    @Test func everyFormatEnumIsRepresented() {
        let bible = Set(ImportCatalog.all.filter { $0.kind == .bible }.map(\.displayName))
        for format in SupportedBibleFormat.allCases {
            #expect(bible.contains(format.displayName), "\(format) is missing from the catalog")
        }
        let song = Set(ImportCatalog.all.filter { $0.kind == .song }.map(\.displayName))
        for format in SupportedSongFormat.allCases {
            #expect(song.contains(format.displayName), "\(format) is missing from the catalog")
        }
        let media = Set(ImportCatalog.all.filter { $0.kind == .media }.map(\.displayName))
        for kind in MediaKind.allCases {
            #expect(media.contains(kind.filterLabel), "\(kind) is missing from the catalog")
        }
    }

    /// The regression that started all of this: media extensions were absent
    /// from the walk's filter, so a folder of photos yielded nothing.
    @Test func mediaExtensionsAreImportable() {
        for ext in ["jpg", "png", "heic", "svg", "mp4", "mov", "mp3", "wav"] {
            #expect(ImportCatalog.importableExtensions.contains(ext), "\(ext) is not importable")
        }
        #expect(!ImportCatalog.importableExtensions.contains("flv"),
                "flv is listed as importable, but AVPlayer cannot play it")
    }

    @Test func candidacyOpensOnlyWhatItMust() {
        func candidacy(_ name: String) -> ImportCatalog.Candidacy {
            ImportCatalog.candidacy(of: URL(fileURLWithPath: "/tmp/\(name)"))
        }
        #expect(candidacy("biblia.tpbible") == .accept)
        #expect(candidacy("cantec.tpsong") == .accept)
        #expect(candidacy("fundal.jpg") == .accept)
        // .json is no longer ours. It is refused rather than guessed at, and
        // the sheet answers with what to DO about it — see
        // `ImportPlanModel.reason(unsupported:)`.
        #expect(candidacy("biblia.json") == .reject)
        #expect(candidacy("raport.docx") == .reject)      // never opened
        #expect(candidacy("MareEstiTu") == .probe)        // extensionless OpenSong
    }

    /// `.xml` and `.txt` are genuinely ambiguous — four formats claim `.xml`
    /// across two libraries — so the catalog answers with a SET and leaves the
    /// decision to a content probe. A single-answer lookup would have to guess.
    @Test func ambiguousExtensionsReportEveryPossibility() {
        let xml = ImportCatalog.possibleKinds(for: URL(fileURLWithPath: "/tmp/a.xml"))
        #expect(xml == [.bible, .song])
        let txt = ImportCatalog.possibleKinds(for: URL(fileURLWithPath: "/tmp/a.txt"))
        #expect(txt == [.bible, .song])
        let jpg = ImportCatalog.possibleKinds(for: URL(fileURLWithPath: "/tmp/a.jpg"))
        #expect(jpg == [.media])
    }

    /// Directory sources are documents, not folders to walk into.
    @Test func packageAndFolderFormatsAreMarked() {
        #expect(ImportCatalog.directoryExtensions.contains("tptheme"))
        let usfm = ImportCatalog.all.first { $0.id == "bible.usfm" }
        #expect(usfm?.isDirectorySource == true)
    }

    /// Custom Slides could neither import nor export until v1 — the one library
    /// whose contents existed on exactly one machine.
    @Test func customSlidesAreAFormatNow() {
        let slides = ImportCatalog.all.first { $0.kind == .slides }
        #expect(slides?.canImport == true)
        #expect(slides?.canExport == true)
        #expect(ImportCatalog.importableExtensions.contains("tpslides"))
    }

    /// The native formats own their extensions, and `.json` is not one of them.
    @Test func theNativeFormatsClaimTheirOwnExtensions() {
        for format in TopPresenterFormat.allCases {
            #expect(ImportCatalog.importableExtensions.contains(format.fileExtension),
                    "\(format) is not importable under .\(format.fileExtension)")
        }
        #expect(!ImportCatalog.importableExtensions.contains("json"),
                "a .json is refused with an actionable message, not imported")
    }

    /// An open panel scoped to one library must not offer another's files.
    @Test func panelTypesCanBeScopedToOneLibrary() {
        let bibleOnly = ImportCatalog.contentTypes(for: [.bible])
            .compactMap(\.preferredFilenameExtension)
        #expect(!bibleOnly.contains("jpg"))
        #expect(ImportCatalog.contentTypes(for: [.media])
            .compactMap(\.preferredFilenameExtension).contains("mp4"))
    }
}

// MARK: - "Have I already got this?"
//
// The resolver is a pure function over value types, on purpose: the batch path
// and the interactive path both call it, which is what stopped them agreeing
// last time. These are the cases the answers have to get right.

@MainActor struct DuplicateResolverTests {

    /// A theme of the operator's own is called "Default" too, and comes first.
    @Test func theOneItIsIdenticalToIsNotHiddenByAnotherOfItsName() {
        let own = ThemeIdentity(id: "A", name: "Default", payloadDigest: "own"), file = ThemeIdentity(id: "B", name: "Default", payloadDigest: "theirs")
        guard case .identical(let same) = DuplicateResolver.verdict(for: file, against: [own, file]) else { Issue.record("not identical"); return }
        #expect(same.existingIndex == 1)
        // Changed since: the one with its id, not the one with its name.
        let changed = ThemeIdentity(id: "B", name: "Default", payloadDigest: "new")
        for library in [[own, file], [file, own]] {
            guard case .sameIdentityDifferentContent(let match) = DuplicateResolver.verdict(for: changed, against: library) else { Issue.record("not the same"); return }
            #expect(library[match.existingIndex].id == "B" && match.confidence == .certain)
        }
        #expect(DuplicateResolver.verdict(for: changed, against: []) == .unique)
    }

    // MARK: Bible

    private func kjv(_ mutate: (inout BibleIdentity) -> Void = { _ in }) -> BibleIdentity {
        var identity = BibleIdentity(contentID: "", abbreviation: "KJV", language: "en",
                                     name: "King James Version", bookCount: 66,
                                     verseCount: 31_102, contentDigest: "aaa")
        mutate(&identity)
        return identity
    }

    @Test func theSameModuleTwiceIsIdentical() {
        let verdict = DuplicateResolver.verdict(for: kjv(), against: [kjv()])
        guard case .identical(let match) = verdict else {
            Issue.record("expected .identical, got \(verdict)"); return
        }
        #expect(match.differences.isEmpty)
        #expect(match.confidence == .strong)   // matched on abbreviation + language
    }

    /// The distinction the whole design rests on: same name is not same content.
    @Test func sameAbbreviationDifferentEditionSaysHowTheyDiffer() {
        let revised = kjv { $0.verseCount = 31_086; $0.contentDigest = "bbb" }
        let verdict = DuplicateResolver.verdict(for: revised, against: [kjv()])
        guard case .sameIdentityDifferentContent(let match) = verdict else {
            Issue.record("expected .sameIdentityDifferentContent, got \(verdict)"); return
        }
        #expect(match.differences.count == 1)
        // Digits only: the message is localized and groups them ("31.086"), and
        // what matters is that BOTH counts reach the operator — they can only
        // choose well if they can see what was compared.
        let digits = String(match.differences[0].filter(\.isNumber))
        #expect(digits.contains("31086"), "the incoming count is missing from \(match.differences[0])")
        #expect(digits.contains("31102"), "the existing count is missing from \(match.differences[0])")
    }

    /// A Romanian and an English module can legitimately share an abbreviation.
    /// Matching on the code alone merged them.
    @Test func sameAbbreviationInAnotherLanguageIsNotTheSameModule() {
        let romanian = kjv { $0.language = "ro"; $0.name = "Versiunea King James"; $0.contentDigest = "ccc" }
        #expect(DuplicateResolver.verdict(for: romanian, against: [kjv()]) == .unique)
    }

    /// A module with no abbreviation was never matched at all, so every
    /// re-import of one silently duplicated it.
    @Test func aModuleWithNoAbbreviationFallsBackToItsName() {
        let anonymous = kjv { $0.abbreviation = "" }
        let verdict = DuplicateResolver.verdict(for: anonymous, against: [anonymous])
        guard case .identical(let match) = verdict else {
            Issue.record("expected .identical, got \(verdict)"); return
        }
        #expect(match.confidence == .weak)
    }

    /// contentID outranks everything: a module renamed after export is still
    /// that module.
    @Test func contentIDWinsOverEveryOtherRule() {
        let original = kjv { $0.contentID = "ID-1" }
        let renamed = kjv { $0.contentID = "ID-1"; $0.abbreviation = "KJ21"; $0.name = "Renamed" }
        let verdict = DuplicateResolver.verdict(for: renamed, against: [original])
        #expect(verdict.match?.confidence == .certain)
    }

    // MARK: Media

    @Test func mediaMatchesByPathAndThenByNameAndSize() {
        let onDisk = MediaIdentity(resolvedPath: "/Users/x/fundal.jpg", filename: "fundal.jpg", byteSize: 2048)
        #expect(DuplicateResolver.verdict(for: onDisk, against: [onDisk]).match?.confidence == .certain)

        // The same file reached by a different path — a copied library folder.
        let moved = MediaIdentity(resolvedPath: "/Volumes/Stick/fundal.jpg", filename: "fundal.jpg", byteSize: 2048)
        #expect(DuplicateResolver.verdict(for: moved, against: [onDisk]).match?.confidence == .strong)

        // Same name, different size: a different picture.
        let different = MediaIdentity(resolvedPath: "/Volumes/Stick/fundal.jpg", filename: "fundal.jpg", byteSize: 9999)
        #expect(DuplicateResolver.verdict(for: different, against: [onDisk]) == .unique)
    }

    /// The stated limit: no content hash, because hashing multi-GB video on
    /// import beach-balls. Two different clips with the same name and byte size
    /// are taken for one, and that is written down rather than hidden.
    @Test func mediaAtTheSamePathThatChangedSizeIsFlaggedNotSkipped() {
        let before = MediaIdentity(resolvedPath: "/a/clip.mp4", filename: "clip.mp4", byteSize: 100)
        let after = MediaIdentity(resolvedPath: "/a/clip.mp4", filename: "clip.mp4", byteSize: 200)
        let verdict = DuplicateResolver.verdict(for: after, against: [before])
        guard case .sameIdentityDifferentContent(let match) = verdict else {
            Issue.record("expected .sameIdentityDifferentContent, got \(verdict)"); return
        }
        #expect(!match.differences.isEmpty)
    }

    // MARK: Within one batch

    /// The scanner drops the same PATH picked twice. It cannot see that
    /// `Biblia.tpbible` and `Biblia copy.tpbible` are the same file.
    @Test func identicalFilesInOneBatchKeepOnlyTheFirst() {
        let a = ContentFingerprint(byteSize: 1000, digest: "aaa")
        let b = ContentFingerprint(byteSize: 2000, digest: "bbb")
        let duplicates = DuplicateResolver.duplicatesWithinBatch([a, b, a, a, nil, b])
        #expect(duplicates == [2: 0, 3: 0, 5: 1])
        #expect(duplicates[0] == nil, "the first of each group is the one that is kept")
        #expect(duplicates[4] == nil, "a file with no fingerprint is never called a duplicate")
    }

    // MARK: Policy

    @Test func eachKindOffersOnlyThePoliciesThatMeanSomethingForIt() {
        #expect(DuplicatePolicy.allowed(for: .bible).contains(.merge))
        #expect(!DuplicatePolicy.allowed(for: .song).contains(.merge),
                "merging two songs is not a thing the app can do")
        #expect(DuplicatePolicy.allowed(for: .song).contains(.addAsVersion))
        #expect(!DuplicatePolicy.allowed(for: .bible).contains(.addAsVersion))
        #expect(!DuplicatePolicy.allowed(for: .media).contains(.ask),
                "asking per photo would make a 200-file import unusable")
    }
}

// MARK: - Media import
//
// Media was the only kind with NO duplicate check of any sort, so the same
// photo could be imported without limit and the grid filled with identical
// tiles. There were also two import paths that disagreed about what importing
// media means — one made thumbnails for images only and never read a duration.

@MainActor struct MediaImportServiceTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    private func makeFiles(_ names: [String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("media-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for name in names {
            try Data("pretend \(name)".utf8).write(to: root.appendingPathComponent(name))
        }
        return root
    }

    /// G4 for media — plan §4.4.
    @Test func importingTheSamePhotoTwiceIsANoOp() async throws {
        let ctx = try makeContext()
        let root = try makeFiles(["fundal.jpg", "clip.mp4"])
        defer { try? FileManager.default.removeItem(at: root) }
        let urls = ["fundal.jpg", "clip.mp4"].map { root.appendingPathComponent($0) }

        let first = await MediaImportService.importMedia(urls: urls, modelContext: ctx)
        #expect(first.imported.count == 2)
        #expect(first.skipped.isEmpty)

        let second = await MediaImportService.importMedia(urls: urls, modelContext: ctx)
        #expect(second.imported.isEmpty)
        #expect(second.skipped.count == 2)
        #expect(try ctx.fetch(FetchDescriptor<MediaItem>()).count == 2,
                "the same files imported twice produced a second copy of each")
        // The row has to say WHAT it matched, or a skip is indistinguishable
        // from a failure.
        #expect(second.skipped.allSatisfy { !$0.matchedOn.isEmpty })
    }

    /// The classifier can say "not media" now, so a stray document in a picked
    /// folder is reported rather than filed as a photo.
    @Test func aNonMediaFileIsReportedNotImportedAsAnImage() async throws {
        let ctx = try makeContext()
        let root = try makeFiles(["notes.docx", "fundal.png"])
        defer { try? FileManager.default.removeItem(at: root) }

        let outcome = await MediaImportService.importMedia(
            urls: ["notes.docx", "fundal.png"].map { root.appendingPathComponent($0) },
            modelContext: ctx)
        #expect(outcome.imported.count == 1)
        #expect(outcome.unsupported.map(\.lastPathComponent) == ["notes.docx"])
    }

    /// The app was quit before the small picture was made: nothing made it later.
    @Test func aPhotoWithoutItsSmallPictureGetsItLater() async throws {
        let ctx = try makeContext(), root = try makeFiles(["stricat.png"])
        defer { try? FileManager.default.removeItem(at: root) }
        let dot = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="))
        try dot.write(to: root.appendingPathComponent("fundal.png"))
        let items = ["fundal.png", "stricat.png"].map { MediaItem(name: $0, filePath: root.appendingPathComponent($0).path, mediaType: "image") }
        let sound = MediaItem(name: "clopot.m4a", filePath: root.appendingPathComponent("clopot.m4a").path, mediaType: "audio")
        for item in items + [sound] { ctx.insert(item) }
        try ctx.save()
        await MediaImportService.describeMissing(in: ctx)
        for _ in 0 ..< 300 where items[0].thumbnailData == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(items[0].thumbnailData != nil && items[1].thumbnailData == nil)
    }

    /// `.keepBoth` is a real choice for media — the same picture under two
    /// names is sometimes deliberate — so the policy has to be honoured.
    @Test func keepBothImportsTheDuplicateAnyway() async throws {
        let ctx = try makeContext()
        let root = try makeFiles(["fundal.jpg"])
        defer { try? FileManager.default.removeItem(at: root) }
        let urls = [root.appendingPathComponent("fundal.jpg")]

        _ = await MediaImportService.importMedia(urls: urls, modelContext: ctx)
        let again = await MediaImportService.importMedia(urls: urls, modelContext: ctx, policy: .keepBoth)
        #expect(again.imported.count == 1)
        #expect(try ctx.fetch(FetchDescriptor<MediaItem>()).count == 2)
    }
}

// MARK: - The coordinator

@MainActor struct ImportCoordinatorTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    /// Media before sessions is a correctness rule, not a preference:
    /// `importSession` re-links media against the library AS IT STANDS, so a
    /// session imported first arrives with everything reported missing.
    @Test func mediaRunsBeforeSessions() {
        let order = ImportCoordinator.kindOrder
        let media = order.firstIndex(of: .media)
        let session = order.firstIndex(of: .session)
        #expect(media != nil && session != nil)
        #expect(media! < session!, "a session imported before its media resolves to nothing")
    }

    @Test func theSummaryDistinguishesImportedFromAlreadyThere() async throws {
        let ctx = try makeContext()
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("coord-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let photo = root.appendingPathComponent("fundal.jpg")
        try Data("x".utf8).write(to: photo)

        let files = [PendingImportFile(url: photo, category: .media("image"))]
        let coordinator = ImportCoordinator(modelContext: ctx)

        let first = await coordinator.run(files, songCollectionName: "Test")
        #expect(first.imported == 1)
        #expect(first.skipped == 0)

        let second = await coordinator.run(files, songCollectionName: "Test")
        #expect(second.imported == 0)
        #expect(second.skipped == 1)
        // A bare count cannot tell these two runs apart, which is exactly how a
        // silent double-import goes unnoticed.
        #expect(first.headline != second.headline)
        #expect(second.report.contains("fundal.jpg"))
    }

    @Test func anEmptyRunSaysSoRatherThanReportingZeroes() async throws {
        let summary = await ImportCoordinator(modelContext: try makeContext())
            .run([], songCollectionName: "Test")
        #expect(summary.isEmpty)
        #expect(summary.headline == String(localized: "Nothing to import", comment: "Import summary"))
    }
}

// MARK: - The import plan
//
// The rules about what gets selected, what counts as a duplicate within one
// batch — tested without driving
// a sheet, which is why they live on the model rather than in the view.

@MainActor struct ImportPlanTests {

    private func makeTree(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("plan-\(UUID().uuidString)")
        for (relativePath, contents) in files {
            let url = root.appendingPathComponent(relativePath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
        }
        return root
    }

    static func bibleJSON(_ code: String) -> String {
        """
        {"format":"TopPresenter Bible","translation":{"code":"\(code)","name":"\(code)"},
         "books":[{"number":1,"name":"Genesis","testament":"OT",
         "chapters":[{"number":1,"verses":[{"number":1,"text":"la început"}]}]}]}
        """
    }

    /// `Biblia.tpbible` and `Biblia copy.tpbible` in one folder. The scanner
    /// drops the same PATH twice; it cannot see this.
    @Test func identicalFilesInOneFolderAreDeselectedWithAReason() async throws {
        let json = Self.bibleJSON("DUP")
        let root = try makeTree(["biblia.tpbible": json, "biblia copy.tpbible": json, "alta.tpbible": Self.bibleJSON("ALT")])
        defer { try? FileManager.default.removeItem(at: root) }

        let plan = ImportPlanModel()
        await plan.load([root])
        #expect(plan.rows.count == 3)
        let deselected = plan.rows.filter { !$0.isSelected }
        #expect(deselected.count == 1, "one of the identical pair is kept, the other is not")
        // "Deselected, no reason given" is indistinguishable from a bug.
        #expect(deselected.first?.duplicateOf != nil)
        #expect(plan.selectedRows.count == 2)
    }

    /// Opening from the Songs tab must not silently import the Bibles that
    /// happened to share the folder — but it must still SHOW them.
    @Test func preselectionNarrowsTheSelectionWithoutHidingAnything() async throws {
        let root = try makeTree(["cantec.chordpro": "{title: T}\nlinie", "biblia.tpbible": Self.bibleJSON("PRE")])
        defer { try? FileManager.default.removeItem(at: root) }

        let plan = ImportPlanModel()
        plan.preselectedKinds = [.song]
        await plan.load([root])
        #expect(plan.rows.count == 2, "the Bible is still listed")
        #expect(plan.selectedRows.count == 1)
        #expect(plan.selectedRows.first?.kind == .song)
    }

    /// More files were added to the plan, and all of the first folder was ticked
    /// again.
    @Test func addingFilesKeepsTheTicks() async throws {
        let root = try makeTree(["unu.chordpro": "{title: Unu}\nlinie", "doi.chordpro": "{title: Doi}\nalta"])
        let more = try makeTree(["trei.chordpro": "{title: Trei}\ninca una"])
        defer { [root, more].forEach { try? FileManager.default.removeItem(at: $0) } }

        let plan = ImportPlanModel()
        await plan.load([root])
        let place = try #require(plan.rows.firstIndex { $0.fileName == "unu.chordpro" })
        plan.setSelected(false, at: place)
        await plan.load([root, more])
        #expect(Set(plan.selectedRows.map(\.fileName)) == ["doi.chordpro", "trei.chordpro"])
    }

    /// A file the operator NAMED gets an answer. The old drop path showed one
    /// alert reciting a hardcoded format list and said nothing about the file.
    @Test func aFileYouDroppedYourselfIsAnsweredForByName() async throws {
        let root = try makeTree(["notes.docx": "x", "a.jpg": "y"])
        defer { try? FileManager.default.removeItem(at: root) }

        let plan = ImportPlanModel()
        await plan.load([root.appendingPathComponent("notes.docx"),
                         root.appendingPathComponent("a.jpg")])
        #expect(plan.rows.count == 1)
        #expect(plan.unsupported.map(\.fileName) == ["notes.docx"])
        #expect(plan.unsupported.first?.reason.isEmpty == false)
    }

    /// A FOLDER is a request to find what is usable inside it, so the four
    /// hundred unrelated files in a Documents tree are not listed one by one.
    /// But a folder that yielded nothing has to say so — otherwise the sheet
    /// just bounces back to its drop zone and the operator is left guessing.
    @Test func aFolderWithNothingUsableSaysSoInsteadOfGoingQuiet() async throws {
        let empty = try makeTree(["notes.docx": "x", "raport.xlsx": "y"])
        defer { try? FileManager.default.removeItem(at: empty) }

        let plan = ImportPlanModel()
        await plan.load([empty])
        #expect(plan.rows.isEmpty)
        #expect(plan.unsupported.count == 1, "the FOLDER is named, not each file inside it")
        #expect(plan.unsupported.first?.fileName == empty.lastPathComponent)
        #expect(plan.stage == .planning, "bouncing back to the drop zone would explain nothing")
    }

    /// The mirror of the rule above: a folder that DID yield something says
    /// nothing about the unrelated files beside them.
    @Test func aFolderThatYieldedSomethingDoesNotListItsOtherFiles() async throws {
        let root = try makeTree(["notes.docx": "x", "a.jpg": "y"])
        defer { try? FileManager.default.removeItem(at: root) }

        let plan = ImportPlanModel()
        await plan.load([root])
        #expect(plan.rows.count == 1)
        #expect(plan.unsupported.isEmpty)
    }

    /// Files that were left unticked did not fail to get in.
    @Test func onlyWhatWasAskedForIsListedAsMissed() async throws {
        let root = try makeTree(["a.jpg": "x", "b.jpg": "y", "cantec.chordpro": "{title: T}\nlinie"])
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = ImportPlanModel()
        await plan.load([root, root.appendingPathComponent("lipsește.docx")])
        plan.setSelected(false, forKind: .song)
        plan.showsOnlyMissed = true
        let listed = plan.lines.compactMap { if case .file(let row) = $0 { plan.rows[row].fileName } else { nil } }
        #expect(listed.sorted() == ["a.jpg", "b.jpg"])
        #expect(!plan.lines.contains { if case .notRecognised = $0 { true } else { false } })
    }

    @Test func selectingNothingDisablesTheImportButton() async throws {
        let root = try makeTree(["a.jpg": "x"])
        defer { try? FileManager.default.removeItem(at: root) }
        let plan = ImportPlanModel()
        await plan.load([root])
        #expect(plan.canImport)
        plan.setSelected(false, forKind: .media)
        #expect(!plan.canImport)
    }

    /// A `.tpschedule` and a `.tptheme` are documents the sheet handles now.
    /// They used to have their own panels, each with its own folder walk and
    /// its own (absent) duplicate behaviour.
    @Test func sessionsAndThemesAreFirstClassCategories() {
        #expect(DragDropImportHandler.classify(URL(fileURLWithPath: "/tmp/a.tpschedule")).kind == .session)
        #expect(DragDropImportHandler.classify(URL(fileURLWithPath: "/tmp/a.tptheme")).kind == .theme)
    }
}

// MARK: - Native formats, naming, and the slide deck

@MainActor struct ExportNamingTests {

    /// `<Name>[_<Qualifier>]_TopPresenter_<Type>.<ext>` — the redundancy is
    /// deliberate. On Windows, on Android, in a WhatsApp attachment list, the
    /// extension stops being shown and the name is all that is left.
    /// The name stays the operator's — the extension already says what the file
    /// is and whose it is.
    @Test func filenamesKeepTheNameTheOperatorGaveThem() {
        #expect(ExportNaming.filename("EDC100", qualifier: "RO", format: .bible) == "EDC100_RO.tpbible")
        #expect(ExportNaming.filename("Ce mare ești Tu", format: .song) == "Ce mare ești Tu.tpsong")
        #expect(ExportNaming.filename("Anunțuri", format: .slides) == "Anunțuri.tpslides")
    }

    /// A song title can contain anything a person can type, and the result has
    /// to survive a filesystem, a shell and an email client.
    @Test func namesThatWouldBreakAPathAreMadeSafe() {
        let name = ExportNaming.filename("AC/DC: \"Live\"? *maybe*", format: .song)
        #expect(!name.contains("/"))
        #expect(!name.contains(":"))
        #expect(!name.contains("\""))
        #expect(name.hasSuffix(".tpsong"))
    }

    @Test func everyNativeFormatHasItsOwnExtensionAndMarker() {
        let extensions = TopPresenterFormat.allCases.map(\.fileExtension)
        #expect(Set(extensions).count == extensions.count, "two formats share an extension")
        let markers = TopPresenterFormat.allCases.map(\.marker)
        #expect(Set(markers).count == markers.count, "two formats share a format marker")
        for format in TopPresenterFormat.allCases {
            #expect(TopPresenterFormat.matching(extension: format.fileExtension.uppercased()) == format)
        }
    }

    /// The header is what makes a file recognisable as ours before anything
    /// tries to parse it.
    @Test func theSharedHeaderCarriesTheFormatAndTheIdentity() {
        let header = TopPresenterHeader.fields(for: .bible, contentID: "ID-1")
        #expect(header["format"] as? String == "TopPresenter Bible")
        #expect(header["contentID"] as? String == "ID-1")
        #expect(header["schemaVersion"] as? Int == 1)
        // An empty contentID is omitted rather than written as "": a
        // meaningless value in the header is worse than an absent one.
        #expect(TopPresenterHeader.fields(for: .bible)["contentID"] == nil)
    }
}

@MainActor struct SlideDeckRoundTripTests {

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: Schema(versionedSchema: SchemaV2.self),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        return ModelContext(container)
    }

    private func deck(in ctx: ModelContext) -> [PresentationSlide] {
        let slides = [
            PresentationSlide(title: "Anunțuri", content: "Program de vară",
                              subtitle: "Duminică", slideType: "text", order: 0),
            PresentationSlide(title: "Botez", content: "La ora 18",
                              subtitle: "Seara", slideType: "text", order: 1),
        ]
        for slide in slides { ctx.insert(slide) }
        return slides
    }

    @Test func everySlideFieldSurvivesTheRoundTrip() throws {
        let source = try makeContext()
        let before = deck(in: source).map(PresentationSlideSnapshot.init)
        let data = try SlideDeckArchiveService.export(deck(in: source))

        let target = try makeContext()
        let result = try SlideDeckArchiveService.importDeck(data, context: target)
        #expect(result.imported.count == 2)

        let after = try target.fetch(FetchDescriptor<PresentationSlide>())
            .sorted { $0.order < $1.order }.map(PresentationSlideSnapshot.init)
        #expect(after == before)
    }

    /// Identity is per SLIDE, not per deck: a deck is a loose collection
    /// someone adds to over months, so re-importing one you extended elsewhere
    /// should bring in what is new and leave the rest alone.
    @Test func reimportingADeckBringsInOnlyWhatIsNew() throws {
        let ctx = try makeContext()
        let original = deck(in: ctx)
        let data = try SlideDeckArchiveService.export(original)

        let target = try makeContext()
        _ = try SlideDeckArchiveService.importDeck(data, context: target)

        let again = try SlideDeckArchiveService.importDeck(data, context: target)
        #expect(again.imported.isEmpty)
        #expect(again.skipped.count == 2)
        #expect(try target.fetch(FetchDescriptor<PresentationSlide>()).count == 2)

        // One new slide added elsewhere, the rest unchanged.
        let extended = deck(in: ctx) + [PresentationSlide(title: "Nou", content: "text nou",
                                                          subtitle: "", slideType: "text", order: 2)]
        let third = try SlideDeckArchiveService.importDeck(
            try SlideDeckArchiveService.export(extended), context: target)
        #expect(third.imported.map(\.title) == ["Nou"])
        #expect(third.skipped.count == 2)
    }

    /// The resilient decoder defaults every missing key, so it would happily
    /// "decode" a stranger's JSON into an empty deck and report success. The
    /// format marker is checked first, strictly.
    @Test func foreignJSONIsRejectedRatherThanDecodedIntoNothing() throws {
        let ctx = try makeContext()
        #expect(throws: (any Error).self) {
            try SlideDeckArchiveService.importDeck(Data(#"{"hello":1}"#.utf8), context: ctx)
        }
        #expect(try ctx.fetch(FetchDescriptor<PresentationSlide>()).isEmpty)
    }
}


// MARK: - Bulk delete: does the SQL path honour cascade?
