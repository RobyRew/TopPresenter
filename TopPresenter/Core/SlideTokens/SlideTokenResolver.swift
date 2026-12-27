//
//  SlideTokenResolver.swift
//  TopPresenter
//
//  Custom Slides v2 — dynamic slides. A slide's title/subtitle/content store
//  a TEMPLATE with `{{scheme:argument#field|option}}` tokens, resolved at
//  PRESENT time (and live in the editor preview):
//
//    {{bible:Ioan 3:16-18}}            verse text from the ACTIVE translation
//    {{bible:Psalmi 23#ref|VDC}}       fields: text (default) | ref | full;
//                                      |ABBREV pins a specific translation
//    {{song:Nume cântec}}              fields: first (default) | title |
//                                      author | book | number | ccli | slide1
//    {{date}} / {{date:EEEE, d MMMM}}  formatted current date
//    {{time}} / {{time:HH:mm}}         formatted current time
//    {{url:https://…#items.0.title}}   GET JSON + keypath extraction
//    {{rss:https://…#0.title}}         RSS/Atom item field (title|description|date)
//
//  `{{{{` escapes a literal `{{`.
//
//  ARCHITECTURE: one `SlideDataProvider` per scheme, looked up in a registry —
//  a NEW data source (weather, church API, anything) is ONE new provider,
//  nothing else changes. Local providers resolve synchronously over the
//  SearchIndex projections (zero SwiftData per token); remote ones go through
//  RemoteContentService (timeout + cache + stale fallback) and can NEVER
//  block or fail a presentation — unresolvable tokens render as "—".
//

import Foundation
import SwiftData

// MARK: - Grammar (pure, testable)

nonisolated struct SlideToken: Equatable, Sendable {
    let scheme: String     // lowercased: bible | song | date | time | url | rss | …
    let argument: String   // reference / song name / format / URL
    let field: String      // after '#' (field id or keypath), "" when absent
    let option: String     // after '|' (translation abbrev …), "" when absent

    /// A verse or a song, which has a name.
    var isQuotation: Bool { scheme == "bible" || scheme == "song" }
    var written: String {
        "{{" + scheme + (argument.isEmpty ? "" : ":" + argument) + (field.isEmpty ? "" : "#" + field) + (option.isEmpty ? "" : "|" + option) + "}}"
    }
}

