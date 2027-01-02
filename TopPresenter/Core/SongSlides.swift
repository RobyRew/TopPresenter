//
//  SongSlides.swift
//  TopPresenter
//
//  A song cut into slides, the way every screen and the output show it.
//

import Foundation
import SwiftUI

/// Where a slide stands in its song.
nonisolated struct SlidePlace: Hashable, Sendable {
    /// The key of its part, and of the one sung before it: a chorus comes back.
    var part = "", after = ""
    /// How many times it was sung before, and the one before it.
    var turn = 0, turnBefore = 0
    /// What the words sung before it and after it are, as a number.
    var before = 0, next = 0
    /// How many lines come before it, of the part and of the whole song.
    var lineInPart = 0, line = 0
    /// How many are on it, and in its part.
    var lines = 0, linesOfPart = 0

    /// A file was written over the song: its parts are called what the file
    /// calls them. With a verse less in it, "v2" is the one that was "v3".
    mutating func forgetPart() { (part, after, turn, turnBefore) = ("", "", 0, 0) }
}

struct SongSlide: Identifiable, Hashable {
    /// Derived from the slide's PLACE in the song, not freshly minted.
    ///
    /// This was `let id = UUID()`, so every call to `buildSongSlides` produced
    /// slides that `ForEach` read as entirely new rows — and the filmstrip built
    /// its slides in a computed property, i.e. on every render. The visible
    /// effect was every thumbnail being torn down and re-rendered whenever
    /// anything on the screen changed. A section may appear more than once in an
    /// arrangement, so the position is part of the identity, not just the key.
    var id: String { "\(sectionKey)#\(index)" }
    var sectionKey: String { place.part }
    let label: String
    let type: String
    let text: String
    /// Rich lyric lines (text + chords) for this slide, chunked in lockstep with
    /// `text`. Drives the chord casetă; empty for fallback songs without chords.
    var lines: [SongLine] = []
    let index: Int
    let total: Int
    var place = SlidePlace()
    /// What `label` was made from; nil when only that is known.
    var part: SongPartName?
    /// The song is sung in: "ro"; empty when nobody knows.
    var language = ""
}

/// A section as it is sung, on its way to the slides.
private struct SlidePart {
    var key: String { place.part }
    /// Which part of the song it is; `splitToSlides` adds the lines.
    var place = SlidePlace()
    let label: String
    let type: String
    var name = SongPartName()
    /// As they are shown, with their translation and repeat marks.
    var lines: [String]
    /// Words and chords, line for line as in `lines`; empty when there are none.
    var richLines: [SongLine] = []
    var hasWords: Bool
    var hasChords = false

    /// Those there is something to show of: a heading with nothing under it, as
    /// many songs from the internet have, was a slide with nothing on it. So was
    /// an intro of chords alone where the chords are not drawn. A song without
    /// any words stays as it is.
    static func shown(_ parts: [SlidePart], withChords: Bool) -> [SlidePart] {
        let shown = parts.filter { $0.hasWords || withChords && $0.hasChords }
        return shown.isEmpty ? parts : shown
    }
}

/// Split pre-rendered sections into slides, auto-splitting any section that overflows
/// `maxLines`. The plain `lines` (display strings) and `richLines` (text + chords) are
/// chunked together so slide N's text and chords always correspond.
private func splitToSlides(_ parts: [SlidePart], maxLines: Int, language: String) -> [SongSlide] {
    var raw: [(part: SlidePart, lines: Range<Int>)] = []
    for part in parts {
        guard maxLines > 0, part.lines.count > maxLines else {
            raw.append((part, part.lines.indices))
            continue
        }
        for start in stride(from: 0, to: part.lines.count, by: maxLines) {
            raw.append((part, start..<min(start + maxLines, part.lines.count)))
        }
    }
    let total = max(raw.count, 1)
    return raw.enumerated().map { index, piece in
        // Only when the two are of one length can they be cut alike.
        let rich = piece.part.richLines.count == piece.part.lines.count ? Array(piece.part.richLines[piece.lines]) : []
        var place = piece.part.place
        place.lineInPart = piece.lines.lowerBound
        place.line += piece.lines.lowerBound
        (place.lines, place.linesOfPart) = (piece.lines.count, piece.part.lines.count)
        return SongSlide(label: piece.part.name.text(), type: piece.part.type, text: piece.part.lines[piece.lines].joined(separator: "\n"),
                         lines: rich, index: index, total: total,
                         place: place, part: piece.part.name, language: language)
    }
}

