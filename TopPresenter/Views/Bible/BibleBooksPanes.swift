//
//  BibleBooksPanes.swift
//  TopPresenter
//
//  Books and chapters of the selected translation.
//

import SwiftData
import SwiftUI

/// The books of a translation by testament, in its own order. By the place in
/// the canon and not by the number in the file, so the deuterocanonical books
/// have a part of their own.
private struct Testament: Identifiable {
    let id: Int
    let books: [BibleBook]

    var title: String {
        switch id {
        case 0: String(localized: "Old Testament", comment: "Section header")
        case 1: String(localized: "New Testament", comment: "Section header")
        default: String(localized: "Deuterocanonical / Apocrypha", comment: "Section header")
        }
    }

    static func all(of module: BibleModule?) -> [Testament] {
        let parts = Dictionary(grouping: module?.books ?? []) { $0.canonOrder <= 39 ? 0 : ($0.canonOrder <= 66 ? 1 : 2) }
        return parts.keys.sorted().map { Testament(id: $0, books: parts[$0, default: []].sorted { $0.bookNumber < $1.bookNumber }) }
    }
}

private extension BibleBook {
    var category: BibleBookCategory { .from(bookNumber: canonOrder) }
    /// With the name in the translation, which is what the output shows.
    var fullName: String { displayName == name ? name : "\(displayName) · \(name)" }
}

private extension LibraryManager {
    /// The open book again keeps its chapter; another opens at its first.
    func open(_ book: BibleBook) {
        guard selectedBook?.id != book.id else { return }
        selectBook(book)
        if let first = book.sortedChapters.first { selectChapter(first) }
    }
}

struct BibleBooksGrid: View {
    @Environment(LibraryManager.self) private var libraryManager
    @AppStorage("showBookCategoryColors") private var showsColors = true
    @AppStorage("bibleBooksAbbreviated") private var isAbbreviated = false
    @AppStorage("bibleBooksLargeText") private var wantsLarge = false

    /// Only with abbreviations: whole names this large were mostly cut off.
    private var isLarge: Bool { isAbbreviated && wantsLarge }
    private var cellWidth: CGFloat { isAbbreviated ? (isLarge ? 70 : 58) : 88 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Testament.all(of: libraryManager.selectedBibleModule)) { part in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(part.title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 2)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cellWidth), spacing: 4)], spacing: 4) { ForEach(part.books, content: cell) }
                    }
                }
            }
            .padding(8)
        }
    }

    private func cell(_ book: BibleBook) -> some View {
        NumberCell(isSelected: libraryManager.selectedBook?.id == book.id, tint: showsColors ? book.category.color.opacity(0.26) : nil) {
            libraryManager.open(book)
        } label: {
            Text(isAbbreviated ? book.displayAbbreviation : book.displayName)
                .font(isLarge ? .title3.weight(.semibold) : .caption.weight(isAbbreviated ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, minHeight: isLarge ? 38 : 26)
        }
        .help(book.fullName)
    }
}

/// A book or a chapter to click on: filled when it is the open one.
private struct NumberCell<Label: View>: View {
    let isSelected: Bool
    var tint: Color?
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isPointed = false

    var body: some View {
        Button(action: action) {
            label()
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(isSelected ? AnyShapeStyle(appHighlight) : tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.quaternary.opacity(0.5)),
                            in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(.primary.opacity(isPointed && !isSelected ? 0.07 : 0)) }
        }
        .buttonStyle(.plain)
        .onHover { isPointed = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct BibleBooksList: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(\.modelContext) private var modelContext
    @AppStorage("showBookCategoryColors") private var showsColors = true
    @AppStorage("showBookCategoryLabels") private var showsLabels = true

    var body: some View {
        let parts = Testament.all(of: libraryManager.selectedBibleModule)
        // Counted once per translation, not by loading the chapters per row.
        let counts = libraryManager.selectedBibleModule.map { BibleNavigator.shared.chapterCounts(moduleID: $0.id, in: modelContext) } ?? [:]
        List(selection: Binding(get: { libraryManager.selectedBook?.id }, set: { id in
            if let book = parts.lazy.flatMap(\.books).first(where: { $0.id == id }) { libraryManager.open(book) }
        })) {
            ForEach(parts) { part in
                Section(part.title) { ForEach(part.books) { row($0, chapters: counts[$0.bookNumber] ?? 0) } }
            }
        }
        .listStyle(.sidebar)
    }

    /// The first of these that fits: a name is given up for its abbreviation
    /// only where it would have been cut off.
    private func row(_ book: BibleBook, chapters: Int) -> some View {
        ViewThatFits(in: .horizontal) {
            row(book, chapters, book.displayName, isLabelled: true)
            row(book, chapters, book.displayName, isLabelled: false)
            row(book, chapters, book.displayAbbreviation, isLabelled: false)
        }
        .help(book.fullName)
    }

    private func row(_ book: BibleBook, _ chapters: Int, _ name: String, isLabelled: Bool) -> some View {
        HStack(spacing: 8) {
            if showsColors { Circle().fill(book.category.color).frame(width: 9, height: 9) }
            Text(name)
            Spacer(minLength: 6)
            if showsColors, showsLabels, isLabelled { Badge(book.category.localizedName, tint: book.category.darkColor) }
            Text("\(chapters)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}

struct BibleChaptersPanel: View {
    /// So many columns, or as many as fit.
    var columns: Int?
    @Environment(LibraryManager.self) private var libraryManager

    var body: some View {
        VStack(spacing: 0) {
            if let book = libraryManager.selectedBook {
                let chapters = book.sortedChapters
                // The count stays on one line; the name gives way.
                ViewThatFits(in: .horizontal) {
                    header(book.displayName, String(localized: "\(chapters.count) capitole", comment: "Chapter count"))
                    header(book.displayAbbreviation, String(localized: "\(chapters.count) capitole", comment: "Chapter count"))
                    header(book.displayAbbreviation, "\(chapters.count)")
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                Divider()
                ScrollView {
                    LazyVGrid(columns: columns.map { Array(repeating: GridItem(.flexible(), spacing: 4), count: $0) }
                              ?? [GridItem(.adaptive(minimum: 36), spacing: 4)], spacing: 4) {
                        ForEach(chapters) { chapter in
                            NumberCell(isSelected: libraryManager.selectedChapter?.id == chapter.id) {
                                libraryManager.selectChapter(chapter)
                            } label: {
                                Text("\(chapter.chapterNumber)").font(.callout.weight(.medium).monospacedDigit())
                                    .frame(maxWidth: .infinity, minHeight: 28)
                            }
                        }
                    }
                    .padding(8)
                }
            } else {
                Text(String(localized: "Select a book", comment: "Placeholder"))
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func header(_ name: String, _ count: String) -> some View {
        HStack(spacing: 6) {
            Text(name).fontWeight(.semibold)
            Spacer(minLength: 6)
            Text(count).monospacedDigit()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}