nonisolated enum SlideTemplate {
    enum Segment: Equatable, Sendable {
        case literal(String)
        case token(SlideToken)
    }

    /// Split a template into literal runs and parsed tokens. Unclosed or
    /// empty braces stay literal — typing in the editor never explodes.
    static func parse(_ template: String) -> [Segment] {
        var segments: [Segment] = []
        var literal = ""
        var rest = Substring(template)

        while let open = rest.range(of: "{{") {
            literal += rest[..<open.lowerBound]
            let afterOpen = rest[open.upperBound...]
            // Escape: {{{{ → literal {{
            if afterOpen.hasPrefix("{{") {
                literal += "{{"
                rest = afterOpen.dropFirst(2)
                continue
            }
            guard let close = afterOpen.range(of: "}}") else {
                literal += rest[open.lowerBound...]
                rest = Substring("")
                break
            }
            let body = String(afterOpen[..<close.lowerBound])
            if let token = parseBody(body) {
                if !literal.isEmpty { segments.append(.literal(literal)); literal = "" }
                segments.append(.token(token))
            } else {
                literal += "{{" + body + "}}"
            }
            rest = afterOpen[close.upperBound...]
        }
        literal += rest
        if !literal.isEmpty { segments.append(.literal(literal)) }
        return segments
    }

    /// `scheme:argument#field|option` — scheme required; the rest optional.
    private static func parseBody(_ body: String) -> SlideToken? {
        let trimmed = body.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let scheme: String
        var remainder: String
        if let colon = trimmed.firstIndex(of: ":") {
            scheme = String(trimmed[..<colon]).lowercased().trimmingCharacters(in: .whitespaces)
            remainder = String(trimmed[trimmed.index(after: colon)...])
        } else {
            scheme = trimmed.lowercased()
            remainder = ""
        }
        guard !scheme.isEmpty, scheme.allSatisfy({ $0.isLetter }) else { return nil }

        // The option pipe may sit on the argument ({{bible:Ioan 3:16|VDC}})
        // OR after the field ({{bible:Ioan 3:16#ref|VDC}}) — accept both.
        var field = ""
        var option = ""
        if let hash = remainder.firstIndex(of: "#") {
            field = String(remainder[remainder.index(after: hash)...]).trimmingCharacters(in: .whitespaces)
            remainder = String(remainder[..<hash])
            if let pipe = field.firstIndex(of: "|") {
                option = String(field[field.index(after: pipe)...]).trimmingCharacters(in: .whitespaces)
                field = String(field[..<pipe]).trimmingCharacters(in: .whitespaces)
            }
        }
        if let pipe = remainder.firstIndex(of: "|") {
            let fromArg = String(remainder[remainder.index(after: pipe)...]).trimmingCharacters(in: .whitespaces)
            if option.isEmpty { option = fromArg }
            remainder = String(remainder[..<pipe])
        }
        return SlideToken(scheme: scheme,
                          argument: remainder.trimmingCharacters(in: .whitespaces),
                          field: field, option: option)
    }

    /// What a text is called in a list: its title, or its first line. A verse or
    /// a song it quotes stands there by its name, other live data is left out.
    /// Empty: it has no words.
    static func name(title: String, content: String) -> String { tidy(nameTemplate(title: title, content: content)) }

    /// The same with the other live data still in it, to be read where the slide
    /// is seen: its title, or the first line that has words.
    static func nameTemplate(title: String, content: String) -> String {
        let lines = [title.trimmingCharacters(in: .whitespacesAndNewlines)] + content.split(whereSeparator: \.isNewline).map { String($0).firstLine }
        let line = lines.first { !tidy($0).isEmpty } ?? lines.first { !$0.isEmpty } ?? ""
        return parse(line).map { segment in
            switch segment {
            case .literal(let words): words.replacing("{{", with: "{{{{")
            case .token(let token): token.isQuotation ? token.argument : token.written
            }
        }.joined()
    }

    static func withoutBraces(_ template: String) -> String {
        parse(template).map { segment in
            switch segment {
            case .literal(let words): words
            case .token(let token): token.isQuotation ? token.argument : ""
            }
        }.joined()
    }

    /// "Astăzi, {{date}}." was called "Astăzi,.": what stood around the live data
    /// goes with it. A sign at a word stays, "Cine este Isus? {{date}}" asks.
    private static func tidy(_ template: String) -> String {
        var isWhole = true
        let words = parse(template).map { segment in
            switch segment {
            case .literal(let words): return words
            case .token(let token) where token.isQuotation: return token.argument
            case .token: isWhole = false; return " "
            }
        }.joined()
        guard !isWhole else { return words.trimmingCharacters(in: .whitespaces) }
        var pieces = words.replacing("( )", with: "").replacing("[ ]", with: "").split(separator: " ")[...]
        func isWord(_ piece: Substring) -> Bool { piece.contains { !$0.isPunctuation && $0 != "|" } }
        while let last = pieces.last, !isWord(last) { pieces.removeLast() }
        while let first = pieces.first, !isWord(first) { pieces.removeFirst() }
        return pieces.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,:;-–—|/·"))
    }

    static func containsTokens(_ s: String) -> Bool { tokenCount(s) > 0 }

    static func tokenCount(_ s: String) -> Int {
        parse(s).reduce(0) { if case .token = $1 { return $0 + 1 } else { return $0 } }
    }
}

// MARK: - Provider protocol + registry

/// Everything a provider may need — captured on the MainActor once per
/// resolution pass, then handed to providers.
@MainActor
struct SlideTokenContext {
    let index: SearchIndex
    let modelContext: ModelContext?

    /// The value an unresolvable token renders as — visible but harmless.
    nonisolated static let unresolved = "—"
}

@MainActor
protocol SlideDataProvider {
    var scheme: String { get }
    func resolve(_ token: SlideToken, context: SlideTokenContext) async -> String?
}

// MARK: - Resolver façade

@MainActor
enum SlideTokenResolver {
    /// scheme → provider. A NEW source = append one entry here.
    static let providers: [String: any SlideDataProvider] = {
        let all: [any SlideDataProvider] = [
            BibleTokenProvider(), SongTokenProvider(),
            DateTokenProvider(), TimeTokenProvider(),
            UrlTokenProvider(), RssTokenProvider(),
        ]
        return Dictionary(uniqueKeysWithValues: all.map { ($0.scheme, $0) })
    }()

    static func resolve(_ template: String, context: SlideTokenContext) async -> String {
        // Every token starts at once and the results are joined in order.
        // They were awaited one after another, so each unreachable url/rss
        // token added its own 6 s timeout before the slide showed.
        let segments = SlideTemplate.parse(template)
        let pending: [Task<String?, Never>?] = segments.map { segment in
            guard case .token(let token) = segment, let provider = providers[token.scheme] else { return nil }
            return Task { await provider.resolve(token, context: context) }
        }
        var out = ""
        for (segment, task) in zip(segments, pending) {
            switch segment {
            case .literal(let s):
                out += s
            case .token:
                out += await task?.value ?? SlideTokenContext.unresolved
            }
        }
        return out
    }

