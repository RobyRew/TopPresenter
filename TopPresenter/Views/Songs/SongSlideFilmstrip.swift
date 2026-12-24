//
//  SongSlideFilmstrip.swift
//  TopPresenter
//
//  The slides of the selected song.
//

import SwiftData
import SwiftUI

struct SongSlideFilmstrip: View {
    let song: Song
    let version: SongVersion?

    @Environment(LibraryManager.self) private var libraryManager
    @Environment(PresentationManager.self) private var presentationManager
    @Environment(\.modelContext) private var modelContext
    private let settings = SongSlideSettings()
    @State private var slideToDelete: SongSlide?

    /// THE slides, from the shared memoised builder — the same ones the
    /// presenter panel steps and the projector shows. Built once per
    /// song/version/setting change, not per render: `buildSongSlides` decodes
    /// `linesJSON` for every section, and this is read from `body`.
    private var slides: [SongSlide] { SongSlideCache.slides(for: song, version: version) }

    var body: some View {
        let _ = settings.observe()
        // Read once: the builder checks the song's sections on every call.
        let slides = slides
        let selected = libraryManager.songSlidePosition(in: slides)
        if slides.isEmpty {
            ContentUnavailableView(
                String(localized: "Niciun slide", comment: "Empty"),
                systemImage: "rectangle.on.rectangle.slash",
                description: Text(String(localized: "Acest cântec nu are versuri.", comment: "Empty"))
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                    ForEach(slides) { slide in
                        SongSlideThumbnail(slide: slide, isSelected: slide.index == selected && libraryManager.selectedSongSlide != nil) { project(slide) }
                            .clicks(select: { libraryManager.select(slide) }, open: { project(slide) })
                            .contextMenu {
                                Button(String(localized: "Proiectează", comment: "Menu"), systemImage: "play.fill") { project(slide) }
                                Button(String(localized: "Editează cântecul…", comment: "Menu"), systemImage: "pencil") {
                                    libraryManager.editSong(song, version: version, section: slide.sectionKey)
                                }
                                Divider()
                                Button(String(localized: "Șterge", comment: "Menu"), systemImage: "trash", role: .destructive) { slideToDelete = slide }
                            }
                    }
                }
                .padding(12)
            }
            .confirmDestructive(
                String(localized: "Ștergi această secțiune?", comment: "Delete slide confirm"), item: $slideToDelete, isAlwaysAsked: true,
                message: { String(localized: "Slide-ul face parte din secțiunea «\($0.label)», care va fi ștearsă din cântec.", comment: "Delete slide message") },
                perform: { deleteSection(for: $0) }
            )
        }
    }

    /// Delete the SECTION a slide belongs to (a slide is an auto-split piece of a
    /// section, so there's nothing smaller to remove). Rebuilds the verse cache.
    private func deleteSection(for slide: SongSlide) {
        // As it is in the library: an import may have added an arrangement, and
        // the search text is made again from all of them.
        guard !SongEditing.refusesChange(of: song.id), modelContext.currentSong(song.id) != nil,
              let version, let section = version.sections.first(where: { $0.sectionKey == slide.sectionKey }) else { return }
        version.remove(section, in: modelContext)
        // REBUILD the flattened cache. This used to delete every SongVerse and
        // stop there, so the song lost its cached lyrics — and its search text
        // and the index never heard about the delete.
        song.rebuildFlattenedCache(in: modelContext)
        song.modifiedDate = .now
        modelContext.saveOrReport()
        Notification.Name.postSongChange([song.id])
        presentationManager.refreshLiveSong(song)
    }

    private func project(_ slide: SongSlide) {
        libraryManager.select(slide)
        presentationManager.show(slide, of: song, version: version)
    }
}

struct SongSlideThumbnail: View {
    let slide: SongSlide
    let isSelected: Bool
    /// Projects the slide; without it there is no button for that.
    let show: (() -> Void)?
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            SongThemeSlideView(text: slide.text.isEmpty ? slide.label : slide.text, fontSize: 9)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if isHovered, let show {
                        Button(action: show) { Image(systemName: "play.fill") }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.circle).controlSize(.small)
                            .padding(6)
                            .help(String(localized: "Arată pe ecran", comment: "Tooltip"))
                            .transition(.opacity)
                    }
                }
            HStack(spacing: 5) {
                // The section's KIND, in the editor's colour: the label is free
                // text and can say something else.
                if !slide.type.isEmpty {
                    Circle().fill(songTypeColor(slide.type)).frame(width: 7, height: 7).help(songTypeLabel(slide.type))
                }
                Text(slide.label).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: "\(slide.index + 1)/\(slide.total)").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(.horizontal, 8).padding(.vertical, 5)
        }
        .libraryTile(isSelected: isSelected)
        .onHover { isHovered = $0 }
        .motion(Motion.quick, value: isHovered)
        .accessibilityElement(children: .combine)
    }
}

/// A slide small, on the background and in the colour of the songs.
struct SongThemeSlideView: View {
    let text: String
    var fontSize: CGFloat = 13
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let look = pm.look(in: "song")
        ZStack {
            // On the output nothing would be behind it; here that is black.
            Color.black
            SlideBackground(background: look.background, plays: false)
            Text(text)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(look.text.textColor)
                .multilineTextAlignment(.center)
                .lineLimit(8)
                .padding(8)
                .shadow(color: .black.opacity(0.45), radius: 1, y: 0.5)
        }
        .clipped()
    }
}
