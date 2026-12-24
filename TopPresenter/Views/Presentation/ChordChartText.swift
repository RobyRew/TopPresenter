//
//  ChordChartText.swift
//  TopPresenter
//
//  Renders chord-over-lyric lines (a lead-sheet / chord chart) for the chords
//  casetá. The lyrics use the box's main style; the chord LETTERS use a second,
//  fully independent style (font, size, weight, color). Each chord is positioned by
//  the MEASURED width of the lyric prefix up to its character offset, so alignment
//  holds for ANY lyric font (proportional or monospaced) and any chord size.
//
//  Chords arrive ALREADY transposed/capo-adjusted (see PresentationManager.
//  applyChordTranspose); the whole chart auto-fits its box.
//

import SwiftUI
import AppKit

struct ChordChartText: View {
    let lines: [SongLine]
    let lyricStyle: PresentationManager.ResolvedBoxStyle
    let chordStyle: PresentationManager.ResolvedBoxStyle
    let rect: CGRect
    let fontScale: CGFloat

    private var lyricBase: CGFloat { CGFloat(lyricStyle.fontSize) * fontScale }
    private var chordBase: CGFloat { CGFloat(chordStyle.fontSize) * fontScale }
    private let lyricLineFactor: CGFloat = 1.18
    private let chordBandFactor: CGFloat = 1.1
    /// Between two lines: a little, and what the theme asks for.
    private var groupSpacingFactor: CGFloat { 0.22 + CGFloat(lyricStyle.lineSpacing) * 0.1 }

    var body: some View {
        let fit = fitScale
        let lyricSize = max(lyricBase * fit, 5)
        let chordSize = max(chordBase * fit, 4)
        let lyricFont = nsFont(lyricStyle, size: lyricSize)

        VStack(alignment: .leading, spacing: lyricSize * groupSpacingFactor) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                lineView(line, lyricSize: lyricSize, chordSize: chordSize, lyricFont: lyricFont, tracking: tracking * fit)
            }
        }
        .padding(.horizontal, CGFloat(lyricStyle.padding) * fontScale)
        .frame(width: rect.width, height: rect.height, alignment: lyricStyle.frameAlignment)
        .position(x: rect.midX, y: rect.midY)
    }

    @ViewBuilder
    private func lineView(_ line: SongLine, lyricSize: CGFloat, chordSize: CGFloat, lyricFont: NSFont, tracking: CGFloat) -> some View {
        let lyric = line.text.isEmpty ? " " : lyricStyle.display(line.text)
        VStack(alignment: .leading, spacing: 0) {
            if !line.chords.isEmpty {
                // An invisible copy of the lyric sets the row width; chords float on top,
                // each offset by the measured width of the lyric up to its position.
                Text(lyric)
                    .tracking(tracking)
                    .font(Font(lyricFont))
                    .opacity(0)
                    .frame(height: chordSize * chordBandFactor, alignment: .topLeading)
                    .clipped()
                    .overlay(alignment: .topLeading) {
                        let placed = placedChords(line, lyricFont: lyricFont,
                                                  chordFont: nsFont(chordStyle, size: chordSize), tracking: tracking)
                        ZStack(alignment: .topLeading) {
                            ForEach(Array(placed.enumerated()), id: \.offset) { _, chord in
                                Text(chord.sym)
                                    .font(chordStyle.font(at: chordSize))
                                    .foregroundColor(chordStyle.color.opacity(chordStyle.opacity))
                                    .fixedSize()
                                    .offset(x: chord.x, y: 0)
                            }
                        }
                    }
            }
            Text(lyric)
                .tracking(tracking)
                .font(Font(lyricFont))
                .foregroundColor(lyricStyle.color.opacity(lyricStyle.opacity))
        }
        .fixedSize(horizontal: false, vertical: true)
        .boxShadow(lyricStyle, scale: fontScale)
    }

    /// Letter spacing on this canvas, before the chart is made to fit.
    private var tracking: CGFloat { CGFloat(lyricStyle.tracking) * fontScale }

    // MARK: Auto-fit

    /// Single scale factor (≤1) that makes the whole chart fit the box. Widths are
    /// measured at the base lyric size, so they scale linearly with `fit`.
    private var fitScale: CGFloat {
        guard !lines.isEmpty else { return 1 }
        let lyricFont = nsFont(lyricStyle, size: lyricBase)
        let chordFont = nsFont(chordStyle, size: chordBase)
        var widest: CGFloat = 1
        for line in lines {
            var w = width(lyricStyle.display(line.text), font: lyricFont, tracking: tracking)
            if let last = placedChords(line, lyricFont: lyricFont, chordFont: chordFont, tracking: tracking).last {
                w = max(w, last.x + last.width)
            }
            widest = max(widest, w)
        }
        let rows = lines.reduce(CGFloat(0)) { acc, line in
            acc + (line.chords.isEmpty ? 0 : chordBase * chordBandFactor) + lyricBase * lyricLineFactor
        }
        let totalH = rows + CGFloat(max(lines.count - 1, 0)) * lyricBase * groupSpacingFactor
        let availW = max(rect.width - 2 * CGFloat(lyricStyle.padding) * fontScale, 1)
        let availH = max(rect.height, 1)
        return min(1, availW / widest, availH / max(totalH, 1))
    }

    // MARK: Measuring helpers

    /// The chords of a line, left to right, each at the width of the lyric
    /// before it, but never on top of the chord before: a chord-only line
    /// („[G] [D] [Em] [C]", lyric of three spaces) and chords past the end of
    /// a short lyric were all drawn at nearly the same x.
    private func placedChords(_ line: SongLine, lyricFont: NSFont,
                              chordFont: NSFont, tracking: CGFloat) -> [(sym: String, x: CGFloat, width: CGFloat)] {
        let gap = chordFont.pointSize * 0.35
        var end: CGFloat = 0
        var first = true
        return line.chords.sorted { $0.pos < $1.pos }.map { chord in
            let width = (chord.sym as NSString).size(withAttributes: [.font: chordFont]).width
            let wanted = prefixWidth(line.text, chord.pos, font: lyricFont, tracking: tracking)
            let x = first ? wanted : max(wanted, end + gap)
            first = false
            end = x + width
            return (chord.sym, x, width)
        }
    }

    /// Where a chord goes: the width of the words before it, as they are shown.
    /// Capitals are longer than small letters, and "ß" becomes two of them, so
    /// the part before the chord is changed first and measured after.
    private func prefixWidth(_ text: String, _ pos: Int, font: NSFont, tracking: CGFloat) -> CGFloat {
        let n = min(max(pos, 0), text.count)
        return n == 0 ? 0 : width(lyricStyle.display(String(text.prefix(n))), font: font, tracking: tracking)
    }

    private func width(_ text: String, font: NSFont, tracking: CGFloat) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font, .kern: tracking]).width
    }

    private func nsFont(_ style: PresentationManager.ResolvedBoxStyle, size: CGFloat) -> NSFont {
        if style.fontName.isEmpty || style.fontName == "System" {
            return NSFont.systemFont(ofSize: size, weight: PresentationManager.nsWeight(style.weight))
        }
        return NSFont(name: style.fontName, size: size)
            ?? NSFont.systemFont(ofSize: size, weight: PresentationManager.nsWeight(style.weight))
    }
}
