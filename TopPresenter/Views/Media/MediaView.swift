//
//  MediaView.swift
//  TopPresenter
//
//  The pictures, videos and sounds as the cards the output will show, and the
//  page of one of them.
//

import AppKit
import SwiftData
import SwiftUI

struct MediaView: View {
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @Query(sort: \MediaItem.importDate, order: .reverse) private var items: [MediaItem]

    /// "all", or the raw value of a `MediaKind`.
    @AppStorage("mediaTypeFilter") private var kind = "all"
    @AppStorage("mediaViewMode") private var mode = "grid"
    @State private var toDelete: MediaItem?

    var body: some View {
        // PDFs and PowerPoint files are among the presentations.
        let files = items.filter { $0.mediaType != MediaKind.document.rawValue }
        let shown = MediaLibrary.filter(files, kindRaw: kind, query: library.mediaLibraryQuery)
        Group {
            if files.isEmpty {
                EmptyStage(title: String(localized: "No pictures, videos or sounds yet", comment: "Empty state title"),
                           text: String(localized: "The files stay where they are. You can also drop them on this window.", comment: "Empty state message"), systemImage: "photo.on.rectangle.angled") {
                    Button(String(localized: "Add files…", comment: "Button")) { Notification.Name.postImport(.media) }.buttonStyle(.primary)
                }
                .background(Palette.stage)
            } else if let open = files.first(where: { $0.id == library.openMedia }) {
                MediaItemPage(item: open, among: shown, delete: { toDelete = open }).id(open.id)
            } else {
                wall(shown, counts: Dictionary(grouping: files, by: \.mediaType).mapValues(\.count), all: files.count)
            }
        }
        .pageDetail(files.isEmpty ? "" : String(localized: "\(files.count) files", comment: "Under the title of the window"))
        // One was added: it stands among them for what comes next, too.
        .onChange(of: files.map(\.id), initial: true) { old, all in cues.reorder(all, was: old) }
        .modifier(DeletesMedia(item: $toDelete))
    }

    private func wall(_ shown: [MediaItem], counts: [String: Int], all: Int) -> some View {
        let row = shown.map(\.id)
        return Stage { EmptyView() } content: { width in
            if shown.isEmpty {
                VStack(spacing: 24) {
                    header(counts, all: all)
                    NothingFound { library.mediaLibraryQuery = ""; kind = "all" }
                }
            } else if mode == "list" {
                ScrollView {
                    LazyVStack(spacing: 2, pinnedViews: .sectionHeaders) {
                        Section {
                            ForEach(shown) { item in MediaRow(item: item, row: row) { toDelete = $0 } }.padding(.horizontal, 14)
                        } header: { header(counts, all: all).background(Palette.stage).padding(.bottom, 8) }
                    }
                    .padding(.bottom, 24)
                }
            } else {
                SlideWall(parts: [WholePage()], width: width, count: { _ in shown.count }, live: place(cues.live, in: row), next: place(cues.next, in: row)) { _ in
                    header(counts, all: all)
                } card: { _, index in
                    MediaCard(item: shown[index], row: row) { toDelete = $0 }.id(row[index])
                }
            }
        }
    }

    private func place(_ source: CueSource?, in row: [UUID]) -> WallPlace<Int>? {
        guard case .media(let id, _)? = source, let slide = row.firstIndex(of: id) else { return nil }
        return WallPlace(part: 0, slide: slide)
    }

    private func header(_ counts: [String: Int], all: Int) -> some View {
        @Bindable var library = library
        return StageHeader(title: MediaKind(rawValue: kind)?.pluralLabel ?? String(localized: "All files", comment: "Title — pictures, videos and sounds")) {
            Picker(String(localized: "Kind", comment: "Picker"), selection: $kind) {
                Text(String(localized: "Toate", comment: "Media kind filter — all")).tag("all")
                ForEach([MediaKind.image, .video, .audio]) { Text(verbatim: "\($0.pluralLabel) \(counts[$0.rawValue] ?? 0)").tag($0.rawValue) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        } actions: {
            EmptyView()
        } tile: {
            HStack(spacing: 8) {
                FilterField(text: $library.mediaLibraryQuery, prompt: String(localized: "Filter files", comment: "Search field")).frame(width: 200)
                ListOrGrid(mode: $mode)
                AddFileButton()
            }
        }
    }
}

/// A page that is one wall of cards.
struct WholePage: Identifiable { let id = 0 }

/// The + beside a filter, where there is one thing to add.
struct AddFileButton: View {
    var body: some View {
        let title = String(localized: "Add files…", comment: "Button")
        Button { Notification.Name.postImport(.media) } label: { Image(systemName: "plus").font(.system(size: 13, weight: .medium)) }
            .buttonStyle(TileButtonStyle(height: 30, size: 13)).frame(width: 30)
            .help(title).accessibilityLabel(title)
    }
}

/// In the corner of a card while the pointer is on it.
struct CardButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(.black.opacity(0.62), in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).padding(7).help(title).accessibilityLabel(title)
    }
}

