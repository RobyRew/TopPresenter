//
//  ThemePackage.swift
//  TopPresenter
//
//  A `.tptheme`: a folder with theme.json and, in media/, every file the theme
//  uses. It may come from anyone, so nothing in it is a path: what theme.json
//  calls a file is the name of one in media/, and nothing else is touched. The
//  names used to be put behind the folder as they were, and before each copy the
//  file already at that place was removed: "../../default.store" was the library.
//

import Foundation

extension PresentationManager {
    /// One media asset inside a theme package. `slot` says where it plugs in:
    /// "background" | "contentBackground:<key>" | "mediaBox:<uuid>".
    struct ThemeAssetRef: Codable, Equatable {
        var slot: String
        var file: String
        var mediaType: String = "image"

        init(slot: String, file: String, mediaType: String) {
            self.slot = slot
            self.file = file
            self.mediaType = mediaType
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            slot = try c.decodeIfPresent(String.self, forKey: .slot) ?? ""
            file = try c.decodeIfPresent(String.self, forKey: .file) ?? ""
            mediaType = try c.decodeIfPresent(String.self, forKey: .mediaType) ?? "image"
        }
    }

    /// The portable theme file format (versioned for future evolution).
    struct ThemeArchive: Codable {
        var version: Int = 1
        /// The theme's identity, so re-importing a package UPDATES the theme it
        /// came from instead of adding a second one beside it. Absent on
        /// packages exported before this existed; the resolver falls back to
        /// the name for those.
        var themeID: String = ""
        var name: String = PresentationDefaults.themeName
        var format: String = "all"
        var payload: ThemePayload = ThemePayload()
        var assets: [ThemeAssetRef] = []

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
            themeID = try c.decodeIfPresent(String.self, forKey: .themeID) ?? ""
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? PresentationDefaults.themeName
            format = try c.decodeIfPresent(String.self, forKey: .format) ?? "all"
            payload = try c.decodeIfPresent(ThemePayload.self, forKey: .payload) ?? ThemePayload()
            assets = try c.decodeIfPresent([ThemeAssetRef].self, forKey: .assets) ?? []
        }
    }

    enum ThemeIOError: LocalizedError {
        case themeNotFound
        case invalidPackage
        /// `theme.json` could not be READ, with what was actually found in its
        /// place. `.invalidPackage` said only "it is missing", which is the one
        /// thing every cause has in common and tells the operator nothing: a
        /// package that is really a zip, a folder the sandbox will not let us
        /// into, and an interrupted download all produced the same sentence.
        case unreadablePackage(reason: String)

        var errorDescription: String? {
            switch self {
            case .themeNotFound:
                return String(localized: "Tema nu a fost găsită.", comment: "Theme IO error")
            case .invalidPackage:
                return String(localized: "Pachetul de temă este invalid (lipsește theme.json).", comment: "Theme IO error")
            case .unreadablePackage(let reason):
                return String(localized: "Pachetul de temă nu a putut fi citit: \(reason)", comment: "Theme IO error")
            }
        }
    }

    /// What is actually wrong with a package whose `theme.json` would not read.
    ///
    /// A CASE, not a sentence. The message an operator sees is localized, so a
    /// test that matched on its text passed only in Romanian and broke the
    /// moment the strings were translated — and the thing worth asserting was
    /// never the wording, it was which cause was detected.
    ///
    /// Written after a report of "lipsește theme.json" that could not be
    /// reproduced: the packages were valid, extracted correctly, and imported
    /// fine here. Every remaining explanation — a `.zip` under a package's name,
    /// the sandbox refusing the folder, a half-finished download — was
    /// indistinguishable in the message the operator saw.
    nonisolated enum PackageDiagnosis: Equatable {
        case missing
        /// The overwhelmingly likely one: a `.tptheme.zip` renamed, or a package
        /// that travelled through something that flattened it.
        case notAPackage
        case unreadableDirectory
        case empty
        case noThemeJSON(contents: [String])
        case themeJSONWillNotOpen(detail: String)

        var localizedReason: String {
            switch self {
            case .missing:
                return String(localized: "nu există la calea dată", comment: "Theme diagnosis")
            case .notAPackage:
                return String(localized: "este un fișier, nu un pachet — dezarhivează-l întâi",
                              comment: "Theme diagnosis")
            case .unreadableDirectory:
                return String(localized: "dosarul nu poate fi citit (permisiuni)", comment: "Theme diagnosis")
            case .empty:
                return String(localized: "pachetul este gol", comment: "Theme diagnosis")
            case .noThemeJSON(let contents):
                let listed = contents.prefix(4).joined(separator: ", ")
                return String(localized: "nu conține theme.json (conține: \(listed))",
                              comment: "Theme diagnosis")
            case .themeJSONWillNotOpen(let detail):
                return String(localized: "theme.json există dar nu poate fi deschis (\(detail))",
                              comment: "Theme diagnosis")
            }
        }
    }

    nonisolated static func diagnosePackage(at packageURL: URL, underlying: Error?) -> PackageDiagnosis {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: packageURL.path, isDirectory: &isDirectory) else { return .missing }
        guard isDirectory.boolValue else { return .notAPackage }
        guard let children = try? fm.contentsOfDirectory(atPath: packageURL.path) else {
            return .unreadableDirectory
        }
        if children.isEmpty { return .empty }
        if !children.contains("theme.json") { return .noThemeJSON(contents: children.sorted()) }
        // It is right there and still would not open — sandbox, or a broken
        // file. Carry the real error rather than paraphrasing it.
        return .themeJSONWillNotOpen(detail: underlying.map { String(describing: $0) } ?? "-")
    }
}

