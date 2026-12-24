//
//  BibleVerseRow.swift
//  TopPresenter
//
//  A verse in the list.
//

import SwiftUI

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

struct BibleVerseRow: View {
    let verse: BibleVerse
    /// A click: the keys go to the list from here on.
    var onSelect: () -> Void = {}

    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager
    @AppStorage(BibleApparatus.footnotes) private var showsFootnotes = false
    @AppStorage(BibleApparatus.crossReferences) private var showsCrossReferences = false
    @AppStorage(BibleApparatus.strong) private var showsStrong = false
    @State private var isPointed = false

    private var isSelected: Bool { libraryManager.selectedVerseIDs.contains(verse.id) }

    /// The whole selection when this verse is in it, else this verse.
    private var passage: BiblePassage? { isSelected ? libraryManager.selectedPassage : BiblePassage(verse) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verse.numberLabel)
                .font(.caption.bold().monospacedDigit()).foregroundStyle(appAccent)
                .frame(width: 28, alignment: .trailing)
            VStack(alignment: .leading, spacing: 5) {
                text
                if showsStrong { strong }
                if showsFootnotes {
                    ForEach(Array(verse.footnotes.enumerated()), id: \.offset) { _, note in
                        Label(note.marker.isEmpty ? note.text : "\(note.marker) \(note.text)", systemImage: "note.text")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if showsCrossReferences { crossReferences }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(isSelected ? AnyShapeStyle(appHighlight.opacity(0.18)) : AnyShapeStyle(.quaternary.opacity(isPointed ? 0.4 : 0)),
                    in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isPointed = $0 }
        .clicks(select: {
            // ⌘ adds to the selection, ⇧ extends it to here.
            let keys = NSEvent.modifierFlags
            if keys.contains(.shift) {
                libraryManager.extendVerseSelection(to: verse)
            } else if keys.contains(.command) {
                libraryManager.toggleVerseSelection(verse)
            } else {
                libraryManager.selectVerse(verse)
            }
            onSelect()
        }, open: { if let passage = BiblePassage(verse) { presentationManager.show(passage) } })
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The words of Christ in their colour, where the translation marks them
    /// and the parts add up to the verse.
    private var text: Text {
        let runs = VerseRunsCache.shared.runs(for: verse)
        guard runs.contains(where: { $0.kind == "woc" }) else { return Text(verse.text) }
        return runs.reduce(Text(verbatim: "")) { text, run in
            text + (run.kind == "woc" ? Text(run.text).foregroundColor(presentationManager.text(for: "bible").wocColor) : Text(run.text))
        }
    }

    @ViewBuilder private var strong: some View {
        let numbers = VerseRunsCache.shared.runs(for: verse).compactMap(\.strong)
        if !numbers.isEmpty { Text(numbers.joined(separator: " ")).font(.caption.monospaced()).foregroundStyle(.secondary) }
    }

    @ViewBuilder private var crossReferences: some View {
        let targets = verse.crossReferences.flatMap(\.targets)
        if !targets.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    Image(systemName: "link").font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(targets.enumerated()), id: \.offset) { _, target in
                        Button(BibleTarget.label(target, language: libraryManager.selectedBibleModule?.language ?? "")) { jump(to: target) }
                            .buttonStyle(.accessoryBar).controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button(String(localized: "Show on Screen", comment: "Context menu"), systemImage: "play.fill") {
            if let passage { presentationManager.show(passage) }
        }
        AddToSessionMenu(draft: { passage.flatMap { .bible($0) } })
        Divider()
        Button(String(localized: "Copy Text", comment: "Context menu"), systemImage: "doc.on.doc") { copy(passage?.text() ?? verse.text) }
        Button(String(localized: "Copy Reference", comment: "Context menu"), systemImage: "quote.opening") { copy(passage?.reference ?? verse.fullReference) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func jump(to reference: String) {
        guard let module = libraryManager.selectedBibleModule, let target = BibleTarget(reference), let book = target.book(in: module),
              let chapter = book.sortedChapters.first(where: { $0.chapterNumber == target.chapter }) else { return }
        libraryManager.selectBook(book)
        libraryManager.selectChapter(chapter)
        if let verse = target.verse.flatMap(chapter.sortedVerses.verse(numbered:)) { libraryManager.selectVerse(verse) }
    }
}
