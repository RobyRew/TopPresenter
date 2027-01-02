//
//  TextStyles.swift
//  TopPresenter
//
//  How a text looks: the settings every box starts from, what one box says
//  differently, and the two put together.
//

import SwiftUI

extension PresentationManager {
    // MARK: Shared by the boxes

    /// The text settings every box starts from. In a theme file and in the
    /// preferences each has its own entry, under these names.
    struct CommonText: Codable, Equatable {
        /// For a screen 1080 points high, as every size here.
        var fontSize = PresentationDefaults.fontSize
        var fontName = PresentationDefaults.fontName
        var textColorHex = PresentationDefaults.textColor
        var textAlignmentRaw = "center"
        var lineSpacing = PresentationDefaults.lineSpacing
        var padding = PresentationDefaults.padding
        var shadowEnabled = true
        var shadowRadius = PresentationDefaults.shadowRadius
        /// RRGGBBAA: how strong it is comes from the last two.
        var shadowColorHex = PresentationDefaults.shadowColor
        var letterTracking = 0.0
        /// The words of Jesus in a colour of their own.
        var wocStyleEnabled = true
        var wocColorHex = PresentationDefaults.wocColor
        var autoFitVerseFont = false
        /// For the boxes that are regular by default; the reference is semibold.
        var globalWeightRaw = "regular"
        var globalVAlignRaw = "center"
        var globalTextOpacity = 1.0

        init() {}

