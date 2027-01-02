//
//  SongRecord.swift
//  TopPresenter
//
//  A parsed song as the rows it becomes: plain values, made off the main
//  thread and written by either writer (`SongLibrary`). This is the ONLY place
//  a file's fields are mapped to the library's; the batch import, the editor's
//  revert and the tests go through it.
//

import Foundation

nonisolated struct SongRecord: Sendable {
    var title = "", author = "", copyright = "", ccliNumber = "", key = "", tempo = "", songNumber = "", tags = ""
    var titles: [String] = [], themes: [String] = []
    var language = "", style = "", songbookNumber = "", authorWords = "", authorMusic = "", authorTranslation = ""
    var notes = "", mediaJSON = "[]", extensionsJSON = "{}", sourceFile = ""
    var verified = false
    /// The collection the file says it is from; nil: it does not say.
    var collection: String?
    /// The folder it was found in, when that is among its themes and tags.
    var folder = ""
    var songbook: Songbook?
    var versions: [Version] = []
    /// Which of `versions` is the original, the one the song is shown by.
    var original = 0
    /// The words as the file has them (`SongText.digest`), of arrangements that
    /// chords, credits or names of parts were taken out of: an earlier version
    /// stored the song with them.
    var asWritten: [Int64] = []

    nonisolated struct Songbook: Sendable, Hashable {
        var name: String, publisher = "", language = "", year = ""
    }

    nonisolated struct Section: Sendable {
        var key: String, type: String, label: String, repeatCount: Int
        var lines: [SongLine]
        var plainText: String { lines.map(\.text).joined(separator: "\n") }
    }

    nonisolated struct Version: Sendable {
        var name = "", displayTitle = "", author = "", language = "", key = "", tempo = "", timeSignature = ""
        var copyright = "", ccliNumber = "", source = "", repeatStyle = "", authorWords = "", authorMusic = ""
        var authorTranslation = "", style = "", songbookNumber = "", songbookName = "", notes = ""
        var titles: [String] = [], themes: [String] = [], arrangement: [String] = []
        var capo = 0
        var overridesMetadata = false
        var sections: [Section] = []

        var text: String { sections.map(\.plainText).joined(separator: "\n") }
        var chordCount: Int { sections.reduce(0) { $0 + $1.lines.reduce(0) { $0 + $1.chords.count } } }
    }

    init() {}

    // MARK: From a parsed file

    init(_ result: SongImportResult) {
        title = result.title
        author = result.author
        copyright = result.copyright
        ccliNumber = SongText.ccli(result.ccliNumber)
        key = result.key
        tempo = result.tempo
        songNumber = result.songNumber
        tags = result.tags
        titles = result.titles
        themes = result.themes
        language = result.language
        style = result.style
        // The top-level number when the file states one; the songbook's only
        // as the fallback, so a song with a number and no songbook keeps it.
        songbookNumber = result.songbookNumber ?? result.songbook?.number ?? ""
        authorWords = result.authorWords
        authorMusic = result.authorMusic
        authorTranslation = result.authorTranslation
        notes = result.notes
        verified = result.verified
        sourceFile = result.sourceFile
        collection = result.collection
        extensionsJSON = result.extensionsJSON
        mediaJSON = tpEncodeJSON(result.media.map {
            SongMediaRef(role: $0.role, kind: $0.kind, filename: $0.filename, bookmark: $0.bookmark)
        }, fallback: "[]")
        if let book = result.songbook, !book.name.isEmpty {
            songbook = Songbook(name: book.name, publisher: book.publisher, language: book.language, year: book.year)
        }

        if result.versions.isEmpty {
            // A format without arrangements: its verses are the only one.
            let sections = result.verses.sorted { $0.order < $1.order }.map { verse in
                Section(key: verse.label.isEmpty ? "s\(verse.order)" : verse.label, type: verse.verseType, label: verse.label,
                        repeatCount: 1, lines: verse.text.components(separatedBy: "\n").map { SongLine(text: $0) })
            }
            versions = [Version(name: "Original", key: result.key, tempo: result.tempo, sections: sections)]
        } else {
            versions = result.versions.enumerated().map { index, v in
                Version(name: v.name.isEmpty ? "Versiunea \(index + 1)" : v.name, displayTitle: v.displayTitle,
                        author: v.author, language: v.language, key: v.key, tempo: v.tempo, timeSignature: v.timeSignature,
                        copyright: v.copyright, ccliNumber: SongText.ccli(v.ccliNumber), source: v.source,
                        repeatStyle: v.repeatStyle, authorWords: v.authorWords, authorMusic: v.authorMusic,
                        authorTranslation: v.authorTranslation, style: v.style, songbookNumber: v.songbookNumber,
                        songbookName: v.songbookName, notes: v.notes, titles: v.titles, themes: v.themes,
                        arrangement: v.arrangement, capo: v.capo, overridesMetadata: v.overridesMetadata ?? false,
                        sections: v.sections.sorted { $0.order < $1.order }.map {
                            Section(key: $0.sectionKey, type: $0.type, label: $0.label, repeatCount: $0.repeatCount, lines: $0.lines)
                        })
            }
        }
        for i in versions.indices { versions[i].makeSectionKeysUnique() }
        useTodaysLetters()
        takeOutWebCode()

        // The file's own mark wins; else the first that names a songbook.
        original = result.versions.firstIndex(where: \.isOriginal)
            ?? versions.firstIndex(where: { !$0.songbookName.isEmpty }) ?? 0
        // The song is in the book of its original.
        if songbook == nil, !versions[original].songbookName.isEmpty {
            songbook = Songbook(name: versions[original].songbookName)
            if songbookNumber.isEmpty { songbookNumber = versions[original].songbookNumber }
        }
        // Guessed only where the file does not say.
        for i in result.versions.indices where i != original && result.versions[i].overridesMetadata == nil {
            versions[i].overridesMetadata = versions[i].describesItself(unlike: versions[original])
        }
        takeOutWhatIsNotSung()
    }

    /// What is left of a link in the fields. Of the words, each arrangement
    /// takes it out itself (`takeOutWhatIsNotSung`).
    private mutating func takeOutWebCode() {
        for field in [\Self.author, \.copyright, \.authorWords, \.authorMusic, \.authorTranslation] { self[keyPath: field] = WebCode.name(self[keyPath: field]) }
        for field in [\Self.title, \.notes] { self[keyPath: field] = WebCode.words(self[keyPath: field]) }
        for i in versions.indices {
            for field in [\Version.author, \.copyright, \.authorWords, \.authorMusic, \.authorTranslation] { versions[i][keyPath: field] = WebCode.name(versions[i][keyPath: field]) }
            for field in [\Version.displayTitle, \.notes] { versions[i][keyPath: field] = WebCode.words(versions[i][keyPath: field]) }
        }
    }

    // MARK: Derived text

    /// Everything a search looks in: titles, people, numbers, and the lyrics
    /// of every arrangement.
    var searchText: String {
        Song.makeSearchText(title: title, titles: titles + versions.map(\.displayTitle).filter { !$0.isEmpty && $0 != title },
                            author: author, authorWords: authorWords, songNumber: songNumber, songbookNumber: songbookNumber, themes: themes,
                            lyrics: (versions.flatMap(\.sections).map(\.plainText)
                                     + versions.flatMap { [$0.author, $0.songbookNumber] }.filter { $0 != author })
                                .filter { !$0.isEmpty }.joined(separator: " "))
    }

    /// An arrangement for its chords, with the key they are written in: the
    /// file may name that for the song only.
    func chords(of index: Int) -> Version {
        var version = versions[index]
        if version.key.isEmpty { version.key = key }
        if version.tempo.isEmpty { version.tempo = tempo }
        return version
    }

    /// This song as an arrangement of one already in the library: what the
    /// file says about the SONG is kept on the arrangement, where it differs
    /// from what the arrangement says itself. Without it a translation merged
    /// into "Holy Forever" lost its title, author and number.
    func versionsForMerging() -> [Version] {
        versions.map { version in
            var v = version
            if v.name == "Original" || v.name.isEmpty { v.name = "" }
            func fill(_ field: WritableKeyPath<Version, String>, _ value: String) {
                if v[keyPath: field].isEmpty { v[keyPath: field] = value }
            }
            fill(\.displayTitle, title); fill(\.author, author); fill(\.language, language); fill(\.key, key)
            fill(\.tempo, tempo); fill(\.copyright, copyright); fill(\.ccliNumber, ccliNumber); fill(\.style, style)
            fill(\.authorWords, authorWords); fill(\.authorMusic, authorMusic)
            fill(\.authorTranslation, authorTranslation); fill(\.notes, notes)
            fill(\.songbookName, songbook?.name ?? "")
            fill(\.songbookNumber, songbookNumber.isEmpty ? songNumber : songbookNumber)
            if v.titles.isEmpty { v.titles = titles }
            if v.themes.isEmpty { v.themes = themes }
            v.overridesMetadata = true
            return v
        }
    }
}

