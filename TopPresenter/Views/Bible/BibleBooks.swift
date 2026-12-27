//
//  BibleBooks.swift
//  TopPresenter
//
//  The books of the open translation with the chapters of the open one, and a
//  field that takes a whole reference: "luke 2 8-14".
//

import SwiftData
import SwiftUI

private struct Testament: Identifiable {
    /// 0 the Old, 1 the New, 2 the books outside both.
    let id: Int
    let books: [BibleBook]

    var title: String {
        switch id {
        case 0: String(localized: "Old", comment: "Testament, short")
        case 1: String(localized: "New", comment: "Testament, short")
        default: String(localized: "Others", comment: "Books outside the two testaments, short")
        }
    }

    var fullTitle: String {
        switch id {
        case 0: String(localized: "Old Testament", comment: "Section header")
        case 1: String(localized: "New Testament", comment: "Section header")
        default: String(localized: "Deuterocanonical / Apocrypha", comment: "Section header")
        }
    }

    static func number(of book: BibleBook) -> Int { book.canonOrder <= 39 ? 0 : book.canonOrder <= 66 ? 1 : 2 }

    static func all(of module: BibleModule?) -> [Testament] {
        let parts = Dictionary(grouping: module?.books ?? [], by: number)
        return parts.keys.sorted().map { Testament(id: $0, books: parts[$0, default: []].sorted { $0.bookNumber < $1.bookNumber }) }
    }
}

private extension BibleBook {
    var category: BibleBookCategory { .from(bookNumber: canonOrder) }
    /// With the name in the translation, which is what the output shows.
    var fullName: String { displayName == name ? name : "\(displayName) · \(name)" }
}

struct BibleBooks: View {
    /// A reference that was typed.
    let choose: (VerseNumbers?, BibleChapter) -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var context
    @AppStorage("bibleViewMode") private var mode = "grid"
    @AppStorage("bibleBooksAbbreviated") private var isAbbreviated = true
    @State private var typed = ""
    @State private var testament = 1

