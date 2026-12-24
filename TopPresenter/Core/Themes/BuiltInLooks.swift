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
    ]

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