    /// One call for a whole slide.
    static func resolveSlide(title: String, subtitle: String, content: String,
                             context: SlideTokenContext)
        async -> (title: String, subtitle: String, content: String) {
        async let resolvedTitle = resolve(title, context: context)
        async let resolvedSubtitle = resolve(subtitle, context: context)
        async let resolvedContent = resolve(content, context: context)
        return await (resolvedTitle, resolvedSubtitle, resolvedContent)
    }
}

// MARK: - Bible provider

@MainActor
struct BibleTokenProvider: SlideDataProvider {
    let scheme = "bible"

    func resolve(_ token: SlideToken, context: SlideTokenContext) async -> String? {
        // Pinned translation (|ABBREV) → small targeted SwiftData walk;
        // otherwise the ACTIVE translation's in-memory verse index.
        if !token.option.isEmpty, let modelContext = context.modelContext {
            return Self.resolvePinned(reference: token.argument, abbreviation: token.option,
                                      field: token.field, activeBooks: context.index.books,
                                      modelContext: modelContext)
        }
        return Self.resolve(reference: token.argument, field: token.field,
                            books: context.index.books, verses: context.index.verses,
                            language: Self.activeLanguage(context))
    }

    /// The active translation's language code — a slide is projected, so its
    /// reference follows the translation, not the app's UI.
    private static func activeLanguage(_ context: SlideTokenContext) -> String {
        guard let id = context.index.activeVerseModuleID, let modelContext = context.modelContext
        else { return "" }
        var descriptor = FetchDescriptor<BibleModule>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        descriptor.propertiesToFetch = [\.language]
        return (try? modelContext.fetch(descriptor))?.first?.language ?? ""
    }

    /// Pure resolution over index projections — unit-tested directly.
    /// `language` is the TRANSLATION's code — the reference is restated in it, so
    /// a slide never carries a book name from the wrong language. Empty (the
    /// default, and every existing test) leaves the index's names as they are.
    nonisolated static func resolve(reference: String, field: String,
                                    books: [BookIndexEntry], verses: [VerseIndexEntry],
                                    language: String = "") -> String? {
        guard let match = BibleReferenceParser.parse(reference, books: books) else { return nil }
        let picked = verses.filter {
            $0.bookNumber == match.bookNumber && $0.chapter == match.chapter
                && match.includes($0)
        }
        guard let first = picked.first, let place = picked.place else { return nil }
        let book = BibleBookLocalization.localizedName(for: first.bookName, language: language)
        return filled(field, text: picked.numberedText, reference: "\(book) \(place)")
    }

    private nonisolated static func filled(_ field: String, text: String, reference: String) -> String {
        switch field {
        case "ref": reference
        case "full": text + " — " + reference
        default: text
        }
    }

