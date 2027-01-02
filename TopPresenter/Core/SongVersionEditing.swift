//
//  SongVersionEditing.swift
//  TopPresenter
//
//  Adding, moving and removing the sections of an arrangement. The editor and
//  the slide strip each did the last one themselves.
//

import Foundation
import SwiftData

extension SongVersion {
    /// The name of an arrangement nobody named.
    nonisolated static func defaultName(_ number: Int) -> String {
        String(localized: "Versiunea \(number)", comment: "Name of an arrangement without one")
    }

    /// What the operator reads in a list of arrangements. Imports store
    /// "Original" and "Versiunea 1", in Romanian whatever the app's language, and
    /// each file counts from one: in a song put together from three of them two
    /// had the same name. Its place in the song is the number that is shown.
    var shownName: String {
        if name.isEmpty || name == "Original" {
            let isOriginal = song?.activeVersion?.id == id
            return isOriginal ? String(localized: "Original", comment: "Version") : Self.defaultName(order + 1)
        }
        return isNamed ? name : Self.defaultName(order + 1)
    }

    /// What is stored for one without a name: the form `shownName` reads, whatever
    /// the app's language. No other has it, since a service finds its arrangement
    /// by it in another library.
    static func storedName(at place: Int, beside others: [SongVersion]) -> String {
        let names = Set(others.map(\.name))
        let number = (place + 1...place + 1 + names.count).first { !names.contains("Versiunea \($0)") } ?? place + 1
        return "Versiunea \(number)"
    }

    /// Somebody gave it its name.
    var isNamed: Bool { Self.isGiven(name) }

    static func isGiven(_ name: String) -> Bool { !name.isEmpty && name != "Original" && name.wholeMatch(of: /Versiunea \d+/) == nil }

    /// In a menu of arrangements, with the key it is in.
    var listName: String {
        let key = song?.shown(\.key, \.key, in: self) ?? ""
        return key.isEmpty ? shownName : "\(shownName) (\(key))"
    }

    private func freeKey(_ base: String) -> String {
        SongArrangementEditing.uniqueKey(base, taken: Set(sections.map(\.sectionKey)))
    }

    /// A new section at the end, numbered among its own kind: the first chorus
    /// of a song with three verses was called "Refren 4".
    @discardableResult
    func addSection(_ kind: SongSectionKind) -> SongSection {
        let number = sections.count { SongSectionKind.classify($0.type) == kind } + 1
        let key = freeKey("\(kind.rawValue.prefix(1))\(kind == .verse || number > 1 ? "\(number)" : "")")
        let section = SongSection(sectionKey: key, type: kind.rawValue, label: Self.label(kind, number),
                                  order: (sections.map(\.order).max() ?? -1) + 1, lines: [SongLine(text: "")])
        // Not `section.version = self`: whoever reads the list is not told of it.
        sections.append(section)
        // A version with an arrangement plays THAT, not its sections in order,
        // so a section missing from it never reached a slide.
        arrangement = SongArrangementEditing.appending(key, to: arrangement)
        return section
    }

    private static func label(_ kind: SongSectionKind, _ number: Int) -> String {
        kind == .verse || number > 1 ? "\(kind.localizedName) \(number)" : kind.localizedName
    }

    /// Another kind takes a label that was only the name of the old one along.
    func setKind(_ kind: SongSectionKind, of section: SongSection) {
        let old = SongSectionKind.classify(section.type)
        guard kind != old else { return }
        section.type = kind.rawValue
        if section.label.isEmpty || SongSectionKind.classify(section.label) == old {
            section.label = Self.label(kind, sections.count { $0.id != section.id && SongSectionKind.classify($0.type) == kind } + 1)
        }
    }

    // MARK: The order they are sung in

    /// The keys in the order they are sung: the sections as listed, unless the
    /// arrangement says otherwise.
    var playOrder: [String] {
        get { arrangement.isEmpty ? sortedSections.map(\.sectionKey) : arrangement }
        set { arrangement = newValue == sortedSections.map(\.sectionKey) ? [] : newValue }
    }

    /// A copy right after the original.
    @discardableResult
    func duplicate(_ section: SongSection) -> SongSection {
        for later in sections where later.order > section.order { later.order += 1 }
        let copy = SongSection(sectionKey: freeKey("\(section.sectionKey)2"), type: section.type, label: section.label,
                               order: section.order + 1, repeatCount: section.repeatCount, lines: section.lines)
        sections.append(copy)
        arrangement = SongArrangementEditing.inserting(copy.sectionKey, after: section.sectionKey, in: arrangement)
        return copy
    }

    /// Out of the relationship first, so that the lists refresh and a save
    /// flattens what is left; then the row itself.
    func remove(_ section: SongSection, in context: ModelContext) {
        let key = section.sectionKey
        sections.removeAll { $0.id == section.id }
        context.delete(section)
        for (index, left) in sortedSections.enumerated() { left.order = index }
        // Another section still answering to the same key keeps its plays.
        if !sections.contains(where: { $0.sectionKey == key }) {
            arrangement = SongArrangementEditing.removing(key, from: arrangement)
        }
    }

    /// Puts a section in the place of `target`, before it when it comes from
    /// below and after it when it comes from above.
    func move(_ section: SongSection, to target: SongSection) {
        var ordered = sortedSections
        let before = ordered.map(\.sectionKey)
        guard let from = ordered.firstIndex(where: { $0.id == section.id }), let to = ordered.firstIndex(where: { $0.id == target.id }), from != to else { return }
        ordered.insert(ordered.remove(at: from), at: to)
        for (index, section) in ordered.enumerated() { section.order = index }
        arrangement = SongArrangementEditing.reordered(arrangement, from: before, to: ordered.map(\.sectionKey))
    }
}
