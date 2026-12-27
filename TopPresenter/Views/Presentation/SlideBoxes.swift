//
//  SlideBoxes.swift
//  TopPresenter
//
//  A slide in its layout, drawn once for the projector, the preview card and
//  the theme editor. Three copies of this had different shrink limits, measured
//  differently and knew different things about the slide, so a verse could break
//  in one place on the canvas and in another on the wall.
//

import AVKit
import SwiftUI

/// The surface the boxes are drawn on, and the screen it stands for. Text is
/// measured for the screen and then shrunk, so a small canvas breaks its lines
/// where the projector does.
struct BoxCanvas: Equatable {
    let size: CGSize
    /// The output, in points. The canvas itself when it IS the output.
    let screen: CGSize

    var scale: CGFloat { size.width / max(screen.width, 1) }
    /// Sizes are given for a screen 1080 points high. Of one that stands
    /// upright the width counts: by its height three words filled a line.
    var screenFontScale: CGFloat { PresentationManager.fontScale(forHeight: min(screen.width, screen.height)) }
    var fontScale: CGFloat { screenFontScale * scale }
}

enum SlideSurface {
    /// What people see: a box with nothing to show is not there.
    case output
    /// The output, small. No video plays in it: only one surface can draw the
    /// one that is live.
    case preview
    /// Where boxes are placed: an empty one says what it is for.
    case editor
}

/// One box of a layout, with what it shows of a slide. A view of its own: while
/// a box is moved the others are neither styled nor measured again.
struct LayoutBox: View {
    let look: SlideLook
    /// Its place in the order: see `sectionToken` and the others.
    let token: String
    /// nil: nothing is on the screen, except media that always is.
    let slide: PresentationManager.SlideValues?
    let canvas: BoxCanvas
    let surface: SlideSurface
    /// The video of the slide, where it may play.
    var player: AVPlayer?
    var opacity = 1.0
    /// It is there, and the output is black: the next slide comes with its own
    /// effect, and this one is not seen going.
    var isUnseen = false

    var body: some View {
        switch boxIdentity(fromToken: token) {
        case .section(let section): if let slide { builtIn(section, slide) }
        case .custom(let id): if let slide, let box = look.customBox(id) { custom(box, slide) }
        case .media(let id): if let box = look.mediaBox(id) { media(box) }
        case nil: EmptyView()
        }
    }

    private var visibility: Double { isUnseen ? 0 : 1 }

    /// While boxes are placed, those of other slides are there as well.
    private func isShown(_ isVisible: Bool, scope: String) -> Bool {
        isVisible && (surface == .editor || slide?.matches(scope: scope) != false)
    }

    @ViewBuilder
    private func builtIn(_ section: TextBoxSection, _ slide: PresentationManager.SlideValues) -> some View {
        if isShown(look.isVisible(section), scope: look.scope(of: section)) {
            if section == .chords {
                if slide.hasChords {
                    ChordChartText(lines: look.chordLines(slide), lyricStyle: look.style(of: .chords), chordStyle: look.chordStyle(),
                                   rect: look.frame(of: .chords).rect(in: canvas.size), fontScale: canvas.fontScale)
                        .opacity(opacity * visibility)
                        .id(identity(slide.mainText))
                        .transition(effect)
                }
            } else if !(section == .verseContent && look.chordsReplaceVerse(slide, onEverySlide: surface == .editor)) {
                let source = look.source(of: section)
                ticking(source, look.sourceFormat(of: section), label: source == "auto" ? "" : source) { look.text(of: section, slide, now: $0) } box: { text in
                    SectionBox(look: look, section: section, text: text, runs: slide.mainRuns, canvas: canvas, opacity: opacity)
                }
            }
        }
    }

    @ViewBuilder
    private func custom(_ box: PresentationManager.CustomTextBox, _ slide: PresentationManager.SlideValues) -> some View {
        if isShown(box.isVisible, scope: box.displayOnRaw) {
            ticking(box.sourceRaw, box.sourceFormatRaw, label: box.sourceRaw) { box.text(slide, now: $0) } box: { text in
                BoxTextView(text: text, style: look.style(ofCustom: box.style), frame: box.frame, canvas: canvas, opacity: opacity)
            }
        }
    }

    @ViewBuilder
    private func media(_ box: PresentationManager.MediaBox) -> some View {
        if isShown(box.isVisible, scope: box.displayOnRaw), surface == .editor || box.isShown(with: slide == nil ? nil : look.key) {
            let content = box.isLive ? slide : nil
            // A photo or a page comes and goes like any other text; a logo
            // stays where it is from one slide to the next.
            MediaBoxContent(box: box, slide: content, canvas: canvas, surface: surface, player: player, framing: look.framing(of: content?.mediaURL))
                .allowsHitTesting(false)
                .opacity(visibility)
                .id(identity("\(content?.mediaURL?.path ?? "")|\(content?.slideIndex ?? 0)"))
                .transition(effect)
        }
    }

    /// A clock draws itself again, and is the same box all the time. Any other
    /// text is another one with other words: it comes and goes with its effect.
    @ViewBuilder
    private func ticking<Box: View>(_ source: String, _ format: String, label: String, text: @escaping (Date) -> String,
                                    @ViewBuilder box: @escaping (String) -> Box) -> some View {
        if let tick = PresentationManager.clockTick(source: source, format: format) {
            // On the full second or minute: counted from when the slide was
            // shown, the clock was up to a minute late.
            let start = Date(timeIntervalSinceReferenceDate: (Date.now.timeIntervalSinceReferenceDate / tick).rounded(.down) * tick)
            TimelineView(.periodic(from: start, by: tick)) { box(text($0.date)) }
                .opacity(visibility)
                .transition(effect)
        } else {
            let words = text(.now)
            let shown = words.isEmpty && surface == .editor && !label.isEmpty ? PresentationManager.sourceOptionLabel(label, for: look.key) : words
            if !shown.isEmpty {
                box(shown).opacity(visibility).id(identity(shown)).transition(effect)
            }
        }
    }

