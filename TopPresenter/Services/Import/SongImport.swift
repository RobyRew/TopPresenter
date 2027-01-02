//
//  SongImport.swift
//  TopPresenter
//
//  Importing songs, from ten files to a hundred thousand:
//
//      files → parsed on several cores → compared with the library → written
//
//  in batches of a few hundred. A batch is one transaction, and nothing of it
//  is kept once it is written, so memory and the time per song do not grow with
//  the import or with the library.
//

import Foundation
import SwiftData

/// What became of each file, in the order the files were given.
nonisolated struct SongImportReport: Sendable {
    enum Outcome: Sendable, Equatable {
        case imported, merged, replaced
        /// Not written, with why: already there, or the policy said skip.
        case skipped(String)
        /// Not written although it has something new: the song is open in the
        /// editor, which writes all of it when it is saved.
        case heldByEditor
    }
    struct File: Sendable {
        var name: String
        var songs: [(title: String, outcome: Outcome)] = []
        var failure: String?
        /// False for the files after a Stop or a failed save.
        var reached = false

        /// Those left out because they are open in the editor. Among the skipped
        /// ones they were called "already in the library".
        var held: [String] { songs.filter { $0.outcome == .heldByEditor }.map(\.title) }
        /// Why nothing of it was taken in.
        var refusal: String? {
            if let failure { return failure }
            return !reached || held.isEmpty || songs.contains { [.imported, .merged, .replaced].contains($0.outcome) } ? nil : Self.isHeld
        }
        static let isHeld = String(localized: "the same song, which is open in the editor", comment: "Duplicate match reason")
    }
    var files: [File]
    var wasCancelled = false

    private func titles(_ wanted: Outcome) -> [String] {
        files.flatMap(\.songs).filter { $0.outcome == wanted }.map(\.title)
    }
    var importedTitles: [String] { titles(.imported) }
    /// Added to a song that was already there.
    var mergedTitles: [String] { titles(.merged) }
    var replacedTitles: [String] { titles(.replaced) }
    var skipped: [(title: String, matchedOn: String)] {
        files.flatMap(\.songs).compactMap { song in
            if case .skipped(let reason) = song.outcome { (song.title, reason) } else { nil }
        }
    }
    var failures: [(file: String, reason: String)] {
        files.flatMap { file in file.failure.map { [(file.name, $0)] } ?? file.held.map { ($0, File.isHeld) } }
    }
}

