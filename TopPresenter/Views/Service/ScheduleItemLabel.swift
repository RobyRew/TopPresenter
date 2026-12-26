//
//  ScheduleItemLabel.swift
//  TopPresenter
//
//  An item of a session, in the running order beside the output and in the
//  session itself. They were two drawings, and named the same item twice:
//  "Geneza 1:1" in one, "Genesis 1:1" in the other.
//

import SwiftUI

extension ScheduleItem {
    /// A Bible item keeps its reference in the language of the translation;
    /// here it is in the app's. Only for that kind: a song called "Iona 2" is
    /// not "Jonah 2". A text without a title is called by its first line.
    var displayTitle: String {
        switch itemType {
        case "bible": return BibleBookLocalization.localizedReference(title)
        case "text":
            let name = SlideTemplate.name(title: title, content: content)
            return name.isEmpty ? String(localized: "Untitled", comment: "Placeholder") : name
        default: return title
        }
    }

    var systemImage: String {
        switch itemType {
        case "bible": "book.fill"
        case "song": "music.note"
        case "text": "text.alignleft"
        case "media": "photo"
        case "slides": "rectangle.on.rectangle"
        case "blank": "rectangle"
        default: "doc"
        }
    }
}

extension SessionResolution {
    /// The layout profile the item projects in.
    var profileKey: String {
        switch self {
        case .bible, .savedPassage: "bible"
        case .song: "song"
        case .media: "media"
        case .text, .slides, .blank, .missing: "text"
        }
    }
}
