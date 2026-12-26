//
//  OpenedFiles.swift
//  TopPresenter
//
//  Files that were opened and are not in the library: a song from a friend, a
//  Bible, the slides of a guest speaker. Each is read into a store of its own,
//  so that it can be looked through and shown like anything else; the library
//  gets it when the operator says so.
//

import Foundation
import SwiftData

@Observable
final class OpenedFile: Identifiable {
    /// What a file is shown as. A PowerPoint file can be all but the first.
    enum Form: CaseIterable { case bible, itself, slides, songs }

    enum Reading: Equatable { case reading, read, failed(String) }

    /// Beside what the library has.
    enum Standing: Equatable {
        case comparing, new
        /// The same is there: by its id, where it is one thing.
        case same(UUID?)
        /// Something of that name is there, and says something else.
        case other(UUID?)
        /// Of many.
        case many(new: Int, same: Int, other: Int)
    }

    let id = UUID()
    let url: URL
    let category: DroppedFileCategory
    let forms: [Form]
    fileprivate(set) var form: Form
    private(set) var readings: [Form: Reading] = [:]
    private(set) var standings: [Form: Standing] = [:]

    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    /// What is open of it: the chapter, the song.
    let library = LibraryManager()
    private(set) var songs: [Song] = []
    private(set) var slides: [PresentationSlide] = []
    private(set) var item: MediaItem?
    /// Of slides exported from another library: which presentation they were.
    @ObservationIgnored private var origin: UUID?

    var name: String { url.lastPathComponent }
    var reading: Reading { readings[form] ?? .reading }
    var standing: Standing { standings[form] ?? .comparing }

    /// Throws when there is no room for its store.
    init(_ url: URL, _ category: DroppedFileCategory) throws {
        (self.url, self.category) = (url, category)
        forms = switch category {
        case .bible: [.bible]
        case .song(.powerPoint): [.itself, .slides, .songs]
        case .song: [.songs]
        case .slides: [.slides]
        default: [.itself]
        }
        form = forms[0]
        // On the disk: a Bible is written several times faster there.
        let folder = Self.stores.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let schema = Schema(versionedSchema: SchemaV2.self)
        container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "opened.store")))
        context.autosaveEnabled = false
    }

    private static let stores = FileManager.default.temporaryDirectory.appending(path: "Opened files", directoryHint: .isDirectory)

    /// Those of the last time. While the app runs, a store that was closed may
    /// still be read by what was on its way.
    static func removeOldStores() {
        try? FileManager.default.removeItem(at: stores)
    }

    // MARK: - Reading it

    /// As it would be read into the library.
    func read(_ form: Form) async {
        guard readings[form] == nil else { return }
        readings[form] = .reading
        do {
            switch form {
            case .bible: try await readBible()
            case .songs: try await readSongs()
            case .slides: try await readSlides()
            case .itself:
                item = await MediaImportService.importMedia(urls: [url], modelContext: context, policy: .keepBoth, isLibrary: false).imported.first
                guard let file = item?.resolvedURL else { throw OpenedFileError.empty }
                // The slide that comes next is asked for at once, and would read
                // all of it while the window stands still.
                _ = await DocumentPages.contents(ofFileAt: file)
            }
            readings[form] = .read
        } catch { readings[form] = .failed(error.localizedDescription) }
    }

    private func readBible() async throws {
        guard case .bible(let format) = category else { throw OpenedFileError.empty }
        _ = try await ImportService.importBibleDetached(fileURL: url, format: format, container: container)
        guard let module = try context.fetch(FetchDescriptor<BibleModule>()).first else { throw OpenedFileError.empty }
        library.selectModule(module)
    }

    private func readSongs() async throws {
        let report = await BackgroundImportActor(modelContainer: container).importSongs(urls: [url], collectionName: "", keepsCollections: true, resolution: .keepBoth, isLibrary: false)
        songs = try context.fetch(FetchDescriptor<Song>()).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        guard let first = songs.first else {
            if let failure = report.failures.first { throw OpenedFileError.told(failure.reason) }
            throw OpenedFileError.empty
        }
        library.selectSong(first)
    }

    private func readSlides() async throws {
        if DocumentPages.isPresentation(url) {
            slides = try await SlideDecks.importPowerPoint(url, context: context, policy: .keepBoth).slides
        } else {
            let made = try SlideDeckArchiveService.importDeck(await SlideDeckArchiveService.read(fileAt: url), context: context, policy: .keepBoth, isNew: true)
            (slides, origin) = (made.deck?.slides ?? made.imported, made.deck?.origin)
        }
        guard !slides.isEmpty else { throw OpenedFileError.empty }
        // Their pictures lie with those of the library, until the next start.
        SlideMedia.lookLater(at: slides[0].deckID)
    }

    // MARK: - Beside the library

    /// `here`: the store of the library.
    func compare(with here: ModelContainer) async {
        let form = form
        guard readings[form] == .read else { return }
        let standing: Standing
        switch form {
        case .bible:
            guard let module = library.selectedBibleModule?.id else { return }
            let (verdict, known) = await ImportService.look(for: module, of: container, in: here)
            standing = switch verdict {
            case .identical: .same(known)
            case .sameIdentityDifferentContent: .other(known)
            // The name alone is that of another translation.
            case .probable, .unique: .new
            }
        case .songs:
            guard let found = try? await SongImport.look(at: url, in: here) else { return }
            standing = Self.standing(of: found)
        case .slides: standing = SlideDecks.standing(of: slides, from: origin, in: here.mainContext)
        case .itself: standing = MediaImportService.known(url, in: here.mainContext).map { .same($0.id) } ?? .new
        }
        standings[form] = standing
    }

    private static func standing(of songs: [SongMatch]) -> Standing {
        var new = 0, same: [UUID] = [], other: [UUID] = []
        for song in songs {
            switch song {
            case .new: new += 1
            case .known(let known, let missing, let chords): if missing.isEmpty, chords.isEmpty { same.append(known.id) } else { other.append(known.id) }
            }
        }
        if new == songs.count { return .new }
        if same.count == songs.count { return .same(songs.count == 1 ? same[0] : nil) }
        if songs.count == 1 { return .other(other[0]) }
        return .many(new: new, same: same.count, other: other.count)
    }

    // MARK: - What comes next

    /// The first slide of it, as it is shown now, and what that stands among.
    func first(_ pm: PresentationManager, block: Int) -> (source: CueSource, row: [UUID])? {
        switch form {
        case .bible:
            guard let chapter = library.selectedChapter, let verse = library.cachedSortedVerses.first else { return nil }
            return pm.reading(from: verse.verseNumber, until: nil, in: chapter, block: block).map { ($0, []) }
        case .songs: return library.selectedSong.map { (.song($0.id, version: library.selectedSongVersion?.id, slide: 0), []) }
        case .slides: return slides.first.map { (.slide($0.id), slides.map(\.id)) }
        case .itself: return item.map { (.media($0.id, page: 0), [$0.id]) }
        }
    }

    /// Whether a slide is one of this file.
    func has(_ source: CueSource?) -> Bool { form(of: source) != nil }

    /// As what the file was shown when this slide was taken from it.
    func form(of source: CueSource?) -> Form? {
        switch source {
        case .song(let id, _, _)?: songs.contains { $0.id == id } ? .songs : nil
        case .slide(let id)?: slides.contains { $0.id == id } ? .slides : nil
        case .media(let id, _)?: item?.id == id ? .itself : nil
        case .verses(let anchor)?: anchor.moduleID != nil && anchor.moduleID == library.selectedBibleModule?.id ? .bible : nil
        default: nil
        }
    }
}