nonisolated struct SongImport {
    struct Source: Sendable {
        let url: URL
        /// The folder a file was found in: a tag and a theme for its songs.
        var folder: String?
    }

    let collection: String
    /// Songs whose file says which collection they are from go into that one.
    var keepsCollections = false
    let policy: SongDuplicateResolution
    let library: any SongLibrary

    private static let batchSize = 400

    private struct Parsed: Sendable {
        var file: Int
        var records: [SongRecord] = []
        var failure: String?
    }

    /// A song of a file, and which one of it.
    private struct Item {
        var file: Int, part = 0
        var record: SongRecord
    }

    /// Under "Replace": what is like a song here and not the same words.
    /// Written after all the others, and those most alike first. With the files
    /// taken in turn, a short arrangement took the place of the long one, whose
    /// own file was further on and was added as another.
    ///
    /// Last of all, with a fit of -1 and without its words, one that the library
    /// has from another page: that page's own file may be further on. Compared
    /// with the old text it was "the same words", and the next import added it.
    /// Of one folder these are twenty thousand, so they are read again.
    private struct Later {
        var file: Int, part: Int, fit: Double
        var record: SongRecord?
    }

    /// What a run has read and not written yet, and what it has written.
    private struct Desk {
        var report: SongImportReport
        var written: Written = [:]
        var waiting: [Item] = []
        var later: [Later] = []
        /// One song, and no folder of them: somebody has looked at it.
        var isChosen = false
    }

    func run(_ sources: [Source], isCancelled: @Sendable () -> Bool,
             progress: (@Sendable (Double, String) -> Void)?) async -> SongImportReport {
        var desk = Desk(report: SongImportReport(files: Self.names(of: sources.map(\.url)).map { .init(name: $0) }))
        let width = max(2, ProcessInfo.processInfo.activeProcessorCount - 2)
        let window = width * 16
        var told = -1.0
        /// A song that was put off is half done: the bar stood at its end, with no
        /// time left, for as long as those took.
        func tell(_ files: Int, _ text: @autoclosure () -> String) {
            let done = max(Double(files) - Double(desk.later.count) / 2, 0) / Double(max(sources.count, 1))
            guard done - told >= 0.001 else { return }
            told = done
            progress?(done, text())
        }

        for start in stride(from: 0, to: sources.count, by: window) {
            if isCancelled() { desk.report.wasCancelled = true; break }
            let range = start..<min(start + window, sources.count)
            tell(start, String(localized: "Se importă \(desk.report.files[start].name)…", comment: "Import progress"))
            for parsed in await Self.parse(sources, range, width: width, keepsCollections: keepsCollections, isCancelled: isCancelled) {
                desk.report.files[parsed.file].reached = true
                desk.report.files[parsed.file].failure = parsed.failure
                desk.waiting += parsed.records.enumerated().map { Item(file: parsed.file, part: $0, record: $1) }
            }
            if isCancelled() { desk.report.wasCancelled = true; break }
            desk.isChosen = sources.count == 1 && sources[0].folder == nil && desk.waiting.count == 1
            while desk.waiting.count >= Self.batchSize || (range.upperBound == sources.count && !desk.waiting.isEmpty) {
                if isCancelled() { desk.report.wasCancelled = true; break }
                let batch = Array(desk.waiting.prefix(Self.batchSize))
                desk.waiting.removeFirst(batch.count)
                guard await save(batch, isLast: false, &desk) else { return desk.report }
            }
            if desk.report.wasCancelled { break }
        }
        desk.later = desk.later.enumerated().sorted { ($1.element.fit, $0.offset) < ($0.element.fit, $1.offset) }.map(\.element)
        while !desk.later.isEmpty, !desk.report.wasCancelled {
            if isCancelled() { desk.report.wasCancelled = true; break }
            tell(sources.count, String(localized: "Se importă \(desk.report.files[desk.later[0].file].name)…", comment: "Import progress"))
            let next = Array(desk.later.prefix(Self.batchSize))
            let again = Set(next.filter { $0.record == nil }.map(\.file)).sorted()
            var read: [Int: Parsed] = [:]
            for parsed in await Self.parse(again.map { sources[$0] }, 0..<again.count, width: width, keepsCollections: keepsCollections, isCancelled: isCancelled) {
                read[again[parsed.file]] = parsed
            }
            if isCancelled() { desk.report.wasCancelled = true; break }
            desk.later.removeFirst(next.count)
            let batch = next.compactMap { item -> Item? in
                if let record = item.record { return Item(file: item.file, part: item.part, record: record) }
                if let records = read[item.file]?.records, records.indices.contains(item.part) { return Item(file: item.file, part: item.part, record: records[item.part]) }
                // It was there a minute ago.
                desk.report.files[item.file].failure = read[item.file]?.failure ?? SongImportError.noSongsFound.localizedDescription
                return nil
            }
            guard await save(batch, isLast: true, &desk) else { return desk.report }
        }
        // Read, and not all of it written when Stop came: such a file had its
        // check mark, and nothing said that five of its songs are missing.
        for file in Set(desk.waiting.map(\.file) + desk.later.map(\.file)) {
            desk.report.files[file].reached = false
        }
        progress?(1, String(localized: "Gata!", comment: "Import progress"))
        return desk.report
    }

    /// False when it could not be saved: nothing of the batch is in the library
    /// then. The files after it were not reached: what stopped this save (a full
    /// disk) stops the next one too.
    private func save(_ batch: [Item], isLast: Bool, _ desk: inout Desk) async -> Bool {
        do {
            desk.later += try await write(batch, isLast: isLast, isChosen: desk.isChosen, written: &desk.written, report: &desk.report)
            return true
        } catch {
            let reason = String(localized: "Could not be saved: \(error.localizedDescription)", comment: "Import error")
            for file in Set(batch.map(\.file)) { desk.report.files[file].failure = reason }
            for file in Set(desk.waiting.map(\.file) + desk.later.map(\.file)).subtracting(batch.map(\.file)) {
                desk.report.files[file].reached = false
            }
            return false
        }
    }

    /// Their names, with as many of the folders before them as tells two files
    /// called 001.txt apart.
    static func names(of files: [URL]) -> [String] {
        var names = files.map(\.lastPathComponent)
        for length in 2...5 {
            let count = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
            let alike = names.indices.filter { count[names[$0]]! > 1 }
            if alike.isEmpty { break }
            for index in alike { names[index] = files[index].pathComponents.suffix(length).joined(separator: "/") }
        }
        return names
    }

    // MARK: Parsing

    /// Stop is looked at before each file: a hundred collections of thousands of
    /// songs were read to the end after it.
    private static func parse(_ sources: [Source], _ range: Range<Int>, width: Int, keepsCollections: Bool,
                              isCancelled: @Sendable () -> Bool) async -> [Parsed] {
        await withTaskGroup(of: Parsed.self) { group in
            var next = range.lowerBound
            func start() {
                guard next < range.upperBound, !isCancelled() else { return }
                let index = next, source = sources[index]
                next += 1
                group.addTask { await parse(source, index: index, keepsCollections: keepsCollections) }
            }
            for _ in 0..<width { start() }
            var out: [Parsed] = []
            for await parsed in group {
                out.append(parsed)
                start()
            }
            return out.sorted { $0.file < $1.file }
        }
    }

    private static func parse(_ source: Source, index: Int, keepsCollections: Bool) async -> Parsed {
        guard let format = ImportService.detectSongFormat(fileURL: source.url),
              let importer = ImportService.makeSongImporter(for: format) else {
            return Parsed(file: index, failure: String(
                localized: "Format necunoscut (acceptat: TopPresenter/OpenSong/OpenLyrics, ChordPro, TXT, PPTX, PPT).",
                comment: "Import error"))
        }
        do {
            // One file may hold many songs (a collection, a ChordPro songbook).
            let records = try await importer.parseAll(fileURL: source.url).map { result in
                // Said first: what may stand among the words goes by the kind
                // of file.
                var result = result
                if result.sourceFile.isEmpty { result.sourceFile = source.url.lastPathComponent }
                var record = SongRecord(result)
                // The folder of a song that says its collection is that one's
                // name: read back in, an export had it as theme and tag.
                if let folder = source.folder, !folder.isEmpty, record.collection == nil {
                    if !record.themes.contains(folder) { record.themes.append(folder) }
                    let tags = record.tags.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    if !tags.contains(folder) { record.tags = (tags.filter { !$0.isEmpty } + [folder]).joined(separator: ", ") }
                    record.folder = folder
                }
                if !keepsCollections || record.collection?.isEmpty == true { record.collection = nil }
                return record
            }
            return records.isEmpty
                ? Parsed(file: index, failure: SongImportError.noSongsFound.localizedDescription)
                : Parsed(file: index, records: records)
        } catch {
            return Parsed(file: index, failure: error.localizedDescription)
        }
    }

    /// What the library has of the songs in a file that is open, one by one.
    @concurrent static func look(at url: URL, in container: ModelContainer) async throws -> [SongMatch] {
        let parsed = await parse(Source(url: url), index: 0, keepsCollections: true)
        if let failure = parsed.failure { throw OpenedFileError.told(failure) }
        let library: any SongLibrary = (try? await StoredSongLibrary(container: container)) ?? ModelSongLibrary(context: ModelContext(container))
        var out: [SongMatch] = []
        for start in stride(from: 0, to: parsed.records.count, by: batchSize) {
            let batch = parsed.records[start..<min(start + batchSize, parsed.records.count)]
            var pool = Pool()
            for song in try library.songs(try await library.lookalikes(of: Array(batch))) { pool.put(song) }
            out += batch.map { SongMatch.find($0, among: pool.candidates(for: $0, in: $0.collection ?? "")) }
        }
        return out
    }

    // MARK: One batch

    /// Under "Replace": the arrangements this run has written, by song and by
    /// place, with the words they had before. What a file wrote no other file
    /// writes over; the policy is about what was in the library. By the song
    /// alone, the second of two corrected files of one song, each with its own
    /// arrangement, was added beside the one it corrects.
    private typealias Written = [UUID: [Int: KnownSong.Version]]

    /// Gives back what is to be written later (`run`).
    private func write(_ batch: [Item], isLast: Bool, isChosen: Bool, written: inout Written, report: inout SongImportReport) async throws -> [Later] {
        var pool = Pool()
        for song in try library.songs(await library.lookalikes(of: batch.map(\.record), byPage: policy == .replace)) { pool.put(song) }

        // Left as they are: the editor holds the arrangements it opened, and
        // saving it writes them over whatever the import put there.
        let edited = SongEditing.open
        var changes: [SongChange] = []
        var outcomes: [(file: Int, title: String, outcome: SongImportReport.Outcome)] = []
        let (now, later) = policy == .replace && !isLast ? sorted(batch, pool) : (batch, [])
        for item in now {
            let (file, record) = (item.file, item.record)
            let collection = record.collection ?? collection
            let match = SongMatch.find(record, among: pool.candidates(for: record, in: collection, byPage: policy == .replace), target: policy == .replace ? collection : nil, written: written)
            let incoming = record.versions.map(KnownSong.Version.init)
            let outcome: SongImportReport.Outcome
            func mark(_ place: Int, of song: UUID, before: KnownSong.Version) {
                if policy == .replace, written[song]?[place] == nil { written[song, default: [:]][place] = before }
            }
            func add() -> SongImportReport.Outcome {
                let id = UUID()
                changes.append(.add(id: id, record))
                for (place, version) in incoming.enumerated() { mark(place, of: id, before: version) }
                pool.put(KnownSong(id: id, record: record, collection: collection))
                return .imported
            }
            /// What the file has and the library has not: chords for words that
            /// are there, and arrangements.
            func merge(_ missing: [Int], chords: [(from: Int, version: Int)] = [], into song: KnownSong) -> SongImportReport.Outcome {
                var known = song, added = missing
                for (from, version) in chords {
                    // Not on the words of another page: with the next import they
                    // were added as an arrangement too, and the file of that page
                    // found its own one taken.
                    let isOther = policy == .replace && incoming[from].isOfAnotherPage(than: song.versions[version])
                    if !isOther, incoming[from].sections == song.versions[version].sections {
                        changes.append(.setChords(song: song.id, version: version, record.chords(of: from)))
                        known.versions[version] = incoming[from]
                        mark(version, of: song.id, before: song.versions[version])
                    } else {
                        added.append(from)      // or cut into other stanzas
                    }
                }
                if !added.isEmpty {
                    let all = record.versionsForMerging()
                    changes.append(.append(song: song.id, added.sorted().map { all[$0] }))
                    for index in added.sorted() {
                        mark(known.versions.count, of: song.id, before: incoming[index])
                        known.versions.append(incoming[index])
                    }
                }
                pool.put(known)
                keepPlace(known)
                return .merged
            }
            /// The file in place of what is here. An arrangement the file does
            /// not have stays, as a translation that was merged in: replaced
            /// with the rest of the song, it was gone without a word. nil: there
            /// is nothing here that it is to replace.
            func replace(_ song: KnownSong, missing: [Int] = [], chords: [(from: Int, version: Int)] = []) -> SongImportReport.Outcome? {
                let done = written[song.id] ?? [:]
                var places = song.places(of: incoming, titled: record.title, written: done)
                if isChosen, places.allSatisfy({ $0 == nil }) { places = song.places(of: incoming, titled: record.title, written: done, isChosen: true) }
                // Other words altogether, with the licence number of this one:
                // mostly a translation. The only arrangement there was went for it.
                if !song.versions.isEmpty, places.allSatisfy({ $0 == nil }) { return nil }
                // What is there already, from a file before this one or twice
                // in this one, is not added again; its chords may be new.
                let given = Set(places.compactMap { $0 })
                var late: [(from: Int, version: Int)] = []
                let kept = places.indices.filter { index in
                    if places[index] != nil || missing.contains(index) { return true }
                    guard let chord = chords.first(where: { $0.from == index }) else { return false }
                    if given.contains(chord.version) { return true }
                    late.append(chord)
                    return false
                }
                let original = kept.firstIndex(of: record.original)
                    ?? kept.firstIndex { incoming[$0].sameWords(as: incoming[record.original]) }
                var part = record
                part.versions = kept.map { record.versions[$0] }
                part.original = original ?? 0
                places = kept.map { places[$0] }
                let isSong = original.map { given.count == song.versions.count || places[$0] == song.original } ?? false
                if isSong { SongPlace.keep(of: song, in: &part) }
                changes.append(.replace(song: song.id, part, places: places, isSong: isSong))
                var known = isSong ? KnownSong(id: song.id, record: part, collection: song.collection) : song
                (known.versions, known.original) = (song.versions, song.original)
                for (index, place) in places.enumerated() {
                    var new = incoming[kept[index]]
                    // It keeps the chords that are there.
                    if let place, new.chords == 0, song.versions[place].chords > 0 { (new.chords, new.harmony, new.key) = (song.versions[place].chords, song.versions[place].harmony, song.versions[place].key) }
                    if isSong, index == original { known.original = place ?? known.versions.count }
                    mark(place ?? known.versions.count, of: song.id, before: place.map { song.versions[$0] } ?? new)
                    if let place { known.versions[place] = new } else { known.versions.append(new) }
                }
                pool.put(known)
                if late.isEmpty { keepPlace(known) } else { _ = merge([], chords: late, into: known) }
                return .replaced
            }
            /// Of the arrangements with chords, those from a page that the song
            /// has none of, when it has the words with other chords only. They
            /// were written over the chords of another page before.
            func otherChords(than song: KnownSong) -> [Int] {
                incoming.indices.filter { index in
                    let version = incoming[index]
                    return version.chords > 0 && !version.page.isEmpty && !song.versions.contains { $0.isOfPage(version) || $0.sameWords(as: version) && $0.harmony == version.harmony }
                }
            }
            /// These words are here. The book they are in may not be, nor their
            /// number in it: skipped with the words, a song that stands in two
            /// books was found by one of its numbers only. So it was when the
            /// file had the chords, or another arrangement.
            @discardableResult
            func keepPlace(_ song: KnownSong) -> Bool {
                guard policy != .skip, !edited.contains(song.id), let place = SongPlace(of: record, in: song) else { return false }
                changes.append(.place(song: song.id, place))
                var known = song
                switch place {
                case .book(let book, let number): (known.book, known.number) = (book.name, number.isEmpty ? known.number : number)
                case .number(let number): known.number = number
                case .also(let theme): known.themes.append(theme)
                }
                pool.put(known)
                return true
            }
            switch match {
            case .new:
                outcome = add()
            case .known(let song, let missing, let chords) where missing.isEmpty && chords.isEmpty:
                if policy == .keepBoth, song.collection != collection {
                    outcome = add()                    // a second copy, asked for
                } else if policy == .replace, !edited.contains(song.id), let replaced = replace(song) {
                    // The words are the same; the key, the author may not be.
                    outcome = replaced
                } else if policy == .replace, !edited.contains(song.id), case let other = otherChords(than: song), !other.isEmpty {
                    outcome = merge(other, into: song)
                } else {
                    outcome = keepPlace(song) ? .merged : .skipped(Self.reason(song, "the same words"))
                }
            case .known(let song, let missing, let chords):
                switch policy {
                case .skip: outcome = .skipped(Self.reason(song, missing.isEmpty ? "the same words" : "the same song with other words"))
                case .keepBoth: outcome = add()
                case .replace, .addAsVersion:
                    outcome = edited.contains(song.id) ? .heldByEditor
                        : (policy == .replace ? replace(song, missing: missing, chords: chords) : nil) ?? merge(missing, chords: chords, into: song)
                }
            }
            outcomes.append((file, record.title, outcome))
        }
        if !changes.isEmpty {
            // A window that shows one of these holds rows that go with this
            // write. It lets go of them, and takes the song again after it.
            let replaced: Set<UUID> = Set(changes.compactMap {
                switch $0 {
                // Chords are put over parts that may be cut anew for them.
                case .replace(let id, _, _, _), .setChords(let id, _, _): id
                case .add, .append, .place: nil
                }
            })
            func tell(_ name: Notification.Name) async {
                guard !replaced.isEmpty else { return }
                await MainActor.run { NotificationCenter.default.post(name: name, object: nil, userInfo: ["songs": replaced]) }
            }
            await tell(.songsWillBeReplaced)
            let result = Result { try library.write(changes, collection: collection) }
            await tell(.songsWereReplaced)
            try result.get()
        }
        for (file, title, outcome) in outcomes { report.files[file].songs.append((title, outcome)) }
        return later
    }

    /// The files with the words of a song here, the best first, then those of
    /// new songs. And those that are only like one, for the end, where those
    /// come too that are here from another page (`Later`).
    private func sorted(_ batch: [Item], _ pool: Pool) -> (now: [Item], later: [Later]) {
        let fits = batch.map { item in
            let record = item.record, words = record.versions.map(KnownSong.Version.init), target = record.collection ?? collection
            func fit(_ songs: some Sequence<KnownSong>) -> Double {
                var own = 0.0, other = 0.0
                for song in songs {
                    let title = song.sharedTitle(with: record.title)
                    for here in song.versions {
                        for version in words {
                            let fit = version.fit(over: here, title: title)
                            if version.isOfAnotherPage(than: here) { other = max(other, fit) } else { own = max(own, fit) }
                        }
                    }
                }
                return own >= min(other, 2) ? own : -1
            }
            // As `find` does: a song of the collection it goes to, if there is one.
            let candidates = pool.candidates(for: record, in: target, byPage: true), own = fit(candidates.filter { $0.collection == target })
            return own != 0 ? own : fit(candidates)
        }
        let order = batch.indices.sorted { fits[$0] == fits[$1] ? $0 < $1 : fits[$0] > fits[$1] }
        func isLike(_ index: Int) -> Bool { fits[index] != 0 && fits[index] < 2 }
        return (order.filter { !isLike($0) }.map { batch[$0] },
                order.filter(isLike).map { Later(file: batch[$0].file, part: batch[$0].part, fit: fits[$0], record: fits[$0] < 0 ? nil : batch[$0].record) })
    }

    private static func reason(_ song: KnownSong, _ kind: String) -> String {
        let what = kind == "the same words"
            ? String(localized: "the same words", comment: "Duplicate match reason")
            : String(localized: "the same song with other words", comment: "Duplicate match reason")
        return song.collection.isEmpty ? what : "\(what) (\(song.collection))"
    }

    /// The songs a record could be, by title, licence number and words, and
    /// under "Replace" by the web page: of one that had both its title and a word
    /// corrected, the new text was added as another song.
    private struct Pool {
        private var songs: [UUID: KnownSong] = [:]
        private var titles: [String: Set<UUID>] = [:]
        private var numbers: [String: Set<UUID>] = [:]
        private var words: [Int64: Set<UUID>] = [:]
        private var pages: [String: Set<UUID>] = [:]

        mutating func put(_ song: KnownSong) {
            songs[song.id] = song
            titles[SongText.key(song.title), default: []].insert(song.id)
            if !song.ccli.isEmpty { numbers[song.ccli, default: []].insert(song.id) }
            for digest in song.versions.compactMap(\.digest) { words[digest, default: []].insert(song.id) }
            for version in song.versions where !version.page.isEmpty { pages[version.page, default: []].insert(song.id) }
        }

        /// Those of the collection the songs go to first: of two that match, the
        /// other one was found about half the time, and "Keep both" added the
        /// same song to the collection once more.
        func candidates(for record: SongRecord, in collection: String, byPage: Bool = false) -> [KnownSong] {
            var ids = titles[SongText.key(record.title)] ?? []
            ids.formUnion(numbers[record.ccliNumber] ?? [])
            for digest in record.versions.compactMap({ SongText.digest($0.text) }) { ids.formUnion(words[digest] ?? []) }
            if byPage { for version in record.versions { ids.formUnion(pages[KnownSong.Version.page(of: version.source)] ?? []) } }
            // A steady order: the same import gives the same library.
            let found = ids.sorted { $0.uuidString < $1.uuidString }.compactMap { songs[$0] }
            return found.filter { $0.collection == collection } + found.filter { $0.collection != collection }
        }
    }
}
