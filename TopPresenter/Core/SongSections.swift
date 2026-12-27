//
//  SongSections.swift
//  TopPresenter
//
//  What kind a song section is, and what to CALL it on screen.
//

import SwiftUI

/// The canonical kinds a song section can be.
///
/// A section's stored `type` is whatever its importer wrote, and importers
/// write their source's vocabulary: OpenSong says "chorus", a ChordPro file may
/// say "refrain", a `.tpsong` scraped from a Romanian site says „refren".
/// Classifying once, here, is what lets everything downstream — colours, labels,
/// the chorus-only slide scope — ask about the KIND rather than pattern-match
/// strings in five places.
nonisolated enum SongSectionKind: String, CaseIterable, Sendable {
    case verse, chorus, bridge, prechorus, intro, ending, tag, interlude, other

    /// Best guess for a raw `type` or label string.
    ///
    /// Matching is diacritic- and case-insensitive and covers the words the app
    /// actually meets in files, in the languages TopPresenter ships. Anything
    /// unrecognised stays `.other` rather than being forced into `.verse` — a
    /// wrong kind renumbers the verses on the projector.
    static func classify(_ raw: String) -> SongSectionKind {
        let key = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return .other }
        // Longest-prefix first: "prechorus" must not be read as "chorus", and
        // "pre-refren" must not be read as "refren".
        for (kind, prefixes) in prefixTable {
            if prefixes.contains(where: { key.hasPrefix($0) }) { return kind }
        }
        return .other
    }

    /// Ordered so a longer, more specific family is tested before the family it
    /// contains.
    private static let prefixTable: [(SongSectionKind, [String])] = [
        (.prechorus, ["prechorus", "pre-chorus", "pre chorus", "prerefren", "pre-refren",
                      "pre refren", "preestribillo", "pre-estribillo", "prerefrain",
                      "pre-refrain", "pre-strophe", "pred-pripev", "predpripev"]),
        (.interlude, ["interlude", "interludiu", "interludio", "interludium", "zwischenspiel",
                      "intermezzo", "interlyudiya"]),
        (.intro, ["intro", "introducere", "introduccion", "introduction", "einleitung",
                  "vorspiel", "vstuplenie"]),
        (.chorus, ["chorus", "refren", "refrain", "estribillo", "chor", "coro", "cor",
                   "pripev"]),
        (.bridge, ["bridge", "punte", "puente", "pont", "brucke", "bridzh", "bridg"]),
        (.ending, ["ending", "outro", "final", "end", "coda", "schluss", "okonchanie",
                   "concluzie"]),
        (.verse, ["verse", "strofa", "strophe", "estrofa", "couplet", "kuplet", "vers",
                  "stanza"]),
        (.tag, ["tag"]),
    ]

    var color: Color {
        switch self {
        case .verse: Palette.verse
        case .chorus: Palette.chorus
        case .bridge: Palette.bridge
        case .prechorus: Palette.prechorus
        case .intro, .ending, .tag, .interlude, .other: Palette.other
        }
    }
}

/// Which one of its kind each part of a song is.
///
/// The stored `label` is whatever the source file said, so a Romanian service
/// could project "Chorus" and an English one „Strofa 2". The name is made from
/// the section's KIND instead: verses are numbered against how many verses the
/// song has („2/4"), every other kind against its own kind („Refren", „Refren 2"
/// when there are two). Whose words it is said in is chosen in Settings.
enum SongSectionLabeling {
    /// In the SAME order, for one version's sections or the flattened verses.
    static func names(forTypes types: [String], storedLabels: [String] = [], language: String? = "") -> [SongPartName] {
        names(forTypes: types, keys: types.indices.map(String.init), storedLabels: storedLabels, language: language)
    }

    /// The same, for an ARRANGEMENT, where one section can be sung several
    /// times: each distinct key is numbered once and its repeats reuse that
    /// name. Numbering every occurrence labelled the one chorus of
    /// "v1 c v2 c v3 c" „Refren 1", „Refren 2", „Refren 3", and a reprise of
    /// verse 1 read „3/3". A section of kind `other` keeps the name it was given.
    static func names(forTypes types: [String], keys: [String], storedLabels: [String], language: String? = "") -> [SongPartName] {
        let kinds = types.map(SongSectionKind.classify)
        var position: [String: Int] = [:], totals: [SongSectionKind: Int] = [:]
        for (key, kind) in zip(keys, kinds) where position[key] == nil {
            totals[kind, default: 0] += 1
            position[key] = totals[kind]
        }
        return kinds.enumerated().map { i, kind in
            SongPartName(kind: kind, number: i < keys.count ? position[keys[i]] ?? 1 : 1, count: totals[kind] ?? 1,
                         written: i < storedLabels.count && (kind == .other || language == nil) ? storedLabels[i] : "", language: language)
        }
    }
}

// MARK: - Compatibility shims for the existing call sites

func songTypeColor(_ type: String) -> Color { SongSectionKind.classify(type).color }

func songTypeLabel(_ type: String) -> String { SongSectionKind.classify(type).localizedName }
