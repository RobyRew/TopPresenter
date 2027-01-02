//
//  AdvancedSettings.swift
//  TopPresenter
//
//  Settings ▸ Advanced: what helps when something is wrong, and deleting a lot
//  at once. It was hidden behind ten clicks, so nobody found it; what cannot
//  be undone asks first.
//

import SwiftUI
import SwiftData

struct AdvancedSettings: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(SearchIndex.self) private var index
    @Environment(HistoryStore.self) private var history
    @Environment(LibraryTaskRunner.self) private var libraryTasks
    @Environment(PresentationManager.self) private var presentationManager

    /// Themes ticked for deletion. Deleting is one confirmed action over a
    /// selection rather than a row of individual buttons, because clearing out
    /// a bad import means removing a dozen at once.
    @State private var themesToDelete: Set<UUID> = []
    @State private var confirmThemeDelete = false

    @State private var pendingAction: DestructiveAction?
    @State private var isWorking = false
    @State private var isReindexing = false
    @State private var lastActionNote = ""

    private enum DestructiveAction: String, Identifiable {
        case deleteSongs, deleteBibles, deleteHistory
        var id: String { rawValue }

        var title: String {
            switch self {
            case .deleteSongs: return String(localized: "Șterge TOATE cântecele?", comment: "Advanced confirm title")
            case .deleteBibles: return String(localized: "Șterge TOATE Bibliile?", comment: "Advanced confirm title")
            case .deleteHistory: return String(localized: "Șterge tot istoricul?", comment: "Advanced confirm title")
            }
        }
        var message: String {
            switch self {
            case .deleteSongs:
                return String(localized: "Toate colecțiile, cântecele, versiunile și cărțile de cântări dispar definitiv. Nu se poate anula.", comment: "Advanced confirm message")
            case .deleteBibles:
                return String(localized: "Toate traducerile importate (cărți, capitole, versete) dispar definitiv. Nu se poate anula.", comment: "Advanced confirm message")
            case .deleteHistory:
                return String(localized: "Istoricul prezentărilor ȘI al căutărilor ⌘K dispare definitiv. Nu se poate anula.", comment: "Advanced confirm message")
            }
        }
        var buttonLabel: String {
            switch self {
            case .deleteSongs: return String(localized: "Șterge cântecele", comment: "Advanced confirm button")
            case .deleteBibles: return String(localized: "Șterge Bibliile", comment: "Advanced confirm button")
            case .deleteHistory: return String(localized: "Șterge istoricul", comment: "Advanced confirm button")
            }
        }
    }

    /// Of the ticked ones, where each that is in use is.
    private var notDeleted: [String] {
        presentationManager.themes.filter { themesToDelete.contains($0.id) }.compactMap { theme in
            let wearers = presentationManager.wearers(of: theme.id).formatted(.list(type: .and))
            return wearers.isEmpty ? nil : String(localized: "“\(theme.name)” stays, it is still used by: \(wearers).", comment: "Advanced note — a look that is ticked to be deleted")
        }
    }

    var body: some View {
        Group {
            Section {
                LabeledContent(String(localized: "Cântece indexate", comment: "Advanced stat"),
                               value: index.songs.count.formatted())
                LabeledContent(String(localized: "Versete indexate (traducerea activă)", comment: "Advanced stat"),
                               value: index.verses.count.formatted())
                LabeledContent(String(localized: "Evenimente în istoric", comment: "Advanced stat"),
                               value: history.reader.totalEvents().formatted())
                LabeledContent(String(localized: "Căutări ⌘K înregistrate", comment: "Advanced stat"),
                               value: history.reader.totalSearches().formatted())

                HStack {
                    Button {
                        reindexAll()
                    } label: {
                        Label(String(localized: "Reindexează tot", comment: "Advanced button"),
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(isWorking || index.isBuilding || index.isIndexingVerses)

                    if isWorking || index.isBuilding || index.isIndexingVerses {
                        ProgressView().controlSize(.small).padding(.leading, 4)
                    }
                    Spacer()
                }
            } header: {
                Text(String(localized: "Indexare", comment: "Advanced section"))
            } footer: {
                SettingsNote(String(localized: "Șterge cache-urile de căutare (memorie + disc + Spotlight) și reconstruiește indexul din bibliotecă. Indexarea rulează oricum automat la import — folosește doar dacă rezultatele par greșite.", comment: "Advanced footer"))
            }

            Section {
                if presentationManager.themes.isEmpty {
                    Text(String(localized: "Nicio temă salvată.", comment: "Advanced empty"))
                        .font(.system(size: 13)).foregroundStyle(Palette.secondary)
                } else {
                    ForEach(presentationManager.themes) { theme in
                        Toggle(isOn: Binding(
                            get: { themesToDelete.contains(theme.id) },
                            set: { on in
                                if on { themesToDelete.insert(theme.id) }
                                else { themesToDelete.remove(theme.id) }
                            }
                        )) {
                            HStack(spacing: 6) {
                                Text(theme.name)
                                if presentationManager.activeThemeID == theme.id {
                                    Badge(String(localized: "activă", comment: "Active theme badge"), tint: appAccent)
                                }
                            }
                        }
                    }

                    HStack {
                        Button(role: .destructive) {
                            confirmThemeDelete = true
                        } label: {
                            Label(String(localized: "Șterge temele bifate (\(themesToDelete.count))",
                                         comment: "Advanced button"),
                                  systemImage: "trash")
                        }
                        .disabled(themesToDelete.isEmpty)

                        Button(String(localized: "Deselectează", comment: "Advanced button")) {
                            themesToDelete = []
                        }
                        .disabled(themesToDelete.isEmpty)
                        Spacer()
                    }

                    ForEach(notDeleted, id: \.self) { note in
                        Text(note).font(.system(size: 12)).foregroundStyle(Palette.warning)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } header: {
                Text(String(localized: "Teme", comment: "Advanced section"))
            } footer: {
                SettingsNote(String(localized: "Deletes saved looks without opening the look editor. One that is still in use stays, and it says where.", comment: "Advanced footer"))
            }

            Section {
                destructiveRow(String(localized: "Șterge toate cântecele", comment: "Advanced button"),
                               icon: "music.note", action: .deleteSongs)
                destructiveRow(String(localized: "Șterge toate Bibliile", comment: "Advanced button"),
                               icon: "book.closed", action: .deleteBibles)
                destructiveRow(String(localized: "Șterge istoricul (prezentări + căutări)", comment: "Advanced button"),
                               icon: "clock.arrow.circlepath", action: .deleteHistory)

                Button {
                    PaletteRecentsStore.shared.clear()
                    lastActionNote = String(localized: "Recentele ⌘K au fost golite.", comment: "Advanced note")
                } label: {
                    Label(String(localized: "Golește recentele ⌘K", comment: "Advanced button"),
                          systemImage: "clock")
                }
                .disabled(isWorking)
            } header: {
                Text(String(localized: "Date (ireversibil)", comment: "Advanced section"))
            } footer: {
                if !lastActionNote.isEmpty {
                    Text(lastActionNote).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
            }
        }
        .onChange(of: index.isBuilding || index.isIndexingVerses) { sayIndexed() }
        .alert(
            pendingAction?.title ?? "",
            isPresented: Binding(
                get: { pendingAction != nil },
                set: { if !$0 { pendingAction = nil } }
            ),
            presenting: pendingAction
        ) { action in
            Button(role: .destructive) { perform(action) } label: { Text(action.buttonLabel) }
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) {}
        } message: { action in
            Text(action.message)
        }
        // One of them was deleted in the look editor: it went on being counted.
        .onChange(of: presentationManager.themes.map(\.id)) { _, there in themesToDelete.formIntersection(there) }
        .alert(String(localized: "Șterge \(themesToDelete.count) teme?", comment: "Advanced confirm title"),
               isPresented: $confirmThemeDelete) {
            Button(String(localized: "Șterge", comment: "Alert button"), role: .destructive) {
                deleteSelectedThemes()
            }
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) {}
        } message: {
            Text(String(localized: "Temele dispar din galerie. Layout-urile care le-au folosit rămân neschimbate — o temă este o fotografie salvată, nu o legătură vie.", comment: "Advanced confirm message"))
        }
    }

    /// Deletes what is ticked. One that is on somewhere stays, ticked, with the
    /// reason under the list.
    private func deleteSelectedThemes() {
        let free = themesToDelete.filter { presentationManager.wearers(of: $0).isEmpty }
        for id in free { _ = presentationManager.deleteTheme(id: id) }
        themesToDelete.subtract(free)
        if themesToDelete.isEmpty { lastActionNote = String(localized: "Temele bifate au fost șterse.", comment: "Advanced note") }
    }

    private func destructiveRow(_ title: String, icon: String, action: DestructiveAction) -> some View {
        Button(role: .destructive) {
            pendingAction = action
        } label: {
            Label(title, systemImage: icon)
        }
        .disabled(isWorking)
    }

    // MARK: Operations

    private func reindexAll() {
        guard !isWorking else { return }
        isWorking = true
        isReindexing = true
        lastActionNote = String(localized: "Reindexare pornită — se termină în fundal.", comment: "Advanced note")
        Task {
            await index.reindexEverything(activeModuleID: index.activeVerseModuleID)
            isWorking = false
            sayIndexed()
        }
    }

    /// The songs may be done while the verses are still read.
    private func sayIndexed() {
        guard isReindexing, !isWorking, !index.isBuilding, !index.isIndexingVerses else { return }
        isReindexing = false
        lastActionNote = String(localized: "Everything was indexed again.", comment: "Advanced note")
    }

    private func perform(_ action: DestructiveAction) {
        guard !isWorking else { return }
        // The library deletes run through the task runner, which takes one
        // job at a time. During an import they did nothing, while the Bible
        // one had already removed every verse cache and said it was deleting.
        if action != .deleteHistory, libraryTasks.isBusy {
            lastActionNote = String(localized: "Another library task is still running. Try again when it finishes.",
                                    comment: "Alert message")
            return
        }
        // It is refused, and that is no fault of the disk.
        if action == .deleteSongs, !SongEditing.open.isEmpty { return lastActionNote = String(localized: "Close the song editor first", comment: "Refusal title") }
        isWorking = true
        defer { isWorking = false }
        switch action {
        case .deleteSongs:
            // Was the Bibles' beach ball in miniature: fetch every collection,
            // song and songbook onto the MAIN context, delete them one object
            // at a time, save once. Now three batch deletes on the maintenance
            // actor — and the note is written when the job finishes, not while
            // it is still running, so it cannot claim success before there is
            // any.
            libraryTasks.deleteAllSongs { succeeded in
                lastActionNote = succeeded
                    ? String(localized: "Toate cântecele au fost șterse.", comment: "Advanced note")
                    : String(localized: "Ștergerea nu a putut fi salvată.", comment: "Advanced error")
            }

        case .deleteBibles:
            // THE six-minute beach ball. This used to delete every module on
            // the MAIN context and save once at the end: seventy Bibles is over
            // two million cascade-deleted rows in a single transaction, on the
            // thread that draws the window. Moving it to a background actor was
            // only half the cure — it still built every one of those objects in
            // order to delete them. It runs as a batch delete now, in SQL, with
            // a progress strip and a Stop button.
            guard let modules = try? modelContext.fetch(FetchDescriptor<BibleModule>()) else {
                lastActionNote = String(localized: "Ștergerea nu a putut fi salvată.", comment: "Advanced error")
                return
            }
            VerseIndexCache.deleteAll()
            guard !modules.isEmpty else {
                lastActionNote = String(localized: "No Bible Modules", comment: "Empty state title")
                return
            }
            lastActionNote = String(localized: "Se șterg \(modules.count) Biblii…", comment: "Advanced note")
            libraryTasks.deleteBibleModules(modules, searchIndex: index) { lastActionNote = $0 }

        case .deleteHistory:
            lastActionNote = history.clearAll() ? String(localized: "Istoricul a fost șters.", comment: "Advanced note") : ""
        }
    }
}