/// The parts with their names, in the words that Settings say.
private func named(_ parts: [SlidePart], sharesKeys: Bool, language: String) -> [SlidePart] {
    let words: String? = switch SongPartWords.current {
    // Those of the app under their name: where they are the same words, the slide
    // is the same, and the one on the screen is not called out of date.
    case .song: SongLanguage.code(language) ?? BibleBookLocalization.uiLanguage
    case .app: BibleBookLocalization.uiLanguage
    case .file: nil
    }
    let types = parts.map(\.type), labels = parts.map(\.label)
    let names = sharesKeys ? SongSectionLabeling.names(forTypes: types, keys: parts.map(\.key), storedLabels: labels, language: words)
        : SongSectionLabeling.names(forTypes: types, storedLabels: labels, language: words)
    var parts = parts
    for (place, name) in zip(parts.indices, names) { parts[place].name = name }
    return parts
}

/// What a song is sung in. The original says it, or the song. Another arrangement
/// may be its translation: it says so where it has facts of its own, else its
/// words do, and what it still holds from an import is not asked.
private func language(of version: SongVersion?, song: Song?, words: () -> String) -> String {
    let isOriginal = version == nil || version?.id == song?.activeVersion?.id
    if isOriginal || version?.overridesMetadata == true, let told = version.flatMap({ SongLanguage.code($0.language) }) { return told }
    let ofSong = song.flatMap { SongLanguage.code($0.language) }
    if isOriginal, let ofSong { return ofSong }
    return SongLanguage.code(SongLanguage.guess(words())) ?? ofSong ?? ""
}

private extension SongLine {
    /// Of a line of chords, "- | - x2" too is nothing to sing.
    var isWordless: Bool { chords.isEmpty ? text.allSatisfy(\.isWhitespace) : !text.contains { $0.isLetter || $0.isNumber } || ChordLine.isPlayed(text) }
}

/// Where each part stands among all that are sung, shown or not.
private func places(of parts: [(key: String, text: String)]) -> [SlidePlace] {
    var turns: [String: Int] = [:], turnBefore = 0, line = 0
    let words = parts.map { $0.text.hashValue }
    return parts.enumerated().map { index, part in
        let turn = turns[part.key] ?? 0
        defer {
            turns[part.key] = turn + 1
            turnBefore = turn
            line += part.text.components(separatedBy: "\n").count
        }
        return SlidePlace(part: part.key, after: index > 0 ? parts[index - 1].key : "", turn: turn, turnBefore: turnBefore,
                          before: index > 0 ? words[index - 1] : 0, next: index + 1 < parts.count ? words[index + 1] : 0, line: line)
    }
}

extension SongVersion {
    /// Its own way of writing repeats, else the original's, as the editor shows
    /// it. Empty: the one chosen in Settings.
    var shownRepeatStyle: String {
        repeatStyle.isEmpty && !overridesMetadata ? song?.activeVersion?.repeatStyle ?? "" : repeatStyle
    }
}

/// Expand a version into projectable slides: arrangement order → sections → auto-split by `maxLines`.
/// When `bilingual`, each line is paired with its `language` translation (if present).
/// `withChords`: the output draws them, so a part with nothing else is a slide too.
func buildSongSlides(version: SongVersion, maxLines: Int, bilingual: Bool, language: String?,
                     bracket: String = "none", countStyle: String = "none", withChords: Bool = false) -> [SongSlide] {
    let (b, c) = resolveRepeat(versionStyle: version.shownRepeatStyle, globalBracket: bracket, globalCount: countStyle)
    let sung = version.arrangedSections
    var parts = zip(sung, places(of: sung.map { ($0.sectionKey, $0.plainText) })).map { section, place -> SlidePart in
        var source = section.lines
        // A line of chords alone is an empty one where they are not drawn.
        if !withChords, source.contains(where: { !$0.isWordless }) { source.removeAll { $0.isWordless && !$0.chords.isEmpty } }
        var rendered = source.map { line -> String in
            if bilingual, let language, let t = line.translations[language], !t.isEmpty {
                return line.text + "\n" + t
            }
            return line.text
        }
        // A line may have words in the translation alone.
        let hasWords = zip(source, rendered).contains { line, shown in !line.isWordless || shown != line.text }
        rendered = applyRepeatMarker(rendered, count: section.repeatCount, bracket: b, countStyle: c)
        // Rich lines carry the SAME repeat markers (positions shifted so chords stay
        // aligned). Counts match `rendered`, so the two chunk identically in splitToSlides.
        return SlidePart(place: place, label: section.label, type: section.type, lines: rendered,
                         richLines: applyRepeatMarkerRich(source, count: section.repeatCount, bracket: b, countStyle: c),
                         hasWords: hasWords, hasChords: source.contains { !$0.chords.isEmpty })
    }
    parts = SlidePart.shown(parts, withChords: withChords)
    let sungIn = TopPresenter.language(of: version, song: version.song) { sung.map(\.plainText).joined(separator: "\n") }
    return splitToSlides(named(parts, sharesKeys: true, language: sungIn), maxLines: maxLines, language: sungIn)
}

