//
//  BuiltInLooks.swift
//  TopPresenter
//
//  Looks the app brings along, so that the first slide is worth showing. They
//  are not in the file with the operator's own ones and cannot be changed: a
//  changed one is saved under a name of its own.
//

import Foundation

extension PresentationManager {
    static let builtInLooks: [Theme] = [
        look(1, String(localized: "Noapte", comment: "Built-in look — dark blue"), from: "0B1B3A", to: "24487F"),
        look(2, String(localized: "Zori", comment: "Built-in look — violet to red, like dawn"), from: "3A1D3F", to: "B65A4A"),
        look(3, String(localized: "Hârtie", comment: "Built-in look — light paper"), from: "F7F3EA", to: "EFE6D3", ink: "2A2520", font: "Georgia"),
        look(4, String(localized: "Simplu", comment: "Built-in look — white on black"), from: "000000"),
        stage,
        lowerThird,
    ]

    static let stageLookID = UUID(uuidString: "00000000-0000-4000-8000-00000000A005")!

    /// For those who sing from it: from the left edge, with chords, how the next
    /// slide begins, and the time.
    private static let stage: Theme = {
        var theme = look(5, String(localized: "Stage", comment: "Built-in look — words with chords, for singers"), from: "000000")
        theme.payload.text.textAlignmentRaw = "leading"
        theme.payload.text.shadowEnabled = false
        theme.payload.text.fontSize = 88
        theme.payload.text.wocStyleEnabled = false
        for key in ["song", "bible", "text"] {
            guard var layout = theme.payload.profiles[key] else { continue }
            let words = TextBoxFrame(x: 0.04, y: 0.14, width: 0.92, height: 0.62)
            layout.frames[TextBoxSection.verseContent.rawValue] = words
            layout.frames[TextBoxSection.chords.rawValue] = words
            layout.visibility[TextBoxSection.chords.rawValue] = key == "song"
            layout.frames[TextBoxSection.reference.rawValue] = TextBoxFrame(x: 0.04, y: 0.03, width: 0.7, height: 0.08)
            layout.styles[TextBoxSection.reference.rawValue] = style(38, "A8A8B0")
            layout.styles[chordRowStyleKey] = style(56, "FFB340")
            layout.customTextBoxes = [box(1, "time", TextBoxFrame(x: 0.76, y: 0.03, width: 0.2, height: 0.08), style(38, "FFFFFF", right: true)),
                                      box(2, "next", TextBoxFrame(x: 0.04, y: 0.8, width: 0.92, height: 0.16), style(48, "FFB340"))]
            theme.payload.profiles[key] = layout
        }
        // Of a presentation, the slide and what its notes say.
        if var layout = theme.payload.profiles["media"]?.fitted(for: "media") {
            for index in layout.mediaBoxes.indices where layout.mediaBoxes[index].isLive { layout.mediaBoxes[index].frame = TextBoxFrame(x: 0.04, y: 0.14, width: 0.56, height: 0.82) }
            var notes = style(38, "FFFFFF")
            (notes.vAlignRaw, notes.weightRaw) = ("top", "regular")
            layout.customTextBoxes = [box(1, "time", TextBoxFrame(x: 0.76, y: 0.03, width: 0.2, height: 0.08), style(38, "FFFFFF", right: true)),
                                      box(2, "notes", TextBoxFrame(x: 0.63, y: 0.14, width: 0.33, height: 0.82), notes),
                                      box(3, "slideNumber", TextBoxFrame(x: 0.04, y: 0.03, width: 0.5, height: 0.08), style(38, "A8A8B0"))]
            theme.payload.profiles["media"] = layout
        }
        return theme
    }()

    static let lowerThirdLookID = UUID(uuidString: "00000000-0000-4000-8000-00000000A006")!

    /// Over a camera: the words at the foot of the picture, and no background.
    private static let lowerThird: Theme = {
        var theme = look(6, String(localized: "Over the camera", comment: "Built-in look — words at the foot of the picture, without a background"), from: "000000")
        theme.payload.background.showColor = false
        theme.payload.text.fontSize = 60
        for key in ["song", "bible", "text"] {
            guard var layout = theme.payload.profiles[key] else { continue }
            layout.background.enabled = false
            layout.frames[TextBoxSection.verseContent.rawValue] = TextBoxFrame(x: 0.06, y: 0.68, width: 0.88, height: 0.23)
            layout.frames[TextBoxSection.reference.rawValue] = TextBoxFrame(x: 0.06, y: 0.91, width: 0.88, height: 0.06)
            theme.payload.profiles[key] = layout
        }
        return theme
    }()

    private static func style(_ size: Double, _ colour: String, right: Bool = false) -> BoxTextStyle {
        var style = BoxTextStyle()
        style.isCustomized = true
        (style.fontSize, style.colorHex, style.hAlignRaw, style.weightRaw) = (size, colour, right ? "trailing" : "leading", "semibold")
        return style
    }

    private static func box(_ number: Int, _ source: String, _ frame: TextBoxFrame, _ look: BoxTextStyle) -> CustomTextBox {
        var box = CustomTextBox()
        box.id = UUID(uuidString: "00000000-0000-4000-8000-0000000B000\(number)")!
        (box.sourceRaw, box.frame, box.style) = (source, frame, look)
        return box
    }

    private static func look(_ number: Int, _ name: String, from top: String, to bottom: String = "", ink: String = "FFFFFF", font: String = "") -> Theme {
        var look = ThemePayload()
        look.background.showColor = true
        look.background.colorHex = top
        look.background.endColorHex = bottom
        look.background.opacity = 1
        look.text.fontSize = 72
        look.text.textColorHex = ink
        look.text.globalWeightRaw = "semibold"
        look.text.shadowEnabled = ink == "FFFFFF"
        look.text.autoFitVerseFont = true
        if !font.isEmpty { look.text.fontName = font }
        if ink != "FFFFFF" { look.text.wocColorHex = "A3231B" } else { look.text.wocColorHex = "FF9C8A" }
        for key in profileKeys {
            var layout = LayoutProfile.defaultProfile(for: key)
            if key != "media" {
                layout.frames[TextBoxSection.verseContent.rawValue] = TextBoxFrame(x: 0.06, y: 0.12, width: 0.88, height: 0.66)
                layout.frames[TextBoxSection.reference.rawValue] = TextBoxFrame(x: 0.06, y: 0.82, width: 0.88, height: 0.09)
                layout.visibility[TextBoxSection.subtitle.rawValue] = false
            }
            look.profiles[key] = layout
        }
        return Theme(id: UUID(uuidString: "00000000-0000-4000-8000-00000000A00\(number)")!, name: name, payload: look)
    }

    func isBuiltIn(_ id: UUID) -> Bool { Self.builtInLooks.contains { $0.id == id } }

    /// All there are to choose from: one's own, and those of the app.
    var looks: [Theme] { themes + Self.builtInLooks }

    /// With a look for each presenter: those meant for others come last.
    func looks(for key: String) -> [Theme] {
        guard usesPerPresenterThemes else { return looks }
        return looks.filter { $0.suits(key) } + looks.filter { !$0.suits(key) }
    }
}
