//
//  VerseSlideControlsBar.swift
//  TopPresenter
//
//  The buttons that show and step through Bible verses.
//

import SwiftData
import SwiftUI

/// Shows the selected verse reference, Show/Hide toggle, ←→ navigation.
/// Appears between the preview card and the presentation controls.
struct VerseSlideControlsBar: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(\.modelContext) private var modelContext

    /// Whether there's anything live on screen.
    private var isLive: Bool {
        pm.liveContent.isLive && !pm.isBlackScreen
    }

    private func runAutoFill() { libraryManager.autoFillVerses(in: pm.verseBoxMeasure) }

    private func presentSelection() {
        if let passage = libraryManager.selectedPassage { pm.show(passage) }
    }

    /// Navigate: while LIVE, ←/→ advance the PRESENTED anchor (browsing stays
    /// untouched); otherwise they move the browse selection only.
    private func navigate(direction: Int) {
        libraryManager.navigateVerse(direction: direction)
        if libraryManager.isAutoFillActive {
            runAutoFill()
        }
    }

    /// Cross-chapter navigation: advance to next chapter and re-fill (selection only).
    private func navigateCrossChapter(direction: Int) {
        if direction > 0 {
            libraryManager.advanceToNextChapter()
        } else {
            libraryManager.returnToPreviousChapter()
        }
        if libraryManager.isAutoFillActive {
            runAutoFill()
        }
    }

    /// While a bible anchor is live, ←/→ drive the anchor — always enabled
    /// (stepping no-ops at the ends of the module).
    private var anchoredLive: Bool {
        pm.liveContent.isLive && pm.liveContent.contentType == .bible && pm.bibleLiveAnchor != nil
    }

    /// Whether the ← → buttons should be disabled, considering cross-chapter nav.
    private func canNavigate(direction: Int) -> Bool {
        if anchoredLive { return true }
        if libraryManager.canNavigateVerse(direction: direction) {
            return true
        }
        // If auto-fill is active, we can also go to next/prev chapter
        if libraryManager.isAutoFillActive {
            return direction > 0
                ? libraryManager.canAdvanceToNextChapter
                : libraryManager.canReturnToPreviousChapter
        }
        return false
    }

    /// Whether pressing ← → at this point would cross a chapter boundary.
    private func wouldCrossChapter(direction: Int) -> Bool {
        !anchoredLive
            && !libraryManager.canNavigateVerse(direction: direction)
            && libraryManager.isAutoFillActive
            && (direction > 0 ? libraryManager.canAdvanceToNextChapter : libraryManager.canReturnToPreviousChapter)
    }

    /// Perform the correct navigation. LIVE → advance the presented anchor
    /// (the browse selection stays exactly where the operator left it);
    /// not live → move the selection (in-chapter or cross-chapter).
    private func performNavigation(direction: Int) {
        if anchoredLive {
            _ = pm.stepBible(by: direction, context: modelContext)
            return
        }
        if libraryManager.canNavigateVerse(direction: direction) {
            navigate(direction: direction)
        } else if wouldCrossChapter(direction: direction) {
            navigateCrossChapter(direction: direction)
        }
    }

    /// Every verse of the open chapter, for the strip under the preview.
    ///
    /// The reference box above says which verse is live; it cannot say what the
    /// next press will show, which is the thing an operator reads ahead for.
    private var galleryItems: [SlideGalleryStrip.Item] {
        libraryManager.cachedSortedVerses.map { verse in
            SlideGalleryStrip.Item(id: verse.id.uuidString,
                                   label: verse.numberLabel,
                                   text: verse.text)
        }
    }

    /// Index of the FIRST selected verse — a multi-verse block marks its start.
    ///
    /// While the live passage is being stepped, the strip follows IT (when it
    /// is in the open chapter): the arrows move the anchor and leave the
    /// selection alone, so the strip stayed on the verse first shown.
    private var galleryIndex: Int {
        if anchoredLive, let anchor = pm.bibleLiveAnchor {
            guard anchor.chapter == libraryManager.selectedChapter?.chapterNumber,
                  anchor.bookNumber == libraryManager.selectedBook?.bookNumber,
                  anchor.moduleID == nil || anchor.moduleID == libraryManager.selectedBibleModule?.id
            else { return -1 }
            return libraryManager.cachedSortedVerses.firstIndex { ($0.verseNumber...$0.lastNumber).contains(anchor.verseStart) } ?? -1
        }
        guard let first = libraryManager.selectedVerses.first else { return -1 }
        return libraryManager.cachedSortedVerses.firstIndex { $0.id == first.id } ?? -1
    }

    private func showFromGallery(_ index: Int, present: Bool) {
        let verses = libraryManager.cachedSortedVerses
        guard verses.indices.contains(index) else { return }
        libraryManager.selectVerse(verses[index])
        if present || anchoredLive { presentSelection() }
    }

    var body: some View {
        VStack(spacing: 8) {
            SlideGalleryStrip(items: galleryItems,
                              currentIndex: galleryIndex,
                              onSelect: { showFromGallery($0, present: false) },
                              onPresent: { showFromGallery($0, present: true) })
            if !libraryManager.selectedVerses.isEmpty { title }
            TransportBar(
                back: step(-1),
                main: .init(isEnabled: !libraryManager.selectedVerses.isEmpty, action: presentSelection),
                forward: step(1)
            ) {
                Toggle(String(localized: "Fill the screen", comment: "Bible transport"),
                       systemImage: "rectangle.expand.vertical",
                       isOn: Binding(get: { libraryManager.isAutoFillActive }, set: { setAutoFill($0) }))
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .disabled(libraryManager.selectedChapter == nil)
                    .help(libraryManager.isAutoFillActive
                        ? String(localized: "Revert to single verse", comment: "Button tooltip")
                        : String(localized: "Auto-fill: select max verses that fit on screen", comment: "Button tooltip"))
            }
        }
        .background { VerseRefill() }
    }

    /// Operator chrome, so in the app's language; the card above shows the
    /// translation's. The live reference while a passage is being stepped.
    private var title: some View {
        TransportTitle(title: BibleBookLocalization.localizedReference(
            anchoredLive ? pm.liveContent.reference : (libraryManager.selectedPassage?.reference ?? "")), systemImage: "book.fill") {
            let selected = libraryManager.selectedVerses.count
            VerseFitWarning()
            if selected > 1 {
                Badge(String(localized: "\(selected) verses", comment: "Selected verse count"), tint: appAccent, isSolid: true)
            }
            Button(String(localized: "Clear Selection", comment: "Button tooltip"), systemImage: "xmark", action: libraryManager.clearVerseSelection)
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                .help(String(localized: "Clear Selection", comment: "Button tooltip"))
        }
    }

    private func step(_ direction: Int) -> TransportStep {
        let leaves = wouldCrossChapter(direction: direction)
        let help = switch (direction > 0, leaves) {
        case (false, true): String(localized: "Previous Chapter", comment: "Button tooltip")
        case (false, false): String(localized: "Previous Verse", comment: "Button tooltip")
        case (true, true): String(localized: "Next Chapter", comment: "Button tooltip")
        case (true, false): String(localized: "Next Verse", comment: "Button tooltip")
        }
        return .init(isEnabled: canNavigate(direction: direction), help: help, leaves: leaves) { performNavigation(direction: direction) }
    }

    private func setAutoFill(_ on: Bool) {
        if on { return runAutoFill() }
        libraryManager.isAutoFillActive = false
        if let first = libraryManager.selectedVerses.first { libraryManager.selectedVerses = [first] }
    }
}

// The size of the verse box changes with each step of a slider. What asks for
// it is drawn on its own: the strip has every verse of the chapter.

/// Another size or box: another number of verses goes into it.
private struct VerseRefill: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var libraryManager

    var body: some View {
        Color.clear.onChange(of: pm.verseBoxMeasure) { _, measure in
            if libraryManager.isAutoFillActive { libraryManager.autoFillVerses(in: measure) }
        }
    }
}

private struct VerseFitWarning: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var libraryManager

    var body: some View {
        let fitting = libraryManager.versesThatFit(pm.verseBoxMeasure)
        // One verse larger than its box is no news when the box is set to make
        // its text smaller.
        if libraryManager.selectedVerses.count > fitting, fitting > 0 || !pm.look(in: "bible").style(of: .verseContent).autoFit {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .help(fitting > 0 ? String(localized: "Only \(fitting) verse(s) fit on screen at current size", comment: "Tooltip")
                      : String(localized: "Versetul e mai mare decât caseta lui și se afișează micșorat", comment: "Tooltip"))
        }
    }
}