/// Files are read and copied away from the main thread: a video of a theme
/// took the window, and the slide in front of people, for as long as it is big.
nonisolated enum ThemePackage {
    private static let description = "theme.json", media = "media"

    /// One name, and not a way to another folder.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\0")
    }

    /// The file itself, not what a link in its place leads to.
    private static func kind(of url: URL) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
    }

    // MARK: Reading

    @concurrent static func contents(of package: URL) async throws -> Data {
        do {
            return try Data(contentsOf: package.appendingPathComponent(description))
        } catch {
            throw PresentationManager.ThemeIOError.unreadablePackage(
                reason: PresentationManager.diagnosePackage(at: package, underlying: error).localizedReason)
        }
    }

    /// Copies files of the package into `folder`: a bookmark for each, nil when
    /// there is no such file in it. Stopped between two of them, nothing is left.
    @concurrent static func copyMedia(_ names: [String], of package: URL, into folder: URL,
                                      isCancelled: @Sendable () -> Bool = { false }) async throws -> [Data?] {
        try names.map { name in
            if isCancelled() {
                try? FileManager.default.removeItem(at: folder)
                throw CancellationError()
            }
            return copyMedia(name, of: package, into: folder).flatMap(PresentationManager.makeBookmark)
        }
    }

    /// A copy from an earlier import is replaced once the new one is there.
    private static func copyMedia(_ name: String, of package: URL, into folder: URL) -> URL? {
        let shelf = package.appendingPathComponent(media, isDirectory: true), source = shelf.appendingPathComponent(name)
        guard isPlainName(name), kind(of: shelf) == .typeDirectory, kind(of: source) == .typeRegular else { return nil }
        let files = FileManager.default, copy = folder.appendingPathComponent(".new-" + UUID().uuidString)
        let place = folder.appendingPathComponent(name)
        do {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try files.copyItem(at: source, to: copy)
            if kind(of: place) != nil { try files.removeItem(at: place) }
            try files.moveItem(at: copy, to: place)
            return place
        } catch {
            try? files.removeItem(at: copy)
            return nil
        }
    }

    // MARK: Writing

    /// A package that is being made, beside its place. It is moved there when it
    /// is whole: the one it replaces was deleted first, and gone if anything went
    /// wrong. What is left of it goes with this object.
    final class Draft: Sendable {
        private let desk: URL, package: URL
        private var made: URL { desk.appendingPathComponent(package.lastPathComponent, isDirectory: true) }
        fileprivate var shelf: URL { made.appendingPathComponent(media, isDirectory: true) }

        fileprivate init(of package: URL) throws {
            let files = FileManager.default
            self.package = package
            desk = try (try? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: package, create: true))
                ?? files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: files.temporaryDirectory, create: true)
        }
        deinit { try? FileManager.default.removeItem(at: desk) }

        @concurrent func finish(with contents: Data) async throws {
            let files = FileManager.default
            try contents.write(to: made.appendingPathComponent(description))
            if files.fileExists(atPath: package.path) {
                _ = try files.replaceItemAt(package, withItemAt: made)
            } else {
                try files.moveItem(at: made, to: package)
            }
        }
    }

    /// Begins a package with these files in it. `names`: what each one is called
    /// there; nil: it could not be read.
    @concurrent static func draft(of package: URL, with files: [(name: String, bookmark: Data)]) async throws -> (draft: Draft, names: [String?]) {
        let draft = try Draft(of: package)
        try FileManager.default.createDirectory(at: draft.shelf, withIntermediateDirectories: true)
        var used: Set<String> = []
        let names = files.map { file in
            PresentationManager.withScopedBookmark(file.bookmark) { try? add($0, as: file.name, to: draft.shelf, used: &used) } ?? nil
        }
        return (draft, names)
    }

    /// Puts a file on the shelf of a package under a name no other has there,
    /// however it is written: "Logo.png" and "logo.png" are one file on a Mac.
    static func add(_ file: URL, as wanted: String, to shelf: URL, used: inout Set<String>) throws -> String {
        let name = isPlainName(wanted) ? wanted : file.lastPathComponent
        var free = name, number = 2
        while used.contains(free.lowercased()) {
            free = "\(number)-\(name)"
            number += 1
        }
        try FileManager.default.copyItem(at: file, to: shelf.appendingPathComponent(free))
        used.insert(free.lowercased())
        return free
    }
}

