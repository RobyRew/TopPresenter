//
//  TextFileDecoding.swift
//  TopPresenter
//
//  Plain-text song files come from every editor there is: UTF-8 with or
//  without a byte-order mark, UTF-16 from Windows tools, and ANSI in the code
//  page of whoever typed it (1250 Romanian, 1252 Western, 1251 Cyrillic). One
//  decoder for all of them, so the ChordPro and plain-text importers read the
//  same file the same way.
//

import Foundation

nonisolated enum TextFileDecoding {
    /// The text, or nil when no encoding reads it.
    ///
    /// Byte-order marks first: a UTF-8 BOM used to survive as U+FEFF at the
    /// start of the title, and a UTF-16 file failed UTF-8 and was read as
    /// Latin-1 garbage. Then UTF-8, then the ANSI code page the bytes point to
    /// (`ansiEncoding`), then Latin-1, which accepts any bytes.
    static func decode(_ data: Data) -> String? {
        let bytes = [UInt8](data.prefix(3))
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if bytes.count >= 2, bytes[0] == 0xFF, bytes[1] == 0xFE {
            return String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        }
        if bytes.count >= 2, bytes[0] == 0xFE, bytes[1] == 0xFF {
            return String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: ansiEncoding(of: data))
            ?? String(data: data, encoding: .isoLatin1)
    }

    /// Which single-byte code page a non-UTF-8 file is most likely in.
    ///
    /// Windows-1250 was tried for every such file, and it accepts almost any
    /// bytes, so a Spanish or Catalan file (Windows-1252) came in as
    /// „Seńor, żquién…": ñ, ¿, à, è and ò sit on the bytes 1250 gives to ń, ż,
    /// ŕ, č and ň. The two pages agree on most accented letters (á é í ó ú â î
    /// ä ö ü ç ß), so only the bytes they disagree on are counted:
    ///
    /// - Romanian in 1250: ș/Ș ț/Ț ă/Ă (as ş ţ ă);
    /// - Western in 1252: ñ ¿ ¡ à è ì ò ù ê ï û õ æ ø å and capitals.
    ///
    /// More Romanian evidence than Western → 1250, the reverse → 1252, none
    /// either way → 1250 (the two then read the file the same). A file whose
    /// letters are mostly high bytes is Cyrillic (Windows-1251).
    static func ansiEncoding(of data: Data) -> String.Encoding {
        var romanian = 0, western = 0, high = 0, asciiLetters = 0
        var previous: UInt8 = 0
        for byte in data {
            switch byte {
            case 0x41...0x5A, 0x61...0x7A: asciiLetters += 1
            case 0xC0...0xFF: high += 1
            default: break
            }
            switch byte {
            case 0xE3, 0xC3, 0xFE, 0xDE: romanian += 1
            // º and ª after a digit are Spanish ordinals („1º"), not ş/Ş.
            case 0xBA, 0xAA: if !(0x30...0x39).contains(previous) { romanian += 1 } else { western += 1 }
            case 0xF1, 0xD1, 0xBF, 0xA1, 0xE0, 0xC0, 0xE8, 0xC8, 0xEC, 0xF2, 0xD2, 0xF9,
                 0xEA, 0xCA, 0xEF, 0xFB, 0xF5, 0xE6, 0xF8, 0xE5: western += 1
            default: break
            }
            previous = byte
        }
        if high > asciiLetters, high > 0 { return .windowsCP1251 }
        return western > romanian ? .windowsCP1252 : .windowsCP1250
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
