//
//  ScheduleContentPicker.swift
//  TopPresenter
//
//  Under the running order: finds something in the library and adds it. What
//  is added points at the library (a song, a passage in this translation, a
//  file), so it shows what is there on the day.
//

import SwiftData
import SwiftUI

struct ScheduleContentPicker: View {
    let schedule: ServiceSchedule
    @Binding var asksToAdd: Bool
    var onAdded: () -> Void = {}

    private enum Kind: String, CaseIterable, Identifiable {
        case song, bible, media, text, blank

        var id: String { rawValue }
        var label: String {
            switch self {
            case .song: String(localized: "Cântece", comment: "Composer kind")
            case .bible: String(localized: "Biblie", comment: "Composer kind")
            case .media: String(localized: "Media", comment: "Composer kind")
            case .text: String(localized: "Text", comment: "Composer kind")
            case .blank: String(localized: "Negru", comment: "Composer kind")
            }
        }
    }

    private struct Entry: Identifiable {
        let id: UUID
        let title: String, subtitle: String, systemImage: String
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(SearchIndex.self) private var index
    @Environment(LibraryManager.self) private var libraryManager

    @AppStorage("scheduleComposerOpen") private var isOpen = true
    @State private var kind = Kind.song
    @State private var wantsKeyboard = false
    @State private var query = ""
    @State private var found: [Entry] = []
    @State private var title = ""
    @State private var content = ""
    /// What was added last, said for a moment.
    @State private var added: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            if isOpen {
                VStack(spacing: 8) {
                    Picker(String(localized: "Adaugă conținut", comment: "Composer title"), selection: $kind) {
                        ForEach(Kind.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    switch kind {
                    case .song, .media: library
                    case .bible: passage
                    case .text: text
                    case .blank: blank
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .frame(height: 236, alignment: .top)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .clipped()
        .background(.background.secondary)
        .motion(Motion.standard, value: isOpen)
        .onChange(of: kind) { _, _ in query = "" }
        .onChange(of: asksToAdd, initial: true) { _, asked in
            guard asked else { return }
            asksToAdd = false
            isOpen = true
            if kind == .text || kind == .blank { kind = .song }     // nothing to search in
            wantsKeyboard = true
        }
        .onAppear { if let id = libraryManager.selectedBibleModule?.id { index.indexVerses(moduleID: id) } }
        // Not worked out while drawing: a search through tens of thousands of
        // songs ran again with every redraw.
        .task(id: "\(kind)#\(query)#\(index.generation)") {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }
            if !Task.isCancelled { found = search() }
        }
        .task(id: added) {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { added = nil }
        }
    }

    private var header: some View {
        Button { isOpen.toggle() } label: {
            HStack(spacing: 8) {
                Label(String(localized: "Adaugă conținut", comment: "Composer title"), systemImage: "text.badge.plus").fontWeight(.semibold)
                if let added {
                    Label(added, systemImage: "checkmark").font(.caption).foregroundStyle(.secondary).lineLimit(1).transition(.opacity)
                }
                Spacer()
                Image(systemName: "chevron.up").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .motion(Motion.quick, value: added)
    }

    // MARK: Songs and media

    private func search() -> [Entry] {
        switch kind {
        case .song:
            index.searchSongs(query, limit: 30).map {
                Entry(id: $0.id, title: $0.title, subtitle: $0.author.isEmpty ? $0.collectionName : $0.author, systemImage: "music.note")
            }
        case .media:
            (query.isEmpty ? Array(index.media.prefix(30)) : index.searchMedia(query, limit: 30)).map {
                Entry(id: $0.id, title: $0.name, subtitle: MediaKind.label($0.mediaType), systemImage: (MediaKind(rawValue: $0.mediaType) ?? .image).systemImage)
            }
        case .bible, .text, .blank: []
        }
    }

    @ViewBuilder private var library: some View {
        LibrarySearchField(text: $query, placeholder: String(localized: "Caută în bibliotecă…", comment: "Composer search placeholder"), answersFocusCommand: false,
                           takesKeyboard: $wantsKeyboard)
        if found.isEmpty {
            hint(String(localized: "Niciun rezultat.", comment: "Composer empty"))
        } else {
            ScrollView { LazyVStack(spacing: 0) { ForEach(found) { entry in AddRow(title: entry.title, subtitle: entry.subtitle, systemImage: entry.systemImage) { add(entry) } } } }
        }
    }

    private func add(_ entry: Entry) {
        switch kind {
        case .song: if let song = modelContext.model(Song.self, id: entry.id) { add(.song(song, version: nil), named: entry.title) }
        case .media: if let item = modelContext.model(MediaItem.self, id: entry.id) { add(.media(item), named: entry.title) }
        case .bible, .text, .blank: break
        }
    }

    // MARK: Bible

    private var namedPassage: BiblePassage? {
        guard let module = libraryManager.selectedBibleModule,
              let match = BibleReferenceParser.parse(query, books: index.books(of: module.id)) else { return nil }
        return module.passage(in: module.book(canon: nil, number: match.bookNumber), chapter: match.chapter, verses: match.verses)
    }

    @ViewBuilder private var passage: some View {
        let found = namedPassage, module = libraryManager.selectedBibleModule
        let add = {
            guard let found, let draft = SessionItemDraft.bible(found) else { return }
            self.add(draft, named: BibleBookLocalization.localizedReference(found.reference))
            query = ""
        }
        LibrarySearchField(text: $query, placeholder: String(localized: "Referință: Ioan 3:16-18, Psalmi 23…", comment: "Composer bible placeholder"),
                           icon: "book.fill", answersFocusCommand: false, takesKeyboard: $wantsKeyboard)
            .onSubmit(add)
        if let found {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(BibleBookLocalization.localizedReference(found.reference)).fontWeight(.semibold)
                    Text(String(localized: "\(found.verses.count) versete", comment: "Composer verse count")).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(String(localized: "Adaugă", comment: "Button"), systemImage: "plus", action: add).buttonStyle(.borderedProminent).controlSize(.small)
                }
                Text(found.text(.init(showNumbers: true)))
                    .font(.callout).foregroundStyle(.secondary).lineLimit(5)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        } else {
            hint(query.trimmingCharacters(in: .whitespaces).isEmpty
                 ? String(localized: "Scrie o referință — pasajul se leagă de traducerea activă (\(module?.abbreviation ?? "–")).", comment: "Composer bible hint")
                 : index.isIndexingVerses ? String(localized: "Se indexează versetele…", comment: "Palette note")
                 : String(localized: "Referință nerecunoscută.", comment: "Composer bible no match"))
        }
    }

    // MARK: Text, black

    private var text: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextField(String(localized: "Titlu", comment: "Composer text title"), text: $title)
            MultilineField(text: $content, prompt: String(localized: "Conținut…", comment: "Composer text content"), lines: 4...6)
            Button(String(localized: "Adaugă", comment: "Button"), systemImage: "plus") {
                add(.text(title: title, content: content), named: title.isEmpty ? Kind.text.label : title)
                title = ""
                content = ""
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled("\(title)\(content)".trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .textFieldStyle(.roundedBorder)
    }

    private var blank: some View {
        VStack(spacing: 10) {
            Text(String(localized: "Un moment de ecran negru în sesiune (rugăciune, tranziție).", comment: "Composer blank hint")).foregroundStyle(.secondary)
            Button(String(localized: "Adaugă ecran negru", comment: "Button"), systemImage: "moon.fill") {
                add(.blank, named: String(localized: "Ecran negru", comment: "Composer note"))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func add(_ draft: SessionItemDraft, named name: String) {
        guard SessionService.append(draft, to: schedule, context: modelContext) != nil else { return }
        onAdded()
        added = String(localized: "„\(name)” adăugat", comment: "Composer added note")
    }
}

/// The whole row adds.
private struct AddRow: View {
    let title: String, subtitle: String, systemImage: String
    let action: () -> Void
    @State private var isPointed = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage).font(.caption).foregroundStyle(.secondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "plus.circle.fill").foregroundStyle(appAccent).opacity(isPointed ? 1 : 0.45)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 8)
            .background(.quaternary.opacity(isPointed ? 0.5 : 0), in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isPointed = $0 }
        .help(String(localized: "Adaugă la sesiune", comment: "Tooltip"))
    }
}
