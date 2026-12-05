//
//  BibleView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import os

/// Main Bible view with module selection, book/chapter navigation, search, and verse display.
struct BibleView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(AppState.self) private var appState
    @Environment(SearchIndex.self) private var searchIndex
    @Environment(LibraryTaskRunner.self) private var libraryTasks

    @Query(sort: \BibleModule.name) private var modules: [BibleModule]

    /// Import is one sheet, hosted once in MainControlView. This tab only says
    /// "open it, preselecting Bibles" — the other files in a dropped folder are
    /// still shown, just not silently included.
    private func openImport() {
        NotificationCenter.default.post(name: .importFiles, object: nil,
                                        userInfo: ["kinds": [ImportKind.bible.rawValue]])
    }
    @State private var showDeleteConfirmation = false
    @State private var moduleToDelete: BibleModule?

    @AppStorage("bibleViewMode") private var viewMode: String = "list"
    @AppStorage("rememberLastModule") private var rememberLastModule: Bool = true
    @AppStorage("defaultBibleModuleName") private var defaultBibleModuleName: String = ""
    @State private var didRestoreModule = false

    // User-resizable books/chapters split, persisted per mode: LIST drags the
    // chapters COLUMN width, GRID drags the books/chapters HEIGHT fraction.
    @AppStorage("bibleListChaptersWidth") private var listChaptersWidth: Double = 132
    @AppStorage("bibleGridBooksFraction") private var gridBooksFraction: Double = 0.55
    @State private var dragBase: Double?

    var body: some View {
        VStack(spacing: 0) {
            if modules.isEmpty {
                emptyStateView
            } else if libraryManager.selectedBibleModule == nil {
                noModuleSelectedView
            } else {
                // ONE skeleton for BOTH modes: the left THIRD holds books +
                // chapters, the right two-thirds is always the full-text
                // verses panel. Inside the third, GRID stacks books over
                // chapters; LIST puts books left, chapters right. No more
                // drill-down levels — everything stays visible.
                ResizableSplit(storageKey: "split_bible", minLeading: 280, maxFraction: 0.55) {
                    GeometryReader { geo in
                        if viewMode == "grid" {
                            VStack(spacing: 0) {
                                BibleBooksGridPane()
                                    .frame(height: geo.size.height * min(max(gridBooksFraction, 0.25), 0.8))
                                paneResizeDivider(.vertical) { base, delta in
                                    gridBooksFraction = min(max(base + delta / max(geo.size.height, 1), 0.25), 0.8)
                                } currentValue: {
                                    gridBooksFraction
                                }
                                BibleChaptersPanel()
                            }
                        } else {
                            HStack(spacing: 0) {
                                BibleNavigationPanel()
                                paneResizeDivider(.horizontal) { base, delta in
                                    // Chapters sit on the RIGHT: dragging the
                                    // divider left (negative delta) widens them.
                                    listChaptersWidth = min(max(base - delta, 84), Double(geo.size.width) * 0.6)
                                } currentValue: {
                                    listChaptersWidth
                                }
                                BibleChaptersPanel(fixedColumns: 2)
                                    .frame(width: min(max(listChaptersWidth, 84), Double(geo.size.width) * 0.6))
                            }
                        }
                    }
                } trailing: {
                    BibleContentPanel()
                }
            }
        }

        .alert(
            String(localized: "Delete Bible Module", comment: "Alert title"),
            isPresented: $showDeleteConfirmation
        ) {
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) { }
            Button(String(localized: "Delete", comment: "Alert button"), role: .destructive) {
                if let module = moduleToDelete {
                    // Released BEFORE the delete: the row goes away as SQL,
                    // and the alert message reads this state.
                    moduleToDelete = nil
                    deleteBibleModule(module)
                }
            }
        } message: {
            Text(String(localized: "Are you sure you want to delete \"\(moduleToDelete?.name ?? "")\"? This cannot be undone.", comment: "Alert message"))
        }
        .onKeyWindowNotification(.deleteBibleModule) { _ in
            moduleToDelete = libraryManager.selectedBibleModule
            showDeleteConfirmation = true
        }
        .onAppear {
            if !didRestoreModule && rememberLastModule && !defaultBibleModuleName.isEmpty {
                if libraryManager.selectedBibleModule == nil,
                   let saved = modules.first(where: { $0.name == defaultBibleModuleName }) {
                    libraryManager.selectModule(saved)
                }
                didRestoreModule = true
            }
        }
        .onChange(of: libraryManager.selectedBibleModule?.name) { _, newName in
            if rememberLastModule, let name = newName {
                defaultBibleModuleName = name
            }
        }
    }

    /// Draggable pane divider: a hairline with a fat invisible hit area. The
    /// drag hands the caller (valueAtDragStart, translation along the drag
    /// axis) — the caller owns clamping + AppStorage persistence. `dragAxis` =
    /// the direction the user DRAGS (.horizontal resizes the list chapters
    /// column, .vertical the grid books/chapters split).
    private func paneResizeDivider(
        _ dragAxis: Axis,
        onDrag: @escaping (Double, Double) -> Void,
        currentValue: @escaping () -> Double
    ) -> some View {
        Rectangle()
            .fill(.clear)
            .frame(width: dragAxis == .horizontal ? 7 : nil,
                   height: dragAxis == .vertical ? 7 : nil)
            .overlay(
                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(width: dragAxis == .horizontal ? 1 : nil,
                           height: dragAxis == .vertical ? 1 : nil)
            )
            .contentShape(Rectangle())
            .onHover { inside in
                // While a drag runs, the pointer may leave the 7pt strip —
                // don't let hover-exit pop the resize cursor mid-drag.
                guard dragBase == nil else { return }
                if inside {
                    (dragAxis == .horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                // GLOBAL coordinate space is load-bearing: the divider itself
                // moves while resizing, so a local-space translation is
                // measured against a moving origin — feedback loop, jitter.
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { v in
                        let base = dragBase ?? currentValue()
                        dragBase = base
                        onDrag(base, dragAxis == .horizontal ? v.translation.width : v.translation.height)
                    }
                    .onEnded { _ in dragBase = nil }
            )
    }

    private var emptyStateView: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)

            Text(String(localized: "No Bible Modules", comment: "Empty state title"))
                .font(.title2)

            Text(String(localized: "Import a Bible module to get started.\nSupported: .tpbible, OSIS XML, Zefania XML, MySword, USFM, Unbound Bible", comment: "Empty state message"))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                openImport()
            } label: {
                Label(
                    String(localized: "Import Bible", comment: "Button"),
                    systemImage: "plus.circle.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    /// Shown when modules exist but none is selected — a single informational
    /// page (no empty Books/Chapters/Verses columns) that explains what this
    /// section does and lets the user pick a translation or import another.
    private var noModuleSelectedView: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 0)

            Image(systemName: "books.vertical")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)

            VStack(spacing: 7) {
                Text(String(localized: "Select a Bible Module", comment: "No-selection splash title"))
                    .font(.title2.weight(.semibold))
                Text(String(localized: "Pick a translation to browse its books, chapters and verses — then send any passage to the screen. You can switch translations anytime from the toolbar above.", comment: "No-selection splash message"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
            }

            VStack(spacing: 8) {
                Text(String(localized: "\(modules.count) translations available", comment: "No-selection splash subheader"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)

                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 110, maximum: 190), spacing: 8)],
                        spacing: 8
                    ) {
                        ForEach(modules) { module in
                            Button {
                                libraryManager.selectModule(module)
                            } label: {
                                VStack(spacing: 2) {
                                    Text(module.abbreviation.isEmpty ? module.name : module.abbreviation)
                                        .font(.callout.weight(.semibold))
                                        .lineLimit(1)
                                    if !module.name.isEmpty, module.name != module.abbreviation {
                                        Text(module.name)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 8)
                                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.15)))
                            }
                            .buttonStyle(.plain)
                            .help(module.name)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: 220)
            }

            Button {
                openImport()
            } label: {
                Label(String(localized: "Import another module", comment: "Button"), systemImage: "square.and.arrow.down")
            }
            .controlSize(.large)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func deleteBibleModule(_ module: BibleModule) {
        // Off the main thread, and as SQL rather than by faulting in 31 000
        // verses to throw them away. The runner drops the selection first if
        // this is the module currently open.
        libraryTasks.deleteBibleModules([module], searchIndex: searchIndex,
                                        clearing: libraryManager)
    }
}

