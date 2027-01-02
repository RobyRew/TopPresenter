//
//  Stage.swift
//  TopPresenter
//
//  The parts every page is made of: the list column, the stage with its pinned
//  head, rows, and what a page says when it is empty.
//

import SwiftUI

enum Column {
    static let sidebar: CGFloat = 200
    static let list: CGFloat = 240
    static let output: CGFloat = 372
    static let outputNarrow: CGFloat = 340
    static let outputWidest: CGFloat = 640
    /// Under it the sidebar lies over the content instead of beside it.
    static let sidebarFloatsUnder: CGFloat = 1360
    static let narrowUnder: CGFloat = 1200
}

extension EnvironmentValues {
    /// Left and right of everything on a stage.
    @Entry var stageInset: CGFloat = 24
    /// The page shows a file that is not in the library: it is looked at and
    /// shown, not changed, and no service can hold it.
    @Entry var isOpenedFile = false
}

/// The middle of a page: a head that stays, and what scrolls under it.
struct Stage<Head: View, Content: View>: View {
    @ViewBuilder let head: () -> Head
    /// Given the width inside its edges.
    @ViewBuilder let content: (CGFloat) -> Content
    @Environment(\.stageInset) private var inset
    @State private var width = StageWidth.last

    var body: some View {
        VStack(spacing: 0) {
            head()
            Filling { content(max(width - inset * 2, 100)) }
        }
        .onWidthGiven { width = $0; StageWidth.last = $0 }
        .background(Palette.stage)
    }
}

/// The width of the stage that was laid out last, which the next page begins
/// with. With a fixed guess every page was built for that first and then again
/// for its own.
@MainActor private enum StageWidth {
    static var last: CGFloat = 600
}

/// As large as the room it is given, without asking what is in it. A stack asks
/// each part for its least and its largest size before it hands out the room,
/// and a list builds rows to answer.
struct Filling: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions(by: .zero) }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: ProposedViewSize(bounds.size)) }
    }

    // Asked for them, a layout places all that is in it a first time.
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

extension View {
    /// The width it is GIVEN. `onGeometryChange` alone says the width it takes, and
    /// that is more where the content does not fit: the page of the stream in a
    /// narrow window took itself for wide, put the column in place of the bar, was
    /// narrow again, and never came to rest.
    func onWidthGiven(_ action: @escaping (CGFloat) -> Void) -> some View {
        frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { action($0) }
    }
}

/// The big title over the slides, what belongs to it, and what can be done
/// with it. As high on every page, so that nothing jumps between them.
struct StageHeader<Facts: View, Actions: View, Tile: View>: View {
    let title: String
    @ViewBuilder let facts: () -> Facts
    @ViewBuilder let actions: () -> Actions
    /// Beside the facts, 28 high.
    @ViewBuilder let tile: () -> Tile
    @Environment(\.stageInset) private var inset

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 12) {
                Text(title).font(.system(size: 22, weight: .bold)).lineLimit(1).truncationMode(.tail).help(title)
                Spacer(minLength: 0)
                // A quiet button has air around its words: they end where the
                // slides end.
                HStack(spacing: 4) { actions() }.buttonStyle(.quiet).fixedSize().padding(.trailing, -9)
            }
            .frame(height: 28)
            HStack(spacing: 12) {
                HStack(spacing: 0) { facts() }.font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 0)
                tile().fixedSize()
            }
            .frame(height: 28)
        }
        .padding(.horizontal, inset)
        .padding(.top, 12)
        .frame(height: 84, alignment: .top)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }
}

/// Facts in one line, with a dot between them.
extension StageHeader where Tile == EmptyView {
    init(title: String, @ViewBuilder facts: @escaping () -> Facts, @ViewBuilder actions: @escaping () -> Actions) {
        self.init(title: title, facts: facts, actions: actions) { EmptyView() }
    }
}

struct FactLine: View {
    let facts: [String]
    init(_ facts: [String]) { self.facts = facts }
    init(_ facts: String...) { self.facts = facts }
    var body: some View { Text(facts.filter { !$0.isEmpty }.joined(separator: "  ·  ")) }
}

