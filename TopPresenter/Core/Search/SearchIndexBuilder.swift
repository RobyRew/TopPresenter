//
//  SearchIndexBuilder.swift
//  TopPresenter
//
//  Reads media, sessions and verses into search entries, off the main thread.
//

import CoreData
import Foundation
import SwiftData

/// A PLAIN actor, deliberately not `@ModelActor`.
///
/// A `@ModelActor` runs its jobs on the MAIN thread on this OS, wherever it is
/// created — measured: 1.5 s of work inside one let the main actor tick once.
/// So the "off-main" song index build (8 s at 40 000 songs) froze the window
/// after every launch, import and delete. A plain actor runs on the
/// cooperative pool, and each job opens its own `ModelContext` there.
actor SearchIndexBuilder {
    let modelContainer: ModelContainer

    init(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
    }

    /// For the test that keeps this off the main thread (`LibraryActorThreadTests`).
    func executesOnMainThread() -> Bool { pthread_main_np() != 0 }

    /// A context for ONE job, created on this actor's executor. Never stored:
    /// a long-lived context keeps every object it ever fetched.
    private func makeContext() -> ModelContext {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        return context
    }

    /// The whole song side for a library WITHOUT a file (tests, previews),
    /// read through the model objects. A real library goes through
    /// `SongCatalog`; this is also what is left when the store's tables are
    /// not the ones the catalogue knows.
    func buildSongState() -> SongIndexState {
        SongIndexState.build(entries: songEntriesByWalking())
    }

    /// Fresh projections of the named songs. An id missing from the result no
    /// longer exists.
    func buildSongs(ids: Set<UUID>) -> [UUID: SongIndexEntry] {
        let context = makeContext()
        var out: [UUID: SongIndexEntry] = [:]
        for id in ids {
            if let entry = Self.buildSong(id: id, in: context) { out[id] = entry }
        }
        return out
    }

    func songEntriesByWalking() -> [SongIndexEntry] {
        let modelContext = makeContext()
        // First lyric line per song — ONE query instead of 60k faults.
        var firstLines: [UUID: String] = [:]
        let verseDescriptor = FetchDescriptor<SongVerse>(predicate: #Predicate { $0.order == 0 })
        for v in (try? modelContext.fetch(verseDescriptor)) ?? [] {
            guard let songID = v.song?.id else { continue }
            firstLines[songID] = String(v.text.prefix(120))
        }

        // Version counts per song — one pass over versions.
        var versionCounts: [UUID: Int] = [:]
        for ver in (try? modelContext.fetch(FetchDescriptor<SongVersion>())) ?? [] {
            guard let songID = ver.song?.id else { continue }
            versionCounts[songID, default: 0] += 1
        }

        var entries: [SongIndexEntry] = []
        // NO relationshipKeyPathsForPrefetching here: measured on a 40k-song
        // library it made every phase SLOWER (19 s → 25 s, 24 s → 34 s) —
        // SwiftData materialises the full related object per row. The faults
        // are the cheaper of the two bad options; the real fix is below.
        let songs = (try? modelContext.fetch(FetchDescriptor<Song>())) ?? []
        entries.reserveCapacity(songs.count)
        for song in songs {
            autoreleasepool {
                entries.append(Self.project(song, firstLine: firstLines[song.id] ?? "",
                                            versionCount: versionCounts[song.id] ?? 0))
            }
        }
        return entries
    }

    /// ONE song's projection — for the incremental path, so an edit updates one
    /// entry instead of rebuilding the library. nil when the song is gone.
    ///
    /// Reads the song's own relationships directly (a handful of faults for one
    /// row), which is exactly the cost `buildSongs` avoids by batching.
    func buildSong(id: UUID) -> SongIndexEntry? {
        Self.buildSong(id: id, in: makeContext())
    }

    nonisolated static func buildSong(id: UUID, in modelContext: ModelContext) -> SongIndexEntry? {
        var d = FetchDescriptor<Song>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        guard let song = (try? modelContext.fetch(d))?.first else { return nil }
        let firstLine = song.sortedVerses.first.map { String($0.text.prefix(120)) } ?? ""
        return Self.project(song, firstLine: firstLine, versionCount: song.versions.count)
    }

    /// The one place a `Song` becomes a `SongIndexEntry`. Both the full build
    /// and the single-song update go through here, so they cannot drift.
    nonisolated static func project(_ song: Song, firstLine: String, versionCount: Int) -> SongIndexEntry {
        let blobSource = song.searchText.isEmpty ? song.title : song.searchText
        let source = song.collection?.sourceFormat ?? ""
        return SongIndexEntry(
            id: song.id,
            title: song.title,
            author: song.author,
            language: song.language,
            songNumber: song.songNumber,
            songbookName: song.songbook?.name ?? "",
            collectionID: song.collection?.id,
            collectionName: song.collection?.name ?? "",
            versionCount: versionCount,
            hasMedia: song.mediaJSON != "[]" && !song.mediaJSON.isEmpty,
            verified: song.verified,
            modifiedDate: song.modifiedDate,
            firstLine: firstLine,
            blob: searchFold(blobSource),
            songKey: HistoryStore.songKey(ccli: song.ccliNumber, title: song.title, source: source),
            sourceFormat: source,
            webHost: song.webURL?.host() ?? "",
            foldedTitle: searchFold(song.title)
        )
    }

    func buildMediaAndSessions() -> (media: [MediaIndexEntry], sessions: [SessionIndexEntry]) {
        let modelContext = makeContext()
        let media = ((try? modelContext.fetch(FetchDescriptor<MediaItem>())) ?? []).map {
            MediaIndexEntry(id: $0.id, name: $0.name, mediaType: $0.mediaType,
                            folded: searchFold($0.name))
        }
        let sessions = ((try? modelContext.fetch(FetchDescriptor<ServiceSchedule>())) ?? []).map {
            SessionIndexEntry(id: $0.id, name: $0.name, date: $0.date,
                              folded: searchFold($0.name))
        }
        return (media, sessions)
    }

    /// Verse full-text index for ONE translation — ~31k rows, built once per
    /// module and then cached on disk (`VerseIndexCache`).
    ///
    /// For callers already on this actor (tests). The app builds verses in
    /// `SearchIndex.indexVerses`, on a detached task it can cancel.
    func buildVerses(moduleID: UUID) -> (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex) {
        Self.buildVerses(moduleID: moduleID, in: makeContext())
            ?? ([], [], .empty)
    }

    /// nil when the module does not exist, or when `isCancelled` turned true
    /// part-way: a partial index must never be published or saved.
    ///
    /// The check runs per book. Cancelling the task that awaited a detached
    /// walk never reached the walk itself, so switching quickly through
    /// translations stacked several 31 000-verse walks on the store at once.
    nonisolated static func buildVerses(
        moduleID: UUID, in modelContext: ModelContext, isCancelled: () -> Bool = { false }
    ) -> (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex)? {
        var d = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == moduleID })
        d.fetchLimit = 1
        guard let module = (try? modelContext.fetch(d))?.first else { return nil }

        var books: [BookIndexEntry] = []
        var verses: [VerseIndexEntry] = []
        for book in module.books.sorted(by: { $0.bookNumber < $1.bookNumber }) {
            if isCancelled() { return nil }
            var verseCounts: [Int: Int] = [:]
            autoreleasepool {
                // Relationship arrays are UNORDERED — sort, so index position
                // IS canonical Bible order (ranking tie-breaks depend on it).
                for chapter in book.chapters.sorted(by: { $0.chapterNumber < $1.chapterNumber }) {
                    let sortedVerses = chapter.verses.sorted(by: { $0.verseNumber < $1.verseNumber })
                    verseCounts[chapter.chapterNumber] = sortedVerses.map(\.lastNumber).max() ?? 0
                    for verse in sortedVerses {
                        verses.append(VerseIndexEntry(
                            moduleID: moduleID, bookNumber: book.bookNumber,
                            bookName: book.name, chapter: chapter.chapterNumber,
                            verse: verse.verseNumber, text: verse.text,
                            folded: searchFold(verse.text), verseEnd: VerseSpan.end(in: verse.extensionsJSON)
                        ))
                    }
                }
            }
            books.append(BookIndexEntry(
                moduleID: moduleID, bookNumber: book.bookNumber, name: book.name,
                folded: searchFold(book.name),
                abbreviationFolded: searchFold(book.abbreviation),
                chapterCount: book.chapters.count,
                verseCounts: verseCounts
            ))
        }
        return (books, verses, TokenIndex.build(blobs: verses.map(\.folded)))
    }
}

