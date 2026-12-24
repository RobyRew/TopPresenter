//
//  QuickSearchPalette.swift
//  TopPresenter
//
//  ⌘K — Spotlight-style command palette. The search itself (PaletteSearch.run)
//  executes ONCE per keystroke in a DETACHED task over an immutable snapshot —
//  body only renders `hits` state, so typing stays instant on 60k songs +
//  whole Bibles. Typo-tolerant (fuzzy token fallback), highlighted matches,
//  recents on empty query. Enter opens/navigates; ⌘Enter presents LIVE.
//

import SwiftUI
import SwiftData

// MARK: - Palette

struct QuickSearchPalette: View {
    /// THE show/hide spring — every `showQuickSearch`/`isPresented` flip must
    /// go through `withAnimation(Self.showHideAnimation)`. Container-level
    /// `.animation(value:)` is banned: it animated unrelated layout changes
    /// that landed in the same tick (module switch on Enter).
    static let showHideAnimation = Animation.spring(duration: 0.25, bounce: 0.15)

    @Environment(\.modelContext) private var modelContext
    @Environment(SearchIndex.self) private var index
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var pm
    @Environment(AudioPlayerManager.self) private var audioPlayerManager
    @Environment(VideoPlayerService.self) private var videoPlayerService
    @Environment(AppState.self) private var appState
    @Environment(HistoryStore.self) private var history
    @Environment(PinStore.self) private var pinStore

    @Binding var isPresented: Bool

    @State private var query = ""
    @State private var hits = PaletteHits.none
    @State private var selectedIndex = 0
    /// The operator went to that row; it is not just the first one.
    @State private var hasChosen = false
    /// Sections the user expanded via „Arată mai multe" — reset per query.
    @State private var expandedSections: Set<String> = []
    /// Set ONLY by keyboard navigation — hover/click never scroll the list.
    @State private var scrollTarget: String?
    /// Where the pointer was when the rows last moved. They move under it, on a
    /// scroll and on every new result, and the row that came to lie there was
    /// chosen: ⌘↩ projected it instead of the first one.
    @State private var restingPointer = NSEvent.mouseLocation
    /// Set when a result was opened/presented this session — a dismiss with a
    /// typed query and NO commit logs the search as "abandoned".
    @State private var didCommitSearch = false
    /// Transient „added to session” confirmation in the footer (⌥↩ keeps the
    /// palette open so several items can be stacked in one go).
    @State private var sessionNote = ""
    @State private var sessionNoteTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool


    private let recents = PaletteRecentsStore.shared

    // MARK: Display model (cheap mapping over `hits` state — NO searching here)

    private var isQueryEmpty: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var sections: [PaletteSection] {
        var out: [PaletteSection] = []
        var idx = 0
        func add(_ id: String, _ title: String, _ results: [PaletteResult],
                 total: Int? = nil, collapsed: Int = .max) {
            guard !results.isEmpty else { return }
            let total = total ?? results.count
            let expanded = expandedSections.contains(id)
            let visible = expanded ? results : Array(results.prefix(collapsed))
            let rows = visible.map { r -> PaletteRowItem in
                defer { idx += 1 }
                return PaletteRowItem(flatIndex: idx, result: r)
            }
            out.append(PaletteSection(
                id: id, title: title, rows: rows, total: total,
                expanded: expanded,
                expandable: results.count > min(collapsed, results.count) || expanded,
                truncated: expanded && total > results.count
            ))
        }

        if isQueryEmpty {
            add("recents", String(localized: "Recente", comment: "Palette section"),
                recents.items.map { .recent($0) })
            return out
        }
        // PRIORITY ORDER is CONTEXT-AWARE (paletteSectionOrder): the module
        // this tab is in floats its own kind right under the pinned reference
        // row — Bible tabs list verses above songs, Songs tabs the opposite.
        // Display-only: ranking inside each section is untouched.
        let specs: [(id: String, title: String, results: [PaletteResult], total: Int, collapsed: Int)] = [
            ("ref", String(localized: "Referință biblică", comment: "Palette section"),
             hits.reference.map { [PaletteResult.reference($0)] } ?? [], hits.reference == nil ? 0 : 1, .max),
            ("songs", String(localized: "Cântece", comment: "Palette section"),
             hits.songsByTitle.map { .song($0) }, hits.songsByTitleTotal, 8),
            ("verses",
             String(localized: "Versete (\(libraryManager.selectedBibleModule?.abbreviation ?? ""))", comment: "Palette section"),
             hits.verses.map { .verse($0) }, hits.versesTotal, 6),
            ("songContent", String(localized: "Cântece – potrivire în versuri", comment: "Palette section"),
             hits.songsByContent.map { .song($0) }, hits.songsByContentTotal, 6),
            ("media", String(localized: "Media", comment: "Palette section"),
             hits.media.map { .media($0) }, hits.mediaTotal, 5),
            ("sessions", String(localized: "Sesiuni", comment: "Palette section"),
             hits.sessions.map { .session($0) }, hits.sessionsTotal, 5),
        ]
        let order = paletteSectionOrder(context: appState.selectedSidebarItem.rawValue)
        // The boosted section (first after the pinned reference) gets a taller
        // collapsed slice before needing „Arată mai multe".
        let boostedID = order.dropFirst().first
        for spec in specs.sorted(by: {
            (order.firstIndex(of: $0.id) ?? order.count) < (order.firstIndex(of: $1.id) ?? order.count)
        }) {
            add(spec.id, spec.title, spec.results, total: spec.total,
                collapsed: spec.id == boostedID ? max(spec.collapsed, 8) : spec.collapsed)
        }
        return out
    }