/// The list beside the stage: a field and a button over the rows.
struct ListColumn<Tools: View, Rows: View>: View {
    @ViewBuilder let tools: () -> Tools
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) { tools() }.padding(12)
            Filling { rows() }
        }
        .background(Palette.panel)
    }
}

/// Over a part of a panel, with its button or count at the end.
struct PanelHeading<End: View>: View {
    let title: String
    @ViewBuilder let end: End

    init(_ title: String, @ViewBuilder end: () -> End) { self.title = title; self.end = end() }

    var body: some View {
        HStack {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary)
            Spacer(minLength: 4)
            end
        }
        .padding(.leading, 18).padding(.trailing, 8).frame(height: 30)
    }
}

extension PanelHeading where End == EmptyView {
    init(_ title: String) { self.init(title) { EmptyView() } }
}

/// A row of a list: a sign, a name, a second line; grey under it while it is
/// open, a red bar while something of it is on the screen.
struct ListRow<Trailing: View>: View {
    var systemImage: String?
    let title: String
    var detail = ""
    var isOpen = false
    /// Of its slide on the screen, "2 of 9": then that stands in place of the
    /// detail. nil: none of its slides is.
    var livePlace: String?
    /// The place at the end instead: of two songs with one title the second
    /// line is what tells them apart.
    var keepsDetail = false
    @ViewBuilder var trailing: () -> Trailing
    @Environment(PresentationManager.self) private var pm
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            if let systemImage { KindIcon(systemImage: systemImage) }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                if let livePlace, !keepsDetail {
                    Text(pm.liveWords(livePlace)).font(.system(size: 11, weight: .semibold)).foregroundStyle(pm.liveColor)
                } else if !detail.isEmpty {
                    Text(detail).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let livePlace, keepsDetail {
                Text(livePlace.isEmpty ? pm.liveWords() : livePlace).font(.system(size: 11, weight: .semibold)).foregroundStyle(pm.liveColor).fixedSize()
            } else {
                trailing()
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 44)
        .background(isOpen ? Palette.chosen : isHovered ? Palette.hover : .clear, in: .rect(cornerRadius: Corner.control, style: .continuous))
        .overlay(alignment: .leading) {
            if livePlace != nil { Capsule().fill(pm.liveColor).frame(width: 3, height: 28).padding(.leading, 2) }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
    }
}

extension ListRow where Trailing == EmptyView {
    init(systemImage: String? = nil, title: String, detail: String = "", isOpen: Bool = false, livePlace: String? = nil) {
        self.init(systemImage: systemImage, title: title, detail: detail, isOpen: isOpen, livePlace: livePlace) { EmptyView() }
    }
}

extension EnvironmentValues {
    /// In the window of the settings, where macOS gives a row its height and a
    /// menu its look.
    @Entry var isInSettings = false
}

/// A line of settings: what it is, and its control at the end.
struct SettingRow<Control: View>: View {
    let title: String
    var help = ""
    @ViewBuilder let control: () -> Control
    @Environment(\.isInSettings) private var isInSettings

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 13)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            control().labelsHidden()
        }
        .frame(minHeight: isInSettings ? nil : 32)
        .help(help)
    }
}

/// The sign of what something is. No colour: those belong to the parts of a
/// song and to the screen.
struct KindIcon: View {
    let systemImage: String
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(Palette.secondary)
            .frame(width: size, height: size)
            .background(.primary.opacity(0.08), in: .rect(cornerRadius: size * 0.26, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// What a page says when there is nothing on it: once, in the middle, with the
/// way to begin.
struct EmptyStage<Actions: View>: View {
    let title: String
    let text: String
    var systemImage: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 18) {
            KindIcon(systemImage: systemImage, size: 72)
            VStack(spacing: 6) {
                Text(title).font(.system(size: 22, weight: .bold))
                Text(text).font(.system(size: 14)).foregroundStyle(Palette.secondary).lineSpacing(3)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            HStack(spacing: 10) { actions() }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyStage where Actions == EmptyView {
    init(title: String, text: String, systemImage: String) {
        self.init(title: title, text: text, systemImage: systemImage) { EmptyView() }
    }
}