/// Build slides for a song. Uses the rich version when present; otherwise falls back to the
/// flattened `SongVerse` cache (songs imported before the version model existed).
func buildSongSlides(song: Song, version: SongVersion?, maxLines: Int, bilingual: Bool, language: String?,
                     bracket: String = "none", countStyle: String = "none", withChords: Bool = false) -> [SongSlide] {
    if let version, !version.sections.isEmpty {
        return buildSongSlides(version: version, maxLines: maxLines, bilingual: bilingual, language: language, bracket: bracket,
                               countStyle: countStyle, withChords: withChords)
    }
    let sung = song.sortedVerses
    var parts = zip(sung, places(of: sung.map { ($0.label, $0.text) })).map { verse, place in
        SlidePart(place: place, label: verse.label, type: verse.verseType, lines: verse.text.components(separatedBy: "\n"),
                  hasWords: !verse.text.allSatisfy(\.isWhitespace))
    }
    parts = SlidePart.shown(parts, withChords: withChords)
    let sungIn = TopPresenter.language(of: version, song: song) { sung.map(\.text).joined(separator: "\n") }
    return splitToSlides(named(parts, sharesKeys: false, language: sungIn), maxLines: maxLines, language: sungIn)
}

/// The bilingual pairing language for a version — the first translation any of
/// its lines carries. nil when bilingual is off or nothing is translated.
@MainActor
func songBilingualLanguage(bilingual: Bool, version: SongVersion?) -> String? {
    guard bilingual, let version else { return nil }
    for sec in version.sections {
        for line in sec.lines {
            if let lang = line.translations.keys.sorted().first { return lang }
        }
    }
    return nil
}

extension [SongSlide] {
    /// The slide that follows one that was shown, by what people have sung of
    /// its part. Cut into other pieces since, the one after it in the new cut
    /// left lines out, or had the ones that were just sung.
    func following(_ shown: SongSlide) -> Int? {
        guard let here = place(of: shown) else { return nil }
        let old = shown.place, slides = indices.filter { self[$0].place.part == self[here].place.part && self[$0].place.turn == self[here].place.turn }
        var next = here + 1
        if !old.part.isEmpty, old.part == self[here].place.part, isCutAnew(slides, old), let last = slides.last {
            next = slides.first { self[$0].place.lineInPart + self[$0].place.lines > old.lineInPart + old.lines } ?? last + 1
        }
        return indices.contains(next) ? next : nil
    }

    private func isCutAnew(_ slides: [Int], _ old: SlidePlace) -> Bool {
        old.lines > 0 && slides.contains { self[$0].place.linesOfPart == old.linesOfPart }
            && !slides.contains { self[$0].place.lineInPart == old.lineInPart && self[$0].place.lines == old.lines }
    }

    /// How many lines two slides of one part have in common.
    private func shared(_ index: Int, _ old: SlidePlace) -> Int {
        let place = self[index].place
        return Swift.max(0, Swift.min(place.lineInPart + place.lines, old.lineInPart + old.lines) - Swift.max(place.lineInPart, old.lineInPart))
    }

