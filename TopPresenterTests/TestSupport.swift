//
//  TestSupport.swift
//  TopPresenterTests
//
//  What the suites share.
//

import Testing
import Foundation
import UniformTypeIdentifiers
import Compression
import SwiftUI
import SwiftData
@testable import TopPresenter

/// A `PresentationManager` on a throwaway settings suite.
///
/// The test host runs inside the real app bundle, so a plain
/// `makeTestManager()` read AND wrote the operator's actual saved layouts,
/// themes and settings. That corrupted real data on every run, and left tests
/// depending on whatever the previous run happened to leave behind. Each manager
/// now gets its own empty domain and therefore its own clean defaults.
/// A manager with NO output window, which is what a test almost always wants.
///
/// The window lookup inside `PresentationManager` is process-global, so before
/// this every test manager drove the test HOST's real presentation window. Tests
/// that hide it (to exercise the staged-show path) then changed the behaviour of
/// every test running in parallel: a show is applied 60 ms later
/// when the window exists and is hidden, so an assertion made right after a show
/// read stale content. `liveContentCarriesVerseRuns` failed about one run in
/// five that way, and nothing in its body hinted why.
///
/// Without a window every show is applied at once, so a
/// test can assert on `liveContent` the moment it returns.
@MainActor func makeTestManager(_ store: UserDefaults? = nil) -> PresentationManager {
    makeTestManager(store, displays: TestDisplays("laptop"))
}

/// The displays a test plugs in and out, and what the output does about it.
@MainActor func makeTestManager(_ store: UserDefaults? = nil, displays: TestDisplays, windows: [NSWindow] = []) -> PresentationManager {
    PresentationManager(defaults: store ?? makeTestDefaults(), displays: displays.source,
                        themeMediaRoot: FileManager.default.temporaryDirectory.appending(path: "theme-media-" + UUID().uuidString),
                        windows: { windows })
}

@MainActor final class TestDisplays {
    var all: [OutputDisplay]
    /// The first one, as long as it is there.
    var operators: OutputDisplay.ID? { all.first?.id }

    init(_ ids: String...) { all = ids.map(Self.display) }

    static func display(_ id: String) -> OutputDisplay {
        OutputDisplay(id: id, name: id, frame: CGRect(x: 0, y: 0, width: 320, height: 180))
    }
    func plug(_ id: String) { all.append(Self.display(id)) }
    func unplug(_ id: String) { all.removeAll { $0.id == id } }

    var source: DisplaySource { DisplaySource(displays: { self.all }, operatorDisplay: { self.operators }) }
}

/// A manager wired to a presentation window this test OWNS, for the two tests
/// that are about staging itself. It starts hidden, which is the condition that
/// makes a show wait.
///
/// Owning the window is the point: the staging tests used to borrow the host
/// app's, which is what leaked staging into everyone else's tests.
@MainActor func makeStagingTestManager() -> (PresentationManager, NSWindow) {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 240),
                          styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.identifier = NSUserInterfaceItemIdentifier(WindowIdentifiers.presentation)
    // With the operator's display alone nothing is staged: there is no output to wait for.
    return (makeTestManager(displays: TestDisplays("laptop", "projector"), windows: [window]), window)
}

/// An empty settings domain. Pass the SAME one to two managers to test that a
/// setting survives a relaunch — that is the only reason to share a store.
@MainActor func makeTestDefaults() -> UserDefaults {
    // Force-unwrap is right here: a suite name that isn't a reserved domain
    // always succeeds, and a nil would silently hand back .standard.
    UserDefaults(suiteName: "TopPresenterTests-" + UUID().uuidString)!
}

/// A folder for a library on disk. It stays until the next run: SwiftData saves
/// by itself a moment later, and a library whose folder was gone by then ended
/// the whole run with an exception, in the name of whichever test came next.
nonisolated func libraryFolder(_ name: String) throws -> URL {
    let folder = libraryFolders.appending(path: "\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// Those of earlier runs go at the first use.
nonisolated private let libraryFolders: URL = {
    let all = FileManager.default.temporaryDirectory.appending(path: "TopPresenterTests-libraries"), own = String(ProcessInfo.processInfo.processIdentifier)
    for old in (try? FileManager.default.contentsOfDirectory(atPath: all.path)) ?? [] where old != own { try? FileManager.default.removeItem(at: all.appending(path: old)) }
    return all.appending(path: own)
}()

/// A library of its own, in memory.
func memoryContainer() throws -> ModelContainer {
    try ModelContainer(for: Schema(versionedSchema: SchemaV2.self),
                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
}

/// The output with its service and its players, wired as the app wires them.
@MainActor func makeCues(_ context: ModelContext, index: SearchIndex? = nil) -> Cues {
    let pm = makeTestManager(), runner = SessionRunner(), video = VideoPlayerService(), audio = AudioPlayerManager()
    (runner.pm, runner.video, runner.audio, runner.searchIndex) = (pm, video, audio, index)
    return Cues(pm: pm, runner: runner, video: video, audio: audio, context: context)
}

extension Cues {
    /// The first slide of an item, by its place in the list.
    @discardableResult func show(_ schedule: ServiceSchedule, at index: Int = 0) -> Bool {
        show(.service(schedule.id, .init(item: schedule.sortedItems[index].id)))
    }
}
