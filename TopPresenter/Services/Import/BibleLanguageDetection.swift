//
//  BibleLanguageDetection.swift
//  TopPresenter
//
//  Shared language-code utilities: the canonical code→display-name map (used by the
//  Bible picker, import-side correction, and export) plus a defensive correction
//  that fixes a wrongly-declared language from the actual verse-text script.
//

import Foundation

/// Canonical code→display-name map. The app uses custom codes (e.g. "gr" for
/// Greek, "ebr" for Hebrew), not ISO. One source of truth.
nonisolated enum BibleLanguageNames {
    static let map: [String: String] = [
        "ro": "Română", "en": "English", "de": "Deutsch", "fr": "Français",
        "es": "Español", "it": "Italiano", "hu": "Magyar", "ru": "Русский",
        "gr": "Ελληνικά", "ebr": "עברית", "lat": "Latina", "ukr": "Українська",
        "nl": "Nederlands", "pg": "Português", "arab": "العربية",
        "sb": "Srpski", "roma": "Romani",
    ]

    static func name(for code: String) -> String { map[code] ?? code.uppercased() }
}

/// Many sources declare a wrong `language` (e.g. a Greek interlinear tagged "ro").
/// When the verse text is in a non-Latin script that contradicts the declared code,
/// trust the script. Latin scripts are left untouched — letters alone can't tell
/// ro/en/de apart, so we never override there.
nonisolated enum BibleLanguageDetection {
    /// Dominant script of a verse-text sample: "gr" | "ebr" | "cyrillic" | "latin" | nil.
    static func script(of sample: String) -> String? {
        var greek = 0, hebrew = 0, cyrillic = 0, latin = 0
        for scalar in sample.unicodeScalars {
            let c = scalar.value
            if (c >= 0x0370 && c <= 0x03FF) || (c >= 0x1F00 && c <= 0x1FFF) { greek += 1 }
            else if c >= 0x0590 && c <= 0x05FF { hebrew += 1 }
            else if c >= 0x0400 && c <= 0x04FF { cyrillic += 1 }
            else if (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) { latin += 1 }
        }
        if greek > 10 { return "gr" }
        if hebrew > 10 { return "ebr" }
        if cyrillic > 10 { return "cyrillic" }
        if latin > 10 { return "latin" }
        return nil
    }

    /// A declared code in the app's own codes: region dropped ("en-US"),
    /// three-letter ISO forms folded ("eng", "ron", "deu", "ell"…). Files
    /// carry all of these, and an unrecognised code left the module with no
    /// book-name table and its code shown in capitals as its language.
    static func normalize(_ declared: String) -> String {
        let base = declared.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? ""
        let table: [String: String] = [
            "eng": "en", "ron": "ro", "rum": "ro", "deu": "de", "ger": "de", "fra": "fr", "fre": "fr",
            "spa": "es", "ita": "it", "hun": "hu", "rus": "ru",
            "ell": "gr", "gre": "gr", "grc": "gr", "el": "gr",
            "heb": "ebr", "hbo": "ebr", "he": "ebr", "la": "lat",
            "uk": "ukr", "nld": "nl", "dut": "nl", "por": "pg", "pt": "pg",
            "ara": "arab", "ar": "arab", "srp": "sb", "sr": "sb", "rom": "roma",
            "bul": "bg", "mkd": "mk", "mac": "mk", "bel": "be", "kaz": "kk", "pol": "pl", "ces": "cs", "cze": "cs", "slk": "sk",
            "slo": "sk", "hrv": "hr", "slv": "sl", "cat": "ca", "swe": "sv", "nor": "no", "dan": "da", "fin": "fi", "tur": "tr",
        ]
        return table[base] ?? base
    }

    /// The language of a Bible that was just read: what the file declares, put
    /// right by the script it is written in; without a declaration, what the
    /// text reads as, then what its books are called.
    static func language(of result: BibleImportResult) -> String {
        let sample = sample(of: result)
        var declared = normalize(result.language)
        if declared.isEmpty { declared = normalize(SongLanguage.guess(sample)) }
        if declared.isEmpty { declared = BibleBookLocalization.language(ofBookNames: result.books.map(\.name)) ?? "en" }
        return refine(declared: declared, sample: sample)
    }

    /// A few verses from each of a dozen books: the first alone may be a
    /// Hebrew title or a list of names.
    private static func sample(of result: BibleImportResult) -> String {
        let step = max(1, result.books.count / 12)
        return stride(from: 0, to: result.books.count, by: step).compactMap { index in
            result.books[index].chapters.first?.verses.prefix(4).map(\.text).joined(separator: " ")
        }.joined(separator: "\n")
    }

    /// The corrected language code, given the declared code + a verse-text sample.
    static func refine(declared: String, sample: String) -> String {
        let code = normalize(declared)
        switch script(of: sample) {
        case "gr": return "gr"
        case "ebr": return "ebr"
        // Only a code that is not a Cyrillic-script language is overridden:
        // a Bulgarian or Macedonian Bible was being relabelled Russian.
        case "cyrillic": return ["ru", "ukr", "sb", "bg", "mk", "be", "kk"].contains(code) ? code : "ru"
        default: return code    // latin / unknown → trust the declared code
        }
    }
}
