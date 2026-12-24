//
//  SlideWall.swift
//  TopPresenter
//
//  The slides of one thing or of many under each other, each with its head. It
//  makes only the rows that are in view, and after a Show it brings the slide on
//  the screen and the next one into view.
//

import SwiftUI

/// A slide by its part and its place there.
struct WallPlace<Part: Hashable>: Hashable { let part: Part, slide: Int }

struct SlideWall<Part: Identifiable, Head: View, Card: View>: View {
    let parts: [Part]
    /// Inside the edges of the stage.
    let width: CGFloat
    /// What a slide has under it is higher on some pages.
    let count: (Part) -> Int
    /// On the screen and next: brought into view when the first changes.
    var live: WallPlace<Part.ID>?
    var next: WallPlace<Part.ID>?
    /// Set from outside to bring a part to the top; set back.
    var opened: Binding<Part.ID?> = .constant(nil)
    @ViewBuilder let head: (Part) -> Head
    @ViewBuilder let card: (Part, Int) -> Card

    @AppStorage(SlideColumns.key) private var moreOrLess = 0
    @Environment(\.stageInset) private var inset
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var seen = Seen()

    /// Which rows are in view. Not observed: it changes with every scroll.
    private final class Seen { var rows: Set<Row> = [] }
    /// A row of slides. The part is in it: with the place alone the lazy stack
    /// took the rows of one song for those of another, and of one item of a
    /// service for those of the next.
    private struct Row: Hashable, Identifiable {
        let part: Part.ID, first: Int
        var id: Self { self }
    }

    private func rows(of part: Part, by columns: Int) -> [Row] {
        stride(from: 0, to: count(part), by: columns).map { Row(part: part.id, first: $0) }
    }

    var body: some View {
        let columns = SlideColumns.count(in: width, moreOrLess: moreOrLess)
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(parts) { part in
                        let slides = count(part), rows = rows(of: part, by: columns)
                        Section {
                            ForEach(rows) { row in
                                HStack(alignment: .top, spacing: SlideColumns.gap) {
                                    ForEach(row.first..<row.first + columns, id: \.self) { slide in
                                        if slide < slides { card(part, slide).frame(maxWidth: .infinity) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                                    }
                                }
                                .padding(.horizontal, inset)
                                .padding(.top, row.first == 0 ? 18 : 0)
                                .padding(.bottom, row == rows.last ? SlideColumns.gap + 6 : SlideColumns.gap)
                                .onScrollVisibilityChange(threshold: 0.6) { isSeen in
                                    if isSeen { seen.rows.insert(row) } else { seen.rows.remove(row) }
                                }
                            }
                        } header: {
                            head(part).background(Palette.stage)
                        }
                        .id(part.id)
                    }
                }
                .padding(.bottom, 24)
            }
            .onChange(of: live) { _, live in
                guard let live else { return }
                let rows = [live, next].compactMap { $0 }.map { Row(part: $0.part, first: $0.slide / columns * columns) }
                guard !rows.allSatisfy(seen.rows.contains) else { return }
                withAnimation(reduceMotion ? nil : Motion.standard) { scroll.scrollTo(rows[0], anchor: UnitPoint(x: 0.5, y: 0.3)) }
            }
            .onChange(of: opened.wrappedValue, initial: true) { _, part in
                guard let part else { return }
                opened.wrappedValue = nil
                withAnimation(reduceMotion ? nil : Motion.standard) { scroll.scrollTo(part, anchor: .top) }
            }
        }
    }
}

/// The card of a slide on any page: a click makes it the next one, a double
/// click shows it.
struct CueCard: View {
    let cue: Cue
    var caption: String?
    /// The slides it stands among, on a page of pictures or presentations.
    var row: [UUID]?
    var slide: SongSlide?
    /// Said by the page of a song: the same slide may be shown from a service.
    var known: SlideState?
    @Environment(Cues.self) private var cues

    var body: some View {
        let state: SlideState = known ?? (cues.live == cue.source ? .live : cues.next == cue.source ? .next : .idle)
        SlideCard(title: caption ?? cue.title, detail: cue.position, tint: cue.tint, state: state) {
            switch cue.kind {
            case .slide: SlidePicture(key: cue.key, slide: cue.values)
            case .sound: ZStack { Palette.raised; Image(systemName: "waveform").font(.system(size: 28)).foregroundStyle(Palette.secondary) }
            case .black: ZStack { Color.black; Image(systemName: "moon.fill").font(.system(size: 22)).foregroundStyle(.white.opacity(0.4)) }
            }
        }
        .onTapGesture(count: 2) { cues.show(cue.source, among: row) }
        .simultaneousGesture(TapGesture().onEnded { cues.choose(cue.source, slide: slide, among: row) })
        .accessibilityAction { cues.choose(cue.source, slide: slide, among: row) }
        .accessibilityAction(named: String(localized: "Show", comment: "Context menu")) { cues.show(cue.source, among: row) }
    }
}
