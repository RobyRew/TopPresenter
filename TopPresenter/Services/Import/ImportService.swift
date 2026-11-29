//
//  ImportService.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import Foundation
import SwiftData
import Synchronization

/// Central service that coordinates all import operations.
/// Uses the importer registry pattern to support multiple formats modularly.
final class ImportService {
    // MARK: - Importer Registries

    /// Fresh importer per import (nonisolated factory). The XML importers carry
    /// mutable parser state, so SHARED instances were a latent data race —
    /// a new instance per call is correct and lets imports run off-main.
    /// Add new importers here to support additional formats.
    nonisolated private static func makeBibleImporter(for format: SupportedBibleFormat) -> (any BibleImporter)? {
        switch format {
        case .topPresenter: return TopPresenterBibleImporter()
        case .osisXML: return OSISBibleImporter()
        case .zefaniaXML: return ZefaniaBibleImporter()
        case .mySword: return MySwordBibleImporter()
        case .usfm: return USFMBibleImporter()
        case .unboundBible: return UnboundBibleImporter()
        }
    }

    /// Fresh importer per import, exactly like `makeBibleImporter`.
    ///
    /// This replaced a SHARED dictionary of long-lived importer instances. The
    /// Bible side had already learned why that is wrong — the XML importers
    /// carry mutable parser state, so sharing one across concurrent imports is
    /// a latent data race — and the song side had the identical bug sitting
    /// there unnoticed. A new instance per call is correct AND is what lets
    /// song imports run off the main actor.
    nonisolated private static func makeSongImporter(for format: SupportedSongFormat) -> (any SongImporter)? {
        switch format {
        case .topPresenterJSON: return TopPresenterSongImporter()
        case .openSongXML: return OpenSongImporter()
        case .openLyricsXML: return OpenLyricsImporter()
        case .chordPro: return ChordProImporter()
        case .plainText: return PlainTextSongImporter()
        case .powerPoint: return PowerPointSongImporter()
        }
    }

    // MARK: - Bible Import

    /// Import a Bible file in the specified format
    /// What to do when a Bible with the same code is already in the library.
    nonisolated enum BibleConflictResolution: Equatable, Sendable {
        case ask          // surface a BibleConflict for the UI to resolve
        case replace      // delete existing, import fresh
        case merge        // fill in missing books/chapters/verses
        case keepBoth     // import as a separate module (disambiguated name)
        case cancel       // skip
    }

    /// Thrown by `importBible(resolution: .ask)` when a same-code module exists,
    /// so the UI can present the Replace/Merge/Keep-both/Cancel dialog.
    struct BibleConflict: Error, Sendable {
        let code: String
        let existingName: String
        let existingVerses: Int
        let incomingName: String
        let incomingVerses: Int
    }

    /// Cancelled by the user — callers should ignore silently.
    struct BibleImportCancelled: Error, Sendable {}

    /// Finds an already-imported module by code (case-insensitive abbreviation).
    nonisolated static func existingBibleModule(code: String, modelContext: ModelContext) -> BibleModule? {
        let needle = code.lowercased()
        guard !needle.isEmpty else { return nil }
        let all = (try? modelContext.fetch(FetchDescriptor<BibleModule>())) ?? []
        return all.first { $0.abbreviation.lowercased() == needle }
    }

    /// What actually happened, so a caller can report "3 imported, 2 already in
    /// the library" instead of a bare count that hides a silent double-import.
    nonisolated enum BibleImportAction: Sendable, Equatable {
        case imported
        case skippedDuplicate(matchedOn: String)
        case replaced
        case merged
    }

    /// What an import produced, with nothing in it that belongs to a context.
    ///
    /// This is what lets the whole import run somewhere else: `BibleImportOutcome`
    /// carries a `BibleModule`, so it can never leave the context that made it,
    /// and that single fact pinned the work to the caller's isolation. Callers
    /// only ever wanted the name and the verdict.
    nonisolated struct BibleImportSummary: Sendable, Equatable {
        let moduleName: String
        let action: BibleImportAction
    }

    /// Not Sendable: it carries a `BibleModule`, which belongs to the context
    /// it was made in. It crosses back to the caller's isolation the same way
    /// the bare module always did.
    nonisolated struct BibleImportOutcome {
        let module: BibleModule
        let action: BibleImportAction
    }

    /// Identity WITHOUT touching the object graph — stored attributes only.
    ///
    /// `identityMatch` only ever reads these four, and `differences(from:)` —
    /// the sole consumer of the expensive fields — runs for the ONE candidate
    /// that already matched. Building the FULL identity for every module up
    /// front walked every chapter and every verse of all of them: with thirteen
    /// Bibles loaded, importing a fourteenth faulted several hundred thousand
    /// objects before doing any work at all. A sample of a live import put 28%
    /// of main-thread time in here, and it grew with the library.
    nonisolated static func cheapIdentity(of module: BibleModule) -> BibleIdentity {
        BibleIdentity(contentID: module.contentID,
                      abbreviation: module.abbreviation,
                      language: module.language,
                      name: module.name)
    }

    nonisolated static func cheapIdentity(of result: BibleImportResult) -> BibleIdentity {
        BibleIdentity(contentID: result.contentID,
                      abbreviation: result.abbreviation,
                      language: result.language,
                      name: result.moduleName)
    }

    /// The identity of a module already in the library. EXPENSIVE — walks the
    /// whole chapter/verse graph. Only ever for a module that already matched.
    nonisolated static func identity(of module: BibleModule) -> BibleIdentity {
        var verses = 0
        var shape: [String] = []
        for book in module.books.sorted(by: { $0.bookNumber < $1.bookNumber }) {
            for chapter in book.sortedChapters {
                verses += chapter.verses.count
                shape.append("\(book.bookNumber).\(chapter.chapterNumber).\(chapter.verses.count)")
            }
        }
        let anchors = anchorVerses.map { book, chapter, verse -> String in
            module.books.first { $0.bookNumber == book }?
                .chapters.first { $0.chapterNumber == chapter }?
                .verses.first { $0.verseNumber == verse }?.text ?? ""
        }
        return BibleIdentity(
            contentID: module.contentID,
            abbreviation: module.abbreviation,
            language: module.language,
            name: module.name,
            bookCount: module.books.count,
            verseCount: verses,
            contentDigest: contentDigest(shape: shape, anchors: anchors)
        )
    }

    /// The identity of a module about to be imported.
    nonisolated static func identity(of result: BibleImportResult) -> BibleIdentity {
        var shape: [String] = []
        for book in result.books.sorted(by: { $0.bookNumber < $1.bookNumber }) {
            for chapter in book.chapters.sorted(by: { $0.chapterNumber < $1.chapterNumber }) {
                shape.append("\(book.bookNumber).\(chapter.chapterNumber).\(chapter.verses.count)")
            }
        }
        let anchors = anchorVerses.map { book, chapter, verse -> String in
            result.books.first { $0.bookNumber == book }?
                .chapters.first { $0.chapterNumber == chapter }?
                .verses.first { $0.verseNumber == verse }?.text ?? ""
        }
        return BibleIdentity(
            contentID: result.contentID,
            abbreviation: result.abbreviation,
            language: result.language,
            name: result.moduleName,
            bookCount: result.books.count,
            verseCount: verseCount(of: result),
            contentDigest: contentDigest(shape: shape, anchors: anchors)
        )
    }

    /// Three verses that exist in essentially every edition — Genesis 1:1,
    /// Psalm 23:1 and John 3:16. They tell two structurally identical modules
    /// apart (a revised translation) without digesting 31 000 verses; the shape
    /// tells apart everything else.
    nonisolated private static let anchorVerses = [(1, 1, 1), (19, 23, 1), (43, 3, 16)]

    nonisolated private static func contentDigest(shape: [String], anchors: [String]) -> String {
        ContentFingerprint.digest(of: shape.joined(separator: ",")
            + "\u{1}" + anchors.joined(separator: "\u{1}"))
    }

    /// nonisolated(nonsending): runs on the CALLER's isolation and operates only
    /// on the passed context — call it from the main actor with the main context
    /// (single-file UI imports) or from BackgroundImportActor with ITS context
    /// (batch imports, fully off-main). Never mix contexts across isolations.
    /// How many inserted rows to let pile up before saving during a Bible
    /// import.
    ///
    /// Every save past CoreData's prune threshold costs a WAL checkpoint and a
    /// vacuum, both under an exclusive store lock, so saves are the thing to be
    /// stingy with — but letting the whole Bible accumulate is the giant
    /// transaction that made deleting hurt. 20 000 puts a real Bible at two or
    /// three saves.
    nonisolated static let saveEveryRows = 20_000

