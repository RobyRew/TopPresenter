//
//  SlideCard.swift
//  TopPresenter
//
//  One slide as it looks on the output, with what it is under it. The same
//  card for songs, slides, media and a whole service.
//

import AVFoundation
import SwiftUI

enum SlideState: Equatable {
    case idle
    /// Show would bring this one.
    case next
    case live
}

struct SlideCard<Picture: View>: View {
    let title: String
    var detail = ""
    /// Of the part of a song; its name stands on it.
    var tint: Color?
    var state = SlideState.idle
    @ViewBuilder let picture: () -> Picture
    @Environment(PresentationManager.self) private var pm
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(pm.displays.picture.aspectRatio, contentMode: .fit)
                .overlay { picture() }
                .clipShape(.rect(cornerRadius: Corner.slide, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.slide, style: .continuous).strokeBorder(Palette.hairline) }
                .overlay { SlideRing(state: state) }
                .shadow(color: .black.opacity(isHovered ? 0.3 : 0.12), radius: isHovered ? 7 : 2, y: 1)
            HStack(spacing: 6) {
                Text(title).font(.system(size: tint == nil ? 12 : 13, weight: .semibold)).foregroundStyle(.primary)
                Spacer(minLength: 4)
                if state == .live {
                    OnScreenWord()
                } else {
                    Text(detail).font(.system(size: 11).monospacedDigit()).foregroundStyle(tint == nil ? AnyShapeStyle(Palette.secondary) : AnyShapeStyle(.primary))
                }
            }
            .lineLimit(1)
            .padding(.horizontal, tint == nil ? 2 : 8)
            .frame(height: 24)
            .background { if let tint { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(tint.opacity(0.2)) } }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .motion(Motion.quick, value: state)
        .motion(Motion.quick, value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(state == .idle ? .isButton : [.isButton, .isSelected])
    }
}

extension PresentationManager {
    /// A display takes the picture, or the window it was put in: only then does
    /// anybody see it.
    var hasScreen: Bool { !displays.hasNone || position == .window }
    var isSeen: Bool { hasScreen && !isPutAway }
    /// Of the slide that was shown.
    var liveColor: Color { isSeen ? Palette.live : Palette.warning }

    /// "On screen · 1 of 7", and without a screen "Shown · 1 of 7".
    func liveWords(_ place: String = "") -> String {
        [isSeen ? String(localized: "On screen", comment: "A slide is on the output now")
                : String(localized: "Shown", comment: "A slide was shown, but no screen is connected"), place].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Around a slide: red on the output, the accent for the one that comes next.
struct SlideRing: View {
    let state: SlideState
    var corner = Corner.slide
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        if state != .idle {
            RoundedRectangle(cornerRadius: corner + 4, style: .continuous)
                .strokeBorder(state == .live ? pm.liveColor : appAccent, lineWidth: 3)
                .padding(-4)
        }
    }
}

/// In place of the number of a slide that people see.
struct OnScreenWord: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Text(pm.liveWords()).font(.system(size: 11, weight: .semibold)).foregroundStyle(pm.liveColor).fixedSize()
    }
}

/// What the output is doing, over the large picture.
struct StateMark: View {
    let text: String
    var systemImage: String?
    let fill: Color
    var words = Color.white

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) } else { Circle().frame(width: 6, height: 6) }
            Text(text)
        }
        .font(.system(size: 11, weight: .bold))
        .foregroundStyle(words)
        .lineLimit(1)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(fill, in: .capsule)
    }
}

/// A slide drawn as the output draws it, at any size.
struct SlidePicture: View {
    /// The presenter whose layout it has.
    let key: String
    let slide: PresentationManager.SlideValues?
    /// Of the output, or with a theme that is tried on.
    var look: SlideLook?
    var player: AVPlayer?
    /// It is drawn for; nil: the Room.
    var screen: CGSize?
    var layers: [Layer] = []
    @Environment(PresentationManager.self) private var pm

    /// With the words of the next one on a screen; the cards of a page are not
    /// drawn anew with every choice of the next slide.
    ///
    /// Not as `let slide = look.map { $0.withNext(slide) } ?? slide` in the body:
    /// the closure reads the name that is being defined. In a view builder the
    /// compiler takes that, and what is read there is whatever is in the memory.
    private var filled: PresentationManager.SlideValues? {
        guard let look else { return slide }
        return look.withNext(slide)
    }

    var body: some View {
        let slide = filled, look = look ?? pm.previewLook(in: key, of: slide), screen = screen ?? pm.displays.picture.frame.size
        GeometryReader { geometry in
            let canvas = BoxCanvas(size: geometry.size, screen: screen)
            ZStack(alignment: .topLeading) {
                if !look.background(behind: slide).isTransparent { Color.black } else if slide == nil { Color(white: 0.09) } else { SeeThrough() }
                SlideBackground(background: look.background(behind: slide), plays: false)
                if layers.contains(where: \.isBehind) { LayerStack(layers: layers.filter(\.isBehind), key: look.key, slide: slide, canvas: canvas, surface: .preview) }
                ForEach(look.tokens, id: \.self) { token in
                    LayoutBox(look: look, token: token, slide: slide, canvas: canvas, surface: .preview, player: player)
                }
                if layers.contains(where: { !$0.isBehind }) { LayerStack(layers: layers.filter { !$0.isBehind }, key: look.key, slide: slide, canvas: canvas, surface: .preview) }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .clipped()
        .allowsHitTesting(false)
    }
}

/// Behind the words of a look without a background: there the output lets
/// through what is under its window.
struct SeeThrough: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(white: 0.13))
            let side = max(size.height / 9, 5)
            var squares = Path()
            for row in 0...Int(size.height / side) {
                for column in stride(from: row % 2, through: Int(size.width / side), by: 2) {
                    squares.addRect(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
                }
            }
            context.fill(squares, with: .color(white: 0.165))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Many of them

/// How many slides stand beside each other: by the room there is, and by what
/// ⌘+ and ⌘− made of it. The same on every page.
enum SlideColumns {
    static let gap: CGFloat = 16
    static let key = "slideColumnsMoreOrLess"

    /// `width`: inside the edges of the stage. A slide is some 330 wide, so
    /// that its words are read from where the operator sits.
    static func count(in width: CGFloat, moreOrLess: Int) -> Int {
        let usual = width < 700 ? 2 : width < 1040 ? 3 : width < 1400 ? 4 : 5
        return min(max(usual + moreOrLess, 1), 8)
    }

    static func grid(in width: CGFloat, moreOrLess: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: count(in: width, moreOrLess: moreOrLess))
    }
}

struct SlideGrid<Content: View>: View {
    /// Inside the edges of the stage.
    let width: CGFloat
    @ViewBuilder let content: () -> Content
    @AppStorage(SlideColumns.key) private var moreOrLess = 0

    var body: some View {
        LazyVGrid(columns: SlideColumns.grid(in: width, moreOrLess: moreOrLess), alignment: .leading, spacing: SlideColumns.gap) { content() }
    }
}
