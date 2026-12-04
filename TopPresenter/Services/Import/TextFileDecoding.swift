//
//  TextFileDecoding.swift
//  TopPresenter
//
//  Plain-text song files come from every editor there is: UTF-8 with or
//  without a byte-order mark, UTF-16 from Windows tools, and Romanian ANSI
//  (Windows-1250). One decoder for all of them, so the ChordPro and plain-text
//  importers read the same file the same way.
//

import Foundation

nonisolated enum TextFileDecoding {
    /// The text, or nil when no encoding reads it.
    ///
    /// Byte-order marks first: a UTF-8 BOM used to survive as U+FEFF at the
    /// start of the title, and a UTF-16 file failed UTF-8 and was read as
    /// Latin-1 garbage. Then UTF-8, then Windows-1250 before Latin-1, because
    /// Latin-1 accepts ANY bytes and turned ș and ț into other characters.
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
            ?? String(data: data, encoding: .windowsCP1250)
            ?? String(data: data, encoding: .isoLatin1)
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
