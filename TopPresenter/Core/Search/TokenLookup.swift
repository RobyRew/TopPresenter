//
//  TokenLookup.swift
//  TopPresenter
//
//  Which entries contain a word: what the ranking asks of an index, whether it
//  is the in-memory one of a Bible (`TokenIndex`) or the song catalogue on disk.
//

import Foundation

nonisolated protocol TokenLookup: Sendable {
    /// Entries with a word that starts with `token` (a number matches whole).
    func candidates(for token: String) -> Set<Int32>
    /// Entries with a word within `maxDistance` typing mistakes of `token`.
    func fuzzyCandidates(token: String, maxDistance: Int) -> Set<Int32>
}

nonisolated extension TokenLookup {
    /// Entries holding every token.
    func match(queryTokens: [String]) -> Set<Int32>? {
        guard !queryTokens.isEmpty else { return nil }
        var result: Set<Int32>?
        for token in queryTokens {
            let hits = candidates(for: token)
            result = result.map { $0.intersection(hits) } ?? hits
            if result?.isEmpty == true { return result }
        }
        return result
    }
}
