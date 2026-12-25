//
//  DeckSigns.swift
//  TopPresenter
//
//  Fonts of signs: Wingdings, Webdings, Symbol. They have a code of their own.
//  "à" in Wingdings is an arrow, and most programs write it as U+F0E0. macOS has
//  these fonts, so the signs are drawn with them; in words that are read, sung or
//  edited stands the sign of Unicode that is closest.
//

import AppKit

nonisolated extension DeckRun {
    /// A text in one look, cut where signs of another font stand in it.
    static func parts(_ text: String, _ style: DeckLetters, signs font: String?) -> [DeckRun] {
        guard text.unicodeScalars.contains(where: { DeckFonts.isSign($0) }), !DeckFonts.isOfSigns(style.font) else { return [DeckRun(text: text, style: style)] }
        var out: [DeckRun] = [], isSign: Bool?
        for scalar in text.unicodeScalars {
            if DeckFonts.isSign(scalar) != isSign {
                isSign = DeckFonts.isSign(scalar)
                var style = style
                if isSign == true { style.font = font.flatMap { DeckFonts.isOfSigns($0) ? $0 : nil } ?? "Wingdings" }
                out.append(DeckRun(style: style))
            }
            out[out.count - 1].text.unicodeScalars.append(scalar)
        }
        return out
    }

    /// As it is read. Whole words in such a font are left: somebody has chosen
    /// the wrong one, and the words are what counts.
    var words: String {
        guard DeckFonts.isOfSigns(style.font), !text.unicodeScalars.contains(where: { let own = DeckFonts.byte(of: $0, in: style.font); return own.value > 0xFF && !DeckFonts.isSign(own) && own.value != 0x2028 }),
              text.split(whereSeparator: { !($0.isASCII && $0.isLetter) }).allSatisfy({ $0.count < 3 }) else {
            // The signs between them have no letter to stand for.
            return text.unicodeScalars.reduce(into: "") { $0 += DeckFonts.isSign($1) ? DeckFonts.sign(String($1), in: style.font) : String($1) }
        }
        return text.unicodeScalars.reduce(into: "") { $0 += [0x20, 0x09, 0x0A, 0x0B, 0x0D, 0x2028].contains($1.value) ? String($1) : DeckFonts.sign(String($1), in: style.font) }
    }
}

