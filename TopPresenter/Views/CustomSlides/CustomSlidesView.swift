//
//  CustomSlidesView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The slides written by hand beside the one that is being edited. The preview
/// and Show are in the panel, as in every module.
struct CustomSlidesView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(SearchIndex.self) private var searchIndex
    @Environment(LibraryManager.self) private var libraryManager
    @Query(sort: \PresentationSlide.order) private var slides: [PresentationSlide]

    @State private var toDelete: PresentationSlide?
    @State private var query = ""
    @AppStorage("customSlidesViewMode") private var viewMode = LibraryViewMode.list
    @AppStorage("customSlidesOnlyDynamic") private var onlyDynamic = false

    private var selected: PresentationSlide? { slides.first { $0.id == libraryManager.selectedSlideID } }

    private var shown: [PresentationSlide] {
        let found = CustomSlideLibrary.filter(slides, query: query)
        return onlyDynamic ? found.filter { $0.tokenCount > 0 } : found
    }

    var body: some View {
        ResizableSplit(storageKey: "split_custom", minLeading: 240, maxFraction: 0.5) {
            library
        } trailing: {
            if let slide = selected {
                CustomSlideEditor(slide: slide).id(slide.id)
            } else {
                ContentUnavailableView(String(localized: "Niciun slide selectat", comment: "Placeholder"), systemImage: "rectangle.stack",
                                       description: Text(String(localized: "Alege un slide din stânga sau creează unul nou. Slide-urile pot trage date live: versete, cântece, dată, API-uri, RSS.", comment: "Placeholder message")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onLibraryAction(of: .customSlides) { action in
            switch action {
            case .newSlide: add()
            case .exportSlides: export(slides)
            default: break
            }
        }
        // A slide can quote the translation this window shows.
        .onAppear { if let id = libraryManager.selectedBibleModule?.id { searchIndex.indexVerses(moduleID: id) } }
        .confirmDestructive(String(localized: "Delete Slide", comment: "Alert title"), item: $toDelete, name: { $0.displayTitle }, perform: delete)
    }

    private var library: some View {
        let shown = shown
        return VStack(spacing: 0) {
            LibraryHeader(query: $query,
                          placeholder: String(localized: "Caută slide-uri…", comment: "Custom slides search placeholder"),
                          viewMode: $viewMode,
                          count: String(localized: "\(shown.count) slide-uri", comment: "Slide count")) {
                LibraryChip(label: String(localized: "Toate", comment: "Slide filter — all"), count: slides.count, isActive: !onlyDynamic) { onlyDynamic = false }
                LibraryChip(label: String(localized: "Dinamice", comment: "Slide filter — dynamic only"), icon: "bolt.fill",
                            count: slides.count { $0.tokenCount > 0 }, isActive: onlyDynamic) { onlyDynamic = true }
            }
            Divider()
            if shown.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "Niciun slide", comment: "Empty"), systemImage: "rectangle.stack")
                } description: {
                    Text(slides.isEmpty ? String(localized: "Slide-uri pentru anunțuri, titluri și orice alt text.", comment: "Empty state message")
                         : String(localized: "Ajustează căutarea sau filtrele.", comment: "Empty"))
                } actions: {
                    if slides.isEmpty {
                        Button(String(localized: "Slide nou", comment: "Tooltip"), systemImage: "plus", action: add).buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewMode == .grid {
                LibraryGrid(items: shown) { slide in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(slide.displayTitle).font(.callout.weight(.semibold)).lineLimit(1)
                        Text(slide.content).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                        Spacer(minLength: 0)
                        dynamicBadge(slide)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .frame(height: 104)
                    .libraryTile(isSelected: slide.id == libraryManager.selectedSlideID)
                    .clicks(select: { libraryManager.selectedSlideID = slide.id }, open: { present(slide) })
                    .contextMenu { menu(slide) }
                }
            } else {
                list(shown)
            }
        }
    }

    private func list(_ shown: [PresentationSlide]) -> some View {
        List(shown, selection: Binding(get: { libraryManager.selectedSlideID }, set: { if let id = $0 { libraryManager.selectedSlideID = id } })) { slide in
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(slide.displayTitle).lineLimit(1)
                    Text(slide.content).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 4)
                dynamicBadge(slide)
            }
            .padding(.vertical, 2)
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: UUID.self) { ids in
            if let slide = slides.first(where: { ids.contains($0.id) }) { menu(slide) }
        } primaryAction: { ids in
            if let slide = slides.first(where: { ids.contains($0.id) }) { present(slide) }
        }
    }

    @ViewBuilder private func dynamicBadge(_ slide: PresentationSlide) -> some View {
        let tokens = slide.tokenCount
        if tokens > 0 {
            Badge("\(tokens)", systemImage: "bolt.fill", tint: appAccent)
                .help(String(localized: "Slide dinamic — \(tokens) surse de date", comment: "Dynamic slide badge"))
        }
    }

    @ViewBuilder private func menu(_ slide: PresentationSlide) -> some View {
        Button(String(localized: "Proiectează", comment: "Menu"), systemImage: "play.fill") { present(slide) }
        AddToSessionMenu(draft: { .text(title: slide.title, content: slide.content, subtitle: slide.subtitle) })
        Divider()
        Button(String(localized: "Export slide…", comment: "Context menu"), systemImage: "square.and.arrow.up") { export([slide]) }
        Divider()
        Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive) { toDelete = slide }
    }

    // MARK: Actions

    private func present(_ slide: PresentationSlide) {
        libraryManager.selectedSlideID = slide.id
        presentationManager.present(slide, in: slides, context: SlideTokenContext(index: searchIndex, modelContext: modelContext))
    }

    private func add() {
        // After the highest order, not the count: deletes leave gaps.
        let slide = PresentationSlide(title: String(localized: "New Slide", comment: "Default slide title"), content: "", slideType: "text",
                                      order: (slides.map(\.order).max() ?? -1) + 1)
        modelContext.insert(slide)
        modelContext.saveOrReport()
        libraryManager.selectedSlideID = slide.id
    }

    private func delete(_ slide: PresentationSlide) {
        if libraryManager.selectedSlideID == slide.id { libraryManager.selectedSlideID = nil }
        modelContext.delete(slide)
        modelContext.saveOrReport()
    }

    private func export(_ deck: [PresentationSlide]) {
        guard !deck.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: TopPresenterFormat.slides.fileExtension) ?? .json]
        panel.nameFieldStringValue = ExportNaming.filename(
            deck.count == 1 ? deck[0].displayTitle : String(localized: "Slides", comment: "Default deck name"), format: .slides)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SlideDeckArchiveService.export(deck).write(to: url, options: .atomic)
            AppNotices.shared.done(String(localized: "Slides exported", comment: "Notice"), url.lastPathComponent)
        } catch {
            AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
        }
    }
}

