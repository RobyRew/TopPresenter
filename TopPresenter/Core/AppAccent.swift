//
//  AppAccent.swift
//  TopPresenter
//
//  The accent: what comes next, and the one button that shows it. One of four
//  colours that cannot be taken for the red of the screen or for the parts of a
//  song, the accent of macOS, or a colour of one's own; a red one is refused.
//
//  View code uses `appAccent` for lines, rings and words and `appAccentFill`
//  under white words, never `Color.accentColor`, which reads the asset catalogue.
//  Read in a `body`, a change in the settings draws it again. The system's
//  controls get it through the `.tint` of the windows.
//

import Observation
import SwiftUI

enum AppAccentOption: String, CaseIterable, Identifiable {
    case blue, indigo, green, graphite
    case system
    /// Of the colour well.
    case custom

    var id: String { rawValue }

    static let presets: [AppAccentOption] = [.blue, .indigo, .green, .graphite]

    /// Under white words, and as a line on a dark ground; nil: worked out from
    /// the colour that was chosen.
    var pair: (fill: UInt32, line: UInt32)? {
        switch self {
        case .blue: (0x3B6AF0, 0x4C8DFF)
        case .indigo: (0x5B5BD6, 0x8F8FF5)
        case .green: (0x2E7D32, 0x5CC46A)
        case .graphite: (0x5F6368, 0xB4B8BE)
        case .system, .custom: nil
        }
    }

    var localizedName: String {
        switch self {
        case .system: String(localized: "Sistem", comment: "Accent option")
        case .blue: String(localized: "Albastru", comment: "Accent option")
        case .indigo: String(localized: "Indigo", comment: "Accent option")
        case .green: String(localized: "Verde", comment: "Accent option")
        case .graphite: String(localized: "Grafit", comment: "Accent option")
        case .custom: String(localized: "Personalizat", comment: "Accent option")
        }
    }
}

@MainActor
@Observable
final class AccentStore {
    static let shared = AccentStore()

    var option: AppAccentOption {
        didSet { UserDefaults.standard.set(option.rawValue, forKey: "appAccentColor") }
    }
    /// Of the colour well; used with `.custom`.
    var customAccent: Color {
        didSet { Self.store(customAccent, key: "appAccentCustom") }
    }

    /// Under the row that is open.
    enum RowColor: String, CaseIterable { case grey, accent, custom }
    var rowColor: RowColor {
        didSet { UserDefaults.standard.set(rowColor.rawValue, forKey: "openRowColor") }
    }
    /// Of the colour well; used with `.custom`.
    var customRow: Color {
        didSet { Self.store(customRow, key: "appHighlightCustom") }
    }

    var openRow: Color {
        switch rowColor {
        case .grey: Color.primary.opacity(0.12)
        case .accent: accent.opacity(0.24)
        case .custom: customRow.opacity(0.3)
        }
    }

    private var chosen: NSColor { option == .custom ? NSColor(customAccent) : .controlAccentColor }

    /// Read when it is drawn, so that it follows the accent of macOS. Dark
    /// grounds get a lighter one: a line of the same blue was hard to see.
    var accent: Color {
        if let pair = option.pair { return Color(light: pair.fill, dark: pair.line) }
        let chosen = chosen
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            var color = Self.notRed(chosen)
            while isDark, color.luminance < 0.24, let lighter = color.blended(withFraction: 0.12, of: .white) { color = lighter }
            return color
        })
    }

    var accentFill: Color {
        if let pair = option.pair { return Color(light: pair.fill, dark: pair.fill) }
        let chosen = chosen
        return Color(nsColor: NSColor(name: nil) { _ in Self.notRed(chosen).underWhite })
    }

    private nonisolated static func notRed(_ color: NSColor) -> NSColor {
        let color = color.usingColorSpace(.sRGB) ?? NSColor(rgb: 0x3B6AF0)
        return color.isRed ? NSColor(rgb: 0x3B6AF0) : color
    }

    init() {
        let defaults = UserDefaults.standard
        let stored = defaults.string(forKey: "appAccentColor") ?? ""
        customAccent = Self.load(key: "appAccentCustom") ?? Color(nsColor: .controlAccentColor)
        option = AppAccentOption(rawValue: stored) ?? .blue
        // One of the colours that were offered before stays what it is.
        let earlier: [String: NSColor] = ["purple": .systemPurple, "pink": .systemPink, "orange": .systemOrange, "yellow": .systemYellow,
                                          "teal": .systemTeal, "mint": .systemMint, "brown": .systemBrown]
        // A colour of the rows that was not the accent stays too.
        let row = defaults.string(forKey: "appHighlightOption") ?? ""
        let rowPreset = AppAccentOption(rawValue: row)?.pair.map { NSColor(rgb: $0.line) } ?? earlier[row] ?? .controlAccentColor
        customRow = (row == AppAccentOption.custom.rawValue ? Self.load(key: "appHighlightCustom") : nil) ?? Color(nsColor: rowPreset)
        rowColor = RowColor(rawValue: defaults.string(forKey: "openRowColor") ?? "")
            ?? (defaults.object(forKey: "appHighlightFollows") as? Bool == false ? .custom : .grey)
        if let color = earlier[stored] {
            customAccent = Color(nsColor: color)
            option = .custom
        }
    }

    private static func store(_ color: Color, key: String) {
        guard let color = NSColor(color).usingColorSpace(.sRGB) else { return }
        UserDefaults.standard.set([color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map(Double.init), forKey: key)
    }

    private static func load(key: String) -> Color? {
        guard let parts = UserDefaults.standard.array(forKey: key) as? [Double], parts.count == 4 else { return nil }
        return Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2], opacity: parts[3])
    }
}

/// What comes next: lines, rings, words.
@MainActor var appAccent: Color { AccentStore.shared.accent }
/// The same under white words.
@MainActor var appAccentFill: Color { AccentStore.shared.accentFill }