extension PresentationManager.ThemePayload {
    /// The bookmarks of all files it uses.
    var bookmarks: [Data] {
        [background.imageBookmark].compactMap(\.self)
            + profiles.values.flatMap { layout in ([layout.background.imageBookmark] + layout.mediaBoxes.map(\.bookmarkData)).compactMap(\.self) }
    }

    /// Goes through its files: `change` gets where one belongs, as an asset
    /// calls it, what kind it is, its name and its bookmark.
    mutating func eachFile(_ change: (_ slot: String, _ type: String, _ name: String, _ bookmark: inout Data?) -> Void) {
        change("background", background.mediaTypeRaw, background.imageName, &background.imageBookmark)
        for key in profiles.keys.sorted() {
            guard var layout = profiles[key] else { continue }
            change("profileBackground:\(key)", layout.background.mediaTypeRaw, layout.background.imageName, &layout.background.imageBookmark)
            for place in layout.mediaBoxes.indices {
                let box = layout.mediaBoxes[place]
                change("mediaBox:\(key):\(box.id.uuidString)", box.mediaTypeRaw, box.fileName, &layout.mediaBoxes[place].bookmarkData)
            }
            profiles[key] = layout
        }
    }

    /// Puts a file where its asset says.
    mutating func take(_ bookmark: Data, for asset: PresentationManager.ThemeAssetRef) {
        func fill(_ background: inout PresentationManager.BackgroundConfig) {
            background.imageBookmark = bookmark
            background.imageName = asset.file
            background.mediaTypeRaw = asset.mediaType
            background.useImage = true
        }
        let parts = asset.slot.split(separator: ":").map(String.init)
        switch parts.first {
        case "background": fill(&background)
        // The second is what the first version called it.
        case "profileBackground", "contentBackground":
            guard parts.count == 2, var layout = profiles[parts[1]] else { return }
            fill(&layout.background)
            profiles[parts[1]] = layout
        case "mediaBox":
            // The first version did not say whose box it is.
            for key in parts.count == 3 ? [parts[1]] : Array(profiles.keys) {
                guard var layout = profiles[key], let id = parts.last.flatMap({ UUID(uuidString: $0) }),
                      let place = layout.mediaBoxes.firstIndex(where: { $0.id == id }) else { continue }
                layout.mediaBoxes[place].bookmarkData = bookmark
                layout.mediaBoxes[place].mediaTypeRaw = asset.mediaType
                if layout.mediaBoxes[place].fileName.isEmpty { layout.mediaBoxes[place].fileName = asset.file }
                profiles[key] = layout
            }
        default: return
        }
    }
}

