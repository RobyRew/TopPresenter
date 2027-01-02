//
//  SongEditSession.swift
//  TopPresenter
//
//  A song that is open in the editor: what happens when it is opened and
//  saved. The sheet only draws it.
//

import Foundation
import SwiftData

/// What the song editor opens on.
struct SongEditRequest: Identifiable, Codable, Hashable {
    var id = UUID()
    /// nil: a new song, in `collection`.
    var song: UUID?
    var collection: UUID?
    /// The arrangement and the part to start at.
    var version: UUID?
    var section: String?

    /// One window for a song: asked for again, it comes to the front.
    static func == (one: SongEditRequest, other: SongEditRequest) -> Bool { (one.song ?? one.id) == (other.song ?? other.id) }
    func hash(into hasher: inout Hasher) { hasher.combine(song ?? id) }
}

extension Notification.Name {
    /// `userInfo`: "request" and "song". A new song was saved; the window that
    /// asked for it opens it.
    static let songWasMade = Notification.Name("songWasMade")
    /// `userInfo`: "request". For the window that has the song open.
    static let songEditAsked = Notification.Name("songEditAsked")
}

@Observable
final class SongEditSession {
    let song: Song
    let isNew: Bool
    /// The editor's own. What is edited is nowhere else before Done, and
    /// leaving without saving is letting go of it.
    ///
    /// It was the context of the whole app, with `rollback()` for Cancel. That
    /// puts back the values of the song, but not the words, the sections or the
    /// arrangements somebody holds: they went on showing the discarded ones.
    /// And after a stored arrangement was removed it is a fatal error.
    @ObservationIgnored private let context: ModelContext

    /// The arrangement and the section that are being worked on.
    var versionID: UUID?
    var sectionID: UUID?
    /// The section that was just added: its field takes the keyboard when it
    /// appears.
    @ObservationIgnored var sectionToType: UUID?
    /// Why Done could not save; the sheet stays open and says so.
    var failure: String?

    /// The song as it was when the editor opened, for the change log.
    private var opened = ""
    /// What the arrangements were called before they were renamed here.
    @ObservationIgnored private var names: [UUID: String] = [:]

    /// nil when the song is not in the library any more.
    init?(_ request: SongEditRequest, main: ModelContext) {
        // What a window has not saved yet is not in the store, where this
        // context reads.
        if main.hasChanges { main.saveOrReport() }
        context = ModelContext(main.container)
        context.autosaveEnabled = false
        isNew = request.song == nil
        if let id = request.song {
            guard let found = context.currentSong(id) else { return nil }
            song = found
        } else {
            let id = request.collection
            let collection = try? context.fetch(FetchDescriptor<SongCollection>()).first { $0.id == id }
            song = SongFactory.create(in: collection, context: context)
        }
        SongEditing.begin(song.id)
        open(at: request)
        SongFacts.fillOriginal(of: song)
        opened = snapshot() ?? ""
        Self.sessions.append(Weak(session: self))
    }

    private struct Weak { weak var session: SongEditSession? }
    private static var sessions: [Weak] = []
    /// Of any window: quitting would lose what was typed.
    static var hasUnsaved: Bool {
        sessions.removeAll { $0.session == nil }
        return sessions.contains { $0.session?.isChanged == true }
    }

    /// The sheet is gone.
    func end() {
        SongEditing.end(song.id)
        Self.sessions.removeAll { $0.session === self }
    }

    /// What was typed is not wanted: the window may close.
    func letGo() { isLetGo = true }
    private var isLetGo = false

    /// Always with the same date: with the time of the moment in it no two were
    /// alike, and Done moved the date of a song nobody had changed.
    private func snapshot() -> String? { try? ExportService.exportSongToTopPresenterJSON(song, date: .distantPast) }

    /// The arrangement and section the slide came from, or the original and
    /// its first one.
    private func open(at request: SongEditRequest) {
        if song.versions.isEmpty {
            // Imported before songs had arrangements: made from the flat verses.
            let version = SongVersion(name: "Original", order: 0)
            version.song = song
            for (index, verse) in song.sortedVerses.enumerated() {
                let section = SongSection(sectionKey: verse.label.isEmpty ? "s\(index)" : verse.label, type: verse.verseType, label: verse.label,
                                          order: index, lines: verse.text.components(separatedBy: "\n").map { SongLine(text: $0) })
                section.version = version
            }
            context.insert(version)
        }
        versionID = request.version ?? song.activeVersion?.id
        let wanted = version?.sections.first { $0.sectionKey == request.section }
        sectionID = (wanted ?? version?.sortedSections.first)?.id
    }

    // MARK: Where the operator is

    /// The ★ original: `song.activeVersion`, which honours `originalVersionID`.
    var original: SongVersion? { song.activeVersion }
    var version: SongVersion? { song.versions.first { $0.id == versionID } ?? original }
    var isOriginal: Bool { version?.id == original?.id }

    /// The arrangement the shown facts belong to: one without facts of its own
    /// has those of the original.
    var factsVersion: SongVersion? { hasOwnFacts ? version : original }
    var hasOwnFacts: Bool { isOriginal || version?.overridesMetadata == true }

