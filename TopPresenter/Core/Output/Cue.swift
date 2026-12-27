//
//  Cue.swift
//  TopPresenter
//
//  A slide that can be shown: where it comes from, how it looks, and what it is
//  called. A verse, a slide of a song, a page of a PDF and an item of a service
//  are all the same thing to the output column.
//

import SwiftUI

/// Where a slide comes from, and which one it is.
enum CueSource: Hashable {
    case service(UUID, ServicePlace)
    /// `slide`: its place among those the arrangement is cut into.
    case song(UUID, version: UUID?, slide: Int)
    case verses(BibleLiveAnchor)
    /// Of one's own slides.
    case slide(UUID)
    /// `page`: of a PDF, or of a PowerPoint file, which has one for each click.
    case media(UUID, page: Int)

    var service: (schedule: UUID, place: ServicePlace)? { if case .service(let schedule, let place) = self { (schedule, place) } else { nil } }
    /// A slide of one's own, or a file: what stands in a row on its page.
    var ownID: UUID? {
        switch self {
        case .slide(let id), .media(let id, _): id
        default: nil
        }
    }
}

struct Cue {
    let source: CueSource
    /// The presenter whose layout it has.
    let key: String
    let values: PresentationManager.SlideValues
    /// "Chorus", "Luke 2:8-9", the name of a file.
    let title: String
    /// "3 of 9"; empty where there is only one.
    var position = ""
    /// The song or the file it belongs to; empty where the title says it.
    var origin = ""
    /// Of the part of a song.
    var tint: Color?
    /// It is heard and not seen, or is black on purpose.
    var kind = Kind.slide
    /// A picture, a film, a sound: `origin` says what it is, not what it is a part
    /// of.
    var isWhole = false

    enum Kind { case slide, sound, black }

    static func position(_ index: Int, of count: Int) -> String {
        count > 1 ? String(localized: "\(index + 1) of \(count)", comment: "Which slide of how many") : ""
    }
}

extension Cue {
    init(_ source: CueSource, _ slide: SongSlide, of song: Song, version: SongVersion?) {
        self.init(source: source, key: "song", values: .init(slide, of: song, version: version), title: slide.partName,
                  position: Self.position(slide.index, of: slide.total), origin: song.title,
                  tint: slide.type.isEmpty ? nil : songTypeColor(slide.type))
    }

    init(_ source: CueSource, _ passage: BiblePassage, layout: BiblePassage.Layout, index: Int = 0, count: Int = 1) {
        self.init(source: source, key: "bible", values: .init(passage, layout: layout, index: index, count: count), title: passage.localizedReference,
                  position: Self.position(index, of: count), origin: passage.module?.name ?? "")
    }

    /// `contents`: of a file with pages.
    init(_ source: CueSource, _ item: MediaItem, page: Int = 0, contents: DocumentPages.Contents = .init()) {
        let hasPages = contents.pageCount > 1
        self.init(source: source, key: "media", values: .init(item, picture: item.picture(page: page)), title: hasPages ? contents.title(of: page) : item.title,
                  position: hasPages ? contents.position(of: page) : item.durationBadge ?? "", origin: hasPages ? item.title : item.kindName,
                  kind: item.mediaType == MediaKind.audio.rawValue ? .sound : .slide, isWhole: !hasPages)
    }
}
