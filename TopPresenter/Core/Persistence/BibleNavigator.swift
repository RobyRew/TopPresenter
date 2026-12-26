//
//  BibleNavigator.swift
//  TopPresenter
//
//  Resolving a passage by COORDINATES, without walking the module's object graph.
//

import Foundation
import SwiftData
import Observation

/// Answers "where is <translation> <book> <chapter>?" with targeted fetches and
/// caches the answer by coordinate.
///
/// The live stepping path used to answer that question by fetching EVERY module,
/// then reading `module.books` — a to-many fault that materialises all 66 books —
/// then `book.chapters.sorted` (every chapter of the book), then
/// `chapter.verses.sorted`. It did all of that on every ←/→ press, so each press
/// paid for a whole translation in order to move by one verse. On a library with
/// 29 modules / 31 201 chapters / 820 733 verses that is seconds per press.
///
/// Three changes here:
///  * a passage is fetched by predicate with `verses` prefetched, so one query
///    returns the chapter AND its verses instead of a fault per row;
///  * resolved passages are cached by `(module, book, chapter)`, so stepping
///    inside a chapter touches the store zero times;
///  * the *spine* — which book numbers a module has, which chapter numbers a book
///    has — is cached separately, because crossing a boundary needs only those
///    integers, never the objects.
///
/// Cached values are `@Model` references, which stop being valid when their rows
/// are deleted. `invalidate()` runs on every `.libraryDidChange` naming Bibles;
/// bulk deletes go through `LibraryTaskRunner`, which posts exactly that.
@MainActor
@Observable
final class BibleNavigator {
    /// App-global, like `PinStore`: the cache is about the STORE, not a window,
    /// and two windows browsing the same translation should share the work.
    static let shared = BibleNavigator()

    /// One resolved chapter: the objects a caller needs, already ordered.
    struct Passage {
        let module: BibleModule
        let book: BibleBook
        let chapter: BibleChapter
        /// Sorted by verse number. Relationship arrays are unordered, so this is
        /// the only ordering callers may rely on.
        let verses: [BibleVerse]
    }

    private struct Key: Hashable {
        let moduleID: UUID
        let bookNumber: Int
        let chapter: Int
    }

    private struct BookKey: Hashable {
        let moduleID: UUID
        let bookNumber: Int
    }

    @ObservationIgnored private var passages: [Key: Passage] = [:]
    /// Insertion order for `passages` — oldest first, so the cache can be trimmed.
    @ObservationIgnored private var passageOrder: [Key] = []
    @ObservationIgnored private var bookCache: [BookKey: BibleBook] = [:]
    @ObservationIgnored private var chapterNumbers: [UUID: [Int: [Int]]] = [:]  // module → book → chapters
    @ObservationIgnored private var chapterCounts: [UUID: [Int: Int]] = [:]     // module → book → count
    @ObservationIgnored private var bookNumbers: [UUID: [Int]] = [:]
    @ObservationIgnored private var bookEntries: [UUID: [BookIndexEntry]] = [:]
    @ObservationIgnored private var modulesByAbbreviation: [String: BibleModule] = [:]
    @ObservationIgnored private var observer: (any NSObjectProtocol)?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    /// Modules whose spines are cached, most recent last.
    @ObservationIgnored private var moduleOrder: [UUID] = []
    /// Translations whose spines stay cached. The caches used to grow by one
    /// module's worth for every translation visited and empty only when the
    /// library changed — with the cached books holding their model objects.
    private static let moduleCap = 4

    /// Chapters kept resolved. Generous enough to cover a reading that walks a
    /// few chapters back and forth, small enough that the objects it pins are a
    /// rounding error against the store.
    private static let passageCap = 24