    private var flatResults: [PaletteResult] {
        sections.flatMap { $0.rows.map(\.result) }
    }

    private var selectedResult: PaletteResult? {
        let flat = flatResults
        guard !flat.isEmpty else { return nil }
        return flat[min(selectedIndex, flat.count - 1)]
    }

    /// Search results are stale while `hits.query` lags the typed query.
    private var isSearching: Bool {
        !isQueryEmpty && hits.query != query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Body

    var body: some View {
        ZStack {
            // Layered transitions: the dim always FADES (it covers the whole
            // window — scaling it from the panel's corner read as a black
            // sheet sliding in from the side), only the PANEL gets the scale.
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }
                .transition(.opacity)

            // The panel HUGS its content — never `.frame(maxHeight:)` here: a
            // max-height frame is greedy (min(proposed, max)), which rendered a
            // 480-pt slab with the content floating loose inside it.
            VStack(spacing: 0) {
                searchField
                Divider()
                if isQueryEmpty && recents.items.isEmpty {
                    idleHint
                } else if flatResults.isEmpty {
                    if isSearching {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity, minHeight: 150)
                    } else {
                        noResults
                    }
                } else {
                    // Fixed results height (Spotlight-style) — the panel keeps
                    // one stable size while typing instead of jumping around.
                    HStack(spacing: 0) {
                        resultsList
                            .frame(width: 396)
                        Divider()
                        previewPane
                            .frame(maxWidth: .infinity)
                    }
                    .frame(height: 356)
                }
                Divider()
                footerBar
            }
            .frame(width: 700)
            .clipShape(RoundedRectangle(cornerRadius: Corner.floating, style: .continuous))
            .floatingSurface(in: RoundedRectangle(cornerRadius: Corner.floating, style: .continuous))
            .padding(.top, 100)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // The scale anchors near the toolbar's search capsule so opening
            // reads as the field expanding down into the palette.
            .transition(.scale(scale: 0.92, anchor: UnitPoint(x: 0.85, y: 0))
                .combined(with: .opacity))
        }
        .onAppear {
            fieldFocused = true
            // Make sure the active translation's verse index is (being) built.
            if let moduleID = libraryManager.selectedBibleModule?.id {
                index.indexVerses(moduleID: moduleID)
            }
        }
        // THE search executor: one detached run per (debounced) keystroke or
        // index generation bump. body never computes results itself.
        .task(id: "\(query)#\(index.generation)") {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return show(.none) }
            // Long enough for the keystrokes of a word to coalesce. At 30 ms
            // every letter started its own detached search over the whole
            // library, and a detached search runs to the end even after the
            // next letter supersedes it.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let snapshot = index.snapshot(verseModule: libraryManager.selectedBibleModule?.id)
            let result = await Task.detached(priority: .userInitiated) {
                PaletteSearch.run(trimmed, in: snapshot)
            }.value
            guard !Task.isCancelled else { return }
            show(result)
        }
        .onKeyPress(.escape) { dismiss(); return .handled }
        .onKeyPress(.downArrow) { moveSelection(+1); return .handled }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onKeyPress(keys: [.return], phases: .down) { press in
            // The results still belong to an earlier query (the debounce or
            // the detached search has not caught up): search what was typed,
            // now. A quick ⌘↩ after „ioan 3:16" projected 3:1, the previous
            // query's top row.
            if isSearching {
                let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
                show(PaletteSearch.run(trimmed, in: index.snapshot(verseModule: libraryManager.selectedBibleModule?.id)))
            }
            // Handled with nothing to open too: let go, the key pressed Show in
            // the panel behind the palette.
            guard let result = selectedResult else { return .handled }
            if press.modifiers.contains(.option) {
                addToSession(result)
            } else if press.modifiers.contains(.command) {
                present(result)
            } else {
                open(result)
            }
            return .handled
        }
    }

    /// Keyboard navigation: moves the selection and requests a MINIMAL scroll.
    private func moveSelection(_ delta: Int) {
        let flat = flatResults
        guard !flat.isEmpty else { return }
        selectedIndex = min(max(selectedIndex + delta, 0), flat.count - 1)
        hasChosen = true
        restingPointer = NSEvent.mouseLocation
        scrollTarget = flat[selectedIndex].id
    }

    /// New results. The same query again means the index has moved on (the
    /// verses are ready, an import goes on): a row that was chosen stays so,
    /// and what was unfolded stays unfolded. Without a choice it is the first.
    private func show(_ found: PaletteHits) {
        let isSameQuery = found.query == hits.query
        let chosen = isSameQuery && hasChosen ? selectedResult?.id : nil
        if !isSameQuery { expandedSections = [] }
        hits = found
        choose(chosen)
    }

    /// The row with this id, else the first.
    private func choose(_ id: String?) {
        let row = id.flatMap { id in flatResults.firstIndex { $0.id == id } }
        hasChosen = row != nil
        selectedIndex = row ?? 0
        restingPointer = NSEvent.mouseLocation
        scrollTarget = selectedResult?.id
    }

    // MARK: Pieces

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.title2.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(
                String(localized: "Cântece, Ioan 3:16, versete, media, sesiuni…", comment: "Palette placeholder"),
                text: $query
            )
            .textFieldStyle(.plain)
            .font(.title2)
            .focused($fieldFocused)

            if index.isBuilding || isSearching {
                ProgressView().controlSize(.small)
                    .help(String(localized: "Se caută…", comment: "Tooltip"))
            }
            if !query.isEmpty {
                Button(String(localized: "Golește căutarea", comment: "Tooltip"), systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.tertiary)
                    .help(String(localized: "Golește căutarea", comment: "Tooltip"))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(sections) { section in
                        sectionHeader(section)
                        ForEach(section.rows) { row in
                            PaletteRow(result: row.result,
                                       isSelected: row.flatIndex == selectedIndex,
                                       highlightTokens: hits.tokens)
                                // Scroll anchor = the ForEach identity (result
                                // id). NEVER tag rows with the flat INDEX — an
                                // index-based identity override made lazy rows
                                // show one result's content under another
                                // section's header while results changed.
                                .id(row.id)
                                .contentShape(Rectangle())
                                .onTapGesture { selectedIndex = row.flatIndex; open(row.result) }
                                .onHover { inside in
                                    guard inside, NSEvent.mouseLocation != restingPointer else { return }
                                    selectedIndex = row.flatIndex
                                    hasChosen = true
                                }
                                .contextMenu { rowContextMenu(row.result) }
                        }
                        if section.truncated {
                            Text(String(localized: "afișate \(section.rows.count) din \(section.total) — rafinează căutarea",
                                        comment: "Palette truncation note"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 5)
                        }
                    }
                    if index.isIndexingVerses, !isQueryEmpty {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(String(localized: "Se indexează versetele…", comment: "Palette note"))
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                    }
                }
                .padding(.vertical, 6)
            }
            // Keyboard-only autoscroll: minimal movement (anchor nil), never
            // re-centering, never fired by hover/click.
            .onChange(of: scrollTarget) { _, target in
                if let target { proxy.scrollTo(target, anchor: nil) }
            }
        }
    }

    private func sectionHeader(_ section: PaletteSection) -> some View {
        HStack(spacing: 6) {
            Text(section.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(String(localized: "\(section.total) rezultate", comment: "Palette section count"))
                .font(.caption)
                .foregroundStyle(.tertiary)
            if section.expandable {
                Button {
                    if section.expanded {
                        expandedSections.remove(section.id)
                    } else {
                        expandedSections.insert(section.id)
                    }
                    selectedIndex = min(selectedIndex, max(flatResults.count - 1, 0))
                } label: {
                    HStack(spacing: 3) {
                        Text(section.expanded
                             ? String(localized: "Mai puține", comment: "Palette collapse")
                             : String(localized: "Arată mai multe", comment: "Palette expand"))
                        Image(systemName: section.expanded ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 3)
    }

    @ViewBuilder
    private var previewPane: some View {
        if let result = selectedResult {
            VStack(alignment: .leading, spacing: 0) {
                // Header: tinted icon chip + title + kind.
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: result.iconName)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(result.tint)
                        .frame(width: 36, height: 36)
                        .background(result.tint.opacity(0.14),
                                    in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(result.titleText)
                            .font(.body.weight(.semibold))
                            .lineLimit(2)
                        Text(result.kindLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                Divider().padding(.vertical, 11)

                switch result {
                case .song(let e):
                    VStack(alignment: .leading, spacing: 8) {
                        if !e.author.isEmpty { previewMeta("person", e.author) }
                        if !e.songbookName.isEmpty { previewMeta("book.closed", e.songbookName) }
                        if e.versionCount > 1 {
                            previewMeta("square.stack",
                                        String(localized: "\(e.versionCount) versiuni", comment: "Palette preview"))
                        }
                        if !e.firstLine.isEmpty {
                            Text(e.firstLine)
                                .font(.callout)
                                .italic()
                                .foregroundStyle(.secondary)
                                .lineLimit(5)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.quaternary.opacity(0.4),
                                            in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                        }
                    }
                case .verse(let v):
                    Text(paletteHighlight(v.text, tokens: hits.tokens,
                                          highlightFont: .body.weight(.semibold)))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .lineLimit(11)
                case .reference:
                    if case .passage(let passage) = result.target, let found = verses(of: passage) {
                        Text(found.text(.init(showNumbers: true)))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .lineLimit(11)
                    }
                case .media(let m):
                    previewMeta("tag", MediaKind.label(m.mediaType))
                case .session(let s):
                    previewMeta("calendar", s.date.formatted(date: .complete, time: .omitted))
                case .recent(let r):
                    if !r.subtitle.isEmpty {
                        Text(r.subtitle)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .lineLimit(11)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Color.clear
        }
    }

    private func previewMeta(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(.tertiary)
                .frame(width: 14)
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var idleHint: some View {
        VStack(spacing: 16) {
            Text(String(localized: "Caută în toată biblioteca", comment: "Palette hint title"))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                hintChip("music.note", String(localized: "Cântece", comment: "Palette hint chip"), .purple)
                hintChip("book.fill", "Ioan 3:16", .blue)
                hintChip("text.quote", String(localized: "Versete", comment: "Palette hint chip"), .green)
                hintChip("photo.on.rectangle", "Media", .orange)
                hintChip("list.bullet.rectangle", String(localized: "Sesiuni", comment: "Palette hint chip"), .teal)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 38)
    }

    private func hintChip(_ icon: String, _ label: String, _ tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption).foregroundStyle(tint)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.quaternary.opacity(0.5), in: Capsule())
    }

    private var noResults: some View {
        ContentUnavailableView {
            Label(String(localized: "Niciun rezultat pentru „\(query)”", comment: "Palette empty"), systemImage: "magnifyingglass")
        } description: {
            Text(String(localized: "Am căutat și cu toleranță la greșeli de scriere", comment: "Palette empty note"))
        }
        .frame(height: 190)
    }

    private var footerBar: some View {
        HStack(spacing: 14) {
            keyHint("↩", String(localized: "Deschide", comment: "Palette key hint"))
            keyHint("⌘↩", String(localized: "Proiectează", comment: "Palette key hint"))
            keyHint("⌥↩", String(localized: "La sesiune", comment: "Palette key hint"))
            keyHint("↑↓", String(localized: "Navighează", comment: "Palette key hint"))
            Spacer()
            if !sessionNote.isEmpty {
                Text(sessionNote)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .transition(.opacity)
            }
            keyHint("esc", String(localized: "Închide", comment: "Palette key hint"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.25))
    }

    private func keyHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            KeyCap(key)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Passages

    private func book(of passage: PalettePassage) -> BibleBook? {
        libraryManager.selectedBibleModule?.book(canon: passage.canon, number: passage.book)
    }

    /// In the translation this window shows, from the library: the index may
    /// still hold the one before it, and then a recent passage was projected
    /// from that one, later not at all.
    private func verses(of passage: PalettePassage) -> BiblePassage? {
        libraryManager.selectedBibleModule?.passage(in: book(of: passage), chapter: passage.chapter, verses: passage.verses)
    }

    private func sayMissing(_ result: PaletteResult) {
        AppNotices.shared.failed(String(localized: "Pasajul nu este în această traducere", comment: "Notice"),
                                 [result.titleText, libraryManager.selectedBibleModule?.shortName ?? ""].filter { !$0.isEmpty }.joined(separator: " — "))
    }

    // MARK: Actions

    /// Enter — NAVIGATE to the item (safe during a service).
    private func open(_ result: PaletteResult) {
        switch result.target {
        case .song(let id):
            appState.selectedSidebarItem = .songs
            withModel(Song.self, id: id) { libraryManager.openSong($0) }
        case .media(let id):
            appState.selectedSidebarItem = .media
            withModel(MediaItem.self, id: id) { libraryManager.selectedMediaItem = $0 }
        case .session(let id):
            appState.selectedSidebarItem = .schedule
            withModel(ServiceSchedule.self, id: id) { libraryManager.selectedSchedule = $0 }
        case .passage(let passage):
            guard navigateBible(to: passage) else { return sayMissing(result) }
        case nil:
            return
        }
        finish(result)
    }

    /// ⌘Enter — PRESENT the item live, right from the palette.
    private func present(_ result: PaletteResult) {
        switch result.target {
        case .song(let id):
            withModel(Song.self, id: id) { song in
                libraryManager.openSong(song)
                SongActions.projectFirstSlide(of: song, library: libraryManager, pm: pm)
            }
        case .media(let id):
            withModel(MediaItem.self, id: id) { item in
                if !MediaPresenter.present(item, pm: pm, video: videoPlayerService, audio: audioPlayerManager) { MediaPresenter.reportUnavailable(item) }
            }
        case .passage(let passage):
            // A book or a whole chapter is somewhere to go, not one slide:
            // ⌘↩ on „Ps 119" put 176 verses on screen at once.
            guard passage.verses != nil else { return open(result) }
            guard let found = verses(of: passage) else { return sayMissing(result) }
            pm.show(found)
        case .session, nil:
            return open(result)
        }
        finish(result)
    }

    private func finish(_ result: PaletteResult) {
        remember(result)
        dismiss()
    }

    private func remember(_ result: PaletteResult) {
        recordSearchCommit(result)
        var recent = result.recent(subtitle: Self.jumpHint, reference: { $0.label(book: $0.bookDisplayName) })
        if case .passage(let passage) = result.target, recent.canon == nil { recent.canon = book(of: passage)?.canonicalNumber }
        recents.record(recent)
    }

    private static var jumpHint: String { String(localized: "Sari la pasaj", comment: "Palette row subtitle") }

    /// Navigate the Bible browser to a passage in the active module; false when
    /// it is not in there.
    private func navigateBible(to passage: PalettePassage) -> Bool {
        guard let found = verses(of: passage), let first = found.verses.first else { return false }
        appState.selectedSidebarItem = .bible
        libraryManager.selectBook(found.book)
        libraryManager.selectChapter(found.chapter)
        // The whole range, so the next Show projects what was asked for; it
        // used to select only the first verse of „1 Cor 13:4-7".
        if passage.verses != nil {
            libraryManager.selectVerse(first)
            if found.verses.count > 1 { libraryManager.selectedVerses = found.verses }
        }
        return true
    }

    private func withModel<T: IdentifiableByUUID>(_ type: T.Type, id: UUID, _ action: (T) -> Void) {
        if let model = modelContext.model(type, id: id) { action(model) }
    }

    // MARK: „Adaugă la sesiune” (right-click / ⌥↩)

    @ViewBuilder
    fileprivate func rowContextMenu(_ result: PaletteResult) -> some View {
        // Pinning was only reachable from the Songs browser, so finding a song
        // by search and wanting it to hand for the rest of the service meant
        // finding it a second time in the list.
        if let songID = pinnableSongID(result) {
            Button { pinStore.togglePin(songID) } label: {
                Label(pinStore.isPinned(songID)
                        ? String(localized: "Anulează fixarea", comment: "Context menu — unpin song")
                        : String(localized: "Fixează sus", comment: "Context menu — pin song for this session"),
                      systemImage: pinStore.isPinned(songID) ? "pin.slash" : "pin")
            }
            Divider()
        }
        if result.canJoinSession {
            AddToSessionMenu(draft: { sessionDraft(for: result) }, added: { noteAdded(result, to: $0) })
        }
    }

    /// The song a row stands for, when it stands for one.
    private func pinnableSongID(_ result: PaletteResult) -> UUID? {
        if case .song(let id) = result.target { id } else { nil }
    }

    /// Library-linked draft for a palette result (same payloads the Schedule
    /// composer stamps) — nil when the kind can't land in a session.
    private func sessionDraft(for result: PaletteResult) -> SessionItemDraft? {
        switch result.target {
        case .song(let id): modelContext.currentSong(id).map { .song($0, version: nil) }
        case .media(let id): modelContext.model(MediaItem.self, id: id).map { .media($0) }
        case .passage(let passage): verses(of: passage).flatMap { .bible($0) }
        case .session, nil: nil
        }
    }

    /// ⌥↩ — the palette STAYS OPEN so several items can be stacked into a
    /// session in one go; the footer says where each went.
    private func addToSession(_ result: PaletteResult) {
        guard let draft = sessionDraft(for: result) else {
            if case .passage = result.target { sayMissing(result) }
            return
        }
        var latest = FetchDescriptor<ServiceSchedule>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        latest.fetchLimit = 1
        let target = libraryManager.selectedSchedule ?? (try? modelContext.fetch(latest))?.first
            ?? SessionService.createSession(name: "", context: modelContext)
        guard SessionService.append(draft, to: target, context: modelContext) != nil else { return }
        noteAdded(result, to: target)
    }

    private func noteAdded(_ result: PaletteResult, to schedule: ServiceSchedule) {
        // The recents are in a new order now, and may be what is shown.
        let chosen = selectedResult?.id
        remember(result)
        if isQueryEmpty { choose(chosen) }
        withAnimation(Motion.quick) {
            sessionNote = String(localized: "„\(result.titleText)” → \(schedule.name) ✓", comment: "Palette session note")
        }
        sessionNoteTask?.cancel()
        sessionNoteTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(Motion.standard) { sessionNote = "" }
        }
    }

    // MARK: ⌘K search log (History ▸ Căutări)

    /// One row per COMMITTED result; never per keystroke.
    private func recordSearchCommit(_ result: PaletteResult) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        history.recordSearch(query: q, resultKind: result.kindName, resultTitle: result.titleText,
                             module: appState.selectedSidebarItem.rawValue)
        didCommitSearch = true
    }

    private func dismiss() {
        // Dead-end searches matter too: closed with a typed query and nothing
        // opened → log as "abandoned".
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty, !didCommitSearch {
            history.recordSearch(query: q, resultKind: "abandoned", resultTitle: "",
                                 module: appState.selectedSidebarItem.rawValue)
        }
        didCommitSearch = false
        withAnimation(Self.showHideAnimation) { isPresented = false }
        query = ""
        hits = .none
        selectedIndex = 0
    }
}
