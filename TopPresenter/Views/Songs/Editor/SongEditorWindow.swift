//
//  SongEditorWindow.swift
//  TopPresenter
//
//  A song being edited, in a window of its own: the service goes on in the
//  other one. Left the order it is sung in, in the middle its parts with the
//  slides they are cut into.
//

import SwiftData
import SwiftUI

struct SongEditorWindow: View {
    let request: SongEditRequest
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var session: SongEditSession?

    var body: some View {
        ZStack {
            Palette.stage
            if let session { SongEditor(session: session, song: session.song, request: request) }
        }
        .frame(minWidth: 900, minHeight: 560)
        .onAppear {
            guard session == nil else { return }
            session = SongEditSession(request, main: context)
            // Deleted since it was asked for.
            if session == nil { dismiss() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .songEditAsked)) { asked in
            if let request = asked.userInfo?["request"] as? SongEditRequest, request.song != nil, request == self.request { session?.go(to: request) }
        }
        .onDisappear { session?.end() }
    }
}

private enum EditorTab: CaseIterable, Hashable {
    case words, chords, about

    var title: String {
        switch self {
        case .words: String(localized: "Words", comment: "Tab of the song editor")
        case .chords: String(localized: "Acorduri", comment: "Toggle — chords in the song editor")
        case .about: String(localized: "About the song", comment: "Button")
        }
    }
}

private struct SongEditor: View {
    @Bindable var session: SongEditSession
    @Bindable var song: Song
    let request: SongEditRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(PresentationManager.self) private var pm
    @Environment(\.modelContext) private var context
    @State private var tab = EditorTab.words
    @State private var isSaved = false

    var body: some View {
        Group {
            switch tab {
            case .words, .chords:
                if let version = session.version {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            PanelHeading(String(localized: "Arrangement", comment: "Heading — which one of a song is edited"))
                            ArrangementMenu(session: session).padding(.horizontal, 12)
                            SongOrder(session: session, version: version).id(version.id)
                        }
                        .padding(.top, 8)
                        .background(Palette.panel)
                        .frame(width: 220)
                        Rectangle().fill(Palette.hairline).frame(width: 1)
                        SongParts(session: session, version: version, showsChords: tab == .chords)
                    }
                }
            case .about: SongFactsForm(session: session, song: song)
            }
        }
        .navigationTitle(song.title.isEmpty ? String(localized: "Fără titlu", comment: "Placeholder") : song.title)
        .navigationSubtitle(song.author)
        .toolbar { toolbar }
        .modifier(AsksBeforeClosing(session: session, save: save))
        // Not in the button: the window was still one with changes then, and
        // stayed open.
        .onChange(of: isSaved) {
            guard isSaved else { return }
            isSaved = false
            Task { dismiss() }
        }
        .onAppear { if hasChords { tab = .chords } }
        .onChange(of: session.asked) { if tab == .about { tab = hasChords ? .chords : .words } }
        .alert(String(localized: "Cântecul nu a putut fi salvat", comment: "Alert title"),
               isPresented: Binding(get: { session.failure != nil }, set: { if !$0 { session.failure = nil } })) {} message: {
            Text(session.failure ?? "")
        }
    }

    private var hasChords: Bool { session.version?.sections.contains(where: \.hasChords) == true }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker(String(localized: "Show", comment: "Picker — what the editor shows"), selection: $tab) {
                ForEach(EditorTab.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { song.verified.toggle() } label: {
                Label(String(localized: "Verificat", comment: "Verified button"), systemImage: song.verified ? "checkmark.seal.fill" : "checkmark.seal").labelStyle(.titleAndIcon)
            }
            .buttonStyle(TileButtonStyle(isOn: song.verified, height: 32, hugs: true))
            .help(String(localized: "Marchează cântecul ca verificat", comment: "Verify tooltip"))
            .accessibilityAddTraits(song.verified ? .isSelected : [])
            Button(String(localized: "Cancel", comment: "Alert button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
            SaveButton(session: session) { isSaved = save() }
        }
    }

    private func save() -> Bool {
        guard let saved = session.save(in: context) else { return false }
        // Named, so that one entry of the index is made again. Every window
        // that shows the song reads it again on this.
        Notification.Name.postSongChange([saved.id])
        if session.isNew { NotificationCenter.default.post(name: .songWasMade, object: nil, userInfo: ["request": request.id, "song": saved.id]) }
        pm.refreshLiveSong(saved)
        return true
    }
}

/// Alone, because it reads the whole song with every letter that is typed.
private struct AsksBeforeClosing: ViewModifier {
    let session: SongEditSession
    let save: () -> Bool

    func body(content: Content) -> some View {
        content.dismissalConfirmationDialog(String(localized: "Save the changes?", comment: "Dialog title"), shouldPresent: session.isChanged) {
            Button(String(localized: "Save", comment: "Button")) { _ = save() }
            Button(String(localized: "Renunță la modificări", comment: "Dialog button"), role: .destructive) { session.letGo() }
        } message: {
            Text(String(localized: "Without saving, the song stays as it was when the editor was opened.", comment: "Dialog message"))
        }
    }
}

/// Alone for the same reason. Blue only when there is something to save.
private struct SaveButton: View {
    let session: SongEditSession
    let save: () -> Void

    var body: some View {
        Button(String(localized: "Save", comment: "Button"), action: save).buttonStyle(.primary).keyboardShortcut("s").disabled(!session.isChanged)
    }
}

/// Which arrangement is edited, over the order it changes, and what can be
/// done with it.
struct ArrangementMenu: View {
    let session: SongEditSession

    var body: some View {
        let song = session.song
        Menu {
            Picker(String(localized: "Arrangement", comment: "Heading — which one of a song is edited"), selection: Binding(get: { session.version?.id }, set: { id in
                if let version = song.versions.first(where: { $0.id == id }) { session.show(version) }
            })) {
                ForEach(song.sortedVersions) { version in
                    Text(verbatim: (version.id == session.original?.id ? "★ " : "") + version.shownName).tag(Optional(version.id))
                }
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button(String(localized: "New arrangement from this one", comment: "Menu"), systemImage: "plus") { session.addVersion() }
            Button(String(localized: "Open the song with this arrangement", comment: "Menu — makes it the original"), systemImage: "star") { session.makeOriginal() }.disabled(session.isOriginal)
            Button(String(localized: "Delete this arrangement", comment: "Menu"), systemImage: "trash", role: .destructive) { session.removeVersion() }.disabled(session.isOriginal)
        } label: {
            HStack {
                Text(session.version?.shownName ?? "").truncationMode(.middle)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.secondary)
            }
        }
        .menuStyle(.button).buttonStyle(TileButtonStyle(height: 32)).menuIndicator(.hidden)
        .accessibilityLabel(String(localized: "Arrangement", comment: "Heading — which one of a song is edited"))
        .accessibilityValue(session.version?.shownName ?? "")
    }
}

extension SongSection {
    var hasChords: Bool { lines.contains { !$0.chords.isEmpty } }
}