// MARK: - In and out of the gallery

extension PresentationManager {
    enum ThemeImportOutcome { case imported, replaced, skipped }

    /// Writes the package of a theme to `package`. The names of the files that
    /// could not be put in it.
    @discardableResult
    func exportTheme(id: UUID, to package: URL) async throws -> [String] {
        // As its card shows it, with what was changed in it.
        keepChanges()
        guard let theme = theme(id) else { throw ThemeIOError.themeNotFound }
        var payload = theme.payload, files: [(slot: String, type: String, name: String, bookmark: Data)] = []
        payload.eachFile { slot, type, name, bookmark in
            guard let stored = bookmark else { return }
            files.append((slot, type, name, stored))
            // It means nothing on another computer, and tells where on this one
            // the file is.
            bookmark = nil
        }
        let (draft, names) = try await ThemePackage.draft(of: package, with: files.map { ($0.name, $0.bookmark) })
        var archive = ThemeArchive()
        archive.themeID = exportID(of: id)
        archive.name = theme.name
        archive.format = theme.formatRaw
        archive.payload = payload
        archive.assets = zip(files, names).compactMap { file, name in name.map { ThemeAssetRef(slot: file.slot, file: $0, mediaType: file.type) } }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try await draft.finish(with: encoder.encode(archive))
        return zip(files, names).filter { $1 == nil }.map { file, _ in file.name.isEmpty ? file.type : file.name }
    }

    /// One of the app's is somebody's own once it was taken in from a file, and
    /// always the same one: a second file of it, changed since, takes the place
    /// of the first. Of this Mac, or the files of two people would do that too.
    private func exportID(of look: UUID) -> String {
        guard Self.builtInLooks.contains(where: { $0.id == look }) else { return look.uuidString }
        var known = defaults.dictionary(forKey: "pm_exportedLooks") as? [String: String] ?? [:]
        if let id = known[look.uuidString] { return id }
        let id = UUID().uuidString
        known[look.uuidString] = id
        defaults.set(known, forKey: "pm_exportedLooks")
        return id
    }

    /// Adds the theme of a package to the gallery, its files copied into the
    /// app's own folder.
    ///
    /// A theme is known by its id: opened again after a change, the package
    /// REPLACES the theme it came from. One that only has the name of another is
    /// another theme and gets a name of its own.
    ///
    /// `run`: what a whole import shares; without it each package computes the
    /// digest of every theme again. `policy`: for a theme that is here already
    /// and looks different. What was done is in `lastThemeImportOutcome`, and
    /// what was missing in `lastThemeImportSkippedAssets`.
    @discardableResult
    func importTheme(from package: URL, run: ImportRun? = nil, policy: DuplicatePolicy = .replace,
                     isCancelled: @escaping @Sendable () -> Bool = { false }) async throws -> Theme {
        lastThemeImportSkippedAssets = []
        lastThemeImportOutcome = .imported
        let isOpen = package.startAccessingSecurityScopedResource()
        defer { if isOpen { package.stopAccessingSecurityScopedResource() } }
        var archive = try JSONDecoder().decode(ThemeArchive.self, from: await ThemePackage.contents(of: package))
        archive.payload.text = archive.payload.text.limited()
        archive.payload.profiles = archive.payload.profiles.mapValues { $0.limited() }

        let incoming = ThemeIdentity(id: archive.themeID, name: archive.name, payloadDigest: Self.digest(of: archive.payload))
        let known = themes.map { Self.identity(of: $0, run: run) }
        var same: Int?
        switch DuplicateResolver.verdict(for: incoming, against: known) {
        case .identical(let match):
            lastThemeImportOutcome = .skipped
            return themes[match.existingIndex]
        // By its id, not by its name: importing somebody's "Default" replaced
        // the operator's own.
        case .sameIdentityDifferentContent(let match) where !incoming.id.isEmpty && known[match.existingIndex].id == incoming.id:
            same = match.existingIndex
        default: break
        }
        if let same, policy == .skip {
            lastThemeImportOutcome = .skipped
            return themes[same]
        }
        let isReplaced = same != nil && policy != .keepBoth
        // The id it has wherever it goes, unless this is a second one of it.
        let id = same != nil && !isReplaced ? UUID() : UUID(uuidString: archive.themeID) ?? UUID()

        var payload = archive.payload, skipped: [String] = []
        payload.eachFile { _, type, name, bookmark in
            // The first version left one only where it could not put the file in.
            if bookmark != nil { skipped.append(name.isEmpty ? type : name) }
            bookmark = nil
        }
        // Every import has a folder of its own: another theme, or the look that
        // is on, may have the picture the last one brought under the same name.
        let folder = themeMediaFolder(of: id).appendingPathComponent(UUID().uuidString, isDirectory: true)
        mediaBeingCopied = folder
        defer { mediaBeingCopied = nil }
        let copies = try await ThemePackage.copyMedia(archive.assets.map(\.file), of: package, into: folder, isCancelled: isCancelled)
        for (asset, bookmark) in zip(archive.assets, copies) {
            if let bookmark { payload.take(bookmark, for: asset) } else { skipped.append(asset.file) }
        }
        lastThemeImportSkippedAssets = skipped

        var theme = Theme(id: id, name: archive.name, formatRaw: archive.format, payload: payload)
        // Looked for again: the gallery may have changed while the files were
        // copied.
        if isReplaced, let place = themes.firstIndex(where: { $0.id == id }) {
            run?.themeDigests[id] = nil
            let before = themes[place].payload
            themes[place] = theme
            // Whoever wears it gets the new one. The old one stayed on, and was
            // taken for what had been changed in the new one from then on.
            undoChanges(of: id, from: before)
            lastThemeImportOutcome = .replaced
            removeUnusedMedia(ofTheme: id)
        } else {
            theme.name = uniqueThemeName(archive.name)
            themes.append(theme)
        }
        return theme
    }

