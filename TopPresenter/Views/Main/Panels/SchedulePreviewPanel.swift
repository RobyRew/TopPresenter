//
//  SchedulePreviewPanel.swift
//  TopPresenter
//

import SwiftUI
import SwiftData

struct SchedulePreviewPanel: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var library
    @Environment(SessionRunner.self) private var runner
    @Environment(\.modelContext) private var modelContext
    private let settings = SongSlideSettings()

    /// The running session, else the one selected in the list.
    private var schedule: ServiceSchedule? {
        guard let id = runner.activeScheduleID else { return library.selectedSchedule }
        return (try? modelContext.fetch(FetchDescriptor<ServiceSchedule>(predicate: #Predicate { $0.id == id })))?.first
            ?? library.selectedSchedule
    }

    private var isRunning: Bool { runner.isRunning && runner.activeScheduleID == schedule?.id }

    var body: some View {
        let items = schedule?.sortedItems ?? []
        let index = isRunning ? min(runner.itemIndex, max(items.count - 1, 0)) : 0
        let item = items.indices.contains(index) ? items[index] : nil
        let resolved = item.map { SessionService.resolve($0, context: modelContext) }
        PresenterPanel(module: .schedule) {
            // In the profile the item projects in, not in that of the slides.
            PresentationPreviewCard(key: resolved?.profileKey ?? "text", next: item.flatMap { slide($0, resolved) }, placesBoxes: false)
        } transport: {
            transport(items, index, item)
        } extra: {
            runningOrder(items, index)
        }
    }

    // MARK: Transport

    @ViewBuilder
    private func transport(_ items: [ScheduleItem], _ index: Int, _ item: ScheduleItem?) -> some View {
        VStack(spacing: 8) {
            if let item {
                TransportTitle(title: item.displayTitle, systemImage: item.systemImage) {
                    if isRunning, let schedule {
                        let _ = settings.observe()
                        let slides = runner.slideCount(of: item, context: modelContext)
                        if slides > 1 {
                            Text(String(localized: "slide \(runner.slidePosition(in: schedule, modelContext) + 1)/\(slides)",
                                        comment: "Session panel: which slide of the current item is live"))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        if pm.isResolvingSlide { ProgressView().controlSize(.mini) }
                    }
                    Badge("\(index + 1)/\(items.count)")
                }
            }
            TransportBar(
                back: .init(isEnabled: isRunning, help: String(localized: "Slide-ul / elementul anterior", comment: "Tooltip")) {
                    runner.previous(context: modelContext)
                },
                main: isRunning
                    ? .init(title: String(localized: "Oprește", comment: "Control button — stop session"), systemImage: "stop.fill", isStop: true,
                            action: runner.stopAndClear)
                    : .init(title: String(localized: "Pornește sesiunea", comment: "Control button — start session"), isEnabled: item != nil) {
                        if let schedule { runner.start(schedule, context: modelContext) }
                    },
                forward: .init(isEnabled: isRunning, help: String(localized: "Slide-ul / elementul următor", comment: "Tooltip")) {
                    runner.next(context: modelContext)
                })
        }
    }

    // MARK: Running order

    private func runningOrder(_ items: [ScheduleItem], _ index: Int) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(String(localized: "Running Order", comment: "Section title")).font(.caption.weight(.semibold))
                    Spacer()
                    Text(String(localized: "\(items.count) items", comment: "Item count")).font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                ForEach(Array(items.enumerated()), id: \.element.id) { position, item in
                    let isCurrent = isRunning && !runner.isBetweenItems && position == index
                    Button { open(position) } label: {
                        ScheduleItemLabel(number: position + 1, item: item, isCurrent: isCurrent,
                                          isMissing: SessionService.isMissing(item, context: modelContext), isCompact: true)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(6)
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView(String(localized: "No schedule selected", comment: "Placeholder"), systemImage: "list.bullet.rectangle")
                    .controlSize(.small)
            }
        }
    }

    /// A click on an item starts a stopped session there.
    private func open(_ index: Int) {
        if isRunning { runner.jump(toItem: index, context: modelContext) }
        else if let schedule { runner.start(schedule, at: index, context: modelContext) }
    }

    // MARK: Preview

    private func slide(_ item: ScheduleItem, _ resolved: SessionResolution?) -> PresentationManager.SlideValues? {
        switch resolved {
        case let .bible(passage): .init(passage, layout: pm.bibleMultiVerse)
        case let .savedPassage(text, reference, translation): .init(mainText: text, reference: reference, translationName: translation)
        case let .song(song, version): firstSlide(of: song, version ?? song.activeVersion)
        case let .text(title, content): .init(mainText: content, reference: title, subtitle: item.subtitle)
        case let .media(item): .init(item)
        case let .missing(reason): .init(mainText: reason, reference: item.displayTitle)
        case .blank, nil: nil
        }
    }

    private func firstSlide(of song: Song, _ version: SongVersion?) -> PresentationManager.SlideValues {
        guard let first = SongSlideCache.slides(for: song, version: version).first else { return .init(mainText: song.title, reference: song.title) }
        return .init(first, of: song, version: version)
    }
}
