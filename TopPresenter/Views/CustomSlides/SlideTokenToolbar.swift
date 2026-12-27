//
//  SlideTokenToolbar.swift
//  TopPresenter
//
//  Puts live data into a slide: a passage, a song, the date, a web address.
//  Nobody has to know how it is written.
//

import SwiftUI

struct SlideTokenToolbar: View {
    /// Called with the text to put in, e.g. `{{bible:Ioan 3:16}}`.
    let insert: (String) -> Void

    private enum Kind { case verse, song, web }
    @State private var open: Kind?

    var body: some View {
        HStack(spacing: 8) {
            Text(String(localized: "Inserează date:", comment: "Token toolbar label")).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
            button(.verse, String(localized: "Verset", comment: "Token kind"), "book") { VerseTokenForm(insert: put) }
            button(.song, String(localized: "Cântec", comment: "Token kind"), "music.note") { SongTokenForm(insert: put) }
            Menu {
                Button(String(localized: "Data completă (duminică, 21 iulie 2026)", comment: "Date token")) { insert("{{date}}") }
                Button(String(localized: "Data scurtă (21.07.2026)", comment: "Date token")) { insert("{{date:dd.MM.yyyy}}") }
                Button(String(localized: "Ziua săptămânii", comment: "Date token")) { insert("{{date:EEEE}}") }
                Button(String(localized: "Ora (10:30)", comment: "Time token")) { insert("{{time}}") }
            } label: {
                Label(String(localized: "Dată/Oră", comment: "Token kind"), systemImage: "calendar")
            }
            .menuStyle(.button).buttonStyle(.smallTile).menuIndicator(.hidden).fixedSize()
            button(.web, String(localized: "De pe internet", comment: "Token kind — text from a web address"), "globe") { WebTokenForm(insert: put) }
            Spacer(minLength: 0)
        }
    }

    private func button(_ kind: Kind, _ title: String, _ systemImage: String, @ViewBuilder form: @escaping () -> some View) -> some View {
        Button { open = kind } label: { Label(title, systemImage: systemImage).lineLimit(1) }
            .buttonStyle(.smallTile)
            .popover(isPresented: Binding(get: { open == kind }, set: { if !$0, open == kind { open = nil } }), arrowEdge: .bottom) { form() }
    }

    private func put(_ token: String) {
        // Closed while a song was looked for, or put in already.
        guard open != nil else { return }
        insert(token)
        open = nil
    }
}

/// The button at the foot of each of them.
/// Return in the field does the same (`onSubmit`): in a popover the default button
/// of macOS does not hear it.
private struct InsertButton: View {
    let isReady: Bool
    let action: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(String(localized: "Inserează", comment: "Button"), action: action).buttonStyle(.primary).disabled(!isReady)
        }
    }
}

/// What will be put in, or why nothing can be.
private struct TokenResult: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondary).lineLimit(5).textSelection(.enabled)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
    }
}

// MARK: - A passage, read from the open translation while one types

private struct VerseTokenForm: View {
    let insert: (String) -> Void
    @Environment(SearchIndex.self) private var index
    @State private var reference = ""
    @State private var field = "text"

