//
//  SongPart.swift
//  TopPresenter
//
//  The parts of a song as the row above its slides names them, with the key
//  that makes each one the next slide.
//

import SwiftUI

struct SongPart: Identifiable, Hashable {
    /// Of the section.
    let id: String
    let name: String
    let kind: SongSectionKind
    /// "2" for the second verse, "C" for every chorus; empty: it has none.
    let key: String

    /// "V2", "C", "B": where the names of all of them have no room.
    var short: String {
        guard let first = name.first, !first.isNumber else { return String(name.prefix(3)) }
        return first.uppercased() + name.filter(\.isNumber)
    }
}

extension SongSlide {
    /// "Verse 2" for whoever operates. The label is made for the room, where a
    /// verse is "2/4".
    var partName: String {
        guard SongSectionKind.classify(type) == .verse, let slash = label.firstIndex(of: "/"), let number = Int(label[..<slash]) else { return label }
        return "\(SongSectionKind.verse.localizedName) \(number)"
    }
}

extension [SongPart] {
    /// "Verse 1–4 · Chorus · Bridge": the kinds in the order they are first sung
    /// in, with their numbers.
    var summary: String {
        var seen: Set<SongSectionKind> = []
        return compactMap { part -> String? in
            guard part.kind != .other else { return part.name }
            guard seen.insert(part.kind).inserted else { return nil }
            let count = filter { $0.kind == part.kind }.count
            return count == 1 ? part.name : "\(part.kind.localizedName) 1–\(count)"
        }.joined(separator: " · ")
    }
}

extension [SongSlide] {
    /// Every part once, in the order they are first sung in.
    var parts: [SongPart] {
        var seen: Set<String> = [], verses = 0, parts: [SongPart] = []
        for slide in self where seen.insert(slide.sectionKey).inserted {
            let kind = SongSectionKind.classify(slide.type)
            var key = ""
            switch kind {
            case .verse:
                verses += 1
                if verses < 10 { key = "\(verses)" }
            case .chorus: key = "C"
            case .bridge: key = "G"
            case .prechorus: key = "P"
            default: break
            }
            parts.append(SongPart(id: slide.sectionKey, name: slide.partName, kind: kind, key: key))
        }
        return parts
    }

    /// Where a part is sung next after a slide; from the start when it does
    /// not come any more.
    func next(after place: Int?, where isWanted: (SongSlide) -> Bool) -> Int? {
        let starts = indices.filter { isWanted(self[$0]) && self[$0].place.lineInPart == 0 }
        return starts.first { $0 > place ?? -1 } ?? starts.first
    }

    /// Of the key that was pressed. One letter goes through all choruses.
    func next(forKey key: String, after place: Int?) -> Int? {
        let key = key.uppercased()
        guard let part = parts.first(where: { $0.key == key }) else { return nil }
        return Int(key) == nil ? next(after: place) { SongSectionKind.classify($0.type) == part.kind } : next(after: place) { $0.sectionKey == part.id }
    }
}
