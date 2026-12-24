//
//  Palette.swift
//  TopPresenter
//
//  What a colour means, everywhere. Red is what people see now, the accent is
//  what comes next, and everything else is ink: what is chosen in a list is a
//  grey ground, not a blue one. The parts of a song have a colour each, so that
//  a chorus is found without reading; nothing else wears those.
//  Whoever wants the open row in a colour chooses one in Settings.
//
//  The bright ones are for lines, rings and coloured words. White words stand
//  on a `…Fill`, which is dark enough for them (4.5 : 1 or more).
//

import SwiftUI

nonisolated enum Palette {
    static let live = Color(light: 0xD4372C, dark: 0xFF453A)
    static let liveFill = Color(light: 0xD4372C, dark: 0xD4372C)
    /// The output is frozen.
    static let held = Color(light: 0x0A78B5, dark: 0x5AC8F5)
    static let heldFill = Color(light: 0x0A78B5, dark: 0x0A78B5)
    /// Something is not as it should be: no screen, a missing file. Dark words
    /// on it, never white ones.
    /// Loud enough: only in a level meter.
    static let meter = Color(light: 0x2E8B57, dark: 0x3CCB7F)
    static let warning = Color(light: 0xB36B00, dark: 0xFFB340)
    static let warningFill = Color(light: 0xFFB340, dark: 0xFFB340)
    static let onWarning = Color(light: 0x1A1206, dark: 0x1A1206)

    /// The strongest there is: a hold that is on.
    static let ink = Color(light: 0x1C1C1F, dark: 0xFFFFFF)
    static let onInk = Color(light: 0xFFFFFF, dark: 0x111113)
    /// A switch of a tile that is on, a number of things not yet seen.
    static let toggleFill = Color(light: 0x5F6368, dark: 0x5F6368)
    /// Switches and sliders, by the tint of every window. In the accent they
    /// looked like something that comes next.
    static let control = Color(light: 0x5F6368, dark: 0x85858D)

    /// Behind slides, darker than the lists beside it: the slides stand on it.
    static let stage = Color(light: 0xEDEDF0, dark: 0x161618)
    /// Lists and columns.
    static let panel = Color(light: 0xFAFAFB, dark: 0x1F1F22)
    /// What stands on a panel or on the stage and can be pressed.
    static let raised = Color(light: 0xFFFFFF, dark: 0x2C2C30)
    static let raisedHover = Color(light: 0xF1F1F4, dark: 0x38383D)
    static let hairline = Color.primary.opacity(0.1)
    /// Under the row that is open, and under the one the pointer is on.
    @MainActor static var chosen: Color { AccentStore.shared.openRow }
    static let hover = Color.primary.opacity(0.06)

    /// Second lines, numbers, keys, times: smaller than the first line, and
    /// still to be read. The system's own secondary grey is too light for that
    /// on these grounds.
    static let secondary = Color(light: 0x5E5E66, dark: 0xA8A8B0)

    static let verse = Color(light: 0x56647D, dark: 0xA9B6CC)
    static let chorus = Color(light: 0xB36B00, dark: 0xFFB340)
    static let bridge = Color(light: 0x7A35B5, dark: 0xC58BFF)
    static let prechorus = Color(light: 0x08655B, dark: 0x4FD6C8)
    static let other = Color(light: 0x5E5E66, dark: 0xA0A0AA)
}

nonisolated extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(rgb: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
}

nonisolated extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }

    /// How bright it is to the eye, as WCAG counts it.
    var luminance: Double {
        guard let color = usingColorSpace(.sRGB) else { return 0 }
        func linear(_ value: CGFloat) -> Double { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
    }

    /// The same colour, no lighter than white words can be read on.
    var underWhite: NSColor {
        guard var color = usingColorSpace(.sRGB) else { return self }
        while 1.05 / (color.luminance + 0.05) < 4.5, color.brightnessComponent > 0.05 {
            color = NSColor(hue: color.hueComponent, saturation: min(color.saturationComponent * 1.02, 1), brightness: color.brightnessComponent * 0.96, alpha: 1)
                .usingColorSpace(.sRGB) ?? color
        }
        return color
    }

    /// Red enough to be taken for "on the screen".
    var isRed: Bool {
        guard let color = usingColorSpace(.sRGB), color.saturationComponent > 0.35 else { return false }
        return color.hueComponent < 0.045 || color.hueComponent > 0.93
    }
}

extension View {
    /// What every window of the app has: switches, sliders and menus in grey,
    /// because the accent says what comes next, and a title bar on the ground of
    /// the lists. That of macOS was lighter than all that stands under it, and
    /// in Settings the rows showed through it. From macOS 26 it is of glass.
    @ViewBuilder func windowGrounds() -> some View {
        if #available(macOS 26, *) {
            tint(Palette.control)
        } else {
            tint(Palette.control).toolbarBackground(Palette.panel, for: .windowToolbar).toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        }
    }
}
