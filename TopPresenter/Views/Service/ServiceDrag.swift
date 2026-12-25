//
//  ServiceDrag.swift
//  TopPresenter
//
//  Songs, verses, pictures and presentations dragged onto a service, and what
//  is said when something was added to one.
//

import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// What is being dragged: it stays in the app, so it travels by a number.
struct DraggedContent: Codable, Transferable {
    let id: UUID

    @MainActor private static var held: (id: UUID, drafts: [SessionItemDraft])?

    @MainActor static func holding(_ drafts: [SessionItemDraft]) -> DraggedContent {
        let id = UUID()
        held = (id, drafts)
        return DraggedContent(id: id)
    }

    /// For a table of AppKit.
    var pasteboardItem: NSPasteboardItem? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        let item = NSPasteboardItem()
        item.setData(data, forType: NSPasteboard.PasteboardType("com.robyrew.toppresenter.service-content"))
        return item
    }

    @MainActor var drafts: [SessionItemDraft] { Self.held?.id == id ? Self.held?.drafts ?? [] : [] }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.robyrew.toppresenter.service-content"))
    }
}

extension View {
    /// Can be dragged onto a service, wherever one is listed.
    func draggedOntoServices(_ drafts: @escaping () -> [SessionItemDraft]) -> some View { modifier(DraggedOntoServices(drafts: drafts)) }
}

private struct DraggedOntoServices: ViewModifier {
    let drafts: () -> [SessionItemDraft]
    @Environment(\.isOpenedFile) private var isOpenedFile

    func body(content: Content) -> some View {
        if isOpenedFile { content } else { content.draggable(DraggedContent.holding(drafts())) }
    }
}

/// A row of a service takes what is let go over it.
struct TakesIntoService: ViewModifier {
    let service: ServiceSchedule
    @Environment(\.modelContext) private var context
    @State private var isTarget = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: DraggedContent.self) { dropped, _ in
                let drafts = dropped.flatMap(\.drafts)
                let added = drafts.compactMap { SessionService.append($0, to: service, context: context) }
                if let last = added.last { ServiceNotice.added(last.displayTitle, to: service) }
                return !added.isEmpty
            } isTargeted: { isTarget = $0 }
            .background { if isTarget { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).fill(appAccent.opacity(0.22)).padding(-4) } }
    }
}

enum ServiceNotice {
    static func added(_ name: String, to service: ServiceSchedule) {
        AppNotices.shared.done(String(localized: "Added to “\(service.name)”", comment: "Notice — the name of a service"), name)
    }
}

/// "Add to Christmas Eve" in the head of a song, a chapter, a presentation: the
/// service that is open or comes next, and the others in its menu.
struct AddToServiceButton: View {
    /// "Add chapter 2", where the page holds more than one thing to add; else
    /// the button names the service.
    let what: String?
    /// Made when it is asked for; nil: there is nothing to add.
    let draft: () -> SessionItemDraft?
    @Query private var next: [ServiceSchedule]
    @Query private var last: [ServiceSchedule]
    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var context
    @Environment(\.isOpenedFile) private var isOpenedFile
    @State private var isAdded = false

    init(_ what: String? = nil, draft: @escaping () -> SessionItemDraft?) {
        self.what = what
        self.draft = draft
        _next = Query(.services(planned: true, most: 1))
        _last = Query(.services(planned: false, most: 1))
    }

    /// The open one, else the next one, else the last one.
    private var service: ServiceSchedule? {
        library.selectedSchedule ?? next.first ?? last.first
    }

    var body: some View { if !isOpenedFile { button } }

    @ViewBuilder private var button: some View {
        let shape = RoundedRectangle(cornerRadius: Corner.control, style: .continuous)
        let place = service.map { String(localized: "Add to \($0.name)", comment: "Button — the name of a service") } ?? String(localized: "Add to a new service", comment: "Button")
        HStack(spacing: 0) {
            Button { add(to: service) } label: {
                Label(isAdded ? String(localized: "Added", comment: "Button, for a moment after the click") : what ?? place, systemImage: isAdded ? "checkmark" : "plus")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(maxWidth: 200)
            }
            .buttonStyle(.quiet)
            .help(place)
            Rectangle().fill(Palette.hairline).frame(width: 1, height: 28)
            Menu {
                ServiceMenuItems(draft: draft) { _ in say() }
            } label: { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)) }
                .menuStyle(.button).buttonStyle(QuietButtonStyle()).menuIndicator(.hidden).fixedSize()
                .help(String(localized: "Another service", comment: "Menu"))
                .accessibilityLabel(String(localized: "Another service", comment: "Menu"))
        }
        .background(Palette.raised, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Palette.hairline, lineWidth: 1) }
    }

    private func add(to service: ServiceSchedule?) {
        guard let draft = draft() else { return }
        let service = service ?? SessionService.createSession(name: "", context: context)
        if SessionService.append(draft, to: service, context: context) != nil { say() }
    }

    private func say() {
        isAdded = true
        Task {
            try? await Task.sleep(for: .seconds(1))
            isAdded = false
        }
    }
}

/// The same as a menu, on a row.
struct AddToServiceMenu: View {
    let draft: () -> SessionItemDraft?
    @Environment(\.isOpenedFile) private var isOpenedFile

    var body: some View {
        if !isOpenedFile {
            Menu { ServiceMenuItems(draft: draft) } label: {
                Label(String(localized: "Add to a service", comment: "Menu"), systemImage: "text.badge.plus")
            }
        }
    }
}

private extension FetchDescriptor<ServiceSchedule> {
    /// From today on, the nearest first; else those before, the last first. With
    /// more than ten of them planned, this Sunday was not among the ten newest.
    static func services(planned: Bool, most: Int) -> Self {
        let today = Calendar.current.startOfDay(for: .now)
        var some = planned ? Self(predicate: #Predicate { $0.date >= today }, sortBy: [SortDescriptor(\.date)])
            : Self(predicate: #Predicate { $0.date < today }, sortBy: [SortDescriptor(\.date, order: .reverse)])
        some.fetchLimit = most
        return some
    }
}

private struct ServiceMenuItems: View {
    let draft: () -> SessionItemDraft?
    /// Says so in its own way; without it a notice does.
    var added: ((ServiceSchedule) -> Void)?
    @Query private var planned: [ServiceSchedule]
    @Query private var past: [ServiceSchedule]
    @Environment(\.modelContext) private var context

    init(draft: @escaping () -> SessionItemDraft?, added: ((ServiceSchedule) -> Void)? = nil) {
        self.draft = draft
        self.added = added
        _planned = Query(.services(planned: true, most: 10))
        _past = Query(.services(planned: false, most: 10))
    }

    var body: some View {
        let services = planned + past.prefix(max(10 - planned.count, 3))
        ForEach(services) { service in
            Button { if let draft = draft() { append(draft, to: service) } } label: {
                Text(verbatim: "\(service.name) – \(service.date.formatted(date: .abbreviated, time: .omitted))")
            }
        }
        if !services.isEmpty { Divider() }
        Button(String(localized: "New service", comment: "Menu — make one and add to it"), systemImage: "plus") {
            // First what goes in it: with nothing to add, an empty one was left
            // behind.
            if let draft = draft() { append(draft, to: SessionService.createSession(name: "", context: context)) }
        }
    }

    private func append(_ draft: SessionItemDraft, to service: ServiceSchedule) {
        guard let item = SessionService.append(draft, to: service, context: context) else { return }
        if let added { added(service) } else { ServiceNotice.added(item.displayTitle, to: service) }
    }
}
