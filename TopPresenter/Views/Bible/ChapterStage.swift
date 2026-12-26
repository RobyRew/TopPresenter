//
//  ChapterStage.swift
//  TopPresenter
//
//  The open chapter as a text to read, with the slides drawn in it: which
//  verses stand together, which are on the screen and which come next.
//

import Combine
import SwiftData
import SwiftUI

/// What stands with the verses while reading.
enum BibleApparatus {
    static let headings = "bibleShowHeadings", footnotes = "bibleShowFootnotes", crossReferences = "bibleShowCrossRefs", strong = "bibleShowStrong"
}

struct ChapterStage: View {
    let click: (BibleVerse, NSEvent.ModifierFlags) -> Void
    /// A double click.
    let show: (BibleVerse) -> Void
    /// The marked verses, on one slide.
    let showMarked: () -> Void

    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @Environment(\.modelContext) private var context
    @Environment(\.stageInset) private var inset
    @Environment(\.isOpenedFile) private var isOpenedFile
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(VerseCut.blockKey) private var block = 1
    @AppStorage(BibleApparatus.headings) private var showsHeadings = true
    /// Bigger pictures on the other pages are bigger letters here.
    @AppStorage(SlideColumns.key) private var moreOrLess = 0
    /// The translation beside it; empty: none.
    @AppStorage("bibleComparedModule") private var compared = ""
    @State private var other = ComparedChapter()
    /// Goes up when the library changes: a translation that was deleted stayed
    /// beside the text.
    @State private var edition = 0

