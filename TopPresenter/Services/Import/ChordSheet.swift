//
//  ChordSheet.swift
//  TopPresenter
//
//  Chords that stand among the words of a song. Sheets from the internet have
//  them above the line they are played on, between bars, in brackets, in small
//  letters where they are minor, or as Do Re Mi; and beside them "Capo 2",
//  tablature, how a chord is gripped, and who holds the rights. All of it was
//  read as words, and projected.
//
//  Where one line alone says too little, the rest of the song does: "A" is a
//  chord in a song that has others, and "Amin" is what people say at the end.
//

import Foundation

// MARK: - One line

nonisolated enum ChordLine {
    /// "G", "F#m7", "Bbsus4", "C/E", "N.C."
    static func isChord(_ token: String) -> Bool {
        if token == "N.C." { return true }
        guard let root = token.first, ("A"..."H").contains(root) else { return false }
        let halves = token.split(separator: "/", omittingEmptySubsequences: false)
        guard halves.count <= 3 else { return false }
        var quality = halves[0].dropFirst()
        if let sign = quality.first, "#b♯♭".contains(sign) { quality = quality.dropFirst() }
        for bass in halves.dropFirst() {
            let isNote = bass.first.map { ("A"..."H").contains($0) } == true && bass.dropFirst().allSatisfy { "#b♯♭".contains($0) }
            guard isNote || (!bass.isEmpty && bass.allSatisfy(\.isNumber)) else { return false }
        }
        // "C-7" is a minor one and "C7-5" has a flat fifth; "B-3-" is a fret.
        if quality.first == "-", quality.last == "-", quality.contains(where: \.isNumber) { return false }
        // What is left has to be made of the parts chord names are made of.
        var rest = quality.lowercased()
        for part in ["maj", "min", "sus", "add", "dim", "aug", "omit", "no", "m"] { rest = rest.replacingOccurrences(of: part, with: "") }
        return rest.allSatisfy { $0.isNumber || "#b♯♭+-°øδ△()".contains($0) }
    }

    /// "Amin" is A minor to a musician, and "Amen" in Romanian.
    static func isAmen(_ token: String) -> Bool { token.lowercased() == "amin" }

    /// A tab goes to the next of eight columns, as where the sheet was written.
    static func opened(_ line: String) -> String {
        guard line.utf8.contains(9) else { return line }
        var out = ""
        for character in line { out += character == "\t" ? String(repeating: " ", count: 8 - out.count % 8) : String(character) }
        return out
    }

    /// What stands between chords and is none: "-", "///", "\\\\", "||:", "x2".
    fileprivate static func isBetween(_ token: Substring) -> Bool {
        token.allSatisfy { "/\\-–—.:*%[]()•<>".contains($0) } || isRepeat(token)
    }

    /// "x2", "2x", "(x3)", "bis".
    fileprivate static func isRepeat(_ token: Substring) -> Bool {
        let bare = token.trimmingCharacters(in: CharacterSet(charactersIn: "().:/")).lowercased().replacing("×", with: "x")
        guard bare != "bis" else { return true }
        guard bare.count > 1, bare.count < 4, bare.hasPrefix("x") != bare.hasSuffix("x") else { return false }
        return bare.drop { $0 == "x" }.prefix { $0 != "x" }.allSatisfy(\.isNumber)
    }

    /// Bars, beats and how often: what a line of chords may have under them
    /// and still have nothing to sing.
    static func isPlayed(_ text: String) -> Bool {
        text.split(whereSeparator: { $0.isWhitespace || "|‖".contains($0) }).allSatisfy(isBetween)
    }

    /// The chords of a line that holds nothing else, each at its column. One
    /// chord alone is not taken for one: „A" and "Am" are words.
    static func read(_ line: String) -> [SongChord]? {
        var chords: [SongChord] = []
        var token = Substring(), start = 0
        for (column, character) in (opened(line) + " ").enumerated() {
            guard " |,".contains(character) else {
                if token.isEmpty { start = column }
                token.append(character)
                continue
            }
            defer { token = "" }
            guard !token.isEmpty, !isBetween(token) else { continue }
            // "D///": the beats it is held for.
            while let last = token.last, "/\\".contains(last) { token.removeLast() }
            // "C /B Am": the bass goes on alone under the chord before it.
            if token.first == "/" { token = Substring(underChord(String(token), after: chords.last?.sym)) }
            guard isChord(String(token)) else { return nil }
            chords.append(SongChord(sym: String(token), pos: start))
        }
        guard chords.contains(where: { !isAmen($0.sym) }), chords.count >= 2 || chords.contains(where: { $0.sym.count > 1 && $0.sym != "Am" }) else { return nil }
        return chords
    }

    fileprivate static func underChord(_ bass: String, after chord: String?) -> String {
        let isBass = bass.count < 4 && !bass.hasSuffix("m"), before = chord?.prefix { $0 != "/" }
        return if isBass, let before { before + bass } else { String(bass.dropFirst()) }
    }
}

// MARK: - A whole song

