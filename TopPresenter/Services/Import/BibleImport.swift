//
//  BibleImport.swift
//  TopPresenter
//
//  One Bible file into the library: read it, settle its language, look whether
//  the library has it, write it. Every edition is written whole in one
//  transaction and only then takes the place of the one it replaces, whether it
//  is a new file or a merge of the two.
//

import Foundation
import SwiftData
import Synchronization

extension ImportService {

    // MARK: Questions and answers

    /// What to do when the library has another edition of the translation.
    nonisolated enum BibleConflictResolution: Equatable, Sendable {
        case ask          // throws a BibleConflict for the caller to resolve
        case replace
        case merge        // the edition here, with what only the file has
        case keepBoth
        case cancel
    }

    struct BibleConflict: Error, Sendable {
        let code: String
        let existingName: String
        let existingVerses: Int
        let incomingName: String
        let incomingVerses: Int
    }

    /// The operator said no: nothing to report.
    struct BibleImportCancelled: Error, Sendable {}

    nonisolated enum BibleImportAction: Sendable, Equatable {
        case imported
        case skippedDuplicate(matchedOn: String)
        case replaced
        case merged
    }

    nonisolated struct BibleImportSummary: Sendable, Equatable {
        let moduleName: String
        let action: BibleImportAction
    }

    /// Not Sendable: `module` belongs to the context it was read in.
    nonisolated struct BibleImportOutcome {
        let module: BibleModule
        let action: BibleImportAction
    }

    // MARK: Import