    var body: some View {
        let _ = library.bibleRevision
        if let book = library.selectedBook, let chapter = library.selectedChapter {
            Stage { header(book, chapter) } content: { width in text(of: chapter, width: width) }
                .onChange(of: ComparedChapter.Key(chapter: chapter.id, module: compared, edition: edition), initial: true) { _, key in other = ComparedChapter(key, of: chapter, in: context) }
                .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange).receive(on: DispatchQueue.main)) { _ in if !compared.isEmpty { edition += 1 } }
        } else {
            EmptyStage(title: String(localized: "Choose a book", comment: "Empty state title"),
                       text: String(localized: "Or type a place above the books, such as “john 3 16”.", comment: "Empty state message"), systemImage: "book")
                .background(Palette.stage)
        }
    }

    // MARK: - The header

    private func header(_ book: BibleBook, _ chapter: BibleChapter) -> some View {
        StageHeader(title: "\(book.displayName) \(chapter.chapterNumber)") {
            if isOpenedFile { Text(library.selectedBibleModule?.shortName ?? "").padding(.trailing, 6) } else { TranslationButton().padding(.leading, -9) }
            Text(String(localized: "\(library.cachedSortedVerses.count) verses", comment: "Verse count")).padding(.leading, 6)
            if library.selectedVerseIDs.count > 1, let marked = library.selectedPassage {
                FilterChip(title: BibleBookLocalization.localizedReference(marked.reference), systemImage: "xmark", isOn: true, action: clearMarks)
                    .help(String(localized: "Clear the marks", comment: "Tooltip — verses put together by hand"))
                    .padding(.leading, 6)
            }
        } actions: {
            if !isOpenedFile { CompareButton(compared: $compared, edition: edition) }
            Button(String(localized: "Previous chapter", comment: "Button"), systemImage: "chevron.left") { library.openChapter(-1) }
                .labelStyle(.iconOnly).disabled(!library.hasChapterBefore)
                .help(String(localized: "Previous chapter", comment: "Button") + " (⌥←)")
            Button(String(localized: "Next chapter", comment: "Button"), systemImage: "chevron.right") { library.openChapter(1) }
                .labelStyle(.iconOnly).disabled(!library.hasChapterAfter)
                .help(String(localized: "Next chapter", comment: "Button") + " (⌥→)")
            ApparatusMenu()
        } tile: {
            // What is marked in the text, else the whole chapter.
            AddToServiceButton(what(chapter)) { (library.selectedPassage ?? BiblePassage(module: book.module, book: book, chapter: chapter, verses: library.cachedSortedVerses)).flatMap { .bible($0) } }
        }
    }

    /// Beside a chapter with a verse marked in it "Add" did not say which of
    /// the two goes into the service.
    private func what(_ chapter: BibleChapter) -> String {
        guard let marked = library.selectedPassage else { return String(localized: "Add chapter \(chapter.chapterNumber)", comment: "Button — to a service") }
        let numbers = marked.numbers.text
        return marked.verses.count == 1 ? String(localized: "Add verse \(numbers)", comment: "Button — to a service") : String(localized: "Add verses \(numbers)", comment: "Button — to a service")
    }

    /// The slide made of them goes too; the screen stays as it is.
    private func clearMarks() {
        library.clearVerseSelection()
        if case .verses(let anchor)? = cues.chosen, anchor.numbers != nil { cues.choose(nil) }
    }

    // MARK: - The text

    /// Verses beside each other that belong together: on one slide, in one
    /// state.
    private struct Run: Identifiable, Equatable {
        let id: UUID
        /// Which of the slides of the chapter; nil: left out of one put together
        /// by hand.
        let slide: Int?
        let state: SlideState
        let isMarked: Bool
        var verses: Range<Int>
        /// Several verses on it: a line beside them says so.
        let isGroup: Bool
    }

    private func text(of chapter: BibleChapter, width: CGFloat) -> some View {
        // Sorted once when the chapter opened: a click renders this again.
        let verses = library.cachedSortedVerses
        let runs = runs(of: chapter, verses)
        let headings = headings(of: chapter, over: verses)
        let size = min(max(16 - CGFloat(moreOrLess) * 2, 12), 28)
        // Beside each other where both can be read, else one under the other.
        let isWide = width >= 640
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(runs) { run in
                        let first = verses[run.verses.lowerBound].id
                        // Over the frame: they are not on the slide.
                        VStack(alignment: .leading, spacing: 0) {
                            headingRows(headings[first])
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(verses[run.verses], id: \.id) { verse in
                                    if verse.id != first { headingRows(headings[verse.id]) }
                                    VerseRow(verse: verse, edition: library.bibleRevision, other: other.texts[verse.verseNumber], size: size, isWide: isWide)
                                        .contentShape(.rect)
                                        .onTapGesture(count: 2) { show(verse) }
                                        .simultaneousGesture(TapGesture().onEnded { click(verse, NSEvent.modifierFlags) })
                                        .contextMenu { VerseMenu(verse: verse, choose: { click(verse, []) }, show: { show(verse) }, showMarked: showMarked) }
                                        .draggedOntoServices { VerseMenu.passage(of: verse, in: library).flatMap { .bible($0) }.map { [$0] } ?? [] }
                                        .accessibilityElement(children: .combine)
                                        .accessibilityAddTraits(run.state == .idle ? .isButton : [.isButton, .isSelected])
                                        .accessibilityAction { click(verse, []) }
                                }
                            }
                            .modifier(RunFrame(state: run.state, isMarked: run.isMarked, isGroup: run.isGroup, number: run.slide.map { $0 + 1 }))
                        }
                        .id(run.id)
                    }
                    headingRows(headings[nil])
                }
                .padding(.horizontal, inset - 12)
                .padding(.top, 14).padding(.bottom, 32)
            }
            // The live slide moved: it and the next one stay in view, unless
            // they already are.
            .onChange(of: liveAnchor) { before, now in
                guard let now else { return }
                follow(from: before, to: now)
                guard let verse = verses.first(where: { covers(now, $0) }) else { return }
                let shown = runs.first { run in run.state == .next && run.verses.contains { verses[$0].verseNumber > verse.verseNumber } } ?? runs.first { $0.verses.contains { verses[$0].id == verse.id } }
                if let shown { withAnimation(reduceMotion ? nil : Motion.standard) { scroll.scrollTo(shown.id) } }
            }
            // The arrows before anything is shown: what comes next stays in
            // view, into the next chapter too.
            .onChange(of: nextAnchor) { before, now in
                guard let now else { return }
                follow(from: before, to: now)
                if let run = runs.first(where: { $0.state == .next }) { scroll.scrollTo(run.id) }
            }
            // The arrow keys.
            .onChange(of: library.selectedVerses.last?.id) { _, verse in
                if let run = runs.first(where: { $0.verses.contains { verses[$0].id == verse } }) { scroll.scrollTo(run.id) }
            }
            // Opened from somewhere else (⌘K, the field, a cross reference): in
            // the upper half, and in the next turn, when its rows are there.
            .onChange(of: library.verseRevealSerial, initial: true) {
                guard let verse = library.selectedVerses.first?.id else { return }
                DispatchQueue.main.async {
                    let verses = library.cachedSortedVerses
                    if let run = self.runs(of: chapter, verses).first(where: { $0.verses.contains { verses[$0].id == verse } }) { scroll.scrollTo(run.id, anchor: UnitPoint(x: 0.5, y: 0.25)) }
                }
            }
            .id(chapter.id)
        }
    }

    /// The names of a part of the book in one small line, those of a section
    /// each in its own.
    @ViewBuilder private func headingRows(_ headings: [BibleHeading]?) -> some View {
        if let headings, !headings.isEmpty {
            // "Book I" over the title of its first psalm: small, in one line.
            // A file without levels has all its titles on the first.
            let isLayered = headings.contains { $0.level > 1 }, parts = isLayered ? headings.filter { $0.level <= 1 }.map(\.text) : []
            VStack(alignment: .leading, spacing: 4) {
                if !parts.isEmpty { Text(parts.joined(separator: "  ·  ")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary) }
                ForEach(Array(headings.filter { !isLayered || $0.level > 1 }.enumerated()), id: \.offset) { Text($1.text).font(.system(size: 13, weight: .semibold)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 50).padding(.trailing, 12).padding(.top, 16).padding(.bottom, 4)
        }
    }

    /// Each before the first verse at or after its place (a translation can
    /// leave a number out); under nil the ones after the last verse.
    private func headings(of chapter: BibleChapter, over verses: [BibleVerse]) -> [UUID?: [BibleHeading]] {
        guard showsHeadings else { return [:] }
        return Dictionary(grouping: chapter.headings.sorted { $0.beforeVerse < $1.beforeVerse }) { heading in
            verses.first { $0.verseNumber >= heading.beforeVerse }?.id
        }
    }

    // MARK: - The slides in it

    private var liveAnchor: BibleLiveAnchor? { pm.nextContent.isLive ? pm.bibleLiveAnchor : nil }

    /// Only while nothing is on the screen: then the page is where the slide on
    /// the screen is.
    private var nextAnchor: BibleLiveAnchor? { if liveAnchor == nil, case .verses(let anchor)? = cues.next { anchor } else { nil } }

    private func isOf(_ chapter: BibleChapter, _ anchor: BibleLiveAnchor) -> Bool {
        guard let book = chapter.book, anchor.chapter == chapter.chapterNumber, anchor.bookNumber == book.bookNumber else { return false }
        return anchor.moduleID.map { $0 == book.module?.id } ?? (anchor.translation == book.module?.abbreviation)
    }

    private func covers(_ anchor: BibleLiveAnchor, _ verse: BibleVerse) -> Bool {
        anchor.numbers?.includes(verse) ?? (verse.lastNumber >= anchor.verseStart && verse.verseNumber <= anchor.verseEnd)
    }

    private func runs(of chapter: BibleChapter, _ verses: [BibleVerse]) -> [Run] {
        let live = liveAnchor.flatMap { isOf(chapter, $0) ? $0 : nil }
        var next: BibleLiveAnchor?
        if case .verses(let anchor)? = cues.next, isOf(chapter, anchor) { next = anchor }
        let lead = next ?? live
        let slides = pm.slides(of: verses, cut: VerseCut(block: lead?.block ?? block, from: lead?.from, until: lead?.until, chosen: lead?.numbers))
        var slideOf = [Int?](repeating: nil, count: verses.count)
        for (slide, places) in slides.enumerated() { for place in places { slideOf[place] = slide } }
        let marked = Set(library.selectedVerseIDs)
        var runs: [Run] = []
        for (place, verse) in verses.enumerated() {
            let state: SlideState = live.map { covers($0, verse) } == true ? .live : next.map { covers($0, verse) } == true ? .next : .idle
            let isMarked = state == .idle && marked.contains(verse.id), slide = slideOf[place]
            if let last = runs.last, last.slide == slide, last.state == state, last.isMarked == isMarked, slide != nil || state != .idle {
                runs[runs.count - 1].verses = last.verses.lowerBound..<place + 1
            } else {
                runs.append(Run(id: verse.id, slide: slide, state: state, isMarked: isMarked, verses: place..<place + 1,
                                isGroup: slide.map { slides[$0].count > 1 } ?? false))
            }
        }
        return runs
    }

    /// The reading went on into another chapter while this one was open: the
    /// page goes with it. Whoever is somewhere else stays there.
    private func follow(from before: BibleLiveAnchor?, to now: BibleLiveAnchor) {
        guard let chapter = library.selectedChapter, let before, isOf(chapter, before), !isOf(chapter, now),
              let there = pm.passage(of: now, in: context)?.found.chapter else { return }
        library.openVerses(nil, in: there)
    }
}

/// Around the verses of one slide.
private struct RunFrame: ViewModifier {
    let state: SlideState
    let isMarked: Bool
    let isGroup: Bool
    let number: Int?
    @Environment(PresentationManager.self) private var pm
    @State private var isHovered = false

    private var tint: Color { state == .live ? pm.liveColor : appAccent }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Corner.slide, style: .continuous)
        content
            .padding(.vertical, isGroup ? 4 : 1)
            // Room for "On screen", so that no line breaks anew with it.
            .padding(.trailing, 76)
            .overlay(alignment: .topTrailing) {
                if state != .idle {
                    Text(state == .live ? pm.liveWords() : String(localized: "Next", comment: "Label — the slide that comes next"))
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                        .padding(.top, isGroup ? 14 : 11).padding(.trailing, 12)
                }
            }
            .overlay(alignment: .leading) {
                if isGroup {
                    Capsule().fill(state == .idle ? AnyShapeStyle(Color.primary.opacity(0.16)) : AnyShapeStyle(tint)).frame(width: 3).padding(.vertical, 9).padding(.leading, 5)
                }
            }
            .background(state == .idle ? (isMarked ? Palette.chosen : isHovered ? Palette.hover : .clear) : tint.opacity(0.1), in: shape)
            .overlay { if state != .idle { shape.strokeBorder(tint, lineWidth: 1.5) } }
            .padding(.vertical, 1)
            .onHover { isHovered = $0 }
            .help(isGroup ? number.map { String(localized: "Slide \($0)", comment: "Tooltip — verses that stand on one slide") } ?? "" : "")
    }
}

