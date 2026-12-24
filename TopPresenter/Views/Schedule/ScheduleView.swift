//
//  ScheduleView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The sessions beside the one that is selected.
struct ScheduleView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(SessionRunner.self) private var runner
    @Query(sort: \ServiceSchedule.date, order: .reverse) private var schedules: [ServiceSchedule]

    @State private var makesNew = false
    /// "Add Item" was chosen: the composer opens and takes the keyboard.
    @State private var asksToAdd = false
    @State private var toDelete: ServiceSchedule?
    @State private var query = ""
    @AppStorage("scheduleViewMode") private var viewMode = LibraryViewMode.list

    /// By name and by notes: a session is remembered by what was in it as often
    /// as by its title.
    private var shown: [ServiceSchedule] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return schedules }
        return schedules.filter { "\($0.name)\n\($0.notes)".range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    var body: some View {
        ResizableSplit(storageKey: "split_schedule", minLeading: 240, maxFraction: 0.45) {
            VStack(spacing: 0) {
                LibraryHeader(query: $query,
                              placeholder: String(localized: "Caută sesiuni…", comment: "Schedule search placeholder"),
                              viewMode: $viewMode,
                              count: String(localized: "\(shown.count) sesiuni", comment: "Schedule count"))
                Divider()
                if shown.isEmpty { empty } else if viewMode == .grid { grid } else { list }
            }
        } trailing: {
            if let schedule = libraryManager.selectedSchedule {
                SessionDetail(schedule: schedule, asksToAdd: $asksToAdd).id(schedule.id)
            } else {
                ContentUnavailableView(String(localized: "Nicio sesiune selectat\u{0103}", comment: "Placeholder"), systemImage: "list.bullet.rectangle",
                                       description: Text(String(localized: "Alege o sesiune din st\u{00E2}nga sau creeaz\u{0103} una nou\u{0103}.", comment: "Placeholder message")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sheet(isPresented: $makesNew) { NewScheduleSheet { libraryManager.selectedSchedule = $0 } }
        .onLibraryAction(of: .schedule) { action in
            switch action {
            case .newSession: makesNew = true
            case .addToSession: asksToAdd = libraryManager.selectedSchedule != nil
            default: break
            }
        }
        .confirmDestructive(String(localized: "Delete Session", comment: "Alert title"), item: $toDelete, name: { $0.name }, perform: delete)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(schedules.isEmpty ? String(localized: "Nicio sesiune", comment: "Empty state") : String(localized: "Niciun rezultat", comment: "Empty state"),
                  systemImage: "list.bullet.rectangle")
        } description: {
            Text(schedules.isEmpty ? String(localized: "O sesiune ține ordinea unui serviciu: cântece, versete, media și text.", comment: "Empty state message")
                 : String(localized: "Ajustează căutarea sau filtrele.", comment: "Empty"))
        } actions: {
            if schedules.isEmpty {
                Button(String(localized: "Sesiune nouă", comment: "Tooltip"), systemImage: "plus") { makesNew = true }.buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List(shown, selection: Binding(get: { libraryManager.selectedSchedule?.id },
                                       set: { id in if let id { libraryManager.selectedSchedule = schedules.first { $0.id == id } } })) { schedule in
            VStack(alignment: .leading, spacing: 2) {
                Text(schedule.name).fontWeight(.medium).lineLimit(1)
                facts(schedule)
            }
            .padding(.vertical, 2)
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let schedule = schedules.first(where: { ids.contains($0.id) }) { menu(schedule) }
        }
    }

    private var grid: some View {
        LibraryGrid(items: shown) { schedule in
            VStack(alignment: .leading, spacing: 4) {
                Text(schedule.name).font(.callout.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 0)
                facts(schedule)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .frame(height: 88)
            .libraryTile(isSelected: libraryManager.selectedSchedule?.id == schedule.id)
            .onTapGesture { libraryManager.selectedSchedule = schedule }
            .contextMenu { menu(schedule) }
        }
    }

    private func facts(_ schedule: ServiceSchedule) -> some View {
        (Text(schedule.date, style: .date) + Text(verbatim: " · ")
            + Text(String(localized: "\(schedule.items.count) elemente", comment: "Session row item count")))
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
    }

    @ViewBuilder private func menu(_ schedule: ServiceSchedule) -> some View {
        Button(String(localized: "Pornește sesiunea", comment: "Button — start session runner"), systemImage: "play.fill") {
            libraryManager.selectedSchedule = schedule
            runner.start(schedule, context: modelContext)
        }
        .disabled(schedule.items.isEmpty)
        Button(String(localized: "Exportă sesiunea…", comment: "Context menu"), systemImage: "square.and.arrow.up") { export(schedule) }
        Divider()
        Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive) { toDelete = schedule }
    }

    private func export(_ schedule: ServiceSchedule) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(exportedAs: "com.robyrew.toppresenter.schedule")]
        panel.nameFieldStringValue = ExportNaming.filename(
            schedule.name, qualifier: schedule.date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()), format: .session)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SessionArchiveService.export(schedule).write(to: url, options: .atomic)
            AppNotices.shared.done(String(localized: "Session exported", comment: "Notice"), url.lastPathComponent)
        } catch {
            AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
        }
    }

    private func delete(_ schedule: ServiceSchedule) {
        if libraryManager.selectedSchedule?.id == schedule.id { libraryManager.selectedSchedule = nil }
        if runner.activeScheduleID == schedule.id { runner.stop() }
        modelContext.delete(schedule)
        modelContext.saveOrReport()
        Notification.Name.postLibraryChange(.session)
    }
}
