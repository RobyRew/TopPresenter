//
//  SongStage.swift
//  TopPresenter
//
//  The song that is open: what it is, its parts, its slides.
//

import SwiftData
import SwiftUI

struct SongStage: View {
    let song: Song
    let version: SongVersion?

    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @Environment(\.modelContext) private var context
    @Environment(\.isOpenedFile) private var isOpenedFile
    @AppStorage(SongsView.modeKey) private var mode = "list"
    @State private var partToDelete: SongSlide?
    @State private var songToDelete: Song?

    private func source(_ slide: Int) -> CueSource { .song(song.id, version: version?.id, slide: slide) }

    private func place(_ slide: Int?) -> WallPlace<UUID>? { slide.map { WallPlace(part: song.id, slide: $0) } }

    var body: some View {
        // It can be written behind this window, and is the same object afterwards.
        let revision = library.songRevision, slides = SongSlideCache.slides(for: song, version: version)
        let last = cues.lastPlace(of: song, version: version, in: slides), live = pm.nextContent.isLive ? last : nil
        let next = cues.nextPlace(of: song, version: version)
        Stage { EmptyView() } content: { width in
            SlideWall(parts: [song], width: width, count: { _ in slides.count }, live: place(live), next: place(next)) { _ in
                VStack(spacing: 0) {
                    header(slides).id(revision)
                    if slides.count > 1 {
                        PartsRow(slides: slides, place: last, next: next, live: live,
                                 choose: { cues.choose(source($0), slide: slides[$0]) }, show: { cues.show(source($0)) })
                    }
                }
            } card: { _, slide in
                CueCard(cue: Cue(source(slide), slides[slide], of: song, version: version), slide: slides[slide], known: slide == live ? .live : slide == next ? .next : .idle)
                    .contextMenu { menu(slides[slide], slide) }
            }
            // Another song begins at its first slide, not as far down as the one before.
            .id(song.id)
        }
        .onChange(of: [song.id, version?.id], initial: true) { if let first = slides.first { cues.offer(source(0), slide: first) } else { cues.offerNothing() } }
        // It begins with another part now, or has its first words.
        .onChange(of: slides.first?.sectionKey) { if let first = slides.first { cues.offerAgain(song.id, version: version?.id, slide: first) } }
        .confirmDestructive(
            String(localized: "Ștergi această secțiune?", comment: "Delete slide confirm"), item: $partToDelete, isAlwaysAsked: true,
            message: { String(localized: "Slide-ul face parte din secțiunea «\($0.partName)», care va fi ștearsă din cântec.", comment: "Delete slide message") },
            perform: { SongActions.deletePart($0.sectionKey, of: song, version: version, context: context, pm: pm) }
        )
        .confirmDestructive(String(localized: "Delete Song", comment: "Alert title"), item: $songToDelete, name: { $0.title }, perform: { SongActions.delete($0, context: context) })
    }

    @ViewBuilder private func menu(_ slide: SongSlide, _ index: Int) -> some View {
        Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { cues.choose(source(index), slide: slide) }
        Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") { cues.show(source(index)) }
        ShowOnScreen { source(index) }
        if !isOpenedFile {
            Divider()
            Button(String(localized: "Edit “\(slide.partName)”…", comment: "Menu — a part of a song"), systemImage: "pencil") { library.editSong(song, version: version, section: slide.sectionKey) }
            Button(String(localized: "Delete “\(slide.partName)”…", comment: "Menu — a part of a song"), systemImage: "trash", role: .destructive) { partToDelete = slide }
                .disabled(slide.sectionKey.isEmpty)
        }
    }

    // MARK: - The header

    private func header(_ slides: [SongSlide]) -> some View {
        StageHeader(title: song.title) {
            facts
        } actions: {
            if slides.contains(where: { $0.lines.contains { !$0.chords.isEmpty } }) { SongChordControl(song: song, version: version) }
            if !isOpenedFile { editing }
        } tile: {
            AddToServiceButton { .song(song, version: version) }
        }
    }

