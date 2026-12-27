//
//  QuickSearchPalette.swift
//  TopPresenter
//
//  ⌘K: one field for songs, passages, whole Bibles, files and services. It
//  lies over the list and the stage; the output column beside it stays usable.
//  ⏎ makes what is found the next slide, or adds it to the service it was
//  opened from.
//

import SwiftData
import SwiftUI

struct QuickSearchPalette: View {
    /// THE show/hide spring — every `showQuickSearch`/`isPresented` flip must
    /// go through `withAnimation(Self.showHideAnimation)`. Container-level
    /// `.animation(value:)` is banned: it animated unrelated layout changes
    /// that landed in the same tick (module switch on Enter).
    static let showHideAnimation = Animation.spring(duration: 0.25, bounce: 0.15)

    @Environment(\.modelContext) private var modelContext
    @Environment(SearchIndex.self) private var index
    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @Environment(AppState.self) private var appState
    @Environment(HistoryStore.self) private var history
    @Environment(PinStore.self) private var pinStore
    @AppStorage(VerseCut.blockKey) private var block = 1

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
    /// What was just added; the palette stays open for the next one.
    @State private var added: Added?
    /// Of the place in the Bible that was typed.
    @State private var referenceFacts = ""
    /// How high the page under it is.
    @State private var room = NSApp.keyWindow?.contentLayoutRect.height ?? 800
    @State private var preview: Preview?
    /// Recent ones that were deleted since.
    @State private var gone: Set<String> = []
    @FocusState private var fieldFocused: Bool

    private let recents = PaletteRecentsStore.shared

    /// The chosen result as it will look.
    private struct Preview {
        let id: String
        let cue: Cue
        /// "Verse 1–4 · Chorus · Bridge"
        var parts = ""
        var facts = ""
    }

    /// What went into a service last. It stays there until the next one: whoever
    /// adds five things sees that each arrived, and once.
    private struct Added {
        let service: ServiceSchedule
        let item: UUID
        let words: String
    }

    private var service: ServiceSchedule? { appState.addsTo }

    // MARK: - What is shown (a cheap mapping of `hits`; nothing is searched here)

    private var isQueryEmpty: Bool { query.trimmingCharacters(in: .whitespaces).isEmpty }
    /// A number alone is the number of a song.
    private var isByNumber: Bool { !isQueryEmpty && query.trimmingCharacters(in: .whitespaces).allSatisfy(\.isNumber) }

    private var sections: [PaletteSection] {
        var out: [PaletteSection] = []
        var idx = 0
        func add(_ id: String, _ title: String, _ results: [PaletteResult], total: Int? = nil, collapsed: Int = .max) {
            guard !results.isEmpty else { return }
            let total = total ?? results.count
            let expanded = expandedSections.contains(id)
            let visible = expanded ? results : Array(results.prefix(collapsed))
            let rows = visible.map { r -> PaletteRowItem in
                defer { idx += 1 }
                return PaletteRowItem(flatIndex: idx, result: r)
            }
            out.append(PaletteSection(id: id, title: title, rows: rows, total: total, expanded: expanded,
                                      expandable: results.count > min(collapsed, results.count) || expanded,
                                      truncated: expanded && total > results.count))
        }

        if isQueryEmpty {
            // A service does not go into a service.
            add("recents", String(localized: "Recente", comment: "Palette section"), recents.items.map { .recent($0) }.filter { !gone.contains($0.id) && (service == nil || $0.canJoinSession) })
            return out
        }
        // PRIORITY ORDER is CONTEXT-AWARE (paletteSectionOrder): the module
        // this tab is in floats its own kind right under the pinned reference
        // row — Bible tabs list verses above songs, Songs tabs the opposite.
        // Display-only: ranking inside each section is untouched.
        let translation = library.selectedBibleModule?.abbreviation ?? ""
        let specs: [(id: String, title: String, results: [PaletteResult], total: Int, collapsed: Int)] = [
            ("ref", String(localized: "Referință biblică", comment: "Palette section"),
             // A whole book is somewhere to go, and nothing for a service.
             hits.reference.flatMap { service != nil && $0.isBookOnly ? nil : [PaletteResult.reference($0)] } ?? [], hits.reference == nil ? 0 : 1, .max),
            ("songs", String(localized: "Cântece", comment: "Palette section"),
             hits.songsByTitle.map { .song($0) }, hits.songsByTitleTotal, 8),
            ("verses", String(localized: "Versete (\(translation))", comment: "Palette section"),
             hits.verses.map { .verse($0) }, hits.versesTotal, 6),
            ("songContent", String(localized: "Cântece – potrivire în versuri", comment: "Palette section"),
             hits.songsByContent.map { .song($0) }, hits.songsByContentTotal, 6),
            ("media", String(localized: "Media", comment: "Palette section"),
             hits.media.map { .media($0) }, hits.mediaTotal, 5),
            ("sessions", String(localized: "Services", comment: "Palette section"),
             service == nil ? hits.sessions.map { .session($0) } : [], hits.sessionsTotal, 5),
        ]
        // What is added to a service is a song far more often than a service.
        let order = paletteSectionOrder(context: service == nil ? appState.selectedSidebarItem.rawValue : "", hits: hits)
        // The boosted section (first beside the reference) gets a taller
        // collapsed slice before needing „Arată mai multe".
        let boostedID = order.first { $0 != "ref" }
        for spec in specs.sorted(by: { (order.firstIndex(of: $0.id) ?? order.count) < (order.firstIndex(of: $1.id) ?? order.count) }) {
            add(spec.id, spec.title, spec.results, total: spec.total, collapsed: spec.id == boostedID ? max(spec.collapsed, 8) : spec.collapsed)
        }
        return out
    }

