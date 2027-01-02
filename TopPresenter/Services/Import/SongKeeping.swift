//
//  SongKeeping.swift
//  TopPresenter
//
//  What stays of a song when a file is written over it ("Replace").
//
//  Every field was written, the empty ones too: a corrected text without
//  chords took the chords, the key and the capo of 632 arrangements in one
//  import, and a file without an author the author. What a file does not say is
//  no correction.
//

import Foundation

nonisolated extension SongRecord {
    /// What a song and its arrangements both can say.
    private static var shared: [(song: WritableKeyPath<SongRecord, String>, version: WritableKeyPath<Version, String>)] {
        [(\.author, \.author), (\.copyright, \.copyright), (\.ccliNumber, \.ccliNumber), (\.key, \.key), (\.tempo, \.tempo), (\.language, \.language), (\.style, \.style),
         (\.authorWords, \.authorWords), (\.authorMusic, \.authorMusic), (\.authorTranslation, \.authorTranslation), (\.notes, \.notes)]
    }

    /// The facts of a song as they are shown: its original speaks first.
    func told(by original: Version) -> SongRecord {
        var out = self
        for fact in Self.shared where !original[keyPath: fact.version].isEmpty { out[keyPath: fact.song] = original[keyPath: fact.version] }
        if !original.titles.isEmpty { out.titles = original.titles }
        if !original.themes.isEmpty { out.themes = original.themes }
        return out
    }

    /// Written over `old`. `chorded`: the original keeps the chords it had.
    func keeping(_ old: SongRecord, chorded: Bool) -> SongRecord {
        var new = self
        for field in Self.shared.map(\.song) + [\.songNumber] where new[keyPath: field].isEmpty { new[keyPath: field] = old[keyPath: field] }
        if chorded, !old.key.isEmpty { new.key = old.key }
        if new.titles.isEmpty { new.titles = old.titles }
        if new.mediaJSON == "[]" { new.mediaJSON = old.mediaJSON }
        if new.extensionsJSON == "{}" { new.extensionsJSON = old.extensionsJSON }
        // The folder of the file is a theme and a tag, and says nothing of the
        // song: eight themes went for it. Nor does another book it stands in,
        // which `SongPlace.keep` has put there. Its own book is none of them.
        if new.themes.allSatisfy({ $0 == folder || SongPlace.isNamed(by: $0) }) {
            let own = SongPlace.name(songbook?.name ?? "", songbookNumber), had = old.themes.filter { $0 != own }
            new.themes = had + new.themes.filter { !had.contains($0) }
        }
        func list(_ tags: String) -> [String] { tags.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        if list(new.tags).allSatisfy({ $0 == folder }) {
            let tags = list(old.tags)
            new.tags = (tags + list(new.tags).filter { !tags.contains($0) }).joined(separator: ", ")
        }
        return new
    }

    /// The arrangement at `index`, written over `old`. `song`: what the song
    /// said so far, for the one that is its original. What is said there stays
    /// with the song and not with the arrangement: the book that was there
    /// before hid the one the file corrects.
    func version(at index: Int, over old: Version, of song: SongRecord? = nil) -> Version {
        var new = versions[index].keeping(old, isOriginal: song != nil)
        if song != nil, (songbook?.name ?? "").isEmpty, songbookNumber.isEmpty { new.keepBook(of: old) }
        // They are written in this key, whatever the file says.
        if versions[index].chordCount == 0, new.chordCount > 0 {
            let key = old.key.isEmpty ? song?.key ?? "" : old.key
            if !key.isEmpty { new.key = key }
        }
        return new
    }
}

nonisolated extension SongRecord.Version {
    /// Written over `old`. Its name and its title are not looked at: the one is
    /// the library's, and the other goes with the title of the song.
    fileprivate func keeping(_ old: Self, isOriginal: Bool) -> Self {
        var new = self
        func keep(_ fields: [WritableKeyPath<Self, String>]) {
            for field in fields where new[keyPath: field].isEmpty { new[keyPath: field] = old[keyPath: field] }
        }
        keep([\.timeSignature, \.source, \.repeatStyle])
        if !isOriginal {
            keep([\.author, \.language, \.key, \.tempo, \.copyright, \.ccliNumber, \.authorWords, \.authorMusic, \.authorTranslation, \.style, \.notes])
            new.keepBook(of: old)
            if titles.isEmpty { new.titles = old.titles }
            if themes.isEmpty { new.themes = old.themes }
            // Without it they are there and nobody sees them.
            new.overridesMetadata = overridesMetadata || old.overridesMetadata
        }
        guard chordCount == 0 else { return new }
        if capo == 0 { new.capo = old.capo }
        return old.chordCount > 0 ? new.withChords(of: old) : new
    }

    /// The number of one book is none in another.
    fileprivate mutating func keepBook(of old: Self) {
        if songbookName.isEmpty, songbookNumber.isEmpty { (songbookName, songbookNumber) = (old.songbookName, old.songbookNumber) }
    }

    /// With the chords of `old`, whose words are mostly the same ones. A line
    /// with the words of one there has the chords of that one. In a line that
    /// was corrected a chord goes by the nearest word that stayed; one that is
    /// another text gets none. A line of chords alone stays beside the line it
    /// stood beside, and a part of chords alone before the part it stood before,
    /// in the play order too.
    func withChords(of old: Self) -> Self {
        struct Line { var line: SongLine, key: String, before: [SongLine] = [], after: [SongLine] = [] }
        var sections = sections, source: [Line] = [], alone: [(part: SongRecord.Section, next: Int)] = [], sung: [String: Range<Int>] = [:]
        for part in old.sections {
            let start = source.count
            var waiting: [SongLine] = []
            for line in part.lines {
                let key = SongText.key(line.text)
                if !key.isEmpty {
                    source.append(Line(line: line, key: key, before: waiting))
                    waiting = []
                } else if !line.chords.isEmpty {
                    if source.count > start { source[source.count - 1].after.append(line) } else { waiting.append(line) }
                }
            }
            if source.count > start { sung[part.key] = start..<source.count } else if !waiting.isEmpty { alone.append((part, start)) }
        }
        let places = sections.indices.flatMap { part in sections[part].lines.indices.map { (part: part, line: $0) } }.filter { !SongText.key(sections[$0.part].lines[$0.line].text).isEmpty }
        let keys = places.map { SongText.key(sections[$0.part].lines[$0.line].text) }

        // The line there that each one is: its own first, and for a chorus that
        // is written once more the one that has been given already.
        var origin = [Int?](repeating: nil, count: keys.count), free = Dictionary(grouping: source.indices) { source[$0].key }
        let all = free
        for index in keys.indices { if let place = free[keys[index]]?.first { origin[index] = place; free[keys[index]]?.removeFirst() } }
        let given = Set(origin.compactMap { $0 })
        for index in keys.indices where origin[index] == nil { origin[index] = all[keys[index]]?.first }

        var chorded: [(before: [SongLine], line: SongLine, after: [SongLine])] = places.map { ([], sections[$0.part].lines[$0.line], []) }
        /// The part that has a line of there now.
        var home: [Int: Int] = [:]
        /// What stood beside it comes along.
        func put(_ place: Int, at new: (first: Int, last: Int)) {
            chorded[new.first].before += source[place].before
            chorded[new.last].after += source[place].after
            home[place] = min(home[place] ?? .max, places[new.first].part)
        }
        func put(_ place: Int, on index: Int) {
            if let line = SongLineEditing.moving([source[place].line], to: [chorded[index].line])?.lines.first { chorded[index].line = line }
            put(place, at: (index, index))
        }
        for (index, place) in origin.enumerated() {
            guard let place else { continue }
            chorded[index].line = SongLineEditing.puttingChords(of: [source[place].line], on: [chorded[index].line]).first ?? chorded[index].line
            put(place, at: (index, index))
        }
        // Between two lines that are the same: what was corrected there.
        var index = 0
        while index < keys.count {
            guard origin[index] == nil else { index += 1; continue }
            let start = index
            while index < keys.count, origin[index] == nil { index += 1 }
            let from = start == 0 ? 0 : origin[start - 1]! + 1, to = index == keys.count ? source.count : origin[index]!
            let gap = from < to ? (from..<to).filter { !given.contains($0) } : []
            if !gap.isEmpty, let moved = SongLineEditing.moving(gap.map { source[$0].line }, to: (start..<index).map { chorded[$0].line }) {
                for (offset, line) in moved.lines.enumerated() { chorded[start + offset].line = line }
                for (place, new) in zip(gap, moved.homes) { if let new { put(place, at: (start + new.first, start + new.last)) } }
                continue
            }
            // More is there than here, or less: line by line. A chorus that was
            // written out again hid the one line of it that was corrected.
            let pairs = Self.pairs(gap.map { source[$0].line }, (start..<index).map { chorded[$0].line })
            for new in start..<index {
                if let old = pairs[new - start] { put(gap[old], on: new); continue }
                let near = source.indices.map { (place: $0, likeness: SongLineEditing.likeness(source[$0].line, chorded[new].line)) }.max { $0.likeness < $1.likeness }
                if let near, near.likeness >= 0.75 { put(near.place, on: new) }
            }
        }
        for (index, place) in places.enumerated().reversed() {
            sections[place.part].lines.replaceSubrange(place.line...place.line, with: chorded[index].before + [chorded[index].line] + chorded[index].after)
        }

        // The parts of chords alone, from the last place to the first.
        var out = self, names: [String: String] = [:]
        let end = sections.count, spots = alone.map { item in (item.next..<source.count).lazy.compactMap { home[$0] }.first ?? end }
        for (part, _) in alone {
            var name = part.key, number = 2
            while sections.contains(where: { $0.key == name }) || names.values.contains(name) { name = "\(part.key)-\(number)"; number += 1 }
            names[part.key] = name
        }
        let parts = sections.map(\.key)
        for index in alone.indices.sorted(by: { (spots[$0], $0) > (spots[$1], $1) }) {
            var part = alone[index].part
            part.key = names[part.key] ?? part.key
            sections.insert(part, at: spots[index])
        }
        out.sections = sections
        guard !arrangement.isEmpty else { return out }
        /// The nth time that this part is sung, in the order as it is so far.
        func place(of key: String, time: Int) -> Int? { out.arrangement.indices.filter { out.arrangement[$0] == key }.dropFirst(time).first }
        for (index, item) in alone.enumerated() {
            guard let name = names[item.part.key] else { continue }
            for spot in old.arrangement.indices where old.arrangement[spot] == item.part.key {
                guard let next = old.arrangement.indices.first(where: { $0 > spot && sung[old.arrangement[$0]] != nil }) else { out.arrangement.append(name); continue }
                let key = old.arrangement[next], time = old.arrangement[..<next].filter { $0 == key }.count
                if let part = sung[key]?.lazy.compactMap({ home[$0] }).first, let at = place(of: parts[part], time: time) { out.arrangement.insert(name, at: at) }
            }
            if old.arrangement.isEmpty || old.arrangement.contains(item.part.key), !out.arrangement.contains(name) {
                out.arrangement.insert(name, at: spots[index] < end ? place(of: parts[spots[index]], time: 0) ?? out.arrangement.count : out.arrangement.count)
            }
        }
        return out
    }

    /// For each of `new` the line of `old` that it is, in order, so that the
    /// most of them stays.
    private static func pairs(_ old: [SongLine], _ new: [SongLine]) -> [Int?] {
        var found = [Int?](repeating: nil, count: new.count)
        guard !old.isEmpty else { return found }
        let like = new.map { line in old.map { SongLineEditing.likeness($0, line) } }
        var best = Array(repeating: Array(repeating: 0.0, count: old.count + 1), count: new.count + 1)
        for n in new.indices.reversed() {
            for o in old.indices.reversed() {
                best[n][o] = max(best[n + 1][o], best[n][o + 1], like[n][o] > 0 ? like[n][o] + best[n + 1][o + 1] : 0)
            }
        }
        var n = 0, o = 0
        while n < new.count, o < old.count {
            if like[n][o] > 0, best[n][o] == like[n][o] + best[n + 1][o + 1] { found[n] = o; n += 1; o += 1 } else if best[n][o] == best[n + 1][o] { n += 1 } else { o += 1 }
        }
        return found
    }
}
