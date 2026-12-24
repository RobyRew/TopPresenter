//
//  VerseFitter.swift
//  TopPresenter
//
//  The size at which a text fits its box.
//

import AppKit
import SwiftUI

final class VerseFitter {
    /// Cache key for an auto-fit computation. The binary search below measures text
    /// up to 17 times — without this, every SwiftUI body evaluation of the output AND
    /// the preview card would redo all that layout work.
    ///
    /// The geometry is QUANTISED, and that is the point. Continuous values made every
    /// frame of a gesture a fresh key: measured at **4.4 ms per delta** while resizing
    /// a box and **4.0 ms** while dragging the size slider, against 0.002 ms for a
    /// cache hit. Moving a box was always fine — `rect(in:).size` depends on
    /// width/height, not x/y — so this is specifically about resizing and sliders.
    ///
    /// Quantisation rounds in the SAFE direction: box smaller, cap smaller, padding
    /// and line spacing larger. A reused fit therefore always belongs to a box at
    /// least as tight as the real one, so text can never overflow because of it.
    /// Integers, in units of `quantum`, so hashing is cheap too.
    private struct FitCacheKey: Equatable, Hashable {
        let text: String
        let boxWidth: Int
        let boxHeight: Int
        let maxSize: Int
        let fontName: String
        let lineSpacing: Int
        let padding: Int
        let weight: Int
        let tracking: Int
    }

    /// Granularity for the fit key. 1/4 pt for the cap and padding — far below what
    /// any eye can see in a fitted font size.
    private static let fitQuantum: Double = 0.25

    /// The BOX gets a whole point, because it is the value a resize gesture sweeps
    /// continuously: at 1/4 pt a drag still minted a fresh key almost every frame.
    /// One point of a ~240 pt box is 0.4%, so the fitted size lands within a
    /// fraction of a percent of optimal — and always on the safe side, since the
    /// box is rounded DOWN.
    private static let fitBoxQuantum: Double = 1.0

    private static func fitKey(
        text: String, boxSize: CGSize, maxSize: CGFloat, padding: CGFloat,
        fontName: String, lineSpacing: Double, weight: Font.Weight = .regular, tracking: CGFloat = 0
    ) -> (key: FitCacheKey, boxSize: CGSize, maxSize: CGFloat, padding: CGFloat, lineSpacing: Double,
          tracking: CGFloat) {
        let q = fitQuantum
        let bq = fitBoxQuantum
        // Down for the box and the cap, up for padding and spacing: every rounding
        // makes the measured layout tighter than the real one, never looser.
        let w = (boxSize.width / bq).rounded(.down)
        let h = (boxSize.height / bq).rounded(.down)
        let m = (Double(maxSize) / q).rounded(.down)
        let p = (Double(padding) / q).rounded(.up)
        let ls = (lineSpacing / 0.01).rounded(.up)
        let t = (Double(tracking) / q).rounded(.up)
        return (
            FitCacheKey(text: text, boxWidth: Int(w), boxHeight: Int(h),
                        maxSize: Int(m), fontName: fontName,
                        lineSpacing: Int(ls), padding: Int(p),
                        weight: Int((PresentationManager.nsWeight(weight).rawValue * 100).rounded()), tracking: Int(t)),
            CGSize(width: w * bq, height: h * bq),
            CGFloat(m * q),
            CGFloat(p * q),
            ls * 0.01,
            CGFloat(t * q)
        )
    }

    /// Keyed by request, NOT a single slot. As one slot it was worthless in exactly
    /// the case it was written for: with two auto-fit boxes on screen (the verse box
    /// plus an auto-fit custom box) every call saw a different key, missed, and
    /// overwrote the slot with its own — so both boxes re-ran the ≤17-measurement
    /// binary search on every single body evaluation.
    private var fitCache: [FitCacheKey: CGFloat] = [:]

    /// Bounded so a long service (every verse of a chapter, every slide of a set)
    /// cannot grow it without limit. Eviction is oldest-first, NOT wholesale:
    /// clearing everything meant one resize gesture's junk keys evicted the entries
    /// the live output was using, and the very next frame re-measured them —
    /// measured at 2.17 ms to re-fit a key that had been hot moments earlier.
    private static let fitCacheLimit = 512

    /// Insertion order, for evicting the oldest quarter when the cache fills.
    private var fitCacheOrder: [FitCacheKey] = []

