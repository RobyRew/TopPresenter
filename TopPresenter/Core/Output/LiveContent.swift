//
//  LiveContent.swift
//  TopPresenter
//
//  What is on the output, and where it comes from.
//

import AppKit

/// What was put on the output. Everything that asks "is it mine?" (the arrows
/// of the Bible panel, the pages of a PDF, an edit to the song) asks here. These
/// used to be seven values beside the content, each cleared by whoever thought
/// of it: arrows went on stepping a passage that was no longer there.
enum LiveSource: Equatable {
    /// `anchor`: where → and ← go on from; nil when the verses are not in the
    /// library. `words`: to lay them out again when the theme changes how.
    case bible(anchor: BibleLiveAnchor?, words: BiblePassage.Words?)
    case song(id: UUID?, version: UUID?)
    case text(slide: UUID?)
    case image
    case video
    case document(URL, page: Int, count: Int)
}

@dynamicMemberLookup
struct LiveContent: Equatable {
    enum ContentType: String {
        case bible, song, text, media, blank
    }

    /// nil: nothing is on the output.
    private(set) var source: LiveSource?
    var slide = PresentationManager.SlideValues()

    init() {}

    init(_ source: LiveSource, _ slide: PresentationManager.SlideValues) {
        self.source = source
        self.slide = slide
    }

    subscript<T>(dynamicMember path: KeyPath<PresentationManager.SlideValues, T>) -> T { slide[keyPath: path] }

    var isLive: Bool { source != nil }

    var contentType: ContentType {
        switch source {
        case .bible: .bible
        case .song: .song
        case .text: .text
        case .image, .video, .document: .media
        case nil: .blank
        }
    }
}

// MARK: - The values of each kind of content

extension PresentationManager.SlideValues {
    /// Verses, laid out as the theme says.
    init(_ passage: BiblePassage, layout: BiblePassage.Layout) {
        self.init(mainText: passage.words.text(layout), reference: passage.reference,
                  translationName: passage.module?.abbreviation ?? "", mainRuns: passage.runs,
                  footnote: passage.footnotes, crossReference: passage.crossReferences, heading: passage.heading,
                  gloss: passage.gloss, strongs: passage.strongs)
    }

    /// A slide of a song, with what is known about the song.
    init(_ slide: SongSlide, of song: Song, version: SongVersion?) {
        self.init(mainText: slide.text, reference: song.title, subtitle: slide.label, songLines: slide.lines, sectionType: slide.type,
                  slideIndex: slide.index, slideCount: slide.total, place: slide.place)
        take(song, version: version)
    }

    /// An arrangement says these things itself only when it is marked so; else
    /// they are those of the original.
    mutating func take(_ song: Song, version: SongVersion?) {
        let facts = version?.overridesMetadata == true ? version : (song.activeVersion ?? version)
        func pick(_ own: String?, _ ofSong: String?) -> String { own.flatMap { $0.isEmpty ? nil : $0 } ?? ofSong ?? "" }
        reference = pick(facts?.displayTitle, song.title)
        songAuthor = pick(facts?.author, song.author)
        songCopyright = pick(facts?.copyright, song.copyright)
        songCCLI = pick(facts?.ccliNumber, song.ccliNumber)
        songbook = pick(facts?.songbookName, song.songbook?.name)
        songStyle = pick(facts?.style, song.style)
        songKey = pick(facts?.key, song.key)
        songTempo = pick(facts?.tempo, song.tempo)
        chordSong = song.chordKey
    }

    /// A photo, a video or a page. Its name is its title: a box bound to the
    /// title of the media was empty.
    init(mediaKind kind: MediaKind, url: URL?, name: String? = nil, image: NSImage? = nil, page: Int = 0, pages: Int = 1) {
        self.init(reference: url?.deletingPathExtension().lastPathComponent ?? name ?? "", mediaKind: kind.rawValue, mediaURL: url,
                  mediaImage: image, slideIndex: page, slideCount: max(pages, 1))
    }

    /// A file of the library, before it is shown: with `picture`, or its small one.
    init(_ item: MediaItem, picture: NSImage? = nil) {
        self.init(mediaKind: MediaKind(rawValue: item.mediaType) ?? .image, url: item.resolvedURL, name: item.name,
                  image: picture ?? item.thumbnailData.flatMap(NSImage.init(data:)))
    }
}

extension Song {
    /// The name its transpose, its capo and its history go by.
    var chordKey: String { HistoryStore.songKey(ccli: ccliNumber, title: title, source: collection?.sourceFormat ?? "") }
}
