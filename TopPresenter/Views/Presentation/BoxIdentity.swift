//
//  BoxIdentity.swift
//  TopPresenter
//
//  Which box of a layout is meant, and how it is called, coloured and drawn in lists.
//

import SwiftUI

/// Identifies one of the four built-in fixed text boxes.
enum TextBoxSection: String, CaseIterable, Identifiable {
    case verseContent = "verseContent"
    case reference = "reference"
    case translationName = "translationName"
    case subtitle = "subtitle"
    case chords = "chords"            // song-only: chord chart over the lyrics

    var id: String { rawValue }

    var label: String { label(for: "bible") }

    /// PER-PRESENTER names — in Songs the main box holds lyrics, the
    /// reference box holds the song title, the subtitle box the strofă label.
    func label(for key: String) -> String {
        switch (self, key) {
        case (.verseContent, "song"): return String(localized: "Versuri", comment: "Text box name — song lyrics")
        case (.verseContent, "text"): return String(localized: "Conținut Slide", comment: "Text box name — slide body")
        case (.verseContent, "media"): return String(localized: "Text Media", comment: "Text box name — media body text")
        case (.verseContent, _): return String(localized: "Conținut Verset", comment: "Text box name")
        case (.reference, "song"): return String(localized: "Titlu Cântec", comment: "Text box name — song title")
        case (.reference, "text"): return String(localized: "Titlu Slide", comment: "Text box name — slide title")
        case (.reference, "media"): return String(localized: "Titlu Media", comment: "Text box name — media caption")
        case (.reference, _): return String(localized: "Referință", comment: "Text box name — Bible reference")
        case (.translationName, _): return String(localized: "Traducere", comment: "Text box name — Bible translation name")
        case (.subtitle, "song"): return String(localized: "Etichetă Strofă", comment: "Text box name — Strofa 1 / Refren / Cor")
        case (.subtitle, _): return String(localized: "Subtitlu", comment: "Text box name — verse label / subtitle")
        case (.chords, _): return String(localized: "Acorduri", comment: "Text box name — chord chart")
        }
    }

    /// Where this box's content comes from by default ("auto" source).
    var sourceDescription: String {
        switch self {
        case .verseContent:
            return String(localized: "Biblie: textul versetelor • Cântece: strofa • Slide: conținutul", comment: "Box source description")
        case .reference:
            return String(localized: "Biblie: referința (ex. Ioan 3:16) • Cântece/Slide: titlul", comment: "Box source description")
        case .translationName:
            return String(localized: "Numele/abrevierea traducerii Bibliei (ex. VDC)", comment: "Box source description")
        case .subtitle:
            return String(localized: "Eticheta strofei la cântece (ex. Strofa 1, Refren)", comment: "Box source description")
        case .chords:
            return String(localized: "Acordurile cântecului peste versuri (transpozabile)", comment: "Box source description")
        }
    }

    var icon: String {
        switch self {
        case .verseContent: return "text.quote"
        case .reference: return "bookmark.fill"
        case .translationName: return "character.book.closed.fill"
        case .subtitle: return "text.line.last.and.arrowtriangle.forward"
        case .chords: return "guitars.fill"
        }
    }

    var boxColor: Color {
        switch self {
        case .verseContent: return .cyan
        case .reference: return .orange
        case .translationName: return .purple
        case .subtitle: return .green
        case .chords: return .pink
        }
    }
}

enum BoxIdentity: Hashable {
    case section(TextBoxSection)
    case custom(UUID)
    case media(UUID)
}

extension PresentationManager {
    func boxFrame(for identity: BoxIdentity) -> TextBoxFrame {
        switch identity {
        case .section(let section):
            return boxFrame(for: section)
        case .custom(let id):
            return customTextBox(id: id)?.frame ?? CustomTextBox().frame
        case .media(let id):
            return mediaBox(id: id)?.frame ?? MediaBox().frame
        }
    }

    func setBoxFrame(_ frame: TextBoxFrame, for identity: BoxIdentity) {
        switch identity {
        case .section(let section):
            setBoxFrame(frame, for: section)
        case .custom(let id):
            guard var box = customTextBox(id: id) else { return }
            box.frame = frame.clamped()
            updateCustomTextBox(box)
        case .media(let id):
            guard var box = mediaBox(id: id) else { return }
            box.frame = frame.clamped()
            updateMediaBox(box)
        }
    }

    func resetBox(for identity: BoxIdentity) {
        switch identity {
        case .section(let section):
            resetBoxFrame(for: section)
        case .custom(let id):
            guard var box = customTextBox(id: id) else { return }
            box.frame = CustomTextBox().frame
            updateCustomTextBox(box)
        case .media(let id):
            guard var box = mediaBox(id: id) else { return }
            box.frame = box.isLive ? MediaBox.live().frame : MediaBox().frame
            updateMediaBox(box)
        }
    }

    /// Visibility for any box kind.
    func isBoxVisible(_ identity: BoxIdentity) -> Bool {
        switch identity {
        case .section(let section): return isSectionVisible(section)
        case .custom(let id): return customTextBox(id: id)?.isVisible ?? true
        case .media(let id): return mediaBox(id: id)?.isVisible ?? true
        }
    }

    func toggleBoxVisibility(_ identity: BoxIdentity) {
        switch identity {
        case .section(let section):
            setSectionVisible(!isSectionVisible(section), for: section)
        case .custom(let id):
            guard var box = customTextBox(id: id) else { return }
            box.isVisible.toggle()
            updateCustomTextBox(box)
        case .media(let id):
            guard var box = mediaBox(id: id) else { return }
            box.isVisible.toggle()
            updateMediaBox(box)
        }
    }

