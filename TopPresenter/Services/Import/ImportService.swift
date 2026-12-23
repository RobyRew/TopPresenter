//
//  ImportService.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import Foundation
import SwiftData

/// Central service that coordinates all import operations.
/// Uses the importer registry pattern to support multiple formats modularly.
final class ImportService {
    // MARK: - Importer Registries

    /// Fresh importer per import (nonisolated factory). The XML importers carry
    /// mutable parser state, so SHARED instances were a latent data race —
    /// a new instance per call is correct and lets imports run off-main.
    /// Add new importers here to support additional formats.
    nonisolated static func makeBibleImporter(for format: SupportedBibleFormat) -> (any BibleImporter)? {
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
    nonisolated static func makeSongImporter(for format: SupportedSongFormat) -> (any SongImporter)? {
        switch format {
        case .topPresenterJSON: return TopPresenterSongImporter()
        case .openSongXML: return OpenSongImporter()
        case .openLyricsXML: return OpenLyricsImporter()
        case .chordPro: return ChordProImporter()
        case .plainText: return PlainTextSongImporter()
        case .powerPoint: return PowerPointSongImporter()
        }
    }

    // MARK: - Telling formats apart

    /// The start of a file as text, to tell its format by. Bytes that are no
    /// UTF-8 (a character cut in two by the end of the window, a legacy code
    /// page) become U+FFFD: a file whose window ended inside an "ă" was "not
    /// recognised". 64 KB, because a long foreword comes before the books.
    nonisolated static func probeHead(_ fileURL: URL, bytes: Int = 64_000) -> String? {
        guard let data = headOfFile(fileURL, bytes: bytes) else { return nil }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            // Whole units only, so that the cut is never inside one.
            return String(data: data.prefix(data.count & ~1), encoding: .utf16)
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Read, not mapped: a scan asks this of tens of thousands of files.
    nonisolated private static func headOfFile(_ url: URL, bytes: Int) -> Data? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        return try? file.read(upToCount: bytes) ?? Data()
    }

    /// The Bible format of a file, or of a folder that is one Bible in USFM, a
    /// file for each book. nil when it is neither.
    nonisolated static func detectBibleFormat(fileURL: URL) -> SupportedBibleFormat? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory) else { return nil }
        if isDirectory.boolValue { return USFMBibleImporter.isOneBible(folder: fileURL) ? .usfm : nil }

        let ext = fileURL.pathExtension.lowercased()
        // Not a TopPresenter format, as in `detectSongFormat`.
        if ext == "json" { return nil }

        // By content first: a name says what someone called the file.
        guard let header = probeHead(fileURL) else { return nil }
        if header.hasPrefix("SQLite format 3") { return .mySword }
        if header.contains("\"TopPresenter Bible\"") { return .topPresenter }

