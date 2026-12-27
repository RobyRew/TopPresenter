//
//  TextSettings.swift
//  TopPresenter
//
//  The settings that the slides of a song and the names of the books are made
//  with. Functions without a view read them, straight from `UserDefaults`, and
//  a page that shows the result was not told when one changed: each view had
//  to ask for that itself, and most did not. Whoever reads them through here
//  while a view is drawn is told.
//

import Foundation
import Observation
import os

nonisolated final class TextSettings: Observable, @unchecked Sendable {
    static let linesPerSlide = "song_maxLinesPerSlide", bilingual = "song_bilingual", repeatBracket = "song_repeatBracket",
               repeatCount = "song_repeatCount", labelsInAppLanguage = "song_sectionLabelsInAppLanguage", partWords = "song_partWords",
               bookNames = BibleBookLocalization.NameMode.settingKey

    private static let keys = [linesPerSlide, bilingual, repeatBracket, repeatCount, labelsInAppLanguage, partWords, bookNames]
    private static let shared = TextSettings()

    /// The defaults, for one of these keys.
    static var defaults: UserDefaults {
        shared.registrar.access(shared, keyPath: \.known)
        return .standard
    }

    private let registrar = ObservationRegistrar()
    private let values = OSAllocatedUnfairLock(initialState: TextSettings.read())
    private var known: [String] { values.withLock { $0 } }

    private static func read() -> [String] { keys.map { key in UserDefaults.standard.object(forKey: key).map { "\($0)" } ?? "" } }

    private init() {
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.look() }
    }

    /// Any default was written: one of these, or not.
    private func look() {
        let now = Self.read()
        guard now != known else { return }
        registrar.withMutation(of: self, keyPath: \.known) { values.withLock { $0 = now } }
    }
}
