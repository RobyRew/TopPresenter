//
//  TextFileDecoding.swift
//  TopPresenter
//
//  Text files come from every editor there is: UTF-8 with or without a
//  byte-order mark, UTF-16 from Windows tools, and ANSI in the code page of
//  whoever typed it. One decoder for all of them.
//

import Foundation

nonisolated enum TextFileDecoding {
    /// The text, or nil when no encoding reads it: the byte-order mark first,
    /// then UTF-8, then UTF-16 without a mark, then the likeliest code page.
    static func decode(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(3))
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { return String(data: data.dropFirst(3), encoding: .utf8) }
        if bytes.starts(with: [0xFF, 0xFE]) { return String(data: data.dropFirst(2), encoding: .utf16LittleEndian) }
        if bytes.starts(with: [0xFE, 0xFF]) { return String(data: data.dropFirst(2), encoding: .utf16BigEndian) }
        // Every other byte zero: Latin text in UTF-16, saved without its mark.
        let head = [UInt8](data.prefix(400))
        if head.count >= 8 {
            let even = stride(from: 0, to: head.count, by: 2).filter { head[$0] == 0 }.count
            let odd = stride(from: 1, to: head.count, by: 2).filter { head[$0] == 0 }.count
            if odd * 3 > head.count { return String(data: data, encoding: .utf16LittleEndian) }
            if even * 3 > head.count { return String(data: data, encoding: .utf16BigEndian) }
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: ansiEncoding(of: data))
            ?? String(data: data, encoding: .isoLatin1)
    }

    /// A language, the letters it has beside a–z, and the pages it was typed in.
    /// The Romanian ones come first: a tie between languages goes to them.
    private static let languages: [(pages: [String.Encoding], letters: Set<Character>)] = {
        let central: [String.Encoding] = [.windowsCP1250, .isoLatin2]
        let western: [String.Encoding] = [.windowsCP1252]
        return [
            (central, Set("ăâîşţșțĂÂÎŞŢ")), (central, Set("áéíóöőúüűÁÉÍÓÖŐÚÜŰ")), (central, Set("ąćęłńóśźżĄĆĘŁŃÓŚŹŻ")),
            (central, Set("áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ")), (central, Set("áäčďéíĺľňóôŕšťúýžÁÄČĎÉÍĹĽŇÓÔŔŠŤÚÝŽ")),
            (central, Set("čćđšžČĆĐŠŽ")),
            (western, Set("áéíñóúü¿¡ºªÁÉÍÑÓÚÜ")), (western, Set("àçèéíïòóúü·ÀÇÈÉÍÏÒÓÚÜ")), (western, Set("àâçèéêëîïôœùûüÿÀÂÇÈÉÊËÎÏÔŒÙÛÜ")),
            (western, Set("ãáàâçéêíõóôúüºªÃÁÀÂÇÉÊÍÕÓÔÚÜ")), (western, Set("àèéìíîòóùúÀÈÉÌÍÎÒÓÙÚ")), (western, Set("äöüßÄÖÜ")),
            (western, Set("åäöæøéÅÄÖÆØÉ")),
        ]
    }()
    private static let punctuation = Set("„“”‘’‚‹›«»–—…•°§©®™ \u{A0}\u{AD}´`")

    /// Without what stands in square brackets on one line, up to 12 bytes.
    private static func withoutChords(_ data: Data) -> [UInt8] {
        var out: [UInt8] = [], open: Int?
        for byte in data {
            if byte == UInt8(ascii: "[") { open = out.count }
            out.append(byte)
            guard let start = open else { continue }
            if byte == UInt8(ascii: "]") { out.removeSubrange(start...); open = nil } else if out.count - start > 12 || byte == 10 || byte == 13 { open = nil }
        }
        return out
    }

    /// Letters of 1251 before 0xC0: ё, and those Ukrainian and Belarusian have.
    private static let cyrillicBelow: Set<UInt8> = [0xA8, 0xB8, 0xA5, 0xB4, 0xAA, 0xBA, 0xAF, 0xBF, 0xB2, 0xB3]
    /// How often each letter is met in Russian, in tenths of a percent.
    private static let cyrillicFrequency: [Character: Double] = [
        "о": 110, "е": 85, "а": 80, "и": 74, "н": 67, "т": 63, "с": 55, "р": 47, "в": 45, "л": 44, "к": 35, "м": 32, "д": 30, "п": 28,
        "у": 26, "я": 20, "ы": 19, "ь": 17, "г": 17, "з": 17, "б": 16, "ч": 14, "й": 12, "х": 10, "ж": 9, "ш": 7, "ю": 6, "ц": 5,
        "щ": 4, "э": 3, "ф": 3, "ъ": 0.4, "ё": 3, "і": 20, "ї": 6, "є": 6, "ґ": 0.2,
    ]

    /// How much a text looks like one when it is read in this page.
    ///
    /// KOI8-R has its small letters where 1251 has the capitals, so either
    /// reading gives letters. In the wrong one the rare letters are common, and
    /// a word begins small and goes on in capitals.
    private static func likelihood(of data: Data, in page: String.Encoding) -> Double {
        var sum = 0.0, isAfterSmall = false
        for letter in String(data: data, encoding: page) ?? "" where !letter.isASCII || letter.isWhitespace {
            guard letter.isLetter else { isAfterSmall = false; if !letter.isASCII { sum += log(0.05) }; continue }
            sum += log(cyrillicFrequency[Character(letter.lowercased())] ?? 0.05)
            if isAfterSmall, letter.isUppercase { sum -= 6 }
            isAfterSmall = letter.isLowercase
        }
        return sum
    }

    /// Which single-byte code page a file that is not UTF-8 is most likely in.
    ///
    /// The same byte is „ő" in Budapest and "õ" in Lisbon, and every page
    /// accepts nearly every byte, so the pages are judged by what they make of
    /// the text: all its letters have to belong to ONE language.
    static func ansiEncoding(of data: Data) -> String.Encoding {
        // Cyrillic: whole words of high bytes. In a song with chords most
        // letters are still a–z, so the total says nothing; and the chords
        // stand inside the words.
        var run = 0, inWords = 0, high = 0
        for byte in withoutChords(data) {
            if byte >= 0xC0 || cyrillicBelow.contains(byte) { run += 1; high += 1; if run == 3 { inWords += 3 } else if run > 3 { inWords += 1 } } else { run = 0 }
        }
        guard high > 0 else { return .windowsCP1250 }
        if inWords * 2 > high {
            let koi8 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(0x0A02))
            let words = Data(withoutChords(data))
            return likelihood(of: words, in: koi8) > likelihood(of: words, in: .windowsCP1251) ? koi8 : .windowsCP1251
        }

        var texts: [String.Encoding: [Character: Int]] = [:]
        for page in [String.Encoding.windowsCP1250, .windowsCP1252, .isoLatin2] {
            guard let text = String(data: data, encoding: page) else { continue }
            var counts: [Character: Int] = [:]
            for character in text where !character.isASCII && !punctuation.contains(character) { counts[character, default: 0] += 1 }
            texts[page] = counts
        }
        var best: (score: Int, page: String.Encoding) = (Int.min, .windowsCP1250)
        for (pages, letters) in languages {
            for page in pages {
                guard let counts = texts[page] else { continue }
                // A letter the language does not have weighs more than one it has.
                let score = counts.reduce(0) { $0 + (letters.contains($1.key) ? $1.value : -3 * $1.value) }
                if score > best.score { best = (score, page) }
            }
        }
        return best.page
    }

    /// Lines with any line ending: CRLF, lone CR (old Mac files) or LF.
    /// `components(separatedBy: .newlines)` splits CRLF into two separators,
    /// so every line was followed by an empty one.
    static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }
}
