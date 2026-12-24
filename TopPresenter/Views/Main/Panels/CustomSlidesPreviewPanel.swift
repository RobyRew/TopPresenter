//
//  CustomSlidesPreviewPanel.swift
//  TopPresenter
//

import SwiftUI
import SwiftData

struct CustomSlidesPreviewPanel: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(LibraryManager.self) private var library
    @Environment(SearchIndex.self) private var searchIndex
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \PresentationSlide.order) private var slides: [PresentationSlide]

    /// The slide with its live data filled in, as Show would project it.
    @State private var resolved: (title: String, subtitle: String, content: String)?

    private var index: Int? { library.selectedSlideID.flatMap { id in slides.firstIndex { $0.id == id } } }
    private var slide: PresentationSlide? { index.map { slides[$0] } }

    /// One of these slides is on the output: a step then goes there as well.
    private var deckIsLive: Bool {
        guard pm.liveContent.isLive, !pm.isBlackScreen, pm.liveContent.contentType == .text, let id = pm.liveCustomSlideID else { return false }
        return slides.contains { $0.id == id }
    }

    var body: some View {
        PresenterPanel(module: .customSlides) {
            PresentationPreviewCard(key: "text", next: resolved.map {
                .init(mainText: $0.content, reference: $0.title, subtitle: $0.subtitle, slideIndex: index ?? 0, slideCount: max(slides.count, 1))
            })
        } transport: {
            VStack(spacing: 8) {
                if let slide, let index {
                    TransportTitle(title: slide.displayTitle,
                                   systemImage: "rectangle.stack.fill") {
                        Text(verbatim: "\(index + 1)/\(slides.count)").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                TransportBar(
                    back: .init(isEnabled: (index ?? 0) > 0, help: String(localized: "Previous slide", comment: "Tooltip")) { step(-1) },
                    main: .init(isEnabled: slide != nil) { present(slide) },
                    forward: .init(isEnabled: (index ?? -1) + 1 < slides.count, help: String(localized: "Next slide", comment: "Tooltip")) { step(1) })
            }
        } extra: {
            EmptyView()
        }
        .task(id: slide.map { [$0.id.uuidString, $0.title, $0.subtitle, $0.content] }) {
            guard let slide else { resolved = nil; return }
            let texts = (title: slide.title, subtitle: slide.subtitle, content: slide.content)
            guard slide.tokenCount > 0 else { resolved = texts; return }
            // Typing settles first. What a web address answered is kept.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let filled = await SlideTokenResolver.resolveSlide(title: texts.title, subtitle: texts.subtitle, content: texts.content, context: tokens)
            if !Task.isCancelled { resolved = filled }
        }
    }

    private var tokens: SlideTokenContext { SlideTokenContext(index: searchIndex, modelContext: modelContext) }

    private func step(_ delta: Int) {
        let next = index.map { $0 + delta } ?? 0
        guard slides.indices.contains(next) else { return }
        let follows = deckIsLive
        library.selectedSlideID = slides[next].id
        if follows { present(slides[next]) }
    }

    private func present(_ slide: PresentationSlide?) {
        if let slide { pm.present(slide, in: slides, context: tokens) }
    }
}
