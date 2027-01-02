//
//  SlideLook.swift
//  TopPresenter
//
//  How a slide of one presenter looks: which boxes it has, where they are, how
//  their text is set, what is behind them. The projector, the preview card and
//  the theme editor all ask here.
//

import SwiftUI

extension PresentationManager {
    /// Zoom and place of a photo or video in its box.
    struct MediaFraming: Equatable {
        /// 1…3
        var zoom = 1.0
        /// In parts of the box, so that it is the same on every screen.
        var panX = 0.0, panY = 0.0

        /// The picture never leaves a part of its box empty.
        var within: MediaFraming {
            let limit = (zoom - 1) / 2
            return MediaFraming(zoom: zoom, panX: min(max(panX, -limit), limit), panY: min(max(panY, -limit), limit))
        }
    }

    /// Transpose (−11…11) and capo (0…11) of the chords of one song.
    struct ChordSetting: Equatable {
        var semitones = 0
        var capo = 0
        /// The shapes that are played: a capo lowers them.
        var net: Int { semitones - capo }
    }

    /// A whole look that is not the current one: as it was when what is live was
    /// shown, or as it would be with the theme the pointer rests on.
    struct HeldLook {
        var payload: ThemePayload
        var media: [String: BackgroundMedia]
        var chords: [String: ChordSetting]
        /// The Greek or Hebrew of a verse in a grid.
        var showsInterlinear = true
        /// Zoom and place of the pictures while the output is frozen; nil: they
        /// follow the hand.
        var framings: [URL: MediaFraming]?
    }
}

struct SlideLook {
    let pm: PresentationManager
    /// The presenter.
    let key: String
    var held: PresentationManager.HeldLook?

    private var heldLayout: PresentationManager.LayoutProfile? {
        held.map { $0.payload.profiles[key] ?? .defaultProfile(for: key) }
    }

    var showsInterlinear: Bool { held?.showsInterlinear ?? pm.showsInterlinear }

    // MARK: Reading a part of the layout
    //
    // A view is told of changes to the part it read, and of no other.

    func box<T>(_ token: String, _ read: (PresentationManager.LayoutProfile) -> T) -> T {
        heldLayout.map(read) ?? pm.readBox(token, in: key, read)
    }

    func structure<T>(_ read: (PresentationManager.LayoutProfile) -> T) -> T {
        heldLayout.map(read) ?? pm.readStructure(in: key, read)
    }

    func chrome<T>(_ read: (PresentationManager.LayoutProfile) -> T) -> T {
        heldLayout.map(read) ?? pm.readChrome(in: key, read)
    }

    private func section<T>(_ section: TextBoxSection, _ read: (PresentationManager.LayoutProfile, String) -> T) -> T {
        box(PresentationManager.sectionToken(section)) { read($0, section.rawValue) }
    }

    // MARK: The boxes

    /// From the back to the front.
    var tokens: [String] { structure { $0.tokens(for: key) } }

    /// The chart stands in for the words: until it is moved, where they are.
    func frame(of section: TextBoxSection) -> PresentationManager.TextBoxFrame {
        let usual = PresentationManager.defaultFrame(for: section), frame = self.section(section) { $0.frames[$1] } ?? usual
        return section == .chords && frame == usual ? self.frame(of: .verseContent) : frame
    }

    func isVisible(_ section: TextBoxSection) -> Bool { self.section(section) { layout, _ in layout.isVisible(section, for: key) } }
    func isRemoved(_ section: TextBoxSection) -> Bool { structure { $0.removedSections.contains(section.rawValue) } }
    func scope(of section: TextBoxSection) -> String { self.section(section) { $0.displayOn[$1] } ?? "all" }
    func source(of section: TextBoxSection) -> String { self.section(section) { $0.sources[$1] } ?? "auto" }
    func sourceFormat(of section: TextBoxSection) -> String { self.section(section) { $0.sourceFormats[$1] } ?? "" }
    func staticText(of section: TextBoxSection) -> String { self.section(section) { $0.staticTexts[$1] } ?? "" }

