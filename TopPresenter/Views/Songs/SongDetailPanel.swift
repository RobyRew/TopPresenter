//
//  SongDetailPanel.swift
//  TopPresenter
//
//  The selected song: its facts, arrangements and slides.
//

import SwiftData
import SwiftUI

struct SongDetailPanel: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(HistoryStore.self) private var historyStore
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        if let song = libraryManager.selectedSong {
            let version = libraryManager.selectedSongVersion ?? song.activeVersion
            VStack(spacing: 0) {
                header(song: song, version: version)
                Divider()
                SongSlideFilmstrip(song: song, version: version)
            }
        } else {
            ContentUnavailableView(String(localized: "Selectează un cântec", comment: "Placeholder"), systemImage: "music.note",
                                   description: Text(String(localized: "Slide-urile lui apar aici.", comment: "Placeholder message")))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func header(song: Song, version: SongVersion?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                // Left column: Title · Book (middle) · Artist (max half width).
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(song.title).font(.title3.bold()).lineLimit(2)
                        if song.verified {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                                .help(String(localized: "Verificat", comment: "Verified"))
                        }
                    }
                    if let sb = song.songbook {
                        plainButton(sb.name + (song.songbookNumber.isEmpty ? "" : " #\(song.songbookNumber)"), finds: sb.name, font: .caption) {
                            libraryManager.listSongs(with: .songbook(sb.name))
                        }
                    }
                    if !song.author.isEmpty {
                        plainButton(song.author, finds: song.author, font: .subheadline) {
                            libraryManager.songTrait = nil
                            libraryManager.songLibraryQuery = song.author
                        }
                            .lineLimit(1).truncationMode(.tail)
                            .frame(maxWidth: 280, alignment: .leading)   // artist ≈ half the panel
                    }
                }
                Spacer(minLength: 8)
                // Right column: presentation history on top, key/chords, then Edit (lower).
                VStack(alignment: .trailing, spacing: 6) {
                    if let h = songHistory(song) {
                        Button { appState.selectedSidebarItem = .history } label: {
                            Label {
                                Text(String(localized: "Prezentat \(h.timesPresented)×", comment: "History chip"))
                                    + Text(verbatim: " · \(h.lastPresented.formatted(date: .abbreviated, time: .omitted))")
                            } icon: { Image(systemName: "clock.arrow.circlepath") }
                        }
                        .buttonStyle(.accessoryBar)
                        .help(String(localized: "Deschide istoricul prezentărilor", comment: "History tooltip"))
                    }
                    if songHasChords(song) {
                        SongChordControl(song: song, version: version)
                    } else if let key = version?.key, !key.isEmpty {
                        fact(String(localized: "Ton: \(key)", comment: "Key"))
                    }
                    // Without `selectSong`: the song IS the selected one, and
                    // that puts the pane back on its original arrangement.
                    Button(String(localized: "Editează", comment: "Edit button"), systemImage: "pencil") {
                        libraryManager.editSong(song, version: version)
                    }
                    .help(String(localized: "Editează cântecul", comment: "Edit tooltip"))
                }
            }
            if song.sortedVersions.count > 1 {
                HStack(spacing: 6) {
                    Picker("", selection: Binding(
                        get: { (libraryManager.selectedSongVersion ?? song.activeVersion)?.id },
                        set: { id in
                            if let id, let v = song.versions.first(where: { $0.id == id }) {
                                libraryManager.selectSongVersion(v)
                            }
                        }
                    )) {
                        ForEach(song.sortedVersions) { v in
                            Text(verbatim: (v.id == song.activeVersion?.id ? "★ " : "") + v.shownName)
                                .tag(Optional(v.id))
                        }
                    }
                    .labelsHidden().fixedSize()

                    // Mark the shown version as ORIGINAL — the default that gets
                    // presented, searched first and exported as "original": true.
                    let shown = libraryManager.selectedSongVersion ?? song.activeVersion
                    let isOriginal = shown?.id == song.activeVersion?.id
                    Button {
                        guard let shown, !SongEditing.refusesChange(of: song.id) else { return }
                        // An import may have added an arrangement meanwhile.
                        modelContext.currentSong(song.id)
                        SongFacts.fillOriginal(of: song)
                        SongFacts.makeOriginal(shown, of: song)
                        ImportService.applyOriginalVersionChange(for: song, modelContext: modelContext)
                    } label: {
                        Image(systemName: isOriginal ? "star.fill" : "star")
                            .foregroundStyle(isOriginal ? .yellow : .secondary)
                    }
                    .buttonStyle(.borderless)
                    .disabled(isOriginal)
                    .help(isOriginal
                          ? String(localized: "Versiunea originală (implicită)", comment: "Tooltip")
                          : String(localized: "Marchează ca original — devine versiunea implicită", comment: "Tooltip"))
                }
            }

            // Quick song facts — most chips search for more songs with that value.
            infoRow(song: song, version: version)
        }
        .padding(.horizontal).padding(.vertical, 8)
    }

    /// A compact row of song facts shown above the slides. Tag-like chips are
    /// clickable and list the songs that have the same; source file + web link are special.
    @ViewBuilder
    private func infoRow(song: Song, version: SongVersion?) -> some View {
        let tempo = (version?.tempo.isEmpty == false ? version?.tempo : nil) ?? (song.tempo.isEmpty ? nil : song.tempo)
        let lang = (version?.language.isEmpty == false ? version?.language : nil) ?? (song.language.isEmpty ? nil : song.language)
        let sectionCount = version?.sections.count ?? 0
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                if !song.sourceFile.isEmpty {
                    fact(song.sourceFile, systemImage: "doc.text").help(String(localized: "Fișierul importat", comment: "Import file tooltip"))
                } else if let collection = song.collection, !collection.name.isEmpty {
                    chip(collection.name, systemImage: "tray.and.arrow.down") { libraryManager.songCollectionFilter = collection.id }
                }
                if let url = song.webURL {
                    Link(destination: url) { Label(String(localized: "Pe web", comment: "Web link chip"), systemImage: "link") }
                        .buttonStyle(.accessoryBar).help(url.absoluteString)
                }
                if !song.ccliNumber.isEmpty { fact("CCLI \(song.ccliNumber)") }
                if let tempo { fact("\(tempo) BPM") }
                if let lang { chip(.language(lang)) }
                if !song.style.isEmpty { chip(.style(song.style)) }
                if sectionCount > 0 { fact(String(localized: "\(sectionCount) secțiuni", comment: "Section count")) }
                ForEach(song.themes.prefix(5), id: \.self) { chip(.theme($0)) }
                if !song.editLog.isEmpty {
                    fact(String(localized: "Modificat \(song.modifiedDate.formatted(date: .abbreviated, time: .omitted))", comment: "Modified date"))
                }
            }
        }
    }

    /// A fact that lists the other songs which have it.
    private func chip(_ trait: SongTrait) -> some View {
        chip(trait.label, systemImage: "line.3.horizontal.decrease") { libraryManager.listSongs(with: trait) }
    }

    private func chip(_ label: String, systemImage: String, list: @escaping () -> Void) -> some View {
        Button { list() } label: { Label(label, systemImage: systemImage).lineLimit(1) }
            .buttonStyle(.accessoryBar)
            .help(String(localized: "Caută cântece cu „\(label)”", comment: "Search-by-chip tooltip"))
    }

    /// The author and the book in the title block: text that does the same.
    private func plainButton(_ text: String, finds what: String, font: Font, list: @escaping () -> Void) -> some View {
        Button { list() } label: {
            Text(text).font(font).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help(String(localized: "Caută „\(what)”", comment: "Search tooltip"))
    }

    /// This song's presentation-history summary (nil if never presented).
    private func songHistory(_ song: Song) -> SongHistorySummary? {
        historyStore.summary(forSongKey: song.chordKey)
    }

    private func fact(_ text: String, systemImage: String? = nil) -> some View { Badge(text, systemImage: systemImage) }
}