    var body: some View {
        let parts = Testament.all(of: library.selectedBibleModule), reference = reference
        let filter = searchFold(typed.trimmingCharacters(in: .whitespaces))
        ListColumn {
            HStack(spacing: 6) {
                FilterField(text: $typed, prompt: String(localized: "Book, chapter, verse", comment: "Field — a place in the Bible"), systemImage: "arrow.turn.down.right", submit: open)
                ListOrGrid(mode: $mode) { if mode == "grid" { Toggle(String(localized: "Nume prescurtate", comment: "Setting label"), isOn: $isAbbreviated) } }
            }
            if filter.isEmpty, parts.count > 1 {
                Picker(String(localized: "Testament", comment: "Picker"), selection: $testament) {
                    ForEach(parts) { Text($0.title).tag($0.id).help($0.fullTitle) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
        } rows: {
            if filter.isEmpty {
                books(parts.first { $0.id == testament }?.books ?? parts.first?.books ?? [])
            } else if let reference {
                // Return opens it; so does a click.
                found(reference)
            } else {
                let names = parts.flatMap(\.books).filter { searchFold("\($0.displayName) \($0.name) \($0.displayAbbreviation)").contains(filter) }
                if names.isEmpty { NothingFound { typed = "" } } else { books(names) }
            }
        }
        .onChange(of: library.selectedBook?.id, initial: true) { if let book = library.selectedBook { testament = Testament.number(of: book) } }
    }

    // MARK: - The field

    /// With a chapter; a name alone filters the books.
    private var reference: BibleReferenceMatch? {
        guard typed.contains(where: \.isNumber), let module = library.selectedBibleModule else { return nil }
        let books = BibleNavigator.shared.bookEntries(moduleID: module.id, in: context)
        guard let match = BibleReferenceParser.parse(typed, books: books), !match.isBookOnly else { return nil }
        return match
    }

    private func open() {
        if let reference { return open(reference) }
        let filter = searchFold(typed.trimmingCharacters(in: .whitespaces))
        guard !filter.isEmpty, let module = library.selectedBibleModule else { return }
        let books = BibleNavigator.shared.bookEntries(moduleID: module.id, in: context)
        guard let match = BibleReferenceParser.parse(typed, books: books) else { return }
        open(match)
    }

    private func open(_ match: BibleReferenceMatch) {
        guard let book = library.selectedBibleModule?.books.first(where: { $0.bookNumber == match.bookNumber }),
              let chapter = book.sortedChapters.first(where: { $0.chapterNumber == match.chapter }) else { return }
        choose(match.verses, chapter)
        typed = ""
        // The next key is for the slides.
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    private func found(_ match: BibleReferenceMatch) -> some View {
        // As in the list: a file may have its names in another language than its text.
        let name = library.selectedBibleModule?.books.first { $0.bookNumber == match.bookNumber }?.displayName ?? match.bookDisplayName
        return VStack(spacing: 0) {
            Button { open(match) } label: {
                ListRow(systemImage: "book", title: match.label(book: name),
                        detail: match.verses == nil ? String(localized: "Open the chapter", comment: "Row under the field of the Bible") : String(localized: "Make it next", comment: "Menu — the first slide of an item"), isOpen: true)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            Spacer(minLength: 0)
        }
    }

    // MARK: - The books

    @ViewBuilder private func books(_ books: [BibleBook]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                if mode == "grid" { BookGrid(books: books, edition: library.bibleRevision, isAbbreviated: isAbbreviated, open: open) } else { BookList(books: books, edition: library.bibleRevision, open: open) }
            }
            .onChange(of: library.selectedBook?.id, initial: true) { _, book in
                // In the next turn: the other testament has to be there first.
                if let book { DispatchQueue.main.async { scroll.scrollTo(book) } }
            }
        }
    }

    /// The open book again keeps its chapter; another opens at its first.
    private func open(_ book: BibleBook) {
        guard library.selectedBook?.id != book.id else { return }
        library.selectBook(book)
        if let first = book.sortedChapters.first { library.selectChapter(first) }
        typed = ""
    }
}

/// Whole names, one under the other; the chapters under the open one.
private struct BookList: View {
    let books: [BibleBook]
    /// Another one: their names were written again. They are the same objects.
    let edition: Int
    let open: (BibleBook) -> Void
    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var context
    @AppStorage("showBookCategoryColors") private var showsColors = true
    @AppStorage("showBookCategoryLabels") private var showsLabels = true
    @State private var hovered: UUID?

    var body: some View {
        // Counted once per translation, not by loading the chapters per row.
        let counts = library.selectedBibleModule.map { BibleNavigator.shared.chapterCounts(moduleID: $0.id, in: context) } ?? [:]
        LazyVStack(spacing: 1) {
            ForEach(Array(books.enumerated()), id: \.element.id) { place, book in
                let isOpen = library.selectedBook?.id == book.id
                VStack(spacing: 4) {
                    if showsLabels, place == 0 || books[place - 1].category != book.category { heading(book.category, isFirst: place == 0) }
                    Button { open(book) } label: { row(book, chapters: counts[book.bookNumber] ?? 0, isOpen: isOpen) }
                        .buttonStyle(.plain)
                        .help(book.fullName)
                        .accessibilityAddTraits(isOpen ? .isSelected : [])
                    if isOpen { ChapterGrid(book: book).padding(.bottom, 8) }
                }
                .id(book.id)
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 12)
    }

    /// Once over the books of a kind, with its colour: on each row the colour
    /// was a dot that nothing explained.
    private func heading(_ category: BibleBookCategory, isFirst: Bool) -> some View {
        HStack(spacing: 6) {
            if showsColors { Circle().fill(category.color).frame(width: 6, height: 6) }
            Text(category.localizedName).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 10).padding(.top, isFirst ? 2 : 12).padding(.bottom, 1)
        .accessibilityAddTraits(.isHeader)
    }

    /// The first of these that fits: a name is given up for its abbreviation
    /// only where it would have been cut off.
    private func row(_ book: BibleBook, chapters: Int, isOpen: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            row(book, chapters, book.displayName, isOpen)
            row(book, chapters, book.displayAbbreviation, isOpen)
        }
        .frame(height: 28)
        .background(hovered == book.id && !isOpen ? Palette.hover : .clear, in: .rect(cornerRadius: Corner.control, style: .continuous))
        .contentShape(.rect)
        .onHover { hovered = $0 ? book.id : hovered == book.id ? nil : hovered }
    }

    private func row(_ book: BibleBook, _ chapters: Int, _ name: String, _ isOpen: Bool) -> some View {
        HStack(spacing: 9) {
            if showsColors, !showsLabels { Circle().fill(book.category.color).frame(width: 7, height: 7) }
            Text(name).font(.system(size: 13, weight: isOpen ? .semibold : .regular))
            Spacer(minLength: 6)
            Text(verbatim: "\(chapters)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.secondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
    }
}

/// The books beside each other; with abbreviations, a whole testament without
/// scrolling.
private struct BookGrid: View {
    let books: [BibleBook]
    let edition: Int
    let isAbbreviated: Bool
    let open: (BibleBook) -> Void
    @Environment(LibraryManager.self) private var library
    @AppStorage("showBookCategoryColors") private var showsColors = true
    @AppStorage("bibleBooksLargeText") private var wantsLarge = false

    var body: some View {
        // Offered for the short names only: a whole one would not fit.
        let isLarge = wantsLarge && isAbbreviated
        VStack(spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: isAbbreviated ? (isLarge ? 66 : 50) : (isLarge ? 124 : 96)), spacing: 5)], spacing: 5) {
                ForEach(books) { book in
                    NumberCell(isOpen: library.selectedBook?.id == book.id, tint: showsColors ? book.category.color.opacity(0.24) : nil) { open(book) } label: {
                        Text(isAbbreviated ? book.displayAbbreviation : book.displayName)
                            .font(.system(size: isLarge ? 16 : 12, weight: isAbbreviated ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.75)
                            .padding(.horizontal, 5)
                            .frame(maxWidth: .infinity, minHeight: isLarge ? 38 : 28)
                    }
                    .help(book.fullName)
                    .id(book.id)
                }
            }
            if let book = library.selectedBook, books.contains(where: { $0.id == book.id }) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(book.displayName).font(.system(size: 13, weight: .semibold))
                    ChapterGrid(book: book)
                }
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 12)
    }
}

private struct ChapterGrid: View {
    let book: BibleBook
    @Environment(LibraryManager.self) private var library

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 32), spacing: 5)], spacing: 5) {
            ForEach(book.sortedChapters) { chapter in
                NumberCell(isOpen: library.selectedChapter?.id == chapter.id) { library.selectChapter(chapter) } label: {
                    Text(verbatim: "\(chapter.chapterNumber)").font(.system(size: 13, weight: .medium).monospacedDigit()).frame(maxWidth: .infinity, minHeight: 28)
                }
            }
        }
    }
}

/// A chapter, or a book by its abbreviation.
private struct NumberCell<Label: View>: View {
    let isOpen: Bool
    var tint: Color?
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Corner.control, style: .continuous)
        Button(action: action) {
            label()
                .foregroundStyle(isOpen ? AnyShapeStyle(Palette.onInk) : AnyShapeStyle(.primary))
                .background(isOpen ? AnyShapeStyle(Palette.ink) : AnyShapeStyle(tint ?? Color.primary.opacity(0.055)), in: shape)
                .overlay { shape.fill(.primary.opacity(isHovered && !isOpen ? 0.07 : 0)) }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isOpen ? .isSelected : [])
    }
}
