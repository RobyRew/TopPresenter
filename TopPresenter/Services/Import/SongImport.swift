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

/// What became of each file, in the order the files were given.
nonisolated struct SongImportReport: Sendable {
    enum Outcome: Sendable, Equatable {
        case imported, merged, replaced
        /// Not written, with why: already there, or the policy said skip.
        case skipped(String)
    }
    struct File: Sendable {
        var name: String
        var songs: [(title: String, outcome: Outcome)] = []
        var failure: String?
        /// False for the files after a Stop or a failed save.
        var reached = false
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
        files.compactMap { file in file.failure.map { (file.name, $0) } }
    }
}

nonisolated struct SongImport {
    struct Source: Sendable {
        let url: URL
        /// The folder a file was found in: a tag and a theme for its songs.
        var folder: String?
    }

    let collection: String
    let policy: SongDuplicateResolution
    let library: any SongLibrary

    private static let batchSize = 400

    private struct Parsed: Sendable {
        var file: Int
        var records: [SongRecord] = []
        var failure: String?
    }

    func run(_ sources: [Source], isCancelled: @Sendable () -> Bool,
             progress: (@Sendable (Double, String) -> Void)?) async -> SongImportReport {
        var report = SongImportReport(files: Self.names(of: sources.map(\.url)).map { .init(name: $0) })
        var written: Written = [:]
        var waiting: [(file: Int, record: SongRecord)] = []
        let width = max(2, ProcessInfo.processInfo.activeProcessorCount - 2)
        let window = width * 16
        var lastPermille = -1

        for start in stride(from: 0, to: sources.count, by: window) {
            if isCancelled() { report.wasCancelled = true; break }
            let range = start..<min(start + window, sources.count)
            let permille = start * 1000 / sources.count
            if permille != lastPermille {
                lastPermille = permille
                let name = report.files[start].name
                progress?(Double(start) / Double(sources.count),
                          String(localized: "Se importă \(name)…", comment: "Import progress"))
            }
            for parsed in await Self.parse(sources, range, width: width) {
                report.files[parsed.file].reached = true
                report.files[parsed.file].failure = parsed.failure
                waiting += parsed.records.map { (parsed.file, $0) }
            }
            while waiting.count >= Self.batchSize || (range.upperBound == sources.count && !waiting.isEmpty) {
                if isCancelled() { report.wasCancelled = true; break }
                let batch = Array(waiting.prefix(Self.batchSize))
                waiting.removeFirst(batch.count)
                do {
                    try await write(batch, written: &written, report: &report)
                } catch {
                    // Nothing of this batch is in the library. The files after
                    // it were not reached: what stopped this save (a full disk)
                    // stops the next one too.
                    let reason = String(localized: "Could not be saved: \(error.localizedDescription)", comment: "Import error")
                    for file in Set(batch.map(\.file)) { report.files[file].failure = reason }
                    for file in Set(waiting.map(\.file)).subtracting(batch.map(\.file)) { report.files[file].reached = false }
                    return report
                }
            }
            if report.wasCancelled { break }
        }
        // Read but not written when Stop came.
        for file in Set(waiting.map(\.file)) where report.files[file].songs.isEmpty { report.files[file].reached = false }
        progress?(1, String(localized: "Gata!", comment: "Import progress"))
        return report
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

    private static func parse(_ sources: [Source], _ range: Range<Int>, width: Int) async -> [Parsed] {
        await withTaskGroup(of: Parsed.self) { group in
            var next = range.lowerBound
            func start() {
                guard next < range.upperBound else { return }
                let index = next, source = sources[index]
                next += 1
                group.addTask { await parse(source, index: index) }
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

    private static func parse(_ source: Source, index: Int) async -> Parsed {
        guard let format = ImportService.detectSongFormat(fileURL: source.url),
              let importer = ImportService.makeSongImporter(for: format) else {
            return Parsed(file: index, failure: String(
                localized: "Format necunoscut (acceptat: TopPresenter/OpenSong/OpenLyrics, ChordPro, TXT, PPTX, PPT).",
                comment: "Import error"))
        }
        do {
            // One file may hold many songs (a collection, a ChordPro songbook).
            let records = try await importer.parseAll(fileURL: source.url).map { result in
                var record = SongRecord(result)
                if record.sourceFile.isEmpty { record.sourceFile = source.url.lastPathComponent }
                if let folder = source.folder, !folder.isEmpty {
                    if !record.themes.contains(folder) { record.themes.append(folder) }
                    let tags = record.tags.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                    if !tags.contains(folder) { record.tags = (tags.filter { !$0.isEmpty } + [folder]).joined(separator: ", ") }
                }
                return record
            }
            return records.isEmpty
                ? Parsed(file: index, failure: SongImportError.noSongsFound.localizedDescription)
                : Parsed(file: index, records: records)
        } catch {
            return Parsed(file: index, failure: error.localizedDescription)
        }
    }

    // MARK: One batch

    /// Under "Replace": the arrangements this run has written, by song and by
    /// place, with the words they had before. What a file wrote no other file
    /// writes over; the policy is about what was in the library. By the song
    /// alone, the second of two corrected files of one song, each with its own
    /// arrangement, was added beside the one it corrects.
    private typealias Written = [UUID: [Int: KnownSong.Version]]

    private func write(_ batch: [(file: Int, record: SongRecord)], written: inout Written,
                       report: inout SongImportReport) async throws {
        var pool = Pool()
        for song in try library.songs(await library.lookalikes(of: batch.map(\.record))) { pool.put(song) }

        // Left as they are: the editor holds the arrangements it opened, and
        // saving it writes them over whatever the import put there.
        let edited = SongEditing.open
        let isEdited = SongImportReport.Outcome.skipped(
            String(localized: "the same song, which is open in the editor", comment: "Duplicate match reason"))
        var changes: [SongChange] = []
        var outcomes: [(file: Int, title: String, outcome: SongImportReport.Outcome)] = []
        for (file, record) in inOrder(batch, pool) {
            let match = SongMatch.find(record, among: pool.candidates(for: record, in: collection)), incoming = record.versions.map(KnownSong.Version.init)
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
                    if incoming[from].sections == song.versions[version].sections {
                        changes.append(.setChords(song: song.id, version: version, record.chords(of: from)))
                        known.versions[version] = incoming[from]
                        mark(version, of: song.id, before: song.versions[version])
                    } else {
                        added.append(from)      // cut into other stanzas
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
                    let new = incoming[kept[index]]
                    if isSong, index == original { known.original = place ?? known.versions.count }
                    mark(place ?? known.versions.count, of: song.id, before: place.map { song.versions[$0] } ?? new)
                    if let place { known.versions[place] = new } else { known.versions.append(new) }
                }
                pool.put(known)
                if late.isEmpty { keepPlace(known) } else { _ = merge([], chords: late, into: known) }
                return .replaced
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
                } else {
                    outcome = keepPlace(song) ? .merged : .skipped(Self.reason(song, "the same words"))
                }
            case .known(let song, let missing, let chords):
                switch policy {
                case .skip: outcome = .skipped(Self.reason(song, missing.isEmpty ? "the same words" : "the same song with other words"))
                case .keepBoth: outcome = add()
                case .replace, .addAsVersion:
                    outcome = edited.contains(song.id) ? isEdited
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
                case .replace(let id, _, _, _): id
                case .add, .append, .setChords, .place: nil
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
    }

    /// Under "Replace" the files that go best with what is here come first: a
    /// short arrangement took the place of the long one, whose own file was
    /// further on in the folder and was added as another.
    private func inOrder(_ batch: [(file: Int, record: SongRecord)], _ pool: Pool) -> [(file: Int, record: SongRecord)] {
        guard policy == .replace else { return batch }
        let fits = batch.map { _, record in
            let words = record.versions.map(KnownSong.Version.init)
            return pool.candidates(for: record, in: collection).flatMap { song in
                let title = song.sharedTitle(with: record.title)
                return song.versions.flatMap { here in words.map { $0.fit(over: here, title: title) } }
            }.max() ?? 0
        }
        return batch.indices.sorted { fits[$0] == fits[$1] ? $0 < $1 : fits[$0] > fits[$1] }.map { batch[$0] }
    }

    private static func reason(_ song: KnownSong, _ kind: String) -> String {
        let what = kind == "the same words"
            ? String(localized: "the same words", comment: "Duplicate match reason")
            : String(localized: "the same song with other words", comment: "Duplicate match reason")
        return song.collection.isEmpty ? what : "\(what) (\(song.collection))"
    }

    /// The songs a record could be, by title, licence number and words.
    private struct Pool {
        private var songs: [UUID: KnownSong] = [:]
        private var titles: [String: Set<UUID>] = [:]
        private var numbers: [String: Set<UUID>] = [:]
        private var words: [Int64: Set<UUID>] = [:]

        mutating func put(_ song: KnownSong) {
            songs[song.id] = song
            titles[SongText.key(song.title), default: []].insert(song.id)
            if !song.ccli.isEmpty { numbers[song.ccli, default: []].insert(song.id) }
            for digest in song.versions.compactMap(\.digest) { words[digest, default: []].insert(song.id) }
        }

        /// Those of the collection the songs go to first: of two that match, the
        /// other one was found about half the time, and "Keep both" added the
        /// same song to the collection once more.
        func candidates(for record: SongRecord, in collection: String) -> [KnownSong] {
            var ids = titles[SongText.key(record.title)] ?? []
            ids.formUnion(numbers[record.ccliNumber] ?? [])
            for digest in record.versions.compactMap({ SongText.digest($0.text) }) { ids.formUnion(words[digest] ?? []) }
            // A steady order: the same import gives the same library.
            let found = ids.sorted { $0.uuidString < $1.uuidString }.compactMap { songs[$0] }
            return found.filter { $0.collection == collection } + found.filter { $0.collection != collection }
        }
    }
}
