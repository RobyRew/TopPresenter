//
//  StoreRecovery.swift
//  TopPresenter
//
//  Opening the library, in a way that cannot stop the app from starting.
//
//  Opening a store is an I/O operation with several ordinary ways to fail: a
//  `-wal` sidecar left behind by a crash or a copy-while-open, a migration that
//  cannot be inferred, a disk that is full, a file the sandbox will not hand
//  over. It was treated as an invariant (`fatalError` in the catch), so any of
//  those was a crash at launch, on the Sunday morning, with the library usually
//  the only copy.
//
//  THE LADDER
//  ----------
//  Each rung is tried in order and nothing of the operator's is ever deleted,
//  only moved aside, with the destination reported:
//
//   1. Open it, and once more after a moment.
//   2. Move the `-wal`/`-shm` sidecars aside and open again. The common case:
//      the store is intact and its sidecars are not. It costs whatever was
//      committed to the log and not yet written into the store, so it is
//      second, and the sidecars are kept.
//   3. Put the whole store aside and start empty. Only when a new one can be
//      made in its place: with a full disk it cannot, and the library was left
//      in its folder while the next launch, with space again, opened an empty
//      one and said nothing.
//   4. Fall back to memory, so the app opens and can SAY that the disk is full
//      instead of dying in a way that looks like a broken app.
//
//  A library that was put aside can be brought back (`requestReturn`, in
//  Settings): the store may open again after an update, or in the version that
//  wrote it.
//

import Foundation
import SwiftData

