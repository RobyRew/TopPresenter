//
//  CustomSlidesPreviewPanel.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 04/04/2026.
//

import SwiftUI
import SwiftData

/// Right-side panel for Custom Slides: preview, slide navigation, presentation controls, basic style settings.
struct CustomSlidesPreviewPanel: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(SearchIndex.self) private var searchIndex
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \PresentationSlide.order) private var slides: [PresentationSlide]

    /// The slide the editor selected, by id. A stored position went stale
    /// after a delete or an insert, so the panel previewed and projected a
    /// different slide than the editor showed; with nothing selected it
    /// showed slide 1.
    @State private var currentSlideID: UUID?

    private var currentSlideIndex: Int {
        guard let currentSlideID else { return -1 }
        return slides.firstIndex { $0.id == currentSlideID } ?? -1
    }

    private var currentSlide: PresentationSlide? {
        let i = currentSlideIndex
        return i >= 0 ? slides[i] : nil
    }

    /// One of these slides is on the output.
    private var deckIsLive: Bool {
        guard pm.liveContent.isLive, !pm.isBlackScreen, pm.liveContent.contentType == .text,
              let id = pm.liveCustomSlideID else { return false }
        return slides.contains { $0.id == id }
    }

    /// The selected slide is the one on the output. Show used to turn into
    /// Hide whenever ANYTHING was live, so advancing a live deck blanked it.
    private var isLive: Bool { deckIsLive && pm.liveCustomSlideID == currentSlideID }

    /// Select the neighbouring slide; while the deck is live, it follows.
    private func step(_ delta: Int) {
        let i = currentSlideIndex
        let next = i < 0 ? 0 : i + delta
        guard slides.indices.contains(next) else { return }
        let following = deckIsLive
        currentSlideID = slides[next].id
        if following { present(at: next) }
    }

    /// Through the token pipeline, as the editor presents: the panel used to
    /// project the raw {{…}} template.
    private func present(at index: Int) {
        guard slides.indices.contains(index) else { return }
        let slide = slides[index]
        let title = slide.title, content = slide.content, id = slide.id, count = slides.count
        let context = SlideTokenContext(index: searchIndex, modelContext: modelContext)
        Task {
            await pm.presentCustomSlide(title: title, content: content, slideID: id,
                                        slideIndex: index, slideCount: count, context: context)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(contentType: .customSlides)

            Divider()

            // Preview display — previews the selected slide before it goes live
            PresentationPreviewCard(formatHint: "text", pendingContent: .init(
                text: currentSlide?.content ?? "",
                reference: currentSlide?.title ?? ""
            ))
            .padding()

            Divider()

            // Slide navigation controls
            slideControlsBar
                .padding(.horizontal, 10)
                .padding(.vertical, 8)

            Divider()

            // Presentation controls
            PresentationControlsBar()
                .padding(.horizontal)
                .padding(.vertical, 8)

            Divider()

            Spacer()

            Divider()

            // Theme switcher + Layout Editor access
            PanelFooter(format: "text")
        }
        .background(.background)
        .onKeyWindowNotification(.slideSelected) { notification in
            // Kept even when the @Query does not hold the row yet (a slide
            // just added): the index is looked up on every render.
            currentSlideID = notification.object as? UUID
        }
    }

    // MARK: - Slide Controls Bar
    private var slideControlsBar: some View {
        VStack(spacing: 6) {
            // Current slide info
            if let slide = currentSlide {
                HStack(spacing: 6) {
                    Image(systemName: "rectangle.stack.fill")
                        .font(.caption)
                        .foregroundStyle(appAccent)
                    Text(slide.title.isEmpty
                         ? String(localized: "Untitled", comment: "Placeholder")
                         : slide.title)
                        .font(.caption.bold())
                        .foregroundStyle(appAccent)
                        .lineLimit(1)
                    Spacer()
                    Text("\(currentSlideIndex + 1)/\(slides.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            // Nav + Show
            HStack(spacing: 8) {
                Button {
                    step(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.bordered)
                .disabled(currentSlideIndex <= 0)
                .keyboardShortcut(.leftArrow, modifiers: [])

                Button {
                    if isLive {
                        pm.clearOutput()
                    } else if currentSlideIndex >= 0 {
                        present(at: currentSlideIndex)
                    }
                } label: {
                    Label(
                        isLive
                            ? String(localized: "Hide", comment: "Control button")
                            : String(localized: "Show", comment: "Control button"),
                        systemImage: isLive ? "eye.slash.fill" : "play.fill"
                    )
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                }
                .buttonStyle(.borderedProminent)
                .tint(isLive ? .orange : appAccent)
                .keyboardShortcut(.return, modifiers: [])
                .disabled(currentSlide == nil)

                Button {
                    step(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.body.weight(.semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.bordered)
                .disabled(currentSlideIndex >= slides.count - 1)
                .keyboardShortcut(.rightArrow, modifiers: [])
            }
        }
    }
}