nonisolated enum OpenedFileError: LocalizedError {
    case empty, told(String)

    var errorDescription: String? {
        switch self {
        case .empty: String(localized: "There is nothing in it that can be shown.", comment: "Error — of a file that was opened")
        case .told(let reason): reason
        }
    }
}

/// All of them: there is one output, so they are the same in every window.
// Written out for its `isolated deinit`: see `PresentationManager`.
@MainActor @Observable
final class OpenedFiles {
    private(set) var files: [OpenedFile] = []
    /// The one the page shows.
    var shown: OpenedFile.ID? { didSet { if let current { lastForm = current.form } } }
    /// Where the page goes when the last one is closed.
    private(set) var lastForm = OpenedFile.Form.songs

    @ObservationIgnored private let cues: Cues
    @ObservationIgnored private let here: ModelContainer
    /// Closed, while a slide of theirs is on the screen or next.
    @ObservationIgnored private var leaving: [OpenedFile] = []
    @ObservationIgnored private var watching: (any NSObjectProtocol)?
    @ObservationIgnored private var comparing: Task<Void, Never>?

    /// More at once are somebody's folder, and that is for the import.
    nonisolated static let most = 12

    init(cues: Cues, library: ModelContainer) {
        (self.cues, here) = (cues, library)
        cues.guests = { [weak self] in self.map { ($0.files + $0.leaving).map(\.context) } ?? [] }
        // Imported, corrected or deleted: what is said beside the file changes.
        watching = NotificationCenter.default.addObserver(forName: .libraryDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.compareSoon() }
        }
    }

    isolated deinit { if let watching { NotificationCenter.default.removeObserver(watching) } }

    var current: OpenedFile? { files.first { $0.id == shown } ?? files.last }

    /// Which of the files can be opened, and which are for the import: looks,
    /// services, pictures, folders. They are read a little to know.
    @concurrent nonisolated static func sort(_ urls: [URL]) async -> (open: [PendingImportFile], rest: [URL]) {
        guard urls.count <= most else { return ([], urls) }
        var open: [PendingImportFile] = [], rest: [URL] = []
        for url in urls {
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            let file = PendingImportFile(url: url, category: isFolder ? .unknown : DragDropImportHandler.classify(url))
            switch file.category {
            case .bible, .song, .slides, .media(MediaKind.document.rawValue): open.append(file)
            default: rest.append(url)
            }
        }
        return (open, rest)
    }

    /// The first of them is next as soon as it is read. What is on the screen
    /// stays.
    func open(_ asked: [PendingImportFile]) async {
        var opened: [OpenedFile] = []
        // Twice in one go when it was opened again while it waited for a window.
        var seen: Set<URL> = []
        for file in asked where seen.insert(file.url.standardizedFileURL).inserted {
            // It may have been written again since.
            if let old = files.first(where: { $0.url.standardizedFileURL == file.url.standardizedFileURL }) { close(old) }
            do { opened.append(try OpenedFile(file.url, file.category)) } catch {
                AppNotices.shared.failed(String(localized: "“\(file.url.lastPathComponent)” could not be opened", comment: "Notice — the name of a file"), error.localizedDescription)
            }
        }
        files += opened
        guard let first = opened.first else { return }
        shown = first.id
        for file in opened { await read(file, isNext: file === first) }
    }

    /// `form`: of a PowerPoint file. What comes next follows only while it is
    /// of this file: whoever looks around does not change it.
    func show(_ file: OpenedFile, as form: OpenedFile.Form) async {
        guard file.form != form else { return }
        let wasNext = file.has(cues.chosen)
        file.form = form
        lastForm = form
        await read(file, isNext: wasNext)
    }

    /// Back to the file a slide is of; false: it is of the library.
    func show(theFileOf source: CueSource?) -> Bool {
        guard let source, let file = files.first(where: { $0.has(source) }), let form = file.form(of: source) else { return false }
        (file.form, lastForm, shown) = (form, form, file.id)
        if case .song(let id, let version, _) = source, let song = file.songs.first(where: { $0.id == id }) {
            file.library.selectSong(song)
            if let version = song.versions.first(where: { $0.id == version }) { file.library.selectSongVersion(version) }
        } else if case .verses(let anchor) = source, let chapter = cues.pm.passage(of: anchor, in: file.context)?.found.chapter {
            file.library.openVerses(anchor.numbers ?? VerseNumbers([anchor.verseStart...max(anchor.verseStart, anchor.verseEnd)]), in: chapter)
        }
        return true
    }

    private func read(_ file: OpenedFile, isNext: Bool) async {
        let form = file.form, choices = cues.choices
        await file.read(form)
        guard files.contains(where: { $0 === file }), file.form == form else { return }
        cues.guestsChanged()
        // Unless something was chosen while it was read.
        if isNext, cues.choices == choices, let first = file.first(cues.pm, block: cues.block) { cues.choose(first.source, among: first.row) }
        await file.compare(with: here)
    }

    /// A slide of it that is on a screen stays there, and what follows it can
    /// still be shown. What was only next is not any more.
    func close(_ file: OpenedFile) {
        if !file.has(cues.live), file.has(cues.chosen) { cues.choose(nil) }
        files.removeAll { $0 === file }
        if !files.contains(where: { $0.id == shown }) { shown = files.last?.id }
        leaving.append(file)
        var used: [CueSource?] = [cues.live, cues.next, cues.pm.hidden?.cue]
        for own in cues.pm.screens.own.values { used.append(own.cue.source) }
        leaving.removeAll { file in !used.contains { file.has($0) } }
        cues.guestsChanged()
        BibleNavigator.shared.invalidate()
    }

    /// Slides are written without a word to the library: when the page of the
    /// file is opened again.
    func compareAgain(_ file: OpenedFile) async {
        if file.form == .slides { await file.compare(with: here) }
    }

    private func compareSoon() {
        guard !files.isEmpty else { return }
        comparing?.cancel()
        comparing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            for file in files where file.reading == .read { await file.compare(with: here) }
        }
    }

    // MARK: - Into the library

    /// `collection`: for songs. nil: the one that the file says.
    func bring(_ file: OpenedFile, _ policy: DuplicatePolicy, into collection: String?, with tasks: LibraryTaskRunner) {
        let category: DroppedFileCategory = switch file.form {
        case .bible, .songs: file.category
        case .slides: .slides
        case .itself: .media(MediaKind.document.rawValue)
        }
        guard let kind = category.kind else { return }
        if tasks.startImport(files: [PendingImportFile(url: file.url, category: category)], collectionName: collection ?? String(localized: "Imported Songs", comment: "Default song collection"), keepsCollections: collection == nil,
                             policies: [kind: policy], presentationManager: cues.pm, roots: [file.url]) == nil { AppNotices.shared.busy() }
    }
}
