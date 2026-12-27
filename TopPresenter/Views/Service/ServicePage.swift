//
//  ServicePage.swift
//  TopPresenter
//
//  A service: its items in order, and all their slides under each other. A click
//  on an item goes there; a click on a slide makes it the next one.
//

import SwiftData
import SwiftUI

struct ServicePage: View {
    let service: ServiceSchedule

    @Environment(\.modelContext) private var context
    @Environment(SessionRunner.self) private var runner
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @Environment(AppState.self) private var appState
    @Environment(LibraryManager.self) private var library

    /// The item whose slides are at the top.
    @State private var open: UUID?
    @State private var goTo: UUID?
    /// Items that point at something the library no longer has.
    @State private var missing: Set<UUID> = []
    @State private var editing: ScheduleItem?
    @State private var toDelete: ScheduleItem?
    @State private var addsText = false
    @State private var isEditingService = false
    @State private var serviceToDelete: ServiceSchedule?

    var body: some View {
        let items = service.sortedItems
        ListAndStage {
            order(items).background(Palette.panel)
        } stage: {
            if items.isEmpty { empty } else { slides(items) }
        }
        .pageDetail([service.date.formatted(.dateTime.weekday(.wide).day().month(.wide)), place(among: items)].joined(separator: " · "))
        .task(id: items.map(\.id)) { findMissing() }
        // A song of it was imported, corrected or deleted. It is read here so
        // that the page is drawn again also while a verse is next.
        .onChange(of: cues.revision) {
            findMissing()
            cues.offerAgain(service)
        }
        // The service that is open is what comes next, while nothing else is.
        // Also when another one is its first now.
        .onChange(of: items.map(\.id), initial: true) { cues.offer(service) }
        .sheet(item: $editing) { TextItemSheet(item: $0, service: service) }
        .sheet(isPresented: $addsText) { TextItemSheet(item: nil, service: service) }
        .confirmDestructive(String(localized: "Șterge din sesiune", comment: "Alert title — an item of a session"), item: $toDelete, name: { $0.currentTitle(in: context) }, perform: delete)
        .modifier(ServiceDialogs(service: service, isEditing: $isEditingService, toDelete: $serviceToDelete))
        .pageKeys(PageKeys(choosePart: { choosePart($0, in: items) }, step: { by, _ in step(by: by, in: items) }, delete: { toDelete = items.first { $0.id == open } }))
        .onLibraryAction(of: .schedule) { if $0 == .addToSession { add() } }
    }

    /// How far it is, or how many items it has.
    private func place(among items: [ScheduleItem]) -> String {
        if let live = cues.live?.service, live.schedule == service.id, let place = items.firstIndex(where: { $0.id == live.place.item }) {
            return String(localized: "Item \(place + 1) of \(items.count)", comment: "Under the title of the window — of the service that is running")
        }
        return String(localized: "\(items.count) items", comment: "Of a service")
    }

    private var empty: some View {
        EmptyStage(title: service.name, text: String(localized: "Nothing in it yet. Add songs, verses and pictures from the search, or drag them here from the library.", comment: "Empty service"),
                   systemImage: "calendar") {
            Button(String(localized: "Add to the service", comment: "Button"), action: add).buttonStyle(.primary)
            Button(String(localized: "Import…", comment: "Button")) { Notification.Name.postImport(.song) }.buttonStyle(.tile)
        }
    }

    private func add() { appState.searchAdds(to: service) }

    // MARK: - The order

