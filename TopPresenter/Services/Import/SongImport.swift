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
        var report = SongImportReport(files: sources.map { .init(name: $0.url.lastPathComponent) })
        /// Songs written by this run. A second file of the same song is an
        /// arrangement of it, also under "Replace": the policy is about what
        /// was in the library before.
        var touched: Set<UUID> = []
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
                    try await write(batch, touched: &touched, report: &report)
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

    private func write(_ batch: [(file: Int, record: SongRecord)], touched: inout Set<UUID>,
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
        for (file, record) in batch {
            let match = SongMatch.find(record, among: pool.candidates(for: record))
            let outcome: SongImportReport.Outcome
            func add() -> SongImportReport.Outcome {
                let id = UUID()
                changes.append(.add(id: id, record))
                touched.insert(id)
                pool.put(KnownSong(id: id, record: record, collection: collection))
                return .imported
            }
            func append(_ missing: [Int], to song: KnownSong) -> SongImportReport.Outcome {
                let all = record.versionsForMerging()
                let versions = missing.map { all[$0] }
                let words = ([record.title, record.author, record.songNumber] + versions.map(\.text)).joined(separator: " ").lowercased()
                changes.append(.append(song: song.id, versions, searchText: words))
                touched.insert(song.id)
                var known = song
                known.versions += versions.map(KnownSong.Version.init)
                pool.put(known)
                return .merged
            }
            func replace(_ song: KnownSong) -> SongImportReport.Outcome {
                changes.append(.replace(song: song.id, record))
                touched.insert(song.id)
                pool.put(KnownSong(id: song.id, record: record, collection: song.collection))
                return .replaced
            }
            /// A song this run wrote is added to, never replaced.
            func mayReplace(_ song: KnownSong) -> Bool { policy == .replace && !touched.contains(song.id) && !edited.contains(song.id) }

            switch match {
            case .new:
                outcome = add()
            case .same(let song):
                if policy == .keepBoth, song.collection != collection {
                    outcome = add()                    // a second copy, asked for
                } else if mayReplace(song), song.versions.count <= record.versions.count {
                    outcome = replace(song)            // the words are the same; the key, the author may not be
                } else {
                    outcome = .skipped(Self.reason(song, "the same words"))
                }
            case .addsChords(let song, let version, let from):
                switch policy {
                case .skip: outcome = .skipped(Self.reason(song, "the same words"))
                case .keepBoth: outcome = add()
                case .replace where mayReplace(song): outcome = replace(song)
                case .replace, .addAsVersion:
                    if edited.contains(song.id) { outcome = isEdited; break }
                    let incoming = KnownSong.Version(record.versions[from])
                    if incoming.sections == song.versions[version].sections {
                        changes.append(.setLines(song: song.id, version: version, record.versions[from].sections.map(\.lines)))
                        touched.insert(song.id)
                        var known = song
                        known.versions[version] = incoming
                        pool.put(known)
                        outcome = .merged
                    } else {
                        outcome = append([from], to: song)
                    }
                }
            case .other(let song, let missing):
                switch policy {
                case .skip: outcome = .skipped(Self.reason(song, "the same song with other words"))
                case .keepBoth: outcome = add()
                case .replace where mayReplace(song): outcome = replace(song)
                case .replace, .addAsVersion: outcome = edited.contains(song.id) ? isEdited : append(missing, to: song)
                }
            }
            outcomes.append((file, record.title, outcome))
        }
        if !changes.isEmpty { try library.write(changes, collection: collection) }
        for (file, title, outcome) in outcomes { report.files[file].songs.append((title, outcome)) }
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

        func candidates(for record: SongRecord) -> [KnownSong] {
            var ids = titles[SongText.key(record.title)] ?? []
            ids.formUnion(numbers[record.ccliNumber] ?? [])
            for digest in record.versions.compactMap({ SongText.digest($0.text) }) { ids.formUnion(words[digest] ?? []) }
            // A steady order: the same import gives the same library.
            return ids.sorted { $0.uuidString < $1.uuidString }.compactMap { songs[$0] }
        }
    }
}