    /// |ABBREV path: fetch that one module and adapt its passage to the same
    /// pure resolver shapes.
    private static func resolvePinned(reference: String, abbreviation: String, field: String,
                                      activeBooks: [BookIndexEntry],
                                      modelContext: ModelContext) -> String? {
        let all = (try? modelContext.fetch(FetchDescriptor<BibleModule>())) ?? []
        guard let module = all.first(where: {
            $0.abbreviation.compare(abbreviation, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) else { return nil }
        // Parse against the pinned module's own book names (fall back to the
        // active index's names so "Ioan 3:16|KJV" still finds book 43).
        let books = module.books.map {
            BookIndexEntry(moduleID: module.id, bookNumber: $0.bookNumber, name: $0.name,
                           folded: searchFold($0.name), abbreviationFolded: searchFold($0.abbreviation),
                           chapterCount: $0.chapters.count)
        }
        let match = BibleReferenceParser.parse(reference, books: books)
            ?? BibleReferenceParser.parse(reference, books: activeBooks)
        guard let match,
              let book = module.books.first(where: { $0.bookNumber == match.bookNumber }),
              let chapter = book.chapters.first(where: { $0.chapterNumber == match.chapter })
        else { return nil }
        let verses = chapter.verses.sorted { $0.verseNumber < $1.verseNumber }.map {
            VerseIndexEntry(moduleID: module.id, bookNumber: book.bookNumber, bookName: book.name,
                            chapter: chapter.chapterNumber, verse: $0.verseNumber,
                            text: $0.text, folded: "", verseEnd: VerseSpan.end(in: $0.extensionsJSON))
        }.filter(match.includes)
        guard let place = verses.place else { return nil }
        // Pinned to |ABBREV, so the module is in hand — its own language wins.
        return filled(field, text: verses.numberedText, reference: "\(book.presentationName) \(place)")
    }
}

// MARK: - Song provider

@MainActor
struct SongTokenProvider: SlideDataProvider {
    let scheme = "song"

    func resolve(_ token: SlideToken, context: SlideTokenContext) async -> String? {
        // The option: its author, where several have this title.
        let found = await context.index.searchSongs(token.argument, limit: token.option.isEmpty ? 1 : 0)
        guard let entry = Self.chosen(token, among: found) else { return nil }
        // Projection-backed fields — no SwiftData.
        if let value = Self.projectionField(token.field, entry: entry) { return value }
        // ccli / slide1 need the real model — one predicate fetch, on demand.
        guard let song = context.modelContext?.currentSong(entry.id) else { return nil }
        switch token.field {
        case "ccli":
            return song.ccliNumber.isEmpty ? nil : song.ccliNumber
        case "slide1":
            let slides = buildSongSlides(song: song, version: song.activeVersion, maxLines: 6,
                                         bilingual: false, language: nil,
                                         bracket: "none", countStyle: "times")
            return slides.first?.text
        default:
            return nil
        }
    }

    /// The one with its title and author; else the first, as without an author.
    nonisolated static func chosen(_ token: SlideToken, among songs: [SongIndexEntry]) -> SongIndexEntry? {
        guard !token.option.isEmpty else { return songs.first }
        return songs.first { $0.title.caseInsensitiveCompare(token.argument) == .orderedSame && $0.author.caseInsensitiveCompare(token.option) == .orderedSame } ?? songs.first
    }

    /// Pure field extraction over the index projection — unit-tested directly.
    nonisolated static func projectionField(_ field: String, entry: SongIndexEntry) -> String? {
        switch field {
        case "", "first": return entry.firstLine.isEmpty ? entry.title : entry.firstLine
        case "title": return entry.title
        case "author": return entry.author.isEmpty ? nil : entry.author
        case "book": return entry.songbookName.isEmpty ? nil : entry.songbookName
        case "number": return entry.songNumber.isEmpty ? nil : entry.songNumber
        default: return nil   // ccli / slide1 → model fetch
        }
    }
}

// MARK: - Date / time providers

@MainActor
struct DateTokenProvider: SlideDataProvider {
    let scheme = "date"
    func resolve(_ token: SlideToken, context: SlideTokenContext) async -> String? {
        Self.format(.now, pattern: token.argument, locale: .current)
    }
    /// Pure + injectable — unit-tested with a fixed date/locale.
    nonisolated static func format(_ date: Date, pattern: String, locale: Locale) -> String {
        let f = DateFormatter()
        f.locale = locale
        if pattern.isEmpty {
            f.dateStyle = .full
            f.timeStyle = .none
        } else {
            f.dateFormat = pattern
        }
        return f.string(from: date)
    }
}

@MainActor
struct TimeTokenProvider: SlideDataProvider {
    let scheme = "time"
    func resolve(_ token: SlideToken, context: SlideTokenContext) async -> String? {
        Self.format(.now, pattern: token.argument, locale: .current)
    }
    nonisolated static func format(_ date: Date, pattern: String, locale: Locale) -> String {
        let f = DateFormatter()
        f.locale = locale
        if pattern.isEmpty {
            f.dateStyle = .none
            f.timeStyle = .short
        } else {
            f.dateFormat = pattern
        }
        return f.string(from: date)
    }
}

// MARK: - Remote providers (url / rss)

@MainActor
struct UrlTokenProvider: SlideDataProvider {
    let scheme = "url"
    func resolve(_ token: SlideToken, context: SlideTokenContext) async -> String? {
        guard let url = URL(string: token.argument), url.scheme?.hasPrefix("http") == true else { return nil }
        return await RemoteContentService.shared.jsonValue(url: url, keypath: token.field)
    }
}

@MainActor
struct RssTokenProvider: SlideDataProvider {
    let scheme = "rss"
    func resolve(_ token: SlideToken, context: SlideTokenContext) async -> String? {
        guard let url = URL(string: token.argument), url.scheme?.hasPrefix("http") == true else { return nil }
        return await RemoteContentService.shared.rssValue(url: url, field: token.field)
    }
}
