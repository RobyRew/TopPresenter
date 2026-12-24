//
//  SessionDetail.swift
//  TopPresenter
//
//  One session: its name and date, the running order, and the composer that adds
//  to it.
//

import SwiftData
import SwiftUI

struct SessionDetail: View {
    let schedule: ServiceSchedule
    @Binding var asksToAdd: Bool

    @Environment(\.modelContext) private var modelContext
    @Environment(SessionRunner.self) private var runner
    @Environment(PresentationManager.self) private var pm
    @State private var selected: UUID?
    @State private var toDelete: ScheduleItem?
    /// Items that point at something the library no longer has.
    @State private var missing: Set<UUID> = []
    /// The text item being edited.
    @State private var editing: ScheduleItem?

    private var isRunning: Bool { runner.isRunning && runner.activeScheduleID == schedule.id }

    var body: some View {
        let items = schedule.sortedItems
        VStack(spacing: 0) {
            header(items)
            Divider()
            if items.isEmpty {
                ContentUnavailableView(String(localized: "Sesiune goal\u{0103}", comment: "Empty session"), systemImage: "list.bullet.rectangle",
                                       description: Text(String(localized: "Adaug\u{0103} c\u{00E2}ntece, versete, media sau text din compozitorul de mai jos \u{2014} totul direct din bibliotec\u{0103}.", comment: "Empty session hint")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                order(items)
            }
            Divider()
            ScheduleContentPicker(schedule: schedule, asksToAdd: $asksToAdd) { findMissing() }
        }
        .task(id: Set(items.map(\.id))) { findMissing() }
        .sheet(item: $editing) { item in TextItemSheet(item: item) { saveText(of: item) } }
        .confirmDestructive(String(localized: "Șterge din sesiune", comment: "Alert title — an item of a session"), item: $toDelete,
                            name: { $0.displayTitle }, perform: delete)
    }

    // MARK: Header

    private func header(_ items: [ScheduleItem]) -> some View {
        HStack {
            SessionNameField(schedule: schedule, onCommit: saveDetails)
            DatePicker(String(localized: "Date", comment: "Form label"),
                       selection: Binding(get: { schedule.date }, set: { schedule.date = $0; saveDetails() }), displayedComponents: .date)
                .labelsHidden().fixedSize()
            Spacer()
            if isRunning {
                Button(String(localized: "Oprește", comment: "Button — stop session"), systemImage: "stop.fill", action: runner.stopAndClear)
                    .buttonStyle(.borderedProminent).tint(.red)
            } else {
                Button(String(localized: "Pornește sesiunea", comment: "Button — start session runner"), systemImage: "play.fill") {
                    runner.start(schedule, context: modelContext)
                }
                .buttonStyle(.borderedProminent)
                .disabled(items.isEmpty)
                .help(String(localized: "Rulează sesiunea element cu element (înainte/înapoi în panoul din dreapta).", comment: "Tooltip"))
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private func saveDetails() {
        modelContext.saveOrReport()
        // ⌘K and Spotlight list the sessions.
        Notification.Name.postLibraryChange(.session)
    }

    // MARK: Running order

    private func order(_ items: [ScheduleItem]) -> some View {
        let live = isRunning && !runner.isBetweenItems && items.indices.contains(runner.itemIndex) ? items[runner.itemIndex].id : nil
        return List(selection: Binding(get: { selected }, set: { select($0, in: items) })) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                ScheduleItemLabel(number: index + 1, item: item,
                                  isCurrent: isRunning && runner.itemIndex == index && !runner.isBetweenItems,
                                  isMissing: missing.contains(item.id))
            }
            .onMove { move(items, from: $0, to: $1) }
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let index = items.firstIndex(where: { ids.contains($0.id) }) { menu(items, index) }
        } primaryAction: { ids in
            if let index = items.firstIndex(where: { ids.contains($0.id) }) { present(items, index) }
        }
        .onDeleteCommand { toDelete = items.first { $0.id == selected } }
        // A click on the row that is selected already is no change, and goes
        // nowhere. So the live item is the selected one, and none is once the
        // output was cleared: a click on any row then shows it.
        .onChange(of: live) { if isRunning { selected = live } }
        .onChange(of: pm.liveContent.isLive) { _, isLive in if isRunning, !isLive { selected = nil } }
    }

    @ViewBuilder private func menu(_ items: [ScheduleItem], _ index: Int) -> some View {
        let item = items[index]
        Button(String(localized: "Show", comment: "Context menu"), systemImage: "play.fill") { present(items, index) }
        if item.itemType == "text" {
            Button(String(localized: "Edit…", comment: "Context menu"), systemImage: "pencil") { editing = item }
        }
        Divider()
        Button(String(localized: "Mută sus", comment: "Context menu"), systemImage: "arrow.up") { move(items, from: [index], to: index - 1) }
            .disabled(index == 0)
        Button(String(localized: "Mută jos", comment: "Context menu"), systemImage: "arrow.down") { move(items, from: [index], to: index + 2) }
            .disabled(index == items.count - 1)
        Divider()
        Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive) { toDelete = item }
    }

    /// In a running session a click goes to the item.
    private func select(_ id: UUID?, in items: [ScheduleItem]) {
        guard id != selected else { return }
        selected = id
        if isRunning, let index = items.firstIndex(where: { $0.id == id }) { runner.jump(toItem: index, context: modelContext) }
    }

    private func present(_ items: [ScheduleItem], _ index: Int) {
        selected = items[index].id
        if isRunning { runner.jump(toItem: index, context: modelContext) } else { runner.presentOnce(items[index], context: modelContext) }
    }

    private func move(_ items: [ScheduleItem], from source: IndexSet, to target: Int) {
        var moved = items
        moved.move(fromOffsets: source, toOffset: target)
        runner.reorder(schedule, moving: Set(source.map { items[$0].id }), context: modelContext) {
            for (position, item) in moved.enumerated() { item.order = position }
            modelContext.saveOrReport()
        }
    }

    private func delete(_ item: ScheduleItem) {
        runner.reorder(schedule, moving: [item.id], context: modelContext) {
            modelContext.delete(item)
            modelContext.saveOrReport()
        }
        findMissing()
    }

    private func saveText(of item: ScheduleItem) {
        saveDetails()
        runner.textChanged(of: item, context: modelContext)
    }

    private func findMissing() {
        missing = Set(schedule.items.filter { SessionService.isMissing($0, context: modelContext) }.map(\.id))
    }
}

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

/// A text item. It was an alert, whose field takes Return as its button: the
/// text could have one line.
private struct TextItemSheet: View {
    let item: ScheduleItem
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var subtitle: String
    @State private var content: String

    init(item: ScheduleItem, onSave: @escaping () -> Void) {
        self.item = item
        self.onSave = onSave
        _title = State(initialValue: item.title)
        _subtitle = State(initialValue: item.subtitle)
        _content = State(initialValue: item.content)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(String(localized: "Title", comment: "Field"), text: $title)
                TextField(String(localized: "Subtitle", comment: "Text field"), text: $subtitle)
                LabeledContent(String(localized: "Text", comment: "Field")) { MultilineField(text: $content, lines: 5...12) }
            }
            .formStyle(.grouped)
            .navigationTitle(String(localized: "Edit text item", comment: "Alert title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel", comment: "Alert button")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save", comment: "Button")) {
                        item.title = title
                        item.subtitle = subtitle
                        item.content = content
                        onSave()
                        dismiss()
                    }
                }
            }
        }
        .frame(width: 460, height: 380)
    }
}