    @ViewBuilder private var editing: some View {
        SongInfoButton(song: song, version: version)
        Button(String(localized: "Editează", comment: "Edit button")) { library.editSong(song, version: version) }
            .help(String(localized: "Editează cântecul", comment: "Edit tooltip"))
        MoreMenu { SongMenu(id: song.id, isVerified: song.verified, collection: song.collection?.id, version: version?.id, isOpen: true) { songToDelete = $0 } }
    }

    @ViewBuilder private var facts: some View {
        if mode == "grid", !isOpenedFile { BackButton(title: String(localized: "All songs", comment: "Menu — no collection chosen")) { library.selectedSong = nil }.padding(.trailing, 6) }
        if song.verified {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.secondary).padding(.trailing, 6)
                .help(String(localized: "Verificat", comment: "Verified"))
        }
        let key = song.shown(\.key, \.key, in: version), author = song.shown(\.author, \.author, in: version), versions = song.sortedVersions
        let (book, number) = song.shownBook(in: version), inBook = [book, number].filter { !$0.isEmpty }.joined(separator: " ")
        // What it has in common with others lists them.
        FactRow {
            if isOpenedFile {
                if !author.isEmpty { Text(author) }
                if !book.isEmpty { Text(inBook) }
            }
            if !author.isEmpty, !isOpenedFile {
                FactButton(author) {
                    library.songTrait = nil
                    library.songLibraryQuery = author
                }
            }
            // The list has the songs by their own book: that of another
            // arrangement listed those of the book without this one.
            if !book.isEmpty, !isOpenedFile {
                if book == song.songbook?.name { FactButton(inBook) { library.listSongs(with: .songbook(book)) } } else { Text(inBook) }
            }
            if !key.isEmpty { Text(key).help(String(localized: "Ton: \(key)", comment: "Key")) }
            if versions.count > 1 { VersionMenu(song: song, shown: version, versions: versions) }
        }
    }
}

/// Facts beside each other with a dot between them, as many as there are.
struct FactRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 0) {
            Group(subviews: content) { facts in
                ForEach(facts) { fact in
                    if fact.id != facts.first?.id { Text(verbatim: "  ·  ") }
                    fact
                }
            }
        }
    }
}

/// A fact that lists the songs which have it too.
struct FactButton: View {
    let text: String
    let list: () -> Void
    @State private var isHovered = false

    init(_ text: String, list: @escaping () -> Void) {
        self.text = text
        self.list = list
    }

    var body: some View {
        Button(action: list) { Text(text).underline(isHovered).truncationMode(.tail) }
            .buttonStyle(.plain)
            .foregroundStyle(isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.secondary))
            .onHover { isHovered = $0 }
            .help(String(localized: "Caută „\(text)”", comment: "Search tooltip"))
    }
}

/// The arrangements of a song: which one is shown, and which one it opens with.
private struct VersionMenu: View {
    let song: Song
    let shown: SongVersion?
    let versions: [SongVersion]
    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var context
    @Environment(\.isOpenedFile) private var isOpenedFile

    var body: some View {
        Menu {
            Picker(String(localized: "Arrangement", comment: "Heading — which one of a song is edited"), selection: Binding(get: { shown?.id }, set: { id in
                if let version = song.versions.first(where: { $0.id == id }) { library.selectSongVersion(version) }
            })) {
                ForEach(versions) { version in
                    Text(verbatim: (version.id == song.activeVersion?.id ? "★ " : "") + version.shownName).tag(Optional(version.id))
                }
            }
            .pickerStyle(.inline)
            if !isOpenedFile {
                Divider()
                Button(String(localized: "Open the song with this arrangement", comment: "Menu — makes it the original"), systemImage: "star") {
                    if let shown { SongActions.makeOriginal(shown, of: song, context: context) }
                }
                .disabled(shown?.id == song.activeVersion?.id)
            }
        } label: {
            // In ink: between facts in grey nobody took it for a menu.
            HStack(spacing: 4) {
                Image(systemName: "square.stack").font(.system(size: 10))
                MenuLabel(shown?.shownName ?? "")
            }
            .fontWeight(.medium).foregroundStyle(Color.primary)
        }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help(String(localized: "\(versions.count) arrangements", comment: "Tooltip — of a song"))
    }
}