nonisolated enum StoreRecovery {

    enum Result: Sendable, Equatable {
        case opened
        /// The store was fine; its sidecars were not.
        case openedAfterMovingSidecars(movedTo: URL)
        /// The library is a new, empty one. The old one is at `movedTo`, untouched.
        case startedFreshAfterQuarantine(movedTo: URL, reason: String)
        /// The one that was asked back still does not open, and is at `movedTo`
        /// again. This is the library that was in use.
        case returnedDidNotOpen(movedTo: URL, reason: String)
        /// A newer TopPresenter used this library last, and this one cannot open
        /// it. Nothing was moved; this session keeps its data in memory only.
        case madeByNewerBuild(String)
        /// Nothing on disk worked. This session keeps its data in memory only.
        /// `movedTo`: where the library is, when it is not in its place.
        case inMemoryFallback(reason: String, movedTo: URL? = nil)

        var isClean: Bool { self == .opened }

        /// Where the old files went, when anything was moved.
        var recoveredFolder: URL? {
            switch self {
            case .opened, .madeByNewerBuild: nil
            case .openedAfterMovingSidecars(let url): url
            case .startedFreshAfterQuarantine(let url, _), .returnedDidNotOpen(let url, _): url
            case .inMemoryFallback(_, let url): url
            }
        }

        var title: String {
            switch self {
            case .opened: ""
            case .openedAfterMovingSidecars: String(localized: "Biblioteca a fost reparată", comment: "Store recovery title")
            case .startedFreshAfterQuarantine: String(localized: "Biblioteca nu a putut fi deschisă", comment: "Store recovery title")
            case .returnedDidNotOpen: String(localized: "Biblioteca nu a putut fi adusă înapoi", comment: "Store recovery title")
            case .madeByNewerBuild: String(localized: "Biblioteca este de la o versiune mai nouă", comment: "Store recovery title")
            case .inMemoryFallback: String(localized: "Nu se poate scrie pe disc", comment: "Store recovery title")
            }
        }

        /// Says what happened and, above all, WHERE the old data is.
        ///
        /// Each text is ONE line with single spaces, as its catalog key is: a
        /// multi-line literal keeps its indentation, and no key matched.
        var message: String {
            switch self {
            case .opened:
                return ""
            case .openedAfterMovingSidecars:
                return String(localized: "Un fișier auxiliar rămas după o închidere bruscă a împiedicat deschiderea. A fost mutat deoparte și biblioteca s-a deschis. Ultimele modificări dinaintea închiderii ar putea lipsi.",
                              comment: "Store recovery message")
            case .startedFreshAfterQuarantine(_, let reason):
                let text = String(localized: "TopPresenter a pornit cu o bibliotecă goală. Cea veche NU a fost ștearsă: este păstrată intactă și poate fi adusă înapoi din Setări ▸ \(String(localized: "Files", comment: "Settings tab")).",
                                  comment: "Store recovery message")
                return reason.isEmpty ? text : "\(text)\n\n\(reason)"
            case .returnedDidNotOpen(_, let reason):
                let text = String(localized: "Tot nu se deschide și este păstrată mai departe. TopPresenter folosește biblioteca de până acum.", comment: "Store recovery message")
                return reason.isEmpty ? text : "\(text)\n\n\(reason)"
            case .madeByNewerBuild(let build):
                return String(localized: "A fost folosită ultima dată cu TopPresenter build \(build), iar versiunea aceasta nu o poate deschide. A rămas neatinsă la locul ei. Instalează din nou versiunea mai nouă; până atunci NIMIC din ce faci nu se salvează.", comment: "Store recovery message")
            case .inMemoryFallback(let reason, _):
                return String(localized: "Biblioteca nu poate fi citită sau scrisă (\(reason)). TopPresenter funcționează, dar NIMIC din ce faci acum nu se salvează. Verifică spațiul liber pe disc și repornește.",
                              comment: "Store recovery message")
            }
        }
    }

    struct Outcome: Sendable {
        let container: ModelContainer
        let result: Result
    }

    /// Opens `configuration`, recovering rather than trapping.
    ///
    /// - Parameter label: a stable ASCII identifier ("library", "history") used
    ///   in the recovery FOLDER NAME. Deliberately not localized: the folder
    ///   outlives the session, and an operator reading it over the phone needs
    ///   it spellable.
    /// - Parameter isGoingBack: to the library in use until now, after another
    ///   one did not open and was put aside again.
    /// - Parameter make: opens a store; a test stands in for a full disk here.
    static func open(
        schema: Schema, configuration: ModelConfiguration, label: String,
        build: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0",
        isGoingBack: Bool = false,
        make: (Schema, ModelConfiguration) throws -> ModelContainer = { try ModelContainer(for: $0, configurations: [$1]) }
    ) -> Outcome {
        let storeURL = configuration.url
        let replaced = configuration.isStoredInMemoryOnly ? nil : applyRequestedReturn(to: storeURL, label: label)
        let wasThere = FileManager.default.fileExists(atPath: storeURL.path)
        let lastOpened = date(of: marker(of: storeURL), .modificationDate)

        var reason = ""
        func attempt() -> ModelContainer? {
            do {
                let container = try make(schema, configuration)
                if !configuration.isStoredInMemoryOnly { try? build.write(to: marker(of: storeURL), atomically: true, encoding: .utf8) }
                return container
            } catch {
                if reason.isEmpty { reason = describe(error) }
                return nil
            }
        }

        // 1
        if let container = attempt() {
            // New, beside a library that was put aside: say so, whatever
            // happened in between. Put aside after this library was last opened
            // by a build that leaves a mark, it was an older one that did it,
            // and that one told nobody.
            if !configuration.isStoredInMemoryOnly, replaced == nil, !isGoingBack, let folder = putAside(beside: storeURL, label: label).first,
               !wasThere || lastOpened.flatMap({ last in date(of: folder, .creationDate).map { $0 > last } }) ?? false {
                return Outcome(container: container, result: .startedFreshAfterQuarantine(movedTo: folder, reason: ""))
            }
            return Outcome(container: container, result: .opened)
        }
        // A store another process still has open, or a disk that is slow to
        // wake, is not a damaged store.
        Thread.sleep(forTimeInterval: 0.5)
        if let container = attempt() { return Outcome(container: container, result: .opened) }

        // Damaged it is not: a later build changed its schema. Put aside, an
        // empty library took its place, and the later build then opened that
        // one without a word.
        if let theirs = try? String(contentsOf: marker(of: storeURL), encoding: .utf8), wasThere,
           theirs.compare(build, options: .numeric) == .orderedDescending,
           let container = try? ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]) {
            return Outcome(container: container, result: .madeByNewerBuild(theirs))
        }

        // 2
        if let folder = moveSidecars(of: storeURL, label: label) {
            if let container = attempt() { return Outcome(container: container, result: .openedAfterMovingSidecars(movedTo: folder)) }
            // They were not the problem, and the log holds the newest commits:
            // back beside the store, before anything else happens to it.
            _ = bringBack(from: folder, to: storeURL, over: sidecars(of: storeURL))
        }

        // Asked back, and not to be opened: the library it changed places with
        // is the one to go on with. That one lay in its folder, and the app
        // started with nothing.
        if let replaced, let folder = quarantine(storeURL, label: label), bringBack(from: replaced, to: storeURL) {
            let previous = open(schema: schema, configuration: configuration, label: label, build: build, isGoingBack: true, make: make)
            return previous.result == .opened
                ? Outcome(container: previous.container, result: .returnedDidNotOpen(movedTo: folder, reason: reason)) : previous
        }

        // 3
        var keptAt: URL?
        if hasRoom(at: storeURL), let folder = quarantine(storeURL, label: label) {
            if let container = attempt() {
                return Outcome(container: container, result: .startedFreshAfterQuarantine(movedTo: folder, reason: reason))
            }
            if !bringBack(from: folder, to: storeURL, over: parts(of: storeURL)) { keptAt = folder }
        }

        // 4
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        if let container = try? ModelContainer(for: schema, configurations: [memory]) {
            return Outcome(container: container, result: .inMemoryFallback(reason: reason, movedTo: keptAt))
        }

        // The schema itself is unusable: a programming error, not a disk one.
        fatalError("The \(label) schema cannot be instantiated even in memory: \(reason)")
    }

    /// Beside the store: the build that opened it last.
    static func marker(of storeURL: URL) -> URL { storeURL.appendingPathExtension("build") }

    private static func date(of file: URL, _ which: FileAttributeKey) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[which] as? Date
    }

    /// The system's sentence, without the dictionaries behind it.
    private static func describe(_ error: Error) -> String {
        let error = error as NSError
        return ((error.userInfo[NSUnderlyingErrorKey] as? NSError) ?? error).localizedDescription
    }

    // MARK: Bringing one back

    /// Libraries that were put aside, the newest first.
    static func putAside(beside storeURL: URL, label: String) -> [URL] {
        let parent = storeURL.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? []
        return names.filter { $0.hasPrefix("Recovered-\(label)-store-") }.sorted(by: >).map { parent.appending(path: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.appending(path: storeURL.lastPathComponent).path) }
    }

    private static func requestKey(_ label: String) -> String { "storeToBringBack.\(label)" }

    /// Changes places with the library in use at the next launch: a store
    /// cannot be swapped while it is open.
    static func requestReturn(of folder: URL, label: String) {
        UserDefaults.standard.set(folder.lastPathComponent, forKey: requestKey(label))
    }

    static func requestedReturn(label: String) -> String? { UserDefaults.standard.string(forKey: requestKey(label)) }

    static func cancelReturn(label: String) { UserDefaults.standard.removeObject(forKey: requestKey(label)) }

    /// Where the library that was in use is now, when they changed places.
    private static func applyRequestedReturn(to storeURL: URL, label: String) -> URL? {
        guard let name = requestedReturn(label: label) else { return nil }
        // Once: a library that does not open must not be tried at every launch.
        cancelReturn(label: label)
        guard let folder = putAside(beside: storeURL, label: label).first(where: { $0.lastPathComponent == name }) else { return nil }
        let current = quarantine(storeURL, label: label)
        guard !FileManager.default.fileExists(atPath: storeURL.path) else { return nil }
        if bringBack(from: folder, to: storeURL) { return current }
        if let current { _ = bringBack(from: current, to: storeURL) }
        return nil
    }

    // MARK: Moving

    /// The store, its log, and the folder where it keeps large values.
    private static func parts(of storeURL: URL) -> [URL] {
        let parent = storeURL.deletingLastPathComponent()
        return [storeURL] + sidecars(of: storeURL)
            + [parent.appending(path: ".\(storeURL.deletingPathExtension().lastPathComponent)_SUPPORT")]
    }

    private static func sidecars(of storeURL: URL) -> [URL] {
        ["-wal", "-shm"].map { URL(fileURLWithPath: storeURL.path + $0) }
    }

    /// A rename needs no space, but the new store does.
    private static func hasRoom(at storeURL: URL) -> Bool {
        let values = try? storeURL.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey])
        return (values?.volumeAvailableCapacity ?? .max) > 20_000_000
    }

    /// Moves `-wal`/`-shm` into a timestamped folder. Returns where, or nil when
    /// there were none to move (in which case retrying would prove nothing).
    private static func moveSidecars(of storeURL: URL, label: String) -> URL? {
        setAside(sidecars(of: storeURL), of: storeURL, label: label, kind: "sidecars")
    }

    /// Moves the store with everything that belongs to it aside.
    private static func quarantine(_ storeURL: URL, label: String) -> URL? {
        setAside(parts(of: storeURL), of: storeURL, label: label, kind: "store")
    }

    /// All of the files that exist, or none: a store in one folder with its log
    /// in another has lost its newest commits.
    private static func setAside(_ files: [URL], of storeURL: URL, label: String, kind: String) -> URL? {
        let fm = FileManager.default
        let present = files.filter { fm.fileExists(atPath: $0.path) }
        guard !present.isEmpty, let folder = makeRecoveryFolder(near: storeURL, label: label, kind: kind) else { return nil }
        for file in present {
            do { try fm.moveItem(at: file, to: folder.appending(path: file.lastPathComponent)) } catch {
                _ = bringBack(from: folder, to: storeURL)
                return nil
            }
        }
        return folder
    }

    /// Puts what is in `folder` back in its place. `made`: files in those
    /// places that the attempt to open a new store left behind. A log that
    /// belongs to another store must not stay beside this one. False when the
    /// store could not be moved, and then it is still in the folder.
    private static func bringBack(from folder: URL, to storeURL: URL, over made: [URL] = []) -> Bool {
        let fm = FileManager.default
        for file in made { try? fm.removeItem(at: file) }
        for home in parts(of: storeURL) {
            let moved = folder.appending(path: home.lastPathComponent)
            guard fm.fileExists(atPath: moved.path) else { continue }
            do { try fm.moveItem(at: moved, to: home) } catch {
                if home == storeURL { return false }
            }
        }
        if (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true { try? fm.removeItem(at: folder) }
        return true
    }

    /// A folder that does not exist yet.
    ///
    /// The name carries a timestamp for the operator's benefit, but uniqueness
    /// cannot rest on it: the stamp is second-precision, and two failures inside
    /// one second landed on the SAME folder. Pinned by
    /// `asecondRecoveryDoesNotClobberTheFirst`.
    private static func makeRecoveryFolder(near storeURL: URL, label: String, kind: String) -> URL? {
        let fm = FileManager.default
        let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)T\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                               timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        let parent = storeURL.deletingLastPathComponent()
        let base = "Recovered-\(label)-\(kind)-\(stamp)"

        for attempt in 0..<100 {
            let folder = parent.appending(path: attempt == 0 ? base : "\(base)-\(attempt + 1)")
            guard !fm.fileExists(atPath: folder.path) else { continue }
            // An existing folder is an error here, not one to reuse.
            if (try? fm.createDirectory(at: folder, withIntermediateDirectories: false)) != nil { return folder }
        }
        return nil
    }
}