extension PresentationSlide {
    var displayTitle: String { title.isEmpty ? String(localized: "Untitled", comment: "Placeholder") : title }

    /// The live data it quotes: what makes a slide dynamic.
    var tokenCount: Int { SlideTemplate.tokenCount(title) + SlideTemplate.tokenCount(subtitle) + SlideTemplate.tokenCount(content) }
}

extension PresentationManager {
    /// A slide of a deck, with its live data read now.
    func present(_ slide: PresentationSlide, in deck: [PresentationSlide], context: SlideTokenContext) {
        presentCustomSlide(title: slide.title, subtitle: slide.subtitle, content: slide.content, slideID: slide.id,
                           slideIndex: deck.firstIndex { $0.id == slide.id } ?? 0, slideCount: max(deck.count, 1), context: context)
    }
}

/// Edits go into the slide as they are typed and are saved when the typing
/// stops, or when the editor goes.
struct CustomSlideEditor: View {
    @Bindable var slide: PresentationSlide
    @Environment(\.modelContext) private var modelContext
    @State private var cursor: TextSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(String(localized: "Title", comment: "Text field"), text: $slide.title).font(.title3)
            TextField(String(localized: "Subtitle", comment: "Text field"), text: $slide.subtitle)
            SlideTokenToolbar(insert: insert)
            TextEditor(text: $slide.content, selection: $cursor)
                .font(.body.monospaced())
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: Corner.card))
                .overlay { RoundedRectangle(cornerRadius: Corner.card).strokeBorder(.separator) }
            Text(String(localized: "Datele dinamice se împrospătează la fiecare prezentare.", comment: "Editor hint"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .textFieldStyle(.roundedBorder)
        .padding()
        .task(id: [slide.title, slide.subtitle, slide.content]) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled, modelContext.hasChanges { modelContext.saveOrReport() }
        }
        .onDisappear { if modelContext.hasChanges { modelContext.saveOrReport() } }
    }

    /// Where the cursor is; at the end without one.
    private func insert(_ token: String) {
        if case .selection(let range)? = cursor?.indices, range.upperBound <= slide.content.endIndex {
            slide.content.replaceSubrange(range, with: token)
        } else {
            slide.content += (slide.content.isEmpty || slide.content.last?.isWhitespace == true ? "" : " ") + token
        }
        cursor = nil
    }
}
