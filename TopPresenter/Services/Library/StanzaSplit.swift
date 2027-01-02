//
//  StanzaSplit.swift
//  TopPresenter
//
//  Earlier versions put all the stanzas of many PowerPoint songs into one part:
//  "1. …", "2. …" below each other. It was cut into slides that began in one
//  stanza and ended in the next, and no stanza could be chosen. Today's readers
//  separate them; this does it for the songs that are in the library.
//

import Foundation

nonisolated enum StanzaSplit {
    /// The parts a song is made of that stands in one. nil when its numbers do
    /// not go 1, 2, 3 without a gap: then they may be anything.
    static func read(_ lines: [SongLine]) -> SongOutline? {
        var units = [SongOutline.Unit(lines: [])], last = 0
        for line in lines {
            guard let heading = SongHeading(line.text), heading.kind != nil || heading.number != nil else { units[units.count - 1].lines.append(line); continue }
            var unit = SongOutline.Unit(lines: [])
            if let kind = heading.kind {
                (unit.kind, unit.number, unit.part, unit.repeats) = (kind, heading.number, heading.part, heading.repeats)
            } else if let number = heading.number {
                // The first stanza is left without its number now and then.
                if last == 0, number == 2, !units[0].lines.isEmpty { units[0].number = 1; last = 1 }
                guard number == last + 1 else { return nil }
                unit.number = number
                last = number
            }
            if !heading.rest.isEmpty {
                let cut = line.text.count - heading.rest.count
                var first = line
                first.text = heading.rest
                for index in first.chords.indices { first.chords[index].pos = max(first.chords[index].pos - cut, 0) }
                unit.lines = [first]
            }
            units.append(unit)
        }
        guard last > 1 else { return nil }
        // Above the first stanza stands the chorus, and only that.
        if units[0].lines.isEmpty { units.removeFirst() } else if units[0].number == nil {
            guard !units.contains(where: { $0.kind != nil }) else { return nil }
            units[0].kind = .chorus
        }
        units = withoutCommonEnd(units)
        for (index, sung) in SongRepeats.read(units.map(\.lines), counts: units.map(\.repeats)).enumerated() {
            units[index].lines = sung.lines
            units[index].repeats = max(units[index].repeats, sung.times)
        }
        var outline = SongOutline(units)
        outline.returnToChorus()
        return outline.sections.count > 1 ? outline : nil
    }

    /// Lines that end every stanza are the chorus, written out each time.
    private static func withoutCommonEnd(_ units: [SongOutline.Unit]) -> [SongOutline.Unit] {
        let stanzas = units.filter { $0.kind == nil }, others = units.filter { $0.kind != nil }
        guard stanzas.count > 1, let shortest = stanzas.map(\.lines.count).min() else { return units }
        func words(_ line: SongLine) -> String { SongText.key(line.text) }
        var count = 0
        while count < shortest - 2, Set(stanzas.map { words($0.lines[$0.lines.count - 1 - count]) }).count == 1 { count += 1 }
        // Two lines are how a stanza rhymes, or its last words said again.
        guard count > 2, let end = stanzas.first?.lines.suffix(count) else { return units }
        // Cut inside "/: … :/", both halves would keep one mark.
        let text = end.map(\.text).joined(separator: "\n")
        guard text.matches(of: /[\/|]\s?:/).count == text.matches(of: /:\s?[\/|]/).count else { return units }
        // A chorus of other words is there already.
        let key = SongText.key(end.map(\.text).joined(separator: " "))
        guard others.allSatisfy({ $0.kind != .chorus || $0.lines.isEmpty || $0.words == key }) else { return units }
        return units.flatMap { unit -> [SongOutline.Unit] in
            guard unit.kind == nil else { return [unit] }
            var stanza = unit
            stanza.lines.removeLast(count)
            return [stanza, SongOutline.Unit(kind: .chorus, lines: Array(unit.lines.suffix(count)))]
        }
    }
}