    /// Not private so tests can hold an instance of their own — the cache is
    /// keyed by module id, and a shared one would leak state between them.
    init() {
        observer = NotificationCenter.default.addObserver(
            forName: .libraryDidChange, object: nil, queue: .main
        ) { [weak self] note in
            let kinds = note.userInfo?[Notification.Name.changedKindsKey] as? [String]
            // An un-annotated post means "something changed" — the safe reading
            // is everything, since a stale @Model reference is worse than a
            // re-fetch.
            guard kinds == nil || kinds!.contains(ImportKind.bible.rawValue) else { return }
            MainActor.assumeIsolated { self?.invalidate() }
        }
    }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    /// Mark `moduleID` as used, evicting the least recently used module's
    /// caches once more than `moduleCap` are held.
    private func touch(_ moduleID: UUID) {
        if moduleOrder.last == moduleID { return }
        moduleOrder.removeAll { $0 == moduleID }
        moduleOrder.append(moduleID)
        while moduleOrder.count > Self.moduleCap {
            let evicted = moduleOrder.removeFirst()
            bookCache = bookCache.filter { $0.key.moduleID != evicted }
            chapterNumbers.removeValue(forKey: evicted)
            bookEntries.removeValue(forKey: evicted)
            chapterCounts.removeValue(forKey: evicted)
            bookNumbers.removeValue(forKey: evicted)
            passageOrder.removeAll { $0.moduleID == evicted }
            passages = passages.filter { $0.key.moduleID != evicted }
        }
    }

    /// Drop every cached object and spine. Called whenever Bibles change.
    func invalidate() {
        bookEntries.removeAll()
        moduleOrder.removeAll()
        prefetchTask?.cancel()
        passages.removeAll()
        passageOrder.removeAll()
        bookCache.removeAll()
        chapterNumbers.removeAll()
        chapterCounts.removeAll()
        bookNumbers.removeAll()
        modulesByAbbreviation.removeAll()
        forgetTranslations()
    }

    // MARK: - The translations

    /// What a list of them shows of each. The row in the library also has a
    /// foreword of several pages.
    struct Translation: Identifiable, Hashable {
        let id: UUID
        let name: String
        let shortName: String
        let language: String
        let added: Date
        let isIncomplete: Bool
        /// What a filter finds it by.
        let words: String
    }

    private struct Listed {
        weak var context: ModelContext?
        let all: [Translation]
    }

    @ObservationIgnored private var listed: Listed?

    private struct Missing {
        weak var context: ModelContext?
        var names: Set<String> = []
    }

    /// The names that were asked for and are not there.
    @ObservationIgnored private var missing: Missing?
    /// Tells the views that show the list.
    private var changes = 0

    /// One was added, by a job that goes on for a while: it can be opened now.
    /// All else that is remembered here is of the others.
    func forgetTranslations() {
        listed = nil
        missing = nil
        changes += 1
    }

    /// By name.
    func translations(in context: ModelContext) -> [Translation] {
        _ = changes
        // An opened file has a library of its own.
        if let listed, listed.context === context { return listed.all }
        var d = FetchDescriptor<BibleModule>(sortBy: [SortDescriptor(\.name)])
        d.propertiesToFetch = [\.id, \.name, \.abbreviation, \.language, \.importDate, \.incomplete]
        let all = ((try? context.fetch(d)) ?? []).map {
            Translation(id: $0.id, name: $0.name, shortName: $0.shortName, language: $0.language, added: $0.importDate, isIncomplete: $0.incomplete,
                        words: searchFold("\($0.name) \($0.abbreviation) \(BibleLanguageNames.name(for: $0.language))"))
        }
        listed = Listed(context: context, all: all)
        return all
    }

    // MARK: - Module lookup

    /// The module whose abbreviation matches, case-insensitively.
    ///
    /// Abbreviations are matched in Swift rather than in a `#Predicate` because
    /// the comparison is case-insensitive and predicate-side case folding is not
    /// portable across stores. What is found is cached. What is not is asked for
    /// again with every slide of a service: only the names are read, since each
    /// of 70 translations has a foreword in its row, and once for each change of
    /// the translations.
    func module(abbreviation: String, in context: ModelContext) -> BibleModule? {
        let wanted = abbreviation.lowercased()
        if let hit = modulesByAbbreviation[wanted], hit.modelContext === context { return hit }
        if let missing, missing.context === context, missing.names.contains(wanted) { return nil }
        var names = FetchDescriptor<BibleModule>()
        names.propertiesToFetch = [\.abbreviation]
        let all = (try? context.fetch(names)) ?? []
        guard let found = all.first(where: { $0.abbreviation.lowercased() == wanted }) else {
            if missing?.context !== context { missing = Missing(context: context) }
            missing?.names.insert(wanted)
            return nil
        }
        modulesByAbbreviation[wanted] = found
        return found
    }

    /// The module with this id. Not cached: one keyed fetch per call, and a
    /// cached object could outlive a delete.
    func module(id: UUID, in context: ModelContext) -> BibleModule? {
        var d = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
        d.fetchLimit = 1
        return (try? context.fetch(d))?.first
    }

    // MARK: - Spine (the integers, never the objects)

