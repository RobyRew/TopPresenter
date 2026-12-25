//
//  SidebarView.swift
//  TopPresenter
//
//  The services that come next, the library, and the settings below them.
//

import AppKit
import Combine
import SwiftData
import SwiftUI

/// A page, or one service of the first page.
enum SidebarPlace: Hashable {
    case page(AppState.SidebarItem), service(UUID)
}

struct SidebarView: View {
    /// After a choice: the sidebar that lies over the page goes.
    var chose: () -> Void = {}
    @Environment(AppState.self) private var appState
    @Environment(LibraryManager.self) private var library
    @Environment(OpenedFiles.self) private var opened
    @Environment(\.openSettings) private var openSettings
    @Environment(\.modelContext) private var context

    /// "system" follows macOS Settings ▸ Appearance ▸ Sidebar icon size, small,
    /// medium and large are the native row sizes, "custom" is a size in points.
    @AppStorage("sidebarRowSizeOption") private var rowSize = "system"
    @AppStorage("sidebarCustomIconSize") private var customSize = 14.0
    /// The app stays open over night.
    @State private var today = Calendar.current.startOfDay(for: .now)

    var body: some View {
        List(selection: Binding(get: { place }, set: { if let place = $0 { go(to: place) } })) {
            if !opened.files.isEmpty {
                Section { row(.opened, opened.files.count == 1 ? opened.files[0].name : String(localized: "\(opened.files.count) files", comment: "Sidebar item — how many files are open")) } header: {
                    heading(AppState.SidebarItem.opened.localizedName)
                }
            }
            Section {
                UpcomingServices(from: today)
                row(.schedule, String(localized: "All services", comment: "Sidebar item"))
                row(.history, AppState.SidebarItem.history.localizedName)
            } header: { heading(String(localized: "Services", comment: "Sidebar item")) }
            Section {
                ForEach(AppState.SidebarItem.library) { row($0, $0.localizedName) }
            } header: { heading(String(localized: "Bibliotecă", comment: "Sidebar section")) }
            Section {
                ForEach([AppState.SidebarItem.screens, .stream, .cameras, .sound]) { row($0, $0.localizedName) }
            } header: { heading(String(localized: "Studio", comment: "Sidebar section — screens, the stream, cameras and sound")) }
        }
        .listStyle(.sidebar)
        .modifier(SidebarGround())
        .background { GreySelection() }
        .transformEnvironment(\.sidebarRowSize) { size in
            switch rowSize {
            case "small": size = .small
            case "medium": size = .medium
            case "large", "custom": size = .large
            default: break
            }
        }
        .font(rowSize == "custom" ? .system(size: min(max(customSize, 11), 20)) : nil)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button(String(localized: "Settings", comment: "Sidebar item"), systemImage: "gearshape") { openSettings() }.buttonStyle(.quiet)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
            today = Calendar.current.startOfDay(for: .now)
        }
    }

    /// nil: a service of the past is open, which has no row. With "All
    /// services" marked for it, a click on that changed nothing and did nothing.
    private var place: SidebarPlace? {
        if appState.selectedSidebarItem == .schedule, let service = library.selectedSchedule { return service.date >= today ? .service(service.id) : nil }
        return .page(appState.selectedSidebarItem)
    }

    private func go(to place: SidebarPlace) {
        switch place {
        case .page(let page):
            // "All services" is the page without one that is open.
            if page == .schedule { library.selectedSchedule = nil }
            appState.selectedSidebarItem = page
        case .service(let id):
            library.openService(id, in: context)
            appState.selectedSidebarItem = .schedule
        }
        chose()
    }

    private func heading(_ text: String) -> some View { Text(text).foregroundStyle(Palette.secondary) }

    private func row(_ page: AppState.SidebarItem, _ name: String) -> some View {
        Label {
            HStack(spacing: 6) {
                Text(name).truncationMode(.middle)
                if page == .stream { OnAirMark() }
            }
        } icon: { Image(systemName: page.systemImage).foregroundStyle(Palette.secondary) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .tag(SidebarPlace.page(page))
    }
}

