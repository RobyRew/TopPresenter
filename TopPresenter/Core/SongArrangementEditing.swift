//
//  SongArrangementEditing.swift
//  TopPresenter
//
//  Keeps a version's arrangement in step with edits to its sections.
//
//  A version with a non-empty arrangement plays THAT list of section keys, not
//  its sections in order (`SongVersion.arrangedSections`). The editor added,
//  duplicated, deleted and reordered sections without touching it, so on any
//  arranged song — most imported ones — a new section never reached a slide,
//  a reorder changed nothing on screen, and a duplicate got a key that could
//  collide with an existing one. To the operator that reads as "my edit was
//  not saved".
//

import Foundation

nonisolated enum SongArrangementEditing {

    /// `base`, or `base` with a suffix, whichever no section uses yet.
    static func uniqueKey(_ base: String, taken: Set<String>) -> String {
        if !taken.contains(base) { return base }
        for suffix in "bcdefghijklmnopqrstuvwxyz" {
            let key = base + String(suffix)
            if !taken.contains(key) { return key }
        }
        var n = 2
        while taken.contains("\(base)-\(n)") { n += 1 }
        return "\(base)-\(n)"
    }

    /// A new section plays last. An EMPTY arrangement means "sections in
    /// order" and stays empty — the section is already in it.
    static func appending(_ key: String, to arrangement: [String]) -> [String] {
        arrangement.isEmpty ? arrangement : arrangement + [key]
    }

    /// A copy plays right after the last time its source plays (at the end
    /// when the source is not in the arrangement at all).
    static func inserting(_ key: String, after source: String, in arrangement: [String]) -> [String] {
        guard !arrangement.isEmpty else { return arrangement }
        var out = arrangement
        if let i = out.lastIndex(of: source) {
            out.insert(key, at: i + 1)
        } else {
            out.append(key)
        }
        return out
    }

    /// Every play of a deleted section goes with it.
    static func removing(_ key: String, from arrangement: [String]) -> [String] {
        arrangement.filter { $0 != key }
    }

    /// Section order changed from `before` to `after`.
    ///
    /// A PLAIN arrangement — each section exactly once, in the old section
    /// order — is just the section order written down, so it follows the
    /// reorder. Anything else (a chorus repeated, an order of its own) is the
    /// operator's arrangement and is left as it is.
    static func reordered(_ arrangement: [String], from before: [String], to after: [String]) -> [String] {
        guard !arrangement.isEmpty, arrangement == before else { return arrangement }
        return after
    }
}