    private var typed: String { reference.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let words = typed.isEmpty ? nil : BibleTokenProvider.resolve(reference: reference, field: field, books: index.books, verses: index.verses)
        let put = { if words != nil { insert("{{bible:\(typed)\(field == "text" ? "" : "#\(field)")}}") } }
        PopoverFrame(title: String(localized: "Inserează un pasaj", comment: "Wizard title")) {
            TextField(String(localized: "Ioan 3:16-18, Psalmi 23…", comment: "Wizard placeholder"), text: $reference).textFieldStyle(.roundedBorder).onSubmit(put)
            Picker(String(localized: "Câmp:", comment: "Wizard field label"), selection: $field) {
                Text(String(localized: "Textul", comment: "Bible token field")).tag("text")
                Text(String(localized: "Referința", comment: "Bible token field")).tag("ref")
                Text(String(localized: "Text + referință", comment: "Bible token field")).tag("full")
            }
            .pickerStyle(.segmented).labelsHidden()
            if !typed.isEmpty { TokenResult(text: words ?? String(localized: "Referință nerecunoscută.", comment: "Wizard note")) }
            InsertButton(isReady: words != nil, action: put)
        }
    }
}

// MARK: - A song

private struct SongTokenForm: View {
    let insert: (String) -> Void
    @Environment(SearchIndex.self) private var index
    @State private var query = ""
    @State private var field = "first"
    @State private var found: [SongIndexEntry] = []

    /// Of what is in the field now: the list comes a little after the last letter.
    private func putFirst() {
        let typed = query
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Task { if let song = await index.searchSongs(typed, limit: 1).first, typed == query { put(song) } }
    }

    /// With its author where another one has the title too: the first of them
    /// came onto the slide, whichever was chosen.
    private func put(_ song: SongIndexEntry) {
        let hasNamesake = index.songs.contains { $0.id != song.id && $0.title.caseInsensitiveCompare(song.title) == .orderedSame }
        let author = hasNamesake && !song.author.contains(where: "{}#|".contains) ? song.author : ""
        insert("{{song:\(song.title)\(field == "first" ? "" : "#\(field)")\(author.isEmpty ? "" : "|\(author)")}}")
    }

    var body: some View {
        PopoverFrame(title: String(localized: "Inserează din cântec", comment: "Wizard title"), width: 380) {
            SettingRow(title: String(localized: "Câmp:", comment: "Wizard field label")) {
                Picker(String(localized: "Câmp:", comment: "Wizard field label"), selection: $field) {
                    Text(String(localized: "Primul vers", comment: "Song token field")).tag("first")
                    Text(String(localized: "Titlul", comment: "Song token field")).tag("title")
                    Text(String(localized: "Autorul", comment: "Song token field")).tag("author")
                    Text(String(localized: "Cartea de cântări", comment: "Song token field")).tag("book")
                    Text(String(localized: "Numărul", comment: "Song token field")).tag("number")
                    Text(String(localized: "CCLI", comment: "Song token field")).tag("ccli")
                    Text(String(localized: "Primul slide (text)", comment: "Song token field")).tag("slide1")
                }
                .fixedSize()
            }
            FilterField(text: $query, prompt: String(localized: "Caută cântecul…", comment: "Wizard placeholder"), answersFocusCommand: false, submit: putFirst)
            VStack(spacing: 0) {
                ForEach(found) { song in
                    Button { put(song) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(song.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            if !song.author.isEmpty { Text(song.author).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        // The library is searched once for what was typed, and not each time
        // this is drawn.
        .task(id: query) {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let new = query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : await index.searchSongs(query, limit: 7)
            if !Task.isCancelled { found = new }
        }
    }
}

// MARK: - From a web address

private struct WebTokenForm: View {
    let insert: (String) -> Void
    @State private var kind = "url"
    @State private var address = ""
    @State private var field = ""
    @State private var result: String?
    @State private var isTesting = false

    private var url: URL? {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)), url.scheme?.hasPrefix("http") == true else { return nil }
        return url
    }
    private var path: String { field.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        PopoverFrame(title: String(localized: "Inserează din API sau RSS", comment: "Wizard title"), width: 380) {
            Picker(String(localized: "Inserează din API sau RSS", comment: "Wizard title"), selection: $kind) {
                Text(String(localized: "API (JSON)", comment: "Remote kind")).tag("url")
                Text(String(localized: "RSS / Atom", comment: "Remote kind")).tag("rss")
            }
            .pickerStyle(.segmented).labelsHidden()
            TextField(String(localized: "https://…", comment: "Wizard placeholder"), text: $address).textFieldStyle(.roundedBorder).onSubmit(put)
            TextField(kind == "url" ? String(localized: "Cale în JSON: items.0.title", comment: "Wizard placeholder")
                                    : String(localized: "Câmp: 0.title / 0.description / 0.date", comment: "Wizard placeholder"), text: $field)
                .textFieldStyle(.roundedBorder).onSubmit(put)
            if let result { TokenResult(text: result) }
            HStack(spacing: 8) {
                Button(String(localized: "Testează", comment: "Button"), action: test).buttonStyle(.tile).disabled(isTesting || url == nil)
                if isTesting { ProgressView().controlSize(.small) }
                InsertButton(isReady: url != nil, action: put)
            }
        }
    }

    private func put() {
        if url != nil { insert("{{\(kind):\(address.trimmingCharacters(in: .whitespaces))\(path.isEmpty ? "" : "#\(path)")}}") }
    }

    private func test() {
        guard let url else { return }
        (isTesting, result) = (true, nil)
        let kind = kind, path = path
        Task {
            let value: String? = kind == "url" ? await RemoteContentService.shared.jsonValue(url: url, keypath: path)
                                               : await RemoteContentService.shared.rssValue(url: url, field: path)
            result = value ?? String(localized: "Nimic găsit — verifică URL-ul și calea.", comment: "Wizard test failure")
            isTesting = false
        }
    }
}