// MARK: - Shared book-tap behavior

/// Book tap for BOTH panes: re-tapping the current book keeps the chapter;
/// a NEW book opens instantly at chapter 1 — verses appear with one click.
func selectBookOpeningFirstChapter(_ book: BibleBook, in libraryManager: LibraryManager) {
    guard libraryManager.selectedBook?.id != book.id else { return }
    libraryManager.selectBook(book)
    if let first = book.sortedChapters.first {
        libraryManager.selectChapter(first)
    }
}

/// Projects ONE verse live with all its rich casete sources populated —
/// shared by the row (double-click/context menu) and the panel's Enter key.
func projectBibleVerse(_ verse: BibleVerse, libraryManager: LibraryManager,
                       presentationManager: PresentationManager) {
    let footnote = verse.footnotes
        .map { $0.marker.isEmpty ? $0.text : "\($0.marker) \($0.text)" }
        .joined(separator: "\n")
    let crossRef = verse.crossReferences
        .flatMap { ref in [ref.label].compactMap { $0 } + ref.targets }
        .joined(separator: "; ")
    let heading = (verse.chapter?.headings ?? [])
        .filter { $0.beforeVerse == verse.verseNumber }
        .map { $0.text }.joined(separator: "\n")
    let strongs = verse.runs.compactMap { $0.strong }.joined(separator: " ")
    presentationManager.showBibleVerse(
        text: verse.text,
        reference: verse.fullReference,
        translationName: libraryManager.selectedBibleModule?.abbreviation ?? "",
        runs: verse.runs,
        footnote: footnote, crossReference: crossRef, heading: heading,
        gloss: verse.gloss, strongs: strongs,
        bookNumber: verse.chapter?.book?.bookNumber ?? 0,
        bookName: verse.chapter?.book?.name ?? "",
        chapter: verse.chapter?.chapterNumber ?? 0,
        verseStart: verse.verseNumber, verseEnd: verse.verseNumber,
        translation: libraryManager.selectedBibleModule?.abbreviation ?? "",
        moduleID: libraryManager.selectedBibleModule?.id
    )
}

