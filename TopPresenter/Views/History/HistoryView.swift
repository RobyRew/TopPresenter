//
//  HistoryView.swift
//  TopPresenter
//
//  What was on the screen and when: by day, by song, by passage, and what was
//  searched for.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    private enum Page: String, CaseIterable, Identifiable {
        case days, songs, bible, searches
        var id: String { rawValue }
        var title: String {
            switch self {
            case .days: String(localized: "Days", comment: "History tab")
            case .songs: String(localized: "Songs", comment: "History tab")
            case .bible: String(localized: "Bible", comment: "History tab")
            case .searches: String(localized: "Căutări", comment: "History tab")
            }
        }
        /// Over the page. The window is already called "History".
        var heading: String {
            switch self {
            case .days: String(localized: "What was shown", comment: "Heading — history by day")
            case .songs: String(localized: "Songs that were shown", comment: "Heading — history")
            case .bible: String(localized: "Passages that were shown", comment: "Heading — history")
            case .searches: String(localized: "What was searched for", comment: "Heading — history")
            }
        }
    }

    private enum Period: String, CaseIterable, Identifiable {
        case month, quarter, year, all
        var id: String { rawValue }
        var title: String {
            switch self {
            case .month: String(localized: "Last 30 days", comment: "History period")
            case .quarter: String(localized: "Last 3 months", comment: "History period")
            case .year: String(localized: "Last 12 months", comment: "History period")
            case .all: String(localized: "All days", comment: "History period")
            }
        }
        var start: Date {
            let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
            return switch self {
            case .month: calendar.date(byAdding: .day, value: -30, to: today) ?? .distantPast
            case .quarter: calendar.date(byAdding: .month, value: -3, to: today) ?? .distantPast
            case .year: calendar.date(byAdding: .year, value: -1, to: today) ?? .distantPast
            case .all: .distantPast
            }
        }
    }

    private struct Log: Sendable {
        var days: [HistoryOccasion] = []
        var songs: [SongHistorySummary] = []
        var bible: [BibleHistorySummary] = []
        var searches: [SearchHistorySummary] = []
        /// The time it was read for: with "Show all" pressed, the empty list of
        /// thirty days was taken for that of all time until that one was read.
        var period = Period.all
        var isEmpty: Bool { days.isEmpty && searches.isEmpty }
    }

    private struct Request: Equatable { let revision: Int, period: Period }

    @Environment(HistoryStore.self) private var store
    @AppStorage("historyPage") private var page = Page.days
    @AppStorage("historyPeriod") private var period = Period.all
    /// nil until it has been read.
    @State private var log: Log?
    @State private var query = ""
    @State private var openSong: String?
    @State private var songOrder = [KeyPathComparator(\SongHistorySummary.lastPresented, order: .reverse)]
    @State private var bibleOrder = [KeyPathComparator(\BibleHistorySummary.lastPresented, order: .reverse)]
    @State private var searchOrder = [KeyPathComparator(\SearchHistorySummary.lastUsed, order: .reverse)]

    var body: some View {
        Group {
            if let log, log.isEmpty, log.period == .all {
                VStack(spacing: 0) {
                    HistoryRecoveryNote(result: store.recovery)
                    EmptyStage(title: String(localized: "Nothing was shown yet", comment: "History empty"),
                               text: String(localized: "The songs and verses you show are kept here with their day, for looking back and for licence reports.", comment: "History empty detail"),
                               systemImage: "clock.arrow.circlepath")
                }
                .background(Palette.stage)
            } else if let song = log?.songs.first(where: { $0.songKey == openSong }) {
                SongHistoryPage(song: song) { openSong = nil }
            } else {
                Stage { header } content: { _ in
                    VStack(spacing: 0) {
                        HistoryRecoveryNote(result: store.recovery)
                        if let log { content(log) } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    }
                }
            }
        }
        .task(id: Request(revision: store.revision, period: period)) {
            let start = period.start
            let read = try? await store.read { Log(days: $0.occasions(since: start), songs: $0.songSummaries(since: start), bible: $0.bibleSummaries(since: start), searches: $0.searchSummaries()) }
            guard !Task.isCancelled else { return }
            var new = read ?? Log()
            new.period = period
            log = new
        }
        .onLibraryAction(of: .history) { if $0 == .exportHistory { export() } }
    }

    private var header: some View {
        StageHeader(title: page.heading) {
            Picker(String(localized: "Presentation History", comment: "History window title"), selection: $page) { ForEach(Page.allCases) { Text($0.title).tag($0) } }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
        } actions: {
            // Searches are kept as counts, without a day for each.
            if page != .searches {
                Button(String(localized: "Export…", comment: "Menu item"), action: export)
                Menu {
                    Picker(String(localized: "Period", comment: "Picker"), selection: $period) { ForEach(Period.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
                } label: { MenuLabel(period.title) }
                    .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
            }
        } tile: {
            FilterField(text: $query, prompt: String(localized: "Filter", comment: "History filter")).frame(width: 200)
        }
    }

    @ViewBuilder private func content(_ log: Log) -> some View {
        switch page {
        case .days:
            let days = log.days.compactMap(filtered)
            DaysList(days: days, openSong: open).overlay { if days.isEmpty { nothing } }
        case .songs: songs(log.songs.filter { matches($0.title) })
        // A row saved as „Geneza 1:1" is found by "geneza" and by "genesis",
        // whichever the operator reads on screen.
        case .bible: bible(log.bible.filter { matches($0.reference, BibleBookLocalization.localizedReference($0.reference), $0.translation) })
        case .searches: searches(log.searches.filter { matches($0.query, $0.lastResultTitle) })
        }
    }

    /// Why the page is empty, and the way back: the words of the filter, the
    /// time that is chosen, or there is nothing yet. "Show all" emptied a field
    /// that was empty.
    @ViewBuilder private var nothing: some View {
        Group {
            if !searchTokens(query).isEmpty {
                NothingFound { query = "" }
            } else if log?.period != .all, page != .searches {
                NothingFound(title: String(localized: "Nothing in this time", comment: "Empty list — history")) { period = .all }
            } else {
                Text(String(localized: "Nothing here yet", comment: "Empty list — history")).font(.system(size: 13)).foregroundStyle(Palette.secondary).padding(16).frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.top, 60)
    }

    private func open(_ song: String) { openSong = song }

    private func export() { HistoryExport.ask(store, since: period.start, named: period == .all ? "" : period.title) }

    /// Of a day only what is looked for; nil: nothing of it is.
    private func filtered(_ day: HistoryOccasion) -> HistoryOccasion? {
        guard !searchTokens(query).isEmpty else { return day }
        let items = day.items.filter { matches($0.title, BibleBookLocalization.localizedReference($0.title)) }
        return items.isEmpty ? nil : HistoryOccasion(id: day.id, start: day.start, end: day.end, items: items)
    }

    private func matches(_ texts: String...) -> Bool {
        let words = searchTokens(query)
        guard !words.isEmpty else { return true }
        let text = searchFold(texts.joined(separator: " "))
        return words.allSatisfy(text.contains)
    }

    // MARK: - The tables

    private func songs(_ rows: [SongHistorySummary]) -> some View {
        Table(rows.sorted(using: songOrder), selection: Binding(get: { openSong }, set: { openSong = $0 }), sortOrder: $songOrder) {
            TableColumn(String(localized: "Song", comment: "History column"), value: \.title) { Text($0.title).fontWeight(.medium) }
            TableColumn(String(localized: "Times", comment: "History column"), value: \.timesPresented) { number($0.timesPresented) }.width(70)
            TableColumn(String(localized: "Slides", comment: "History column"), value: \.verseShows) { number($0.verseShows) }.width(70)
            TableColumn(String(localized: "First time", comment: "History column"), value: \.firstPresented) { day($0.firstPresented) }.width(130)
            TableColumn(String(localized: "Last time", comment: "History column"), value: \.lastPresented) { day($0.lastPresented) }.width(130)
        }
        .modifier(HistoryTable()).overlay { if rows.isEmpty { nothing } }
    }

    private func bible(_ rows: [BibleHistorySummary]) -> some View {
        Table(rows.sorted(using: bibleOrder), sortOrder: $bibleOrder) {
            TableColumn(String(localized: "Reference", comment: "History column"), value: \.reference) { Text(BibleBookLocalization.localizedReference($0.reference)).fontWeight(.medium) }
            TableColumn(String(localized: "Translation", comment: "History column"), value: \.translation) { Text($0.translation).foregroundStyle(Palette.secondary) }.width(120)
            TableColumn(String(localized: "Times", comment: "History column"), value: \.timesPresented) { number($0.timesPresented) }.width(70)
            TableColumn(String(localized: "Slides", comment: "History column"), value: \.shows) { number($0.shows) }.width(70)
            TableColumn(String(localized: "Last time", comment: "History column"), value: \.lastPresented) { day($0.lastPresented) }.width(130)
        }
        .modifier(HistoryTable()).overlay { if rows.isEmpty { nothing } }
    }

    private func searches(_ rows: [SearchHistorySummary]) -> some View {
        Table(rows.sorted(using: searchOrder), sortOrder: $searchOrder) {
            TableColumn(String(localized: "Căutare", comment: "History column"), value: \.query) { Text($0.query).fontWeight(.medium) }
            TableColumn(String(localized: "Opened", comment: "History column — what was opened after a search"), value: \.lastResultTitle) { row in
                if !row.lastResultTitle.isEmpty { Label(row.lastResultTitle, systemImage: Self.symbol(of: row.lastResultKind)).foregroundStyle(Palette.secondary) }
            }
            TableColumn(String(localized: "Times", comment: "History column"), value: \.count) { number($0.count) }.width(70)
            TableColumn(String(localized: "Last time", comment: "History column"), value: \.lastUsed) { day($0.lastUsed) }.width(130)
        }
        .modifier(HistoryTable()).overlay { if rows.isEmpty { nothing } }
    }

    private func number(_ value: Int) -> some View { Text(verbatim: "\(value)").monospacedDigit() }
    private func day(_ date: Date) -> some View { Text(date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(Palette.secondary).help(date.formatted(date: .complete, time: .shortened)) }

    private static func symbol(of kind: String) -> String {
        switch kind {
        case "song": "music.note"
        case "verse": "text.quote"
        case "reference": "book"
        case "media": "photo.on.rectangle"
        case "session": "calendar"
        default: "magnifyingglass"
        }
    }
}

private struct HistoryTable: ViewModifier {
    func body(content: Content) -> some View {
        content
            .tableStyle(.inset(alternatesRowBackgrounds: false)).scrollContentBackground(.hidden)
            .font(.system(size: 13)).lineLimit(1)
    }
}

// MARK: - By day

private struct DaysList: View {
    let days: [HistoryOccasion]
    let openSong: (String) -> Void
    @Environment(\.stageInset) private var inset

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(day.start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())).font(.system(size: 15, weight: .semibold))
                            // Of one thing the row says it, unless the day is here twice.
                            if day.items.count > 1 || days.contains(where: { $0.id != day.id && Calendar.current.isDate($0.start, inSameDayAs: day.start) }) { Text(hours(day)).font(.system(size: 12)).foregroundStyle(Palette.secondary) }
                        }
                        VStack(spacing: 0) {
                            ForEach(day.items) { item in
                                row(item)
                                if item.id != day.items.last?.id { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 46) }
                            }
                        }
                        .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
                    }
                }
            }
            .padding(.horizontal, inset).padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hours(_ day: HistoryOccasion) -> String {
        let start = day.start.formatted(date: .omitted, time: .shortened), end = day.end.formatted(date: .omitted, time: .shortened)
        return start == end ? start : "\(start) – \(end)"
    }

    private func row(_ item: HistoryOccasion.Item) -> some View {
        Button { if item.kind == .song { openSong(item.key) } } label: {
            HStack(spacing: 10) {
                KindIcon(systemImage: item.kind == .song ? "music.note" : item.kind == .verses ? "book" : "text.below.photo")
                Text(title(item)).font(.system(size: 13, weight: .medium))
                if !item.detail.isEmpty { Text(item.detail).font(.system(size: 12)).foregroundStyle(Palette.secondary) }
                Spacer(minLength: 8)
                Text(String(localized: "\(item.slides) slides", comment: "Slide count")).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary)
                Text(item.time.formatted(date: .omitted, time: .shortened)).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary).frame(width: 64, alignment: .trailing)
            }
            .lineLimit(1)
            .padding(.horizontal, 10).frame(height: 40).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(item.kind == .song)
    }

    private func title(_ item: HistoryOccasion.Item) -> String {
        guard item.kind == .verses else { return item.title.isEmpty ? String(localized: "Own slides", comment: "Row — the slides written in the app") : item.title }
        let verses = item.verses.lowerBound == item.verses.upperBound ? "\(item.verses.lowerBound)" : "\(item.verses.lowerBound)-\(item.verses.upperBound)"
        return BibleBookLocalization.localizedReference("\(item.title):\(verses)")
    }
}