    private func order(_ items: [ScheduleItem]) -> some View {
        let live = cues.live?.service, next = cues.next?.service
        return List {
            ForEach(items) { item in
                let count = runner.slideCount(of: item, context: context), isLive = live?.schedule == service.id && live?.place.item == item.id
                ListRow(systemImage: item.systemImage, title: item.currentTitle(in: context), detail: detail(item, count),
                        isOpen: open == item.id,
                        livePlace: isLive ? Cue.position(live?.place.slide ?? 0, of: count) : nil) {
                    if missing.contains(item.id) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Palette.warning)
                            .help(String(localized: "Element lipsă din bibliotecă", comment: "Missing session item badge"))
                    } else if !isLive, next?.schedule == service.id, next?.place.item == item.id {
                        Text(String(localized: "Next", comment: "The slide that Show brings")).font(.system(size: 11, weight: .bold)).foregroundStyle(appAccent).fixedSize()
                    }
                }
                .opacity(missing.contains(item.id) ? 0.6 : 1)
                .onTapGesture(count: 2) { if count > 0 { cues.show(.service(service.id, .init(item: item.id))) } }
                .simultaneousGesture(TapGesture().onEnded { go(to: item.id) })
                .contextMenu { menu(items, item) }
                .plainRow()
            }
            .onMove { move(items, from: $0, to: $1) }
            addRow(isEmpty: items.isEmpty).plainRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Of a row: put in at the top with less, it was not seen.
        .environment(\.defaultMinListRowHeight, 46)
        .contentMargins(.bottom, 10, for: .scrollContent)
        // Not as a margin: a list of macOS keeps none at its top until a row
        // changes, and then all rows moved down by it.
        .padding(.top, 10)
        .modifier(TakesIntoService(service: service))
    }

    private func detail(_ item: ScheduleItem, _ count: Int) -> String {
        let slides = String(localized: "\(count) slides", comment: "Of an item of a service"), subtitle = SlideTemplate.withoutBraces(item.subtitle)
        return switch item.itemType {
        case "song": count == 0 ? item.subtitle : [String(localized: "Song", comment: "Kind of item"), slides].joined(separator: " · ")
        case "bible": [SessionService.payload(for: item).translation, slides].filter { !$0.isEmpty }.joined(separator: " · ")
        case "media": count > 1 ? [item.subtitle, slides].joined(separator: " · ") : item.subtitle
        case "slides": count == 0 ? String(localized: "Presentation", comment: "Name of a presentation that has none") : slides
        case "text": subtitle.isEmpty ? String(localized: "Text", comment: "Composer kind") : subtitle
        default: ""
        }
    }

    private func addRow(isEmpty: Bool) -> some View {
        HStack(spacing: 0) {
            Button(action: add) {
                HStack(spacing: 10) {
                    Image(systemName: "plus").frame(width: 26)
                    Text(isEmpty ? String(localized: "Drop here, or add", comment: "Empty service") : String(localized: "Add…", comment: "Button — at the end of a service")).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 10)
                .frame(height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(String(localized: "Search for songs, verses and pictures and add them (⌥⏎ in the search)", comment: "Tooltip"))
            MoreMenu {
                Button(String(localized: "Text…", comment: "Menu — add to a service"), systemImage: "text.alignleft") { addsText = true }
                Button(String(localized: "Black", comment: "Control button"), systemImage: "moon.fill") { SessionService.append(.blank, to: service, context: context) }
            }
        }
        .overlay { if isEmpty { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4])) } }
    }

    @ViewBuilder private func menu(_ items: [ScheduleItem], _ item: ScheduleItem) -> some View {
        let index = items.firstIndex { $0.id == item.id } ?? 0
        Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { cues.choose(.service(service.id, .init(item: item.id))) }
            .disabled(missing.contains(item.id))
        Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") { cues.show(.service(service.id, .init(item: item.id))) }
            .disabled(missing.contains(item.id))
        ShowOnScreen { .service(service.id, .init(item: item.id)) }
        Divider()
        edit(item)
        Button(String(localized: "Mută sus", comment: "Context menu"), systemImage: "arrow.up") { move(items, from: [index], to: index - 1) }.disabled(index == 0)
        Button(String(localized: "Mută jos", comment: "Context menu"), systemImage: "arrow.down") { move(items, from: [index], to: index + 2) }.disabled(index == items.count - 1)
        Divider()
        Button(String(localized: "Remove from the service", comment: "Menu"), systemImage: "trash", role: .destructive) { toDelete = item }
    }

    /// Its words, or the song it is in the library.
    @ViewBuilder private func edit(_ item: ScheduleItem) -> some View {
        if item.itemType == "text" {
            Button(String(localized: "Editează", comment: "Edit button"), systemImage: "pencil") { editing = item }
        } else if case .song(let song, let version) = SessionService.resolve(item, context: context) {
            Button(String(localized: "Editează", comment: "Edit button"), systemImage: "pencil") { library.editSong(song, version: version) }
            Button(String(localized: "Open in Songs", comment: "Menu"), systemImage: "music.note.list") {
                library.openSong(song)
                if let version { library.selectSongVersion(version) }
                appState.selectedSidebarItem = .songs
            }
        } else if case .slides(let slides) = SessionService.resolve(item, context: context) {
            Button(String(localized: "Open in Presentations", comment: "Menu"), systemImage: "rectangle.on.rectangle") {
                (library.openDeck, library.openSlide) = (slides[0].deckID, nil)
                appState.selectedSidebarItem = .customSlides
            }
        }
    }

    private func go(to item: UUID) {
        open = item
        goTo = item
    }

    private func step(by step: Int, in items: [ScheduleItem]) {
        guard !items.isEmpty else { return }
        let place = items.firstIndex { $0.id == open }
        go(to: items[min(max((place ?? (step > 0 ? -1 : items.count)) + step, 0), items.count - 1)].id)
    }

    private func move(_ items: [ScheduleItem], from source: IndexSet, to target: Int) {
        var moved = items
        moved.move(fromOffsets: source, toOffset: target)
        runner.reorder(service, moving: Set(source.map { items[$0].id }), context: context) {
            for (position, item) in moved.enumerated() { item.order = position }
            context.saveOrReport()
        }
    }

    private func delete(_ item: ScheduleItem) {
        runner.remove(item, from: service, context: context)
        findMissing()
    }

    private func findMissing() {
        missing = Set(service.items.filter { SessionService.isMissing($0, context: context) }.map(\.id))
    }

    // MARK: - Its slides

    private func slides(_ items: [ScheduleItem]) -> some View {
        Stage { EmptyView() } content: { width in
            SlideWall(parts: items, width: width, count: { runner.slideCount(of: $0, context: context) },
                      live: place(cues.live), next: place(cues.next), opened: $goTo) { item in
                VStack(spacing: 0) {
                    StageHeader(title: item.currentTitle(in: context)) {
                        FactLine(facts(item))
                    } actions: {
                        edit(item).labelStyle(.titleOnly)
                        if item.id == items.first?.id || item.id == open { MoreMenu { ServiceMenuButtons(service: service, edit: { isEditingService = true }, delete: { serviceToDelete = service }) } }
                    }
                    if let slides = songSlides(item), slides.count > 1 {
                        PartsRow(slides: slides, place: slide(of: item, cues.live ?? cues.current), next: slide(of: item, cues.next), live: slide(of: item, cues.live),
                                 choose: { cues.choose(source(item, $0)) }, show: { cues.show(source(item, $0)) })
                    }
                }
            } card: { item, slide in
                if let cue = runner.cue(of: item, slide: slide, in: service.id, context: context) { CueCard(cue: cue) }
            }
        }
        .onChange(of: library.serviceItemToOpen, initial: true) { _, item in
            guard let item, items.contains(where: { $0.id == item }) else { return }
            library.serviceItemToOpen = nil
            go(to: item)
        }
        .onChange(of: cues.live?.service?.place.item) { _, item in if let item, items.contains(where: { $0.id == item }) { open = item } }
    }

    private func place(_ source: CueSource?) -> WallPlace<ScheduleItem.ID>? {
        guard let (schedule, place) = source?.service, schedule == service.id else { return nil }
        return WallPlace(part: place.item, slide: place.slide)
    }

    // MARK: - The parts of a song

    private func source(_ item: ScheduleItem, _ slide: Int) -> CueSource { .service(service.id, .init(item: item.id, slide: slide)) }

    private func slide(of item: ScheduleItem, _ source: CueSource?) -> Int? {
        place(source).flatMap { $0.part == item.id ? $0.slide : nil }
    }

    private func songSlides(_ item: ScheduleItem) -> [SongSlide]? {
        guard case .song(let song, let version) = SessionService.resolve(item, context: context) else { return nil }
        return SongSlideCache.slides(for: song, version: version ?? song.activeVersion)
    }

    /// 1, C, G and P belong to the song people see; before one is shown, to the
    /// one that is open, or next.
    private func choosePart(_ key: String, in items: [ScheduleItem]) -> Bool {
        for id in [place(cues.live ?? cues.current)?.part, open, place(cues.next)?.part] {
            guard let item = items.first(where: { $0.id == id }), let slides = songSlides(item) else { continue }
            // After the words were hidden too: the chorus after them is meant.
            guard let slide = slides.next(forKey: key, after: slide(of: item, cues.live ?? cues.current)) else { return false }
            cues.choose(source(item, slide))
            return true
        }
        return false
    }

    private func facts(_ item: ScheduleItem) -> [String] {
        switch SessionService.resolve(item, context: context) {
        case .song(let song, let version):
            // As the slides and the song's own page have them.
            [song.shown(\.author, \.author, in: version), song.shown(\.key, \.key, in: version), version?.shownName ?? "", song.shownBook(in: version).name]
        case .bible(let passage): [passage.module?.name ?? ""]
        case .savedPassage(_, _, let translation): [translation]
        case .media(let media): [media.kindName]
        case .text: [SlideTemplate.withoutBraces(item.subtitle)]
        case .slides(let slides): [String(localized: "\(slides.count) slides", comment: "Slide count")]
        case .blank: [String(localized: "The screen stays dark until the next slide.", comment: "Black, in a service")]
        case .missing(let reason): [reason]
        }
    }
}