    func renameBox(_ identity: BoxIdentity, to name: String) {
        switch identity {
        case .section:
            break // built-in names are fixed (semantic)
        case .custom(let id):
            guard var box = customTextBox(id: id) else { return }
            box.name = name
            updateCustomTextBox(box)
        case .media(let id):
            guard var box = mediaBox(id: id) else { return }
            box.name = name
            updateMediaBox(box)
        }
    }

    /// Built-in boxes come back from "Casetă lipsă" with their place and look;
    /// the others are gone (undo brings them back).
    func removeBox(_ identity: BoxIdentity) {
        switch identity {
        case .section(let section): removeSection(section)
        case .custom(let id): removeCustomTextBox(id: id)
        case .media(let id): removeMediaBox(id: id)
        }
    }

    // Quick-align actions (Layout Editor toolbar + context menus)
    func centerBoxHorizontally(_ identity: BoxIdentity) {
        var frame = boxFrame(for: identity)
        frame.x = (1.0 - frame.width) / 2.0
        setBoxFrame(frame, for: identity)
    }

    func centerBoxVertically(_ identity: BoxIdentity) {
        var frame = boxFrame(for: identity)
        frame.y = (1.0 - frame.height) / 2.0
        setBoxFrame(frame, for: identity)
    }

    func makeBoxFullWidth(_ identity: BoxIdentity) {
        var frame = boxFrame(for: identity)
        frame.x = 0
        frame.width = 1
        setBoxFrame(frame, for: identity)
    }

    func makeBoxFullHeight(_ identity: BoxIdentity) {
        var frame = boxFrame(for: identity)
        frame.y = 0
        frame.height = 1
        setBoxFrame(frame, for: identity)
    }
}

func boxToken(for identity: BoxIdentity) -> String {
    switch identity {
    case .section(let section): return "section:" + section.rawValue
    case .custom(let id): return "custom:" + id.uuidString
    case .media(let id): return "media:" + id.uuidString
    }
}

func boxIdentity(fromToken token: String) -> BoxIdentity? {
    let parts = token.split(separator: ":", maxSplits: 1)
    guard parts.count == 2 else { return nil }
    switch String(parts[0]) {
    case "section":
        guard let section = TextBoxSection(rawValue: String(parts[1])) else { return nil }
        return .section(section)
    case "custom":
        guard let id = UUID(uuidString: String(parts[1])) else { return nil }
        return .custom(id)
    case "media":
        guard let id = UUID(uuidString: String(parts[1])) else { return nil }
        return .media(id)
    default:
        return nil
    }
}

func defaultBoxColor(for identity: BoxIdentity) -> Color {
    switch identity {
    case .section(let section): return section.boxColor
    case .custom: return .mint
    case .media: return .pink
    }
}

/// The box's accent color — the user's custom pick, else the kind's default.
func boxColor(for identity: BoxIdentity, pm: PresentationManager) -> Color {
    if let hex = pm.boxColorHex(forToken: boxToken(for: identity)),
       let custom = Color(hex: hex) {
        return custom
    }
    return defaultBoxColor(for: identity)
}

func boxIcon(for identity: BoxIdentity, pm: PresentationManager) -> String {
    switch identity {
    case .section(let section): return section.icon
    case .custom: return "textbox"
    case .media(let id):
        switch pm.mediaBox(id: id)?.mediaTypeRaw {
        case "video": return "film"
        case "gif": return "photo.stack"
        default: return "photo"
        }
    }
}

func boxLabel(for identity: BoxIdentity, pm: PresentationManager) -> String {
    switch identity {
    case .section(let section):
        return section.label(for: pm.activeProfileKey)
    case .custom(let id):
        guard let box = pm.customTextBox(id: id) else {
            return String(localized: "Casetă text", comment: "Generic custom text box name")
        }
        if !box.name.isEmpty { return box.name }
        if box.sourceRaw != "static" { return PresentationManager.sourceOptionLabel(box.sourceRaw, for: pm.activeProfileKey) }
        let text = box.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return String(localized: "Casetă text", comment: "Generic custom text box name") }
        return text.count > 16 ? String(text.prefix(16)) + "…" : text
    case .media(let id):
        guard let box = pm.mediaBox(id: id) else {
            return String(localized: "Media", comment: "Generic media box name")
        }
        if !box.name.isEmpty { return box.name }
        if box.fileName.isEmpty { return String(localized: "Media", comment: "Generic media box name") }
        return box.fileName.count > 16 ? String(box.fileName.prefix(16)) + "…" : box.fileName
    }
}

/// Where the box pulls its content from — shown in the inspector and context menu.
func boxSourceDescription(for identity: BoxIdentity, pm: PresentationManager) -> String {
    switch identity {
    case .section(let section):
        let raw = pm.sourceRaw(for: section)
        return raw == "auto" ? section.sourceDescription : PresentationManager.sourceOptionLabel(raw, for: pm.activeProfileKey)
    case .custom(let id):
        return pm.customTextBox(id: id).map { PresentationManager.sourceOptionLabel($0.sourceRaw, for: pm.activeProfileKey) } ?? ""
    case .media(let id):
        guard let box = pm.mediaBox(id: id) else { return "" }
        if box.isLive { return String(localized: "Media în direct", comment: "Media box source") }
        let type: String
        switch box.mediaTypeRaw {
        case "video": type = String(localized: "Video (buclă, fără sunet)", comment: "Media type")
        case "gif": type = "GIF"
        default: type = String(localized: "Imagine", comment: "Media type")
        }
        return box.fileName.isEmpty ? type : "\(type) — \(box.fileName)"
    }
}