    func text(of section: TextBoxSection, _ slide: PresentationManager.SlideValues, now: Date = .now) -> String {
        let source = source(of: section)
        // The part of a song is written as the box says also when nobody chose a source.
        return slide.text(source: source == "auto" && section == .subtitle ? "subtitle" : source, format: sourceFormat(of: section),
                          auto: slide.text(of: section), staticText: staticText(of: section), now: now)
    }

    func customBox(_ id: UUID) -> PresentationManager.CustomTextBox? {
        box(PresentationManager.customToken(id)) { layout in layout.customTextBoxes.first { $0.id == id } }
    }

    func mediaBox(_ id: UUID) -> PresentationManager.MediaBox? {
        box(PresentationManager.mediaToken(id)) { layout in layout.mediaBoxes.first { $0.id == id } }
    }

    // MARK: The text in them

    /// What every text starts from: the settings of the presenter's own theme,
    /// if it wears one, else the common ones.
    var text: PresentationManager.CommonText { chrome(\.text) ?? held?.payload.text ?? pm.commonText }
    var options: PresentationManager.ContentOptions { chrome(\.options) }

    /// What the box says itself. The words of a chart look like the words it
    /// stands in for, where it says nothing else: it had half the common size, so
    /// in a look with large words they shrank as soon as chords were shown.
    private func own(_ section: TextBoxSection, _ style: PresentationManager.BoxTextStyle?) -> PresentationManager.BoxTextStyle {
        let own = style ?? self.section(section) { $0.styles[$1] } ?? .init()
        return section == .chords ? own.over(self.own(.verseContent, nil)) : own
    }

    /// `own` in place of what the box says itself: with an empty one, how it
    /// would look without.
    func style(of section: TextBoxSection, own: PresentationManager.BoxTextStyle? = nil) -> PresentationManager.ResolvedBoxStyle {
        let defaults = PresentationManager.styleDefaults(for: section), text = text, options = options
        return text.style(self.own(section, own), sizeFactor: defaults.sizeFactor,
                          weight: defaults.weight, opacity: defaults.opacity,
                          transform: section == .reference && options.referenceUppercase ? "upper" : options.textTransformRaw,
                          autoFit: section == .verseContent && text.autoFitVerseFont)
    }

    func style(ofCustom own: PresentationManager.BoxTextStyle) -> PresentationManager.ResolvedBoxStyle {
        text.style(own, sizeFactor: PresentationManager.customBoxSizeFactor, transform: options.textTransformRaw)
    }

    /// The letters of the chords: in the font and the colour of the words under
    /// them, and smaller by a third, where they say nothing else. Not in their
    /// opacity: dimmed words let the chords stand out.
    func chordStyle(own: PresentationManager.BoxTextStyle? = nil) -> PresentationManager.ResolvedBoxStyle {
        let stored = box(PresentationManager.sectionToken(.chords)) { $0.styles[PresentationManager.chordRowStyleKey] }
        let words = self.own(.chords, nil), text = text
        var base = PresentationManager.BoxTextStyle()
        if words.isCustomized { (base.isCustomized, base.fontName, base.colorHex, base.opacity) = (true, words.fontName, words.colorHex, text.globalTextOpacity) }
        return text.style((own ?? stored ?? .init()).over(base), sizeFactor: 0.66 * style(of: .chords).fontSize / max(text.fontSize, 1), weight: .semibold)
    }

    /// With the words of the next slide, where a box shows them.
    func withNext(_ slide: PresentationManager.SlideValues?) -> PresentationManager.SlideValues? {
        guard var slide, tokens.contains(where: showsNext) else { return slide }
        slide.nextText = pm.wordsOfNext()
        return slide
    }

    private func showsNext(_ token: String) -> Bool {
        switch boxIdentity(fromToken: token) {
        case .section(let section): source(of: section) == "next"
        case .custom(let id): customBox(id)?.sourceRaw == "next"
        default: false
        }
    }

