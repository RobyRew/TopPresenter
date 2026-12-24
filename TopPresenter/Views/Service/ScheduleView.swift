//
//  ScheduleView.swift
//  TopPresenter
//
//  Services: all of them, or the one that is open.
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ScheduleView: View {
    @Environment(LibraryManager.self) private var library
    @State private var makesNew = false

    var body: some View {
        Group {
            if let service = library.selectedSchedule {
                ServicePage(service: service).id(service.id)
            } else {
                AllServices { makesNew = true }
            }
        }
        .sheet(isPresented: $makesNew) { ServiceSheet(service: nil) { library.selectedSchedule = $0 } }
        .onLibraryAction(of: .schedule) { action in if action == .newSession { makesNew = true } }
    }
}

// MARK: - All services

private struct AllServices: View {
    let makeNew: () -> Void
    @Query(sort: \ServiceSchedule.date, order: .reverse) private var services: [ServiceSchedule]
    @State private var query = ""

    /// By name and by notes: a service is remembered by what was in it as often
    /// as by its title.
    private var shown: [ServiceSchedule] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return services }
        return services.filter { "\($0.name)\n\($0.notes)".range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Those that come next first, the nearest on top; then the past ones.
    private var months: [(title: String, services: [ServiceSchedule])] {
        let today = Calendar.current.startOfDay(for: .now), shown = shown
        let next = Array(shown.filter { $0.date >= today }.reversed())
        let past = Dictionary(grouping: shown.filter { $0.date < today }) { Calendar.current.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
        return (next.isEmpty ? [] : [(String(localized: "Coming up", comment: "Heading — services"), next)])
            + past.sorted { $0.key > $1.key }.map { ($0.key.formatted(.dateTime.month(.wide).year()), $0.value) }
    }

    var body: some View {
        if services.isEmpty {
            EmptyStage(title: String(localized: "No services yet", comment: "Empty state"),
                       text: String(localized: "A service holds what is shown in it, in order: songs, verses, pictures, videos and text.", comment: "Empty state"),
                       systemImage: "calendar") {
                Button(String(localized: "New service", comment: "Button"), action: makeNew).buttonStyle(.primary)
                Button(String(localized: "Import…", comment: "Button")) { Notification.Name.postImport(.session) }.buttonStyle(.tile)
            }
            .background(Palette.stage)
        } else {
            Stage {
                StageHeader(title: String(localized: "All services", comment: "Sidebar item")) {
                    FactLine(String(localized: "\(shown.count) services", comment: "How many"))
                } actions: {
                    FilterField(text: $query, prompt: String(localized: "Filter services", comment: "Field")).frame(width: 200)
                    AddButton(title: String(localized: "New service", comment: "Button")) {
                        Button(String(localized: "New service…", comment: "Menu"), systemImage: "plus", action: makeNew)
                        Button(String(localized: "Importă sesiuni…", comment: "Menu item"), systemImage: "square.and.arrow.down") { Notification.Name.postImport(.session) }
                    }
                }
            } content: { _ in
                if shown.isEmpty {
                    EmptyStage(title: String(localized: "Niciun rezultat", comment: "Empty state"), text: query, systemImage: "magnifyingglass")
                } else {
                    ScrollView { rows }
                }
            }
        }
    }

    private var rows: some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(months, id: \.title) { month in
                Text(month.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.secondary).padding(.top, 18).padding(.bottom, 4)
                ForEach(month.services) { ServiceRow(service: $0) }
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }
}

private struct ServiceRow: View {
    let service: ServiceSchedule
    @Environment(LibraryManager.self) private var library
    @Environment(SessionRunner.self) private var runner
    @Environment(PresentationManager.self) private var pm
    @State private var isHovered = false

    var body: some View {
        let isLive = runner.activeScheduleID == service.id && pm.liveContent.isLive
        Button { library.selectedSchedule = service } label: {
            HStack(spacing: 12) {
                DateTile(date: service.date, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(service.name).font(.system(size: 14, weight: .semibold))
                    Text(facts).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                if isLive { OnScreenWord() }
                Text(String(localized: "\(service.items.count) items", comment: "Of a service")).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .frame(height: 56)
            .background(isHovered ? Palette.hover : .clear, in: .rect(cornerRadius: Corner.card, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .modifier(TakesIntoService(service: service))
        .modifier(ServiceMenu(service: service))
    }

    private var facts: String {
        let day = service.date.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
        let notes = service.notes.split(separator: "\n").first.map(String.init) ?? ""
        return notes.isEmpty ? day : "\(day)  ·  \(notes)"
    }
}

/// What can be done with a service, wherever it is listed.
struct ServiceMenu: ViewModifier {
    let service: ServiceSchedule
    @State private var toDelete: ServiceSchedule?
    @State private var isEditing = false
    @Environment(\.modelContext) private var context
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues

    func body(content: Content) -> some View {
        content
            .contextMenu { ServiceMenuButtons(service: service, edit: { isEditing = true }, delete: { toDelete = service }) }
            .modifier(ServiceDialogs(service: service, isEditing: $isEditing, toDelete: $toDelete))
    }
}

struct ServiceMenuButtons: View {
    let service: ServiceSchedule
    let edit: () -> Void
    let delete: () -> Void
    @Environment(SessionRunner.self) private var runner
    @Environment(Cues.self) private var cues

    var body: some View {
        Button(String(localized: "Name, date and notes…", comment: "Menu — of a service"), systemImage: "pencil", action: edit)
        Button(String(localized: "Exportă sesiunea…", comment: "Context menu"), systemImage: "square.and.arrow.up") { ServiceFile.export(service) }
        if runner.activeScheduleID == service.id {
            Button(String(localized: "End the service", comment: "Button — nothing follows from it any more"), systemImage: "flag.checkered", action: cues.endService)
        }
        Divider()
        Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive, action: delete)
    }
}

struct ServiceDialogs: ViewModifier {
    let service: ServiceSchedule
    @Binding var isEditing: Bool
    @Binding var toDelete: ServiceSchedule?
    @Environment(\.modelContext) private var context
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isEditing) { ServiceSheet(service: service) }
            .confirmDestructive(String(localized: "Delete Session", comment: "Alert title"), item: $toDelete, name: \.name) { service in
                if library.selectedSchedule?.id == service.id { library.selectedSchedule = nil }
                if cues.runner.activeScheduleID == service.id { cues.endService() }
                context.delete(service)
                context.saveOrReport()
                Notification.Name.postLibraryChange(.session)
            }
    }
}

enum ServiceFile {
    static func export(_ service: ServiceSchedule) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(exportedAs: "com.robyrew.toppresenter.schedule")]
        panel.nameFieldStringValue = ExportNaming.filename(
            service.name, qualifier: service.date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()), format: .session)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SessionArchiveService.export(service).write(to: url, options: .atomic)
            AppNotices.shared.done(String(localized: "Session exported", comment: "Notice"), url.lastPathComponent)
        } catch {
            AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
        }
    }
}

