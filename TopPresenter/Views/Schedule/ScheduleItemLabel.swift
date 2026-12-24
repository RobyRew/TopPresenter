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
    /// not "Jonah 2".
    var displayTitle: String { itemType == "bible" ? BibleBookLocalization.localizedReference(title) : title }

    var systemImage: String {
        switch itemType {
        case "bible": "book.fill"
        case "song": "music.note"
        case "text": "text.alignleft"
        case "media": "photo"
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
        case .text, .blank, .missing: "text"
        }
    }
}

struct ScheduleItemLabel: View {
    let number: Int
    let item: ScheduleItem
    /// The running session is on this item.
    var isCurrent = false
    /// What it points at is not in the library any more.
    var isMissing = false
    var isCompact = false

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: "\(number)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 22, alignment: .trailing)
            Image(systemName: item.systemImage).font(isCompact ? .caption : .body)
                .foregroundStyle(isCurrent ? AnyShapeStyle(appAccent) : AnyShapeStyle(.secondary)).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.displayTitle).font(isCompact ? .caption : .body).fontWeight(isCurrent ? .semibold : .regular)
                if !item.subtitle.isEmpty, item.subtitle != item.title {
                    Text(item.subtitle).font(isCompact ? .caption2 : .caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if isMissing {
                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                    .help(String(localized: "Element lipsă din bibliotecă", comment: "Missing session item badge"))
            }
            if isCurrent {
                Image(systemName: "play.circle.fill").font(.caption).foregroundStyle(appAccent)
                    .help(String(localized: "Elementul curent al sesiunii", comment: "Current session item badge"))
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .opacity(isMissing ? 0.55 : 1)
        .background(isCurrent ? appAccent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        .contentShape(Rectangle())
    }
}