    /// The largest size up to `maxSize` at which the text is inside the box, as
    /// it is drawn: `text` after its transform, with its weight and letter
    /// spacing, everything in the points of the same screen.
    func size(
        text: String, boxSize: CGSize, maxSize: CGFloat, padding: CGFloat,
        fontName: String, lineSpacing: Double,
        weight: Font.Weight = .regular, tracking: CGFloat = 0
    ) -> CGFloat {
        guard !text.isEmpty else { return maxSize }

        // Quantise, then measure against the QUANTISED geometry, so one key always
        // yields one answer regardless of which real size asked for it first.
        let q = Self.fitKey(text: text, boxSize: boxSize, maxSize: maxSize,
                            padding: padding, fontName: fontName, lineSpacing: lineSpacing,
                            weight: weight, tracking: tracking)
        if let hit = fitCache[q.key] { return hit }

        let measure = { (size: CGFloat) in
            Self.fits(text, size: size, boxSize: q.boxSize, padding: q.padding,
                      fontName: fontName, lineSpacing: q.lineSpacing,
                      weight: PresentationManager.nsWeight(weight), tracking: q.tracking)
        }
        let minSize: CGFloat = 10.0
        var result = q.maxSize
        if !measure(q.maxSize) {
            var lo = minSize
            var hi = q.maxSize
            var best = minSize
            // Stop on PRECISION rather than a fixed 16 iterations: the answer is a
            // font size, and an eighth of a point is already invisible. Saves roughly
            // a third of the measurements on every miss.
            while hi - lo > 0.125 {
                let mid = (lo + hi) / 2.0
                if measure(mid) {
                    best = mid
                    lo = mid
                } else {
                    hi = mid
                }
            }
            result = max(best, minSize)
        }

        if fitCache.count >= Self.fitCacheLimit {
            // Drop the oldest quarter, keeping whatever the live output is using.
            let drop = Self.fitCacheLimit / 4
            for old in fitCacheOrder.prefix(drop) { fitCache.removeValue(forKey: old) }
            fitCacheOrder.removeFirst(min(drop, fitCacheOrder.count))
        }
        fitCache[q.key] = result
        fitCacheOrder.append(q.key)
        return result
    }

    /// Whether the text, set at this size, is inside the box.
    static func fits(_ text: String, size: CGFloat, boxSize: CGSize, padding: CGFloat, fontName: String, lineSpacing: Double,
                     weight: NSFont.Weight, tracking: CGFloat) -> Bool {
        let system = NSFont.systemFont(ofSize: size, weight: weight)
        var font = system
        if fontName != "System", !fontName.isEmpty, let base = NSFont(name: fontName, size: size) {
            // The same face SwiftUI picks for `.custom(name).weight(w)`.
            let descriptor = base.fontDescriptor.addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue]])
            font = NSFont(descriptor: descriptor, size: size) ?? base
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = CGFloat(lineSpacing) * size * 0.1
        let height = (text as NSString).boundingRect(
            with: CGSize(width: max(boxSize.width - padding * 2, 50), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font, .paragraphStyle: paragraph, .kern: tracking]).height
        return height <= max(boxSize.height * 0.98, 20)
    }
}

/// Everything that decides how many verses go into the verse box, in the points
/// of the display it is on. Counting left out the weight, the letter spacing,
/// the capitals and the theme's own wording for several verses, which the
/// output draws: the last verse ran out of the box.
struct VerseBoxMeasure: Hashable {
    var width: Double, height: Double
    var fontName: String, fontSize: Double, weight: Double
    var lineSpacing: Double, tracking: Double, padding: Double
    var transform: String
    var layout: BiblePassage.Layout

    init(style: PresentationManager.ResolvedBoxStyle, box: CGSize, scale: CGFloat, layout: BiblePassage.Layout) {
        width = box.width
        height = box.height
        fontName = style.fontName
        fontSize = style.fontSize * scale
        weight = PresentationManager.nsWeight(style.weight).rawValue
        lineSpacing = style.lineSpacing
        tracking = style.tracking * scale
        padding = style.padding * scale
        transform = style.transformRaw
        self.layout = layout
    }

    /// With a little to spare: SwiftUI can break a line where this does not.
    func fits(_ words: BiblePassage.Words) -> Bool {
        VerseFitter.fits(PresentationManager.transformText(words.text(layout), raw: transform), size: fontSize,
                         boxSize: CGSize(width: width, height: height / 1.05), padding: padding, fontName: fontName, lineSpacing: lineSpacing,
                         weight: NSFont.Weight(rawValue: weight), tracking: tracking)
    }
}

extension PresentationManager {
    /// What verses are counted with: the box for them on the display the output
    /// is on.
    var verseBoxMeasure: VerseBoxMeasure {
        let look = look(in: "bible"), screen = displays.picture.frame.size
        return VerseBoxMeasure(style: look.style(of: .verseContent), box: look.frame(of: .verseContent).rect(in: screen).size,
                               scale: Self.fontScale(forHeight: screen.height), layout: bibleMultiVerse)
    }

    nonisolated static func nsWeight(_ weight: Font.Weight) -> NSFont.Weight {
        switch weight {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        default: return .regular
        }
    }
}
