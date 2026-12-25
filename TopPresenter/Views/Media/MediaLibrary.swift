//
//  MediaLibrary.swift
//  TopPresenter
//
//  The media taxonomy + the ONE filter/ordering shared by the Media grid and the
//  right panel's prev/next stepping — both call the same pure functions with the
//  same shared state, so they can never disagree. New media kinds (e.g. PDFs,
//  web pages) slot in as a MediaKind case + a classify rule + an icon.
//

import Foundation

/// Extensible media taxonomy — raw values match `MediaItem.mediaType` in the DB.
///
/// THE media list. There used to be a second one in `DragDropImportHandler`
/// that did not agree with this: it knew `svg`, `ico` and `flv` and this did
/// not, so an `.flv` was a video to the drop handler and an image here. Which
/// list you happened to ask decided what a file was.
nonisolated enum MediaKind: String, CaseIterable, Identifiable, Sendable {
    case image, video, audio, document

    var id: String { rawValue }

    /// The extensions this kind owns, without `unplayable`: one of those in the
    /// library never works. `svg` and `ico` are images the old media list
    /// already accepted.
    var fileExtensions: Set<String> {
        switch self {
        case .image: return ["jpg", "jpeg", "png", "gif", "bmp", "tiff", "tif",
                             "heic", "heif", "webp", "svg", "ico"]
        case .audio: return ["mp3", "wav", "aac", "m4a", "flac", "aiff", "aif",
                             "ogg", "opus"]
        case .video: return ["mp4", "mov", "avi", "m4v", "mpg", "mpeg"]
        // A PowerPoint file is a presentation here and words for a song when it
        // is imported among the songs: `ImportPlanModel.showsPowerPoint`.
        case .document: return DocumentPages.presentations.union(["pdf"])
        }
    }

    /// Films and sounds macOS has no reader for (`AVURLAsset.audiovisualTypes()`).
    /// Four of them were taken in, and stayed black when they were shown.
    static let unplayable: Set<String> = ["mkv", "webm", "wmv", "wma", "flv"]

    /// Segmented-filter label (Toate is handled by the caller's "all" token).
    var filterLabel: String {
        switch self {
        case .image: return String(localized: "Foto", comment: "Media kind filter")
        case .video: return String(localized: "Video", comment: "Media kind filter")
        case .audio: return String(localized: "Audio", comment: "Media kind filter")
        case .document: return String(localized: "Presentation", comment: "Media kind filter")
        }
    }

    /// Of several, over them.
    var pluralLabel: String {
        switch self {
        case .image: String(localized: "Pictures", comment: "Media kind, plural")
        case .video: String(localized: "Videos", comment: "Media kind, plural")
        case .audio: String(localized: "Sounds", comment: "Media kind, plural")
        case .document: String(localized: "Presentations", comment: "Sidebar item")
        }
    }

    /// The kind stored with an item, in words.
    static func label(_ raw: String) -> String { (MediaKind(rawValue: raw) ?? .image).filterLabel }

    var systemImage: String {
        switch self {
        case .image: return "photo"
        case .video: return "film"
        case .audio: return "waveform"
        case .document: return "doc.richtext"
        }
    }

    /// Reaches the output as a still bitmap rather than a video stream.
    ///
    /// The output used to test `mediaKind == "image"` literally, so a PDF —
    /// which arrives as a fully rendered page in exactly the same slot — failed
    /// the test, fell through to the branch that hands the box to the VIDEO
    /// player, and ended up drawing a placeholder glyph instead of the page.
    var rendersAsStillImage: Bool { self == .image || self == .document }

    /// Same question, from the raw string the live content carries.
    static func rendersAsStillImage(rawValue: String) -> Bool {
        MediaKind(rawValue: rawValue)?.rendersAsStillImage ?? (rawValue == "image")
    }

    /// File-extension classification — the single rule the importer uses.
    ///
    /// Optional, and that is the point. It used to answer `.image` for anything
    /// it did not recognise, which was harmless while only a media picker asked
    /// — the panel had already filtered to media. Now that the folder walk
    /// recurses whole trees, a permissive answer would file every `.docx` and
    /// `.zip` it met as a photo. "Not media" has to be sayable.
    static func classify(extension ext: String) -> MediaKind? {
        let e = ext.lowercased()
        return allCases.first { $0.fileExtensions.contains(e) }
    }
}

/// Pure filtering/ordering helpers over the media library.
enum MediaLibrary {
    /// Kind filter ("all" passes everything) + diacritic/case-insensitive name
    /// match. Input order is preserved (the @Query sorts by importDate desc).
    static func filter(_ items: [MediaItem], kindRaw: String, query: String) -> [MediaItem] {
        let tokens = query
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split(separator: " ").map(String.init)
        return items.filter { item in
            if kindRaw != "all" && item.mediaType != kindRaw { return false }
            guard !tokens.isEmpty else { return true }
            let hay = item.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            return tokens.allSatisfy { hay.contains($0) }
        }
    }
}

extension MediaItem {
    /// Its name without the ending of its file, as on the screen.
    var title: String {
        let whole = name as NSString
        return !whole.pathExtension.isEmpty && whole.pathExtension.lowercased() == (filePath as NSString).pathExtension.lowercased() ? whole.deletingPathExtension : name
    }

    /// What it is, by its file: "PDF", "PowerPoint", "Video".
    var kindName: String {
        let ending = (filePath as NSString).pathExtension.lowercased()
        return DocumentPages.presentations.contains(ending) ? "PowerPoint" : ending == "pdf" ? "PDF" : MediaKind.label(mediaType)
    }

    /// "3:07" / "1:02:45" badge text; nil when the duration is unknown.
    var durationBadge: String? {
        guard durationSeconds > 0.5 else { return nil }
        let total = Int(durationSeconds.rounded())
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
