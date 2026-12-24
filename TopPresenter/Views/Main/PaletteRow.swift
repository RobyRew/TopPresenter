//
//  PaletteRow.swift
//  TopPresenter
//
//  What the search finds, as rows.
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
        case .reference: return "book"
        case .song: return "music.note"
        case .verse: return "text.quote"
        case .media(let m): return (MediaKind(rawValue: m.mediaType) ?? .image).systemImage
        case .session: return "calendar"
        case .recent(let r):
            return switch r.kind {
            case "song": "music.note"
            case "verse": "text.quote"
            case "reference": "book"
            case "media": "photo.on.rectangle"
            case "session": "calendar"
            default: "clock"
            }
        }
    }

    var titleText: String {
        switch self {
        case .reference(let r): return r.label(book: r.bookDisplayName)
        case .song(let e): return e.title
        case .verse(let v): return "\(BibleBookLocalization.localizedReference("\(v.bookName) \(v.chapter):\(v.number)"))"
        case .media(let m): return m.name
        case .session(let s): return s.name
        case .recent(let r): return r.title
        }
    }

    var subtitleText: String {
        switch self {
        case .reference(let r):
            return r.bookName
        case .song(let e): return [e.songbookName.isEmpty ? String(localized: "Fără carte", comment: "No songbook") : e.songbookName, e.author, e.opening].filter { !$0.isEmpty }.joined(separator: " · ")
        case .verse(let v): return String(v.text.prefix(120))
        case .media(let m): return MediaKind.label(m.mediaType)
        case .session(let s): return s.date.formatted(date: .abbreviated, time: .omitted)
        case .recent(let r): return r.subtitle
        }
    }

    /// Where a song stands: people say the book and the number.
    var place: (number: String, book: String)? {
        guard case .song(let e) = self, !e.songNumber.isEmpty else { return nil }
        return (e.songNumber, e.songbookName)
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
    /// More rows available than shown (collapsed), or collapsible (expanded).
    let expandable: Bool
    /// Expanded, but the index holds more than the carried 50.
    let truncated: Bool
}

/// Heavier and in full ink wherever a (folded) word of the search stands.
/// `range(of:options:)` handles diacritics natively („marire” finds „Mărire”).
func paletteHighlight(_ text: String, tokens: [String], highlightFont: Font) -> AttributedString {
    var attr = AttributedString(text)
    for tok in tokens where tok.count >= 2 {
        var start = text.startIndex
        while start < text.endIndex, let r = text.range(of: tok, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex) {
            if let ar = Range(r, in: attr) {
                attr[ar].foregroundColor = Palette.ink
                attr[ar].font = highlightFont
            }
            start = r.upperBound
        }
    }
    return attr
}

struct PaletteRow: View {
    let result: PaletteResult
    let isChosen: Bool
    let words: [String]
    /// A number was typed: the book and number are what tells the rows apart.
    var isByNumber = false
    /// Of a place in the Bible, from the translation that is open.
    var facts = ""

    var body: some View {
        let place = result.place, book = place.map { [$0.book, $0.number].filter { !$0.isEmpty }.joined(separator: " ") } ?? ""
        let swaps = isByNumber && !(place?.book ?? "").isEmpty
        HStack(spacing: 10) {
            KindIcon(systemImage: result.iconName, size: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(paletteHighlight(swaps ? book : result.titleText, tokens: words, highlightFont: .system(size: 13, weight: .bold))).font(.system(size: 13, weight: .medium))
                let second = swaps ? result.titleText : facts.isEmpty ? result.subtitleText : facts
                if !second.isEmpty {
                    Text(paletteHighlight(second, tokens: words, highlightFont: .system(size: 12, weight: .semibold))).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
            }
            Spacer(minLength: 8)
            if let place, !swaps { Text(place.number).font(.system(size: 13, weight: .semibold).monospacedDigit()).fixedSize() }
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(isChosen ? Palette.chosen : .clear, in: .rect(cornerRadius: Corner.control, style: .continuous))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}