// MARK: - Books Grid Pane (left-top, grid mode)

/// Compact colored books grid — ALL books visible in the upper-left pane
/// (adaptive small cells), genre-tinted like the old grid but a third the size.
struct BibleBooksGridPane: View {
    @Environment(LibraryManager.self) private var libraryManager
    @AppStorage("showBookCategoryColors") private var showBookCategoryColors: Bool = true
    // Two independent choices, both in Settings → Biblie. Shortening the label
    // and enlarging it are different wants: abbreviations alone fit more books
    // per row, and the bigger type is what makes them readable at a distance —
    // bundling them forced one on anyone who wanted the other.
    @AppStorage("bibleBooksAbbreviated") private var abbreviated: Bool = false
    @AppStorage("bibleBooksLargeText") private var largeTextSetting: Bool = false

    /// Bigger type is an abbreviated-mode option: full names at that size would
    /// mostly render as "Cântarea Cân…", which is worse than either mode.
    private var largeText: Bool { abbreviated && largeTextSetting }

    var body: some View {
        ScrollView {
            if let module = libraryManager.selectedBibleModule {
                let otBooks = module.books.filter { $0.canonOrder <= 39 }.sorted { $0.bookNumber < $1.bookNumber }
                let ntBooks = module.books.filter { $0.canonOrder >= 40 && $0.canonOrder <= 66 }.sorted { $0.bookNumber < $1.bookNumber }
                let dcBooks = module.books.filter { $0.canonOrder > 66 }.sorted { $0.bookNumber < $1.bookNumber }

                VStack(alignment: .leading, spacing: 10) {
                    if !otBooks.isEmpty {
                        gridSection(String(localized: "Old Testament", comment: "Section header"), otBooks)
                    }
                    if !ntBooks.isEmpty {
                        gridSection(String(localized: "New Testament", comment: "Section header"), ntBooks)
                    }
                    if !dcBooks.isEmpty {
                        gridSection(String(localized: "Deuterocanonical / Apocrypha", comment: "Section header"), dcBooks)
                    }
                }
                .padding(8)
            }
        }
    }