    /// `run` keeps the digest: it is made of the whole theme.
    static func identity(of theme: Theme, run: ImportRun? = nil) -> ThemeIdentity {
        let digest = run?.themeDigests[theme.id] ?? digest(of: theme.payload)
        run?.themeDigests[theme.id] = digest
        return ThemeIdentity(id: theme.id.uuidString, name: theme.name, payloadDigest: digest)
    }

    /// Of the look alone: its files are others in every copy of the theme, and
    /// may have another name in the package.
    static func digest(of payload: ThemePayload) -> String {
        var look = payload
        look.eachFile { _, _, _, bookmark in bookmark = nil }
        look.background.imageName = ""
        for key in look.profiles.keys {
            look.profiles[key]?.background.imageName = ""
            for place in look.profiles[key]!.mediaBoxes.indices { look.profiles[key]!.mediaBoxes[place].fileName = "" }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(look)).map { ContentFingerprint.digest(of: $0) } ?? ""
    }

    // MARK: The files of themes

    /// Outside the package: a theme goes on when that is deleted.
    func themeMediaFolder(of id: UUID) -> URL { themeMediaRoot.appendingPathComponent(id.uuidString, isDirectory: true) }

    /// The files of a theme that was deleted or imported again, without those
    /// that a look has which is on or can still come back: they all stayed for
    /// good.
    func removeUnusedMedia(ofTheme id: UUID) {
        let files = FileManager.default, folder = themeMediaFolder(of: id)
        guard let parts = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        var looks: [ThemePayload] = themes.map(\.payload)
        looks += changedLooks.values
        looks.append(currentLook)
        for step in undoSteps + redoSteps {
            looks.append(step.payload)
            looks += step.changedLooks.values
        }
        looks += [shownLook, themePreview].compactMap { $0?.payload }
        func path(_ url: URL) -> String { url.standardizedFileURL.resolvingSymlinksInPath().path }
        // Deleted while a package of it was copied, the theme came back without
        // the files copied until then.
        let used = Set(looks.flatMap(\.bookmarks)).compactMap { Self.withScopedBookmark($0, path) } + [mediaBeingCopied].compactMap { $0 }.map(path)
        let unused = parts.filter { part in
            let part = path(part)
            return !used.contains { $0 == part || $0.hasPrefix(part + "/") }
        }
        for part in unused.count == parts.count ? [folder] : unused { try? files.removeItem(at: part) }
    }
}
