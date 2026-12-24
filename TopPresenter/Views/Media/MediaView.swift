//
//  MediaView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import AppKit
import SwiftData
import SwiftUI

/// The media library beside the file that is selected. The selection is on the
/// library manager, so the panel steps through the same files in the same
/// order.
struct MediaView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(AudioPlayerManager.self) private var audioPlayerManager
    @Environment(VideoPlayerService.self) private var videoPlayerService
    @Environment(LibraryManager.self) private var libraryManager
    @Query(sort: \MediaItem.importDate, order: .reverse) private var mediaItems: [MediaItem]

    /// "all", or the raw value of a `MediaKind`. The panel reads it too.
    @AppStorage("mediaTypeFilter") private var kindFilterRaw = "all"
    @AppStorage("mediaViewMode") private var viewMode = LibraryViewMode.grid
    @State private var toDelete: MediaItem?

    var body: some View {
        @Bindable var library = libraryManager
        let shown = MediaLibrary.filter(mediaItems, kindRaw: kindFilterRaw, query: libraryManager.mediaLibraryQuery)
        ResizableSplit(storageKey: "split_media", minLeading: 280, maxFraction: 0.55) {
            VStack(spacing: 0) {
                LibraryHeader(query: $library.mediaLibraryQuery,
                              placeholder: String(localized: "Caută media…", comment: "Media search placeholder"),
                              viewMode: $viewMode,
                              count: String(localized: "\(shown.count) media", comment: "Media count")) {
                    let counts = Dictionary(grouping: mediaItems, by: \.mediaType).mapValues(\.count)
                    LibraryChip(label: String(localized: "Toate", comment: "Media kind filter — all"), count: mediaItems.count,
                                isActive: kindFilterRaw == "all") { kindFilterRaw = "all" }
                    ForEach(MediaKind.allCases) { kind in
                        LibraryChip(label: kind.filterLabel, icon: kind.systemImage, count: counts[kind.rawValue] ?? 0,
                                    isActive: kindFilterRaw == kind.rawValue) { kindFilterRaw = kind.rawValue }
                    }
                }
                Divider()
                if shown.isEmpty { empty } else if viewMode == .grid { grid(shown) } else { list(shown) }
            }
        } trailing: {
            MediaDetailPane()
        }
        .confirmDestructive(String(localized: "Delete Media", comment: "Alert title"), item: $toDelete, name: { $0.name }, perform: delete)
    }

    private var empty: some View {
        ContentUnavailableView {
            Label(String(localized: "Niciun fișier media", comment: "Empty state"), systemImage: "photo.on.rectangle.angled")
        } description: {
            Text(mediaItems.isEmpty ? String(localized: "Fotografii, sunet, video și PDF-uri. Fișierele rămân unde sunt.", comment: "Empty state message")
                 : String(localized: "Ajustează căutarea sau filtrele.", comment: "Empty"))
        } actions: {
            if mediaItems.isEmpty {
                Button(String(localized: "Adaugă media", comment: "Button"), systemImage: "plus") { Notification.Name.postImport(.media) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The grid is for choosing a picture, the list for a file one knows by
    /// name.
    private func grid(_ shown: [MediaItem]) -> some View {
        LibraryGrid(items: shown) { item in
            MediaCard(item: item, isSelected: libraryManager.selectedMediaItem?.id == item.id)
                .clicks(select: { libraryManager.selectedMediaItem = item }, open: { present(item) })
                .contextMenu { menu(item) }
        }
    }

    private func list(_ shown: [MediaItem]) -> some View {
        List(shown, selection: Binding(get: { libraryManager.selectedMediaItem?.id },
                                       set: { id in if let id { libraryManager.selectedMediaItem = shown.first { $0.id == id } } })) { MediaListRow(item: $0) }
            .listStyle(.inset)
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let item = shown.first(where: { ids.contains($0.id) }) { menu(item) }
            } primaryAction: { ids in
                if let item = shown.first(where: { ids.contains($0.id) }) { present(item) }
            }
    }

    @ViewBuilder private func menu(_ item: MediaItem) -> some View {
        Button(String(localized: "Proiectează", comment: "Menu"), systemImage: "play.fill") { present(item) }
        AddToSessionMenu(draft: { .media(item) })
        if item.mediaType != MediaKind.audio.rawValue {
            Button(String(localized: "Folosește ca fundal", comment: "Menu"), systemImage: "photo.fill") {
                MediaPresenter.setAsBackground(item, pm: presentationManager)
            }
        }
        Divider()
        // Media stays where it is, so this also answers whether it still is
        // there: without the file the item is off.
        Button(String(localized: "Show in Finder", comment: "Menu"), systemImage: "folder") {
            guard let url = item.resolvedURL else { return }
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        .disabled(item.resolvedURL == nil)
        Divider()
        Button(String(localized: "Șterge", comment: "Menu"), systemImage: "trash", role: .destructive) { toDelete = item }
    }

    private func present(_ item: MediaItem) {
        libraryManager.selectedMediaItem = item
        if !MediaPresenter.present(item, pm: presentationManager, video: videoPlayerService, audio: audioPlayerManager) {
            MediaPresenter.reportUnavailable(item)
        }
    }

    private func delete(_ item: MediaItem) {
        if libraryManager.selectedMediaItem?.id == item.id { libraryManager.selectedMediaItem = nil }
        modelContext.delete(item)
        modelContext.saveOrReport()
        Notification.Name.postLibraryChange(.media)
    }
}