    private var flatResults: [PaletteResult] { sections.flatMap { $0.rows.map(\.result) } }

    private var selectedResult: PaletteResult? {
        let flat = flatResults
        return flat.isEmpty ? nil : flat[min(selectedIndex, flat.count - 1)]
    }

    /// Search results are stale while `hits.query` lags the typed query.
    private var isSearching: Bool { !isQueryEmpty && hits.query != query.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: - Body

    var body: some View {
        ZStack {
            // Layered transitions: the dim always FADES (it covers the whole
            // window — scaling it from the panel's corner read as a black
            // sheet sliding in from the side), only the PANEL gets the scale.
            Color.black.opacity(0.35)
                .onTapGesture { dismiss() }
                .transition(.opacity)

            // The panel HUGS its content — never `.frame(maxHeight:)` here: a
            // max-height frame is greedy (min(proposed, max)), which rendered a
            // 480-pt slab with the content floating loose inside it.
            VStack(spacing: 0) {
                searchField
                Rectangle().fill(Palette.hairline).frame(height: 1)
                if flatResults.isEmpty {
                    Group {
                        if isQueryEmpty { idleHint } else if isSearching { ProgressView().controlSize(.small) } else { noResults }
                    }
                    .frame(maxWidth: .infinity, minHeight: 170)
                } else {
                    // One height while typing, instead of jumping around.
                    HStack(spacing: 0) {
                        resultsList.frame(maxWidth: .infinity)
                        Rectangle().fill(Palette.hairline).frame(width: 1)
                        side.frame(width: 296)
                    }
                    .frame(height: min(max(room - 170, 430), 640))
                }
                foot
            }
            .frame(maxWidth: 780)
            // The screens beside it are used while it is open.
            .typingArea(answers: [.return, .escape, .click])
            .background(Palette.panel.opacity(0.6))
            .clipShape(.rect(cornerRadius: Corner.floating, style: .continuous))
            .floatingSurface(in: RoundedRectangle(cornerRadius: Corner.floating, style: .continuous))
            .padding(.top, 12).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.scale(scale: 0.94, anchor: .top).combined(with: .opacity))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
        .onAppear {
            fieldFocused = true
            // Make sure the active translation's verse index is (being) built.
            if let moduleID = library.selectedBibleModule?.id { index.indexVerses(moduleID: moduleID) }
            findGone()
        }
        .onDisappear { appState.searchIsClosed() }
        // THE search executor: one detached run per (debounced) keystroke or
        // index generation bump. body never computes results itself.
        .task(id: "\(query)#\(index.generation)") {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                // One of them may have been deleted in another window.
                findGone()
                return show(.none)
            }
            // Long enough for the keystrokes of a word to coalesce. At 30 ms
            // every letter started its own detached search over the whole
            // library, and a detached search runs to the end even after the
            // next letter supersedes it.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            await index.prepareRanks()
            guard !Task.isCancelled else { return }
            let snapshot = index.snapshot(verseModule: library.selectedBibleModule?.id, language: library.selectedBibleModule?.language ?? "")
            let result = await Task.detached(priority: .userInitiated) { PaletteSearch.run(trimmed, in: snapshot) }.value
            guard !Task.isCancelled else { return }
            show(result)
        }
        // The slide is read from the library: not for every row that ↓ passes.
        // Again after a change of the library: a song that was corrected kept its
        // old words here.
        .task(id: "\(selectedResult?.id ?? "")#\(index.generation)") {
            try? await Task.sleep(for: .milliseconds(90))
            if !Task.isCancelled { preview = selectedResult.flatMap(makePreview) }
        }
        .onKeyPress(.escape) { dismiss(); return .handled }
        // It went into the field of the page behind, and Escape did not close the
        // search from there. The second is what ⇧ makes of it.
        .onKeyPress(keys: [.tab, KeyEquivalent("\u{19}")]) { press in
            moveSelection(press.key == .tab && !press.modifiers.contains(.shift) ? +1 : -1)
            return .handled
        }
        .onKeyPress(.downArrow) { moveSelection(+1); return .handled }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onKeyPress(keys: [.return, .enter], phases: .down) { press in
            // Handled with nothing to open too: let go, the key pressed Show in
            // the column beside the palette.
            guard let result = chosenNow() else { return .handled }
            if press.modifiers.contains(.option) { add(result) } else if press.modifiers.contains(.command) { showNow(result) } else { first(result) }
            return .handled
        }
    }