        /// An entry that is missing or of another kind keeps its default.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func read<T: Decodable>(_ value: inout T, _ key: CodingKeys) {
                if let stored = try? c.decodeIfPresent(T.self, forKey: key) { value = stored }
            }
            read(&fontSize, .fontSize)
            read(&fontName, .fontName)
            read(&textColorHex, .textColorHex)
            read(&textAlignmentRaw, .textAlignmentRaw)
            read(&lineSpacing, .lineSpacing)
            read(&padding, .padding)
            read(&shadowEnabled, .shadowEnabled)
            read(&shadowRadius, .shadowRadius)
            read(&shadowColorHex, .shadowColorHex)
            read(&letterTracking, .letterTracking)
            read(&wocStyleEnabled, .wocStyleEnabled)
            read(&wocColorHex, .wocColorHex)
            read(&autoFitVerseFont, .autoFitVerseFont)
            read(&globalWeightRaw, .globalWeightRaw)
            read(&globalVAlignRaw, .globalVAlignRaw)
            read(&globalTextOpacity, .globalTextOpacity)
        }

        /// The names of the entries.
        static let names = Array(((try? CommonText().entries()) ?? [:]).keys)

        private func entries() throws -> [String: Any] {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as? [String: Any] ?? [:]
        }

        init(storedIn defaults: UserDefaults) {
            self.init()
            var stored: [String: Any] = [:]
            for name in Self.names { stored[name] = defaults.object(forKey: "pm_" + name) }
            guard JSONSerialization.isValidJSONObject(stored), let data = try? JSONSerialization.data(withJSONObject: stored),
                  let read = try? JSONDecoder().decode(CommonText.self, from: data) else { return }
            self = read
        }

        func store(in defaults: UserDefaults) {
            for (name, value) in (try? entries()) ?? [:] { defaults.set(value, forKey: "pm_" + name) }
        }

        var textColor: Color { Color(hex: textColorHex) ?? .white }
        var shadowColor: Color { Color(hex: shadowColorHex) ?? .black.opacity(0.7) }
        var wocColor: Color { Color(hex: wocColorHex) ?? .red }
        var alignment: TextAlignment { PresentationManager.alignment(fromRaw: textAlignmentRaw) }

        /// The style of a box: what it says itself, and these settings for the
        /// rest. `sizeFactor`, `weight` and `opacity` are the box's defaults.
        func style(_ own: BoxTextStyle = BoxTextStyle(), sizeFactor: Double = 1, weight: Font.Weight = .regular, opacity: Double = 1,
                   transform: String = "none", autoFit: Bool = false) -> ResolvedBoxStyle {
            // Values left from an earlier time do not count while the box
            // follows the theme.
            let own = own.isCustomized ? own : BoxTextStyle()
            let common = fontName == "System" ? "" : fontName
            let inherited = weight == .regular ? BoxTextStyle.weight(fromRaw: globalWeightRaw, fallback: .regular) : weight
            return ResolvedBoxStyle(
                fontName: own.fontName.isEmpty ? common : (own.fontName == "System" ? "" : own.fontName),
                fontSize: own.fontSize > 0 ? own.fontSize : fontSize * sizeFactor,
                weight: BoxTextStyle.weight(fromRaw: own.weightRaw, fallback: inherited),
                color: Color(hex: own.colorHex) ?? textColor,
                opacity: own.isCustomized ? own.opacity : opacity * globalTextOpacity,
                hAlign: PresentationManager.alignment(fromRaw: own.hAlignRaw, fallback: alignment),
                vAlignRaw: own.vAlignRaw.isEmpty ? globalVAlignRaw : own.vAlignRaw,
                lineSpacing: own.lineSpacing >= 0 ? own.lineSpacing : lineSpacing,
                transformRaw: own.transformRaw.isEmpty ? transform : own.transformRaw,
                padding: own.padding >= 0 ? own.padding : padding,
                shadowEnabled: own.shadowMode.isEmpty ? shadowEnabled : own.shadowMode == "on",
                shadowRadius: own.shadowRadius >= 0 ? own.shadowRadius : shadowRadius,
                shadowColor: Color(hex: own.shadowColorHex) ?? shadowColor,
                autoFit: own.autoFitMode.isEmpty ? autoFit : own.autoFitMode == "on",
                tracking: own.tracking ?? letterTracking)
        }
    }

    // MARK: One box

    /// The SAME style set applies to every text box — built-in or custom.
    /// `isCustomized == false` (default) means the box inherits the global text
    /// settings plus its section defaults; enabling customization seeds the
    /// fields with the current effective values so editing starts from reality.
    struct BoxTextStyle: Codable, Equatable {
        var isCustomized: Bool = false
        var fontName: String = ""       // "" = global font
        var fontSize: Double = 0        // 0 = section default (pt @1080p)
        var weightRaw: String = ""      // "" = section default
        var colorHex: String = ""       // "" = global color
        var opacity: Double = 1.0
        var hAlignRaw: String = ""      // "" = global alignment
        var vAlignRaw: String = ""      // "" = global vertical alignment
        var lineSpacing: Double = -1    // -1 = global
        var transformRaw: String = ""   // "" = global transform | none | upper | lower
        var padding: Double = -1        // -1 = global inner inset (pt @1080p)
        var shadowMode: String = ""     // "" = global | "on" | "off"
        var shadowRadius: Double = -1   // -1 = global radius
        var shadowColorHex: String = "" // "" = global shadow color (RRGGBBAA)
        var autoFitMode: String = ""    // "" = global behavior | "on" | "off"
        var tracking: Double? = nil     // nil = global letter spacing (pt @1080p)

        init() {}

        // Resilient decoding — stored styles survive new fields.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            isCustomized = try c.decodeIfPresent(Bool.self, forKey: .isCustomized) ?? false
            fontName = try c.decodeIfPresent(String.self, forKey: .fontName) ?? ""
            fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 0
            weightRaw = try c.decodeIfPresent(String.self, forKey: .weightRaw) ?? ""
            colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? ""
            opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
            hAlignRaw = try c.decodeIfPresent(String.self, forKey: .hAlignRaw) ?? ""
            vAlignRaw = try c.decodeIfPresent(String.self, forKey: .vAlignRaw) ?? ""
            lineSpacing = try c.decodeIfPresent(Double.self, forKey: .lineSpacing) ?? -1
            transformRaw = try c.decodeIfPresent(String.self, forKey: .transformRaw) ?? ""
            padding = try c.decodeIfPresent(Double.self, forKey: .padding) ?? -1
            shadowMode = try c.decodeIfPresent(String.self, forKey: .shadowMode) ?? ""
            shadowRadius = try c.decodeIfPresent(Double.self, forKey: .shadowRadius) ?? -1
            shadowColorHex = try c.decodeIfPresent(String.self, forKey: .shadowColorHex) ?? ""
            autoFitMode = try c.decodeIfPresent(String.self, forKey: .autoFitMode) ?? ""
            tracking = try c.decodeIfPresent(Double.self, forKey: .tracking)
        }

        /// This style, and `other` for what it leaves open.
        func over(_ other: BoxTextStyle) -> BoxTextStyle {
            guard isCustomized, other.isCustomized else { return isCustomized ? self : other }
            var out = self
            if fontName.isEmpty { out.fontName = other.fontName }
            if fontSize <= 0 { out.fontSize = other.fontSize }
            if weightRaw.isEmpty { out.weightRaw = other.weightRaw }
            if colorHex.isEmpty { out.colorHex = other.colorHex }
            if hAlignRaw.isEmpty { out.hAlignRaw = other.hAlignRaw }
            if vAlignRaw.isEmpty { out.vAlignRaw = other.vAlignRaw }
            if lineSpacing < 0 { out.lineSpacing = other.lineSpacing }
            if transformRaw.isEmpty { out.transformRaw = other.transformRaw }
            if padding < 0 { out.padding = other.padding }
            if shadowMode.isEmpty { out.shadowMode = other.shadowMode }
            if shadowRadius < 0 { out.shadowRadius = other.shadowRadius }
            if shadowColorHex.isEmpty { out.shadowColorHex = other.shadowColorHex }
            if autoFitMode.isEmpty { out.autoFitMode = other.autoFitMode }
            if tracking == nil { out.tracking = other.tracking }
            return out
        }

        static func weight(fromRaw raw: String, fallback: Font.Weight) -> Font.Weight {
            switch raw {
            case "regular": return .regular
            case "semibold": return .semibold
            case "bold": return .bold
            default: return fallback
            }
        }

        static func weightRaw(_ weight: Font.Weight) -> String {
            switch weight {
            case .bold: return "bold"
            case .semibold: return "semibold"
            default: return "regular"
            }
        }
    }

    /// Fully resolved style, ready to render.
    struct ResolvedBoxStyle: Equatable {
        var fontName: String      // "" = system font
        var fontSize: Double      // pt at 1080p reference height
        var weight: Font.Weight
        var color: Color
        var opacity: Double
        var hAlign: TextAlignment
        var vAlignRaw: String
        var lineSpacing: Double
        var transformRaw: String = "none"  // none | upper | lower — applied at render
        var padding: Double = 0            // inner horizontal inset (pt @1080p)
        var shadowEnabled: Bool = true
        var shadowRadius: Double = 3
        var shadowColor: Color = Color.black.opacity(0.7)
        var autoFit: Bool = false          // shrink font until the text fits the box
        var tracking: Double = 0           // letter spacing (pt @1080p)

        /// The render-ready text: every box runs its resolved transform.
        func display(_ text: String) -> String {
            PresentationManager.transformText(text, raw: transformRaw)
        }

        /// `size` on the canvas. `share`: of the size of this style, for what
        /// stands smaller beside its text.
        func nsFont(at size: CGFloat, share: Double = 1) -> NSFont {
            SlideFont.make(fontName, size: size, cut: fontSize * share, weight: PresentationManager.nsWeight(weight))
        }

        func font(at size: CGFloat, share: Double = 1) -> Font { Font(nsFont(at: size, share: share)) }

        var frameAlignment: Alignment {
            PresentationManager.boxAlignment(horizontal: hAlign, verticalRaw: vAlignRaw)
        }
    }

    /// Section defaults applied when a box is not customized (or a field is unset).
    static func styleDefaults(for section: TextBoxSection) -> (sizeFactor: Double, weight: Font.Weight, opacity: Double) {
        switch section {
        case .verseContent: return (1.0, .regular, 1.0)
        case .reference: return (0.55, .semibold, 0.9)
        case .translationName: return (0.35, .regular, 0.6)
        case .subtitle: return (0.4, .regular, 0.6)
        case .chords: return (1.0, .regular, 1.0)
        }
    }

    static let customBoxSizeFactor = 0.5

    /// The letters of the chords have a style of their own, kept beside those of
    /// the boxes under a name no box has.
    static let chordRowStyleKey = "chordRow"

    // MARK: Raw values

    static func alignmentRaw(_ alignment: TextAlignment) -> String {
        switch alignment {
        case .leading: return "leading"
        case .trailing: return "trailing"
        default: return "center"
        }
    }

    static func alignment(fromRaw raw: String, fallback: TextAlignment = .center) -> TextAlignment {
        switch raw {
        case "leading": return .leading
        case "trailing": return .trailing
        case "center": return .center
        default: return fallback
        }
    }

    /// Maps a horizontal TextAlignment + vertical raw value to a frame Alignment.
    static func boxAlignment(horizontal: TextAlignment, verticalRaw: String) -> Alignment {
        let h: HorizontalAlignment = switch horizontal {
        case .leading: .leading
        case .trailing: .trailing
        default: .center
        }
        let v: VerticalAlignment = switch verticalRaw {
        case "top": .top
        case "bottom": .bottom
        default: .center
        }
        return Alignment(horizontal: h, vertical: v)
    }

    static func transformText(_ text: String, raw: String) -> String {
        switch raw {
        case "upper": return text.uppercased()
        case "lower": return text.lowercased()
        default: return text
        }
    }

    // MARK: Size

    /// All font sizes are authored against a 1080-point-tall reference screen and
    /// scaled by the actual output height. Combined with the normalized box frames
    /// this makes the layout fully adaptive to resolution / aspect ratio / PPI.
    static let referenceScreenHeight: CGFloat = 1080

    static func fontScale(forHeight height: CGFloat) -> CGFloat {
        guard height > 0 else { return 1 }
        return height / referenceScreenHeight
    }
}