    /// Where a slide is now that the song was edited or cut another way.
    ///
    /// By the key of its part, which an edit leaves as it is. Numbers, labels
    /// and words each led to another verse: they are all others once a verse is
    /// moved, added or deleted, verses begin and end alike, and a chorus has
    /// the same words every time. By what is sung before it, it is known which
    /// time it is. By its words only when its key says nothing any more.
    func place(of slide: SongSlide) -> Int? {
        guard !isEmpty else { return nil }
        let old = slide.place, lines = slide.text.split(separator: "\n")
        func has(_ index: Int, _ wanted: ArraySlice<Substring>) -> Bool {
            self[index].text.split(separator: "\n").contains { wanted.contains($0) }
        }
        func nearest(_ places: [Int], _ distance: (SlidePlace) -> Int) -> Int? {
            places.min { distance(self[$0].place) < distance(self[$1].place) }
        }

        let part = old.part.isEmpty ? [] : indices.filter { self[$0].place.part == old.part }
        let known = part.filter { self[$0].place.after == old.after }
        // Counted by times: by lines, with the verse before it deleted, the
        // second chorus was taken for the last one and a verse left out.
        if let one = nearest(known.isEmpty ? part : known, { abs($0.turn - old.turn) }) {
            // Its slides, this time: the one with its lines, else where they were.
            let slides = part.filter { self[$0].place.turn == self[one].place.turn }
            // As long as it was, and cut another way: where most of it is.
            // With 6 lines, 5 and 6 again it went a slide back.
            if isCutAnew(slides, old) { return slides.max { shared($0, old) < shared($1, old) || shared($0, old) == shared($1, old) && $0 > $1 } }
            let there = slides.last { self[$0].place.lineInPart <= old.lineInPart } ?? one
            if has(there, lines[...]) { return there }
            func distance(_ place: SlidePlace) -> Int { abs(place.lineInPart - old.lineInPart) }
            return nearest(slides.filter { has($0, lines.prefix(1)) }, distance) ?? nearest(slides.filter { has($0, lines[...]) }, distance) ?? there
        }

        // Its part was deleted: what is sung there now, after the one that was
        // before it, that time: with the ending gone that came after the last
        // chorus, the verse after the first one is not the next. A line it had
        // is no reason to go to another verse. The one before it may be a part
        // that is not shown, and is then known by the one after it alone.
        let line = old.line - old.lineInPart
        /// What was sung after it, where that begins: with an earlier chorus
        /// taken out in the same edit, the times are others.
        func following() -> Int? {
            guard old.next != 0 else { return nil }
            return nearest(indices.filter { $0 > 0 && self[$0].place.lineInPart == 0 && self[$0 - 1].place.next == old.next }, { abs($0.line - line) })
        }
        if !old.part.isEmpty, old.after.isEmpty || contains(where: { $0.place.part == old.after || $0.place.after == old.after }) {
            let there = indices.filter { self[$0].place.after == old.after && self[$0].place.turnBefore == old.turnBefore }
            return there.first { self[$0].text == slide.text } ?? nearest(there.filter { self[$0].place.lineInPart == 0 }, { abs($0.line - line) })
                ?? following() ?? lastIndex { $0.place.line <= line } ?? 0
        }
        if !old.part.isEmpty, let next = following() { return next }

        func distance(_ place: SlidePlace) -> Int { abs(place.line - old.line) }
        /// Of a chorus that comes back: the one with the same verse after it,
        /// for that is where → goes, then the one with the same before it. That
        /// nothing came after it says nothing: the file may go on now.
        func context(_ index: Int) -> Int {
            (old.next != 0 && self[index].place.next == old.next ? 2 : 0) + (self[index].place.before == old.before ? 1 : 0)
        }
        func fitting(_ places: [Int]) -> Int? {
            let best = places.map(context).max()
            return nearest(places.filter { context($0) == best }, distance)
        }
        if let one = fitting(indices.filter { self[$0].text == slide.text }) { return one }
        func common(_ index: Int) -> Int { Set(self[index].text.split(separator: "\n")).intersection(lines).count }
        let most = indices.map(common).max() ?? 0
        return most > 0 ? fitting(indices.filter { common($0) == most }) : lastIndex { $0.place.line <= old.line } ?? 0
    }
}

/// THE slides for a song, under the operator's current settings — built once.
///
/// There were two notions of "a slide" and they disagreed. `buildSongSlides`
/// splits a section at `song_maxLinesPerSlide`, and the filmstrip, ⌘K, the
/// schedule and the session runner all went through it. The presenter panel did
/// not: it stepped `Song.sortedVerses`, which is one row per whole SECTION,
/// never split. So with the setting at 6 lines a twelve-line verse was two
/// slides in the library and one twelve-line slide on the projector — the
/// setting silently did nothing exactly where it mattered.
///
/// Memoised because the panel reads it from `body`; a hit is a dictionary
/// lookup, and the stamp covers every input that can change the result.
@MainActor
enum SongSlideCache {
    private struct Stamp: Equatable {
        let song: UUID
        let version: UUID?
        /// A hash of everything the slides are built from. The stamp used to
        /// lean on `song.modifiedDate`, which moves only when the change log
        /// notices a change — reordering sections, changing a section's type
        /// or repeat count, or editing the arrangement left the filmstrip, the
        /// preview and the projector on the old slides.
        let content: Int
        let partWords: SongPartWords
        let maxLines: Int
        let bilingual: Bool
        let bracket: String
        let countStyle: String
        let withChords: Bool
    }

    /// Whether the output draws the chords. Set once by the app; the look of the
    /// songs says it, and a view that reads the slides follows it.
    static var showsChords: () -> Bool = { false }