// MARK: - Another translation beside it

/// The same chapter of another translation, by the number of the verse. Words
/// only: the verses are gone when their Bible is deleted.
private struct ComparedChapter {
    struct Key: Equatable { let chapter: UUID, module: String, edition: Int }
    private(set) var texts: [Int: String] = [:]

    init() {}

    init(_ key: Key, of chapter: BibleChapter, in context: ModelContext) {
        guard let id = UUID(uuidString: key.module), let book = chapter.book, id != book.module?.id,
              let there = BibleNavigator.shared.module(id: id, in: context)?.book(canon: book.canonicalNumber, number: book.bookNumber),
              let passage = BibleNavigator.shared.passage(moduleID: id, bookNumber: there.bookNumber, chapter: chapter.chapterNumber, in: context) else { return }
        texts = Dictionary(passage.verses.map { ($0.verseNumber, $0.text) }) { first, _ in first }
    }
}

private struct CompareButton: View {
    @Binding var compared: String
    /// Asked again when the library changes: the translation may be gone.
    let edition: Int
    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var context
    @State private var isOpen = false

    var body: some View {
        let other = UUID(uuidString: compared).flatMap { $0 == library.selectedBibleModule?.id ? nil : context.model(BibleModule.self, id: $0) }
        Button { isOpen = true } label: {
            Label(other?.shortName ?? String(localized: "Compare", comment: "Button — another translation beside this one"), systemImage: "rectangle.split.2x1").frame(maxWidth: 150)
        }
        .buttonStyle(.quiet(isOn: other != nil))
        .help(String(localized: "Another translation beside this one", comment: "Tooltip"))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(spacing: 0) {
                if other != nil {
                    Button(String(localized: "Stop comparing", comment: "Button")) { compared = ""; isOpen = false }
                        .buttonStyle(.smallTile).frame(maxWidth: .infinity, alignment: .leading).padding([.horizontal, .top], 12)
                }
                TranslationList(open: other?.id, without: library.selectedBibleModule?.id, most: 440) { compared = $0.id.uuidString; isOpen = false }
            }
            .frame(width: 330)
        }
    }
}

/// What is shown between and under the verses.
private struct ApparatusMenu: View {
    @AppStorage(BibleApparatus.headings) private var showsHeadings = true
    @AppStorage(BibleApparatus.footnotes) private var showsFootnotes = false
    @AppStorage(BibleApparatus.crossReferences) private var showsCrossReferences = false
    @AppStorage(BibleApparatus.strong) private var showsStrong = false

    var body: some View {
        Menu {
            Section(String(localized: "With the text", comment: "Menu section — what is shown between the verses")) {
                Toggle(String(localized: "Titluri de secțiune", comment: "Toggle tooltip"), isOn: $showsHeadings)
                Toggle(String(localized: "Note de subsol", comment: "Toggle tooltip"), isOn: $showsFootnotes)
                Toggle(String(localized: "Referințe încrucișate", comment: "Toggle tooltip"), isOn: $showsCrossReferences)
                Toggle(String(localized: "Numere Strong", comment: "Toggle tooltip"), isOn: $showsStrong)
            }
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            .help(String(localized: "Headings, notes, references", comment: "Tooltip"))
            .accessibilityLabel(String(localized: "With the text", comment: "Menu section — what is shown between the verses"))
    }
}