private extension View {
    /// A row that draws itself: no ground, line or edges of the list.
    func plainRow() -> some View {
        listRowInsets(EdgeInsets(top: 1, leading: 10, bottom: 1, trailing: 10)).listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}

/// A text that belongs to a service alone.
private struct TextItemSheet: View {
    /// nil: a new one.
    let item: ScheduleItem?
    let service: ServiceSchedule
    @Environment(\.modelContext) private var context
    @Environment(SessionRunner.self) private var runner
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var subtitle = ""
    @State private var content = ""
    @State private var asks = false

    private var isChanged: Bool { (title, subtitle, content) != (item?.title ?? "", item?.subtitle ?? "", item?.content ?? "") }
    private var isEmpty: Bool { "\(title)\(content)".trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(item == nil ? String(localized: "New text", comment: "Sheet title") : String(localized: "Edit text item", comment: "Alert title")).font(.system(size: 17, weight: .bold))
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text(String(localized: "Title", comment: "Field"))
                    TextField(String(localized: "Title", comment: "Field"), text: $title).labelsHidden()
                }
                GridRow {
                    Text(String(localized: "Subtitle", comment: "Text field"))
                    TextField(String(localized: "Subtitle", comment: "Text field"), text: $subtitle).labelsHidden()
                }
                GridRow {
                    Text(String(localized: "Text", comment: "Field"))
                    MultilineField(text: $content, lines: 6...12)
                }
            }
            .font(.system(size: 13))
            HStack(spacing: 10) {
                Spacer()
                // Escape, to get out of the text, threw all of it away.
                Button(String(localized: "Cancel", comment: "Alert button")) { if isChanged { asks = true } else { dismiss() } }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
                Button(item == nil ? String(localized: "Add", comment: "Button") : String(localized: "Save", comment: "Button"), action: save)
                    .buttonStyle(.primary).keyboardShortcut(.defaultAction)
                    .disabled(isEmpty)
            }
        }
        .padding(24)
        .frame(width: 500)
        .confirmationDialog(String(localized: "Save the changes?", comment: "Dialog title"), isPresented: $asks) {
            Button(String(localized: "Save", comment: "Button"), action: save).disabled(isEmpty)
            Button(String(localized: "Renunță la modificări", comment: "Dialog button"), role: .destructive) { dismiss() }
        }
        .onAppear { if let item { (title, subtitle, content) = (item.title, item.subtitle, item.content) } }
    }

    private func save() {
        if let item {
            (item.title, item.subtitle, item.content) = (title, subtitle, content)
            context.saveOrReport()
            Notification.Name.postLibraryChange(.session)
            runner.textChanged(of: item, context: context)
        } else {
            SessionService.append(.text(title: title, content: content, subtitle: subtitle), to: service, context: context)
        }
        dismiss()
    }
}
