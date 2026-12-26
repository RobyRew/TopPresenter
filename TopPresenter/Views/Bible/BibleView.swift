//
//  BibleView.swift
//  TopPresenter
//
//  A Bible to read from: its books on the left, the chapter in the middle.
//

import SwiftData
import SwiftUI

struct BibleView: View {
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @Environment(PresentationManager.self) private var pm
    @Environment(\.modelContext) private var context
    @AppStorage("rememberLastModule") private var remembersModule = true
    @AppStorage("defaultBibleModuleName") private var rememberedModule = ""
    @AppStorage(VerseCut.blockKey) private var block = 1

    var body: some View {
        Group {
            if library.selectedBibleModule == nil {
                TranslationChoice()
            } else {
                ListAndStage { BibleBooks(choose: choose) } stage: { ChapterStage(click: click, show: show, showMarked: { if let marked { cues.show(marked) } }) }
            }
        }
        .pageDetail(library.selectedBibleModule?.name ?? "")
        .pageKeys(PageKeys(step: { by, isExtending in
            if library.moveVerseSelection(by, extending: isExtending) != nil { chooseSelection() }
        }, turn: { by, isFar in if isFar { openBook(by) } else { library.openChapter(by) } }))
        // The window opens it; one imported since then is opened here.
        .onAppear { library.openRememberedTranslation(in: context) }
        .onChange(of: library.selectedBibleModule?.name) { _, name in if remembersModule, let name { rememberedModule = name } }
        // Nothing is on the screen and nothing chosen: its first verse is next.
        .onChange(of: library.selectedChapter?.id, initial: true) {
            if let chapter = library.selectedChapter, let first = library.cachedSortedVerses.first, let source = verses(from: first.verseNumber, until: nil, in: chapter) { cues.offer(source) }
        }
        .onChange(of: library.selectedBibleModule?.id) { before, now in followTranslation(from: before, to: now) }
    }

    // MARK: - What comes next

    /// The reading starts at the verse that is clicked. ⇧ and ⌘ put a slide of
    /// several together.
    private func click(_ verse: BibleVerse, _ keys: NSEvent.ModifierFlags) {
        if keys.contains(.shift) { library.extendVerseSelection(to: verse) } else if keys.contains(.command) { library.toggleVerseSelection(verse) } else { library.selectVerse(verse) }
        chooseSelection()
    }

    private func show(_ verse: BibleVerse) {
        if let chapter = verse.chapter, let source = verses(from: verse.verseNumber, until: nil, in: chapter) { cues.show(source) }
    }

    /// What is marked in the text.
    private var marked: CueSource? {
        guard let passage = library.selectedPassage else { return nil }
        return passage.verses.count == 1 ? verses(from: passage.firstNumber, until: nil, in: passage.chapter) : slide(of: passage)
    }

    private func slide(of passage: BiblePassage) -> CueSource {
        var anchor = pm.anchor(of: passage, block: block)
        // Also when they follow each other: together they are one slide.
        anchor.numbers = passage.numbers
        return .verses(anchor)
    }

    private func chooseSelection() { if let marked { cues.choose(marked) } }

    /// The book before or after, at its first chapter.
    private func openBook(_ step: Int) {
        let books = (library.selectedBibleModule?.books ?? []).sorted { $0.bookNumber < $1.bookNumber }
        guard let place = books.firstIndex(where: { $0.id == library.selectedBook?.id }), books.indices.contains(place + step) else { return }
        library.selectBook(books[place + step])
        if let first = books[place + step].sortedChapters.first { library.selectChapter(first) }
    }

    /// Out of the field: "Luke 2:8" goes on to the end of the chapter,
    /// "Luke 2:8-14" ends at 14, "Luke 2:8,10" is one slide.
    private func choose(_ numbers: VerseNumbers?, in chapter: BibleChapter) {
        library.openVerses(numbers, in: chapter)
        guard let numbers else { return }
        // The chapter is open at its beginning; nothing said why the verse did
        // not come.
        guard !library.selectedVerses.isEmpty else {
            let name = "\(chapter.book?.displayName ?? "") \(chapter.chapterNumber)"
            return AppNotices.shared.refused(String(localized: "Verse \(numbers.text) is not there", comment: "Notice — a number that was typed"),
                                             String(localized: "\(name) ends at verse \(library.cachedSortedVerses.last?.lastNumber ?? 0).", comment: "Notice — \"Luke 2 ends at verse 52.\""))
        }
        if numbers.hasGap { chooseSelection() } else { choose(from: numbers.first, until: numbers.last > numbers.first ? numbers.last : nil, in: chapter) }
    }

    private func choose(from first: Int, until: Int?, in chapter: BibleChapter) {
        if let source = verses(from: first, until: until, in: chapter) { cues.choose(source) }
    }

    private func verses(from first: Int, until: Int?, in chapter: BibleChapter) -> CueSource? {
        pm.reading(from: first, until: until, in: chapter, block: block)
    }

    /// Another translation of the chapter: what comes next is read from it too,
    /// from the verse it had come to. Of this chapter alone: Mark 3 that was
    /// next became Luke 3 when that was open.
    private func followTranslation(from before: UUID?, to now: UUID?) {
        guard let before, before != now, case .verses(let anchor)? = cues.chosen, anchor.moduleID == before,
              let module = library.selectedBibleModule, let chapter = library.selectedChapter, chapter.chapterNumber == anchor.chapter,
              let old = BibleNavigator.shared.passage(moduleID: before, bookNumber: anchor.bookNumber, chapter: anchor.chapter, in: context)?.book,
              module.book(canon: old.canonicalNumber, number: old.bookNumber)?.id == library.selectedBook?.id else { return }
        if let numbers = anchor.numbers {
            let verses = chapter.sortedVerses.filter(numbers.includes)
            if let passage = BiblePassage(module: module, book: library.selectedBook, chapter: chapter, verses: verses) { cues.exchange(slide(of: passage)) }
        } else if let source = verses(from: anchor.verseStart, until: anchor.until, in: chapter) {
            cues.exchange(source)
        }
    }
}

/// Before the first translation is opened: all of them. Read only here and where
/// a list of them opens, since each brings its foreword along: the page and its
/// buttons read the 70 of a library four times whenever the page was opened.
private struct TranslationChoice: View {
    @Query(sort: \BibleModule.name) private var modules: [BibleModule]
    @Environment(LibraryManager.self) private var library

    var body: some View {
        if modules.isEmpty {
            EmptyStage(title: String(localized: "No Bible yet", comment: "Empty state title"),
                       text: String(localized: "Import a translation of TopPresenter, OSIS, Zefania, MySword, USFM or Unbound Bible. You can also drop the file on this window.", comment: "Empty state message"),
                       systemImage: "book.closed") {
                Button(String(localized: "Import a Bible…", comment: "Button")) { Notification.Name.postImport(.bible) }.buttonStyle(.primary)
            }
            .background(Palette.stage)
        } else { choice }
    }

    private var choice: some View {
        VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text(String(localized: "Choose a translation", comment: "No-selection splash title")).font(.system(size: 22, weight: .bold))
                Text(String(localized: "You can change it at any time under the title of the chapter.", comment: "No-selection splash message")).font(.system(size: 14)).foregroundStyle(Palette.secondary)
            }
            TranslationList { library.selectModule($0) }
                .frame(maxWidth: 460, maxHeight: 520)
                .background(Palette.panel, in: .rect(cornerRadius: Corner.card, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.stage)
    }
}
