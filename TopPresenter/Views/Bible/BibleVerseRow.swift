//
//  BibleVerseRow.swift
//  TopPresenter
//
//  A verse in the text, with its notes, references and Strong's numbers when
//  they are asked for, and its menu.
//

import SwiftUI

/// The parts of the verses last read: decoding them for each redraw of a
/// chapter of 176 verses was felt while scrolling.
@MainActor
final class VerseRunsCache {
    static let shared = VerseRunsCache()
    private var cache: [UUID: [VerseRun]] = [:]

    /// The verses were written anew.
    func forget() { cache.removeAll(keepingCapacity: true) }

    func runs(for verse: BibleVerse) -> [VerseRun] {
        if let hit = cache[verse.id] { return hit }
        if cache.count > 4096 { cache.removeAll(keepingCapacity: true) }
        let decoded = verse.runs
        cache[verse.id] = decoded
        return decoded
    }
}

struct VerseRow: View {
    let verse: BibleVerse
    /// Another one: it was written again. It is the same object.
    let edition: Int
    /// The same verse in the translation it is compared with.
    let other: String?
    let size: CGFloat
    /// The other one beside it, else under it.
    let isWide: Bool

    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm
    @AppStorage(BibleApparatus.footnotes) private var showsFootnotes = false
    @AppStorage(BibleApparatus.crossReferences) private var showsCrossReferences = false
    @AppStorage(BibleApparatus.strong) private var showsStrong = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verse.numberLabel)
                .font(.system(size: max(size - 3, 11), weight: .semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 26, alignment: .trailing)
            if isWide, let other {
                HStack(alignment: .firstTextBaseline, spacing: 24) {
                    own.frame(maxWidth: .infinity, alignment: .leading)
                    second(other).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    own
                    if let other { second(other) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .lineSpacing(size * 0.32)
        .padding(.leading, 12)
        .padding(.vertical, 7)
    }

    private var own: some View {
        VStack(alignment: .leading, spacing: 6) {
            text.font(.system(size: size))
            if showsStrong { strong }
            if showsFootnotes {
                ForEach(Array(verse.footnotes.enumerated()), id: \.offset) { _, note in
                    Text(note.marker.isEmpty ? note.text : "\(note.marker) \(note.text)").font(.system(size: 12)).foregroundStyle(Palette.secondary).lineSpacing(3)
                }
            }
            if showsCrossReferences { crossReferences }
        }
    }

    private func second(_ text: String) -> some View { Text(text).font(.system(size: size)).foregroundStyle(Palette.secondary) }

    /// The words of Christ in their colour, where the translation marks them
    /// and the parts add up to the verse.
    private var text: Text {
        let runs = VerseRunsCache.shared.runs(for: verse)
        guard runs.contains(where: { $0.kind == "woc" }) else { return Text(verse.text) }
        return runs.reduce(Text(verbatim: "")) { text, run in
            text + (run.kind == "woc" ? Text(run.text).foregroundColor(pm.text(for: "bible").wocColor) : Text(run.text))
        }
    }

    @ViewBuilder private var strong: some View {
        let numbers = VerseRunsCache.shared.runs(for: verse).compactMap(\.strong)
        if !numbers.isEmpty { Text(numbers.joined(separator: " ")).font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.secondary).lineSpacing(3) }
    }

    @ViewBuilder private var crossReferences: some View {
        let targets = verse.crossReferences.flatMap(\.targets)
        if !targets.isEmpty {
            // All of them: in one line that scrolls, the last one was cut in two.
            FlowLayout(hSpacing: 0, vSpacing: 0, isCentered: false) {
                ForEach(Array(targets.enumerated()), id: \.offset) { _, target in
                    Button(BibleTarget.label(target, language: library.selectedBibleModule?.language ?? "")) { jump(to: target) }.buttonStyle(QuietButtonStyle(height: 24))
                }
            }
            .padding(.leading, -9)
        }
    }

    private func jump(to reference: String) {
        guard let module = library.selectedBibleModule, let target = BibleTarget(reference), let book = target.book(in: module),
              let chapter = book.sortedChapters.first(where: { $0.chapterNumber == target.chapter }) else { return }
        library.openVerses(target.verse.flatMap { VerseNumbers([$0...$0]) }, in: chapter)
    }
}

struct VerseMenu: View {
    let verse: BibleVerse
    let choose: () -> Void
    let show: () -> Void
    let showMarked: () -> Void
    @Environment(LibraryManager.self) private var library
    @Environment(PresentationManager.self) private var pm

    /// The whole selection when this verse is in it, else this verse.
    static func passage(of verse: BibleVerse, in library: LibraryManager) -> BiblePassage? {
        library.selectedVerseIDs.contains(verse.id) ? library.selectedPassage : BiblePassage(verse)
    }

    var body: some View {
        let passage = Self.passage(of: verse, in: library)
        // Several marked ones are one slide already.
        let isOne = (passage?.verses.count ?? 1) == 1
        if isOne { Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line", action: choose) }
        Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill", action: isOne ? show : showMarked)
        ShowOnScreen { passage.map { .verses(pm.anchor(of: $0)) } }
        AddToServiceMenu { passage.flatMap { .bible($0) } }
        Divider()
        Button(String(localized: "Copy Text", comment: "Context menu"), systemImage: "doc.on.doc") { copy(passage?.text() ?? verse.text) }
        Button(String(localized: "Copy Reference", comment: "Context menu"), systemImage: "quote.opening") { copy(passage?.reference ?? verse.fullReference) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