    /// On a context and a thread of its own. A `nonisolated async` function
    /// runs where its caller does, and the whole write used to run on the main
    /// thread through the import actor; a detached task has no caller's thread
    /// to inherit.
    nonisolated static func importBibleDetached(
        fileURL: URL,
        format: SupportedBibleFormat,
        container: ModelContainer,
        resolution: BibleConflictResolution = .keepBoth,
        isCancelled: (@MainActor @Sendable () -> Bool)? = nil,
        progressHandler: (@MainActor @Sendable (Double, String) -> Void)? = nil
    ) async throws -> BibleImportSummary {
        try await Task.detached(priority: .userInitiated) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            let outcome = try await importBible(fileURL: fileURL, format: format, modelContext: context, resolution: resolution,
                                                isCancelled: isCancelled, progressHandler: progressHandler)
            return BibleImportSummary(moduleName: outcome.module.name, action: outcome.action)
        }.value
    }

    /// Runs on the caller's isolation and works only on the context it is given.
    nonisolated static func importBible(
        fileURL: URL,
        format: SupportedBibleFormat,
        modelContext: ModelContext,
        resolution: BibleConflictResolution = .keepBoth,
        isCancelled: (@MainActor @Sendable () -> Bool)? = nil,
        progressHandler: (@MainActor @Sendable (Double, String) -> Void)? = nil
    ) async throws -> BibleImportOutcome {
        guard let importer = makeBibleImporter(for: format) else {
            throw BibleImportError.unsupportedFormat(format.displayName)
        }
        await progressHandler?(0.1, String(localized: "Reading file...", comment: "Import progress"))
        let accessing = fileURL.startAccessingSecurityScopedResource()
        defer { if accessing { fileURL.stopAccessingSecurityScopedResource() } }

        var result = try await importer.parse(fileURL: fileURL)
        // The one place to stop: nothing has been written yet.
        if let isCancelled, await isCancelled() { throw CancellationError() }

        // Before the comparison, which goes by language: settled after it, a
        // Greek Bible declared Romanian was stored as Greek, never recognised
        // again, and added once more by every import.
        let declared = BibleLanguageDetection.normalize(result.language)
        result.language = BibleLanguageDetection.language(of: result)
        if result.languageName.isEmpty || (!declared.isEmpty && declared != result.language) {
            result.languageName = BibleLanguageNames.name(for: result.language)
        }
        result.useTodaysLetters()

        let library = (try? modelContext.fetch(FetchDescriptor<BibleModule>())) ?? []
        let verdict = compare(result, with: library, in: modelContext.container)
        var replaced: BibleModule?
        var action = BibleImportAction.imported
        var name = result.moduleName
        switch verdict {
        case .identical(let match):
            await progressHandler?(1.0, String(localized: "Already in the library", comment: "Import progress"))
            return BibleImportOutcome(module: library[match.existingIndex], action: .skippedDuplicate(matchedOn: match.matchedOn))
        case .sameIdentityDifferentContent(let match):
            let existing = library[match.existingIndex]
            switch resolution {
            case .ask:
                throw BibleConflict(code: result.abbreviation, existingName: existing.name,
                                    existingVerses: BibleContentDigest(of: existing, in: modelContext.container).verses,
                                    incomingName: result.moduleName, incomingVerses: verseCount(of: result))
            case .cancel: throw BibleImportCancelled()
            case .replace: replaced = existing; action = .replaced
            case .merge:
                await progressHandler?(0.3, String(localized: "Merging...", comment: "Import progress"))
                result = BibleImportResult(existing).filled(from: result)
                name = existing.name
                replaced = existing
                action = .merged
            case .keepBoth:
                name = unusedName(name, in: library)
                result.contentID = ""               // a copy is a module of its own
            }
        // The same name and nothing else in common: another translation, which
        // must not take the place of the one here.
        case .probable: name = unusedName(name, in: library)
        case .unique: break
        }

        await progressHandler?(0.5, String(localized: "Importing books...", comment: "Import progress"))
        let module = try write(result, named: name, sourceFormat: replaced.flatMap { action == .merged ? $0.sourceFormat : nil } ?? format.rawValue,
                               in: modelContext) { done, book in
            guard let progressHandler else { return }
            Task { @MainActor in
                progressHandler(0.5 + done * 0.45, String(localized: "Importing \(book)...", comment: "Import progress"))
            }
        }

        if let replaced {
            do {
                // The new edition takes over the id: sessions and the passage on
                // screen find their Bible by it, and with a new one a saved
                // reading fell back to any Bible with the same abbreviation.
                // In two saves, because the id is unique.
                let id = replaced.id, leaving = UUID(), old = replaced.persistentModelID
                replaced.id = leaving
                try modelContext.save()
                module.id = id
                try modelContext.save()
                // Whoever has the old edition open moves to the new one while
                // both exist: a window kept reading rows already deleted.
                await MainActor.run { NotificationCenter.default.post(name: .bibleWillBeReplaced, object: nil, userInfo: ["old": old, "id": id]) }
                // As SQL, without reading its verses.
                try modelContext.delete(model: BibleModule.self, where: #Predicate { $0.id == leaving })
                try modelContext.save()
            } catch {
                // Both editions are in the library, which loses nothing.
                action = .imported
            }
            Notification.Name.postLibraryChange(.bible)
        }
        await progressHandler?(1.0, String(localized: "Complete!", comment: "Import progress"))
        return BibleImportOutcome(module: module, action: action)
    }

    // MARK: Is it here already?

    /// Two steps: who it might be, from four short fields of every module, and
    /// then the words of those alone. A Bible the library does not have is
    /// compared with nothing.
    nonisolated private static func compare(_ result: BibleImportResult, with library: [BibleModule], in container: ModelContainer) -> DuplicateVerdict {
        var incoming = BibleIdentity(contentID: result.contentID, abbreviation: result.abbreviation, language: result.language, name: result.moduleName)
        // Every candidate, not the first: a "keep both" copy may be the one
        // this file is identical to.
        let candidates = library.indices.filter { index in
            let module = library[index]
            return incoming.identityMatch(with: BibleIdentity(
                contentID: module.contentID, abbreviation: module.abbreviation, language: module.language, name: module.name)) != nil
        }
        guard !candidates.isEmpty else { return .unique }
        incoming.describe(BibleContentDigest(of: result))

        var best = DuplicateVerdict.unique
        for index in candidates {
            let module = library[index]
            var existing = BibleIdentity(contentID: module.contentID, abbreviation: module.abbreviation, language: module.language, name: module.name)
            existing.describe(BibleContentDigest(of: module, in: container))
            let verdict = DuplicateResolver.verdict(for: incoming, against: [existing]).reindexed(to: index)
            if verdict.isStronger(than: best) { best = verdict }
            if case .identical = best { break }
        }
        return best
    }

    /// What the library has of a Bible that is open from its file, and which one
    /// that is.
    @concurrent nonisolated static func look(for module: UUID, of opened: ModelContainer, in container: ModelContainer) async -> (verdict: DuplicateVerdict, module: UUID?) {
        let guest = ModelContext(opened), here = ModelContext(container)
        guard let module = try? guest.fetch(FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == module })).first else { return (.unique, nil) }
        let library = (try? here.fetch(FetchDescriptor<BibleModule>())) ?? []
        let verdict = compare(BibleImportResult(module), with: library, in: container)
        return (verdict, verdict.match.map { library[$0.existingIndex].id })
    }

    nonisolated static func verseCount(of result: BibleImportResult) -> Int {
        result.books.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + $1.verses.count } }
    }

    /// "Name", "Name (2)", "Name (3)"…
    nonisolated private static func unusedName(_ base: String, in library: [BibleModule]) -> String {
        let names = Set(library.map(\.name))
        return names.contains(base) ? (2...).lazy.map { "\(base) (\($0))" }.first { !names.contains($0) } ?? base : base
    }

    // MARK: Writing

    /// Off, every Bible is written through SwiftData, as one in memory is:
    /// seven times slower and otherwise the same. `BibleBulkWriterTests`
    /// compares the rows of the two.
    nonisolated private static let bulkWriterEnabled = Mutex<Bool>(true)

    nonisolated static var usesBulkBibleWriter: Bool {
        get { bulkWriterEnabled.withLock { $0 } }
        set { bulkWriterEnabled.withLock { $0 = newValue } }
    }

    nonisolated private static func write(_ result: BibleImportResult, named name: String, sourceFormat: String, in context: ModelContext,
                                          onBook: @escaping @Sendable (Double, String) -> Void) throws -> BibleModule {
        let module = BibleModule(
            name: name, abbreviation: result.abbreviation, language: result.language,
            sourceFormat: result.sourceFormat ?? sourceFormat,      // the file's own word first
            moduleDescription: result.description, versification: result.versification, canon: result.canon,
            nameLocal: result.nameLocal, languageName: result.languageName, copyright: result.copyright, aboutText: result.about,
            textSource: result.textSource, year: result.year, direction: result.direction, hasWordsOfChrist: result.hasWordsOfChrist,
            hasStrongs: result.hasStrongs, incomplete: result.incomplete, extensionsJSON: result.extensionsJSON,
            // The file's identity, so one module stays one across libraries.
            contentID: result.contentID.isEmpty ? UUID().uuidString : result.contentID)
        let total = Double(max(result.books.count, 1))

        if usesBulkBibleWriter {
            // A second connection to the same file has to see what is pending.
            if context.hasChanges { try context.save() }
            var isWritten = false
            do {
                _ = try BibleBulkWriter.write(module: BibleBulkWriter.ModuleFields(module), books: result.books, container: context.container) {
                    onBook(Double($0 + 1) / total, $1.name)
                }
                isWritten = true
            } catch {
                // Nothing was committed: a store in memory, or one the bridge
                // cannot map. The slow way does it.
                BibleBulkWriter.noteDecline(error)
            }
            if isWritten {
                let id = module.id
                var descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
                descriptor.fetchLimit = 1
                guard let stored = try context.fetch(descriptor).first else { throw CocoaError(.fileReadUnknown) }
                // `@Query` looks again when a SwiftData context saves, and
                // nothing has yet: without this save the new Bible showed up at
                // the next launch.
                stored.importDate = Date()
                try context.save()
                return stored
            }
        }

        context.insert(module)
        do {
            for (index, book) in result.books.enumerated() {
                if Task.isCancelled { throw CancellationError() }
                autoreleasepool { insert(book, into: module) }
                onBook(Double(index + 1) / total, book.name)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return module
    }

    nonisolated private static func insert(_ source: BibleImportBook, into module: BibleModule) {
        let book = BibleBook(name: source.name, bookNumber: source.bookNumber, testament: source.testament, nameEnglish: source.nameEnglish,
                             abbreviation: source.abbreviation, abbreviationEnglish: source.abbreviationEnglish,
                             expectedChapters: source.expectedChapters, introduction: source.introduction ?? "",
                             extensionsJSON: source.extensionsJSON)
        book.module = module
        for source in source.chapters {
            let chapter = BibleChapter(chapterNumber: source.chapterNumber, headingsJSON: BibleRichData.encode(source.headings),
                                       extensionsJSON: source.extensionsJSON)
            chapter.book = book
            for source in source.verses {
                let verse = BibleVerse(
                    verseNumber: source.verseNumber, text: source.text, runsJSON: BibleRichData.encode(source.runs),
                    footnotesJSON: BibleRichData.encode(source.footnotes), crossRefsJSON: BibleRichData.encode(source.crossReferences),
                    hasWordsOfChrist: source.hasWordsOfChrist, gloss: source.gloss, poetryIndent: source.poetryIndent,
                    extensionsJSON: source.extensionsJSON)
                verse.chapter = chapter
            }
        }
    }
}

// MARK: - A module as values

nonisolated extension BibleImportResult {
    /// An edition in the library, as a parser would have given it.
    init(_ module: BibleModule) {
        self.init(moduleName: module.name, abbreviation: module.abbreviation, language: module.language, description: module.moduleDescription,
                  books: module.books.sorted { $0.bookNumber < $1.bookNumber }.map { book in
                      BibleImportBook(
                          name: book.name, bookNumber: book.bookNumber, testament: book.testament,
                          chapters: book.sortedChapters.map { chapter in
                              BibleImportChapter(chapterNumber: chapter.chapterNumber, verses: chapter.sortedVerses.map(BibleImportVerse.init),
                                                 headings: chapter.headings.nilIfEmpty, extensionsJSON: chapter.extensionsJSON)
                          },
                          introduction: book.introduction.isEmpty ? nil : book.introduction, nameEnglish: book.nameEnglish,
                          abbreviation: book.abbreviation, abbreviationEnglish: book.abbreviationEnglish,
                          expectedChapters: book.expectedChapters, extensionsJSON: book.extensionsJSON)
                  },
                  versification: module.versification, canon: module.canon)
        nameLocal = module.nameLocal; languageName = module.languageName; copyright = module.copyright; about = module.aboutText
        textSource = module.textSource; year = module.year; direction = module.direction; hasWordsOfChrist = module.hasWordsOfChrist
        hasStrongs = module.hasStrongs; incomplete = module.incomplete; extensionsJSON = module.extensionsJSON
        sourceFormat = module.sourceFormat; contentID = module.contentID
    }

    /// This edition with what only the other one has: books, chapters, verses,
    /// and the notes and markings of verses that say the same.
    func filled(from other: BibleImportResult) -> BibleImportResult {
        func first(_ mine: String, _ theirs: String) -> String { mine.isEmpty ? theirs : mine }
        var theirBooks = Dictionary(other.books.map { ($0.bookNumber, $0) }, uniquingKeysWith: { first, _ in first })
        var books = books.map { book in theirBooks.removeValue(forKey: book.bookNumber).map(book.filled) ?? book }
        books += theirBooks.values
        var out = BibleImportResult(moduleName: moduleName, abbreviation: first(abbreviation, other.abbreviation), language: language,
                                    description: first(description, other.description), books: books.sorted { $0.bookNumber < $1.bookNumber },
                                    versification: versification ?? other.versification, canon: canon ?? other.canon)
        out.nameLocal = first(nameLocal, other.nameLocal); out.languageName = first(languageName, other.languageName)
        out.copyright = first(copyright, other.copyright); out.about = first(about, other.about)
        out.textSource = first(textSource, other.textSource); out.year = year ?? other.year; out.direction = direction
        out.hasWordsOfChrist = hasWordsOfChrist || other.hasWordsOfChrist; out.hasStrongs = hasStrongs || other.hasStrongs
        out.incomplete = incomplete && other.incomplete; out.extensionsJSON = extensionsJSON ?? other.extensionsJSON
        out.sourceFormat = sourceFormat; out.contentID = first(contentID, other.contentID)
        return out
    }
}

nonisolated private extension BibleImportBook {
    func filled(from other: BibleImportBook) -> BibleImportBook {
        var theirs = Dictionary(other.chapters.map { ($0.chapterNumber, $0) }, uniquingKeysWith: { first, _ in first })
        var chapters = chapters.map { chapter in theirs.removeValue(forKey: chapter.chapterNumber).map(chapter.filled) ?? chapter }
        chapters += theirs.values
        return BibleImportBook(
            name: name, bookNumber: bookNumber, testament: testament, chapters: chapters.sorted { $0.chapterNumber < $1.chapterNumber },
            introduction: introduction ?? other.introduction, nameEnglish: nameEnglish.isEmpty ? other.nameEnglish : nameEnglish,
            abbreviation: abbreviation.isEmpty ? other.abbreviation : abbreviation,
            abbreviationEnglish: abbreviationEnglish.isEmpty ? other.abbreviationEnglish : abbreviationEnglish,
            expectedChapters: max(expectedChapters, other.expectedChapters), extensionsJSON: extensionsJSON ?? other.extensionsJSON)
    }
}

nonisolated private extension BibleImportChapter {
    func filled(from other: BibleImportChapter) -> BibleImportChapter {
        var theirs = Dictionary(other.verses.map { ($0.verseNumber, $0) }, uniquingKeysWith: { first, _ in first })
        var verses = verses.map { verse in theirs.removeValue(forKey: verse.verseNumber).map(verse.filled) ?? verse }
        // A verse printed together with the one before it ("16-17") is here.
        let printed = Set(verses.flatMap { Array($0.verseNumber...max($0.verseNumber, $0.verseEnd ?? 0)) })
        verses += theirs.values.filter { !printed.contains($0.verseNumber) }
        return BibleImportChapter(chapterNumber: chapterNumber, verses: verses.sorted { $0.verseNumber < $1.verseNumber },
                                  headings: headings ?? other.headings, extensionsJSON: extensionsJSON ?? other.extensionsJSON)
    }
}

nonisolated private extension BibleImportVerse {
    init(_ verse: BibleVerse) {
        self.init(verseNumber: verse.verseNumber, text: verse.text, runs: verse.runs.nilIfEmpty, footnotes: verse.footnotes.nilIfEmpty,
                  crossReferences: verse.crossReferences.nilIfEmpty, hasWordsOfChrist: verse.hasWordsOfChrist, poetryIndent: verse.poetryIndent,
                  gloss: verse.gloss, extensionsJSON: verse.extensionsJSON)
    }

    func filled(from other: BibleImportVerse) -> BibleImportVerse {
        // Runs carry the words again, and the extensions say how many verses
        // they are ("16-17"): only from a verse with the same ones.
        let runs = runs ?? (text == other.text ? other.runs : nil)
        let theirExtensions = text == other.text || other.verseEnd == nil ? other.extensionsJSON : nil
        return BibleImportVerse(
            verseNumber: verseNumber, text: text, runs: runs, footnotes: footnotes ?? other.footnotes,
            crossReferences: crossReferences ?? other.crossReferences,
            hasWordsOfChrist: hasWordsOfChrist || runs?.contains { $0.kind == "woc" } == true, poetryIndent: poetryIndent ?? other.poetryIndent,
            gloss: gloss.isEmpty ? other.gloss : gloss, extensionsJSON: extensionsJSON ?? theirExtensions)
    }
}