    /// Book numbers present in a module, ascending.
    func bookNumbers(moduleID: UUID, in context: ModelContext) -> [Int] {
        touch(moduleID)
        if let hit = bookNumbers[moduleID] { return hit }
        var d = FetchDescriptor<BibleBook>(
            predicate: #Predicate { $0.module?.id == moduleID },
            sortBy: [SortDescriptor(\.bookNumber)])
        // Only the number is read — asking for nothing else keeps the row small.
        d.propertiesToFetch = [\.bookNumber]
        let numbers = ((try? context.fetch(d)) ?? []).map(\.bookNumber)
        bookNumbers[moduleID] = numbers
        return numbers
    }

    /// How many chapters each book of a module has, keyed by book number.
    ///
    /// The book list shows this count per row. Measured on a real library, the
    /// first version of this prefetched every chapter OBJECT of every book to
    /// count them — 89 ms cold against 23 ms for the `book.chapters.count`
    /// faults it replaced, because a to-many `.count` is a COUNT(*) that never
    /// materialises rows. This is that same COUNT(*), one per book, on the
    /// indexed relationship; the win over the original is that it runs ONCE
    /// per module rather than per row per render (×3 for `ViewThatFits`).
    func chapterCounts(moduleID: UUID, in context: ModelContext) -> [Int: Int] {
        touch(moduleID)
        if let hit = chapterCounts[moduleID] { return hit }
        let books = FetchDescriptor<BibleBook>(predicate: #Predicate { $0.module?.id == moduleID })
        var counts: [Int: Int] = [:]
        // `chapters.count` on a to-many is a COUNT(*) on the foreign key —
        // 22 ms cold for a whole module. A `fetchCount` with a `book?.id ==`
        // predicate looked equivalent and measured 252 ms: it joins through
        // the book's UUID column instead of the indexed relationship.
        for book in (try? context.fetch(books)) ?? [] { counts[book.bookNumber] = book.chapters.count }
        chapterCounts[moduleID] = counts
        return counts
    }

    /// One book, by module and number.
    ///
    /// Resolved in its OWN fetch, and every chapter query then keys off the
    /// book's id, because a `#Predicate` may traverse exactly ONE optional
    /// relationship. `$0.book?.module?.id == moduleID` compiles happily, but
    /// `#Predicate` lowers it to `TERNARY(book != nil, book.module, nil).id`
    /// and Core Data's SQL generator cannot apply a keypath to a ternary — it
    /// raises `NSInvalidArgumentException` from inside the fetch, which is an
    /// uncatchable crash rather than a thrown error.
    func book(moduleID: UUID, bookNumber: Int, in context: ModelContext) -> BibleBook? {
        touch(moduleID)
        let key = BookKey(moduleID: moduleID, bookNumber: bookNumber)
        if let hit = bookCache[key] { return hit }
        var d = FetchDescriptor<BibleBook>(predicate: #Predicate {
            $0.bookNumber == bookNumber && $0.module?.id == moduleID
        })
        d.fetchLimit = 1
        guard let found = (try? context.fetch(d))?.first else { return nil }
        bookCache[key] = found
        return found
    }

    /// The books as the reader of references takes them. How many verses a
    /// chapter has is left out: that would load the whole translation.
    func bookEntries(moduleID: UUID, in context: ModelContext) -> [BookIndexEntry] {
        if let hit = bookEntries[moduleID] { return hit }
        let counts = chapterCounts(moduleID: moduleID, in: context)
        let entries = (module(id: moduleID, in: context)?.books ?? []).sorted { $0.bookNumber < $1.bookNumber }.map {
            BookIndexEntry(moduleID: moduleID, bookNumber: $0.bookNumber, name: $0.name, folded: searchFold($0.name),
                           abbreviationFolded: searchFold($0.abbreviation), chapterCount: counts[$0.bookNumber] ?? 0)
        }
        bookEntries[moduleID] = entries
        return entries
    }

    /// Chapter numbers present in one book, ascending.
    func chapterNumbers(moduleID: UUID, bookNumber: Int, in context: ModelContext) -> [Int] {
        if let hit = chapterNumbers[moduleID]?[bookNumber] { return hit }
        guard let bookID = book(moduleID: moduleID, bookNumber: bookNumber, in: context)?.id else {
            chapterNumbers[moduleID, default: [:]][bookNumber] = []
            return []
        }
        var d = FetchDescriptor<BibleChapter>(
            predicate: #Predicate { $0.book?.id == bookID },
            sortBy: [SortDescriptor(\.chapterNumber)])
        d.propertiesToFetch = [\.chapterNumber]
        let numbers = ((try? context.fetch(d)) ?? []).map(\.chapterNumber)
        chapterNumbers[moduleID, default: [:]][bookNumber] = numbers
        return numbers
    }