        if ext == TopPresenterFormat.bible.fileExtension, header.contains("\"format\""), header.contains("\"books\"") { return .topPresenter }
        if USFMBibleImporter.fileExtensions.contains(ext) { return .usfm }
        if header.contains("<osis") || header.contains("osis.xsd") { return .osisXML }
        if header.range(of: "<xmlbible", options: .caseInsensitive) != nil || header.contains("<BIBLEBOOK") || header.contains("zefania") {
            return .zefaniaXML
        }
        if header.contains("\\id "), header.contains("\\c ") || header.contains("\\v ") { return .usfm }
        return isUnbound(header) ? .unboundBible : nil
    }

    /// "#columns" on top, or rows of a book, a chapter and a verse between tabs.
    nonisolated private static func isUnbound(_ header: String) -> Bool {
        var rows = 0
        for line in header.split(whereSeparator: \.isNewline).prefix(60) {
            if line.hasPrefix("#") {
                if line.dropFirst().trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("columns") { return true }
                continue
            }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard fields.count >= 4, UnboundBibleImporter.bookNumber(from: String(fields[0])) > 0,
                  fields[1...2].allSatisfy({ Int($0.trimmingCharacters(in: .whitespaces)) != nil }) else { return false }
            rows += 1
        }
        return rows > 0
    }

    // MARK: - Song Import

    /// What a song import did. `collection` is the caller's object for the
    /// collection it went into.
    nonisolated struct SongBatchResult {
        var collection: SongCollection?
        var report: SongImportReport

        var importedTitles: [String] { report.importedTitles }
        var mergedTitles: [String] { report.mergedTitles }
        var replacedTitles: [String] { report.replacedTitles }
        var skipped: [(title: String, matchedOn: String)] { report.skipped }
        var failures: [(file: String, reason: String)] { report.failures }
        var wasCancelled: Bool { report.wasCancelled }
    }

    /// Imports any mix of song files and folders into one collection. The
    /// format of each file is told from its extension and content.
    /// `folderTagged`: files in `urls` that a caller found by walking a folder
    /// itself. They are tagged with their folder's name, as the files of a
    /// folder passed here directly are.
    nonisolated static func importSongItems(
        urls: [URL],
        folderTagged: Set<URL> = [],
        collectionName: String,
        modelContext: ModelContext,
        duplicateResolution: SongDuplicateResolution = .addAsVersion,
        isCancelled: @escaping @Sendable () -> Bool = { false },
        progressHandler: (@Sendable (Double, String) -> Void)? = nil
    ) async -> SongBatchResult {
        // The scope of a chosen folder stays open for the whole import: its
        // files are read one at a time, well after this loop.
        var openedRoots: [URL] = []
        defer { for root in openedRoots { root.stopAccessingSecurityScopedResource() } }
        var sources: [SongImport.Source] = []
        var emptyFolders: [SongImportReport.File] = []
        for url in urls {
            if url.startAccessingSecurityScopedResource() { openedRoots.append(url) }
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
                let files = recursiveSongFiles(in: url)
                if files.isEmpty {
                    emptyFolders.append(.init(name: url.lastPathComponent,
                                              failure: String(localized: "Directorul este gol.", comment: "Import error"), reached: true))
                }
                sources += files.map { .init(url: $0, folder: $0.deletingLastPathComponent().lastPathComponent) }
            } else {
                sources.append(.init(url: url, folder: folderTagged.contains(url) ? url.deletingLastPathComponent().lastPathComponent : nil))
            }
        }
        let trimmed = collectionName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? String(localized: "Cântece importate", comment: "Default name for a song collection") : trimmed

        // A library on disk, or one in memory (tests, previews).
        let library: any SongLibrary = (try? await StoredSongLibrary(container: modelContext.container))
            ?? ModelSongLibrary(context: modelContext)
        var report = sources.isEmpty ? SongImportReport(files: [])
            : await SongImport(collection: name, policy: duplicateResolution, library: library)
                .run(sources, isCancelled: isCancelled, progress: progressHandler)
        report.files += emptyFolders
        if report.files.contains(where: { $0.songs.contains { if case .skipped = $0.outcome { false } else { true } } }) {
            Notification.Name.postLibraryChange(.song)
        }
        let found = try? modelContext.fetch(FetchDescriptor<SongCollection>(predicate: #Predicate { $0.name == name })).first
        return SongBatchResult(collection: found ?? nil, report: report)
    }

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

    /// Gives a song the content of a parsed file: used by the song editor's
    /// Cancel, which rebuilds the song from the snapshot taken when it opened.
    ///
    /// - `preservesTimestamps`: cancelling an edit changed nothing, so
    ///   `modifiedDate` is left exactly as it was.
    /// - `preservingVersionIDs`: the rebuilt arrangements are the SAME ones, so
    ///   they get their ids back; sessions and the history point at them.
    ///   Only when there are as many as before: if an edit added or removed
    ///   one, position no longer says which is which.
    nonisolated static func applyResult(_ result: SongImportResult, to song: Song, modelContext: ModelContext,
                                        preservesTimestamps: Bool = false, preservingVersionIDs: Bool = false) {
        let modified = song.modifiedDate
        song.fill(with: SongRecord(result), versionIDs: preservingVersionIDs ? song.sortedVersions.map(\.id) : [], in: modelContext)
        if preservesTimestamps { song.modifiedDate = modified }
        Notification.Name.postSongChange([song.id])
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
        modelContext.saveOrReport()
        Notification.Name.postSongChange([song.id])
    }
}

/// What to do when an imported song matches one already in the library.
nonisolated enum SongDuplicateResolution {
    case addAsVersion   // append the import as a new version of the existing song
    case replace        // delete the existing song, import fresh
    case keepBoth       // import as a separate song
    case skip           // ignore the import
}
