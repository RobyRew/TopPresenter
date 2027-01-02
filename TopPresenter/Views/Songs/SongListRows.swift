//
//  SongListRows.swift
//  TopPresenter
//
//  The rows of the song list. The library is walked once for each change of
//  what is asked of it, off the main actor, and never while a view is drawn:
//  as computed properties of the list, choosing one song paid for four walks
//  through 40,000 before anything appeared.
//

import Foundation
import Observation

/// What the list is narrowed to and how it is ordered.
struct SongListQuery: Equatable {
    var text = ""
    var sortKey = SongSortKey.title
    /// Empty: all.
    var language = ""
    var collection: UUID?
    var onlyWithMedia = false
    var onlyVerified = false
    var trait: SongTrait?
}

@Observable
@MainActor
final class SongListRows {
    nonisolated enum Row: Sendable {
        case header(String)
        case song(SongIndexEntry)
    }
    nonisolated enum RowID: Hashable, Sendable {
        case header(String)
        case song(UUID)
    }

    /// Everything the rows depend on. While it is the same they are still
    /// right, whatever else was drawn again.
    struct Inputs: Equatable {
        let query: SongListQuery
        let generation: Int
        let pinned: Set<UUID>
        let priority: SongPriorityRules
    }

    private(set) var rows: [Row] = []
    private(set) var count = 0
    /// The best match of what was typed is first, not the first of the alphabet.
    private(set) var isRanked = false
    /// The language most of them have: it says nothing beside a song.
    private(set) var usualLanguage = ""
    /// Goes up with each new set of rows.
    private(set) var serial = 0
    /// Goes up to show the list from the top.
    private(set) var topSerial = 0
    /// Goes up to bring the open song into view.
    private(set) var revealSerial = 0
    /// Goes up when a song that was opened elsewhere is in the library and not
    /// in what the list is narrowed to.
    private(set) var hiddenSerial = 0
    /// Without it a full library said "No songs" on its first frame.
    private(set) var isReady = false

    /// Where each song is in `rows`.
    @ObservationIgnored private(set) var place: [UUID: Int] = [:]
    /// Opened by a click HERE: bringing it to the middle would pull the list
    /// away under the pointer.
    @ObservationIgnored var openedHere: UUID?
    /// To be brought into view once the list holds it.
    @ObservationIgnored private var toReveal: UUID?
    /// It was opened elsewhere, so what hides it is taken away.
    @ObservationIgnored private var isAsked = false
    /// What the list was narrowed to then. Words typed since are not in the way
    /// of it, they are the next search: typed while the list was still being
    /// made, they were taken away again.
    @ObservationIgnored private var askedIn: SongListQuery?
    /// The cards come back to it.
    @ObservationIgnored private(set) var lastOpen: UUID?
    @ObservationIgnored private var shown: (tokens: [String], query: SongListQuery, priority: SongPriorityRules)?
    @ObservationIgnored private var sweptText: String?
    /// How often each was shown, as it was when the words were typed: a song
    /// that was shown moved up in the list under the hand of who chose it.
    @ObservationIgnored private var shownCounts: [String: Int] = [:]

    // MARK: - Making the rows

    func update(_ inputs: Inputs, index: SearchIndex, presentCounts: [String: Int], open: UUID?) async {
        // Typing: the next letter is on its way.
        let isTyping = isReady && sweptText != nil && sweptText != inputs.query.text
        sweptText = inputs.query.text
        if isTyping {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
        }
        let query = inputs.query, tokens = searchTokens(query.text)
        if !tokens.isEmpty {
            await index.prepareRanks()
            if Task.isCancelled { return }
        }
        if shown?.tokens != tokens { shownCounts = presentCounts }
        // Every field is a value, so taking them costs nothing.
        let input = SongSweepInput(
            songs: index.songs, tokens: index.songTokens,
            // Also for a search: "verificat" alone is a FILTER, taken out inside
            // the sweep, which then browses. Over an empty order it found nothing.
            order: index.sortedOrder(for: query.sortKey),
            presentCounts: shownCounts, priority: inputs.priority,
            ranks: tokens.isEmpty ? [] : index.rankTable(for: inputs.priority),
            query: query.text, sortKey: query.sortKey, language: query.language,
            collection: query.collection, onlyWithMedia: query.onlyWithMedia,
            onlyVerified: query.onlyVerified, trait: query.trait, pinned: inputs.pinned,
            noSongbookLabel: String(localized: "Fără carte", comment: "No songbook"))
        let cancellation = SweepCancellation()
        let made = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { Self.make(input, cancellation) }.value
        } onCancel: {
            cancellation.cancel()
        }
        guard !Task.isCancelled, let made else { return }