nonisolated extension SongRecord.Version {
    /// "Original" is what an arrangement is called that nobody gave a name.
    var isUnnamed: Bool { name.isEmpty || name == "Original" }

    /// As one more of a song that has others.
    func named(at order: Int) -> Self {
        guard order > 0, isUnnamed else { return self }
        var version = self
        version.name = "Versiunea \(order + 1)"
        return version
    }

    /// What `SongRecord.searchText` has of an arrangement.
    var searchText: String {
        ([displayTitle, author, songbookNumber] + sections.map(\.plainText)).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// A play order names sections by key, so two with the same key show one
    /// twice and the other never. The first keeps its key.
    fileprivate mutating func makeSectionKeysUnique() {
        // A play order that names the shared key once per section means each of
        // them in turn.
        var places: [String: [Int]] = [:]
        for i in sections.indices { places[sections[i].key, default: []].append(i) }
        var turns = places.filter { key, at in at.count > 1 && arrangement.filter { $0 == key }.count == at.count }
        defer {
            for i in arrangement.indices { if let next = turns[arrangement[i]]?.first { turns[arrangement[i]]?.removeFirst(); arrangement[i] = sections[next].key } }
        }
        var taken: Set<String> = []
        for i in sections.indices {
            var key = sections[i].key.isEmpty ? "s\(i)" : sections[i].key
            if taken.contains(key) {
                key = (2...).lazy.map { "\(key)-\($0)" }.first { !taken.contains($0) } ?? key
            }
            taken.insert(key)
            sections[i].key = key
        }
    }

    /// A field it leaves empty says nothing: counted as another one, an
    /// arrangement that only had no author was shown without the song's.
    fileprivate func describesItself(unlike other: Self) -> Bool {
        let fields: [KeyPath<Self, String>] = [\.displayTitle, \.key, \.language, \.author, \.songbookName, \.songbookNumber, \.copyright,
                                               \.ccliNumber, \.tempo, \.style]
        return fields.contains { !self[keyPath: $0].isEmpty && self[keyPath: $0] != other[keyPath: $0] }
    }
}

// MARK: - Columns

/// The stored attributes of each row, by name. Used with `setValuesForKeys` on
/// the Core Data side; the SwiftData side assigns the same names.
nonisolated extension SongRecord {
    func columns() -> [String: Any] {
        ["title": title, "author": author, "copyright": copyright, "ccliNumber": ccliNumber, "key": key, "tempo": tempo,
         "songNumber": songNumber, "tags": tags, "titlesJSON": tpEncodeJSON(titles, fallback: "[]"), "language": language,
         "themesJSON": tpEncodeJSON(themes, fallback: "[]"), "style": style, "songbookNumber": songbookNumber,
         "authorWords": authorWords, "authorMusic": authorMusic, "authorTranslation": authorTranslation, "notes": notes,
         "mediaJSON": mediaJSON, "extensionsJSON": extensionsJSON, "searchText": searchText, "verified": verified,
         "sourceFile": sourceFile]
    }
}

nonisolated extension SongRecord.Version {
    func columns(order: Int) -> [String: Any] {
        ["name": name, "displayTitle": displayTitle, "author": author, "language": language, "key": key, "capo": capo,
         "tempo": tempo, "timeSignature": timeSignature, "copyright": copyright, "ccliNumber": ccliNumber, "source": source,
         "repeatStyle": repeatStyle, "titlesJSON": tpEncodeJSON(titles, fallback: "[]"), "authorWords": authorWords,
         "authorMusic": authorMusic, "authorTranslation": authorTranslation, "style": style, "songbookNumber": songbookNumber,
         "themesJSON": tpEncodeJSON(themes, fallback: "[]"), "notes": notes, "songbookName": songbookName,
         "overridesMetadata": overridesMetadata, "arrangementJSON": tpEncodeJSON(arrangement, fallback: "[]"), "order": order]
    }
}

nonisolated extension SongRecord.Section {
    func columns(order: Int) -> [String: Any] {
        ["sectionKey": key, "type": type, "label": label, "order": order, "repeatCount": repeatCount,
         "linesJSON": tpEncodeJSON(lines, fallback: "[]"), "plainText": plainText]
    }
}