nonisolated extension DeckFonts {
    static func isOfSigns(_ font: String) -> Bool { font.lowercased().hasPrefix("wingdings") || font.lowercased() == "symbol" || font.lowercased() == "webdings" }

    /// The part of Unicode that is left to each font; these write their code there.
    static func isSign(_ scalar: Unicode.Scalar) -> Bool { (0xF020 ... 0xF0FF).contains(scalar.value) }

    /// The codes from 0x80 to 0x9F, which programs write as the letter Windows has
    /// there: the small round dot of Wingdings as "Ÿ". The dot itself is left out:
    /// it is what stands before a line without a sign of its own.
    private static let ofWindows: [UInt32: UInt32] = [
        0x20AC: 0x80, 0x201A: 0x82, 0x0192: 0x83, 0x201E: 0x84, 0x2026: 0x85, 0x2020: 0x86, 0x2021: 0x87, 0x02C6: 0x88, 0x2030: 0x89, 0x0160: 0x8A, 0x2039: 0x8B, 0x0152: 0x8C, 0x017D: 0x8E,
        0x2018: 0x91, 0x2019: 0x92, 0x201C: 0x93, 0x201D: 0x94, 0x2013: 0x96, 0x2014: 0x97, 0x02DC: 0x98, 0x2122: 0x99, 0x0161: 0x9A, 0x203A: 0x9B, 0x0153: 0x9C, 0x017E: 0x9E, 0x0178: 0x9F,
    ]
    static func byte(of scalar: Unicode.Scalar, in font: String) -> Unicode.Scalar { font.lowercased() == "symbol" ? scalar : ofWindows[scalar.value].flatMap(Unicode.Scalar.init) ?? scalar }

    /// What to hand to the font so that it draws the sign. Symbol is the one that
    /// has its signs under their own numbers on the Mac.
    static func drawn(_ text: String, in font: String) -> String {
        guard isOfSigns(font) else { return text }
        let text = text.unicodeScalars.reduce(into: "") { $0.unicodeScalars.append(byte(of: $1, in: font)) }
        guard font.lowercased() != "symbol", isHere(font) else { return text.unicodeScalars.reduce(into: "") { $0 += $1.value > 0x20 && ($1.value < 0x100 || isSign($1)) ? sign(String($1), in: font) : String($1) } }
        return text.unicodeScalars.reduce(into: "") { $0.unicodeScalars.append((0x21 ... 0xFF).contains($1.value) ? Unicode.Scalar(0xF000 + $1.value) ?? $1 : $1) }
    }

    /// The closest one of Unicode.
    static func sign(_ text: String, in font: String?) -> String {
        guard let font, isOfSigns(font), let scalar = text.unicodeScalars.first.map({ byte(of: $0, in: font) }) else { return text }
        guard scalar.value != 0xF020 else { return " " }
        let code = scalar.value >= 0xF000 ? scalar.value - 0xF000 : scalar.value
        switch font.lowercased() {
        case "symbol": return greek[code].map(String.init) ?? (code < 0x80 ? Unicode.Scalar(code).map(String.init) : nil) ?? "•"
        case "wingdings": return dingbats[code].map(String.init) ?? "•"
        case "wingdings 2": return [0x50: "✓", 0x4F: "✗", 0x51: "☒", 0x52: "☑", 0x97: "•", 0xA3: "□", 0xA2: "■"][code] ?? "•"
        case "wingdings 3": return [0x5B: "←", 0x5C: "→", 0x5D: "↑", 0x5E: "↓", 0x7D: "▶", 0x84: "▶", 0xAD: "▶"][code] ?? "▸"
        default: return [0x34: "▶", 0x33: "◀", 0x35: "▲", 0x36: "▼", 0x61: "✓", 0x72: "✗", 0x59: "♥"][code] ?? "•"
        }
    }

    private static let dingbats: [UInt32: Character] = [
        0x22: "✂", 0x28: "☎", 0x2A: "✉", 0x36: "⌛", 0x3F: "✍", 0x41: "✌", 0x43: "👍", 0x44: "👎", 0x45: "☜", 0x46: "☞", 0x47: "☝", 0x48: "☟", 0x4A: "☺", 0x4C: "☹",
        0x51: "✈", 0x52: "☼", 0x54: "❄", 0x56: "✞", 0x57: "✠", 0x58: "✠", 0x59: "✡", 0x5B: "☯", 0x6C: "●", 0x6E: "▪", 0x6F: "□", 0x70: "□", 0x71: "❑", 0x72: "❒", 0x73: "⬧", 0x74: "⧫",
        0x75: "◆", 0x76: "❖", 0x77: "⬥", 0x7B: "❀", 0x7C: "✿", 0x80: "⓪", 0x81: "①", 0x82: "②", 0x83: "③", 0x84: "④", 0x85: "⑤", 0x86: "⑥", 0x87: "⑦", 0x88: "⑧", 0x89: "⑨", 0x8A: "⑩",
        0x8C: "❶", 0x8D: "❷", 0x8E: "❸", 0x8F: "❹", 0x90: "❺", 0x91: "❻", 0x92: "❼", 0x93: "❽", 0x94: "❾", 0x95: "❿", 0x9E: "·", 0x9F: "•", 0xA1: "○", 0xA7: "▪", 0xA8: "◻", 0xAB: "★",
        0xB7: "🕐", 0xD8: "➢", 0xDF: "←", 0xE0: "→", 0xE1: "↑", 0xE2: "↓", 0xE3: "↖", 0xE4: "↗", 0xE5: "↙", 0xE6: "↘", 0xE7: "⬅", 0xE8: "➔", 0xE9: "⬆", 0xEA: "⬇", 0xEF: "⇦", 0xF0: "⇨",
        0xF1: "⇧", 0xF2: "⇩", 0xF3: "⬄", 0xFB: "✗", 0xFC: "✓", 0xFD: "☒", 0xFE: "☑",
    ]

    private static let greek: [UInt32: Character] = {
        var out: [UInt32: Character] = [
            0x22: "∀", 0x24: "∃", 0x27: "∋", 0x2D: "−", 0x40: "≅", 0x5C: "∴", 0x5E: "⊥", 0xA2: "′", 0xA3: "≤", 0xA5: "∞", 0xA7: "♣", 0xA8: "♦", 0xA9: "♥", 0xAA: "♠", 0xAB: "↔", 0xAC: "←", 0xAD: "↑",
            0xAE: "→", 0xAF: "↓", 0xB0: "°", 0xB1: "±", 0xB2: "″", 0xB3: "≥", 0xB4: "×", 0xB5: "∝", 0xB6: "∂", 0xB7: "•", 0xB8: "÷", 0xB9: "≠", 0xBA: "≡", 0xBB: "≈", 0xBC: "…", 0xC4: "⊗", 0xC5: "⊕",
            0xC6: "∅", 0xC7: "∩", 0xC8: "∪", 0xC9: "⊃", 0xCC: "⊂", 0xCE: "∈", 0xCF: "∉", 0xD0: "∠", 0xD1: "∇", 0xD5: "∏", 0xD6: "√", 0xD7: "⋅", 0xD8: "¬", 0xD9: "∧", 0xDA: "∨", 0xDB: "⇔", 0xDC: "⇐",
            0xDD: "⇑", 0xDE: "⇒", 0xDF: "⇓", 0xE0: "◊", 0xE5: "∑", 0xF2: "∫", 0xA0: "€", 0xA1: "ϒ", 0xA4: "⁄", 0xA6: "ƒ", 0xBF: "↵", 0xC0: "ℵ", 0xC1: "ℑ", 0xC2: "ℜ", 0xC3: "℘", 0xCA: "⊇",
            0xCB: "⊄", 0xCD: "⊆", 0xD2: "®", 0xD3: "©", 0xD4: "™", 0xE1: "\u{3008}", 0xE2: "®", 0xE3: "©", 0xE4: "™", 0xF1: "\u{3009}",
        ]
        for (at, sign) in "ΑΒΧΔΕΦΓΗΙϑΚΛΜΝΟΠΘΡΣΤΥςΩΞΨΖ".enumerated() { out[0x41 + UInt32(at)] = sign }
        for (at, sign) in "αβχδεφγηιϕκλμνοπθρστυϖωξψζ".enumerated() { out[0x61 + UInt32(at)] = sign }
        return out
    }()
}