// MARK: - One song

private struct SongHistoryPage: View {
    let song: SongHistorySummary
    let close: () -> Void
    @Environment(HistoryStore.self) private var store
    @Environment(LibraryManager.self) private var library
    @Environment(AppState.self) private var appState
    @State private var detail = SongHistoryDetail()

    private struct Request: Equatable { let key: String; let revision: Int }

    /// Of all time, like the lists under it: `song` is of the time that is
    /// chosen on the page before.
    private var whole: SongHistorySummary { store.summary(forSongKey: song.songKey) ?? song }

    var body: some View {
        Stage { header } content: { width in
            ScrollView {
                let layout = width > 640 ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
                layout {
                    block(String(localized: "When", comment: "Heading — the days a song was shown")) {
                        ForEach(detail.services) { service in
                            line(service.date.formatted(date: .long, time: .shortened), String(localized: "\(service.slides) slides", comment: "Slide count"))
                        }
                    }
                    block(String(localized: "Which slides", comment: "Heading — how often each slide of a song was shown")) {
                        let most = detail.slides.map(\.count).max() ?? 1
                        ForEach(detail.slides) { slide in
                            line(slide.label, "\(slide.count)×")
                                .background(alignment: .leading) {
                                    GeometryReader { Rectangle().fill(Color.primary.opacity(0.06)).frame(width: $0.size.width * CGFloat(slide.count) / CGFloat(most)) }
                                }
                        }
                    }
                }
                .padding(24)
            }
        }
        .monospacedDigit()
        .task(id: Request(key: song.songKey, revision: store.revision)) {
            let key = song.songKey
            if let read = try? await store.read({ $0.detail(ofSongKey: key) }), !Task.isCancelled { detail = read }
        }
    }

