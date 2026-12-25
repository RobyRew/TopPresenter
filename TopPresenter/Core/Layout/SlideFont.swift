//
//  SlideFont.swift
//  TopPresenter
//
//  The letters of a slide, for drawing them and for measuring them.
//

import AppKit
import CoreText
import os
import SwiftUI

/// Apple's own typefaces are cut for each size: at nine points a line is a fifth
/// longer than the same line at 72. A small picture of a slide broke its lines
/// where the screen did not. Here a size has two numbers: how large the letters
/// are drawn, and the size they are cut for, which is the one that is set for a
/// screen 1080 points high, on every canvas.
nonisolated enum SlideFont {
    private struct Face: Hashable {
        var name: String, cut: CGFloat, weight: CGFloat
    }

    /// Asked for every text of every small picture.
    private static let faces = OSAllocatedUnfairLock<[Face: NSFontDescriptor]>(uncheckedState: [:])

    /// `name`: empty or "System" is the font of the system, and so is one that is
    /// not on this Mac.
    static func make(_ name: String, size: CGFloat, cut: CGFloat, weight: NSFont.Weight) -> NSFont {
        let face = Face(name: name, cut: max(cut.rounded(), 1), weight: weight.rawValue)
        let descriptor = faces.withLockUnchecked { faces in
            if let known = faces[face] { return known }
            let new = cutting(face)
            // Sizes come out of a slider: a hundred of them are soon there.
            if faces.count > 400 { faces.removeAll() }
            faces[face] = new
            return new
        }
        // Not NSFont's own initializer: it forgets the cut of a named font.
        return CTFontCreateWithFontDescriptor(descriptor, size, nil)
    }

    private static func cutting(_ face: Face) -> NSFontDescriptor {
        var font = NSFont.systemFont(ofSize: face.cut, weight: NSFont.Weight(rawValue: face.weight))
        if !face.name.isEmpty, face.name != "System", let named = NSFont(name: face.name, size: face.cut) { font = heavy(named, face.weight) }
        return CTFontDescriptorCreateCopyWithAttributes(font.fontDescriptor, [kCTFontOpticalSizeAttribute: face.cut] as CFDictionary)
    }

    /// The face of its family that SwiftUI takes for `.custom(name).weight(w)`.
    /// Asked by its name and a weight, a font stays the face it is: text in bold
    /// was measured in the regular one.
    private static func heavy(_ font: NSFont, _ weight: CGFloat) -> NSFont {
        guard let family = font.familyName else { return font }
        func weigh(_ font: NSFont) -> CGFloat { (CTFontCopyTraits(font) as? [CFString: Any])?[kCTFontWeightTrait] as? CGFloat ?? 0 }
        let traits = [kCTFontWeightTrait: weight]
        let found = CTFontCreateWithFontDescriptor(CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family, kCTFontTraitsAttribute: traits] as CFDictionary), font.pointSize, nil) as NSFont
        // As far away on the other side: Avenir Next has nothing between its
        // thinnest and the regular one.
        return found.familyName == family && abs(weigh(found) - weight) < abs(weigh(font) - weight) - 0.01 ? found : font
    }
}

extension Font {
    /// The font of the system on a slide: `size` for a screen 1080 points high.
    static func onSlide(_ size: CGFloat, scale: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font(SlideFont.make("", size: size * scale, cut: size, weight: PresentationManager.nsWeight(weight)))
    }
}