    private static var cache: [UUID: (stamp: Stamp, slides: [SongSlide])] = [:]
    /// Songs kept. A service touches a handful.
    private static let cap = 16

    // A view that reads them, or the slides, is drawn again when one changes.
    static var maxLines: Int { TextSettings.defaults.object(forKey: TextSettings.linesPerSlide) as? Int ?? 6 }
    static var bilingual: Bool { TextSettings.defaults.bool(forKey: TextSettings.bilingual) }
    static var repeatBracket: String { TextSettings.defaults.string(forKey: TextSettings.repeatBracket) ?? "none" }
    static var repeatCount: String { TextSettings.defaults.string(forKey: TextSettings.repeatCount) ?? "times" }
    /// All of them.
    static var settings: [String] { [String(maxLines), String(bilingual), repeatBracket, repeatCount, SongPartWords.current.rawValue] }

    static func slides(for song: Song, version: SongVersion?) -> [SongSlide] {
        let stamp = Stamp(song: song.id, version: version?.id,
                          content: contentHash(song: song, version: version),
                          partWords: .current,
                          maxLines: maxLines, bilingual: bilingual,
                          bracket: repeatBracket, countStyle: repeatCount, withChords: showsChords())
        if let hit = cache[song.id], hit.stamp == stamp { return hit.slides }
        let built = buildSongSlides(
            song: song, version: version, maxLines: stamp.maxLines,
            bilingual: stamp.bilingual,
            language: songBilingualLanguage(bilingual: stamp.bilingual, version: version),
            bracket: stamp.bracket, countStyle: stamp.countStyle, withChords: stamp.withChords)
        if cache.count >= cap { cache.removeAll() }
        cache[song.id] = (stamp, built)
        return built
    }

    /// Another one when the words, the order or the names of the parts are others.
    static func contentHash(song: Song, version: SongVersion?) -> Int {
        var h = Hasher()
        h.combine(song.language)
        if let version, !version.sections.isEmpty {
            h.combine(version.arrangementJSON)
            h.combine(version.shownRepeatStyle)
            h.combine(version.language)
            h.combine(version.overridesMetadata)
            h.combine(song.originalVersionID)
            for s in version.sortedSections {
                h.combine(s.id)
                h.combine(s.order)
                h.combine(s.sectionKey)
                h.combine(s.type)
                h.combine(s.label)
                h.combine(s.repeatCount)
                h.combine(s.linesJSON)
            }
        } else {
            for v in song.sortedVerses {
                h.combine(v.order)
                h.combine(v.verseType)
                h.combine(v.label)
                h.combine(v.text)
            }
        }
        return h.finalize()
    }
}

/// Best-effort rich (chorded) lines for a slide that only carries plain text:
/// each text line is matched against the version's section lines to recover its
/// chords. Used by the live/schedule paths that work off the flattened verse cache.
/// Returns `[]` when the version has no chords at all (the chord casetá stays empty).
func richLines(forSlideText text: String, in version: SongVersion?) -> [SongLine] {
    guard let version else { return [] }
    let byText = SongChordIndex.map(for: version)
    guard !byText.isEmpty else { return [] }
    return text.components(separatedBy: "\n").map { raw in
        SongLine(text: raw, chords: byText[raw.trimmingCharacters(in: .whitespaces)] ?? [])
    }
}

/// Lyric line → its chords, for one version, built once.
///
/// `richLines` used to build this map inline: every section of the version
/// faulted, and every section's `linesJSON` decoded. `SongsPreviewPanel`
/// calls it from a computed property its `body` reads, so the whole song was
/// re-decoded on every render of the right-hand panel — including renders
/// caused by something else entirely.
///
/// Keyed by version id and stamped with the song's `modifiedDate`, so an edit
/// invalidates it and nothing else has to remember to.
@MainActor
enum SongChordIndex {
    private static var cache: [UUID: (stamp: Date, map: [String: [SongChord]])] = [:]
    /// Versions kept. Small: a service touches a handful of songs.
    private static let cap = 32

    static func map(for version: SongVersion) -> [String: [SongChord]] {
        let stamp = version.song?.modifiedDate ?? .distantPast
        if let hit = cache[version.id], hit.stamp == stamp { return hit.map }
        var byText: [String: [SongChord]] = [:]
        for sec in version.sections {
            for line in sec.lines where !line.chords.isEmpty {
                byText[line.text.trimmingCharacters(in: .whitespaces)] = line.chords
            }
        }
        if cache.count >= cap { cache.removeAll() }
        cache[version.id] = (stamp, byText)
        return byText
    }
}