nonisolated struct ChordSheet {
    /// The lines of each part as they are sung, with the chords over them.
    private(set) var sections: [[SongLine]]
    /// What was among them for the players, and who wrote it.
    private(set) var remarks: [String] = []
    private(set) var capo = 0
    private(set) var key = ""
    /// The lines that say these two: for a song that has others already.
    private(set) var capoLine = "", keyLine = ""
    private(set) var copyright = ""
    /// The line it begins with, without those that went on from it.
    private(set) var copyrightLine = ""
    private(set) var isChanged = false

    /// The first line is the title, and the second drawn under it.
    private var hasTitle = false
    private let isSolfege: Bool
    private let isSheet: Bool

    /// `title`: of the song, which stands underlined above the words.
    init(_ sections: [[SongLine]], title: String = "") {
        self.sections = sections
        // Nearly all songs have words and nothing else.
        let looks = sections.map { $0.map { ($0.chords.isEmpty || $0.text.contains("--")) && $0.translations.isEmpty ? Look($0.text) : Look() } }
        guard looks.joined().contains(where: \.isWorthReading) else { (isSolfege, isSheet) = (false, false); return }
        // What tells: a line that can be nothing else, or chords that are
        // in their place already.
        var tonic = 0, isSheet = false
        for (line, look) in zip(sections.joined(), looks.joined()) {
            if !line.chords.isEmpty { isSheet = true } else if look.mayBeRow, Self.isSolfege(line.text) { tonic += 1 }
        }
        isSolfege = tonic > 1
        self.isSheet = isSheet || isSolfege || zip(sections.joined(), looks.joined()).contains { $1.mayBeRow && Row($0.text, isSolfege: false, isSheet: true)?.isSure == true }
        let total = sections.reduce(0) { $0 + $1.count }
        if let first = sections.first, let name = first.first, first.count > 2, name.chords.isEmpty, case .rule? = Self.remark(first[1].text.trimmingCharacters(in: .whitespaces)),
           !title.isEmpty, SongText.letters(name.text) == SongText.letters(title) { hasTitle = true }
        var place = 0, waiting: (part: Int, row: Row)?
        for index in sections.indices {
            var (lines, left) = read(sections[index], looks[index], from: place, of: total)
            place += sections[index].count
            // A blank line between the chords and their words made two parts.
            if let waiting, let first = Self.lineWithoutChords(lines) {
                lines[first] = Self.over(lines[first], waiting.row)
                self.sections[waiting.part].removeLast()
            }
            waiting = left.map { (index, $0) }
            guard lines != sections[index] else { continue }
            self.sections[index] = lines
            isChanged = true
        }
    }

    /// The first line of a part, when it alone has no chords over it.
    private static func lineWithoutChords(_ lines: [SongLine]) -> Int? {
        let shown = lines.indices.filter { !lines[$0].chords.isEmpty || !lines[$0].text.allSatisfy(\.isWhitespace) }
        guard let first = shown.first, lines[first].chords.isEmpty, lines[first].translations.isEmpty, !isName(lines[first].text),
              shown.contains(where: { !lines[$0].chords.isEmpty && !lines[$0].text.isEmpty }) else { return nil }
        return first
    }

    /// "Refren:" alone. With words behind it, the chords are theirs.
    private static func isName(_ line: String) -> Bool { SongHeading(line).map { $0.kind != nil && $0.rest.isEmpty } ?? false }

    private static func over(_ line: SongLine, _ row: Row) -> SongLine {
        let text = line.text.replacing("\u{A0}", with: " "), words = text.trimmingCharacters(in: .whitespaces)
        let leading = ChordLine.opened(text).prefix(while: \.isWhitespace).count
        return SongLine(text: words, chords: row.chords.map { SongChord(sym: $0.sym, pos: min(max($0.pos - leading, 0), words.count)) })
    }

    /// Lines that are known to be about the song, each where it belongs.
    init(about lines: [String]) {
        (sections, isSolfege, isSheet) = ([], false, false)
        for line in lines {
            let words = line.trimmingCharacters(in: .whitespaces)
            if !words.isEmpty { keep(Self.remark(words) ?? Self.credit(words, goesOn: true, isLast: true) ?? .note(words)) }
        }
    }

    /// "Capo 3", "Key: D".
    static func isForPlayers(_ line: String) -> Bool {
        switch remark(line.trimmingCharacters(in: .whitespaces)) { case .capo, .key: true; default: false }
    }

    /// Whether a line may be one that is not sung, by a look at it alone: to
    /// find the songs worth reading.
    static func maySay(_ line: String) -> Bool {
        let look = Look(line), words = line.trimmingCharacters(in: .whitespaces)
        guard look.isWorthReading else { return false }
        return look.mayBeRow && (Row(ChordLine.opened(line), isSolfege: false, isSheet: true) != nil || isSolfege(line))
            || (remark(words) != nil || played(words) != nil || label(of: line) != nil || credit(words, goesOn: false, isLast: true) != nil)
    }

    // MARK: Parts

    /// `left`: chords at the end of it, which may be over the next one's words.
    private mutating func read(_ lines: [SongLine], _ looks: [Look], from place: Int, of total: Int) -> (lines: [SongLine], left: Row?) {
        var out: [SongLine] = []
        /// Chords that wait for the words under them.
        var held: Row?
        var isPlayedNext = false, isCredits = false
        /// Where a rule began a stanza.
        var drawn: [Int] = []
        func standing(_ row: Row) -> SongLine { SongLine(text: row.beats, chords: row.beats.isEmpty ? row.chords : row.inBeats) }
        func flush() {
            if let held { out.append(standing(held)) }
            held = nil
        }
        for (index, line) in lines.enumerated() {
            if hasTitle, place + index == 0 { continue }
            guard looks[index].isWorthReading || held != nil || isCredits || index + 1 < lines.count && looks[index + 1].isWorthReading && line.text.hasSuffix(":") else { isPlayedNext = false; out.append(line); continue }
            let text = ChordLine.opened(line.text.replacing("\u{A0}", with: " ")), words = text.trimmingCharacters(in: .whitespaces)
            // A rule under which a row of chords was put.
            if !line.chords.isEmpty, line.translations.isEmpty, words.count > 3, words.allSatisfy({ "-_=".contains($0) }) {
                flush()
                out.append(SongLine(text: "", chords: line.chords))
                continue
            }
            // A string of the guitar, over which a row of chords was put.
            if !line.chords.isEmpty, line.translations.isEmpty, text.contains("--"), Self.isTablature(words) {
                flush()
                // One letter over it was the name of the string above.
                if line.chords.count > 1 || line.chords[0].sym.count > 1 { out.append(SongLine(text: "", chords: line.chords)) }
                if words.contains(where: \.isLetter) || words.contains(where: \.isNumber) { keep(.note(words)) }
                continue
            }
            guard line.chords.isEmpty, line.translations.isEmpty else { flush(); isPlayedNext = false; out.append(line); continue }
            guard !words.isEmpty else { flush(); out.append(line); continue }
            if Self.isSigned(words) { flush(); keep(.note(words)); continue }
            // Who wrote it stands at the top or at the foot.
            let left = total - place - index, isAtFoot = left <= 12
            // "*More songs on request:", and the address.
            if words.hasPrefix("*"), words.hasSuffix(":"), index + 1 < lines.count, Self.hasAddress(lines[index + 1].text) { continue }
            // "Link pentru cântare:".
            if words.hasSuffix(":"), words.count > 7, SongHeading(words)?.kind == nil, index + 1 < lines.count, Self.hasAddress(lines[index + 1].text) { flush(); keep(.note(words)); continue }
            if isAtFoot || place + index < 3, let credit = Self.credit(words, goesOn: isCredits && SongHeading(words)?.kind == nil, isLast: left <= 7 || place + index < 3) {
                flush()
                // "© 1985 Word Music (a division of Word," goes on in the next.
                if isCredits, isOpen(copyright) { copyright += " " + words } else { keep(credit) }
                // In a short song the first line is near the last one too.
                isCredits = isCredits || credit.opensMore && left <= 6 && place + index > 2
                continue
            }
            isCredits = false
            if let remark = Self.remark(words) {
                flush()
                keep(remark)
                // Drawn under the chorus, over the next stanza: `PartNames`
                // reads it.
                if case .rule = remark, Self.isDrawn(words), Self.endsInChorus(out), let next = lines[(index + 1)...].first(where: { !$0.chords.isEmpty || !$0.text.allSatisfy(\.isWhitespace) }), !Self.isName(next.text) { drawn.append(out.count); out.append(SongLine(text: "Verse")) }
                continue
            }
            if isSheet, let name = Self.played(words) {
                flush()
                out.append(SongLine(text: "", chords: [SongChord(sym: name, pos: 0)]))
                isPlayedNext = Self.isInstrumental(words)
                continue
            }
            if let row = Row(text, isSolfege: isSolfege, isSheet: isSheet) {
                flush()
                // Between bars, or after "Intro": played by itself.
                if row.hasBars || isPlayedNext { out.append(standing(row)) } else { held = row }
                continue
            }
            isPlayedNext = false
            if let (name, rest, column) = Self.label(of: text), let row = Row(rest, isSolfege: isSolfege, isSheet: isSheet) {
                flush()
                out.append(standing(row.named(name, at: column)))
                continue
            }
            guard let row = held else { out.append(line); continue }
            if Self.isName(words) { flush(); out.append(line); continue }
            held = nil
            out.append(Self.over(line, row))
        }
        let left = held
        flush()
        // What stood under the rule was a credit, or is only played.
        for place in drawn.reversed() where out[(place + 1)...].first(where: { $0.text.contains(where: \.isLetter) }).map({ Self.isName($0.text) }) ?? true { out.remove(at: place) }
        while out.count < lines.count, let last = out.last, last.chords.isEmpty, last.translations.isEmpty, last.text.allSatisfy(\.isWhitespace) { out.removeLast() }
        return (out, left)
    }

    /// The last name in these lines is a chorus, and has its words.
    private static func endsInChorus(_ lines: [SongLine]) -> Bool {
        guard let name = lines.lastIndex(where: { isName($0.text) }), SongHeading(lines[name].text)?.kind == .chorus else { return false }
        return lines[(name + 1)...].contains { $0.text.contains(where: \.isLetter) }
    }

    private static func isDrawn(_ words: String) -> Bool { words.count > 2 && words.allSatisfy { "-=_~*—–".contains($0) } }

    /// Broken off in the middle of a name.
    private func isOpen(_ credit: String) -> Bool {
        credit.count { $0 == "(" } > credit.count { $0 == ")" } || [",", "/", "&", " by", " and"].contains(where: credit.hasSuffix)
    }

    // MARK: What is not sung

    private enum Remark {
        /// Drawn between the parts.
        case rule
        case note(String)
        case capo(Int, String)
        case key(String, String)
        case rights(String)
        /// Any more of it: "Words and Music by", and the names below.
        case author(String)

        var opensMore: Bool { switch self { case .rights, .author: true; default: false } }
    }

    private mutating func keep(_ remark: Remark) {
        switch remark {
        case .rule: break
        case .note(let text), .author(let text): remarks.append(text)
        case .rights(let text):
            if copyright.isEmpty { (copyright, copyrightLine) = (text, text) } else { remarks.append(text) }
        case .capo(let fret, let text):
            if capo == 0 { (capo, capoLine) = (fret, text) }
            if text.count > 8 || capo != fret { remarks.append(text) }
        case .key(let name, let text):
            // "Key: F (Capo 1)": that is how it sounds, and not what is played.
            if let place = text.range(of: "capo", options: .caseInsensitive) {
                if capo == 0, case .capo(let fret, _)? = Self.remark(String(text[place.lowerBound...])) { (capo, capoLine) = (fret, text) }
                remarks.append(text)
                return
            }
            if key.isEmpty { (key, keyLine) = (name, text) } else if key != name { remarks.append(text) }
        }
    }

    private static func remark(_ words: String) -> Remark? {
        guard let first = words.first else { return nil }
        if isDrawn(words) || rules.contains(words.lowercased()) { return .rule }
        if words.contains("--") && isTablature(words) || isFrets(words) || ("A"..."H").contains(first) && isFingering(words) { return .note(words) }
        if let equals = words.firstIndex(of: "="), ("A"..."H").contains(first), isGrip(words, equals) { return .note(words) }
        let lower = words.prefix(70).lowercased().drop { " -–*([".contains($0) }
        if lower.hasPrefix("capo"), words.count <= 70 {
            if let fret = fret(lower) { return .capo(fret, words) }
            // "Capo: I/II". "Capodopera" is sung.
            if lower.hasPrefix("capodastr") || lower.dropFirst(4).first?.isLetter != true, lower.contains(where: { $0.isNumber || ":/".contains($0) }) { return .note(words) }
        }
        // "Original +2", "Transpose: -1", "(Transpose -2 in G)".
        for name in ["transpose", "transpunere", "original", "barem"] where lower.hasPrefix(name) && words.count < 30 {
            let step = lower.dropFirst(name.count).split { " :=()".contains($0) }.first?.replacing("–", with: "-") ?? ""
            if Int(step) != nil, name != "original" || words.count < 20 { return .note(words) }
        }
        // That of the song on a record is not the one of the chords here.
        if lower.hasPrefix("original"), lower.contains(":") || lower.contains("+") || ["originalul ", "originala ", "original key"].contains(where: lower.hasPrefix), words.count < 70 { return .note(words) }
        // "[Gama Do] C e F": the chords once more, a step higher.
        if words.hasPrefix("[Gama "), words.contains("] ") { return .note(words) }
        for name in ["tonalitatea", "tonalitate", "tonul", "gama", "gamă", "key of", "key", "ton"] where lower.hasPrefix(name) {
            let rest = words.drop { " -–*([".contains($0) }.dropFirst(name.count)
            guard let next = rest.first, !next.isLetter, words.count < 70 else { break }
            let isMarked = ":=.-–".contains(next)
            guard let key = tonic(rest) else { return isMarked && name != "key" && lower.contains(where: \.isNumber) ? .note(words) : lower.contains("original") ? .note(words) : nil }
            if lower.contains("original") { return .note(words) }
            // "Ton la Dumnezeu" is sung.
            if name == "ton", !isMarked { break }
            return .key(key, words)
        }
        if lower.hasPrefix("acorduri"), aboutChords(words, lower) { return .note(words) }
        return nil
    }

    private static let rules: Set<String> = ["acorduri:", "open chords", "open chords:", "eadgbe", "column_break", "acorduri folosite", "acorduri folosite:", "acordurile folosite:", "tab pentru acorduri:", "tab pentru acorduri", "key change", "(key change)"]

    /// "3", "III", "primul", "al doilea". More than one says nothing.
    private static func fret(_ line: Substring) -> Int? {
        let romans = ["i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix"], names = ["primul", "doilea", "treilea", "patrulea", "cincilea", "saselea", "șaselea", "saptelea", "șaptelea"], places = [1, 2, 3, 4, 5, 6, 6, 7, 7]
        let digits = line.prefix { $0 != "=" }.split { !$0.isNumber }
        if let first = digits.first.flatMap({ Int($0) }) {
            // "capo 2/3".
            if line.contains("\(first)/"), digits.count > 1 { return nil }
            return (1...11).contains(first) ? first : nil
        }
        let words = line.dropFirst(4).split { !$0.isLetter }
        let frets = words.compactMap { word in romans.firstIndex(of: String(word)).map { $0 + 1 } ?? names.firstIndex(of: String(word)).map { places[$0] } }
        return frets.count == 1 ? frets[0] : nil
    }

    /// "D", "Mi major", "Re bemol", "do#m", "D Major (Re major)": the name a
    /// key has in a song. nil with anything else behind it.
    private static func tonic(_ text: Substring) -> String? {
        var words = text.split { " :=.\t-–*()[]".contains($0) }.map(String.init)
        if let place = words.firstIndex(where: { $0.lowercased().hasPrefix("capo") }) { words.removeSubrange(place...) }
        guard let first = words.first, words.count < 6 else { return nil }
        let small: Set<String> = ["minor", "min", "m"], large: Set<String> = ["major", "maj", "majora"]
        var name = first
        // "DOmin", "Do#Major".
        for end in small.union(large).subtracting(["m"]).sorted(by: { $0.count > $1.count }) where name.count > end.count && name.lowercased().hasSuffix(end) { words.insert(String(name.suffix(end.count)), at: 1); name.removeLast(end.count); break }
        let isLetter = name.first?.isUppercase == true && ChordLine.isChord(name) && name.count < 5
        guard var symbol = isLetter ? name : letter(name.prefix(1).uppercased() + name.dropFirst().lowercased()) else { return nil }
        var rest = words.dropFirst()
        if let sign = rest.first?.lowercased(), ["bemol", "diez"].contains(sign) { symbol += sign == "bemol" ? "b" : "#"; rest = rest.dropFirst() }
        if let mode = rest.first, small.contains(mode.lowercased()) || large.contains(mode.lowercased()) {
            if small.contains(mode.lowercased()), !symbol.hasSuffix("m") { symbol += "m" }
            rest = rest.dropFirst()
        } else if let other = rest.first, !isLetter || letter(other) == nil { return nil }
        // "(Re major)": the same in other words.
        return rest.allSatisfy { ChordLine.isChord($0) || letter($0) != nil || small.contains($0.lowercased()) || large.contains($0.lowercased()) } && ChordLine.isChord(symbol) ? symbol : nil
    }

    /// "Acorduri: Florin Salanta", and not "Acorduri calde, sunet lin".
    private static func aboutChords(_ words: String, _ lower: Substring) -> Bool {
        guard words.count < 70 else { return false }
        let rest = words.dropFirst(words.prefix { $0.isLetter }.count).drop { $0 == " " }
        return rest.first == ":" || ["acorduri folosite", "acordurile folosite", "acorduri pentru ", "acordurile sunt ", "acordurile strof", "acordurile melodiei ", "acorduri crestine", "acorduri creștine"].contains(where: lower.hasPrefix)
            || rest.hasPrefix("de ") && rest.dropFirst(3).first?.isUppercase == true
    }

    /// "G|---0--2--|", "D:--9-9-9--|": a string of the guitar, and its frets.
    private static func isTablature(_ words: String) -> Bool {
        let frets = words.drop { $0.isLetter || "#♯♭ ".contains($0) }
        guard words.count - frets.count <= 3, let mark = frets.first, "|:-".contains(mark) || mark.isNumber && words.count { $0 == "-" } * 2 > words.count,
              frets.contains(where: \.isNumber) || frets.contains("|") || mark == ":" && frets.dropFirst().allSatisfy({ "-–—".contains($0) }) else { return false }
        return frets.allSatisfy { $0.isNumber || "-–—|:~/\\()<>*.^hpbrxsvt ".contains($0) }
    }

    /// "B-0-   B-3-": a string, and its frets one by one.
    private static func isFrets(_ words: String) -> Bool {
        let steps = words.split(separator: " ")
        return steps.count > 1 && steps.allSatisfy { step in
            let fret = step.dropFirst()
            return "ABCDEFGHe".contains(step.first ?? " ") && fret.first == "-" && fret.last == "-" && fret.contains(where: \.isNumber) && fret.allSatisfy { $0.isNumber || $0 == "-" }
        }
    }

    /// "A/C# x4222x", "Bdim = x2343x", "E7#5 - 032130 sau 030110": where the
    /// fingers go.
    private static func isFingering(_ words: String) -> Bool {
        let parts = words.split { " \t-–=:,;()".contains($0) }, rest = parts.dropFirst()
        func isGroup(_ part: Substring) -> Bool { part.allSatisfy { $0.isNumber || "xXoO".contains($0) } }
        guard let chord = parts.first, ChordLine.isChord(String(chord)) else { return false }
        return rest.count == 6 && rest.allSatisfy { $0.count == 1 && isGroup($0) }
            || rest.contains { $0.count == 6 && isGroup($0) } && rest.allSatisfy { $0.count == 6 && isGroup($0) || ["sau", "or", "o"].contains($0) }
    }

    /// "CM7 = C-E-G-B": the notes a chord is made of.
    private static func isGrip(_ words: String, _ equals: String.Index) -> Bool {
        let chord = words[..<equals].trimmingCharacters(in: .whitespaces)
        let notes = words[words.index(after: equals)...].split { " -–/,".contains($0) }
        return ChordLine.isChord(chord) && notes.count > 1 && notes.allSatisfy { ["sau", "or", "o"].contains($0) || ChordLine.isChord(String($0)) }
    }

    /// Who wrote it, and whose it is. `goesOn`: a line under one of these.
    /// `isLast`: "Written by God's hand alone?" is sung further up.
    private static func credit(_ line: String, goesOn: Bool, isLast: Bool) -> Remark? {
        // "©" in the letters of another code page.
        let words = line.replacing("Ă‚Â©", with: "©").replacing("Â©", with: "©"), lower = words.lowercased()
        func begins(_ marks: [String]) -> Bool { marks.contains(where: lower.hasPrefix) }
        if isRights(lower) { return .rights(words) }
        if begins(["ccli song", "ccli #", "ccli nr", "ccli:", "ccli licen", "posted by", "word and music", "words and music", "words & music", "music and words", "lyrics and music", "music and lyrics", "music by", "lyrics by", "words by", "secured. used",
                   "muzica și versuri", "muzică și versuri", "muzica si versuri", "versuri și muzic", "versuri si muzic", "links:"])
            || isLast && begins(["written by", "written and composed by", "composed by", "published by"]) { return .author(words) }
        if begins(["http://", "https://", "www."]) || isSigned(words) { return .note(words) }
        // "Autor versuri: …". "Traducere:" with nothing after it stands over the
        // translation.
        if words.count < 80, let colon = lower.firstIndex(of: ":"), lower[colon...].contains(where: \.isLetter) {
            let names = lower[..<colon].split { " /&,".contains($0) }
            if (1...4).contains(names.count), people.contains(String(names[0])), names.allSatisfy({ people.contains(String($0)) || ["și", "si", "and"].contains($0) }) { return .note(words) }
        }
        return goesOn ? .note(words) : nil
    }

    /// "From: name@example.com (Name)", and as a page hides it; "Tabbed by": in
    /// no song, wherever it stands.
    private static func isSigned(_ words: String) -> Bool {
        // "© 2005 Thankyou Music (adm. at www.…)" says more.
        if hasAddress(words) { return !isRights(words.lowercased()) }
        let lower = words.prefix(16).lowercased().drop { "[(*".contains($0) }
        return ["tabbed by", "transcribed by", "charted by", "chords by", "tab by"].contains(where: lower.hasPrefix) || words.count < 90 && words.contains { $0 == "@" || $0 == "[" } && words.split(separator: " ").contains { word in
            word.split(separator: "@").count == 2 && word.contains(".") || word.hasPrefix("[email")
        }
    }

    private static func isRights(_ lower: String) -> Bool {
        ["copyright", "©", "(c) 1", "(c) 2", "(c)1", "(c)2", "all rights reserved", "used by permission", "administered by", "admin. by"].contains(where: lower.hasPrefix)
    }

    /// "https: /www. youtube. com/watch? v=…", as a page's reader broke it up,
    /// "Resursă preluată de pe youtube", and a site alone: "cantaricrestine.ro".
    private static func hasAddress(_ line: String) -> Bool {
        var line = line
        return line.withUTF8(hasAddress)
    }

    private static func hasAddress(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        // With this bit a capital is a small letter, and a dot stays a dot.
        func stands(_ word: StaticString, at place: Int) -> Bool {
            place + word.utf8CodeUnitCount <= bytes.count && (0..<word.utf8CodeUnitCount).allSatisfy { bytes[place + $0] | 0x20 == word.utf8Start[$0] }
        }
        if bytes.count > 6, [".ro", ".com", ".net", ".org"].contains(where: { stands($0, at: bytes.count - $0.utf8CodeUnitCount) }), !bytes.contains(0x20) { return true }
        return bytes.indices.contains { place in
            switch bytes[place] | 0x20 {
            case 0x68: stands("http", at: place)
            case 0x77: stands("www", at: place)
            case 0x79: stands("youtu", at: place)
            // "[email protected]", where the page hides one.
            case 0x65: place > 0 && bytes[place - 1] == 0x5B && stands("email", at: place)
            default: false
            }
        }
    }

    /// "By: Andy Park", as `head` takes it under the title, and where a page
    /// hides the address behind "From:".
    static func maySign(_ line: String) -> Bool {
        let line = line.drop { $0 == " " }, start = line.prefix(4)
        if start == "[ema" || start == "From" { return isSigned(String(line)) }
        return start.count == 4 && start.prefix(2).lowercased() == "by" && (start.dropFirst(2).first == ":" || start.dropFirst(2).first == " " && start.last?.isUppercase == true)
    }

    /// The lines of a part that holds the title and who wrote it, without the
    /// title. nil when something in it may be sung.
    static func head(_ lines: [SongLine], title: String) -> [String]? {
        let words = lines.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, name = SongText.letters(title.replacing(#/\s-\s\d$/#, with: ""))
        guard (1...7).contains(words.count), lines.allSatisfy({ $0.chords.isEmpty && $0.translations.isEmpty }) else { return nil }
        func isTitle(_ line: String) -> Bool { !name.isEmpty && SongText.letters(line.hasPrefix("Title:") ? String(line.dropFirst(6)) : line) == name }
        /// "by Mark Altrogge", "Dennis Jernigan", "(Passion)".
        func isPerson(_ line: String) -> Bool {
            let parts = line.split { " ,&/().".contains($0) }.filter { !["by", "By", "By:", "by:", "and", "și", "de"].contains($0) }
            // "BY VIRGIN BIRTH", "By Your Spirit".
            return (1...9).contains(parts.count) && parts.allSatisfy { $0.first?.isUppercase == true && !["Your", "His", "The", "My", "Thy", "Our", "Grace", "Faith", "God", "Him"].contains($0) } && line.contains(where: \.isLowercase)
        }
        let isSigned = words.contains { credit($0, goesOn: false, isLast: true) != nil || $0.lowercased().hasPrefix("by:") } || isTitle(words[0]) && words.dropFirst().contains { $0.lowercased().hasPrefix("by ") && isPerson($0) }
        guard isSigned, isTitle(words[0]) || words.count == 1, words.dropFirst().allSatisfy({ credit($0, goesOn: false, isLast: true) != nil || isPerson($0) || isTitle($0) || $0.hasPrefix("(") && $0.hasSuffix(")") }) else { return nil }
        return words.filter { !isTitle($0) }
    }

    private static let people: Set<String> = ["traducere", "traducerea", "versuri", "versurile", "muzica", "muzică", "autor", "autori", "autorul", "autorii", "compozitor", "sursa", "aranjament",
                                              "text", "textul", "author", "authors", "lyrics", "words", "music", "composer", "translation"]

    // MARK: What is only played

    /// "Intro", "Instrumental:", "Final Chord", "Pauză x2" on a line by itself.
    private static func played(_ words: String) -> String? {
        guard words.count <= 24 else { return nil }
        let name = words.lowercased().split { " :.()[]*-–—»«".contains($0) || $0.isNumber }.filter { $0 != "x" && $0 != "×" }.joined(separator: " ")
        return isInstrumental(words) || ["final chord", "last chord", "last time"].contains(name) ? words : nil
    }

    private static func isInstrumental(_ words: String) -> Bool {
        let name = words.lowercased().folding(options: .diacriticInsensitive, locale: nil).split { " :.()[]*-–—»«".contains($0) || $0.isNumber }.filter { $0 != "x" && $0 != "×" }
        return name.count == 1 && ["intro", "instr", "instrumental", "intrumental", "interlude", "interludiu", "interludio", "pauza", "outro", "solo", "turnaround", "inter"].contains(name[0])
    }

    /// "Intro: G D A", "Instr. F Fm C": a name, and chords behind it.
    private static func label(of text: String) -> (name: String, chords: String, column: Int)? {
        if let colon = text.prefix(32).firstIndex(of: ":") {
            let name = text[..<colon].trimmingCharacters(in: .whitespaces), rest = String(text[text.index(after: colon)...])
            guard name.filter(\.isLetter).count > 2, !ChordLine.isChord(name), let row = Row(rest, isSolfege: false, isSheet: true), row.isSure,
                  row.chords.count > 1 || isInstrumental(name) else { return nil }
            return (name + ":", rest, name.count + 2)
        }
        let words = text.drop(while: \.isWhitespace), name = words.prefix { !$0.isWhitespace && $0 != "(" }, rest = String(words.dropFirst(name.count))
        guard isInstrumental(String(name)) || name.lowercased() == "[turn]", let row = Row(rest, isSolfege: false, isSheet: true), row.isSure || row.hasBars else { return nil }
        return (String(name), rest, name.count + 1)
    }
}

// MARK: - At first sight

private nonisolated extension ChordSheet {
    /// What a line may be, told by its letters without reading it: of ten
    /// thousand songs, each line is looked at, and nearly all are words.
    struct Look {
        private(set) var mayBeRow = false
        /// A remark, a credit, or a name with chords behind it.
        private(set) var mayBeBeside = false
        var isWorthReading: Bool { mayBeRow || mayBeBeside }

        init() {}

        init(_ line: String) {
            var line = line
            (mayBeRow, mayBeBeside) = line.withUTF8 { (Self.hasOnlyNames($0), Self.hasMark($0) || ChordSheet.hasAddress($0)) }
        }

        /// After its first letter, what the name of a chord goes on with.
        private static let endings: Set<UInt64> = {
            let words = ["", "m", "maj", "min", "mi", "sus", "add", "dim", "aug", "no", "omit", "b", "bm", "bmaj", "bsus", "badd", "bdim", "baug", "madd", "msus", "mmaj",
                         "o", "e", "i", "a", "ol", "om", "em", "im", "am", "olm", "ob", "eb", "ib", "ab", "olb", "obm", "ebm", "ibm", "abm", "olbm",
                         "osus", "esus", "isus", "asus", "olsus", "omaj", "emaj", "imaj", "amaj", "olmaj", "oadd", "eadd", "iadd", "aadd", "oladd"]
            return Set(words.map(code))
        }()
        /// What may stand behind a number: "7sus4", and "x2", "2x", "bis".
        private static let parts: Set<UInt64> = Set(["m", "maj", "min", "sus", "add", "dim", "aug", "no", "omit", "b", "x", "bis", "xx", "xxx", "sau", "or"].map(code))

        private static func code(_ word: String) -> UInt64 { word.utf8.reduce(0) { $0 << 8 | UInt64($1) } }

        /// Every word of it may be a chord.
        private static func hasOnlyNames(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
            var first: UInt8 = 0, rest: UInt64 = 0, hasOne = false, index = 0
            func isName() -> Bool {
                if first == 0 { return true }
                let isPart = parts.contains(rest == 0 ? UInt64(first) : UInt64(first) << UInt64(8 * ((71 - rest.leadingZeroBitCount) / 8)) | rest)
                if isPart && first > 0x68 { return true }
                let small = first | 0x20
                // "rem" and "sol" too.
                guard (0x61...0x68).contains(small) || [0x72, 0x6D, 0x73, 0x6C].contains(small) || first == 0x4E || first == 0x58 else { return isPart }
                hasOne = hasOne || first != 0x4E && first != 0x58
                return isPart || endings.contains(rest)
            }
            while index < bytes.count {
                let byte = bytes[index]
                index += 1
                switch byte {
                case 0x41...0x5A:
                    // "CM7": said as "Cmaj7" is.
                    if byte == 0x4D, first != 0, rest == 0, index == bytes.count || !(0x61...0x7A).contains(bytes[index]) { continue }
                    guard isName() else { return false }
                    (first, rest) = (byte, 0)
                case 0x61...0x7A:
                    if first == 0 { first = byte } else { rest = rest << 8 | UInt64(byte) }
                    guard rest < 1 << 40 else { return false }
                case 0x21, 0x22, 0x3F: return false
                case 0x80...:
                    // A space that does not break, °, ø, ×, δ, and — ‖ ♯ ♭ △ ’.
                    guard index < bytes.count, isName() else { return false }
                    first = 0; rest = 0
                    switch (byte, bytes[index]) {
                    case (0xC2, 0xA0), (0xC2, 0xB0), (0xC3, 0xB8), (0xC3, 0x98), (0xC3, 0x97), (0xCE, 0x94), (0xCE, 0xB4): index += 1
                    case (0xE2, 0x80), (0xE2, 0x99), (0xE2, 0x96): index += 2
                    default: return false
                    }
                default:
                    guard isName() else { return false }
                    first = 0; rest = 0
                    // "G A Bm (only the first time)".
                    if hasOne, byte == 0x28 || byte == 0x5B, let last = bytes.last(where: { $0 != 0x20 }), last == (byte == 0x28 ? 0x29 : 0x5D) { return true }
                }
            }
            return isName() && hasOne
        }

        private static let marks: Set<UInt64> = Set([
            "cap", "(ca", "col", "pos", "key", "gam", "ton", "ori", "cop", "(c)", "all", "use", "adm", "cci", "wor", "mus", "lyr", "muz", "ver", "htt", "www", "tra", "aut", "com", "sur", "ara",
            "aco", "lin", "wri", "pub", "tex", "ope", "ead", "tab", "bar", "cha", "ema", "int", "ins", "pau", "out", "sol", "tur", "fin", "las",
        ].map(code))

        /// It begins as a remark does, or has the signs of one.
        private static func hasMark(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
            var start = 0
            while start < bytes.count, [0x20, 0x09, 0x5B].contains(bytes[start]) || bytes[start] == 0xC2 && start + 1 < bytes.count && bytes[start + 1] == 0xA0 {
                start += bytes[start] == 0xC2 ? 2 : 1
            }
            guard bytes.count - start > 2 else { return false }
            let head = (bytes[start], bytes[start + 1], bytes[start + 2])
            if [0x2D, 0x3D, 0x5F, 0x7E, 0x2A].contains(head.0) || head.0 == 0xC2 && head.1 == 0xA9 || head.0 == 0xE2 && head.1 == 0x80
                || head == (0xC3, 0x82, 0xC2) || head == (0xC4, 0x82, 0xE2) { return true }
            func small(_ byte: UInt8) -> UInt64 { UInt64((0x41...0x5A).contains(byte) ? byte | 0x20 : byte) }
            if marks.contains(small(head.0) << 16 | small(head.1) << 8 | small(head.2)) { return true }
            if head.0 == 0x28, bytes.count - start > 3, marks.contains(small(head.1) << 16 | small(head.2) << 8 | small(bytes[start + 3])) { return true }
            // "Tranziție: G D", "CM7 = C-E-G-B", "G|---0--|".
            var before: UInt8 = 0, dashes = 0
            for index in start..<bytes.count {
                let byte = bytes[index]
                if byte == 0x3D || byte == 0x40 || byte == 0x3A && index - start < 32 && index + 1 < bytes.count { return true }
                if byte == 0x2D, before == 0x2D { dashes += 1; if dashes > 2 { return true } }
                before = byte
            }
            return false
        }
    }
}

// MARK: - A row of chords

private nonisolated extension ChordSheet {
    /// A line of chords and nothing to sing.
    struct Row {
        private(set) var chords: [SongChord] = []
        /// Played by itself: what stands between its chords, and where they are
        /// in that. Empty without bars and beats.
        private(set) var beats = "", inBeats: [SongChord] = []
        private(set) var hasBars: Bool
        /// It can be nothing else. "A" and "Am" are chords where there are more.
        private(set) var isSure = false

        /// One of them as it was written.
        private struct Name {
            var symbol: String, column: Int
            /// "c#" for C#m, which "a" and "e" may be too.
            var isSmall = false
            /// "DG", "G-D": cut out of a word.
            var isCut = false
            var written = ""
        }

        init?(_ line: String, isSolfege: Bool, isSheet: Bool) {
            // "B:" is who sings.
            let bare = line.drop(while: \.isWhitespace).prefix(3)
            if bare.dropFirst().first == ":", bare.dropFirst(2).allSatisfy(\.isWhitespace), line.trimmingCharacters(in: .whitespaces).count == 2 { return nil }
            if let row = Row(all: line, isSolfege: isSolfege, isSheet: isSheet) { self = row; return }
            // "G A Bm (only the first time)": said to the players.
            let end = line.reversed().drop { $0.isWhitespace }
            guard let last = end.first, let opening: Character = last == ")" ? "(" : last == "]" ? "[" : nil, let cut = line.lastIndex(of: opening),
                  let row = Row(all: String(line[..<cut]), isSolfege: isSolfege, isSheet: isSheet), row.isSure else { return nil }
            self = row
            let remark = SongChord(sym: line[cut...].trimmingCharacters(in: .whitespaces), pos: line.distance(from: line.startIndex, to: cut))
            chords.append(remark)
            if !beats.isEmpty { inBeats.append(SongChord(sym: remark.sym, pos: beats.count)) }
        }

        private init?(all written: String, isSolfege: Bool, isSheet: Bool) {
            // "(Am-C)×2".
            let line = written.contains(")") ? written.replacing(")×", with: ") ×").replacing(")x", with: ") x") : written
            hasBars = line.contains("|") || line.contains("‖")
            var names: [Name] = [], others: [(text: String, column: Int)] = [], repeats: [SongChord] = []
            for piece in line.split(whereSeparator: { $0.isWhitespace || "|‖,;".contains($0) }) {
                func column() -> Int { line.distance(from: line.startIndex, to: piece.startIndex) }
                if ChordLine.isRepeat(piece) { repeats.append(SongChord(sym: String(piece), pos: column())); continue }
                if ChordLine.isBetween(piece) { if piece.contains(where: { "/\\%".contains($0) }) { hasBars = true }; continue }
                if let found = Self.names(in: piece, after: names.last?.symbol, isSolfege: isSolfege) {
                    let start = column()
                    if piece.hasSuffix("//") { hasBars = true }
                    names += found.map { var name = $0; name.column += start; return name }
                } else if names.count > 0, piece.count < 7, piece.contains(where: { $0.isNumber || $0 == "+" }), piece.allSatisfy({ $0.isNumber || "+#b°ø-()/susadmj".contains($0) }) {
                    // "A 7+ 6": the rest of the chord before it.
                    others.append((String(piece), column()))
                } else { return nil }
            }
            guard Self.areChords(names, isSheet: isSheet, isSure: &isSure) else { return nil }
            // "| C / / / |" can be nothing else.
            if line.contains("|"), line.contains("/"), names.contains(where: { !$0.isSmall }) { isSure = true }
            chords = (names.map { SongChord(sym: $0.symbol, pos: $0.column) } + others.map { SongChord(sym: $0.text, pos: $0.column) }).sorted { $0.pos < $1.pos }
            if hasBars { (beats, inBeats) = Self.between(chords, in: line, names: names) } else { chords += repeats; chords.sort { $0.pos < $1.pos } }
        }

        func named(_ name: String, at column: Int) -> Row {
            var row = self
            row.chords = [SongChord(sym: name, pos: 0)] + chords.map { SongChord(sym: $0.sym, pos: $0.pos + column) }
            if !beats.isEmpty { row.inBeats = [SongChord(sym: name, pos: 0)] + inBeats }
            return row
        }

        private static func areChords(_ names: [Name], isSheet: Bool, isSure: inout Bool) -> Bool {
            guard !names.isEmpty else { return false }
            let said = names.filter { !ChordLine.isAmen($0.written) }, large = said.filter { !$0.isSmall }
            func says(_ name: Name) -> Bool { name.symbol.count > 1 && name.symbol != "Am" && (!name.isSmall || name.written.count > 1 && name.written != "am" && !ChordSheet.smallSteps.contains(name.written)) }
            // "Amin, amin": but "Dm Amin" is played.
            guard !said.isEmpty, said.count == names.count || said.count > 1 || said.contains(where: says) else { return false }
            let letters = Set(said.map { $0.written.lowercased() })
            if said.contains(where: \.isSmall), !said.contains(where: says) {
                // "a a a", "la": what is sung without words. "A e", "d" are
                // chords only where the song has others.
                if large.isEmpty { return isSheet && (letters.count > 1 || said.count == 1 && letters.isDisjoint(with: ["do", "mi", "la", "si"])) }
                guard letters.count > 1 else { return false }
                isSure = !letters.isSubset(of: ["a", "e", "am"]) && Set(large.map(\.symbol)).count > 1
                return isSure || isSheet
            }
            // "D.C.", "DAD": letters that stand together say nothing alone.
            if said.contains(where: \.isCut), !said.contains(where: says), said.allSatisfy(\.isCut) { return false }
            let plain = large.compactMap { $0.written.count == 1 ? $0.written.unicodeScalars.first?.value : nil }
            let run = plain.count == said.count && zip(plain, plain.dropFirst()).allSatisfy { $1 == $0 + 1 }
            // The alphabet.
            if run, plain.count > 4 { return false }
            isSure = said.contains(where: says) || Set(large.map(\.symbol)).count > 1 && !(run && plain.count > 2 && plain[0] == 65)
            return isSure || isSheet
        }

        /// The chords in a word: mostly one, "(Em7)", "D///" and "f#" too.
        private static func names(in piece: Substring, after chord: String?, isSolfege: Bool) -> [Name]? {
            var token = piece, column = 0
            if ["N.C.", "N.C", "NC"].contains(token.trimmingCharacters(in: CharacterSet(charactersIn: "()[]"))) { return [Name(symbol: "N.C.", column: 0, written: "N.C.")] }
            func closes() -> Bool { token.count { ")]}".contains($0) } > token.count { "([{".contains($0) } }
            while let first = token.first, "([{".contains(first) { token.removeFirst(); column += 1 }
            while let last = token.last, "/\\*.'’`:".contains(last) || ")]}".contains(last) && closes() { token.removeLast() }
            if token.first == "/" { token = Substring(ChordLine.underChord(String(token), after: chord)) }
            guard !token.isEmpty, token.count < 60, token != "D.C", token != "A.D", token != "B.C" else { return nil }
            if let one = name(String(token), isSolfege: isSolfege) { return [Name(symbol: one.symbol, column: column, isSmall: one.isSmall, written: String(token))] }
            // "C#(A#)", "G-D-Em", "C///G": more than one.
            var parts: [(text: Substring, column: Int)] = []
            for part in token.split(whereSeparator: { "()-–—/\\._[]".contains($0) }) { parts.append((part, token.distance(from: token.startIndex, to: part.startIndex))) }
            let isJoined = parts.count > 1
            // "DG", "EE/A".
            if !isJoined { parts = glued(token) }
            // "NAME", "BEAM": written in capitals, a word is made of them too.
            guard parts.count > 1, isJoined || parts.count == 2 && token.count == 2 || token.contains(where: { $0.isLowercase || $0.isNumber || "#♯♭/".contains($0) }) else { return nil }
            var out: [Name] = []
            for part in parts {
                guard let one = name(String(part.text), isSolfege: isSolfege) else { return nil }
                out.append(Name(symbol: one.symbol, column: column + part.column, isSmall: one.isSmall, isCut: true, written: String(part.text)))
            }
            return out
        }

        /// Cut before each large letter that is no bass.
        private static func glued(_ token: Substring) -> [(text: Substring, column: Int)] {
            var starts: [Substring.Index] = [], before: Character = "/"
            for index in token.indices {
                if ("A"..."H").contains(token[index]), index == token.startIndex || before != "/" { starts.append(index) }
                before = token[index]
            }
            guard starts.first == token.startIndex else { return [] }
            return starts.enumerated().map { place, start in
                (token[start..<(place + 1 < starts.count ? starts[place + 1] : token.endIndex)], token.distance(from: token.startIndex, to: start))
            }
        }

        private static func name(_ token: String, isSolfege: Bool) -> (symbol: String, isSmall: Bool)? {
            if ChordLine.isChord(token) { return (token, false) }
            if isSolfege, let letter = ChordSheet.letter(token) { return (letter, false) }
            if isSolfege, let letter = ChordSheet.smallLetter(token) { return (letter, true) }
            guard let first = token.first, ("a"..."h").contains(first) else { return nil }
            var rest = token.dropFirst(), sign = ""
            if let mark = rest.first, "#♯♭b".contains(mark) { sign = String(mark); rest = rest.dropFirst() }
            let symbol = first.uppercased() + sign + (rest.hasPrefix("m") && !rest.hasPrefix("maj") ? "" : "m") + rest
            return ChordLine.isChord(symbol) ? (symbol, true) : nil
        }

        /// "| G / / / | D": "|  / / / | " and where G and D are in it.
        private static func between(_ chords: [SongChord], in line: String, names: [Name]) -> (String, [SongChord]) {
            let characters = Array(line)
            var text = "", placed: [SongChord] = [], index = 0, next = 0
            while index < characters.count {
                if next < chords.count, chords[next].pos <= index {
                    placed.append(SongChord(sym: chords[next].sym, pos: text.count))
                    // Past the name as it was written, to the next beat.
                    while index < characters.count, !characters[index].isWhitespace, !"|‖,;".contains(characters[index]) {
                        if "/\\".contains(characters[index]), characters[index...].prefix(while: { !$0.isWhitespace && $0 != "|" }).allSatisfy({ "/\\".contains($0) }) { break }
                        index += 1
                    }
                    next += 1
                    while next < chords.count, chords[next].pos < index { placed.append(SongChord(sym: chords[next].sym, pos: text.count)); next += 1 }
                    continue
                }
                let character = characters[index]
                if !(character.isWhitespace && (text.isEmpty || text.last == " ")) { text.append(character.isWhitespace ? " " : character) }
                index += 1
            }
            while text.last == " " { text.removeLast() }
            return (text, placed.map { SongChord(sym: $0.sym, pos: min($0.pos, text.count)) })
        }
    }

    private static let steps: [(String, Character)] = [("Sol", "G"), ("Do", "C"), ("Re", "D"), ("Mi", "E"), ("Fa", "F"), ("La", "A"), ("Si", "B")]

    /// "Lam" for Am, "Sib/Re" for Bb/D.
    static func letter(_ token: String) -> String? {
        let halves = token.split(separator: "/", omittingEmptySubsequences: false).map { half -> String? in
            steps.first { half.hasPrefix($0.0) }.map { String($0.1) + half.dropFirst($0.0.count) }
        }
        guard halves.allSatisfy({ $0 != nil }) else { return nil }
        let symbol = halves.compactMap { $0 }.joined(separator: "/")
        return ChordLine.isChord(symbol) ? symbol : nil
    }

    static let smallSteps: Set<String> = Set(steps.map { $0.0.lowercased() })

    /// "rem", "la", "fa#m7": a minor one, as "a" is.
    static func smallLetter(_ token: String) -> String? {
        let halves = token.split(separator: "/", omittingEmptySubsequences: false)
        guard let head = halves.first, let step = steps.first(where: { head.hasPrefix($0.0.lowercased()) }) else { return nil }
        var rest = head.dropFirst(step.0.count), symbol = String(step.1)
        if let sign = rest.first, "#♯♭b".contains(sign) { symbol.append(sign); rest = rest.dropFirst() }
        symbol += (rest.hasPrefix("m") && !rest.hasPrefix("maj") ? "" : "m") + rest
        for bass in halves.dropFirst() {
            guard let letter = letter(bass.prefix(1).uppercased() + bass.dropFirst()) else { return nil }
            symbol += "/" + letter
        }
        return ChordLine.isChord(symbol) ? symbol : nil
    }

    /// A line of them that can be nothing else: "La" and "Mi" are words, and
    /// "Do Re Mi Fa" is what children sing.
    static func isSolfege(_ line: String) -> Bool {
        guard let first = line.first(where: { !$0.isWhitespace && $0 != "(" && $0 != "|" }), "DRMFSL".contains(first) else { return false }
        var roots: [Character] = [], isPlain = true
        for token in line.split(whereSeparator: { $0.isWhitespace || "|,()-/\\".contains($0) }) {
            guard let letter = letter(String(token)), let root = letter.first else { return false }
            roots.append(root)
            if letter.count > 1 { isPlain = false }
        }
        let scale = Array("CDEFGABC")
        let isScale = roots.count > 3 && zip(roots, roots.dropFirst()).allSatisfy { a, b in scale.firstIndex(of: a).map { scale[$0 + 1] == b } ?? false }
        return !isPlain || Set(roots).count > 1 && !isScale
    }
}
