//
//  SongEditorSheet.swift
//  TopPresenter
//
//  Editing everything a song holds: its facts on the left, its words on the
//  right, for the arrangement chosen on top.
//

import SwiftData
import SwiftUI

struct SongEditorSheet: View {
    let request: SongEditRequest
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var session: SongEditSession?

    var body: some View {
        ZStack {
            if let session { SongEditor(session: session, song: session.song) }
        }
        .frame(minWidth: 860, idealWidth: 1040, minHeight: 600, idealHeight: 780)
        .onAppear {
            guard session == nil else { return }
            session = SongEditSession(request, main: context)
            if session == nil { dismiss() }
        }
        .onDisappear { session?.end() }
    }
}

private struct SongEditor: View {
    @Bindable var session: SongEditSession
    @Bindable var song: Song
    @Environment(\.dismiss) private var dismiss
    @Environment(PresentationManager.self) private var presentation
    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var context
    @State private var asksToDiscard = false
    @State private var showsLog = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                bar
                Divider()
                ResizableSplit(storageKey: "songEditor_split", defaultFraction: 0.36, minLeading: 300, maxFraction: 0.5) {
                    SongFactsForm(session: session, song: song)
                } trailing: {
                    SongSectionsPane(session: session)
                }
            }
            .navigationTitle(song.title.isEmpty ? String(localized: "Fără titlu", comment: "Placeholder") : song.title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Renunță", comment: "Cancel button")) {
                        if session.isChanged { asksToDiscard = true } else { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Gata", comment: "Button"), action: save)
                }
            }
        }
        .confirmationDialog(String(localized: "Renunți la modificări?", comment: "Dialog title"), isPresented: $asksToDiscard) {
            Button(String(localized: "Renunță la modificări", comment: "Dialog button"), role: .destructive) { dismiss() }
            Button(String(localized: "Continuă editarea", comment: "Dialog button"), role: .cancel) {}
        } message: {
            Text(String(localized: "Cântecul rămâne cum era când ai deschis editorul.", comment: "Dialog message"))
        }
        .alert(String(localized: "Cântecul nu a putut fi salvat", comment: "Alert title"),
               isPresented: Binding(get: { session.failure != nil }, set: { if !$0 { session.failure = nil } })) {} message: {
            Text(session.failure ?? "")
        }
    }

    private func save() {
        guard let saved = session.save(in: context) else { return }
        if session.isNew { library.selectSong(saved) }
        // Named, so that one entry of the index is made again. Every window
        // that shows the song reads it again on this.
        Notification.Name.postSongChange([saved.id])
        presentation.refreshLiveSong(saved)
        dismiss()
    }

    // MARK: The bar

    private var bar: some View {
        HStack(spacing: 8) {
            if song.versions.count > 1 {
                Picker(String(localized: "Versiune", comment: "Version"), selection: Binding(get: { session.version?.id }, set: { id in
                    if let version = song.versions.first(where: { $0.id == id }) { session.show(version) }
                })) {
                    ForEach(song.sortedVersions) { version in
                        Text(verbatim: (version.id == session.original?.id ? "★ " : "") + version.shownName).tag(Optional(version.id))
                    }
                }
                .fixedSize()
                Menu(String(localized: "Mai multe", comment: "Menu button"), systemImage: "ellipsis.circle") {
                    Button(String(localized: "Fă din ea versiunea originală", comment: "Menu — of an arrangement"), systemImage: "star") { session.makeOriginal() }
                    Button(String(localized: "Șterge versiunea", comment: "Menu"), systemImage: "trash", role: .destructive) { session.removeVersion() }
                }
                .menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
                .disabled(session.isOriginal)
                .help(session.isOriginal ? String(localized: "Versiunea originală (implicită)", comment: "Tooltip") : "")
            }
            Button(String(localized: "Versiune nouă", comment: "Button"), systemImage: "plus") { session.addVersion() }
                .help(String(localized: "Adaugă o versiune: o copie a celei afișate", comment: "Tooltip"))
            Spacer()
            if !song.editLog.isEmpty {
                Button(String(localized: "Istoric modificări", comment: "Tooltip"), systemImage: "clock.arrow.circlepath") { showsLog = true }
                    .labelStyle(.iconOnly)
                    .help(String(localized: "Istoric modificări", comment: "Tooltip"))
                    .popover(isPresented: $showsLog, arrowEdge: .bottom) { SongEditLog(entries: song.editLog) }
            }
            Toggle(String(localized: "Verificat", comment: "Verified button"), systemImage: "checkmark.seal", isOn: $song.verified)
                .toggleStyle(.button)
                .help(String(localized: "Marchează cântecul ca verificat", comment: "Verify tooltip"))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }
}

/// What was changed in the song and when, the latest first.
private struct SongEditLog: View {
    let entries: [SongEditEntry]

    var body: some View {
        List(Array(entries.sorted { $0.date > $1.date }.enumerated()), id: \.offset) { _, entry in
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.summary)
                Text(entry.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(width: 320, height: 260)
    }
}