    private var header: some View {
        StageHeader(title: song.title) {
            BackButton(title: String(localized: "History", comment: "Title of the page"), action: close)
            FactLine(String(localized: "\(whole.timesPresented) times", comment: "How often a song was shown"),
                     String(localized: "\(whole.verseShows) slides", comment: "Slide count"),
                     String(localized: "first on \(whole.firstPresented.formatted(date: .abbreviated, time: .omitted))", comment: "Fact — of a song in the history")).padding(.leading, 8)
        } actions: {
            EmptyView()
        } tile: {
            Button(String(localized: "Find it in Songs", comment: "Button — from the history to the library")) {
                library.songTrait = nil
                library.songCollectionFilter = nil
                library.songLibraryQuery = song.title
                appState.selectedSidebarItem = .songs
            }
            .buttonStyle(.smallTile)
        }
    }

    private func block(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold))
            VStack(spacing: 1) { rows() }
                .background(Palette.raised).clipShape(.rect(cornerRadius: Corner.card, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).lineLimit(1)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(Palette.secondary)
        }
        .font(.system(size: 13)).padding(.horizontal, 12).frame(height: 34)
    }
}
private struct HistoryRecoveryNote: View {
    let result: StoreRecovery.Result

    var body: some View {
        if !result.isClean {
            HStack(spacing: 10) {
                Label(text, systemImage: "exclamationmark.triangle").font(.system(size: 13))
                Spacer(minLength: 8)
                if let folder = result.recoveredFolder {
                    Button(String(localized: "Show in Finder", comment: "Button")) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Palette.warning.opacity(0.12))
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
    /// `start`: of the time that is chosen on the page. A report for one month
    /// had all the years in it.
    static func ask(_ store: HistoryStore, since start: Date, named period: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText, .json]
        panel.showsContentTypes = true
        panel.nameFieldStringValue = period.isEmpty ? "TopPresenter-History" : "TopPresenter-History \(period)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let asTable = url.pathExtension.lowercased() != "json", finish = RunningExports.begin()
        Task {
            defer { finish() }
            do {
                try await store.read { log in
                    let text = asTable ? HistoryExportService.eventsCSV(log.events(#Predicate { $0.timestamp >= start })) : try HistoryExportService.json(log, since: start)
                    try text.write(to: url, atomically: true, encoding: .utf8)
                }
                AppNotices.shared.done(String(localized: "Istoricul a fost exportat", comment: "Notice"), url.lastPathComponent)
            } catch {
                AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
            }
        }
    }
}