        // A search is for something else: it shows what it found first, and not
        // the song that still waits to be brought into view.
        if !tokens.isEmpty, let askedIn, searchTokens(askedIn.text) != tokens { toReveal = nil }
        var shape = query
        shape.text = ""
        if shown?.tokens != tokens || shown?.query != shape || shown?.priority != inputs.priority {
            topSerial &+= 1
            // After a filter or another order the open song is brought back when
            // it is still listed; a new SEARCH shows what it found first.
            if tokens == shown?.tokens, let open, made.place[open] != nil { toReveal = open }
        }
        shown = (tokens, shape, inputs.priority)
        rows = made.rows
        place = made.place
        (count, isRanked, usualLanguage) = (made.count, made.isRanked, made.language)
        serial &+= 1
        isReady = true
        if let askedIn, askedIn != query { isAsked = false }
        askedIn = query
        revealWaiting(open: open, index: index)
    }

    // MARK: - Beside each other

    nonisolated enum CardRow: Sendable {
        case header(String)
        case songs([SongIndexEntry])
    }

    @ObservationIgnored private var cut: (serial: Int, columns: Int, rows: [CardRow])?

    /// The same songs, some of them in each row. Made once for each new set of
    /// rows and each number of columns.
    func cards(in columns: Int) -> [CardRow] {
        if let cut, cut.serial == serial, cut.columns == columns { return cut.rows }
        var made: [CardRow] = [], waiting: [SongIndexEntry] = []
        made.reserveCapacity(rows.count / columns + 64)
        func close() {
            if !waiting.isEmpty { made.append(.songs(waiting)) }
            waiting.removeAll(keepingCapacity: true)
        }
        for row in rows {
            switch row {
            case .header(let key):
                close()
                made.append(.header(key))
            case .song(let song):
                waiting.append(song)
                if waiting.count == columns { close() }
            }
        }
        close()
        cut = (serial, columns, made)
        return made
    }

    private nonisolated struct Made: Sendable {
        var rows: [Row] = []
        var place: [UUID: Int] = [:]
        var count = 0
        var isRanked = false
        var language = ""
    }

    private nonisolated static func make(_ input: SongSweepInput, _ cancellation: SweepCancellation) -> Made? {
        guard let result = SongSweep.run(input, isCancelled: { cancellation.isCancelled }) else { return nil }
        var made = Made()
        (made.count, made.isRanked) = (result.count, result.isRanked)
        var languages: [String: Int] = [:]
        made.rows.reserveCapacity(result.count + result.groups.count)
        made.place.reserveCapacity(result.count)
        for (position, group) in result.groups.enumerated() {
            if let heading = heading(of: group, at: position, in: result.groups) { made.rows.append(.header(heading)) }
            for song in group.songs {
                made.place[song.id] = made.rows.count
                made.rows.append(.song(song))
                languages[song.language, default: 0] += 1
            }
        }
        made.language = languages.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? ""
        return made
    }

    /// Of the songs in no named group, used only below the pinned ones.
    nonisolated static let restKey = "\u{0}rest"

    /// A search or the order "Recent" puts every song in ONE group without a
    /// name. Below the pins it needs a heading of its own, or theirs stays over
    /// every result.
    private nonisolated static func heading(of group: SongGroup, at position: Int, in groups: [SongGroup]) -> String? {
        if !group.key.isEmpty { return group.key }
        return position > 0 && groups[position - 1].key == SongSweep.pinnedGroupKey ? restKey : nil
    }

    // MARK: - Bringing a song into view

    /// Which of them stands beside another; from the first with none.
    func song(beside id: UUID?, by step: Int) -> UUID? {
        var row = id.flatMap { place[$0] } ?? (step > 0 ? -1 : rows.count)
        repeat { row += step } while rows.indices.contains(row) && song(at: row) == nil
        return song(at: row)
    }

    func song(at row: Int) -> UUID? {
        if rows.indices.contains(row), case .song(let song) = rows[row] { song.id } else { nil }
    }

    /// The song that is open now. `asked`: somebody outside the list opened it,
    /// so it is brought back also when the list was scrolled away from it.
    func reveal(_ id: UUID?, isAsked: Bool = false, in query: SongListQuery? = nil, index: SearchIndex? = nil) {
        guard let id else { return }
        lastOpen = id
        guard isAsked || id != openedHere else { return }
        openedHere = nil
        (toReveal, self.isAsked, askedIn) = (id, isAsked, query)
        if isReady { revealWaiting(open: id, index: index) }
    }

    private func revealWaiting(open: UUID?, index: SearchIndex?) {
        guard let id = toReveal else { return }
        // Another one was opened meanwhile.
        guard id == open else { return toReveal = nil }
        guard place[id] != nil else {
            // One that was just made is not in the index yet: it waits.
            if isAsked, index?.songs.contains(where: { $0.id == id }) == true {
                // What changes next is this being taken away.
                askedIn = nil
                hiddenSerial &+= 1
            }
            return
        }
        toReveal = nil
        revealSerial &+= 1
    }

    /// The row of cards that holds a song.
    func cardRow(of id: UUID, in columns: Int) -> Int? {
        guard place[id] != nil else { return nil }
        return cards(in: columns).firstIndex { if case .songs(let songs) = $0 { songs.contains { $0.id == id } } else { false } }
    }
}