    /// Kill switch for the Core Data fast path in `importBible`.
    ///
    /// Off means every Bible is written the way it was before `BibleBulkWriter`
    /// existed — slower, and otherwise identical. It is here for two reasons:
    /// so a store that turns out to disagree with the bridge can be worked
    /// around without shipping a build, and so `BibleBulkWriterTests` can import
    /// the same file down both paths and compare the rows field by field.
    nonisolated private static let bulkWriterEnabled = Mutex<Bool>(true)

    nonisolated static var usesBulkBibleWriter: Bool {
        get { bulkWriterEnabled.withLock { $0 } }
        set { bulkWriterEnabled.withLock { $0 = newValue } }
    }

    /// Import one Bible on a context of its OWN, detached from every actor.
    ///
    /// A sample of a live import found `NSManagedObjectContext.performAndWait`
    /// and `BibleVerse.chapter.setter` running on the MAIN THREAD, through
    /// `BackgroundImportActor` — 35 000 of 40 000 main-thread samples. A
    /// `nonisolated async` function runs on its CALLER's executor, so being
    /// "off the main actor" is not something the callee can assert; it is
    /// decided by whoever calls it, all the way up. `Task.detached` has no
    /// isolation to inherit, which is the one way to be certain.
    ///
    /// A fresh context per file also keeps the pending-object graph from one
    /// Bible out of the next one's, and nothing observes it, so autosave is
    /// pure overhead across a 31 000-row insert.
    nonisolated static func importBibleDetached(
        fileURL: URL,
        format: SupportedBibleFormat,
        container: ModelContainer,
        resolution: BibleConflictResolution = .keepBoth,
        progressHandler: (@MainActor @Sendable (Double, String) -> Void)? = nil
    ) async throws -> BibleImportSummary {
        try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let outcome = try await importBible(fileURL: fileURL, format: format,
                                                modelContext: context,
                                                resolution: resolution,
                                                progressHandler: progressHandler)
            return BibleImportSummary(moduleName: outcome.module.name, action: outcome.action)
        }.value
    }

    nonisolated static func importBible(
        fileURL: URL,
        format: SupportedBibleFormat,
        modelContext: ModelContext,
        resolution: BibleConflictResolution = .keepBoth,
        progressHandler: (@MainActor @Sendable (Double, String) -> Void)? = nil
    ) async throws -> BibleImportOutcome {
        guard let importer = makeBibleImporter(for: format) else {
            throw BibleImportError.unsupportedFormat(format.displayName)
        }

        await progressHandler?(0.1, String(localized: "Reading file...", comment: "Import progress"))

        // Start accessing security-scoped resource
        let accessing = fileURL.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let result = try await importer.parse(fileURL: fileURL)

        // ── Duplicate handling ──
        //
        // Two questions, not one. "Is this already here?" is answered by
        // DuplicateResolver's ladder — contentID, then abbreviation + language,
        // then the name when there is no abbreviation. Only if the answer is
        // "yes, and it has CHANGED" does the conflict resolution below apply.
        //
        // Identical content short-circuits regardless of `resolution`, because
        // re-dropping a file already in the library is not a conflict and no
        // answer to a conflict dialog is the right response to it. This is what
        // makes importing the same file twice a no-op.
        let existingModules = (try? modelContext.fetch(FetchDescriptor<BibleModule>())) ?? []
        // Two phases on purpose. The cheap pass reads stored attributes only and
        // decides WHETHER anything matches; the expensive graph walk then runs
        // for at most one module, to decide how. A genuinely new Bible — the
        // common case — now walks nothing at all.
        let incomingCheap = cheapIdentity(of: result)
        // EVERY module that might be the same translation, not only the first.
        // A "Keep both" copy used to carry the original's contentID, and only
        // the first cheap match was compared — so a file identical to the copy
        // was never recognised, and every re-import added one more copy.
        let candidates = existingModules.indices.filter {
            incomingCheap.identityMatch(with: cheapIdentity(of: existingModules[$0])) != nil
        }
        var verdict: DuplicateVerdict = .unique
        if !candidates.isEmpty {
            func rank(_ v: DuplicateVerdict) -> Int {
                switch v {
                case .identical: return 3
                case .sameIdentityDifferentContent: return 2
                case .probable: return 1
                case .unique: return 0
                }
            }
            let incomingFull = identity(of: result)
            for index in candidates {
                let v = DuplicateResolver.verdict(for: incomingFull,
                                                  against: [identity(of: existingModules[index])])
                    .reindexed(to: index)
                if rank(v) > rank(verdict) { verdict = v }
                if rank(verdict) == 3 { break }
            }
        }
        if case .identical(let match) = verdict {
            await progressHandler?(1.0, String(localized: "Already in the library", comment: "Import progress"))
            return BibleImportOutcome(module: existingModules[match.existingIndex],
                                      action: .skippedDuplicate(matchedOn: match.matchedOn))
        }

        var resolvedName = result.moduleName
        /// The module a `.replace` removes — AFTER the new one is written.
        var replacing: UUID?
        var freshContentID = false
        switch verdict {
        case .sameIdentityDifferentContent(let match):
            let existing = existingModules[match.existingIndex]
            switch resolution {
            case .ask:
                throw BibleConflict(
                    code: result.abbreviation,
                    existingName: existing.name,
                    existingVerses: verseCount(of: existing),
                    incomingName: result.moduleName,
                    incomingVerses: verseCount(of: result)
                )
            case .cancel:
                throw BibleImportCancelled()
            case .merge:
                await progressHandler?(0.5, String(localized: "Merging...", comment: "Import progress"))
                mergeBible(result, into: existing, modelContext: modelContext)
                try modelContext.save()
                await progressHandler?(1.0, String(localized: "Complete!", comment: "Import progress"))
                return BibleImportOutcome(module: existing, action: .merged)
            case .replace:
                // Deleting first and writing second left the library with NO
                // copy of the translation whenever the write failed — and the
                // in-memory cascade faulted all 31 000 verses to do it.
                replacing = existing.id
            case .keepBoth:
                resolvedName = uniqueModuleName(result.moduleName, modelContext: modelContext)
                freshContentID = true
            }
        case .probable:
            // Only a shared NAME (neither has an abbreviation): a different
            // translation. Replacing or merging into it would destroy or graft
            // into the wrong Bible, so it is imported beside it.
            resolvedName = uniqueModuleName(result.moduleName, modelContext: modelContext)
        case .unique, .identical:
            break
        }

        await progressHandler?(0.5, String(localized: "Importing books...", comment: "Import progress"))

        // Correct an obviously-wrong declared language from the verse-text script
        // (e.g. a Greek/Hebrew module mistakenly tagged "ro"). Latin scripts are
        // left untouched. Heals mislabeled files on (re-)import.
        let langSample = result.books.first?.chapters.first?.verses.prefix(8)
            .map(\.text).joined(separator: " ") ?? ""
        let correctedLanguage = BibleLanguageDetection.refine(declared: result.language, sample: langSample)
        let correctedLanguageName = correctedLanguage == result.language
            ? result.languageName
            : BibleLanguageNames.name(for: correctedLanguage)

        // Create SwiftData models
        let module = BibleModule(
            name: resolvedName,
            abbreviation: result.abbreviation,
            language: correctedLanguage,
            // E2 — the file's own claim wins; the format being read is only the
            // fallback, for sources that cannot carry provenance at all.
            sourceFormat: result.sourceFormat ?? format.rawValue,
            moduleDescription: result.description,
            versification: result.versification,
            canon: result.canon,
            nameLocal: result.nameLocal,
            languageName: correctedLanguageName,
            copyright: result.copyright,
            aboutText: result.about,
            textSource: result.textSource,
            year: result.year,
            direction: result.direction,
            hasWordsOfChrist: result.hasWordsOfChrist,
            hasStrongs: result.hasStrongs,
            incomplete: result.incomplete,
            extensionsJSON: result.extensionsJSON,
            // Keep the incoming identity when the file states one, so the same
            // module landing in two libraries stays one module.
            // A kept-both copy is a different module and gets an identity of its own.
            contentID: result.contentID.isEmpty || freshContentID ? UUID().uuidString : result.contentID
        )
        let totalBooks = result.books.count

        // ── The fast path ──
        //
        // `BibleBulkWriter` writes the same rows through Core Data instead of
        // SwiftData: 37 000 verses/s against 4 982, which is 0.8s per
        // translation instead of 6.2s and turns a seventy-Bible library from
        // eight minutes into one.
        //
        // Everything about it is declinable. An in-memory store (every test), a
        // schema the bridge cannot map, a model the store rejects — all throw,
        // and the SwiftData loop below runs exactly as it always has. The writer
        // commits in one transaction, so a failure leaves nothing behind and
        // falling back cannot double-write a book.
        //
        // `module` above was built but NOT inserted. If the bulk path takes it,
        // that object is discarded and the real one is fetched back from the
        // store; a module this context had already materialised would keep its
        // `books` relationship cached as empty for the rest of its life.
        var bulkWritten: BibleModule?
        /// The writer committed its transaction. From here the rows ARE in the
        /// store, and falling back to the SwiftData loop would write the whole
        /// Bible a second time.
        var bulkCommitted = false
        do {
            guard usesBulkBibleWriter else { throw BulkWriterDisabled() }
            // Commit whatever is pending — a `.replace` deletion, most of all —
            // so the second connection reads the same store this one sees.
            if modelContext.hasChanges { try modelContext.save() }

            let moduleID = module.id
            _ = try BibleBulkWriter.write(
                module: BibleBulkWriter.ModuleFields(module),
                books: result.books,
                container: modelContext.container,
                onBookFinished: { index, importBook in
                    guard let progressHandler else { return }
                    let progress = 0.5 + (Double(index + 1) / Double(max(totalBooks, 1))) * 0.4
                    let name = importBook.name
                    Task { @MainActor in
                        let text = String(localized: "Importing \(name)...", comment: "Import progress")
                        progressHandler(progress, text)
                    }
                }
            )
            bulkCommitted = true
            var descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == moduleID })
            descriptor.fetchLimit = 1
            let fetched = try modelContext.fetch(descriptor).first

            // `@Query` re-runs when a SwiftData context saves. The rows above
            // were written through a different coordinator, which posts nothing
            // SwiftData listens to — so without a real save here the new Bible
            // would sit in the store, fetchable, and simply not appear in the
            // library until the next launch.
            //
            // Stamping the import date is that save. It is not a trick: this IS
            // when this library imported the module, and one attribute on one
            // row is the smallest honest way to say so. Do not remove it because
            // the value looks redundant.
            fetched?.importDate = Date()
            bulkWritten = fetched
        } catch {
            if bulkCommitted { throw error }
            BibleBulkWriter.noteDecline(error)
        }
        if bulkCommitted, bulkWritten == nil {
            // Written, but not readable back on this context — refuse rather
            // than write it again through the fallback.
            throw CocoaError(.fileReadUnknown)
        }

        let wroteInBulk = bulkWritten != nil
        if !wroteInBulk { modelContext.insert(module) }

        // Rows written since the last save. See the save below for why this is
        // counted rather than saving per book.
        var pendingRows = 0

        // The fallback saves every `saveEveryRows` rows, so a failure part-way
        // used to leave a module with only some of its books committed — and a
        // re-import then matched it as "the same translation, different content"
        // and added a copy. A failure takes the partial module back out.
        do {
        for (index, importBook) in result.books.enumerated() where !wroteInBulk {
            if Task.isCancelled { throw CancellationError() }
            // autoreleasepool: the chapter/verse loops churn thousands of
            // transient Foundation objects — drain them per book so a whole-Bible
            // import can't balloon the heap (the malloc-corruption crash class).
            autoreleasepool {
                let book = BibleBook(
                    name: importBook.name,
                    bookNumber: importBook.bookNumber,
                    testament: importBook.testament,
                    nameEnglish: importBook.nameEnglish,
                    abbreviation: importBook.abbreviation,
                    abbreviationEnglish: importBook.abbreviationEnglish,
                    expectedChapters: importBook.expectedChapters,
                    introduction: importBook.introduction ?? "",
                    extensionsJSON: importBook.extensionsJSON
                )
                book.module = module

                for importChapter in importBook.chapters {
                    let chapter = BibleChapter(
                        chapterNumber: importChapter.chapterNumber,
                        headingsJSON: BibleRichData.encode(importChapter.headings),
                        extensionsJSON: importChapter.extensionsJSON
                    )
                    chapter.book = book

                    for importVerse in importChapter.verses {
                        let verse = BibleVerse(
                            verseNumber: importVerse.verseNumber,
                            text: importVerse.text,
                            runsJSON: BibleRichData.encode(importVerse.runs),
                            footnotesJSON: BibleRichData.encode(importVerse.footnotes),
                            crossRefsJSON: BibleRichData.encode(importVerse.crossReferences),
                            hasWordsOfChrist: importVerse.hasWordsOfChrist,
                            gloss: importVerse.gloss,
                            poetryIndent: importVerse.poetryIndent,
                            extensionsJSON: importVerse.extensionsJSON
                        )
                        verse.chapter = chapter
                        pendingRows += 1
                    }
                    pendingRows += 1
                }
                pendingRows += 1
            }

            // Chunked persistence — but chunked by ROW COUNT, not per book.
            //
            // This used to save after every book: 66 saves for one Bible, 4 600
            // for a library of seventy. Every save on a store past CoreData's
            // prune threshold drags a `wal_checkpoint(TRUNCATE)` and an
            // `incremental_vacuum` behind it, and a TRUNCATE checkpoint takes an
            // EXCLUSIVE lock on the store — so each one stalls the main thread
            // the next time it reads. That is the wall of PostSaveMaintenance
            // lines in the console, and it is why importing stayed slow after
            // the work moved off the main thread.
            //
            // Books are also wildly uneven — Psalms is 2 461 verses, Obadiah is
            // 21 — so "per book" was never a sensible unit of work anyway. At
            // 20 000 rows a Bible saves two or three times instead of 66, and
            // the pending graph still stays small enough not to bring back the
            // heap trouble the autoreleasepool above is there for.
            if pendingRows >= saveEveryRows {
                try modelContext.save()
                pendingRows = 0
            }

            let progress = 0.5 + (Double(index + 1) / Double(totalBooks)) * 0.4
            await progressHandler?(progress, String(localized: "Importing \(importBook.name)...", comment: "Import progress"))
        }

        await progressHandler?(0.95, String(localized: "Saving...", comment: "Import progress"))
        if modelContext.hasChanges { try modelContext.save() }
        } catch {
            if !wroteInBulk {
                let partialID = module.id
                modelContext.rollback()
                try? modelContext.delete(model: BibleModule.self, where: #Predicate { $0.id == partialID })
                try? modelContext.save()
            }
            throw error
        }
        // The new module is stored; only now does the one it replaces go — as
        // SQL, without faulting its verses. If this fails the operator has both
        // editions, which loses nothing.
        if let replacing {
            try? modelContext.delete(model: BibleModule.self, where: #Predicate { $0.id == replacing })
            try? modelContext.save()
        }
        await progressHandler?(1.0, String(localized: "Complete!", comment: "Import progress"))

        return BibleImportOutcome(module: bulkWritten ?? module,
                                  action: replacing != nil ? .replaced : .imported)
    }

    /// Total verse count of a parsed result (for the conflict dialog stats).
    nonisolated static func verseCount(of result: BibleImportResult) -> Int {
        result.books.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + $1.verses.count } }
    }

    nonisolated static func verseCount(of module: BibleModule) -> Int {
        module.books.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + $1.verses.count } }
    }

    /// Disambiguated name when keeping both ("Name", "Name (2)", "Name (3)"…).
    nonisolated private static func uniqueModuleName(_ base: String, modelContext: ModelContext) -> String {
        let all = (try? modelContext.fetch(FetchDescriptor<BibleModule>())) ?? []
        let names = Set(all.map { $0.name })
        if !names.contains(base) { return base }
        var n = 2
        while names.contains("\(base) (\(n))") { n += 1 }
        return "\(base) (\(n))"
    }

    /// Fills in only what the existing module is MISSING: new books, new
    /// chapters in existing books, and new verses in existing chapters. Verses
    /// already present are left untouched (the existing copy wins).
    nonisolated private static func mergeBible(_ result: BibleImportResult, into module: BibleModule, modelContext: ModelContext) {
        // Fill in module-level metadata the existing copy is missing.
        if module.aboutText.isEmpty { module.aboutText = result.about }
        if module.copyright.isEmpty { module.copyright = result.copyright }
        if module.textSource.isEmpty { module.textSource = result.textSource }
        if module.nameLocal.isEmpty { module.nameLocal = result.nameLocal }
        if module.languageName.isEmpty { module.languageName = result.languageName }
        if module.year == nil { module.year = result.year }
        if module.versification == nil { module.versification = result.versification }
        if module.canon == nil { module.canon = result.canon }
        if result.hasWordsOfChrist { module.hasWordsOfChrist = true }
        if result.hasStrongs { module.hasStrongs = true }
        if module.extensionsJSON == nil { module.extensionsJSON = result.extensionsJSON }

        var booksByNumber = Dictionary(module.books.map { ($0.bookNumber, $0) }, uniquingKeysWith: { a, _ in a })

        for ib in result.books {
            let book: BibleBook
            if let existing = booksByNumber[ib.bookNumber] {
                book = existing
                if book.introduction.isEmpty, let intro = ib.introduction { book.introduction = intro }
                if book.nameEnglish.isEmpty { book.nameEnglish = ib.nameEnglish }
                if book.abbreviation.isEmpty { book.abbreviation = ib.abbreviation }
            } else {
                book = BibleBook(name: ib.name, bookNumber: ib.bookNumber, testament: ib.testament,
                                 nameEnglish: ib.nameEnglish, abbreviation: ib.abbreviation,
                                 abbreviationEnglish: ib.abbreviationEnglish, expectedChapters: ib.expectedChapters,
                                 introduction: ib.introduction ?? "", extensionsJSON: ib.extensionsJSON)
                book.module = module
                booksByNumber[ib.bookNumber] = book
            }
            var chaptersByNumber = Dictionary(book.chapters.map { ($0.chapterNumber, $0) }, uniquingKeysWith: { a, _ in a })

            for ic in ib.chapters {
                let chapter: BibleChapter
                if let existing = chaptersByNumber[ic.chapterNumber] {
                    chapter = existing
                    if chapter.headingsJSON == nil, let h = ic.headings {
                        chapter.headingsJSON = BibleRichData.encode(h)
                    }
                } else {
                    chapter = BibleChapter(chapterNumber: ic.chapterNumber,
                                           headingsJSON: BibleRichData.encode(ic.headings),
                                           extensionsJSON: ic.extensionsJSON)
                    chapter.book = book
                    chaptersByNumber[ic.chapterNumber] = chapter
                }
                let presentVerses = Set(chapter.verses.map { $0.verseNumber })
                for iv in ic.verses where !presentVerses.contains(iv.verseNumber) {
                    let verse = BibleVerse(
                        verseNumber: iv.verseNumber, text: iv.text,
                        runsJSON: BibleRichData.encode(iv.runs),
                        footnotesJSON: BibleRichData.encode(iv.footnotes),
                        crossRefsJSON: BibleRichData.encode(iv.crossReferences),
                        hasWordsOfChrist: iv.hasWordsOfChrist,
                        gloss: iv.gloss,
                        poetryIndent: iv.poetryIndent,
                        extensionsJSON: iv.extensionsJSON
                    )
                    verse.chapter = chapter
                }
            }
        }
        // The module's content changed under the same id. The verse search
        // index is cached per module and stamped with `importDate`; without a
        // new stamp the merged verses were never searchable.
        module.importDate = Date()
    }

    /// Auto-detect Bible format from file content and extension.
    /// Returns the detected format, or nil if unknown.
    /// nonisolated: pure file inspection (Data/FileManager reads) — called from the
    /// background classification walk (Task.detached), so it must not hop to MainActor.
    /// A decoded window from the head of a file, for format sniffing.
    ///
    /// `String(data:encoding: .utf8)` returns NIL when the byte cut lands inside
    /// a multi-byte character. For Romanian text — ă, î, ș, ț on nearly every
    /// line — whether that happens is pure luck of the offset, so one `.tpsong`
    /// sniffed fine and the next was "not recognised" with no visible reason.
    /// `String(decoding:as:)` substitutes U+FFFD instead of failing.
    ///
    /// The window is also far bigger than the 1–4 KB it replaced: a native file
    /// with a long `aboutText` or copyright block pushed `"books"` / `"versions"`
    /// past the end of the old one, and the marker check then failed on a file
    /// whose extension was right all along.
    nonisolated static func probeHead(_ fileURL: URL, bytes: Int = 64_000) -> String? {
        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { return nil }
        return String(decoding: data.prefix(bytes), as: UTF8.self)
    }

    nonisolated static func detectBibleFormat(fileURL: URL) -> SupportedBibleFormat? {
        let ext = fileURL.pathExtension.lowercased()

        // Check for the native format first (priority format)
        if ext == TopPresenterFormat.bible.fileExtension {
            if let header = probeHead(fileURL) {
                if header.contains("\"TopPresenter Bible\"") || header.contains("\"format\"") && header.contains("\"books\"") {
                    return .topPresenter
                }
            }
        }

        // Check for MySword SQLite databases by extension
        if ext == "mybible" || fileURL.lastPathComponent.lowercased().contains(".bbl.") {
            return .mySword
        }

        // Check for USFM by extension
        if ext == "usfm" || ext == "sfm" {
            return .usfm
        }

        // Check if it's a directory (USFM folder)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory), isDirectory.boolValue {
            // Check if directory contains .usfm files
            if let contents = try? FileManager.default.contentsOfDirectory(at: fileURL, includingPropertiesForKeys: nil) {
                let hasUSFM = contents.contains { url in
                    let e = url.pathExtension.lowercased()
                    return e == "usfm" || e == "sfm"
                }
                if hasUSFM { return .usfm }
            }
            return nil
        }

        // For SQLite files, check by trying to read the header bytes
        if let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) {
            // SQLite files start with "SQLite format 3\000"
            let sqliteHeader = "SQLite format 3"
            if data.count > 16 {
                let headerBytes = String(data: data.prefix(16), encoding: .utf8) ?? ""
                if headerBytes.hasPrefix(sqliteHeader) {
                    return .mySword
                }
            }
        }

        // Read text content for XML and text-based formats
        guard let header = probeHead(fileURL) else { return nil }

        // OSIS XML detection
        if header.contains("<osis") || header.contains("<osisText") || header.contains("osis.xsd") {
            return .osisXML
        }

        // Zefania XML detection
        if header.contains("<XMLBIBLE") || header.contains("<xmlbible") ||
            header.contains("<BIBLEBOOK") || header.contains("zefania") {
            return .zefaniaXML
        }

        // USFM detection (single file with markers)
        if header.contains("\\id ") && (header.contains("\\c ") || header.contains("\\v ")) {
            return .usfm
        }

        // Unbound Bible detection (tab-delimited with # comments)
        let lines = header.components(separatedBy: .newlines)
        var hasComments = false
        var hasTabData = false
        for line in lines.prefix(30) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("#") {
                hasComments = true
                if trimmed.lowercased().contains("columns") { return .unboundBible }
            } else if !trimmed.isEmpty {
                let tabs = trimmed.components(separatedBy: "\t")
                if tabs.count >= 4, let _ = Int(tabs[0]), let _ = Int(tabs[1]) {
                    hasTabData = true
                }
            }
        }
        if hasComments && hasTabData { return .unboundBible }
        if hasTabData && !hasComments {
            // Might be a simple tab-separated Bible
            return .unboundBible
        }

        return nil
    }

    // MARK: - Song Import

    /// Import a single song file
    static func importSong(
        fileURL: URL,
        format: SupportedSongFormat,
        collection: SongCollection,
        modelContext: ModelContext
    ) async throws -> Song {
        guard let importer = makeSongImporter(for: format) else {
            throw SongImportError.invalidFormat(format.displayName)
        }

        let accessing = fileURL.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        let name = fileURL.lastPathComponent
        let results = try await importer.parseAll(fileURL: fileURL).map { r -> SongImportResult in
            var r = r; if r.sourceFile.isEmpty { r.sourceFile = name }; return r
        }
        guard let first = results.first else { throw SongImportError.noSongsFound }
        // A bundle file yields many songs; return the first, create the rest too.
        let song = createSongFromResult(first, collection: collection, modelContext: modelContext)
        for extra in results.dropFirst() {
            _ = createSongFromResult(extra, collection: collection, modelContext: modelContext)
        }
        return song
    }

    /// Import all songs from a directory
    static func importSongsFromDirectory(
        directoryURL: URL,
        format: SupportedSongFormat,
        collectionName: String,
        modelContext: ModelContext,
        progressHandler: ((Double, String) -> Void)? = nil
    ) async throws -> SongCollection {
        guard let importer = makeSongImporter(for: format) else {
            throw SongImportError.invalidFormat(format.displayName)
        }

        let accessing = directoryURL.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                directoryURL.stopAccessingSecurityScopedResource()
            }
        }

        progressHandler?(0.1, String(localized: "Scanning directory...", comment: "Import progress"))

        let collection = SongCollection(
            name: collectionName,
            sourceFormat: format.rawValue
        )
        modelContext.insert(collection)

        let results = try await importer.parseDirectory(directoryURL: directoryURL)

        guard !results.isEmpty else {
            throw SongImportError.noSongsFound
        }

        for (index, result) in results.enumerated() {
            _ = createSongFromResult(result, collection: collection, modelContext: modelContext)

            let progress = 0.1 + (Double(index + 1) / Double(results.count)) * 0.8
            progressHandler?(progress, String(localized: "Importing \(result.title)...", comment: "Import progress"))
        }

        progressHandler?(0.95, String(localized: "Saving...", comment: "Import progress"))
        try modelContext.save()
        progressHandler?(1.0, String(localized: "Complete!", comment: "Import progress"))

        return collection
    }

    /// Import a single song file into a collection
    static func importSingleSongFile(
        fileURL: URL,
        format: SupportedSongFormat,
        collectionName: String,
        modelContext: ModelContext
    ) async throws -> SongCollection {
        guard let importer = makeSongImporter(for: format) else {
            throw SongImportError.invalidFormat(format.displayName)
        }

        let accessing = fileURL.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        // Check if collection already exists
        let descriptor = FetchDescriptor<SongCollection>(
            predicate: #Predicate { $0.name == collectionName }
        )
        let existing = try? modelContext.fetch(descriptor)
        let collection: SongCollection

        if let existingCollection = existing?.first {
            collection = existingCollection
        } else {
            collection = SongCollection(name: collectionName, sourceFormat: format.rawValue)
            modelContext.insert(collection)
        }

        let name = fileURL.lastPathComponent
        let results = try await importer.parseAll(fileURL: fileURL).map { r -> SongImportResult in
            var r = r; if r.sourceFile.isEmpty { r.sourceFile = name }; return r
        }
        guard !results.isEmpty else { throw SongImportError.noSongsFound }
        for result in results {
            _ = createSongFromResult(result, collection: collection, modelContext: modelContext)
        }

        try modelContext.save()
        return collection
    }

    /// Result of a multi-file song import: what worked, what didn't and why.
    nonisolated struct SongBatchResult {
        var collection: SongCollection?
        var importedTitles: [String] = []
        /// Added as an arrangement of a song that was already there.
        var mergedTitles: [String] = []
        /// Replaced a song that was already there.
        var replacedTitles: [String] = []
        /// Not written: already in the library (identical content), or the
        /// policy said skip. With what they matched on, for the summary.
        var skipped: [(title: String, matchedOn: String)] = []
        var failures: [(file: String, reason: String)] = []
        /// Stopped by the operator. What was saved before that stays saved.
        var wasCancelled = false

        /// The part of the result that can leave the actor that produced it.
        ///
        /// `collection` is a `@Model`, so it belongs to the context it was made
        /// in and cannot cross isolation. Nothing outside the importer wanted
        /// it anyway — the coordinator reports titles and failures.
        var sendableSummary: SongImportSummary {
            SongImportSummary(importedTitles: importedTitles,
                              mergedTitles: mergedTitles,
                              replacedTitles: replacedTitles,
                              skipped: skipped.map { .init(title: $0.title, matchedOn: $0.matchedOn) },
                              failures: failures.map { .init(file: $0.file, reason: $0.reason) },
                              wasCancelled: wasCancelled)
        }
    }

    nonisolated struct SongImportSummary: Sendable {
        nonisolated struct Failure: Sendable {
            let file: String
            let reason: String
        }
        nonisolated struct Skip: Sendable {
            let title: String
            let matchedOn: String
        }
        var importedTitles: [String] = []
        var mergedTitles: [String] = []
        var replacedTitles: [String] = []
        var skipped: [Skip] = []
        var failures: [Failure] = []
        var wasCancelled = false
    }

    /// The identity of a parsed song — built the same way as
    /// `songIdentity(of: Song)`, so a file and the song it produced compare equal.
    nonisolated static func songIdentity(of result: SongImportResult) -> SongIdentity {
        func text(_ s: SongImportSection) -> String { s.lines.map(\.text).joined(separator: "\n") }
        let original = result.versions.first(where: \.isOriginal) ?? result.versions.first
        let originalSections = original.map { $0.sections.sorted { $0.order < $1.order }.map(text) }
            ?? result.verses.sorted { $0.order < $1.order }.map(\.text)
        let allLyrics = result.versions.isEmpty
            ? originalSections
            : result.versions.flatMap { $0.sections.sorted { $0.order < $1.order }.map(text) }
        return makeSongIdentity(ccli: result.ccliNumber, title: result.title,
                                originalSections: originalSections, allLyrics: allLyrics,
                                versionCount: max(result.versions.count, 1))
    }

    nonisolated static func songIdentity(of song: Song) -> SongIdentity {
        let originalSections = song.activeVersion.map { $0.sortedSections.map(\.plainText) }
            ?? song.sortedVerses.map(\.text)
        let allLyrics = song.versions.isEmpty
            ? originalSections
            : song.sortedVersions.flatMap { $0.sortedSections.map(\.plainText) }
        return makeSongIdentity(ccli: song.ccliNumber, title: song.title,
                                originalSections: originalSections, allLyrics: allLyrics,
                                versionCount: max(song.versions.count, 1))
    }

    nonisolated private static func makeSongIdentity(ccli: String, title: String, originalSections: [String],
                                                     allLyrics: [String], versionCount: Int) -> SongIdentity {
        let firstLine = originalSections.lazy
            .flatMap { $0.split(separator: "\n", omittingEmptySubsequences: true) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        return SongIdentity(
            ccliNumber: ccli.trimmingCharacters(in: .whitespacesAndNewlines),
            normalizedTitle: normalizedSongKey(title),
            normalizedFirstLine: normalizedSongKey(firstLine),
            versionCount: versionCount,
            sectionCount: originalSections.count,
            lyricsDigest: ContentFingerprint.digest(of: allLyrics.joined(separator: "\n\n")))
    }

    /// Imports any mix of song FILES and/or DIRECTORIES into one collection.
    /// Format is AUTO-DETECTED per file (extension + content sniffing) — no
    /// format picker traps. Per-file failures are collected, not swallowed.
    /// nonisolated(nonsending), like `importBible`: it runs on the CALLER's
    /// isolation and touches only the context it was handed, so
    /// `BackgroundImportActor` can run a whole collection off the main thread.
    ///
    /// Getting here meant making the entire song call graph nonisolated —
    /// `createSongFromResult`, `applyResult`, `appendVersions`,
    /// `normalizedSongKey`, `upsertSongbook`, the importer factory. That is the
    /// refactor, and it is worth it: thousands of inserts on the context that
    /// draws the window is what made the app unusable while songs imported.
    nonisolated static func importSongItems(
        urls: [URL],
        collectionName: String,
        modelContext: ModelContext,
        duplicateResolution: SongDuplicateResolution = .addAsVersion,
        isCancelled: @escaping @Sendable () -> Bool = { false },
        progressHandler: (@Sendable (Double, String) -> Void)? = nil
    ) async -> SongBatchResult {
        var result = SongBatchResult()
        let run = ImportRun()
        // „Colecție nouă…" starts empty, and nothing stopped an import into a
        // collection with no name — a blank row in the collection menu.
        let trimmedName = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        let collectionName = trimmedName.isEmpty
            ? String(localized: "Cântece importate", comment: "Default name for a song collection")
            : trimmedName

        // E6 — the scope has to stay open for the whole import (files are read
        // one at a time, well after this loop) and then actually be CLOSED.
        // The old code opened one per root and closed none: the comment said
        // "kept open until the function ends" and nothing ever ended it, so
        // every folder import leaked a scope for the life of the process.
        var openedRoots: [URL] = []
        defer { for root in openedRoots { root.stopAccessingSecurityScopedResource() } }

        // Expand directories RECURSIVELY (subfolders included); keep the immediate parent for tagging.
        var fileURLs: [(url: URL, parent: URL?)] = []
        for url in urls {
            if url.startAccessingSecurityScopedResource() { openedRoots.append(url) }
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
               isDirectory.boolValue {
                let files = recursiveSongFiles(in: url)
                if files.isEmpty {
                    result.failures.append((url.lastPathComponent, String(localized: "Directorul este gol.", comment: "Import error")))
                }
                for f in files { fileURLs.append((f, f.deletingLastPathComponent())) }
            } else {
                fileURLs.append((url, nil))
            }
        }

        guard !fileURLs.isEmpty else { return result }

        // Duplicates are found by IDENTITY (`SongIdentity`): a CCLI number is
        // certain, the title AND the first line are strong, the title alone is
        // weak. Matching on the title alone merged any two different songs
        // that shared a name — the incoming one became an extra "arrangement"
        // of the other — and re-importing a file added the same arrangement
        // again, because identical content was never recognised.
        var byTitle: [String: [Song]] = [:]
        var byCCLI: [String: Song] = [:]
        var identities: [UUID: SongIdentity] = [:]
        func identity(of song: Song) -> SongIdentity {
            if let known = identities[song.id] { return known }
            let made = songIdentity(of: song)
            identities[song.id] = made
            return made
        }
        func remember(_ song: Song, as known: SongIdentity?) {
            byTitle[normalizedSongKey(song.title), default: []].append(song)
            let ccli = song.ccliNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ccli.isEmpty, byCCLI[ccli] == nil { byCCLI[ccli] = song }
            if let known { identities[song.id] = known }
        }
        func forget(_ song: Song) {
            byTitle[normalizedSongKey(song.title)]?.removeAll { $0.id == song.id }
            let ccli = song.ccliNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            if byCCLI[ccli]?.id == song.id { byCCLI[ccli] = nil }
            identities[song.id] = nil
            run.pendingCollectionMembers.removeAll { $0.id == song.id }
        }
        func collection() -> SongCollection {
            if let existing = result.collection { return existing }
            let descriptor = FetchDescriptor<SongCollection>(
                predicate: #Predicate { $0.name == collectionName }
            )
            let col: SongCollection
            if let found = (try? modelContext.fetch(descriptor))?.first {
                col = found
                for s in col.songs { remember(s, as: nil) }
            } else {
                col = SongCollection(name: collectionName, sourceFormat: "mixed")
                modelContext.insert(col)
            }
            result.collection = col
            return col
        }

        // Saved in CHUNKS. The whole import used to be ONE unsaved transaction
        // until the very end — every song, version and section of a 40 000-song
        // import pending in memory at once, all of it lost if anything failed —
        // and that one save was `try?`, so a failure still reported every song
        // as imported.
        let chunkSize = 500
        var writtenSinceSave = 0
        var savedMarks = (imported: 0, merged: 0, replaced: 0)
        var wroteAnything = false
        func flush() -> Bool {
            if let col = result.collection, !run.pendingCollectionMembers.isEmpty {
                // One assignment instead of thousands of single appends — see
                // `ImportRun.pendingCollectionMembers`.
                col.songs = col.songs + run.pendingCollectionMembers
                run.pendingCollectionMembers.removeAll()
            }
            writtenSinceSave = 0
            guard modelContext.hasChanges else { return true }
            do {
                try modelContext.save()
                wroteAnything = true
                savedMarks = (result.importedTitles.count, result.mergedTitles.count, result.replacedTitles.count)
                return true
            } catch {
                // What this chunk claimed did not happen. Take it back out of
                // the summary, undo it in memory, and say so.
                let lost = (result.importedTitles.count - savedMarks.imported)
                    + (result.mergedTitles.count - savedMarks.merged)
                    + (result.replacedTitles.count - savedMarks.replaced)
                result.importedTitles.removeLast(result.importedTitles.count - savedMarks.imported)
                result.mergedTitles.removeLast(result.mergedTitles.count - savedMarks.merged)
                result.replacedTitles.removeLast(result.replacedTitles.count - savedMarks.replaced)
                modelContext.rollback()
                result.failures.append((
                    String(localized: "\(lost) songs", comment: "Import failure subject"),
                    String(localized: "Could not be saved: \(error.localizedDescription)", comment: "Import error")))
                return false
            }
        }

        var saveFailed = false
        // At most one progress report per 0.1 %: one per FILE was a main-actor
        // hop and a progress-bar redraw for each of 40 000 songs.
        var lastPermille = -1
        fileLoop: for (offset, item) in fileURLs.enumerated() {
            if isCancelled() { result.wasCancelled = true; break }
            let name = item.url.lastPathComponent
            let permille = offset * 1000 / max(fileURLs.count, 1)
            if permille != lastPermille {
                lastPermille = permille
                progressHandler?(
                    Double(offset) / Double(fileURLs.count),
                    String(localized: "Se importă \(name)…", comment: "Import progress")
                )
            }

            guard let format = detectSongFormat(fileURL: item.url) else {
                result.failures.append((name, String(localized: "Format necunoscut (acceptat: TopPresenter/OpenSong/OpenLyrics, ChordPro, TXT, PPTX, PPT).", comment: "Import error")))
                continue
            }
            guard let importer = makeSongImporter(for: format) else {
                result.failures.append((name, String(localized: "Niciun importator pentru acest format.", comment: "Import error")))
                continue
            }

            do {
                // One file may hold many songs (a TopPresenter Song JSON bundle, e.g. the
                // ResurseCrestine per-letter exports). Apply duplicate handling per song.
                let parsedSongs = try await importer.parseAll(fileURL: item.url)
                let col = collection()
                for var parsed in parsedSongs {
                    // Checked per SONG: one bundle can hold thousands.
                    if isCancelled() { result.wasCancelled = true; break fileLoop }
                    if parsed.sourceFile.isEmpty { parsed.sourceFile = name }
                    let incoming = songIdentity(of: parsed)
                    var candidates = byTitle[incoming.normalizedTitle] ?? []
                    if !incoming.ccliNumber.isEmpty, let match = byCCLI[incoming.ccliNumber],
                       !candidates.contains(where: { $0.id == match.id }) {
                        candidates.insert(match, at: 0)
                    }
                    let verdict = DuplicateResolver.bestVerdict(for: incoming, against: candidates.map(identity(of:)))

                    func makeNew() {
                        let song = createSongFromResult(parsed, collection: col,
                                                        modelContext: modelContext, run: run)
                        applyFolderTag(item.parent, to: song)
                        remember(song, as: incoming)
                    }

                    switch verdict {
                    case .unique, .probable:
                        // A shared title and nothing else is not the same song.
                        makeNew()
                        result.importedTitles.append(parsed.title)
                    case .identical(let match):
                        result.skipped.append((parsed.title, match.matchedOn))
                    case .sameIdentityDifferentContent(let match):
                        let existing = candidates[match.existingIndex]
                        switch duplicateResolution {
                        case .addAsVersion:
                            appendVersions(from: parsed, to: existing)
                            identities[existing.id] = nil
                            result.mergedTitles.append(parsed.title)
                        case .replace:
                            forget(existing)
                            modelContext.delete(existing)
                            makeNew()
                            result.replacedTitles.append(parsed.title)
                        case .keepBoth:
                            makeNew()
                            result.importedTitles.append(parsed.title)
                        case .skip:
                            result.skipped.append((parsed.title, match.matchedOn))
                        }
                    }
                    writtenSinceSave += 1
                    if writtenSinceSave >= chunkSize, !flush() {
                        saveFailed = true
                        break fileLoop
                    }
                }
            } catch {
                result.failures.append((name, error.localizedDescription))
            }
        }

        if !saveFailed { _ = flush() }
        if wroteAnything {
            Notification.Name.postLibraryChange(.song)
        }
        progressHandler?(1.0, String(localized: "Gata!", comment: "Import progress"))
        return result
    }

    /// Recursively list regular files under a directory (subfolders included).
    /// Lowercased extensions of every supported song format — used to skip
    /// unrelated files when scanning a folder, so we never try to parse (or read)
    /// e.g. video footage sitting in the same directory tree.
    nonisolated private static let songFileExtensions: Set<String> =
        Set(SupportedSongFormat.allCases.flatMap { $0.fileExtensions.map { $0.lowercased() } })

    nonisolated private static func recursiveSongFiles(in dir: URL) -> [URL] {
        var out: [URL] = []
        let keys: Set<URLResourceKey> = [.isRegularFileKey]
        if let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) {
            for case let f as URL in en {
                // Same rule as the Bible/Song walk: the selected folder plus at
                // most TWO subfolder levels (enumerator level 1 = direct child).
                if en.level > 3 { en.skipDescendants(); continue }
                guard songFileExtensions.contains(f.pathExtension.lowercased()) else { continue }
                if (try? f.resourceValues(forKeys: keys))?.isRegularFile == true {
                    out.append(f)
                }
            }
        }
        return out.sorted { $0.path < $1.path }
    }

    /// Tag a song with its immediate folder name (folder structure → searchable tags/themes).
    nonisolated private static func applyFolderTag(_ parent: URL?, to song: Song) {
        guard let parent else { return }
        let folder = parent.lastPathComponent
        guard !folder.isEmpty else { return }
        var themes = song.themes
        if !themes.contains(folder) { themes.append(folder); song.themes = themes }
        if song.tags.isEmpty {
            song.tags = folder
        } else if !song.tags.contains(folder) {
            song.tags += ", \(folder)"
        }
    }

    /// Auto-detect song format from file content
    /// nonisolated: pure file inspection — see detectBibleFormat.
    nonisolated static func detectSongFormat(fileURL: URL) -> SupportedSongFormat? {
        let ext = fileURL.pathExtension.lowercased()

        // PowerPoint files
        if ext == "pptx" || ext == "ppt" {
            return .powerPoint
        }
        // ChordPro by extension
        if ["cho", "crd", "chordpro", "chopro"].contains(ext) {
            return .chordPro
        }

        // `.json` is not a TopPresenter format. The native documents have their
        // own extensions, and the content probe below claimed every `.json` it
        // was shown — including a legacy `.json` BIBLE, whose chapters contain
        // "verses". One of those used to be imported as a song and fail with
        // "No song or songs key", which says nothing an operator can act on.
        //
        // Refusing here is what routes it to `ImportPlanModel.unsupportedReason`
        // and its actual answer: "TopPresenter files use their own extensions
        // now. Re-export it, or rename it."
        if ext == "json" { return nil }

        guard let content = probeHead(fileURL) else { return nil }

        // The native song document (one song) or collection (a bundle).
        let nativeSongExtensions = [TopPresenterFormat.song.fileExtension,
                                    TopPresenterFormat.songCollection.fileExtension]
        if nativeSongExtensions.contains(ext) || content.contains("\"format\"") {
            if content.contains("TopPresenter Song") || content.contains("\"versions\"") || content.contains("\"verses\"") {
                return .topPresenterJSON
            }
        }
        if content.contains("<song") && (content.contains("openlyrics") || content.contains("OpenLyrics")) {
            return .openLyricsXML
        } else if content.contains("<song") && (content.contains("<lyrics>") || content.contains("<title>")) {
            return .openSongXML
        }
        // ChordPro by content (directives)
        if content.contains("{title:") || content.contains("{t:") || content.contains("{start_of_") {
            return .chordPro
        }
        // Plain text fallback
        if ext == "txt" {
            return .plainText
        }

        return nil
    }

    // MARK: - Private Helpers

    nonisolated private static func createSongFromResult(
        _ result: SongImportResult,
        collection: SongCollection,
        modelContext: ModelContext,
        run: ImportRun? = nil
    ) -> Song {
        let song = Song(
            title: result.title,
            author: result.author,
            copyright: result.copyright,
            ccliNumber: result.ccliNumber,
            key: result.key,
            tempo: result.tempo,
            songNumber: result.songNumber,
            tags: result.tags
        )
        if let run {
            // Attached to the collection in one go once the run finishes.
            run.pendingCollectionMembers.append(song)
            modelContext.insert(song)
        } else {
            song.collection = collection
        }
        applyResult(result, to: song, modelContext: modelContext, run: run)
        return song
    }

    /// Apply a parsed GOAT result onto a song: set every scalar field, then CLEAR its
    /// existing version graph + verse cache and rebuild them. Used by import (on a fresh
    /// song) and by the song editor's Cancel-revert (rebuild from an open snapshot).
    ///
    /// The two callers want opposite things from identity and time, so they say
    /// which they are:
    ///
    /// - `preservesTimestamps` — a REVERT must leave `modifiedDate` exactly as
    ///   it was, because cancelling changed nothing. An import leaves the
    ///   receiving song's own timestamp alone (for a new song, when it was
    ///   created here) rather than adopting the sender's.
    /// - `preservingVersionIDs` — the rebuild mints fresh UUIDs, which orphans
    ///   every `SessionItemPayload.versionID` pointing at an arrangement (E5).
    ///   For a revert the versions are the SAME versions, so their ids are
    ///   restored by order; for a real import they are genuinely new.
    nonisolated static func applyResult(
        _ result: SongImportResult,
        to song: Song,
        modelContext: ModelContext,
        preservesTimestamps: Bool = false,
        preservingVersionIDs: Bool = false,
        run: ImportRun? = nil
    ) {
        // Snapshot identity BEFORE the graph is torn down.
        let previousModifiedDate = song.modifiedDate
        let previousVersionIDs: [(order: Int, id: UUID)] = preservingVersionIDs
            ? song.versions.sorted { $0.order < $1.order }.map { ($0.order, $0.id) }
            : []
        song.title = result.title
        song.author = result.author
        song.copyright = result.copyright
        song.ccliNumber = result.ccliNumber
        song.key = result.key
        song.tempo = result.tempo
        song.songNumber = result.songNumber
        song.tags = result.tags
        song.titles = result.titles
        song.language = result.language
        song.themes = result.themes
        song.style = result.style
        // E4 — the top-level number when the file states one; the songbook's
        // only as the fallback, so a song with a number and no songbook keeps it.
        song.songbookNumber = result.songbookNumber ?? result.songbook?.number ?? ""
        song.authorWords = result.authorWords
        song.authorMusic = result.authorMusic
        song.authorTranslation = result.authorTranslation
        song.notes = result.notes
        song.verified = result.verified
        if !result.sourceFile.isEmpty { song.sourceFile = result.sourceFile }
        song.extensionsJSON = result.extensionsJSON
        song.media = result.media.map {
            SongMediaRef(role: $0.role, kind: $0.kind, filename: $0.filename, bookmark: $0.bookmark)
        }
        if let sb = result.songbook, !sb.name.isEmpty {
            song.songbook = upsertSongbook(sb, modelContext: modelContext, run: run)
        }

        // Clear the existing graph (cascade deletes sections) before rebuilding.
        // DETACH first: a deleted object stays in the relationship until the
        // save, and everything below reads `song.versions` — the original
        // could otherwise resolve to the version being deleted, which is
        // exactly what happened when a revert reused its id.
        let oldVersions = song.versions
        let oldVerses = song.verses
        song.versions = []
        song.verses = []
        for v in oldVersions { modelContext.delete(v) }
        for verse in oldVerses { modelContext.delete(verse) }

        let builtVersions = makeVersions(from: result)
        // E5 — restore the previous identities so anything referencing an
        // arrangement (a session's `versionID`, a history entry) still resolves
        // after a revert. Only by matching order, and only when the counts
        // match: if the edit added or removed an arrangement, position no
        // longer means the same thing and guessing would be worse than a fresh id.
        if preservingVersionIDs, previousVersionIDs.count == builtVersions.count {
            for (built, previous) in zip(builtVersions.sorted { $0.order < $1.order },
                                         previousVersionIDs) {
                built.id = previous.id
            }
        }
        for v in builtVersions { v.song = song }
        // GOAT "original": true wins; else finalize picks first-with-songbook.
        if result.versions.count == builtVersions.count,
           let idx = result.versions.firstIndex(where: { $0.isOriginal }) {
            song.originalVersionID = builtVersions[idx].id.uuidString
        }
        finalizeVersionMetadata(for: song)

        // Flatten the ORIGINAL — chosen just above — not the first version.
        song.rebuildFlattenedCache(in: modelContext)
        // Cancelling an edit changed nothing, so it must not look like an edit.
        // A real import deliberately does NOT take `result.modifiedDate`: that
        // is when the SENDER last touched the song, not when this library did.
        // It is parsed and kept on the result because Phase 3's duplicate
        // resolver needs it to answer "is the incoming copy newer than mine?".
        if preservesTimestamps { song.modifiedDate = previousModifiedDate }
        // A batch posts this ONCE when it finishes. Per song it is both wasteful
        // and a lie: the library has not settled until the import has. One song
        // is NAMED, so the index re-projects that entry instead of re-walking
        // all 40 000.
        if run == nil {
            Notification.Name.postSongChange([song.id])
        }
    }

    // MARK: - Edit-log diff (coarse, human-readable change summaries)

    /// Summarize what changed between two parsed song states — for the song editor's
    /// change log. Versions are matched by order; sections by key. Returns [] when
    /// nothing meaningful changed.
    nonisolated static func summarizeChanges(old: SongImportResult, new: SongImportResult) -> [String] {
        var out: [String] = []
        if old.title != new.title { out.append(String(localized: "Titlu modificat", comment: "Edit log")) }
        if old.author != new.author { out.append(String(localized: "Autor modificat", comment: "Edit log")) }
        if old.key != new.key { out.append(String(localized: "Ton modificat", comment: "Edit log")) }
        if old.tempo != new.tempo { out.append(String(localized: "Tempo modificat", comment: "Edit log")) }
        if old.themes != new.themes { out.append(String(localized: "Teme modificate", comment: "Edit log")) }
        if old.verified != new.verified {
            out.append(new.verified ? String(localized: "Marcat verificat", comment: "Edit log")
                                     : String(localized: "Verificare eliminată", comment: "Edit log"))
        }

        func vname(_ v: SongImportVersion, _ i: Int) -> String { v.name.isEmpty ? "#\(i + 1)" : v.name }
        let multi = new.versions.count > 1
        let maxV = Swift.max(old.versions.count, new.versions.count)
        for i in 0..<maxV {
            let ov = i < old.versions.count ? old.versions[i] : nil
            let nv = i < new.versions.count ? new.versions[i] : nil
            if let nv, ov == nil {
                out.append(String(localized: "Versiune «\(vname(nv, i))» adăugată", comment: "Edit log"))
            } else if let ov, nv == nil {
                out.append(String(localized: "Versiune «\(vname(ov, i))» ștearsă", comment: "Edit log"))
            } else if let ov, let nv {
                out.append(contentsOf: summarizeSectionChanges(old: ov.sections, new: nv.sections,
                                                               versionName: vname(nv, i), multiVersion: multi))
            }
        }
        return out
    }

    nonisolated private static func summarizeSectionChanges(old: [SongImportSection], new: [SongImportSection],
                                                versionName: String, multiVersion: Bool) -> [String] {
        func skey(_ s: SongImportSection) -> String { s.sectionKey.isEmpty ? s.label : s.sectionKey }
        let oldByKey = Dictionary(old.map { (skey($0), $0) }, uniquingKeysWith: { a, _ in a })
        let newByKey = Dictionary(new.map { (skey($0), $0) }, uniquingKeysWith: { a, _ in a })
        let suffix = multiVersion ? " (\(versionName))" : ""
        var out: [String] = []
        for (k, ns) in newByKey {
            if let os = oldByKey[k] {
                if os.lines != ns.lines || os.repeatCount != ns.repeatCount || os.label != ns.label {
                    out.append(String(localized: "«\(ns.label)» editat", comment: "Edit log") + suffix)
                }
            } else {
                out.append(String(localized: "«\(ns.label)» adăugat", comment: "Edit log") + suffix)
            }
        }
        for (k, os) in oldByKey where newByKey[k] == nil {
            out.append(String(localized: "«\(os.label)» șters", comment: "Edit log") + suffix)
        }
        return out.sorted()
    }

    /// Reuse an existing Songbook with the same name, or create and insert a new one.
    nonisolated private static func upsertSongbook(_ sb: SongImportSongbook,
                                                   modelContext: ModelContext,
                                                   run: ImportRun?) -> Songbook {
        let name = sb.name

        // Batch import: one fetch for the whole run, then a dictionary. See
        // `ImportRun.songbooksByName` for what the per-song fetch cost.
        if let run {
            if run.songbooksByName == nil {
                let all = (try? modelContext.fetch(FetchDescriptor<Songbook>())) ?? []
                run.songbooksByName = Dictionary(all.map { ($0.name, $0) },
                                                 uniquingKeysWith: { first, _ in first })
            }
            if let hit = run.songbooksByName?[name] { return hit }
            let book = Songbook(name: sb.name, publisher: sb.publisher,
                                language: sb.language, year: sb.year)
            modelContext.insert(book)
            run.songbooksByName?[name] = book
            return book
        }

        let descriptor = FetchDescriptor<Songbook>(predicate: #Predicate { $0.name == name })
        if let existing = try? modelContext.fetch(descriptor).first {
            return existing
        }
        let book = Songbook(name: sb.name, publisher: sb.publisher, language: sb.language, year: sb.year)
        modelContext.insert(book)
        return book
    }

    /// Build the rich version graph from an import result (not yet attached to a song).
    /// When the importer only produced flat verses, synthesize a single "Original" version.
    nonisolated private static func makeVersions(from result: SongImportResult) -> [SongVersion] {
        let importVersions: [SongImportVersion]
        if !result.versions.isEmpty {
            importVersions = result.versions
        } else {
            let sections = result.verses.map { v in
                SongImportSection(
                    sectionKey: v.label.isEmpty ? "s\(v.order)" : v.label,
                    type: v.verseType,
                    label: v.label,
                    order: v.order,
                    lines: v.text.components(separatedBy: "\n").map { SongLine(text: $0) }
                )
            }
            importVersions = [SongImportVersion(name: "Original", key: result.key, tempo: result.tempo, sections: sections)]
        }

        return importVersions.enumerated().map { vi, iv in
            let version = SongVersion(
                name: iv.name.isEmpty ? "Versiunea \(vi + 1)" : iv.name,
                order: vi,
                language: iv.language,
                key: iv.key,
                capo: iv.capo,
                tempo: iv.tempo,
                timeSignature: iv.timeSignature,
                copyright: iv.copyright,
                ccliNumber: iv.ccliNumber,
                source: iv.source
            )
            version.displayTitle = iv.displayTitle
            version.author = iv.author
            version.titles = iv.titles
            version.authorWords = iv.authorWords
            version.authorMusic = iv.authorMusic
            version.authorTranslation = iv.authorTranslation
            version.style = iv.style
            version.songbookNumber = iv.songbookNumber
            version.themes = iv.themes
            version.notes = iv.notes
            version.songbookName = iv.songbookName
            version.repeatStyle = iv.repeatStyle
            version.overridesMetadata = iv.overridesMetadata
            version.arrangement = iv.arrangement
            for sec in iv.sections.sorted(by: { $0.order < $1.order }) {
                let section = SongSection(
                    sectionKey: sec.sectionKey, type: sec.type, label: sec.label,
                    order: sec.order, repeatCount: sec.repeatCount, lines: sec.lines
                )
                section.version = version
            }
            return version
        }
    }

    /// Append an import result as additional version(s) of an existing song (the user's
    /// "a song can have 3 versions" case). The active/first version — and therefore the
    /// flattened SongVerse cache — is unchanged; only searchText grows.
    nonisolated private static func appendVersions(from result: SongImportResult, to song: Song) {
        let newVersions = makeVersions(from: result)
        let base = song.versions.count
        var extraLyrics = ""
        for (i, version) in newVersions.enumerated() {
            version.order = base + i
            if version.name.isEmpty || version.name == "Original" {
                version.name = "Versiunea \(base + i + 1)"
            }
            version.song = song
            for sec in version.sortedSections { extraLyrics += " " + sec.plainText }
        }
        if !extraLyrics.isEmpty { song.searchText += " " + extraLyrics.lowercased() }
        finalizeVersionMetadata(for: song)
    }

    /// Re-flatten the ACTIVE (original) version into the SongVerse cache +
    /// searchText, and re-link Song.songbook from the original's songbookName —
    /// call after changing which version is the original.
    static func applyOriginalVersionChange(for song: Song, modelContext: ModelContext) {
        song.rebuildFlattenedCache(in: modelContext)
        if let active = song.activeVersion {
            if !active.songbookName.isEmpty {
                let all = (try? modelContext.fetch(FetchDescriptor<Songbook>())) ?? []
                song.songbook = all.first { $0.name == active.songbookName } ?? {
                    let book = Songbook(name: active.songbookName)
                    modelContext.insert(book)
                    return book
                }()
            }
        }
        song.modifiedDate = .now
        try? modelContext.save()
        Notification.Name.postSongChange([song.id])
    }

    /// Auto-stamp „Date proprii pentru versiune" on versions whose imported
    /// metadata DIFFERS from the first version's (different book, key, author…),
    /// and pick the ORIGINAL (default) version: keep an explicit user choice if
    /// still valid, else the first version that references a songbook, else the
    /// first by order.
    nonisolated static func finalizeVersionMetadata(for song: Song) {
        let versions = song.sortedVersions
        guard let first = versions.first else { return }

        // Respect an explicit still-valid choice; otherwise default the original
        // to the first version that carries a songbook. Chosen FIRST, because
        // the other versions inherit from the original — comparing them with
        // version 1 stamped the wrong ones as "own data" whenever the original
        // was not the first.
        if !versions.contains(where: { $0.id.uuidString == song.originalVersionID }) {
            let picked = versions.first(where: { !$0.songbookName.isEmpty }) ?? first
            song.originalVersionID = picked.id.uuidString
        }
        let original = versions.first { $0.id.uuidString == song.originalVersionID } ?? first

        for v in versions where v.id != original.id && !v.overridesMetadata {
            let differs = v.key != original.key
                || v.language != original.language
                || v.author != original.author
                || v.songbookName != original.songbookName
                || v.songbookNumber != original.songbookNumber
                || v.copyright != original.copyright
                || v.ccliNumber != original.ccliNumber
                || v.tempo != original.tempo
                || v.style != original.style
            if differs { v.overridesMetadata = true }
        }
    }

    /// Normalized key for duplicate detection (diacritic- and case-insensitive, whitespace-collapsed).
    nonisolated static func normalizedSongKey(_ title: String) -> String {
        title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// What to do when an imported song matches one already in the library.
nonisolated enum SongDuplicateResolution {
    case addAsVersion   // append the import as a new version of the existing song
    case replace        // delete the existing song, import fresh
    case keepBoth       // import as a separate song
    case skip           // ignore the import
}