/// On every page it can be seen that people are listening.
private struct OnAirMark: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        if studio.broadcast.isOnAir {
            Text(String(localized: "On air", comment: "State of the stream")).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.live)
        } else if studio.broadcast.isRecording {
            Image(systemName: "record.circle.fill").font(.system(size: 11)).foregroundStyle(Palette.live).accessibilityLabel(String(localized: "Recording", comment: "State"))
        }
    }
}

/// The ground of the lists beside it: the material of macOS 15 is lighter than
/// anything that can be pressed. Later ones have glass here.
private struct SidebarGround: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) { content } else {
            content.scrollContentBackground(.hidden).background { Palette.panel.ignoresSafeArea() }
        }
    }
}

/// The open page on grey, whatever has the keyboard. The table draws it in the
/// accent while it has it, and that colour says what comes next. The arrows are
/// for the page (`OutputKeys`).
private struct GreySelection: NSViewRepresentable {
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.lookLater() }

    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            lookLater()
        }

        /// In the next turn: the table is made after this view.
        func lookLater() { DispatchQueue.main.async { [weak self] in self?.look() } }

        private func look() {
            var place = superview
            while let view = place {
                if let table = Self.outline(in: view) { return table.refusesFirstResponder = true }
                place = view.superview
            }
        }

        private static func outline(in view: NSView) -> NSOutlineView? {
            if let table = view as? NSOutlineView { return table }
            for inner in view.subviews { if let table = outline(in: inner) { return table } }
            return nil
        }
    }
}

/// The width macOS keeps for the sidebar of every window it has seen.
enum SavedSidebar {
    static let narrowest: CGFloat = 180

    /// Those of earlier versions, whose sidebar could be narrower: macOS sets
    /// them without asking what the narrowest is now, and names were cut off.
    static func dropNarrow(in defaults: UserDefaults = .standard) {
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix("NSSplitView Subview Frames ") && key.hasSuffix("SidebarNavigationSplitView") {
            guard let first = (value as? [String])?.first?.components(separatedBy: ", "), first.count > 2, let width = Double(first[2]),
                  width > 0, width < narrowest else { continue }
            defaults.removeObject(forKey: key)
        }
    }
}

/// Today's and the next ones; the others are under "All services".
private struct UpcomingServices: View {
    @Query private var services: [ServiceSchedule]
    @Environment(SessionRunner.self) private var runner
    @Environment(PresentationManager.self) private var pm

    init(from day: Date) {
        var next = FetchDescriptor<ServiceSchedule>(predicate: #Predicate { $0.date >= day }, sortBy: [SortDescriptor(\.date), SortDescriptor(\.name)])
        next.fetchLimit = 3
        _services = Query(next)
    }

    var body: some View {
        ForEach(services) { service in
            HStack(spacing: 8) {
                DateTile(date: service.date)
                VStack(alignment: .leading, spacing: 1) {
                    Text(service.name)
                    if runner.activeScheduleID == service.id, pm.liveContent.isLive {
                        Text(pm.liveWords()).font(.system(size: 11, weight: .semibold)).foregroundStyle(pm.liveColor)
                    } else {
                        Text(service.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
            .contentShape(.rect)
            .tag(SidebarPlace.service(service.id))
            .modifier(TakesIntoService(service: service))
        }
    }
}

/// The day, as a leaf of a calendar.
struct DateTile: View {
    let date: Date
    var size: CGFloat = 24

    var body: some View {
        let isToday = Calendar.current.isDateInToday(date), shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        Text(date, format: .dateTime.day())
            .font(.system(size: size * 0.5, weight: isToday ? .bold : .semibold).monospacedDigit())
            .frame(width: size, height: size)
            .background(.primary.opacity(0.08), in: shape)
            // Around today. Not in the accent: that is what comes next.
            .overlay { if isToday { shape.strokeBorder(Palette.ink, lineWidth: 1.5) } }
            .accessibilityHidden(true)
    }
}