/// A picture, a video or a sound as the output will show it.
private struct MediaCard: View {
    let item: MediaItem
    let row: [UUID]
    let delete: (MediaItem) -> Void
    @Environment(LibraryManager.self) private var library
    @State private var isHovered = false

    var body: some View {
        let kind = MediaKind(rawValue: item.mediaType) ?? .image
        CueCard(cue: Cue(.media(item.id, page: 0), item), row: row)
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    CardButton(title: String(localized: "Open", comment: "Button"), systemImage: "arrow.up.left.and.arrow.down.right") { library.open(item) }
                }
            }
            .overlay(alignment: .topLeading) {
                // It moves, or it is only heard: the picture alone does not say so.
                if kind != .image {
                    Image(systemName: kind.systemImage).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 24, height: 24).background(.black.opacity(0.55), in: .circle).padding(8).allowsHitTesting(false)
                }
            }
            .onHover { isHovered = $0 }
            .help(item.name)
            .contextMenu { MediaMenu(item: item, row: row, open: { library.open(item) }, delete: { delete(item) }) }
            .draggedOntoServices { [.media(item)] }
    }
}

/// The same as a row, with the whole of a long name.
private struct MediaRow: View {
    let item: MediaItem
    let row: [UUID]
    let delete: (MediaItem) -> Void
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @State private var isHovered = false

    var body: some View {
        let kind = MediaKind(rawValue: item.mediaType) ?? .image, source = CueSource.media(item.id, page: 0)
        let isLive = cues.live == source, isNext = cues.next == source
        HStack(spacing: 14) {
            ZStack {
                Palette.raised
                if let picture = item.thumbnail { Image(nsImage: picture).resizable().scaledToFill() } else { Image(systemName: kind.systemImage).foregroundStyle(Palette.secondary) }
            }
            .frame(width: 80, height: 45)
            .clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
            .overlay { SlideRing(state: isLive ? .live : isNext ? .next : .idle, corner: Corner.small) }
            Text(item.name).font(.system(size: 13, weight: .medium)).lineLimit(2)
            Spacer(minLength: 8)
            if isLive { OnScreenWord() }
            Text([kind.filterLabel, item.durationBadge ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary)
            Button(String(localized: "Open", comment: "Button"), systemImage: "arrow.up.left.and.arrow.down.right") { library.open(item) }
                .labelStyle(.iconOnly).buttonStyle(.quiet).opacity(isHovered ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 57)
        .background(isHovered ? Palette.hover : .clear, in: .rect(cornerRadius: Corner.card, style: .continuous))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { cues.show(source, among: row) }
        .simultaneousGesture(TapGesture().onEnded { cues.choose(source, among: row) })
        .contextMenu { MediaMenu(item: item, row: row, open: { library.open(item) }, delete: { delete(item) }) }
        .draggedOntoServices { [.media(item)] }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct MediaMenu: View {
    let item: MediaItem
    /// What it stands among; nil: by itself.
    var row: [UUID]?
    /// nil: it is open.
    var open: (() -> Void)?
    let delete: () -> Void
    @Environment(Cues.self) private var cues
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Group {
            Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { cues.choose(.media(item.id, page: 0), among: row ?? [item.id]) }
            Button(item.mediaType == MediaKind.audio.rawValue ? String(localized: "Play now", comment: "Menu — a sound") : String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") {
                cues.show(.media(item.id, page: 0), among: row ?? [item.id])
            }
            if item.mediaType != MediaKind.audio.rawValue { ShowOnScreen { .media(item.id, page: 0) } row: { row ?? [item.id] } }
        }
        if let open { Button(String(localized: "Open", comment: "Button"), systemImage: "arrow.up.left.and.arrow.down.right", action: open) }
        AddToServiceMenu { .media(item) }
        if item.mediaType != MediaKind.audio.rawValue, !DocumentPages.isPresentation(URL(filePath: item.filePath)) {
            Button(String(localized: "Folosește ca fundal", comment: "Menu"), systemImage: "photo.fill") { MediaPresenter.setAsBackground(item, pm: pm) }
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
        Button(String(localized: "Remove from the library…", comment: "Menu — the file stays where it is"), systemImage: "trash", role: .destructive, action: delete)
    }
}

/// Asks, and takes the item out of the library. The file is left alone.
struct DeletesMedia: ViewModifier {
    @Binding var item: MediaItem?
    @Environment(LibraryManager.self) private var library
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.confirmDestructive(String(localized: "Remove from the library?", comment: "Alert title"), item: $item,
                                   message: { String(localized: "“\($0.name)” stays where it is on the disk.", comment: "Alert message") }) { item in
            if library.openMedia == item.id { library.openMedia = nil }
            if library.openDeck == item.id { library.openDeck = nil }
            context.delete(item)
            context.saveOrReport()
            Notification.Name.postLibraryChange(.media)
        }
    }
}