    /// A box says which slide it is, or stands on the first or the last one only
    /// (see `SlideValues.asSeen`).
    var tellsPlace: Bool {
        func isByPlace(_ source: String, _ scope: String) -> Bool { source == "slideNumber" || scope == "first" || scope == "last" }
        return tokens.contains { token in
            switch boxIdentity(fromToken: token) {
            case .section(let section): isVisible(section) && isByPlace(source(of: section), scope(of: section))
            case .custom(let id): customBox(id).map { $0.isVisible && isByPlace($0.sourceRaw, $0.displayOnRaw) } ?? false
            case .media(let id): mediaBox(id).map { $0.isVisible && isByPlace("", $0.displayOnRaw) } ?? false
            case nil: false
            }
        }
    }

    // MARK: Chords

    func chordSetting(for song: String) -> PresentationManager.ChordSetting {
        held.map { $0.chords[song] ?? .init() } ?? pm.chordSetting(for: song)
    }

    /// The words with the chords as they are played.
    func chordLines(_ slide: PresentationManager.SlideValues) -> [SongLine] {
        chordSetting(for: slide.chordSong).applied(to: slide.songLines, key: slide.songKey)
    }

    /// The chart has the words in it as well: with both boxes on, they lay one
    /// over the other. Only where the chart is drawn: it was enough that its box
    /// was not hidden, so songs with chords had no words at all once the box was
    /// deleted, or shown on the first slide only.
    func chordsReplaceVerse(_ slide: PresentationManager.SlideValues, onEverySlide: Bool = false) -> Bool {
        slide.hasChords && showsChords
            && (onEverySlide || slide.matches(scope: scope(of: .chords)))
    }

    /// The box of the chords is there and not hidden.
    var showsChords: Bool { key == "song" && isVisible(.chords) && !isRemoved(.chords) }

    // MARK: Behind and around them

    var background: PresentationManager.ActiveBackground {
        let own = heldLayout.map(\.background) ?? pm.readBackground(in: key)
        func media(_ slot: String) -> PresentationManager.BackgroundMedia? { held.map { $0.media[slot] } ?? pm.backgroundMedia[slot] }
        if own.enabled { return .init(config: own, media: media(key)) }
        return .init(config: held?.payload.background ?? pm.background, media: media(PresentationManager.commonBackground))
    }

    /// What is behind this slide. A page of a file brings its own ground, and
    /// what it leaves free is black, as where the file was made: over the common
    /// background a 4:3 slide had blue sides, and without one the desktop showed.
    /// A background that the look has for media alone was chosen for pages too.
    func background(behind slide: PresentationManager.SlideValues?) -> PresentationManager.ActiveBackground {
        let usual = background
        guard slide?.mediaKind == MediaKind.document.rawValue, !(heldLayout.map(\.background) ?? pm.readBackground(in: key)).enabled else { return usual }
        var black = PresentationManager.BackgroundConfig()
        black.showColor = true
        return .init(config: black)
    }

    /// Clearing the output leaves the background there.
    var backgroundStays: Bool { held?.payload.backgroundStaysOnHide ?? pm.backgroundStaysOnHide }

    func framing(of file: URL?) -> PresentationManager.MediaFraming {
        file.flatMap { (held?.framings ?? pm.framings)[$0] } ?? .init()
    }
}

extension PresentationManager.ChordSetting {
    /// `key`: that of the song. It decides between A♯ and B♭, after the change:
    /// the chart is spelled in the key of the shapes that are played.
    func applied(to lines: [SongLine], key: String) -> [SongLine] {
        guard net % 12 != 0 else { return lines }
        let base = key.isEmpty ? "C" : key
        let played = ChordTransposer.transpose(base, by: net, preferFlats: ChordTransposer.preferFlats(forKey: base))
        let flats = ChordTransposer.preferFlats(forKey: played)
        return lines.map { ChordTransposer.transpose(line: $0, by: net, preferFlats: flats) }
    }
}
