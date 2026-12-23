//
//  ScheduleView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Service schedule / playlist management view.
struct ScheduleView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(SessionRunner.self) private var runner

    @Query(sort: \ServiceSchedule.date, order: .reverse) private var schedules: [ServiceSchedule]

    @State private var selectedSchedule: ServiceSchedule?
    @State private var selectedItemID: UUID?
    @State private var showNewScheduleSheet = false
    /// Items whose library reference no longer resolves — greyed + warning icon.
    @State private var missingItemIDs: Set<UUID> = []
    /// Import/export outcome shown to the user (count + any unresolved media).
    @State private var archiveResultMessage: String?
    /// Set by the context menu; raises the delete confirmation.
    @State private var scheduleToDelete: ServiceSchedule?
    @State private var scheduleQuery = ""
    /// The text item being edited, with the fields of its alert.
    @State private var editingItem: ScheduleItem?
    @State private var editTitle = ""
    @State private var editContent = ""
    @AppStorage("scheduleViewMode") private var viewModeRaw: String = LibraryViewMode.list.rawValue

    private var viewMode: Binding<LibraryViewMode> {
        Binding(get: { LibraryViewMode(rawValue: viewModeRaw) ?? .list },
                set: { viewModeRaw = $0.rawValue })
    }

    /// Name and notes both match — a session is often remembered by what is in
    /// it ("botez") rather than by whatever it was titled.
    private var filteredSchedules: [ServiceSchedule] {
        let q = scheduleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return schedules }
        return schedules.filter { s in
            [s.name, s.notes].contains { field in
                field.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    private func selectSchedule(_ schedule: ServiceSchedule?) {
        selectedSchedule = schedule
        // Mirror into the per-window manager — drives the tab title and the
        // right panel (no notification round-trip).
        libraryManager.selectedSchedule = schedule
    }

    /// Persist a rename or a new date and tell the index (⌘K lists sessions).
    private func saveSessionDetails() {
        modelContext.saveOrReport()
        Notification.Name.postLibraryChange(.session)
    }

    @ViewBuilder
    private func scheduleMenu(_ schedule: ServiceSchedule) -> some View {
        Button {
            exportSession(schedule)
        } label: {
            Label(String(localized: "Exportă sesiunea…", comment: "Context menu"),
                  systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(String(localized: "Delete", comment: "Context menu"), role: .destructive) {
            scheduleToDelete = schedule
        }
    }

    private var schedulesList: some View {
        List(filteredSchedules, selection: Binding(
            get: { selectedSchedule?.id },
            set: { newID in
                if let id = newID { selectSchedule(schedules.first { $0.id == id }) }
            }
        )) { schedule in
            VStack(alignment: .leading, spacing: 2) {
                Text(schedule.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(schedule.date, style: .date)
                    Text(verbatim: "\u{00B7}")
                    Text(String(localized: "\(schedule.items.count) elemente", comment: "Session row item count"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            .tag(schedule.id)
            .contextMenu { scheduleMenu(schedule) }
        }
        .listStyle(.plain)
    }

    private var schedulesGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 240), spacing: 10)], spacing: 10) {
                ForEach(filteredSchedules) { schedule in
                    let isSelected = selectedSchedule?.id == schedule.id
                    VStack(alignment: .leading, spacing: 4) {
                        Text(schedule.name)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(2)
                        Spacer(minLength: 0)
                        Text(schedule.date, style: .date)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                        Text(String(localized: "\(schedule.items.count) elemente", comment: "Session row item count"))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .frame(height: 88, alignment: .topLeading)
                    .background(.quaternary.opacity(0.35),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? appHighlight : .clear, lineWidth: 2)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .onTapGesture { selectSchedule(schedule) }
                    .contextMenu { scheduleMenu(schedule) }
                }
            }
            .padding(12)
        }
    }

    var body: some View {
        ResizableSplit(storageKey: "split_schedule", minLeading: 240, maxFraction: 0.45) {
            // Schedule list (left third)
            VStack(spacing: 0) {
                LibraryHeader(
                    query: $scheduleQuery,
                    placeholder: String(localized: "Caută sesiuni…", comment: "Schedule search placeholder"),
                    viewMode: viewMode,
                    count: String(localized: "\(filteredSchedules.count) sesiuni", comment: "Schedule count")
                ) {
                    LibraryHeaderButton(systemImage: "square.and.arrow.down",
                                        help: String(localized: "Importă sesiuni (.tpschedule)", comment: "Tooltip")) {
                        importSessions()
                    }
                    LibraryHeaderButton(systemImage: "plus",
                                        help: String(localized: "Sesiune nouă", comment: "Tooltip"),
                                        prominent: true) {
                        showNewScheduleSheet = true
                    }
                }

                Divider()

                if viewMode.wrappedValue == .grid {
                    schedulesGrid
                } else {
                    schedulesList
                }
            }
        } trailing: {
            // Session detail (right two-thirds): running order + composer
            if let schedule = selectedSchedule {
                VStack(spacing: 0) {
                    HStack {
                        // Editable in place. A session made from a context
                        // menu gets a dated default name, and nothing in the
                        // app could change its name or date afterwards.
                        SessionNameField(schedule: schedule) { saveSessionDetails() }
                            .id(schedule.id)
                        DatePicker("", selection: Binding(get: { schedule.date },
                                                          set: { schedule.date = $0; saveSessionDetails() }),
                                   displayedComponents: .date)
                            .labelsHidden()
                            .controlSize(.small)
                            .fixedSize()
                        Spacer()
                        if runner.isRunning, runner.activeScheduleID == schedule.id {
                            Button {
                                runner.stop()
                            } label: {
                                Label(String(localized: "Oprește", comment: "Button — stop session"),
                                      systemImage: "stop.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .controlSize(.small)
                        } else {
                            Button {
                                runner.start(schedule, context: modelContext)
                            } label: {
                                Label(String(localized: "Pornește sesiunea", comment: "Button — start session runner"),
                                      systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(schedule.sortedItems.isEmpty)
                            .help(String(localized: "Rulează sesiunea element cu element (înainte/înapoi în panoul din dreapta).", comment: "Tooltip"))
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    Divider()

                    let items = schedule.sortedItems
                    if items.isEmpty {
                        ContentUnavailableView {
                            Label(String(localized: "Sesiune goal\u{0103}", comment: "Empty session"),
                                  systemImage: "list.bullet.rectangle")
                        } description: {
                            Text(String(localized: "Adaug\u{0103} c\u{00E2}ntece, versete, media sau text din compozitorul de mai jos \u{2014} totul direct din bibliotec\u{0103}.", comment: "Empty session hint"))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                    List(Array(items.enumerated()), id: \.element.id) { index, item in
                        ScheduleItemRow(
                            item: item,
                            isSelected: selectedItemID == item.id,
                            isMissing: missingItemIDs.contains(item.id),
                            isCurrent: runner.isRunning
                                && runner.activeScheduleID == schedule.id
                                && runner.itemIndex == index && !runner.isBetweenItems
                        )
                        .onTapGesture(count: 2) {
                            presentItem(item, at: index, in: schedule)
                        }
                        .onTapGesture {
                            selectedItemID = item.id
                            // While running, clicking an item JUMPS the session to it.
                            if runner.isRunning, runner.activeScheduleID == schedule.id {
                                runner.jump(toItem: index, context: modelContext)
                            }
                        }
                        .contextMenu {
                            Button(String(localized: "Show", comment: "Context menu")) {
                                presentItem(item, at: index, in: schedule)
                            }
                            if item.itemType == "text" {
                                // A typo in a text item could only be fixed by
                                // deleting it and adding it again.
                                Button(String(localized: "Edit…", comment: "Context menu")) {
                                    editTitle = item.title
                                    editContent = item.content
                                    editingItem = item
                                }
                            }
                            Divider()
                            Button {
                                moveItem(item, direction: -1, in: schedule)
                            } label: {
                                Label(String(localized: "Mută sus", comment: "Context menu"), systemImage: "arrow.up")
                            }
                            .disabled(index == 0)
                            Button {
                                moveItem(item, direction: +1, in: schedule)
                            } label: {
                                Label(String(localized: "Mută jos", comment: "Context menu"), systemImage: "arrow.down")
                            }
                            .disabled(index == items.count - 1)
                            Divider()
                            Button(String(localized: "Delete", comment: "Context menu"), role: .destructive) {
                                let running = runner.activeScheduleID == schedule.id
                                let current = running ? runner.currentItemID(context: modelContext) : nil
                                modelContext.delete(item)
                                modelContext.saveOrReport()
                                if running {
                                    runner.reanchor(to: current == item.id ? nil : current, context: modelContext)
                                }
                                refreshMissing(in: schedule)
                            }
                        }
                    }
                    .listStyle(.plain)
                    }

                    Divider()
                    ScheduleContentPicker(schedule: schedule) {
                        refreshMissing(in: schedule)
                    }
                }
                .task(id: missingRefreshKey(schedule)) {
                    refreshMissing(in: schedule)
                }
            } else {
                ContentUnavailableView {
                    Label(String(localized: "Nicio sesiune selectat\u{0103}", comment: "Placeholder"),
                          systemImage: "list.bullet.rectangle")
                } description: {
                    Text(String(localized: "Alege o sesiune din st\u{00E2}nga sau creeaz\u{0103} una nou\u{0103}.", comment: "Placeholder message"))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $showNewScheduleSheet) {
            NewScheduleSheet()
        }
        .onKeyWindowNotification(.addScheduleItem) { _ in
            // The inline composer replaced the old Add Item sheet.
            if selectedSchedule != nil {
                UserDefaults.standard.set(true, forKey: "scheduleComposerOpen")
            }
        }
        .onKeyWindowNotification(.newSchedule) { _ in
            showNewScheduleSheet = true
        }
        .alert(String(localized: "Edit text item", comment: "Alert title"),
               isPresented: Binding(get: { editingItem != nil }, set: { if !$0 { editingItem = nil } })) {
            TextField(String(localized: "Title", comment: "Field"), text: $editTitle)
            TextField(String(localized: "Text", comment: "Field"), text: $editContent, axis: .vertical)
            Button(String(localized: "Save", comment: "Button")) {
                if let item = editingItem {
                    item.title = editTitle
                    item.content = editContent
                    modelContext.saveOrReport()
                    Notification.Name.postLibraryChange(.session)
                    // The item on the output right now: show the corrected
                    // text, as an edit to a live song does. The old text
                    // stayed up until the operator left the item and came back.
                    if runner.isRunning, runner.currentItemID(context: modelContext) == item.id {
                        runner.presentCurrent(context: modelContext)
                    }
                }
                editingItem = nil
            }
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) { editingItem = nil }
        }
        .alert(
            archiveResultMessage ?? "",
            isPresented: Binding(get: { archiveResultMessage != nil },
                                 set: { if !$0 { archiveResultMessage = nil } })
        ) {
            Button(String(localized: "OK", comment: "Alert button")) { archiveResultMessage = nil }
        }
        // ONE selection. ⌘K and Spotlight set the library's selection; this
        // view kept its own, so a session opened from search showed in the
        // right panel and not here — and new items went to a different session
        // depending on which way they were added.
        .onAppear {
            if let chosen = libraryManager.selectedSchedule, chosen.id != selectedSchedule?.id {
                selectedSchedule = chosen
            }
        }
        .onChange(of: libraryManager.selectedSchedule?.id) { _, newID in
            guard newID != selectedSchedule?.id else { return }
            selectedSchedule = libraryManager.selectedSchedule
        }
        .confirmDestructive(
            String(localized: "Delete Session", comment: "Alert title"),
            item: $scheduleToDelete,
            name: { $0.name },
            perform: { deleteSchedule($0) }
        )
    }

    // MARK: - Import / Export (.tpschedule)

    private func exportSession(_ schedule: ServiceSchedule) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(exportedAs: "com.robyrew.toppresenter.schedule")]
        panel.nameFieldStringValue = ExportNaming.filename(
            schedule.name,
            qualifier: schedule.date.formatted(.iso8601.year().month().day().dateSeparator(.dash)),
            format: .session)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SessionArchiveService.export(schedule).write(to: url)
        } catch {
            archiveResultMessage = String(localized: "Exportul a eșuat: \(error.localizedDescription)", comment: "Export error")
        }
    }

    /// Sessions import through the ONE sheet, like everything else. This used
    /// to be a bare panel with its own one-level folder walk and its own
    /// duplicate behaviour (none), which is exactly the fragmentation the
    /// universal sheet exists to remove.
    private func importSessions() {
        NotificationCenter.default.post(name: .importFiles, object: nil,
                                        userInfo: ["kinds": [ImportKind.session.rawValue]])
    }

    private func deleteSchedule(_ schedule: ServiceSchedule) {
        if selectedSchedule?.id == schedule.id {
            selectedSchedule = nil
        }
        // The preview panel reads the LIBRARY's selection, and the runner its
        // own id — both were left on the deleted session.
        if libraryManager.selectedSchedule?.id == schedule.id {
            libraryManager.selectedSchedule = nil
        }
        if runner.activeScheduleID == schedule.id {
            runner.stop()
        }
        modelContext.delete(schedule)
        modelContext.saveOrReport()
        Notification.Name.postLibraryChange(.session)
    }

    /// Present via THE one presenter (SessionRunner): jump when this schedule is
    /// running, one-shot resolution otherwise.
    private func presentItem(_ item: ScheduleItem, at index: Int, in schedule: ServiceSchedule) {
        selectedItemID = item.id
        if runner.isRunning, runner.activeScheduleID == schedule.id {
            runner.jump(toItem: index, context: modelContext)
        } else {
            runner.presentOnce(item, context: modelContext)
        }
    }

    private func moveItem(_ item: ScheduleItem, direction: Int, in schedule: ServiceSchedule) {
        var items = schedule.sortedItems
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        let target = idx + direction
        guard target >= 0, target < items.count else { return }
        let running = runner.activeScheduleID == schedule.id
        let current = running ? runner.currentItemID(context: modelContext) : nil
        // Renumber, then move by POSITION. Swapping two `order` values did
        // nothing at all when they were equal, which imported sessions have.
        items.swapAt(idx, target)
        for (position, entry) in items.enumerated() { entry.order = position }
        modelContext.saveOrReport()
        if running { runner.reanchor(to: current, context: modelContext) }
    }

    /// Cheap identity for when the missing-check must re-run.
    ///
    /// The items' ids, not their count: importing a newer copy of the session
    /// replaces every item, usually with as many as before, and the missing
    /// marks then stayed those of the deleted ones.
    private func missingRefreshKey(_ schedule: ServiceSchedule) -> Int {
        var hasher = Hasher()
        hasher.combine(schedule.id)
        for id in schedule.items.map(\.id).sorted(by: { $0.uuidString < $1.uuidString }) { hasher.combine(id) }
        return hasher.finalize()
    }

    private func refreshMissing(in schedule: ServiceSchedule) {
        missingItemIDs = Set(schedule.sortedItems
            .filter { SessionService.isMissing($0, context: modelContext) }
            .map(\.id))
    }
}

// MARK: - Session name

/// The session's name, typed as a draft and stored on Return or when the
/// field loses focus. Bound straight to the model it changed the name in
/// memory on every key, but saved and announced it only on Return: after a
/// click elsewhere ⌘K and Spotlight kept the old name, and an emptied field
/// stored a session with no name.
private struct SessionNameField: View {
    let schedule: ServiceSchedule
    let onCommit: () -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(String(localized: "Session name", comment: "Field"), text: $draft)
            .textFieldStyle(.plain)
            .font(.headline)
            .focused($focused)
            .onSubmit { commit() }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            .onChange(of: schedule.name, initial: true) { _, name in if !focused { draft = name } }
            .onDisappear { commit() }
    }

    private func commit() {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { draft = schedule.name; return }
        guard name != schedule.name else { return }
        schedule.name = name
        onCommit()
    }
}

// MARK: - Schedule Item Row
struct ScheduleItemRow: View {
    let item: ScheduleItem
    let isSelected: Bool
    /// Library reference no longer resolves — greyed out + warning icon.
    var isMissing: Bool = false
    /// The running session is ON this item right now.
    var isCurrent: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconForType(item.itemType))
                .foregroundStyle(.secondary)
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                // Bible items persist their reference in the translation's
                // language; show it in the app's. Gated on the type on purpose —
                // a song called „Iona 2" must not become „Jonah 2".
                Text(item.itemType == "bible"
                     ? BibleBookLocalization.localizedReference(item.title)
                     : item.title)
                    .font(.body)
                    .lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer()

            if isMissing {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .help(String(localized: "Element lipsă din bibliotecă", comment: "Missing session item badge"))
            }
            if isCurrent {
                Image(systemName: "play.circle.fill")
                    .font(.caption)
                    .foregroundStyle(appAccent)
                    .help(String(localized: "Elementul curent al sesiunii", comment: "Current session item badge"))
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 8)
        .opacity(isMissing ? 0.5 : 1)
        .background(
            isCurrent ? appAccent.opacity(0.22)
                : isSelected ? appHighlight.opacity(0.12) : Color.clear,
            in: RoundedRectangle(cornerRadius: 4)
        )
    }

    private func iconForType(_ type: String) -> String {
        switch type {
        case "bible": return "book.fill"
        case "song": return "music.note"
        case "text": return "text.alignleft"
        case "media": return "photo"
        case "blank": return "rectangle"
        default: return "doc"
        }
    }
}

// MARK: - New Schedule Sheet
struct NewScheduleSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var date = Date()
    @State private var notes = ""

    var body: some View {
        VStack(spacing: 20) {
            Text(String(localized: "New Schedule", comment: "Sheet title"))
                .font(.title2.bold())

            Form {
                TextField(
                    String(localized: "Name", comment: "Form label"),
                    text: $name
                )
                DatePicker(
                    String(localized: "Date", comment: "Form label"),
                    selection: $date,
                    displayedComponents: .date
                )
                TextField(
                    String(localized: "Notes", comment: "Form label"),
                    text: $notes,
                    axis: .vertical
                )
                .lineLimit(3...6)
            }
            .formStyle(.grouped)

            HStack {
                Button(String(localized: "Cancel", comment: "Button")) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(String(localized: "Create", comment: "Button")) {
                    let schedule = ServiceSchedule(
                        name: name.isEmpty
                            ? String(localized: "Untitled Schedule", comment: "Default name")
                            : name,
                        date: date,
                        notes: notes
                    )
                    modelContext.insert(schedule)
                    modelContext.saveOrReport()
                    // Without this the new session never reached ⌘K or Spotlight.
                    Notification.Name.postLibraryChange(.session)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

// MARK: - Schedule Content Picker (the composer)

/// The session COMPOSER — pinned under the running order. Everything is
/// pulled straight from the library: songs and media come from the
/// SearchIndex projections (instant on huge libraries, zero SwiftData
/// faulting per keystroke), Bible passages resolve through the SAME
/// reference parser ⌘K uses, over the active translation's verse index.
/// Adds go through SessionService drafts, so every item carries the stable
/// library-linked payload (nothing free-text unless you choose Text).
struct ScheduleContentPicker: View {
    let schedule: ServiceSchedule
    var onAdded: () -> Void = {}

    @Environment(\.modelContext) private var modelContext
    @Environment(SearchIndex.self) private var index
    @Environment(LibraryManager.self) private var libraryManager

    @AppStorage("scheduleComposerOpen") private var isOpen = true
    @State private var kind = "song"
    @State private var query = ""
    @State private var textTitle = ""
    @State private var textContent = ""
    @State private var addedNote = ""
    @State private var noteClearTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Label(String(localized: "Adaugă conținut", comment: "Composer title"),
                          systemImage: "plus.circle.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(appAccent)
                    if !addedNote.isEmpty {
                        Text(addedNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .transition(.opacity)
                    }
                    Spacer()
                    Image(systemName: isOpen ? "chevron.down" : "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if isOpen {
                VStack(spacing: 9) {
                    Picker("", selection: $kind) {
                        Text(String(localized: "Cântece", comment: "Composer kind")).tag("song")
                        Text(String(localized: "Biblie", comment: "Composer kind")).tag("bible")
                        Text(String(localized: "Media", comment: "Composer kind")).tag("media")
                        Text(String(localized: "Text", comment: "Composer kind")).tag("text")
                        Text(String(localized: "Negru", comment: "Composer kind")).tag("blank")
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    switch kind {
                    case "bible": bibleComposer
                    case "text": textComposer
                    case "blank": blankComposer
                    case "media": listComposer(mediaRows)
                    default: listComposer(songRows)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .frame(height: 236, alignment: .top)
            }
        }
        .background(.quaternary.opacity(0.25))
        .onChange(of: kind) { _, _ in query = "" }
        .onAppear {
            // Make sure the active translation's verse index is (being) built.
            if let id = libraryManager.selectedBibleModule?.id {
                index.indexVerses(moduleID: id)
            }
        }
    }

    // MARK: Pieces

    private var searchField: some View {
        LibrarySearchField(
            text: $query,
            placeholder: kind == "bible"
                ? String(localized: "Referință: Ioan 3:16-18, Psalmi 23…", comment: "Composer bible placeholder")
                : String(localized: "Caută în bibliotecă…", comment: "Composer search placeholder"),
            icon: kind == "bible" ? "book.fill" : "magnifyingglass",
            answersFocusCommand: false
        )
    }

    private struct PickerEntry: Identifiable {
        let id: String
        let icon: String
        let tint: Color
        let title: String
        let subtitle: String
        let add: () -> Void
    }

    @ViewBuilder
    private func listComposer(_ rows: [PickerEntry]) -> some View {
        searchField
        if rows.isEmpty {
            Text(String(localized: "Niciun rezultat.", comment: "Composer empty"))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(rows) { row in
                        HStack(spacing: 8) {
                            Image(systemName: row.icon)
                                .font(.caption)
                                .foregroundStyle(row.tint)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(row.title).font(.callout).lineLimit(1)
                                if !row.subtitle.isEmpty {
                                    Text(row.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            Button(action: row.add) {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundStyle(appAccent)
                            }
                            .buttonStyle(.plain)
                            .help(String(localized: "Adaugă la sesiune", comment: "Tooltip"))
                        }
                        .padding(.vertical, 3)
                        .padding(.horizontal, 6)
                    }
                }
            }
        }
    }

    private var songRows: [PickerEntry] {
        index.searchSongs(query, limit: 30).map { entry in
            PickerEntry(id: "song:\(entry.id)", icon: "music.note", tint: appAccent,
                        title: entry.title,
                        subtitle: entry.author.isEmpty ? entry.collectionName : entry.author) {
                addSong(entry.id, title: entry.title)
            }
        }
    }

    private var mediaRows: [PickerEntry] {
        let entries = query.trimmingCharacters(in: .whitespaces).isEmpty
            ? Array(index.media.prefix(30))
            : index.searchMedia(query, limit: 30)
        return entries.map { entry in
            PickerEntry(id: "media:\(entry.id)",
                        icon: (MediaKind(rawValue: entry.mediaType) ?? .image).systemImage,
                        tint: appAccent, title: entry.name, subtitle: entry.mediaType.capitalized) {
                addMedia(entry.id, name: entry.name)
            }
        }
    }

    // MARK: Bible

    private var referenceMatch: BibleReferenceMatch? {
        BibleReferenceParser.parse(query, books: index.books)
    }

    private var referenceVerses: [VerseIndexEntry] {
        guard let r = referenceMatch else { return [] }
        return index.verses.filter {
            $0.bookNumber == r.bookNumber && $0.chapter == r.chapter
                && (r.verseStart == nil || ($0.verse >= r.verseStart! && $0.verse <= (r.verseEnd ?? r.verseStart!)))
        }
    }

    @ViewBuilder
    private var bibleComposer: some View {
        searchField
        let verses = referenceVerses
        if let first = verses.first, let last = verses.last {
            // Saved into the session and projected from it — translation's
            // language, whatever the source file named its books.
            let book = BibleBookLocalization.localizedName(
                for: first.bookName, language: libraryManager.selectedBibleModule?.language ?? "")
            let reference = first.verse == last.verse
                ? "\(book) \(first.chapter):\(first.verse)"
                : "\(book) \(first.chapter):\(first.verse)-\(last.verse)"
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    // `reference` itself is what gets SAVED and presented, so it
                    // keeps the translation's wording — only the label localizes.
                    Text(BibleBookLocalization.localizedReference(reference))
                        .font(.callout.weight(.semibold))
                    Text(String(localized: "\(verses.count) versete", comment: "Composer verse count"))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        addBible(verses: verses, reference: reference)
                    } label: {
                        Label(String(localized: "Adaugă", comment: "Button"), systemImage: "plus")
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                Text(verses.prefix(4).map { "(\($0.verse)) \($0.text)" }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(5)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Spacer(minLength: 0)
        } else {
            Text(query.trimmingCharacters(in: .whitespaces).isEmpty
                 ? String(localized: "Scrie o referință — pasajul se leagă de traducerea activă (\(libraryManager.selectedBibleModule?.abbreviation ?? "–")).", comment: "Composer bible hint")
                 : String(localized: "Referință nerecunoscută.", comment: "Composer bible no match"))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Text / blank

    @ViewBuilder
    private var textComposer: some View {
        TextField(String(localized: "Titlu", comment: "Composer text title"), text: $textTitle)
            .textFieldStyle(.roundedBorder)
        TextField(String(localized: "Conținut…", comment: "Composer text content"),
                  text: $textContent, axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .lineLimit(3...5)
        HStack {
            Spacer()
            Button {
                SessionService.append(.text(title: textTitle, content: textContent),
                                      to: schedule, context: modelContext)
                noteAdded(textTitle.isEmpty ? String(localized: "Text", comment: "Composer note") : textTitle)
                textTitle = ""; textContent = ""
            } label: {
                Label(String(localized: "Adaugă", comment: "Button"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(textTitle.trimmingCharacters(in: .whitespaces).isEmpty
                      && textContent.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private var blankComposer: some View {
        VStack(spacing: 10) {
            Text(String(localized: "Un moment de ecran negru în sesiune (rugăciune, tranziție).", comment: "Composer blank hint"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                SessionService.append(.blank, to: schedule, context: modelContext)
                noteAdded(String(localized: "Ecran negru", comment: "Composer note"))
            } label: {
                Label(String(localized: "Adaugă ecran negru", comment: "Button"), systemImage: "rectangle.fill")
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Adds (predicate + fetchLimit 1 — never fetch-all)

    private func addSong(_ id: UUID, title: String) {
        var d = FetchDescriptor<Song>(predicate: Song.predicate(forID: id))
        d.fetchLimit = 1
        guard let song = (try? modelContext.fetch(d))?.first else { return }
        SessionService.append(.song(song, version: nil), to: schedule, context: modelContext)
        noteAdded(title)
    }

    private func addMedia(_ id: UUID, name: String) {
        var d = FetchDescriptor<MediaItem>(predicate: MediaItem.predicate(forID: id))
        d.fetchLimit = 1
        guard let media = (try? modelContext.fetch(d))?.first else { return }
        SessionService.append(.media(media), to: schedule, context: modelContext)
        noteAdded(name)
    }

    private func addBible(verses: [VerseIndexEntry], reference: String) {
        guard let first = verses.first, let last = verses.last else { return }
        let snapshot = verses.map { "(\($0.verse)) \($0.text)" }.joined(separator: " ")
        SessionService.append(
            .bible(translation: libraryManager.selectedBibleModule?.abbreviation ?? "",
                   bookNumber: first.bookNumber, bookName: first.bookName,
                   chapter: first.chapter, verseStart: first.verse, verseEnd: last.verse,
                   displayReference: reference, snapshotText: snapshot,
                   moduleID: libraryManager.selectedBibleModule?.id),
            to: schedule, context: modelContext
        )
        noteAdded(reference)
    }

    private func noteAdded(_ what: String) {
        onAdded()
        withAnimation(.easeOut(duration: 0.15)) {
            addedNote = String(localized: "„\(what)” adăugat ✓", comment: "Composer added note")
        }
        noteClearTask?.cancel()
        noteClearTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { addedNote = "" }
        }
    }
}