    // MARK: - Passages

    /// One chapter with its verses, ordered — cached by coordinate.
    func passage(moduleID: UUID, bookNumber: Int, chapter: Int,
                 in context: ModelContext) -> Passage? {
        touch(moduleID)
        let key = Key(moduleID: moduleID, bookNumber: bookNumber, chapter: chapter)
        if let hit = passages[key] { return hit }

        guard let book = book(moduleID: moduleID, bookNumber: bookNumber, in: context),
              let module = book.module else { return nil }
        let bookID = book.id
        var d = FetchDescriptor<BibleChapter>(predicate: #Predicate {
            $0.chapterNumber == chapter && $0.book?.id == bookID
        })
        d.fetchLimit = 1
        // The whole point: the verses arrive WITH the chapter, in one query,
        // instead of one fault per verse when the caller reads them.
        d.relationshipKeyPathsForPrefetching = [\.verses]
        guard let found = (try? context.fetch(d))?.first else { return nil }

        let resolved = Passage(
            module: module, book: book, chapter: found,
            verses: found.verses.sorted { $0.verseNumber < $1.verseNumber })
        store(resolved, at: key)
        return resolved
    }

    private func store(_ passage: Passage, at key: Key) {
        if passages[key] == nil { passageOrder.append(key) }
        passages[key] = passage
        while passageOrder.count > Self.passageCap {
            passages.removeValue(forKey: passageOrder.removeFirst())
        }
    }

    // MARK: - Stepping the spine

    /// The chapter before or after this one, crossing into the neighbouring book
    /// when the current one runs out. nil at the ends of the module.
    func adjacentChapter(moduleID: UUID, bookNumber: Int, chapter: Int, direction: Int,
                         in context: ModelContext) -> (bookNumber: Int, chapter: Int)? {
        guard direction != 0 else { return (bookNumber, chapter) }
        let chapters = chapterNumbers(moduleID: moduleID, bookNumber: bookNumber, in: context)
        if let idx = chapters.firstIndex(of: chapter) {
            let next = idx + (direction > 0 ? 1 : -1)
            if next >= 0, next < chapters.count { return (bookNumber, chapters[next]) }
        }
        // Off the end of this book — walk to the neighbouring book that has any
        // chapters at all (a partial module can carry an empty book).
        let books = bookNumbers(moduleID: moduleID, in: context)
        guard var idx = books.firstIndex(of: bookNumber) else { return nil }
        while true {
            idx += direction > 0 ? 1 : -1
            guard idx >= 0, idx < books.count else { return nil }
            let candidate = books[idx]
            let theirs = chapterNumbers(moduleID: moduleID, bookNumber: candidate, in: context)
            if let landing = direction > 0 ? theirs.first : theirs.last {
                return (candidate, landing)
            }
        }
    }

    // MARK: - Prefetch

    /// Warm the chapters on either side of this one, off the critical path.
    ///
    /// Presenting walks forwards, and a listener who asks to see the previous
    /// verse again should not wait for a query either. This runs at low priority
    /// AFTER the current chapter is on screen, so the neighbours are already
    /// resolved by the time ←/→ reaches them; it is pure cache-filling and
    /// dropping it changes only the timing.
    func prefetchNeighbours(moduleID: UUID, bookNumber: Int, chapter: Int,
                            in context: ModelContext) {
        // One at a time: holding → used to queue one warm-up per step, each
        // running to the end after the operator had already moved on.
        prefetchTask?.cancel()
        prefetchTask = Task { @MainActor [weak self] in
            guard let self else { return }
            // Yield first: the present that triggered this still owns the frame.
            await Task.yield()
            for direction in [1, -1] {
                guard !Task.isCancelled else { return }
                guard let next = self.adjacentChapter(
                    moduleID: moduleID, bookNumber: bookNumber,
                    chapter: chapter, direction: direction, in: context) else { continue }
                _ = self.passage(moduleID: moduleID, bookNumber: next.bookNumber,
                                 chapter: next.chapter, in: context)
                await Task.yield()
            }
        }
    }
}