    var section: SongSection? { version?.sections.first { $0.id == sectionID } ?? version?.sortedSections.first }

    /// Goes up when a part is asked for from the main window: the editor shows
    /// it, also where it is the part it was at, and has the facts open.
    private(set) var asked = 0

    /// Asked for again while it is open, at another arrangement or part.
    func go(to request: SongEditRequest) {
        guard let version = song.versions.first(where: { $0.id == request.version }) else { return }
        if version.id != self.version?.id { show(version) }
        if let section = version.sections.first(where: { $0.sectionKey == request.section }) {
            sectionID = section.id
            asked += 1
        }
    }

    func show(_ version: SongVersion) {
        versionID = version.id
        sectionID = version.sortedSections.first?.id
    }

    // MARK: Arrangements

    func setOwnFacts(_ isOn: Bool) {
        guard let version, !isOriginal else { return }
        SongFacts.setOwn(isOn, for: version, of: song)
    }

    /// Without one it is called by its place, and stored as it was before somebody
    /// named it: a letter typed and erased is no change.
    func rename(_ version: SongVersion, to name: String) {
        let old = names[version.id] ?? version.name
        names[version.id] = old
        if name.isEmpty, !SongVersion.isGiven(old) { version.name = old; return }
        let others = song.versions.filter { $0.id != version.id }
        let isFirst = version.id == original?.id && !others.contains { $0.name == "Original" }
        version.name = !name.isEmpty ? name : isFirst ? "Original" : SongVersion.storedName(at: version.order, beside: others)
    }

    func makeOriginal() {
        guard let version, !isOriginal else { return }
        SongFacts.makeOriginal(version, of: song)
    }

    /// A copy of the arrangement that is shown.
    func addVersion() {
        let order = (song.versions.map(\.order).max() ?? -1) + 1
        let copy = SongVersion(name: SongVersion.storedName(at: order, beside: song.versions), order: order)
        song.versions.append(copy)
        if let source = version {
            // Its facts as well, if they are its own. Those of the original are
            // read from there: a copy of them stayed behind when it changed.
            if source.overridesMetadata, !isOriginal { SongFacts.copy(source, to: copy) } else { copy.repeatStyle = source.repeatStyle }
            copy.arrangement = source.arrangement
            for section in source.sortedSections {
                copy.sections.append(SongSection(sectionKey: section.sectionKey, type: section.type, label: section.label, order: section.order,
                                                 repeatCount: section.repeatCount, lines: section.lines))
            }
        } else {
            copy.addSection(.verse)
        }
        context.insert(copy)
        show(copy)
    }

    /// Never the original.
    func removeVersion() {
        guard let version, version.id != original?.id else { return }
        // Out of the relationship FIRST: a deleted model stays in
        // `song.versions` until the save, and the save flattens what is there.
        song.versions.removeAll { $0.id == version.id }
        context.delete(version)
        for (index, left) in song.sortedVersions.enumerated() { left.order = index }
        if let original { show(original) }
    }

    // MARK: Sections

    func addSection(_ kind: SongSectionKind) { newSection(version?.addSection(kind)) }
    func duplicate(_ section: SongSection) { newSection(version?.duplicate(section)) }

    private func newSection(_ section: SongSection?) {
        sectionID = section?.id
        sectionToType = section?.id
    }

    func remove(_ section: SongSection) {
        if sectionID == section.id { sectionID = nil }
        version?.remove(section, in: context)
    }

    // MARK: Done

    /// Whether leaving would throw something away.
    var isChanged: Bool { !isLetGo && snapshot() != opened }

    /// The song as the library has it from now on; nil when it could not be
    /// stored, and `failure` says why.
    func save(in main: ModelContext) -> Song? {
        song.useTodaysLetters()
        SongFacts.copyOriginal(to: song, in: context)
        song.rebuildFlattenedCache(in: context)
        let date = song.modifiedDate, log = song.editLog
        logChanges()
        // Or a window would write what it still has of the old song over it.
        if main.hasChanges { main.saveOrReport() }
        do { try context.save() } catch {
            // The window stays open: said again, the changes would be in the
            // log twice.
            (song.modifiedDate, song.editLog) = (date, log)
            failure = error.localizedDescription
            return nil
        }
        opened = snapshot() ?? ""
        return main.currentSong(song.id)
    }

    /// `modifiedDate` moves on ANY stored difference, not only on those the
    /// summary has words for: the order of the sections, a type, a repeat
    /// count, the capo or the arrangement used to leave it as it was, and the
    /// "Recente" order never saw the edit.
    private func logChanges() {
        guard let current = snapshot(), current != opened else { return }
        let now = Date.now
        if let old = TopPresenterSongImporter.result(fromJSON: opened), let new = TopPresenterSongImporter.result(fromJSON: current) {
            let changes = ImportService.summarizeChanges(old: old, new: new)
            if !changes.isEmpty { song.editLog += changes.map { SongEditEntry(date: now, summary: $0) } }
        }
        song.modifiedDate = now
    }
}
