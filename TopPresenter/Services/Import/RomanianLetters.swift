//
//  RomanianLetters.swift
//  TopPresenter
//
//  ş and ţ, with a cedilla, are what Romanian had while computers had no ș and
//  ț. Files from those years have them, and the output drew both kinds, in a
//  font that has only one. In texts known to be Romanian, also the letters of
//  other alphabets that stand for its own: "cãtre", "paºi", "viaþa".
//
//  Each letter takes the place of one letter, so chords keep their places, and
//  search and the comparing of songs read both kinds alike.
//

import Foundation

nonisolated struct RomanianLetters: Sendable {
    private var isRomanian: Bool
    /// Its words have them: a name with ã in it is written the same way.
    private let isMixed: Bool
    /// A language that has ş itself: nothing is changed.
    let isLeft: Bool

    /// Written with ş to this day.
    private static let turkic: Set<String> = ["tr", "az", "tk", "ku", "tt", "tur", "aze", "azj", "azb", "tuk", "kur", "kmr", "tat", "crh", "gag", "diq", "zza"]

    /// `sample`: of a text that says it is Romanian, for many Portuguese songs
    /// do; "não" would become "năo".
    init(language: String, sample: String = "") {
        let code = BibleLanguageDetection.normalize(language)
        isLeft = Self.turkic.contains(code)
        isRomanian = code == "ro" && !Self.isPortuguese(sample)
        isMixed = isRomanian && sample.contains { "ãÃþÞº".contains($0) }
    }

    /// Of a whole Bible: a verse out of a hundred with "ão" is a slip.
    init(language: String, verses: Int, portuguese: Int) {
        self.init(language: language, sample: portuguese * 10 > verses ? "ão" : "")
    }

    static func isPortuguese(_ text: String) -> Bool { text.contains("ão") || text.contains("õ") || text.contains("ÃO") || text.contains("Õ") }

    /// Who wrote it, or whose it is: "João", "São Paulo" and "Þorsteinn" stay
    /// what they are, also beside a Romanian text.
    func name(_ text: String) -> String {
        var letters = self
        letters.isRomanian = isMixed && !Self.isPortuguese(text)
        return letters(text)
    }

    func callAsFunction(_ text: String) -> String {
        guard !isLeft else { return text }
        var text = text
        let isDone = text.utf8.withContiguousStorageIfAvailable { !needsWork($0) } ?? false
        if isDone { return text }
        // "s" and its mark as two characters.
        if text.utf8.contains(0xCC) { text = text.precomposedStringWithCanonicalMapping }
        var bytes = Array(text.utf8)
        for at in bytes.indices.dropLast() {
            if let (lead, next) = bytes.withUnsafeBufferPointer({ letter($0, at) }) { (bytes[at], bytes[at + 1]) = (lead, next) }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    func each(of texts: [String]) -> [String] { texts.map { self($0) } }

    private func needsWork(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        for at in bytes.indices.dropLast() where bytes[at] >= 0xC2 {
            // U+0326 and U+0327, a comma and a cedilla; U+0302 and U+0306.
            let isMark = bytes[at] == 0xCC && [0xA6, 0xA7, 0x82, 0x86].contains(bytes[at + 1])
            if isMark || letter(bytes, at) != nil { return true }
        }
        return false
    }

    /// The two bytes in the place of those at `at`.
    private func letter(_ bytes: UnsafeBufferPointer<UInt8>, _ at: Int) -> (UInt8, UInt8)? {
        switch (bytes[at], bytes[at + 1]) {
        case (0xC5, 0x9E): return (0xC8, 0x98)                          // Ş
        case (0xC5, 0x9F): return (0xC8, 0x99)                          // ş
        case (0xC5, 0xA2): return (0xC8, 0x9A)                          // Ţ
        case (0xC5, 0xA3): return (0xC8, 0x9B)                          // ţ
        case _ where !isRomanian: return nil
        case (0xC3, 0x83), (0xC7, 0x8D): return (0xC4, 0x82)            // Ã Ǎ
        case (0xC3, 0xA3), (0xC7, 0x8E): return (0xC4, 0x83)            // ã ǎ
        case (0xC3, 0x9E): return (0xC8, 0x9A)                          // Þ
        case (0xC3, 0xBE): return (0xC8, 0x9B)                          // þ
        // "paºi", "ºi", "oraº", and not "1º" nor "nº 5".
        case (0xC2, 0xBA), (0xC2, 0xAA):
            let before = at > 0 ? bytes[at - 1] : 0, after = at + 2 < bytes.count ? bytes[at + 2] : 0
            func isLetter(_ byte: UInt8) -> Bool { byte > 0x7F || (0x61...0x7A).contains(byte | 0x20) }
            let isDigit = { (byte: UInt8) in (0x30...0x39).contains(byte) }
            // "nº 5", "nº. 5": what stands behind the space.
            let next = bytes[(at + 2)...].first { $0 != 0x20 && $0 != 0x2E } ?? 0
            guard isLetter(after) ? !isDigit(before) : isLetter(before) && !isDigit(next) else { return nil }
            return (0xC8, bytes[at + 1] == 0xBA ? 0x99 : 0x98)
        default: return nil
        }
    }
}

// MARK: - What is imported

nonisolated extension SongRecord {
    /// Its text in the letters of today. Section keys and the order of singing
    /// name each other and stay.
    mutating func useTodaysLetters() {
        let sample = versions.map(\.text).joined(separator: "\n")
        let letters = RomanianLetters(language: language, sample: sample)
        for field in [\Self.title, \.tags, \.style, \.notes] { self[keyPath: field] = letters(self[keyPath: field]) }
        for field in [\Self.author, \.copyright, \.authorWords, \.authorMusic, \.authorTranslation] { self[keyPath: field] = letters.name(self[keyPath: field]) }
        (titles, themes, collection) = (letters.each(of: titles), letters.each(of: themes), collection.map { letters($0) })
        if let book = songbook {
            let letters = letters.ofBook(book.language)
            songbook = Songbook(name: letters(book.name), publisher: letters(book.publisher), language: book.language, year: book.year)
        }
        for index in versions.indices { versions[index].useTodaysLetters(language: language) }
    }
}

nonisolated extension SongRecord.Version {
    /// By its own words: one that is Portuguese says nothing about the others.
    /// Where it was taken from is an address, and stays.
    fileprivate mutating func useTodaysLetters(language other: String) {
        let letters = RomanianLetters(language: language.isEmpty ? other : language, sample: text)
        for field in [\Self.name, \.displayTitle, \.style, \.notes] { self[keyPath: field] = letters(self[keyPath: field]) }
        for field in [\Self.author, \.copyright, \.authorWords, \.authorMusic, \.authorTranslation] { self[keyPath: field] = letters.name(self[keyPath: field]) }
        songbookName = letters.ofBook("")(songbookName)
        (titles, themes) = (letters.each(of: titles), letters.each(of: themes))
        for section in sections.indices {
            sections[section].label = letters(sections[section].label)
            sections[section].lines = letters.lines(sections[section].lines)
        }
    }
}

nonisolated extension RomanianLetters {
    /// A book holds songs of many hands: only ş and ţ, and the same in the book
    /// itself and where a song names it, or the two are not one book any more.
    func ofBook(_ language: String) -> RomanianLetters { RomanianLetters(language: isLeft ? "tr" : RomanianLetters(language: language).isLeft ? language : "") }

    /// The translations of a line are in languages of their own.
    func lines(_ lines: [SongLine]) -> [SongLine] {
        lines.map { line in
            var line = line
            line.text = self(line.text)
            for (code, text) in line.translations { line.translations[code] = RomanianLetters(language: code, sample: text)(text) }
            return line
        }
    }
}

nonisolated extension Song {
    /// Of a song that was typed, or pasted from an old document.
    func useTodaysLetters() {
        let sample = versions.flatMap(\.sections).map(\.plainText).joined(separator: "\n")
        func correct<T: AnyObject>(_ object: T, _ letters: RomanianLetters, _ fields: [ReferenceWritableKeyPath<T, String>], areNames: Bool = false) {
            for field in fields {
                let new = areNames ? letters.name(object[keyPath: field]) : letters(object[keyPath: field])
                if !new.utf8.elementsEqual(object[keyPath: field].utf8) { object[keyPath: field] = new }
            }
        }
        let letters = RomanianLetters(language: language, sample: sample)
        correct(self, letters, [\.title, \.tags, \.titlesJSON, \.themesJSON, \.style, \.notes])
        correct(self, letters, [\.author, \.copyright, \.authorWords, \.authorMusic, \.authorTranslation], areNames: true)
        for version in versions {
            let letters = RomanianLetters(language: version.language.isEmpty ? language : version.language, sample: version.sections.map(\.plainText).joined(separator: "\n"))
            correct(version, letters, [\.name, \.displayTitle, \.titlesJSON, \.themesJSON, \.style, \.notes])
            correct(version, letters, [\.author, \.copyright, \.authorWords, \.authorMusic, \.authorTranslation], areNames: true)
            correct(version, letters.ofBook(""), [\.songbookName])
            for section in version.sections {
                correct(section, letters, [\.label])
                let lines = section.lines, new = letters.lines(lines)
                if !new.map(\.text).joined().utf8.elementsEqual(lines.map(\.text).joined().utf8) { section.lines = new }
            }
        }
    }
}

nonisolated extension BibleImportResult {
    /// The words of the translation. Of what is beside them, notes and the
    /// text about it, only ş and ţ: ã may be a letter of another language there.
    mutating func useTodaysLetters() {
        // Portuguese Bibles are marked "ro" too.
        var verses = 0, portuguese = 0
        for text in books.lazy.flatMap(\.chapters).flatMap(\.verses).lazy.map(\.text) where text.contains("ã") || text.contains("Ã") {
            verses += 1
            if RomanianLetters.isPortuguese(text) { portuguese += 1 }
        }
        let letters = RomanianLetters(language: language, verses: verses, portuguese: portuguese), marks = RomanianLetters(language: letters.isLeft ? language : "")
        moduleName = letters(moduleName)
        description = marks(description)
        (nameLocal, copyright, about, textSource) = (letters(nameLocal), marks(copyright), marks(about), marks(textSource))
        for b in books.indices {
            books[b].name = letters(books[b].name)
            books[b].abbreviation = letters(books[b].abbreviation)
            books[b].introduction = books[b].introduction.map { marks($0) }
            for c in books[b].chapters.indices {
                for h in (books[b].chapters[c].headings ?? []).indices {
                    books[b].chapters[c].headings![h].text = letters(books[b].chapters[c].headings![h].text)
                }
                for v in books[b].chapters[c].verses.indices { books[b].chapters[c].verses[v].useTodaysLetters(letters, marks) }
            }
        }
    }
}

nonisolated private extension BibleImportVerse {
    mutating func useTodaysLetters(_ letters: RomanianLetters, _ marks: RomanianLetters) {
        text = letters(text)
        gloss = letters(gloss)
        for r in (runs ?? []).indices {
            runs![r].text = letters(runs![r].text)
            if let gloss = runs![r].gloss { runs![r].gloss = letters(gloss) }
        }
        for f in (footnotes ?? []).indices { footnotes![f].text = marks(footnotes![f].text) }
    }
}