    /// What a key acts on. The results may still belong to an earlier query (the
    /// debounce or the detached search has not caught up): what was typed is
    /// searched now. A quick ⌘↩ after „ioan 3:16" projected 3:1, the previous
    /// query's top row. Not left to the search that is under way: the next letter
    /// ends that one, and the song was not added.
    private func chosenNow() -> PaletteResult? {
        if isSearching {
            show(PaletteSearch.run(query.trimmingCharacters(in: .whitespacesAndNewlines), in: index.snapshot(verseModule: library.selectedBibleModule?.id, language: library.selectedBibleModule?.language ?? "")))
        }
        return selectedResult
    }

    /// ⌘O, or a click on its button: that means the row that is seen.
    private func openChosen(_ result: PaletteResult) {
        if NSApp.currentEvent?.type != .keyDown { open(result) } else if let now = chosenNow() { open(now) }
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
        referenceFacts = found.reference.map(facts) ?? ""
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

    // MARK: - The field

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.secondary)
            TextField(String(localized: "Song, number, verse…", comment: "Palette placeholder"), text: $query)
                .textFieldStyle(.plain).font(.system(size: 20)).focused($fieldFocused)
            if index.isBuilding || isSearching {
                ProgressView().controlSize(.small).help(String(localized: "Se caută…", comment: "Tooltip"))
            }
            if !query.isEmpty {
                Button(String(localized: "Golește căutarea", comment: "Tooltip"), systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Palette.secondary)
                    .help(String(localized: "Golește căutarea", comment: "Tooltip"))
            }
            if service != nil {
                Button { dismiss() } label: {
                    HStack(spacing: 6) {
                        Text(String(localized: "Done", comment: "Button"))
                        KeyHint("esc")
                    }
                }
                .buttonStyle(.smallTile)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 58)
    }

    // MARK: - The foot: the service it adds to

    @ViewBuilder private var foot: some View {
        if let target = service ?? added?.service {
            HStack(spacing: 6) {
                Image(systemName: "calendar").foregroundStyle(Palette.secondary)
                Text(target.name).fontWeight(.semibold).truncationMode(.tail)
                Text(verbatim: "· " + String(localized: "\(target.items.count) items", comment: "Of a service")).foregroundStyle(Palette.secondary).fixedSize()
                Spacer(minLength: 12)
                if let added {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                    Text(String(localized: "Added: \(added.words)", comment: "Palette — what was just put in the service")).truncationMode(.middle)
                    Button(String(localized: "Undo", comment: "Button"), action: takeBack).buttonStyle(QuietButtonStyle(height: 24)).fixedSize()
                } else {
                    Text(String(localized: "What you add goes here", comment: "Palette — beside the name of a service")).foregroundStyle(Palette.secondary)
                }
            }
            .font(.system(size: 12))
            .lineLimit(1)
            .padding(.leading, 18).padding(.trailing, 10)
            .frame(height: 36)
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            .motion(Motion.quick, value: added?.item)
        }
    }

    private func takeBack() {
        guard let added else { return }
        if let item = added.service.items.first(where: { $0.id == added.item }) { cues.runner.remove(item, from: added.service, context: modelContext) }
        self.added = nil
        fieldFocused = true
    }

    // MARK: - The list

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(sections) { section in
                        sectionHeader(section)
                        ForEach(section.rows) { row in
                            // Scroll anchor = the ForEach identity (result id).
                            // NEVER tag rows with the flat INDEX — an index-based
                            // identity override made lazy rows show one result's
                            // content under another section's header while
                            // results changed.
                            PaletteRow(result: row.result, isChosen: row.flatIndex == selectedIndex, words: hits.tokens, isByNumber: isByNumber, facts: factsInRow(row.result))
                                .id(row.id)
                                .onTapGesture(count: 2) { first(row.result) }
                                .simultaneousGesture(TapGesture().onEnded { selectedIndex = row.flatIndex; hasChosen = true })
                                .onHover { inside in
                                    guard inside, NSEvent.mouseLocation != restingPointer else { return }
                                    selectedIndex = row.flatIndex
                                    hasChosen = true
                                }
                                .contextMenu { menu(row.result) }
                        }
                        if section.truncated {
                            Text(String(localized: "afișate \(section.rows.count) din \(section.total) — rafinează căutarea", comment: "Palette truncation note"))
                                .font(.system(size: 11)).foregroundStyle(Palette.secondary).padding(.horizontal, 10).padding(.vertical, 5)
                        }
                    }
                    if index.isIndexingVerses, !isQueryEmpty {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini)
                            Text(String(localized: "Se indexează versetele…", comment: "Palette note")).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 10).padding(.bottom, 28)
            }
            // No row is cut in half at the lower edge.
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
                }
            }
            // Keyboard-only autoscroll: minimal movement (anchor nil), never
            // re-centering, never fired by hover/click.
            .onChange(of: scrollTarget) { _, target in if let target { proxy.scrollTo(target, anchor: nil) } }
        }
    }

    private func sectionHeader(_ section: PaletteSection) -> some View {
        HStack(spacing: 6) {
            Text(section.title).font(.system(size: 11, weight: .semibold))
            if section.id != "ref", section.id != "recents" { Text(verbatim: section.total.formatted()).font(.system(size: 11).monospacedDigit()) }
            Spacer(minLength: 4)
            if section.expandable {
                Button(section.expanded ? String(localized: "Mai puține", comment: "Palette collapse") : String(localized: "Arată mai multe", comment: "Palette expand")) {
                    if section.expanded { expandedSections.remove(section.id) } else { expandedSections.insert(section.id) }
                    selectedIndex = min(selectedIndex, max(flatResults.count - 1, 0))
                }
                .buttonStyle(QuietButtonStyle(height: 22))
            }
        }
        .foregroundStyle(Palette.secondary)
        .padding(.leading, 10)
        .frame(height: 22)
        .padding(.top, 10).padding(.bottom, 2)
    }

    // MARK: - The side: how it will look, and what to do with it

    /// Everything at one height, whatever is chosen: the hand does not look for
    /// the button anew with each row.
    @ViewBuilder private var side: some View {
        if let result = selectedResult {
            let shape = RoundedRectangle(cornerRadius: Corner.slide, style: .continuous)
            let preview = preview.flatMap { $0.id == result.id ? $0 : nil }
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    if let preview {
                        SlidePicture(key: preview.cue.key, slide: preview.cue.values).aspectRatio(pm.displays.picture.aspectRatio, contentMode: .fit)
                    } else if !result.canJoinSession {
                        Image(systemName: result.iconName).font(.system(size: 28)).foregroundStyle(Palette.secondary)
                    }
                }
                .frame(width: 264, height: 149)
                .background(Color.primary.opacity(0.05))
                .clipShape(shape)
                .overlay { shape.strokeBorder(Palette.hairline) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(result.titleText).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    let facts = preview?.facts ?? "", detail = facts.isEmpty ? factsInRow(result) : facts
                    Text(detail.isEmpty ? result.subtitleText : detail).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(preview?.parts.isEmpty == false ? 1 : 2)
                    if let parts = preview?.parts, !parts.isEmpty { Text(parts).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1).help(parts) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .frame(height: 72, alignment: .top)
                actions(result)
                Spacer(minLength: 0)
            }
            .padding(16)
        }
    }

    @ViewBuilder private func actions(_ result: PaletteResult) -> some View {
        let adds = result.canJoinSession, addsFirst = adds && service != nil
        VStack(spacing: 8) {
            Button { first(result) } label: {
                HStack { Text(firstName(result)); Spacer(); KeyHint("⏎", isOnFill: true) }.padding(.horizontal, 6)
            }
            .buttonStyle(PrimaryButtonStyle(height: 36))
            if isSlide(result) {
                action(String(localized: "Show now", comment: "Menu"), "⌘⏎") { showNow(result) }
                if addsFirst { action(String(localized: "Make it next", comment: "Menu — the first slide of an item"), "") { makeNext(result) } }
            }
            if adds, !addsFirst { action(addName(result), "⌥⏎") { add(result) } }
            // ⌘O opens whatever is chosen, also where Return does the same.
            if isSlide(result) || addsFirst {
                action(String(localized: "Deschide", comment: "Palette key hint"), "⌘O") { openChosen(result) }.keyboardShortcut("o", modifiers: .command)
            } else {
                Button("") { openChosen(result) }.keyboardShortcut("o", modifiers: .command).frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
            }
        }
    }

    private func action(_ title: String, _ key: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) { HStack { Text(title); Spacer(); KeyHint(key) }.padding(.horizontal, 6) }.buttonStyle(TileButtonStyle(height: 32))
    }

    /// "31 verses · EDC100", "50 chapters · EDC100", the words of a verse: what
    /// is there, not what Return would do.
    private func facts(of match: BibleReferenceMatch) -> String {
        guard let module = library.selectedBibleModule else { return "" }
        if match.isBookOnly {
            let count = BibleNavigator.shared.chapterCounts(moduleID: module.id, in: modelContext)[match.bookNumber] ?? 0
            return [String(localized: "\(count) capitole", comment: "Chapter count"), module.shortName].joined(separator: " · ")
        }
        guard let passage = verses(of: PalettePassage(book: match.bookNumber, chapter: match.chapter, verses: match.verses)) else { return module.shortName }
        return match.verses == nil ? [String(localized: "\(passage.verses.count) verses", comment: "Verse count"), module.shortName].joined(separator: " · ") : String(passage.verses.map(\.text).joined(separator: " ").prefix(120))
    }

    private func factsInRow(_ result: PaletteResult) -> String { if case .reference = result { referenceFacts } else { "" } }

    private var idleHint: some View {
        VStack(spacing: 8) {
            Text(String(localized: "Caută în toată biblioteca", comment: "Palette hint title")).font(.system(size: 15, weight: .semibold))
            Text(String(localized: "A few words of a song, its number, “John 3:16”, a word of the Bible, a file.", comment: "Palette hint")).font(.system(size: 13)).foregroundStyle(Palette.secondary)
        }
        .multilineTextAlignment(.center).padding(24)
    }

    private var noResults: some View {
        VStack(spacing: 8) {
            Text(String(localized: "Niciun rezultat pentru „\(query)”", comment: "Palette empty")).font(.system(size: 15, weight: .semibold))
            Text(String(localized: "Am căutat și cu toleranță la greșeli de scriere", comment: "Palette empty note")).font(.system(size: 13)).foregroundStyle(Palette.secondary)
        }
        .multilineTextAlignment(.center).padding(24)
    }

    // MARK: - What a result stands for

    private func book(of passage: PalettePassage) -> BibleBook? { library.selectedBibleModule?.book(canon: passage.canon, number: passage.book) }

    /// In the translation this window shows, from the library: the index may
    /// still hold the one before it, and then a recent passage was projected
    /// from that one, later not at all.
    private func verses(of passage: PalettePassage) -> BiblePassage? {
        library.selectedBibleModule?.passage(in: book(of: passage), chapter: passage.chapter, verses: passage.verses)
    }

    /// A book, a chapter and a service are somewhere to go, not a slide: ⌘↩ on
    /// „Ps 119" put 176 verses on screen at once.
    private func isSlide(_ result: PaletteResult) -> Bool {
        switch result.target {
        case .song, .media: true
        case .passage(let passage): passage.verses != nil
        case .session, nil: false
        }
    }

    private func source(of result: PaletteResult) -> CueSource? {
        switch result.target {
        case .song(let id): return .song(id, version: nil, slide: 0)
        case .media(let id): return .media(id, page: 0)
        case .passage(let passage): return passage.verses == nil ? nil : verses(of: passage).flatMap { pm.reading(of: $0, block: block) }
        case .session, nil: return nil
        }
    }

    private func makePreview(_ result: PaletteResult) -> Preview? {
        // A book or a chapter is no slide; it shows the one it begins with.
        var source = source(of: result)
        if source == nil, case .passage(let passage) = result.target { source = verses(of: passage).flatMap { pm.reading(of: $0, block: block) } }
        guard let source, let cue = cues.cue(source) else { return nil }
        var preview = Preview(id: result.id, cue: cue)
        switch result.target {
        case .song(let id):
            guard let song = modelContext.model(Song.self, id: id) else { break }
            let slides = SongSlideCache.slides(for: song, version: song.activeVersion)
            preview.parts = slides.parts.summary
            preview.facts = [song.author, String(localized: "\(slides.count) slides", comment: "Slide count"),
                             song.versions.count > 1 ? String(localized: "\(song.versions.count) arrangements", comment: "Tooltip — of a song") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
        case .passage: preview.facts = library.selectedBibleModule?.name ?? ""
        default: break
        }
        return preview
    }

    private func sayMissing(_ result: PaletteResult) {
        AppNotices.shared.refused(String(localized: "Pasajul nu este în această traducere", comment: "Notice"),
                                  [result.titleText, library.selectedBibleModule?.shortName ?? ""].filter { !$0.isEmpty }.joined(separator: " — "))
    }

    /// What was opened before and is not in the library any more, or is called
    /// something else by now. A passage is looked for in the open translation,
    /// which may be another one tomorrow.
    private func findGone() {
        var missing: Set<String> = []
        for recent in recents.items {
            let result = PaletteResult.recent(recent)
            let names: (title: String, subtitle: String)? = switch result.target {
            case .song(let id): modelContext.model(Song.self, id: id).map { ($0.title, $0.author.isEmpty ? $0.collection?.name ?? "" : $0.author) }
            case .media(let id): modelContext.model(MediaItem.self, id: id).map { ($0.name, $0.kindName) }
            case .session(let id): modelContext.model(ServiceSchedule.self, id: id).map { ($0.name, $0.date.formatted(date: .abbreviated, time: .omitted)) }
            case .passage, nil: (recent.title, recent.subtitle)
            }
            if let names { recents.name(recent.id, names.title, names.subtitle) } else { missing.insert(result.id) }
        }
        gone = missing
    }

    // MARK: - Doing it

    /// A whole chapter is many slides: the button says so.
    private func addName(_ result: PaletteResult) -> String {
        if case .passage(let passage) = result.target, passage.verses == nil { return String(localized: "Add chapter \(passage.chapter) to the service", comment: "Button") }
        return String(localized: "Add to the service", comment: "Button")
    }

    private func firstName(_ result: PaletteResult) -> String {
        if service != nil, result.canJoinSession { return addName(result) }
        return isSlide(result) ? String(localized: "Make it next", comment: "Menu — the first slide of an item") : String(localized: "Deschide", comment: "Palette key hint")
    }

    /// ⏎ and the blue button.
    private func first(_ result: PaletteResult) {
        if service != nil, result.canJoinSession { add(result) } else if isSlide(result) { makeNext(result) } else { open(result) }
    }

    /// The next Show brings it. Nothing changes on the screen, and the page
    /// behind stays where it is.
    private func makeNext(_ result: PaletteResult) {
        guard let source = source(of: result) else { return sayMissing(result) }
        cues.choose(source, among: row(of: result))
        finish(result)
    }

    private func showNow(_ result: PaletteResult) {
        guard isSlide(result) else { return open(result) }
        guard let source = source(of: result) else { return sayMissing(result) }
        guard cues.show(source, among: row(of: result)) else { return }
        finish(result)
    }

    private func row(of result: PaletteResult) -> [UUID]? { if case .media(let id) = result.target { [id] } else { nil } }

    private func open(_ result: PaletteResult) {
        switch result.target {
        case .song(let id):
            appState.selectedSidebarItem = .songs
            if let song = modelContext.model(Song.self, id: id) { library.openSong(song) }
        case .media(let id):
            guard let item = modelContext.model(MediaItem.self, id: id) else { return }
            appState.selectedSidebarItem = item.mediaType == MediaKind.document.rawValue ? .customSlides : .media
            library.open(item)
        case .session(let id):
            appState.selectedSidebarItem = .schedule
            if let service = modelContext.model(ServiceSchedule.self, id: id) { library.selectedSchedule = service }
        case .passage(let passage):
            guard let found = verses(of: passage) else { return sayMissing(result) }
            appState.selectedSidebarItem = .bible
            // The whole range, so the next Show brings what was asked for; it
            // used to select only the first verse of „1 Cor 13:4-7".
            library.openVerses(passage.verses, in: found.chapter)
            if let source = source(of: result) { cues.choose(source) }
        case nil:
            return
        }
        finish(result)
    }

    private func finish(_ result: PaletteResult) {
        remember(result)
        dismiss()
    }

    private func remember(_ result: PaletteResult) {
        recordSearchCommit(result)
        var recent = result.recent(subtitle: String(localized: "Sari la pasaj", comment: "Palette row subtitle"), reference: { $0.label(book: $0.bookDisplayName) })
        if case .passage(let passage) = result.target, recent.canon == nil { recent.canon = book(of: passage)?.canonicalNumber }
        recents.record(recent)
    }

    // MARK: - Adding to a service

    @ViewBuilder private func menu(_ result: PaletteResult) -> some View {
        if isSlide(result) {
            Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { makeNext(result) }
            Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") { showNow(result) }
        }
        Button(String(localized: "Deschide", comment: "Palette key hint"), systemImage: "arrow.up.forward") { open(result) }
        if case .song(let id) = result.target {
            Button(pinStore.isPinned(id) ? String(localized: "Anulează fixarea", comment: "Context menu — unpin song") : String(localized: "Fixează sus", comment: "Context menu — pin song for this session"),
                   systemImage: pinStore.isPinned(id) ? "pin.slash" : "pin") { pinStore.togglePin(id) }
        }
        if result.canJoinSession {
            Divider()
            AddToServiceMenu { draft(for: result) }
        }
    }

    /// nil when the kind can't stand in a service, or is gone.
    private func draft(for result: PaletteResult) -> SessionItemDraft? {
        switch result.target {
        case .song(let id): modelContext.currentSong(id).map { .song($0, version: nil) }
        case .media(let id): modelContext.model(MediaItem.self, id: id).map { .media($0) }
        case .passage(let passage): verses(of: passage).flatMap { .bible($0) }
        case .session, nil: nil
        }
    }

    /// The palette STAYS OPEN so several items can be added in one go; the
    /// foot says what went where, and the words are marked for the next ones.
    private func add(_ result: PaletteResult) {
        guard let draft = draft(for: result) else {
            if case .passage = result.target { sayMissing(result) }
            return
        }
        let target = service ?? library.selectedSchedule ?? SessionService.upcoming(in: modelContext) ?? SessionService.createSession(name: "", context: modelContext)
        guard let item = SessionService.append(draft, to: target, context: modelContext) else { return }
        // The recents are in a new order now, and may be what is shown.
        let chosen = selectedResult?.id
        remember(result)
        if isQueryEmpty { choose(chosen) }
        let count = cues.runner.answering { cues.runner.slideCount(of: item, context: modelContext) }
        added = Added(service: target, item: item.id, words: [item.displayTitle, count > 1 ? String(localized: "\(count) slides", comment: "Of an item of a service") : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        NSApp.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: nil)
    }

    // MARK: - The log (History ▸ Searches)

    /// One row per COMMITTED result; never per keystroke.
    private func recordSearchCommit(_ result: PaletteResult) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        history.recordSearch(query: q, resultKind: result.kindName, resultTitle: result.titleText, module: appState.selectedSidebarItem.rawValue)
        didCommitSearch = true
    }

    private func dismiss() {
        // Dead-end searches matter too: closed with a typed query and nothing
        // opened → log as "abandoned".
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty, !didCommitSearch {
            history.recordSearch(query: q, resultKind: "abandoned", resultTitle: "", module: appState.selectedSidebarItem.rawValue)
        }
        didCommitSearch = false
        withAnimation(Self.showHideAnimation) { isPresented = false }
    }
}
