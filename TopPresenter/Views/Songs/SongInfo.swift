//
//  SongInfo.swift
//  TopPresenter
//
//  Everything else that is known about a song. What it has in common with
//  others lists them.
//

import SwiftUI

struct SongInfoButton: View {
    let song: Song
    let version: SongVersion?
    @State private var isOpen = false

    var body: some View {
        Button(String(localized: "About the song", comment: "Button"), systemImage: "info.circle") { isOpen = true }
            .labelStyle(.iconOnly)
            .help(String(localized: "About the song", comment: "Button"))
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { SongInfo(song: song, version: version) { isOpen = false } }
    }
}

private struct SongInfo: View {
    let song: Song
    let version: SongVersion?
    let close: () -> Void
    @Environment(LibraryManager.self) private var library
    @Environment(HistoryStore.self) private var history
    @Environment(AppState.self) private var appState

    var body: some View {
        let language = song.shown(\.language, \.language, in: version), tempo = song.shown(\.tempo, \.tempo, in: version)
        let style = song.shown(\.style, \.style, in: version), licence = song.shown(\.ccliNumber, \.ccliNumber, in: version), capo = song.facts(of: version)?.capo ?? 0
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 9) {
            if let shown = history.summary(forSongKey: song.chordKey) {
                row(String(localized: "Shown", comment: "Field — how often a song was")) {
                    FactButton(String(localized: "\(shown.timesPresented) times, last on \(shown.lastPresented.formatted(date: .abbreviated, time: .omitted))", comment: "How often a song was shown")) {
                        appState.selectedSidebarItem = .history
                    }
                }
            }
            if !language.isEmpty { row(String(localized: "Limbă", comment: "Language")) { lists(.language(language), ofSong: language == song.language) } }
            if !style.isEmpty { row(String(localized: "Stil", comment: "Field")) { lists(.style(style), ofSong: style == song.style) } }
            if !song.themes.isEmpty {
                row(String(localized: "Topics", comment: "Field — what a song is about")) {
                    VStack(alignment: .leading, spacing: 4) { ForEach(song.themes, id: \.self) { lists(.theme($0)) } }
                }
            }
            if !tempo.isEmpty { text(String(localized: "Tempo", comment: "Field"), "\(tempo) BPM") }
            if capo > 0 { text(String(localized: "Capo", comment: "Capo"), "\(capo)") }
            if let version, !version.sections.isEmpty { text(String(localized: "Parts", comment: "Field — how many a song has"), "\(version.sections.count)") }
            if !licence.isEmpty { text("CCLI", licence) }
            if let collection = song.collection, !collection.name.isEmpty {
                row(String(localized: "Collection", comment: "Field")) { button(collection.name) { library.songCollectionFilter = collection.id } }
            }
            if !song.sourceFile.isEmpty { text(String(localized: "Fișierul importat", comment: "Import file tooltip"), song.sourceFile) }
            if let url = song.webURL {
                row(String(localized: "Pe web", comment: "Web link chip")) { Link(url.host() ?? url.absoluteString, destination: url).help(url.absoluteString) }
            }
            if !song.editLog.isEmpty { text(String(localized: "Changed", comment: "Field — date"), song.modifiedDate.formatted(date: .abbreviated, time: .shortened)) }
        }
        .font(.system(size: 13))
        .padding(18)
        .frame(minWidth: 260, maxWidth: 420, alignment: .leading)
    }

    private func row(_ name: String, @ViewBuilder value: () -> some View) -> some View {
        GridRow {
            Text(name).foregroundStyle(Palette.secondary).gridColumnAlignment(.trailing)
            value()
        }
    }
    private func text(_ name: String, _ value: String) -> some View { row(name) { Text(value).textSelection(.enabled) } }
    /// `ofSong`: false for what this arrangement alone says. The list goes by the
    /// song, and this one would not be in it.
    @ViewBuilder private func lists(_ trait: SongTrait, ofSong: Bool = true) -> some View {
        if ofSong { button(trait.label) { library.listSongs(with: trait) } } else { Text(trait.label) }
    }
    private func button(_ name: String, _ list: @escaping () -> Void) -> some View {
        FactButton(name) {
            close()
            list()
        }
    }
}
