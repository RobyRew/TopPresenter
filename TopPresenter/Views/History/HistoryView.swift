//
//  HistoryView.swift
//  TopPresenter
//
//  What was shown to the congregation, how often and when, and what was looked
//  for with ⌘K.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    private enum Page: String, CaseIterable, Identifiable {
        case songs, bible, searches
        var id: String { rawValue }
        var title: String {
            switch self {
            case .songs: String(localized: "Songs", comment: "History tab")
            case .bible: String(localized: "Bible", comment: "History tab")
            case .searches: String(localized: "Căutări", comment: "History tab")
            }
        }
    }

    private struct Log: Sendable {
        var songs: [SongHistorySummary] = []
        var bible: [BibleHistorySummary] = []
        var searches: [SearchHistorySummary] = []
        var isEmpty: Bool { songs.isEmpty && bible.isEmpty && searches.isEmpty }
    }

    @Environment(HistoryStore.self) private var store
    @AppStorage("historyPage") private var page = Page.songs
    /// nil until it has been read.
    @State private var log: Log?
    @State private var query = ""
    @State private var selectedSong: String?
    @State private var bibleOrder = [KeyPathComparator(\BibleHistorySummary.lastPresented, order: .reverse)]
    @State private var searchOrder = [KeyPathComparator(\SearchHistorySummary.lastUsed, order: .reverse)]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                LibrarySearchField(text: $query, placeholder: String(localized: "Filter", comment: "History filter"))
                Picker(String(localized: "Presentation History", comment: "History window title"), selection: $page) {
                    ForEach(Page.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            HistoryRecoveryNote(result: store.recovery)
            if let log {
                if log.isEmpty { empty } else { content(log) }
            } else {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: store.revision) {
            let read = try? await store.read { Log(songs: $0.songSummaries(), bible: $0.bibleSummaries(), searches: $0.searchSummaries()) }
            if !Task.isCancelled { log = read ?? Log() }
        }
        .onLibraryAction(of: .history) { if $0 == .exportHistory { HistoryExport.ask(store) } }
    }

    private var empty: some View {
        ContentUnavailableView(String(localized: "No presentation history yet", comment: "History empty"), systemImage: "clock.arrow.circlepath",
                               description: Text(String(localized: "Songs and Bible verses you present on screen will be tracked here.", comment: "History empty detail")))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func content(_ log: Log) -> some View {
        switch page {
        case .songs: songs(log.songs.filter { matches($0.title) })
        // A row saved as „Geneza 1:1" is found by "geneza" and by "genesis",
        // whichever the operator reads on screen.
        case .bible: bible(log.bible.filter { matches($0.reference, BibleBookLocalization.localizedReference($0.reference), $0.translation) })
        case .searches: searches(log.searches.filter { matches($0.query, $0.lastResultTitle) })
        }
    }

    private func matches(_ texts: String...) -> Bool {
        let words = searchTokens(query)
        guard !words.isEmpty else { return true }
        let text = searchFold(texts.joined(separator: " "))
        return words.allSatisfy(text.contains)
    }

    @ViewBuilder private func nothingFound(_ isEmpty: Bool) -> some View {
        if isEmpty, !query.isEmpty { ContentUnavailableView.search(text: query) }
    }

    // MARK: Songs

    private func songs(_ songs: [SongHistorySummary]) -> some View {
        ResizableSplit(storageKey: "split_history", minLeading: 240, maxFraction: 0.45) {
            List(songs, selection: $selectedSong) { song in
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).lineLimit(1)
                    Text("\(song.timesPresented)× · \(song.lastPresented.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .tag(song.songKey)
            }
            .overlay { nothingFound(songs.isEmpty) }
        } trailing: {
            if let song = songs.first(where: { $0.songKey == selectedSong }) {
                SongHistoryPane(song: song)
            } else {
                ContentUnavailableView(String(localized: "Select a song to see its history", comment: "History placeholder"), systemImage: "music.note")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: Bible

    private func bible(_ rows: [BibleHistorySummary]) -> some View {
        Table(rows.sorted(using: bibleOrder), sortOrder: $bibleOrder) {
            // Kept in the translation's language, read in the app's.
            TableColumn(String(localized: "Reference", comment: "History column"), value: \.reference) {
                Text(BibleBookLocalization.localizedReference($0.reference))
            }
            TableColumn(String(localized: "Translation", comment: "History column"), value: \.translation) { Text($0.translation) }.width(110)
            TableColumn(String(localized: "Times", comment: "History column"), value: \.timesPresented) { Text("\($0.timesPresented)×").monospacedDigit() }.width(70)
            TableColumn(String(localized: "Shows", comment: "History column"), value: \.shows) { Text("\($0.shows)").monospacedDigit() }.width(70)
            TableColumn(String(localized: "Last presented", comment: "History column"), value: \.lastPresented) {
                Text($0.lastPresented.formatted(date: .abbreviated, time: .shortened))
            }
        }
        .overlay { nothingFound(rows.isEmpty) }
    }

    // MARK: ⌘K searches

    private func searches(_ rows: [SearchHistorySummary]) -> some View {
        Table(rows.sorted(using: searchOrder), sortOrder: $searchOrder) {
            TableColumn(String(localized: "Căutare", comment: "History column"), value: \.query)
            TableColumn(String(localized: "De câte ori", comment: "History column"), value: \.count) { Text("\($0.count)×").monospacedDigit() }.width(90)
            TableColumn(String(localized: "Ultima dată", comment: "History column"), value: \.lastUsed) {
                Text($0.lastUsed.formatted(date: .abbreviated, time: .shortened))
            }
            .width(170)
            TableColumn(String(localized: "Deschis", comment: "History column"), value: \.lastResultTitle) { row in
                if !row.lastResultTitle.isEmpty {
                    Label(row.lastResultTitle, systemImage: Self.symbol(of: row.lastResultKind)).lineLimit(1)
                }
            }
        }
        .overlay { nothingFound(rows.isEmpty) }
    }

    private static func symbol(of kind: String) -> String {
        switch kind {
        case "song": "music.note"
        case "verse": "text.quote"
        case "reference": "book"
        case "media": "photo.on.rectangle"
        case "session": "list.bullet.rectangle"
        default: "magnifyingglass"
        }
    }
}

/// One song: how often, in which services, which of its slides.
private struct SongHistoryPane: View {
    let song: SongHistorySummary
    @Environment(HistoryStore.self) private var store
    @State private var detail = SongHistoryDetail()

    private struct Request: Equatable { let key: String; let revision: Int }

    var body: some View {
        Form {
            Section(song.title) {
                LabeledContent(String(localized: "times presented", comment: "History stat"), value: "\(song.timesPresented)")
                LabeledContent(String(localized: "verse shows", comment: "History stat"), value: "\(song.verseShows)")
                LabeledContent(String(localized: "Prima dată", comment: "History — first time shown"), value: song.firstPresented.formatted(date: .long, time: .shortened))
                LabeledContent(String(localized: "Ultima dată", comment: "History column"), value: song.lastPresented.formatted(date: .long, time: .shortened))
            }
            Section(String(localized: "Sessions", comment: "History")) {
                ForEach(detail.services) { service in
                    LabeledContent(service.date.formatted(date: .long, time: .shortened)) {
                        Text(String(localized: "\(service.slides) slides", comment: "Slide count"))
                    }
                }
            }
            Section(String(localized: "Per-verse", comment: "History")) {
                ForEach(detail.slides) { LabeledContent($0.label, value: "\($0.count)×") }
            }
        }
        .formStyle(.grouped)
        .monospacedDigit()
        .task(id: Request(key: song.songKey, revision: store.revision)) {
            let key = song.songKey
            if let read = try? await store.read({ $0.detail(ofSongKey: key) }), !Task.isCancelled { detail = read }
        }
    }
}

/// The history is not the library: when its file does not open, only this
/// screen has something to say about it.
private struct HistoryRecoveryNote: View {
    let result: StoreRecovery.Result

    var body: some View {
        if !result.isClean {
            HStack(spacing: 10) {
                Label(text, systemImage: "exclamationmark.triangle").font(.callout)
                Spacer(minLength: 8)
                if let folder = result.recoveredFolder {
                    Button(String(localized: "Show in Finder", comment: "Button")) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(.yellow.opacity(0.12))
            Divider()
        }
    }

    private var text: String {
        switch result {
        case .opened, .returnedDidNotOpen: ""       // the history is never asked back
        case .openedAfterMovingSidecars: String(localized: "Ultimele intrări din istoric ar putea lipsi.", comment: "History recovery")
        case .startedFreshAfterQuarantine: String(localized: "Istoricul vechi nu a putut fi deschis și a fost păstrat deoparte. Acesta este unul nou.", comment: "History recovery")
        case .madeByNewerBuild: String(localized: "Istoricul este de la o versiune mai nouă și a rămas neatins. Ce proiectezi acum nu rămâne în el.", comment: "History recovery")
        case .inMemoryFallback: String(localized: "Istoricul nu poate fi scris pe disc: ce proiectezi acum nu rămâne în el.", comment: "History recovery")
        }
    }
}

enum HistoryExport {
    /// The kind of file is chosen in the panel, next to its name.
    static func ask(_ store: HistoryStore) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText, .json]
        panel.showsContentTypes = true
        panel.nameFieldStringValue = "TopPresenter-History"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let asTable = url.pathExtension.lowercased() != "json"
        Task {
            do {
                try await store.read { log in
                    let text = asTable ? HistoryExportService.eventsCSV(log.events()) : try HistoryExportService.json(log)
                    try text.write(to: url, atomically: true, encoding: .utf8)
                }
                AppNotices.shared.done(String(localized: "Istoricul a fost exportat", comment: "Notice"), url.lastPathComponent)
            } catch {
                AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
            }
        }
    }
}
