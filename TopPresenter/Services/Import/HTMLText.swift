//
//  HTMLText.swift
//  TopPresenter
//
//  Verses in databases and text files carry a little HTML: "&rsquo;", "<i>".
//

import Foundation

nonisolated enum HTMLText {
    private static let named: [String: String] = [
        "nbsp": " ", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "sbquo": "‚", "bdquo": "„", "laquo": "«", "raquo": "»",
        "ndash": "–", "mdash": "—", "hellip": "…", "middot": "·", "para": "¶", "sect": "§", "deg": "°", "copy": "©", "reg": "®",
        "aacute": "á", "agrave": "à", "acirc": "â", "auml": "ä", "atilde": "ã", "aring": "å", "aelig": "æ", "ccedil": "ç",
        "eacute": "é", "egrave": "è", "ecirc": "ê", "euml": "ë", "iacute": "í", "igrave": "ì", "icirc": "î", "iuml": "ï",
        "ntilde": "ñ", "oacute": "ó", "ograve": "ò", "ocirc": "ô", "ouml": "ö", "otilde": "õ", "oslash": "ø", "oelig": "œ",
        "uacute": "ú", "ugrave": "ù", "ucirc": "û", "uuml": "ü", "szlig": "ß", "iexcl": "¡", "iquest": "¿", "ordm": "º", "ordf": "ª",
        "Aacute": "Á", "Agrave": "À", "Acirc": "Â", "Auml": "Ä", "Ccedil": "Ç", "Eacute": "É", "Egrave": "È", "Ecirc": "Ê",
        "Iacute": "Í", "Icirc": "Î", "Ntilde": "Ñ", "Oacute": "Ó", "Ocirc": "Ô", "Ouml": "Ö", "Uacute": "Ú", "Uuml": "Ü",
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'",
    ]

    /// "&#8217;", "&#x2019;" and "&rsquo;" as the characters they stand for. A
    /// lone "&" stays one.
    static func decoded(_ text: some StringProtocol) -> String {
        guard text.contains("&") else { return String(text) }
        var out = "", rest = Substring(text)
        while let at = rest.firstIndex(of: "&") {
            out += rest[..<at]
            let after = rest[rest.index(after: at)...]
            let name = after.prefix(10).prefix { $0 != ";" }
            let end = after.index(after.startIndex, offsetBy: name.count)
            var value: String?
            if end < after.endIndex, after[end] == ";" {
                if name.first == "#" {
                    let digits = name.dropFirst()
                    let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                    value = code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                } else {
                    value = named[String(name)]
                }
            }
            if let value { out += value; rest = after[after.index(after: end)...] } else { out += "&"; rest = after }
        }
        return out + rest
    }

    /// The text and the tags, in order. A "<" that no ">" follows is a character.
    static func pieces(_ text: String) -> [(text: String, isTag: Bool)] {
        var out: [(String, Bool)] = []
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "<") {
            guard let close = rest[open...].firstIndex(of: ">") else { break }
            if open > rest.startIndex { out.append((decoded(rest[..<open]), false)) }
            out.append((String(rest[rest.index(after: open)..<close]), true))
            rest = rest[rest.index(after: close)...]
        }
        if !rest.isEmpty { out.append((decoded(rest), false)) }
        return out
    }
}
