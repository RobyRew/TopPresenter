//
//  SongLanguage.swift
//  TopPresenter
//
//  The language of a song whose file does not say. Text files, presentations,
//  ChordPro and OpenSong have no field for it, and the song list filters by it.
//

import Foundation
import NaturalLanguage

nonisolated enum SongLanguage {
    private static let expected: [NLLanguage] = [
        .romanian, .english, .spanish, .catalan, .french, .german, .russian, .ukrainian, .hungarian, .portuguese,
        .italian, .polish, .czech, .slovak, .bulgarian, .croatian, .dutch, .swedish, .norwegian, .danish, .finnish,
        .turkish, .greek, .hebrew, .arabic,
    ]

    /// "" when the text is too short or could be two languages: an empty
    /// language is asked for later, a wrong one is believed.
    static func guess(_ text: String) -> String {
        guard text.utf8.count >= 40 else { return "" }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = expected
        recognizer.processString(String(text.prefix(1_500)))
        guard let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).first,
              probability >= 0.85 else { return "" }
        return language == .norwegian ? "no" : language.rawValue
    }
}