/// A new service, or what one is called, when it is and what is noted on it.
struct ServiceSheet: View {
    let service: ServiceSchedule?
    var made: (ServiceSchedule) -> Void = { _ in }
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var date = Date()
    @State private var notes = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(service == nil ? String(localized: "New service", comment: "Button") : String(localized: "Service", comment: "Sheet title")).font(.system(size: 17, weight: .bold))
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text(String(localized: "Name", comment: "Form label"))
                    // Without a name it is called after its date.
                    TextField(String(localized: "Name", comment: "Form label"), text: $name, prompt: Text(SessionService.defaultName(for: date))).labelsHidden()
                }
                GridRow {
                    Text(String(localized: "Date", comment: "Form label"))
                    DatePicker(String(localized: "Date", comment: "Form label"), selection: $date).labelsHidden()
                }
                GridRow {
                    Text(String(localized: "Notes", comment: "Form label"))
                    MultilineField(text: $notes, lines: 4...8)
                }
            }
            .font(.system(size: 13))
            HStack(spacing: 10) {
                Spacer()
                Button(String(localized: "Cancel", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
                Button(service == nil ? String(localized: "Create", comment: "Button") : String(localized: "Save", comment: "Button"), action: save)
                    .buttonStyle(.primary).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear {
            guard let service else { return }
            (name, date, notes) = (service.name, service.date, service.notes)
        }
    }

    private func save() {
        if let service {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            service.name = trimmed.isEmpty ? SessionService.defaultName(for: date) : trimmed
            service.date = date
            service.notes = notes
            context.saveOrReport()
            // ⌘K and Spotlight list the services.
            Notification.Name.postLibraryChange(.session)
        } else {
            made(SessionService.createSession(name: name, date: date, notes: notes, context: context))
        }
        dismiss()
    }
}
