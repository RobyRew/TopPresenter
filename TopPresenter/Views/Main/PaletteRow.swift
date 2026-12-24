//
//  PaletteRow.swift
//  TopPresenter
//
//  What ⌘K found, and how a row of it looks.
//

import SwiftUI

enum PaletteResult {
    case reference(BibleReferenceMatch)
    case song(SongIndexEntry)
    case verse(VerseIndexEntry)
    case media(MediaIndexEntry)
    case session(SessionIndexEntry)
    case recent(PaletteRecent)

    var id: String {
        switch self {
        case .reference(let r): return "ref:\(r.bookNumber):\(r.chapter):\(r.verses?.text ?? "")"
        case .song(let e): return "song:\(e.id.uuidString)"
        case .verse(let v): return "verse:\(v.bookNumber):\(v.chapter):\(v.verse)"
        case .media(let m): return "media:\(m.id.uuidString)"
        case .session(let s): return "session:\(s.id.uuidString)"
        case .recent(let r): return "recent:\(r.id)"
        }
    }
}

extension PaletteResult {
    var iconName: String {
        switch self {
        case .reference: return "book.fill"
        case .song: return "music.note"
        case .verse: return "text.quote"
        case .media(let m): return (MediaKind(rawValue: m.mediaType) ?? .image).systemImage
        case .session: return "list.bullet.rectangle"
        case .recent(let r): return PaletteRow.icon(forKind: r.kind)
        }
    }

    var tint: Color {
        switch self {
        case .reference: return .blue
        case .song: return .purple
        case .verse: return .green
        case .media: return .orange
        case .session: return .teal
        case .recent: return .gray
        }
    }

    var titleText: String {
        switch self {
        case .reference(let r): return r.label(book: r.bookDisplayName)
        case .song(let e): return e.title
        case .verse(let v):
            return "\(BibleBookLocalization.localizedName(for: v.bookName)) \(v.chapter):\(v.number)"
        case .media(let m): return m.name
        case .session(let s): return s.name
        case .recent(let r): return r.title
        }
    }

    var subtitleText: String {
        switch self {
        case .reference(let r):
            return r.isBookOnly
                ? String(localized: "Deschide cartea", comment: "Palette row subtitle")
                : String(localized: "Sari la pasaj", comment: "Palette row subtitle")
        case .song(let e): return e.author.isEmpty ? e.collectionName : e.author
        case .verse(let v): return String(v.text.prefix(90))
        case .media(let m): return MediaKind.label(m.mediaType)
        case .session(let s): return s.date.formatted(date: .abbreviated, time: .omitted)
        case .recent(let r): return r.subtitle
        }
    }

    /// Small kind label for the preview header.
    var kindLabel: String {
        switch self {
        case .reference: return String(localized: "Referință", comment: "Palette kind")
        case .song: return String(localized: "Cântec", comment: "Palette kind")
        case .verse: return String(localized: "Verset", comment: "Palette kind")
        case .media: return String(localized: "Media", comment: "Palette kind")
        case .session: return String(localized: "Sesiune", comment: "Palette kind")
        case .recent: return String(localized: "Recent", comment: "Palette kind")
        }
    }
}

struct PaletteRowItem: Identifiable {
    let flatIndex: Int
    let result: PaletteResult
    var id: String { result.id }
}

struct PaletteSection: Identifiable {
    let id: String
    let title: String
    /// Already sliced for display (collapsed cap or full carried set).
    let rows: [PaletteRowItem]
    /// TOTAL matches in the index (can exceed what was carried to the UI).
    let total: Int
    let expanded: Bool
    /// More rows available than shown (collapsed) — or collapsible (expanded).
    let expandable: Bool
    /// Expanded, but the index holds more than the carried 50.
    let truncated: Bool
}

/// Accent + heavier weight on every (folded) occurrence of the query tokens.
/// `range(of:options:)` handles diacritics natively („marire” finds „Mărire”).
func paletteHighlight(_ text: String, tokens: [String], highlightFont: Font) -> AttributedString {
    var attr = AttributedString(text)
    for tok in tokens where tok.count >= 2 {
        var start = text.startIndex
        while start < text.endIndex,
              let r = text.range(of: tok, options: [.caseInsensitive, .diacriticInsensitive],
                                 range: start..<text.endIndex) {
            if let ar = Range(r, in: attr) {
                attr[ar].foregroundColor = appAccent
                attr[ar].font = highlightFont
            }
            start = r.upperBound
        }
    }
    return attr
}

struct PaletteRow: View {
    let result: PaletteResult
    let isSelected: Bool
    let highlightTokens: [String]

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: result.iconName)
                .font(.body.weight(.medium))
                .foregroundStyle(result.tint)
                .frame(width: 28, height: 28)
                .background(result.tint.opacity(isSelected ? 0.22 : 0.13),
                            in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(paletteHighlight(result.titleText, tokens: highlightTokens,
                                      highlightFont: .body.weight(.bold)))
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                let subtitle = result.subtitleText
                if !subtitle.isEmpty {
                    Text(paletteHighlight(subtitle, tokens: highlightTokens,
                                          highlightFont: .subheadline.weight(.bold)))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if isSelected {
                Image(systemName: "return")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? appHighlight.opacity(0.2) : .clear,
                    in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        .padding(.horizontal, 8)
    }

    static func icon(forKind kind: String) -> String {
        switch kind {
        case "song": return "music.note"
        case "verse": return "text.quote"
        case "reference": return "book.fill"
        case "media": return "photo.on.rectangle"
        case "session": return "list.bullet.rectangle"
        default: return "clock.arrow.circlepath"
        }
    }
}