extension SearchIndexBuilder {
    /// One module's verse index from COLUMNS: dictionary-result fetches over
    /// the Core Data bridge (books, then their chapters, then those chapters'
    /// verses), so nothing is instantiated and nothing faults.
    ///
    /// The relationship walk (`buildVerses(moduleID:in:)`) faults every book,
    /// chapter and verse of the module. Measured on a 74 000-song, 129-module
    /// library: 7.4–8.9 s for each 31 000-verse module the first time it was
    /// opened — the walk that switching Bibles kept paying for. Throws for a
    /// store the bridge cannot open (in-memory stores: every test); the caller
    /// then walks. nil when the module is gone or `isCancelled` turned true.
    nonisolated static func buildVersesFromColumns(
        moduleID: UUID, container: ModelContainer, isCancelled: () -> Bool = { false }
    ) throws -> (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex)? {
        let coordinator = try SwiftDataModelBridge.coordinator(for: container)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator

        func rows(_ entity: String, _ properties: [String], _ predicate: NSPredicate) throws -> [NSDictionary] {
            let request = NSFetchRequest<NSDictionary>(entityName: entity)
            request.resultType = .dictionaryResultType
            request.predicate = predicate
            request.includesPendingChanges = false
            let oid = NSExpressionDescription()
            oid.name = "oid"
            oid.expression = NSExpression.expressionForEvaluatedObject()
            oid.expressionResultType = .objectIDAttributeType
            request.propertiesToFetch = properties + [oid]
            return try context.fetch(request)
        }

        var output: (books: [BookIndexEntry], verses: [VerseIndexEntry], tokens: TokenIndex)?
        var failure: Error?
        context.performAndWait {
            do {
                let modules = try rows("BibleModule", ["id"], NSPredicate(format: "id == %@", moduleID as NSUUID))
                guard let moduleOID = modules.first?["oid"] as? NSManagedObjectID else { return }

                struct Book { let number: Int; let name: String; let abbreviation: String }
                var books: [NSManagedObjectID: Book] = [:]
                for r in try rows("BibleBook", ["bookNumber", "name", "abbreviation"],
                                  NSPredicate(format: "module == %@", moduleOID)) {
                    guard let oid = r["oid"] as? NSManagedObjectID else { continue }
                    books[oid] = Book(number: r["bookNumber"] as? Int ?? 0,
                                      name: r["name"] as? String ?? "",
                                      abbreviation: r["abbreviation"] as? String ?? "")
                }
                if isCancelled() { return }

                struct Chapter { let book: NSManagedObjectID; let number: Int }
                var chapters: [NSManagedObjectID: Chapter] = [:]
                if !books.isEmpty {
                    for r in try rows("BibleChapter", ["chapterNumber", "book"],
                                      NSPredicate(format: "book IN %@", Array(books.keys))) {
                        guard let oid = r["oid"] as? NSManagedObjectID,
                              let book = r["book"] as? NSManagedObjectID else { continue }
                        chapters[oid] = Chapter(book: book, number: r["chapterNumber"] as? Int ?? 0)
                    }
                }
                if isCancelled() { return }

                struct Verse { let number: Int; let text: String; let end: Int? }
                var versesByChapter: [NSManagedObjectID: [Verse]] = [:]
                if !chapters.isEmpty {
                    for r in try rows("BibleVerse", ["verseNumber", "text", "chapter", "extensionsJSON"],
                                      NSPredicate(format: "chapter IN %@", Array(chapters.keys))) {
                        guard let chapter = r["chapter"] as? NSManagedObjectID else { continue }
                        versesByChapter[chapter, default: []].append(
                            Verse(number: r["verseNumber"] as? Int ?? 0, text: r["text"] as? String ?? "",
                                  end: VerseSpan.end(in: r["extensionsJSON"] as? String)))
                    }
                }
                if isCancelled() { return }

                // The same shape and order as the walk: books by number,
                // chapters by number, verses by number — index position IS
                // canonical Bible order.
                var chaptersByBook: [NSManagedObjectID: [(oid: NSManagedObjectID, number: Int)]] = [:]
                for (oid, c) in chapters { chaptersByBook[c.book, default: []].append((oid, c.number)) }

                var bookEntries: [BookIndexEntry] = []
                var verseEntries: [VerseIndexEntry] = []
                verseEntries.reserveCapacity(versesByChapter.values.reduce(0) { $0 + $1.count })
                for (bookOID, book) in books.sorted(by: { $0.value.number < $1.value.number }) {
                    var verseCounts: [Int: Int] = [:]
                    let bookChapters = (chaptersByBook[bookOID] ?? []).sorted { $0.number < $1.number }
                    for chapter in bookChapters {
                        let sorted = (versesByChapter[chapter.oid] ?? []).sorted { $0.number < $1.number }
                        verseCounts[chapter.number] = sorted.map { max($0.number, $0.end ?? 0) }.max() ?? 0
                        for verse in sorted {
                            verseEntries.append(VerseIndexEntry(
                                moduleID: moduleID, bookNumber: book.number, bookName: book.name,
                                chapter: chapter.number, verse: verse.number, text: verse.text,
                                folded: searchFold(verse.text), verseEnd: verse.end))
                        }
                    }
                    bookEntries.append(BookIndexEntry(
                        moduleID: moduleID, bookNumber: book.number, name: book.name,
                        folded: searchFold(book.name),
                        abbreviationFolded: searchFold(book.abbreviation),
                        chapterCount: bookChapters.count,
                        verseCounts: verseCounts))
                }
                output = (bookEntries, verseEntries, .empty)
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
        guard var built = output, !isCancelled() else { return nil }
        built.tokens = TokenIndex.build(blobs: built.verses.map(\.folded))
        return built
    }
}