    // Effects are for people to see. On the card the next slide is there at
    // once: a reference with a delay of its own stayed beside another verse.
    private func identity(_ content: String) -> String { surface == .output ? token + "|" + content : token }
    private var effect: AnyTransition { surface == .output ? look.transition(of: token, for: look.pm.lastChange) : .identity }
}

/// A built-in box with text: that, or the words of a verse over their Greek or
/// Hebrew.
private struct SectionBox: View {
    let look: SlideLook
    let section: TextBoxSection
    let text: String
    let runs: [VerseRun]
    let canvas: BoxCanvas
    let opacity: Double

    var body: some View {
        // The runs ARE the verse: a verse box set to show a clock or a text of
        // its own has none to draw.
        let isVerse = section == .verseContent && look.key == "bible" && ["auto", "mainText"].contains(look.source(of: section))
        let options = look.options, style = look.style(of: section), frame = look.frame(of: section), common = look.text
        let runs = options.multiVerseShowNumbers && !runs.isEmpty ? number + runs : runs
        if isVerse, look.showsInterlinear, interlinearHasContent(runs, options: options) {
            InterlinearText(columns: interlinearColumns(from: runs), style: style, options: options,
                            wocColor: common.wocStyleEnabled ? common.wocColor : style.color, rect: frame.rect(in: canvas.size), fontScale: canvas.fontScale)
                .opacity(opacity)
        } else {
            BoxTextView(text: text, style: style, frame: frame, canvas: canvas,
                        runs: isVerse && common.wocStyleEnabled ? runs : [], wocColor: common.wocColor, opacity: opacity)
        }
    }

    /// "(17) " before the words. It is in the text alone, and the runs are those of
    /// the bare verse: a verse of Jesus was shown without its number.
    private var number: [VerseRun] {
        text.prefixMatch(of: #/\([^()]*\d[^()]*\) /#).map { [VerseRun(text: String($0.output), kind: "plain")] } ?? []
    }
}

/// Text in its box.
struct BoxTextView: View {
    @Environment(PresentationManager.self) private var pm

    let text: String
    let style: PresentationManager.ResolvedBoxStyle
    let frame: PresentationManager.TextBoxFrame
    let canvas: BoxCanvas
    /// The words of a verse by kind, for the words of Jesus in their colour.
    var runs: [VerseRun] = []
    var wocColor = Color.red
    var opacity = 1.0

    var body: some View {
        let rect = frame.rect(in: canvas.size)
        let scale = canvas.fontScale
        let fitted = fittedSize
        let size = fitted ?? CGFloat(style.fontSize) * scale
        composed
            .tracking(style.tracking * scale)
            .font(style.font(at: size))
            .multilineTextAlignment(style.hAlign)
            .lineSpacing(style.lineSpacing * size * 0.1)
            // A little slack under a fitted size: AppKit's measurement and
            // SwiftUI's layout can differ by a line, and cutting it off is worse.
            .minimumScaleFactor(fitted == nil ? 0.3 : 0.9)
            .boxShadow(style, scale: scale)
            .padding(.horizontal, CGFloat(style.padding) * scale)
            .frame(width: rect.width, height: rect.height, alignment: style.frameAlignment)
            .position(x: rect.midX, y: rect.midY)
    }

    /// Every run is coloured by itself: a colour set around the whole text
    /// would replace theirs.
    private var composed: Text {
        guard runs.contains(where: { $0.kind == "woc" }) else {
            return Text(style.display(text)).foregroundColor(style.color.opacity(style.opacity * opacity))
        }
        return runs.reduce(Text("")) { text, run in
            text + Text(style.display(run.text))
                .foregroundColor((run.kind == "woc" ? wocColor : style.color).opacity(style.opacity * opacity))
        }
    }

    private var fittedSize: CGFloat? {
        guard style.autoFit else { return nil }
        let scale = canvas.screenFontScale
        return pm.fitter.size(
            text: style.display(text), boxSize: frame.rect(in: canvas.screen).size,
            maxSize: CGFloat(style.fontSize) * scale, padding: CGFloat(style.padding) * scale,
            fontName: style.fontName, cut: style.fontSize, lineSpacing: style.lineSpacing,
            weight: style.weight, tracking: CGFloat(style.tracking) * scale
        ) * canvas.scale
    }
}

extension View {
    func boxShadow(_ style: PresentationManager.ResolvedBoxStyle, scale: CGFloat) -> some View {
        shadow(color: style.shadowEnabled ? style.shadowColor : .clear,
               radius: style.shadowEnabled ? style.shadowRadius * scale : 0,
               y: style.shadowEnabled ? 2 * scale : 0)
    }
}

// MARK: - Behind the boxes

struct SlideBackground: View {
    let background: PresentationManager.ActiveBackground
    /// A GIF or a video moves.
    var plays = true

    var body: some View {
        // Never larger than the slide: a photo of another shape made the stack
        // it is in as large as itself, and moved every box on the card.
        Color.clear
            .overlay {
                ZStack {
                    if background.showColor { BackgroundColors(colors: background.colors) }
                    if background.useMedia { BackgroundMediaView(background: background, plays: plays) }
                }
            }
            .clipped()
    }
}

struct BackgroundColors: View {
    let colors: [Color]

    var body: some View {
        if colors.count > 1 { LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom) } else { colors.first ?? .black }
    }
}
