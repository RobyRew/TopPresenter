//
//  SlideTokenToolbar.swift
//  TopPresenter
//
//  Puts live data into a slide: a passage, a song, the date, a web address.
//

import SwiftUI

// MARK: - „Inserează date” toolbar (token wizards — no hand-written syntax)

struct SlideTokenToolbar: View {
    /// Called with the composed token text, e.g. `{{bible:Ioan 3:16}}`.
    let insert: (String) -> Void

    @Environment(SearchIndex.self) private var index

    @State private var showBible = false
    @State private var showSong = false
    @State private var showRemote = false

    var body: some View {
        HStack(spacing: 8) {
            Label(String(localized: "Inserează date:", comment: "Token toolbar label"), systemImage: "bolt.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(appAccent)
                .labelStyle(.titleAndIcon)

            wizardButton(String(localized: "Verset", comment: "Token kind"), icon: "book.fill", flag: $showBible)
                .popover(isPresented: $showBible, arrowEdge: .bottom) {
                    BibleTokenWizard(insert: wrapInsert($showBible))
                }
            wizardButton(String(localized: "Cântec", comment: "Token kind"), icon: "music.note", flag: $showSong)
                .popover(isPresented: $showSong, arrowEdge: .bottom) {
                    SongTokenWizard(insert: wrapInsert($showSong))
                }

            Menu {
                Button(String(localized: "Data completă (duminică, 21 iulie 2026)", comment: "Date token")) { insert("{{date}}") }
                Button(String(localized: "Data scurtă (21.07.2026)", comment: "Date token")) { insert("{{date:dd.MM.yyyy}}") }
                Button(String(localized: "Ziua săptămânii", comment: "Date token")) { insert("{{date:EEEE}}") }
                Button(String(localized: "Ora (10:30)", comment: "Time token")) { insert("{{time}}") }
            } label: {
                Label(String(localized: "Dată/Oră", comment: "Token kind"), systemImage: "calendar")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            wizardButton(String(localized: "API/RSS", comment: "Token kind"), icon: "antenna.radiowaves.left.and.right", flag: $showRemote)
                .popover(isPresented: $showRemote, arrowEdge: .bottom) {
                    RemoteTokenWizard(insert: wrapInsert($showRemote))
                }

            Spacer()
        }
        .font(.caption)
    }

    private func wizardButton(_ title: String, icon: String, flag: Binding<Bool>) -> some View {
        Button {
            flag.wrappedValue = true
        } label: {
            Label(title, systemImage: icon)
        }
        .controlSize(.small)
    }

    private func wrapInsert(_ flag: Binding<Bool>) -> (String) -> Void {
        { token in
            insert(token)
            flag.wrappedValue = false
        }
    }
}

// MARK: Verse wizard — live parse preview over the ACTIVE translation

private struct BibleTokenWizard: View {
    let insert: (String) -> Void

    @Environment(SearchIndex.self) private var index
    @State private var reference = ""
    @State private var field = "text"

    private var resolved: String? {
        BibleTokenProvider.resolve(reference: reference, field: field,
                                   books: index.books, verses: index.verses)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Inserează un pasaj", comment: "Wizard title"))
                .font(.headline)
            TextField(String(localized: "Ioan 3:16-18, Psalmi 23…", comment: "Wizard placeholder"), text: $reference)
                .textFieldStyle(.roundedBorder)
                .frame(width: 280)
            Picker("", selection: $field) {
                Text(String(localized: "Textul", comment: "Bible token field")).tag("text")
                Text(String(localized: "Referința", comment: "Bible token field")).tag("ref")
                Text(String(localized: "Text + referință", comment: "Bible token field")).tag("full")
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let resolved {
                Text(resolved)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .frame(width: 280, alignment: .leading)
            } else if !reference.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(String(localized: "Referință nerecunoscută.", comment: "Wizard note"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Button(String(localized: "Inserează", comment: "Button")) {
                let f = field == "text" ? "" : "#\(field)"
                insert("{{bible:\(reference.trimmingCharacters(in: .whitespaces))\(f)}}")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(resolved == nil)
        }
        .padding(14)
    }
}

// MARK: Song wizard — index search + field choice

private struct SongTokenWizard: View {
    let insert: (String) -> Void

    @Environment(SearchIndex.self) private var index
    @State private var query = ""
    @State private var field = "first"

    private var matches: [SongIndexEntry] {
        index.searchSongs(query, limit: 8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Inserează din cântec", comment: "Wizard title"))
                .font(.headline)
            TextField(String(localized: "Caută cântecul…", comment: "Wizard placeholder"), text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
            Picker(String(localized: "Câmp:", comment: "Wizard field label"), selection: $field) {
                Text(String(localized: "Primul vers", comment: "Song token field")).tag("first")
                Text(String(localized: "Titlul", comment: "Song token field")).tag("title")
                Text(String(localized: "Autorul", comment: "Song token field")).tag("author")
                Text(String(localized: "Cartea de cântări", comment: "Song token field")).tag("book")
                Text(String(localized: "Numărul", comment: "Song token field")).tag("number")
                Text(String(localized: "CCLI", comment: "Song token field")).tag("ccli")
                Text(String(localized: "Primul slide (text)", comment: "Song token field")).tag("slide1")
            }

            VStack(alignment: .leading, spacing: 2) {
                ForEach(matches) { entry in
                    Button {
                        let f = field == "first" ? "" : "#\(field)"
                        insert("{{song:\(entry.title)\(f)}}")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "music.note").font(.caption2).foregroundStyle(appAccent)
                            Text(entry.title).lineLimit(1)
                            if !entry.author.isEmpty {
                                Text(entry.author).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .font(.callout)
            .frame(width: 300, alignment: .leading)
        }
        .padding(14)
    }
}

// MARK: API/RSS wizard — with an inline „Testează” fetch

private struct RemoteTokenWizard: View {
    let insert: (String) -> Void

    @State private var kind = "url"
    @State private var address = ""
    @State private var field = ""
    @State private var testResult: String?
    @State private var isTesting = false

    private var token: String {
        let f = field.trimmingCharacters(in: .whitespaces)
        return "{{\(kind):\(address.trimmingCharacters(in: .whitespaces))\(f.isEmpty ? "" : "#\(f)")}}"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Inserează din API sau RSS", comment: "Wizard title"))
                .font(.headline)
            Picker("", selection: $kind) {
                Text(String(localized: "API (JSON)", comment: "Remote kind")).tag("url")
                Text(String(localized: "RSS / Atom", comment: "Remote kind")).tag("rss")
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            TextField(String(localized: "https://…", comment: "Wizard placeholder"), text: $address)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
            TextField(kind == "url"
                      ? String(localized: "Cale în JSON: items.0.title", comment: "Wizard placeholder")
                      : String(localized: "Câmp: 0.title / 0.description / 0.date", comment: "Wizard placeholder"),
                      text: $field)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)

            HStack(spacing: 8) {
                Button {
                    runTest()
                } label: {
                    if isTesting {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label(String(localized: "Testează", comment: "Button"), systemImage: "bolt.badge.checkmark")
                    }
                }
                .controlSize(.small)
                .disabled(isTesting || URL(string: address)?.scheme?.hasPrefix("http") != true)

                Button(String(localized: "Inserează", comment: "Button")) {
                    insert(token)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(URL(string: address)?.scheme?.hasPrefix("http") != true)
            }

            if let testResult {
                Text(testResult)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .frame(width: 320, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
        .padding(14)
    }

    private func runTest() {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)) else { return }
        isTesting = true
        testResult = nil
        let kind = kind
        let f = field.trimmingCharacters(in: .whitespaces)
        Task {
            let value: String? = kind == "url"
                ? await RemoteContentService.shared.jsonValue(url: url, keypath: f)
                : await RemoteContentService.shared.rssValue(url: url, field: f)
            testResult = value ?? String(localized: "Nimic găsit — verifică URL-ul și calea.", comment: "Wizard test failure")
            isTesting = false
        }
    }
}
