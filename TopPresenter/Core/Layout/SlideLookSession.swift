//
//  SlideLookSession.swift
//  TopPresenter
//
//  The look of one slide, open in the look editor. The editor changes the look
//  of a `PresentationManager`; this one has nothing but that slide, keeps
//  nothing on the disk and shows nothing on a screen. What changes in it is
//  written into the slide.
//

import SwiftData
import SwiftUI

@Observable
final class SlideLookSession {
    let slide: PresentationSlide
    let pm: PresentationManager

    /// What was written into the slide last, or read from it.
    @ObservationIgnored private var written: Data?
    @ObservationIgnored private var writing: Task<Void, Never>?
    /// What a slide without a look of its own began with. As long as it is that,
    /// or is that again, the slide has none.
    @ObservationIgnored private var begun: PresentationManager.LayoutProfile?
    /// Files that were put on the slide, by how they were found: their names
    /// among its own.
    @ObservationIgnored private var brought: [Data: String] = [:]

    /// - Parameter look: the look of the app. A slide without one of its own
    ///   begins with that, and has it from the first change on.
    init(_ slide: PresentationSlide, look: PresentationManager.ThemePayload, screen: OutputDisplay) {
        self.slide = slide
        pm = PresentationManager(defaults: MemoryDefaults(), displays: .init(displays: { [screen] }, operatorDisplay: { nil }),
                                 themeMediaRoot: .temporaryDirectory.appending(path: "slide-look", directoryHint: .isDirectory), windows: { [] })
        pm.activeProfileKey = "text"
        read(or: look.standalone("text"))
    }

    /// Something else changed the slide, a text of it for one. A step back from
    /// here would take that away with it.
    func slideChanged() {
        guard slide.designData != written else { return }
        read(or: nil)
        (pm.undoSteps, pm.redoSteps, pm.lastUndoRegistration) = ([], [], .distantPast)
    }

    private func read(or start: PresentationManager.LayoutProfile?) {
        writing?.cancel()
        written = slide.designData
        guard let layout = SlideDesign.of(slide)?.layout ?? start else { return }
        var look = PresentationManager.ThemePayload()
        look.profiles["text"] = layout
        pm.wear(look)
        if written == nil { begun = pm.profile("text") }
    }

    /// Something changed in the editor.
    func lookChanged() {
        writing?.cancel()
        writing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { await self?.write() }
        }
    }

    /// True when the slide is another one now.
    @discardableResult
    func write() async -> Bool {
        writing?.cancel()
        guard slide.modelContext != nil else { return false }
        // A film is copied for a while, and the look is stored after it.
        let finish = RunningExports.begin()
        defer { finish() }
        if let begun, pm.profile("text") == begun {
            guard slide.designData != nil else { return false }
            (written, slide.designData) = (nil, nil)
            slide.modelContext?.saveOrReport()
            return true
        }
        await bringFiles()
        var layout = pm.profile("text")
        layout.background.imageName = name(layout.background.imageBookmark) ?? layout.background.imageName
        for place in layout.mediaBoxes.indices {
            guard let own = name(layout.mediaBoxes[place].bookmarkData) else { continue }
            // Its own name says what is in it, and nothing to people.
            if layout.mediaBoxes[place].name.isEmpty { layout.mediaBoxes[place].name = layout.mediaBoxes[place].fileName }
            layout.mediaBoxes[place].fileName = own
        }
        guard slide.modelContext != nil, let data = SlideDesign.data(of: layout), data != written else { return false }
        (written, slide.designData, slide.wearsDesign) = (data, data, true)
        slide.modelContext?.saveOrReport()
        return true
    }

    private func name(_ bookmark: Data?) -> String? { bookmark.flatMap { brought[$0] } }

    /// Its pictures are its own: the file that was chosen may be moved later.
    private func bringFiles() async {
        let layout = pm.profile("text"), own = SlideMedia.folder(of: slide.deckID).standardizedFileURL.path + "/"
        for bookmark in layout.mediaBoxes.compactMap(\.bookmarkData) + [layout.background.imageBookmark].compactMap(\.self) where brought[bookmark] == nil {
            guard let file = PresentationManager.resolveBookmark(bookmark) else { continue }
            if file.standardizedFileURL.path.hasPrefix(own) { brought[bookmark] = file.lastPathComponent; continue }
            do { brought[bookmark] = try await SlideMedia.bring(file, into: slide.deckID) } catch {
                AppNotices.shared.failed(String(localized: "The file could not be copied", comment: "Notice title"), "\(file.lastPathComponent): \(error.localizedDescription)")
                brought[bookmark] = file.lastPathComponent
            }
        }
    }

    /// The editor is closed: what is on no slide any more goes.
    func end() async {
        await write()
        if !brought.isEmpty { SlideMedia.lookLater(at: slide.deckID) }
    }
}

/// Settings of something that is there for a while.
nonisolated final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Any] = [:]

    init() { super.init(suiteName: nil)! }

    private func value(_ key: String) -> Any? { lock.withLock { values[key] } }
    private func keep(_ value: Any?, _ key: String) { lock.withLock { values[key] = value } }

    override func object(forKey key: String) -> Any? { value(key) }
    override func string(forKey key: String) -> String? { value(key) as? String }
    override func data(forKey key: String) -> Data? { value(key) as? Data }
    override func array(forKey key: String) -> [Any]? { value(key) as? [Any] }
    override func dictionary(forKey key: String) -> [String: Any]? { value(key) as? [String: Any] }
    override func stringArray(forKey key: String) -> [String]? { value(key) as? [String] }
    override func url(forKey key: String) -> URL? { value(key) as? URL }
    override func bool(forKey key: String) -> Bool { value(key) as? Bool ?? false }
    override func integer(forKey key: String) -> Int { value(key) as? Int ?? 0 }
    override func double(forKey key: String) -> Double { value(key) as? Double ?? 0 }
    override func float(forKey key: String) -> Float { value(key) as? Float ?? 0 }
    override func set(_ value: Any?, forKey key: String) { keep(value, key) }
    override func set(_ value: Bool, forKey key: String) { keep(value, key) }
    override func set(_ value: Int, forKey key: String) { keep(value, key) }
    override func set(_ value: Double, forKey key: String) { keep(value, key) }
    override func set(_ value: Float, forKey key: String) { keep(value, key) }
    override func set(_ url: URL?, forKey key: String) { keep(url, key) }
    override func removeObject(forKey key: String) { keep(nil, key) }
}
