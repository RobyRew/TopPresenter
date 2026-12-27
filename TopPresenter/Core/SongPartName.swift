//
//  SongPartName.swift
//  TopPresenter
//
//  What a part of a song is called: which kind it is, which one of its kind,
//  and in whose words. A box of a look writes it in the way chosen for it.
//

import Foundation

nonisolated struct SongPartName: Hashable, Sendable {
    var kind = SongSectionKind.other
    /// Its place among the parts of its kind, from 1, and how many there are.
    var number = 1, count = 1
    /// What the song says itself, where that is shown.
    var written = ""
    /// Of the words it is named in: "ro"; empty: that of the app; nil: as it is
    /// written in the song.
    var language: String? = ""

    /// How a box writes it. Its name is kept in the box, where a clock has its format.
    enum Style: String, CaseIterable, Sendable {
        /// "2/4", "Chorus"
        case place = ""
        /// "2/4", "Chorus:"
        case placeColon
        /// "Verse 2", "Chorus"
        case name
        /// "Verse 2:", "Chorus:"
        case nameColon
        /// "Verse 2/4", "Chorus"
        case full
    }

    /// Under the words. Nothing for a part nobody gave a name: "Other" says
    /// nothing to the people who sing.
    func text(_ style: Style = .place) -> String {
        guard kind != .other, let language else { return written }
        let word = kind.word(in: language, numbered: count > 1)
        let name = switch style {
        case .place, .placeColon: kind != .verse || count < 2 ? numbered(word) : "\(number)/\(count)"
        case .name, .nameColon: numbered(word)
        case .full: kind != .verse || count < 2 ? numbered(word) : "\(word) \(number)/\(count)"
        }
        return switch style {
        case .placeColon: kind == .verse && count > 1 ? name : name + ":"
        case .nameColon: name + ":"
        default: name
        }
    }

    private func numbered(_ word: String) -> String { count > 1 ? "\(word) \(number)" : word }

    /// For the history, which counts by it: in the words of the app, as it has
    /// always been, or one chorus would be two.
    var recorded: String {
        guard language != nil else { return written }
        var name = self
        name.language = ""
        return name.text()
    }

    /// For whoever operates, in the language of the app.
    var spoken: String {
        guard kind != .other, language != nil else { return written.isEmpty ? kind.localizedName : written }
        return numbered(kind.word(in: "", numbered: count > 1))
    }
}

/// In whose words the slides name the parts of a song (Settings ▸ Songs).
nonisolated enum SongPartWords: String, CaseIterable, Sendable {
    case song, app, file

    static var current: Self {
        let defaults = TextSettings.defaults
        if let chosen = defaults.string(forKey: TextSettings.partWords).flatMap(Self.init) { return chosen }
        // Up to 1.0.1-beta.7 it was a switch: the app's words, or the file's.
        return defaults.object(forKey: TextSettings.labelsInAppLanguage) as? Bool == false ? .file : .song
    }
}

nonisolated extension SongLanguage {
    /// "ro" for "ro-RO" and "ron"; nil for one there are no words for.
    static func code(_ raw: String) -> String? {
        let start = raw.trimmingCharacters(in: .whitespaces).lowercased().prefix { $0.isLetter }
        guard !start.isEmpty else { return nil }
        if words[String(start)] != nil { return String(start) }
        return Locale.LanguageCode(String(start)).identifier(.alpha2).flatMap { words[$0] == nil ? nil : $0 }
    }

    /// Of the kinds in the order they are declared in.
    fileprivate static let words: [String: [String]] = [
        "en": ["Verse", "Chorus", "Bridge", "Pre-chorus", "Intro", "Ending", "Tag", "Interlude", "Other"],
        "ro": ["Strofă", "Refren", "Punte", "Pre-refren", "Intro", "Final", "Tag", "Interludiu", "Altul"],
        "es": ["Estrofa", "Estribillo", "Puente", "Pre-estribillo", "Intro", "Final", "Tag", "Interludio", "Otro"],
        "fr": ["Couplet", "Refrain", "Pont", "Pré-refrain", "Intro", "Final", "Tag", "Interlude", "Autre"],
        "de": ["Strophe", "Refrain", "Bridge", "Pre-Chorus", "Intro", "Schluss", "Tag", "Zwischenspiel", "Andere"],
        "ru": ["Куплет", "Припев", "Бридж", "Предприпев", "Вступление", "Финал", "Тег", "Проигрыш", "Другое"],
        "it": ["Strofa", "Ritornello", "Ponte", "Pre-ritornello", "Intro", "Finale", "Tag", "Interludio", "Altro"],
        "pt": ["Estrofe", "Refrão", "Ponte", "Pré-refrão", "Intro", "Final", "Tag", "Interlúdio", "Outro"],
        "ca": ["Estrofa", "Tornada", "Pont", "Pre-tornada", "Intro", "Final", "Tag", "Interludi", "Altre"],
        "uk": ["Куплет", "Приспів", "Бридж", "Передприспів", "Вступ", "Фінал", "Тег", "Програш", "Інше"],
        "nl": ["Couplet", "Refrein", "Bridge", "Pre-refrein", "Intro", "Slot", "Tag", "Tussenspel", "Anders"],
        "pl": ["Zwrotka", "Refren", "Bridge", "Pre-refren", "Wstęp", "Zakończenie", "Tag", "Interludium", "Inne"],
        "hu": ["Versszak", "Refrén", "Híd", "Elő-refrén", "Intro", "Befejezés", "Tag", "Közjáték", "Egyéb"],
    ]

    static var all: [String] { words.keys.sorted() }

    /// The word at the end of a song, as it is written there.
    static func amen(_ language: String) -> String {
        switch code(language) ?? BibleBookLocalization.uiLanguage {
        case "ro": "Amin."
        case "es", "ca": "Amén."
        case "pt": "Amém."
        case "ru": "Аминь."
        case "uk": "Амінь."
        case "hu": "Ámen."
        default: "Amen."
        }
    }
}

nonisolated extension SongSectionKind {
    /// Its name in one language; empty: in that of the app. A Romanian verse
    /// with a number is "Strofa 2".
    func word(in language: String, numbered: Bool = false) -> String {
        let code = SongLanguage.code(language) ?? BibleBookLocalization.uiLanguage
        if code == "ro", self == .verse, numbered { return "Strofa" }
        let words = SongLanguage.words[code] ?? SongLanguage.words["en"] ?? []
        return Self.allCases.firstIndex(of: self).map { words[$0] } ?? rawValue
    }

    /// In the APP's language.
    var localizedName: String { word(in: "") }
}