    private func gridSection(_ title: String, _ books: [BibleBook]) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.5)
                .textCase(.uppercase)
                .foregroundStyle(.tertiary)
                .padding(.leading, 2)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: cellMinWidth), spacing: 4)], spacing: 4) {
                ForEach(books) { book in
                    bookCell(book)
                }
            }
        }
    }

    /// Abbreviations pack tighter; bigger type needs some of that room back.
    private var cellMinWidth: CGFloat {
        guard abbreviated else { return 86 }
        return largeText ? 70 : 58
    }

    private func bookCell(_ book: BibleBook) -> some View {
        let category = BibleBookCategory.from(bookNumber: book.canonOrder)
        let isSelected = libraryManager.selectedBook?.id == book.id
        return Button {
            selectBookOpeningFirstChapter(book, in: libraryManager)
        } label: {
            Text(abbreviated ? book.displayAbbreviation : book.displayName)
                .font(.system(size: largeText ? 17 : 11, weight: abbreviated ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity)
                .padding(.vertical, largeText ? 9 : 6)
                .padding(.horizontal, 4)
                .background(
                    isSelected
                        ? appHighlight
                        : showBookCategoryColors ? category.color.opacity(0.26) : Color.gray.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
        // The module's own wording earns its place in the tooltip: it is what
        // the live output will show, and how the printed Bible reads.
        .help(book.displayName == book.name ? book.name : "\(book.displayName) · \(book.name)")
    }
}

// MARK: - Bible Navigation Panel (Books & Chapters)
struct BibleNavigationPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(\.modelContext) private var modelContext
    @AppStorage("showBookCategoryColors") private var showBookCategoryColors: Bool = true
    @AppStorage("showBookCategoryLabels") private var showBookCategoryLabels: Bool = true

    /// bookNumber → chapter count, resolved once per module rather than by
    /// faulting `book.chapters` per row (see `BibleNavigator.chapterCounts`).
    private var chapterCounts: [Int: Int] {
        guard let id = libraryManager.selectedBibleModule?.id else { return [:] }
        return BibleNavigator.shared.chapterCounts(moduleID: id, in: modelContext)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let module = libraryManager.selectedBibleModule {
                // Split by canonical book number so deuterocanonical books
                // (67–83, e.g. BVB's Vulgata) are never hidden.
                let otBooks = module.books.filter { $0.canonOrder <= 39 }.sorted { $0.bookNumber < $1.bookNumber }
                let ntBooks = module.books.filter { $0.canonOrder >= 40 && $0.canonOrder <= 66 }.sorted { $0.bookNumber < $1.bookNumber }
                let dcBooks = module.books.filter { $0.canonOrder > 66 }.sorted { $0.bookNumber < $1.bookNumber }

                List(selection: Binding(
                    get: { libraryManager.selectedBook?.id },
                    set: { newID in
                        if let id = newID,
                           let book = module.books.first(where: { $0.id == id }) {
                            selectBookOpeningFirstChapter(book, in: libraryManager)
                        }
                    }
                )) {
                    if !otBooks.isEmpty {
                        Section(String(localized: "Old Testament", comment: "Section header")) {
                            ForEach(otBooks) { book in
                                bookRow(book)
                            }
                        }
                    }

                    if !ntBooks.isEmpty {
                        Section(String(localized: "New Testament", comment: "Section header")) {
                            ForEach(ntBooks) { book in
                                bookRow(book)
                            }
                        }
                    }

                    if !dcBooks.isEmpty {
                        Section(String(localized: "Deuterocanonical / Apocrypha", comment: "Section header")) {
                            ForEach(dcBooks) { book in
                                bookRow(book)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            } else {
                VStack {
                    Text(String(localized: "Select a module", comment: "Placeholder"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func bookRow(_ book: BibleBook) -> some View {
        let chapters = chapterCounts[book.bookNumber] ?? 0
        return bookRowBody(book, chapters: chapters)
    }

    private func bookRowBody(_ book: BibleBook, chapters: Int) -> some View {
        // Three layouts, richest first: ViewThatFits picks the first whose IDEAL
        // width fits the column, so the name is only shortened once it genuinely
        // has nowhere to go. Truncating ("Cântarea Cântă…") tells the operator
        // less than an abbreviation does in the same pixels.
        ViewThatFits(in: .horizontal) {
            bookRowContent(book, chapters: chapters, label: book.displayName, showsCategoryLabel: true)
            bookRowContent(book, chapters: chapters, label: book.displayName, showsCategoryLabel: false)
            bookRowContent(book, chapters: chapters, label: book.displayAbbreviation, showsCategoryLabel: false)
        }
        .tag(book.id)
        .contentShape(Rectangle())
        .help(book.displayName == book.name ? book.name : "\(book.displayName) · \(book.name)")
    }

    private func bookRowContent(_ book: BibleBook, chapters: Int, label: String, showsCategoryLabel: Bool) -> some View {
        let category = BibleBookCategory.from(bookNumber: book.canonOrder)
        return HStack(spacing: 8) {
            // Color indicator dot (conditional)
            if showBookCategoryColors {
                Circle()
                    .fill(category.color)
                    .frame(width: 10, height: 10)
            }
            // fixedSize so a candidate cannot "fit" by truncating itself — that
            // would make ViewThatFits stop at the first one every time.
            Text(label)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 6)
            if showBookCategoryColors && showBookCategoryLabels && showsCategoryLabel {
                Text(category.localizedName)
                    .font(.system(size: 9))
                    .foregroundStyle(category.darkColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(category.color.opacity(0.2), in: Capsule())
            }
            Text("\(chapters)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

}

// MARK: - Bible Chapters Panel (shared by list & grid modes)
struct BibleChaptersPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(\.modelContext) private var modelContext

    /// Chapter count for the open book, from the per-module cache rather than a
    /// `book.chapters` fault — the header is inside a `ViewThatFits`, so a
    /// faulting read here ran three times per render.
    private var chapterCount: Int {
        guard let module = libraryManager.selectedBibleModule,
              let book = libraryManager.selectedBook else { return 0 }
        return BibleNavigator.shared.chapterCounts(moduleID: module.id, in: modelContext)[book.bookNumber] ?? 0
    }

    /// nil = dense adaptive grid (grid mode's wide bottom pane); a number =
    /// exactly that many columns (list mode's narrow right column uses 2).
    var fixedColumns: Int? = nil

    private enum CountStyle { case full, numberOnly }

    @ViewBuilder
    private func chaptersHeader(name: KeyPath<BibleBook, String>, countStyle: CountStyle) -> some View {
        HStack(spacing: 6) {
            Text(libraryManager.selectedBook?[keyPath: name]
                 ?? String(localized: "Chapters", comment: "Section title"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 6)
            if libraryManager.selectedBook != nil {
                Text(countStyle == .full
                     ? String(localized: "\(chapterCount) capitole", comment: "Chapter count")
                     : "\(chapterCount)")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // In list mode this header sits over a two-column strip, where the
            // full name truncated to "1 Împă…" AND "22 chapters" wrapped onto a
            // second line — a count broken across two lines reads as two facts.
            // Each candidate keeps the count on ONE line and gives up detail
            // instead: full name → abbreviation → bare number.
            ViewThatFits(in: .horizontal) {
                chaptersHeader(name: \.displayName, countStyle: .full)   // as the book list names it, not the file's raw name
                chaptersHeader(name: \.displayAbbreviation, countStyle: .full)
                chaptersHeader(name: \.displayAbbreviation, countStyle: .numberOnly)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider()

            if let book = libraryManager.selectedBook {
                ScrollView {
                    // Wide pane (grid mode): adaptive dense grid so Psalmii's
                    // 150 chapters stay scannable. Narrow column (list mode):
                    // exactly `fixedColumns` (2) — buttons grow with the
                    // user-dragged column width.
                    LazyVGrid(columns: fixedColumns.map {
                        Array(repeating: GridItem(.flexible(), spacing: 4), count: $0)
                    } ?? [GridItem(.adaptive(minimum: 34), spacing: 4)], spacing: 4) {
                        ForEach(book.sortedChapters) { chapter in
                            let selected = libraryManager.selectedChapter?.id == chapter.id
                            Button {
                                libraryManager.selectChapter(chapter)
                            } label: {
                                Text("\(chapter.chapterNumber)")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .frame(maxWidth: .infinity, minHeight: 28)
                                    .background(
                                        selected ? appHighlight : Color.gray.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )
                                    .foregroundStyle(selected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                }
            } else {
                Spacer()
                Text(String(localized: "Select a book", comment: "Placeholder"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            }
        }
    }
}

// MARK: - Bible Content Panel (Verses / Search Results)
struct BibleContentPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(\.modelContext) private var modelContext
    @AppStorage("bibleShowHeadings") private var showHeadings: Bool = true
    @AppStorage("bibleShowFootnotes") private var showFootnotes: Bool = false
    @AppStorage("bibleShowCrossRefs") private var showCrossRefs: Bool = false
    @AppStorage("bibleShowStrong") private var showStrong: Bool = false

    /// Keyboard flow: rows set this on click so ↑↓/←→/Enter work immediately.
    @FocusState private var versesFocused: Bool
    /// Keyboard-driven scroll anchor (result id) — clicks/hover never scroll.
    @State private var scrollTarget: UUID?

    var body: some View {
        VStack(spacing: 0) {
            if let chapter = libraryManager.selectedChapter {
                chapterVersesView(chapter: chapter)
            } else {
                VStack {
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 48))
                        .foregroundStyle(.secondary)
                    Text(String(localized: "Select a book and chapter to view verses", comment: "Placeholder"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: Chapter stepping (‹ › buttons + ←→ keys)

    private func neighborChapter(_ delta: Int) -> BibleChapter? {
        guard let book = libraryManager.selectedBook,
              let current = libraryManager.selectedChapter else { return nil }
        let chapters = book.sortedChapters
        guard let idx = chapters.firstIndex(where: { $0.id == current.id }) else { return nil }
        let target = idx + delta
        guard chapters.indices.contains(target) else { return nil }
        return chapters[target]
    }

    private func stepChapter(_ delta: Int) {
        guard let chapter = neighborChapter(delta) else { return }
        libraryManager.selectChapter(chapter)
    }

    /// ←/→ step the LIVE passage while one is on the projector, as the
    /// panel's arrows do; otherwise they step chapters. A clicked verse focuses
    /// this list, and it used to take ←/→ for chapters even mid-reading, so the
    /// live passage stopped following the keys.
    private func arrow(_ delta: Int) -> KeyPress.Result {
        let pm = presentationManager
        if pm.liveContent.isLive, pm.liveContent.contentType == .bible, pm.bibleLiveAnchor != nil {
            _ = pm.stepBibleAnchor(direction: delta, context: modelContext)
        } else {
            stepChapter(delta)
        }
        return .handled
    }

    // MARK: Keyboard selection

    private func moveVerseSelection(_ delta: Int) -> KeyPress.Result {
        let verses = libraryManager.cachedSortedVerses
        guard !verses.isEmpty else { return .ignored }
        let anchorID = libraryManager.selectedVerses.last?.id
        let idx = verses.firstIndex(where: { $0.id == anchorID }) ?? -1
        let next = min(max(idx + delta, 0), verses.count - 1)
        libraryManager.selectVerse(verses[next])
        scrollTarget = verses[next].id
        return .handled
    }

    /// Enter — present the current selection (single verse rich, range joined).
    private func presentSelection() {
        let selection = libraryManager.selectedVerses
        guard !selection.isEmpty else { return }
        if selection.count == 1, let verse = selection.first {
            projectBibleVerse(verse, libraryManager: libraryManager,
                              presentationManager: presentationManager)
            return
        }
        let mv = presentationManager.bibleMultiVerse
        let numbers = selection.map(\.verseNumber).sorted()
        presentationManager.showBibleVerse(
            text: libraryManager.formattedSelectedVersesText(
                layout: mv.layout, showPrefix: mv.showNumbers,
                customEnabled: mv.customEnabled, customTemplate: mv.customText),
            reference: libraryManager.selectedVersesReference,
            translationName: libraryManager.selectedBibleModule?.abbreviation ?? "",
            runs: libraryManager.selectedVersesRuns,
            // The same sources the panel's Show sends. Return in this list sent
            // none, so a theme's heading, footnote and cross-reference boxes
            // were filled or empty depending on where the keyboard focus was.
            footnote: libraryManager.selectedVersesFootnotes,
            crossReference: libraryManager.selectedVersesCrossRefs,
            heading: libraryManager.selectedVersesHeading,
            gloss: libraryManager.selectedVersesGloss,
            strongs: libraryManager.selectedVersesStrongs,
            bookNumber: libraryManager.selectedBook?.bookNumber ?? 0,
            bookName: libraryManager.selectedBook?.name ?? "",
            chapter: libraryManager.selectedChapter?.chapterNumber ?? 0,
            verseStart: numbers.first ?? 0, verseEnd: numbers.last ?? 0,
            translation: libraryManager.selectedBibleModule?.abbreviation ?? "",
            moduleID: libraryManager.selectedBibleModule?.id)
    }

    // MARK: Header pieces

    private func contentToggle(_ icon: String, _ help: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11))
                .frame(width: 24, height: 20)
                .background(
                    isOn.wrappedValue ? appAccent.opacity(0.16) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .foregroundStyle(isOn.wrappedValue ? appAccent : Color.secondary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private func headingRow(_ h: BibleHeading) -> some View {
        Text(h.text)
            .font(h.level <= 1 ? .headline : .subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            .listRowSeparator(.hidden)
    }

    private func chapterVersesView(chapter: BibleChapter) -> some View {
        VStack(spacing: 0) {
            // Header: ‹ › chapter stepper · title · content toggles · count.
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    Button { stepChapter(-1) } label: { Image(systemName: "chevron.left") }
                        .disabled(neighborChapter(-1) == nil)
                        .help(String(localized: "Capitolul anterior (←)", comment: "Tooltip"))
                    Button { stepChapter(+1) } label: { Image(systemName: "chevron.right") }
                        .disabled(neighborChapter(+1) == nil)
                        .help(String(localized: "Capitolul următor (→)", comment: "Tooltip"))
                }
                .buttonStyle(.borderless)
                .controlSize(.small)

                if let book = libraryManager.selectedBook {
                    Text("\(book.displayName) \(chapter.chapterNumber)")
                        .font(.headline)
                        .lineLimit(1)
                }
                Spacer()
                HStack(spacing: 2) {
                    contentToggle("text.alignleft", String(localized: "Titluri de secțiune", comment: "Toggle tooltip"), isOn: $showHeadings)
                    contentToggle("note.text", String(localized: "Note de subsol", comment: "Toggle tooltip"), isOn: $showFootnotes)
                    contentToggle("link", String(localized: "Referințe încrucișate", comment: "Toggle tooltip"), isOn: $showCrossRefs)
                    contentToggle("number", String(localized: "Numere Strong", comment: "Toggle tooltip"), isOn: $showStrong)
                }
                Text(String(localized: "\(chapter.verses.count) verses", comment: "Verse count"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 6)

            Divider()

            // Verses list — section headings (pericopes) interleaved before
            // the verse they precede when the Titluri toggle is on.
            // The manager's cached order for the open chapter (this IS that
            // chapter). `chapter.sortedVerses` sorted the relationship again on
            // every render, and a verse click re-renders the panel.
            let verses = libraryManager.cachedSortedVerses
            let allHeadings = showHeadings ? chapter.headings : []
            // A heading attaches to the FIRST verse whose number is ≥ its
            // beforeVerse (robust to versification gaps) — mapped once here,
            // not filtered per row.
            let headingsByVerse: [UUID: [BibleHeading]] = {
                guard !allHeadings.isEmpty else { return [:] }
                var map: [UUID: [BibleHeading]] = [:]
                for h in allHeadings.sorted(by: { $0.beforeVerse < $1.beforeVerse }) {
                    guard let v = verses.first(where: { $0.verseNumber >= h.beforeVerse }) else { continue }
                    map[v.id, default: []].append(h)
                }
                return map
            }()
            ScrollViewReader { proxy in
                List {
                    ForEach(verses, id: \.id) { verse in
                        if let attached = headingsByVerse[verse.id] {
                            ForEach(Array(attached.enumerated()), id: \.offset) { _, h in
                                headingRow(h)
                            }
                        }
                        BibleVerseRow(verse: verse, onSelect: { versesFocused = true },
                                      onPresentSelection: { presentSelection() })
                            .id(verse.id)
                    }
                    // Headings positioned past the last verse.
                    if showHeadings, let last = verses.last {
                        ForEach(Array(allHeadings.filter { $0.beforeVerse > last.verseNumber }.enumerated()), id: \.offset) { _, h in
                            headingRow(h)
                        }
                    }
                }
                .listStyle(.plain)
                .onChange(of: scrollTarget) { _, target in
                    if let target { proxy.scrollTo(target, anchor: nil) }
                }
                // Follow a selection made from OUTSIDE this list — ⌘K, the
                // schedule, history, a slide token. Those all set the selection
                // and nothing scrolled to it, so the verse was highlighted
                // somewhere off screen and had to be hunted for by hand.
                //
                // `.center` rather than the arrow keys' free anchor: arriving
                // from a search there is no reading position to preserve, and a
                // hit pinned to the top edge reads as if the chapter starts
                // there. Deferred a turn so the row exists when the chapter
                // changed in the same breath as the verse.
                .onChange(of: libraryManager.selectedVerses.first?.id) { _, id in
                    guard let id, versesFocused == false else { return }
                    DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
                }
            }
            // Keyboard flow (click a verse to arm it): ↑↓ move the selection,
            // ←→ step chapters, Enter presents. The ⌘K overlay owns the keys
            // while open (its TextField has focus), so no clash.
            .focusable()
            .focused($versesFocused)
            .focusEffectDisabled()
            .onKeyPress(.upArrow) { moveVerseSelection(-1) }
            .onKeyPress(.downArrow) { moveVerseSelection(+1) }
            .onKeyPress(.leftArrow) { arrow(-1) }
            .onKeyPress(.rightArrow) { arrow(+1) }
            .onKeyPress(.return) { presentSelection(); return .handled }
        }
    }
}

// MARK: - Decoded runs cache

/// `BibleVerse.runs` JSON-decodes on EVERY access — far too heavy to run per
/// list-row render (a selection change re-renders every row in the chapter).
/// Decode once per verse per session; re-imports mint new verse UUIDs, so
/// entries can't go stale.
@MainActor
final class VerseRunsCache {
    static let shared = VerseRunsCache()
    private var cache: [UUID: [VerseRun]] = [:]

    func runs(for verse: BibleVerse) -> [VerseRun] {
        if let hit = cache[verse.id] { return hit }
        if cache.count > 4096 { cache.removeAll(keepingCapacity: true) }
        let decoded = verse.runs
        cache[verse.id] = decoded
        return decoded
    }
}

// MARK: - Bible Verse Row
struct BibleVerseRow: View {
    let verse: BibleVerse
    /// Fired on single click — the content panel uses it to arm keyboard flow.
    var onSelect: () -> Void = {}
    /// Presents the whole current selection (the panel's own present path).
    var onPresentSelection: () -> Void = {}

    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager

    @AppStorage("bibleShowFootnotes") private var showFootnotes: Bool = false
    @AppStorage("bibleShowCrossRefs") private var showCrossRefs: Bool = false
    @AppStorage("bibleShowStrong") private var showStrong: Bool = false

    private var isSelected: Bool {
        libraryManager.selectedVerseIDs.contains(verse.id)
    }

    /// Verse text with words-of-Christ colored (red-letter) — only when the runs
    /// reconstruct the text exactly, otherwise plain.
    private var verseText: Text {
        let runs = VerseRunsCache.shared.runs(for: verse)
        guard !runs.isEmpty, runs.contains(where: { $0.kind == "woc" }) else {
            return Text(verse.text)
        }
        return runs.reduce(Text("")) { acc, run in
            acc + (run.kind == "woc"
                ? Text(run.text).foregroundColor(presentationManager.wocColor)
                : Text(run.text))
        }
    }

    private var strongList: String {
        VerseRunsCache.shared.runs(for: verse).compactMap { $0.strong }.joined(separator: " ")
    }

    /// Best-effort jump to a cross-reference like "Ioan 3:16" / "1 In 4:9".
    private func jump(to ref: String) {
        guard let module = libraryManager.selectedBibleModule else { return }
        // OSIS ("Rom.8.28") and numeric ("45.8.28") targets, as OSIS and
        // MySword files store them. Only "Name C:V" was read, so those chips
        // did nothing.
        let dotted = ref.split(separator: " ").first.map { $0.split(separator: ".") } ?? []
        if dotted.count >= 2, !ref.contains(":"), let chap = Int(dotted[1]) {
            let canon = Int(dotted[0]) ?? OSISCanon.number(of: String(dotted[0]))
            if let canon, let book = module.books.first(where: { $0.canonOrder == canon }),
               let chapter = book.sortedChapters.first(where: { $0.chapterNumber == chap }) {
                libraryManager.selectBook(book)
                libraryManager.selectChapter(chapter)
                if dotted.count > 2, let number = Int(dotted[2].prefix(while: { $0.isNumber })),
                   let verse = chapter.sortedVerses.first(where: { $0.verseNumber == number }) {
                    libraryManager.selectVerse(verse)
                }
                return
            }
        }
        let segs = ref.split(separator: ":", maxSplits: 1)
        let left = segs.first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        let tokens = left.split(separator: " ")
        guard tokens.count >= 2, let chap = Int(tokens.last!) else { return }
        let name = tokens.dropLast().joined(separator: " ")
        let verseNum = segs.count > 1 ? Int(segs[1].prefix(while: { $0.isNumber })) : nil
        let lname = name.lowercased()
        var book: BibleBook?
        // Deuterocanon refs arrive as "Book 67 3:16" (no abbrev) → match by number.
        if lname.hasPrefix("book "), let num = Int(name.dropFirst(5).trimmingCharacters(in: .whitespaces)) {
            book = module.books.first { $0.bookNumber == num }
        }
        if book == nil {
            // In book order, exact matches first, then the book the name means
            // in any language; a bare prefix over the unordered relationship
            // could open Filimon for „Fil".
            let ordered = module.books.sorted { $0.bookNumber < $1.bookNumber }
            book = ordered.first { $0.abbreviation.lowercased() == lname || $0.name.lowercased() == lname }
                ?? BibleBookLocalization.canonicalNumber(forName: name).flatMap { n in
                    ordered.first { $0.canonicalNumber == n }
                }
                ?? ordered.first { $0.name.lowercased().hasPrefix(lname) }
        }
        guard let book, let chapter = book.sortedChapters.first(where: { $0.chapterNumber == chap }) else { return }
        libraryManager.selectBook(book)
        libraryManager.selectChapter(chapter)
        if let vn = verseNum, let v = chapter.sortedVerses.first(where: { $0.verseNumber == vn }) {
            libraryManager.selectVerse(v)
        }
    }

    /// Projects this verse live with all its rich casete sources populated.
    private func projectVerse() {
        projectBibleVerse(verse, libraryManager: libraryManager,
                          presentationManager: presentationManager)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(verse.verseNumber)")
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(appAccent)
                .frame(width: 28, alignment: .trailing)

            VStack(alignment: .leading, spacing: 5) {
                verseText
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if showStrong, !strongList.isEmpty {
                    Text(strongList)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
                if showFootnotes {
                    ForEach(Array(verse.footnotes.enumerated()), id: \.offset) { _, fn in
                        Label(fn.marker.isEmpty ? fn.text : "\(fn.marker) \(fn.text)", systemImage: "note.text")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .labelStyle(.titleAndIcon)
                    }
                }
                if showCrossRefs, !verse.crossReferences.isEmpty {
                    let targets = verse.crossReferences.flatMap { $0.targets }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Image(systemName: "link").font(.caption2).foregroundStyle(.secondary)
                            ForEach(Array(targets.enumerated()), id: \.offset) { _, ref in
                                Button { jump(to: ref) } label: {
                                    Text(ref)
                                        .font(.caption2)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(appAccent.opacity(0.12), in: Capsule())
                                        .foregroundStyle(appAccent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            isSelected ? appHighlight.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
        .contentShape(Rectangle())
        // simultaneousGesture, NOT a second onTapGesture: stacked single+double
        // tap gestures make AppKit wait the double-click interval before
        // delivering the single click — selection felt laggy. This way the
        // single tap selects INSTANTLY; a double-click selects then projects.
        .gesture(TapGesture(count: 2).onEnded {
            projectVerse()   // double-click sends to presentation
        })
        .simultaneousGesture(TapGesture().onEnded {
            if NSEvent.modifierFlags.contains(.command) {
                libraryManager.toggleVerseSelection(verse)
            } else {
                libraryManager.selectVerse(verse)
            }
            onSelect()
        })
        .contextMenu {
            Button(String(localized: "Show on Screen", comment: "Context menu")) {
                // The whole selection when this row is part of it, as "Add to
                // session" in the same menu does; it showed this verse alone.
                if libraryManager.selectedVerses.count > 1,
                   libraryManager.selectedVerses.contains(where: { $0.id == verse.id }) {
                    onPresentSelection()
                } else {
                    projectVerse()
                }
            }
            AddToSessionMenu(draft: sessionDraft)
            Divider()
            Button(String(localized: "Copy Text", comment: "Context menu")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(verse.text, forType: .string)
            }
            Button(String(localized: "Copy Reference", comment: "Context menu")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(verse.fullReference, forType: .string)
            }
        }
    }

    /// Session draft for this row: the WHOLE current selection when the row is
    /// part of it (multi-verse range), else just this verse.
    private func sessionDraft() -> SessionItemDraft? {
        guard let module = libraryManager.selectedBibleModule,
              let book = libraryManager.selectedBook,
              let chapter = libraryManager.selectedChapter else { return nil }
        let selection = libraryManager.selectedVerses
        let inSelection = selection.contains { $0.id == verse.id }
        let verses = (inSelection && !selection.isEmpty) ? selection : [verse]
        let numbers = verses.map(\.verseNumber).sorted()
        guard let first = numbers.first, let last = numbers.last else { return nil }
        let range = first == last ? "\(first)" : "\(first)-\(last)"
        // Saved into the session and projected from it — translation's language.
        let reference = "\(book.presentationName) \(chapter.chapterNumber):\(range)"
        let text = verses.sorted { $0.verseNumber < $1.verseNumber }.map(\.text).joined(separator: " ")
        return .bible(translation: module.abbreviation, bookNumber: book.bookNumber,
                      bookName: book.name, chapter: chapter.chapterNumber,
                      verseStart: first, verseEnd: last,
                      displayReference: reference, snapshotText: text, moduleID: module.id)
    }
}
