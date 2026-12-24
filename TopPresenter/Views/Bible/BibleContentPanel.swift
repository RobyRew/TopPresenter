//
//  BibleContentPanel.swift
//  TopPresenter
//
//  The verses of the open chapter.
//

import SwiftData
import SwiftUI

/// What is shown with the text of a verse.
enum BibleApparatus {
    static let headings = "bibleShowHeadings", footnotes = "bibleShowFootnotes", crossReferences = "bibleShowCrossRefs", strong = "bibleShowStrong"
}

struct BibleContentPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(\.modelContext) private var modelContext
    @AppStorage(BibleApparatus.headings) private var showsHeadings = true
    @AppStorage(BibleApparatus.footnotes) private var showsFootnotes = false
    @AppStorage(BibleApparatus.crossReferences) private var showsCrossReferences = false
    @AppStorage(BibleApparatus.strong) private var showsStrong = false

    /// Set by a click on a verse, so the arrows and Return go here.
    @FocusState private var isReading: Bool
    /// The verse the arrows moved to; a click does not scroll.
    @State private var scrollTarget: UUID?
    /// The first selected verse after a click or an arrow key in this list.
    @State private var chosenHere: UUID?

    var body: some View {
        if let chapter = libraryManager.selectedChapter {
            VStack(spacing: 0) {
                header(chapter)
                Divider()
                verses(chapter)
            }
        } else {
            ContentUnavailableView(String(localized: "Select a book and chapter to view verses", comment: "Placeholder"), systemImage: "text.book.closed")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Header

    private func header(_ chapter: BibleChapter) -> some View {
        HStack(spacing: 8) {
            ControlGroup {
                Button(String(localized: "Capitolul anterior (←)", comment: "Tooltip"), systemImage: "chevron.left") { step(-1) }
                    .disabled(neighbour(-1) == nil)
                    .help(String(localized: "Capitolul anterior (←)", comment: "Tooltip"))
                Button(String(localized: "Capitolul următor (→)", comment: "Tooltip"), systemImage: "chevron.right") { step(1) }
                    .disabled(neighbour(1) == nil)
                    .help(String(localized: "Capitolul următor (→)", comment: "Tooltip"))
            }
            .labelStyle(.iconOnly)
            .fixedSize()
            if let book = libraryManager.selectedBook {
                Text(verbatim: "\(book.displayName) \(chapter.chapterNumber)").font(.headline).lineLimit(1)
            }
            Text(String(localized: "\(libraryManager.cachedSortedVerses.count) verses", comment: "Verse count"))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
            Spacer(minLength: 4)
            HStack(spacing: 0) {
                shows("text.alignleft", String(localized: "Titluri de secțiune", comment: "Toggle tooltip"), $showsHeadings)
                shows("note.text", String(localized: "Note de subsol", comment: "Toggle tooltip"), $showsFootnotes)
                shows("link", String(localized: "Referințe încrucișate", comment: "Toggle tooltip"), $showsCrossReferences)
                shows("number", String(localized: "Numere Strong", comment: "Toggle tooltip"), $showsStrong)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .frame(height: 38)
    }

    private func shows(_ symbol: String, _ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, systemImage: symbol, isOn: isOn)
            .toggleStyle(.button).buttonStyle(.accessoryBar).labelStyle(.iconOnly).help(title)
    }

    // MARK: Verses

    private func verses(_ chapter: BibleChapter) -> some View {
        // Sorted once when the chapter opened: a click renders this again.
        let verses = libraryManager.cachedSortedVerses
        let headings = headings(of: chapter, over: verses)
        return ScrollViewReader { proxy in
            List {
                ForEach(verses, id: \.id) { verse in
                    ForEach(Array(headings[verse.id, default: []].enumerated()), id: \.offset) { heading($1) }
                    BibleVerseRow(verse: verse, onSelect: {
                        isReading = true
                        chosenHere = libraryManager.selectedVerses.first?.id
                    }).id(verse.id)
                }
                ForEach(Array(headings[nil, default: []].enumerated()), id: \.offset) { heading($1) }
            }
            .listStyle(.plain)
            .onChange(of: scrollTarget) { _, verse in if let verse { proxy.scrollTo(verse, anchor: nil) } }
            // A verse selected from elsewhere (⌘K, a cross reference, the
            // panel) is brought into view, in the middle: there is no place in
            // the reading to keep. Also one selected before the list was there.
            // A turn later, when its row is there: the chapter may have changed
            // with it.
            .onChange(of: libraryManager.selectedVerses.first?.id, initial: true) { _, verse in
                defer { chosenHere = nil }
                guard let verse, verse != chosenHere else { return }
                DispatchQueue.main.async { proxy.scrollTo(verse, anchor: .center) }
            }
        }
        .focusable()
        .focused($isReading)
        .focusEffectDisabled()
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in select(press.key == .upArrow ? -1 : 1, extending: press.modifiers.contains(.shift)) }
        .onKeyPress(.leftArrow) { arrow(-1) }
        .onKeyPress(.rightArrow) { arrow(1) }
        .onKeyPress(.return) {
            if let passage = libraryManager.selectedPassage { presentationManager.show(passage) }
            return .handled
        }
    }

    private func heading(_ heading: BibleHeading) -> some View {
        Text(heading.text)
            .font(heading.level <= 1 ? .headline : .subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            .listRowSeparator(.hidden)
    }

    /// Each before the first verse at or after its place (a translation can
    /// leave a number out); under nil the ones after the last verse.
    private func headings(of chapter: BibleChapter, over verses: [BibleVerse]) -> [UUID?: [BibleHeading]] {
        guard showsHeadings else { return [:] }
        return Dictionary(grouping: chapter.headings.sorted { $0.beforeVerse < $1.beforeVerse }) { heading in
            verses.first { $0.verseNumber >= heading.beforeVerse }?.id
        }
    }

    // MARK: Keys

    private func neighbour(_ direction: Int) -> BibleChapter? {
        guard let book = libraryManager.selectedBook, let open = libraryManager.selectedChapter else { return nil }
        let chapters = book.sortedChapters
        guard let index = chapters.firstIndex(where: { $0.id == open.id }), chapters.indices.contains(index + direction) else { return nil }
        return chapters[index + direction]
    }

    private func step(_ direction: Int) {
        if let chapter = neighbour(direction) { libraryManager.selectChapter(chapter) }
    }

    /// ← and → step the passage on the output while there is one, as in the
    /// panel; else the chapter.
    private func arrow(_ direction: Int) -> KeyPress.Result {
        let pm = presentationManager
        if pm.liveContent.isLive, pm.liveContent.contentType == .bible, pm.bibleLiveAnchor != nil {
            _ = pm.stepBible(by: direction, context: modelContext)
        } else {
            step(direction)
        }
        return .handled
    }

    private func select(_ delta: Int, extending: Bool) -> KeyPress.Result {
        guard let verse = libraryManager.moveVerseSelection(delta, extending: extending) else { return .ignored }
        chosenHere = libraryManager.selectedVerses.first?.id
        scrollTarget = verse.id
        return .handled
    }
}
