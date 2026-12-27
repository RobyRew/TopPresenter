//
//  LayoutModels.swift
//  TopPresenter
//
//  What a layout is made of. Every field is read with a default, so layouts and
//  themes saved by an older version keep opening.
//

import SwiftUI

extension PresentationManager {
    static let profileKeys = ["bible", "song", "text", "media"]

    static func contentKey(for type: LiveContent.ContentType) -> String {
        switch type {
        case .bible: return "bible"
        case .song: return "song"
        case .media: return "media"
        default: return "text"
        }
    }

    static func contentKeyLabel(_ key: String) -> String {
        switch key {
        case "bible": return String(localized: "Biblie", comment: "Content type")
        case "song": return String(localized: "Cântece", comment: "Content type")
        case "media": return String(localized: "Media", comment: "Content type")
        default: return String(localized: "Slide-uri proprii", comment: "Content type — the Custom Slides profile")
        }
    }

    /// Which built-in boxes make sense per presenter — Songs has no Bible
    /// translation box, Slides has no translation.
    ///
    /// Media offers the same three generic casete as the others. It used to offer
    /// a caption alone, which made it the odd one out: the source list already
    /// gives every presenter a common core (main text, title, subtitle) plus the
    /// generic clock/timer sources, and two thirds of that core had nowhere to
    /// live here. They ship hidden — see `defaultProfile(for:)`.
    static func relevantSections(for key: String) -> [TextBoxSection] {
        switch key {
        case "song": return [.verseContent, .reference, .subtitle, .chords]
        case "text", "media": return [.verseContent, .reference, .subtitle]
        default: return TextBoxSection.allCases.filter { $0 != .chords }
        }
    }

    // MARK: Boxes

    /// A text box frame in normalized screen coordinates (0…1 fractions).
    /// The box is FIXED: it never moves or resizes with its content — text is
    /// laid out inside it. Users edit boxes in Edit Mode / the Layout Editor.
    struct TextBoxFrame: Equatable, Codable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        static let minSize: Double = 0.05

        /// Clamps the frame so it stays fully on screen with a sane minimum size.
        func clamped() -> TextBoxFrame {
            var f = self
            f.width = min(max(f.width, Self.minSize), 1.0)
            f.height = min(max(f.height, Self.minSize), 1.0)
            f.x = min(max(f.x, 0), 1.0 - f.width)
            f.y = min(max(f.y, 0), 1.0 - f.height)
            return f
        }

        /// Pixel/point rect for a canvas of the given size.
        func rect(in canvasSize: CGSize) -> CGRect {
            CGRect(
                x: x * canvasSize.width,
                y: y * canvasSize.height,
                width: width * canvasSize.width,
                height: height * canvasSize.height
            )
        }

        // Defaults mirror the classic centered layout.
        // Translation defaults to the top-left corner (and hidden by default).
        static let defaultVerse = TextBoxFrame(x: 0.05, y: 0.15, width: 0.90, height: 0.55)
        static let defaultReference = TextBoxFrame(x: 0.05, y: 0.72, width: 0.90, height: 0.10)
        static let defaultTranslation = TextBoxFrame(x: 0.02, y: 0.03, width: 0.22, height: 0.07)
        static let defaultSubtitle = TextBoxFrame(x: 0.05, y: 0.90, width: 0.90, height: 0.06)
        /// Chords default to the lyrics area — "tied to the verse" out of the box.
        static let defaultChords = TextBoxFrame(x: 0.05, y: 0.15, width: 0.90, height: 0.55)
    }

    static func defaultFrame(for section: TextBoxSection) -> TextBoxFrame {
        switch section {
        case .verseContent: return .defaultVerse
        case .reference: return .defaultReference
        case .translationName: return .defaultTranslation
        case .subtitle: return .defaultSubtitle
        case .chords: return .defaultChords
        }
    }

    /// A user-created text box — church name, CCLI line, a second reference, a
    /// clock… `sourceRaw` decides where the text comes from.
    struct CustomTextBox: Identifiable, Codable, Equatable {
        var id: UUID = UUID()
        /// Display name shown in lists and on the canvas label. Empty = derived.
        var name: String = ""
        var text: String = ""
        var frame: TextBoxFrame = TextBoxFrame(x: 0.30, y: 0.42, width: 0.40, height: 0.12)
        var style: BoxTextStyle = BoxTextStyle()
        var isVisible: Bool = true
        /// "static" | "mainText" | "reference" | "translation" | "subtitle"
        /// | "date" | "time" | "slideNumber"
        var sourceRaw: String = "static"
        /// Format for date/time sources (see formattedClock).
        var sourceFormatRaw: String = ""
        /// Slide scope: "all" | "first" | "last" (e.g. "Amin." only on the last slide).
        var displayOnRaw: String = "all"
        /// Static text wrapped around a LIVE source's value, e.g. prefix "Ref: "
        /// → "Ref: Ioan 3:16", or suffix " (NTR)". Ignored for the "static"/"auto"
        /// sources and when the live value is empty (so an empty box stays empty).
        var prefix: String = ""
        var suffix: String = ""

        init() {}

        // Resilient decoding — stored profiles survive new fields.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
            frame = try c.decodeIfPresent(TextBoxFrame.self, forKey: .frame) ?? TextBoxFrame(x: 0.30, y: 0.42, width: 0.40, height: 0.12)
            style = try c.decodeIfPresent(BoxTextStyle.self, forKey: .style) ?? BoxTextStyle()
            isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
            sourceRaw = try c.decodeIfPresent(String.self, forKey: .sourceRaw) ?? "static"
            sourceFormatRaw = try c.decodeIfPresent(String.self, forKey: .sourceFormatRaw) ?? ""
            displayOnRaw = try c.decodeIfPresent(String.self, forKey: .displayOnRaw) ?? "all"
            prefix = try c.decodeIfPresent(String.self, forKey: .prefix) ?? ""
            suffix = try c.decodeIfPresent(String.self, forKey: .suffix) ?? ""
        }

        /// Live sources support prefix/suffix; static/auto are used verbatim.
        var supportsAffixes: Bool { sourceRaw != "static" && sourceRaw != "auto" }

        func text(_ slide: SlideValues, now: Date = .now) -> String {
            let value = slide.text(source: sourceRaw, format: sourceFormatRaw, auto: text, staticText: text, now: now)
            // Nothing to show stays nothing, without its prefix and suffix.
            return supportsAffixes && !value.isEmpty ? prefix + value + suffix : value
        }

    }

    struct MediaBox: Identifiable, Codable, Equatable {
        var id: UUID = UUID()
        /// Display name. Empty = file name.
        var name: String = ""
        var frame: TextBoxFrame = TextBoxFrame(x: 0.74, y: 0.05, width: 0.20, height: 0.18)
        var fileName: String = ""
        /// Security-scoped bookmark of the media file (sandbox-safe across launches).
        var bookmarkData: Data? = nil
        var mediaTypeRaw: String = "image"   // image | gif | video
        var opacity: Double = 1.0
        /// Corner radius in points at 1080p reference height.
        var cornerRadius: Double = 0
        /// Edge feather (soft border fade) in points at 1080p reference height.
        var edgeFeather: Double = 0
        var contentModeRaw: String = "fit"   // fit | fill
        /// "file" = this box's own bookmarked file (the original behaviour).
        /// "live" = whatever the Media module is showing right now.
        ///
        /// The live variant is what turns full-screen media into an ordinary
        /// casetă: it used to be two hard-coded layers in the output that bypassed
        /// the box system entirely, so it could not be moved, resized, reordered,
        /// given a transition or hidden like everything else.
        var sourceRaw: String = "file"
        /// When to show: "always" | "bible" | "song" | "text"
        var showOnRaw: String = "always"
        /// Slide scope: "all" | "first" | "last".
        var displayOnRaw: String = "all"
        var isVisible: Bool = true

        init() {}

        // Resilient decoding — stored profiles survive new fields.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
            frame = try c.decodeIfPresent(TextBoxFrame.self, forKey: .frame) ?? TextBoxFrame(x: 0.74, y: 0.05, width: 0.20, height: 0.18)
            fileName = try c.decodeIfPresent(String.self, forKey: .fileName) ?? ""
            bookmarkData = try c.decodeIfPresent(Data.self, forKey: .bookmarkData)
            mediaTypeRaw = try c.decodeIfPresent(String.self, forKey: .mediaTypeRaw) ?? "image"
            opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
            cornerRadius = try c.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 0
            edgeFeather = try c.decodeIfPresent(Double.self, forKey: .edgeFeather) ?? 0
            contentModeRaw = try c.decodeIfPresent(String.self, forKey: .contentModeRaw) ?? "fit"
            sourceRaw = try c.decodeIfPresent(String.self, forKey: .sourceRaw) ?? "file"
            showOnRaw = try c.decodeIfPresent(String.self, forKey: .showOnRaw) ?? "always"
            displayOnRaw = try c.decodeIfPresent(String.self, forKey: .displayOnRaw) ?? "all"
            isVisible = try c.decodeIfPresent(Bool.self, forKey: .isVisible) ?? true
        }

        func resolvedURL() -> URL? {
            guard let data = bookmarkData else { return nil }
            return PresentationManager.resolveBookmark(data)
        }

        /// `key`: the presenter whose slide is on the screen; nil when nothing is.
        func isShown(with key: String?) -> Bool { !PresentationManager.profileKeys.contains(showOnRaw) || showOnRaw == key }

        var isLive: Bool { sourceRaw == "live" }

        /// The one the Media module's content is drawn in: the whole screen,
        /// the picture fitted into it. Its id is always the same, or a layout
        /// made twice from the defaults would be two different ones.
        private static let defaultLiveName = String(localized: "Media (live)", comment: "Default live media box name")
        /// In every language of the app.
        private static let defaultLiveNames = Set(Bundle.main.localizations.compactMap { language in
            Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))?.localizedString(forKey: "Media (live)", value: nil, table: nil)
        })

        /// The name nobody gave it is in the language the app runs in: after a
        /// change of that a look counted as changed.
        mutating func nameAnew() {
            if isLive, name != Self.defaultLiveName, Self.defaultLiveNames.contains(name) { name = Self.defaultLiveName }
        }

        static func live() -> MediaBox {
            var box = MediaBox()
            box.id = UUID(uuidString: "00000000-0000-4000-8000-0000000CA5E7")!
            box.name = defaultLiveName
            box.sourceRaw = "live"
            box.frame = TextBoxFrame(x: 0, y: 0, width: 1, height: 1)
            return box
        }
    }

    // The place of a box in the stacking order, and the name its changes are
    // observed under.
    static func sectionToken(_ section: TextBoxSection) -> String { "section:" + section.rawValue }
    static func customToken(_ id: UUID) -> String { "custom:" + id.uuidString }
    static func mediaToken(_ id: UUID) -> String { "media:" + id.uuidString }

    // MARK: What belongs to a whole presenter

    /// A background: a colour, a picture or video over it, both or neither. One
    /// is common to every presenter; each may have its own, used while `enabled`.
    struct BackgroundConfig: Codable, Equatable {
        var enabled: Bool = false
        var showColor: Bool = false
        var colorHex: String = "000000"
        /// Where the colour goes to, from the top down; empty: it is one colour.
        var endColorHex: String = ""
        var opacity: Double = 1.0
        var useImage: Bool = false
        var imageBookmark: Data? = nil
        var imageName: String = ""
        /// "image" | "gif" | "video" — backgrounds support the full media trio.
        var mediaTypeRaw: String = "image"

        init() {}

        /// One, or two from the top to the bottom.
        var colors: [Color] { [colorHex, endColorHex].compactMap { $0.isEmpty ? nil : Color(hex: $0) } }

        /// The one all presenters share, on a first start: no colour and no
        /// picture, and black once a colour is wanted.
        static var common: BackgroundConfig {
            var config = BackgroundConfig()
            config.colorHex = PresentationDefaults.backgroundColor
            config.opacity = PresentationDefaults.backgroundOpacity
            return config
        }

        init(storedIn defaults: UserDefaults) {
            self = .common
            showColor = defaults.bool(forKey: "pm_backgroundEnabled")
            colorHex = defaults.string(forKey: "pm_backgroundColorHex") ?? colorHex
            endColorHex = defaults.string(forKey: "pm_backgroundEndColorHex") ?? ""
            opacity = defaults.object(forKey: "pm_backgroundOpacity") as? Double ?? opacity
            useImage = defaults.bool(forKey: "pm_useBackgroundImage")
            // Older versions stored the path, and the oldest nothing else.
            let file = defaults.string(forKey: "pm_backgroundImagePath").map { URL(filePath: $0) }
            imageBookmark = defaults.data(forKey: "pm_backgroundImageBookmark") ?? (useImage ? file.flatMap(PresentationManager.makeBookmark) : nil)
            imageName = defaults.string(forKey: "pm_backgroundImageName") ?? file?.lastPathComponent ?? ""
            mediaTypeRaw = defaults.string(forKey: "pm_backgroundMediaTypeRaw") ?? mediaTypeRaw
        }

        func store(in defaults: UserDefaults) {
            defaults.set(showColor, forKey: "pm_backgroundEnabled")
            defaults.set(colorHex, forKey: "pm_backgroundColorHex")
            defaults.set(endColorHex, forKey: "pm_backgroundEndColorHex")
            defaults.set(opacity, forKey: "pm_backgroundOpacity")
            defaults.set(useImage, forKey: "pm_useBackgroundImage")
            defaults.set(imageBookmark, forKey: "pm_backgroundImageBookmark")
            defaults.set(imageName, forKey: "pm_backgroundImageName")
            defaults.set(mediaTypeRaw, forKey: "pm_backgroundMediaTypeRaw")
            // Left there, it brought a picture back that was replaced long ago
            // when a theme came whose own was missing.
            defaults.removeObject(forKey: "pm_backgroundImagePath")
        }

        // Resilient decoding: missing keys fall back to defaults so stored
        // configs and imported themes survive future model growth.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
            showColor = try c.decodeIfPresent(Bool.self, forKey: .showColor) ?? false
            colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex) ?? "000000"
            endColorHex = try c.decodeIfPresent(String.self, forKey: .endColorHex) ?? ""
            opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
            useImage = try c.decodeIfPresent(Bool.self, forKey: .useImage) ?? false
            imageBookmark = try c.decodeIfPresent(Data.self, forKey: .imageBookmark)
            imageName = try c.decodeIfPresent(String.self, forKey: .imageName) ?? ""
            mediaTypeRaw = try c.decodeIfPresent(String.self, forKey: .mediaTypeRaw) ?? "image"
        }
    }

    /// Presentation behavior per content type ("bible"/"song"/"text") — travels
    /// with themes. Extend here when a presenter needs a new option.
    struct ContentOptions: Codable, Equatable {
        /// "none" | "upper" | "lower" — applied to the main text at render time.
        var textTransformRaw: String = "none"
        /// Render the reference/title in uppercase (e.g. "IOAN 3:16").
        var referenceUppercase: Bool = false

        // MARK: Interlinear (Bible) — render each word as a stacked column.
        /// "off" | "gloss" (word + meaning) | "full" (word + gloss + Strong's + morph).
        var interlinearModeRaw: String = "off"
        var interlinearShowGloss: Bool = true
        var interlinearShowStrong: Bool = true
        var interlinearShowMorph: Bool = true
        /// Empty = renderer default colour. Per-annotation-row colours.
        var interlinearGlossColorHex: String = ""
        var interlinearStrongColorHex: String = ""
        var interlinearMorphColorHex: String = ""
        /// Annotation font size as a fraction of the verse font.
        var interlinearGlossScale: Double = 0.55
        var interlinearStrongScale: Double = 0.42
        var interlinearMorphScale: Double = 0.38
        /// Gap between word columns and between stacked rows.
        var interlinearColumnSpacing: Double = 12
        var interlinearRowSpacing: Double = 2

        // MARK: Multi-verse (Bible) — how several selected verses render together.
        /// "inline" (one flowing paragraph) | "newLine" (each verse on its own line).
        var multiVerseLayoutRaw: String = "inline"
        /// Prefix each verse with its number, e.g. "(3) For God so loved…".
        var multiVerseShowNumbers: Bool = false
        /// Wrap the joined verses in a custom template when 2+ verses show.
        var multiVerseCustomEnabled: Bool = false
        /// Template used when `multiVerseCustomEnabled`. Tokens: {verses} {ref} {n}.
        /// If it omits {verses}, the verses are appended after the template.
        var multiVerseCustomText: String = ""

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            textTransformRaw = try c.decodeIfPresent(String.self, forKey: .textTransformRaw) ?? "none"
            referenceUppercase = try c.decodeIfPresent(Bool.self, forKey: .referenceUppercase) ?? false
            interlinearModeRaw = try c.decodeIfPresent(String.self, forKey: .interlinearModeRaw) ?? "off"
            interlinearShowGloss = try c.decodeIfPresent(Bool.self, forKey: .interlinearShowGloss) ?? true
            interlinearShowStrong = try c.decodeIfPresent(Bool.self, forKey: .interlinearShowStrong) ?? true
            interlinearShowMorph = try c.decodeIfPresent(Bool.self, forKey: .interlinearShowMorph) ?? true
            interlinearGlossColorHex = try c.decodeIfPresent(String.self, forKey: .interlinearGlossColorHex) ?? ""
            interlinearStrongColorHex = try c.decodeIfPresent(String.self, forKey: .interlinearStrongColorHex) ?? ""
            interlinearMorphColorHex = try c.decodeIfPresent(String.self, forKey: .interlinearMorphColorHex) ?? ""
            interlinearGlossScale = try c.decodeIfPresent(Double.self, forKey: .interlinearGlossScale) ?? 0.55
            interlinearStrongScale = try c.decodeIfPresent(Double.self, forKey: .interlinearStrongScale) ?? 0.42
            interlinearMorphScale = try c.decodeIfPresent(Double.self, forKey: .interlinearMorphScale) ?? 0.38
            interlinearColumnSpacing = try c.decodeIfPresent(Double.self, forKey: .interlinearColumnSpacing) ?? 12
            interlinearRowSpacing = try c.decodeIfPresent(Double.self, forKey: .interlinearRowSpacing) ?? 2
            multiVerseLayoutRaw = try c.decodeIfPresent(String.self, forKey: .multiVerseLayoutRaw) ?? "inline"
            multiVerseShowNumbers = try c.decodeIfPresent(Bool.self, forKey: .multiVerseShowNumbers) ?? false
            multiVerseCustomEnabled = try c.decodeIfPresent(Bool.self, forKey: .multiVerseCustomEnabled) ?? false
            multiVerseCustomText = try c.decodeIfPresent(String.self, forKey: .multiVerseCustomText) ?? ""
        }
    }

    /// Per-box transition override: OFF = the box follows the profile's
    /// transitions; ON = its own effects, delay (stagger) and duration.
    struct BoxTransition: Codable, Equatable {
        var isCustomized: Bool = false
        var inRaw: String = ""        // "" = profile effect
        var changeRaw: String = ""
        var outRaw: String = ""
        var delay: Double = 0         // seconds after the others (stagger)
        var duration: Double = -1     // -1 = phase/profile duration

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            isCustomized = try c.decodeIfPresent(Bool.self, forKey: .isCustomized) ?? false
            inRaw = try c.decodeIfPresent(String.self, forKey: .inRaw) ?? ""
            changeRaw = try c.decodeIfPresent(String.self, forKey: .changeRaw) ?? ""
            outRaw = try c.decodeIfPresent(String.self, forKey: .outRaw) ?? ""
            delay = try c.decodeIfPresent(Double.self, forKey: .delay) ?? 0
            duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? -1
        }
    }

    /// EVERYTHING layout-related is per presenter: Bible, Songs and Slides each
    /// have their own boxes, styles, sources, order, background, options and
    /// transitions. The editor edits ONE profile; the output renders the live
    /// content's profile. Keys: "bible" | "song" | "text".
    struct LayoutProfile: Codable, Equatable {
        var frames: [String: TextBoxFrame] = [:]
        var visibility: [String: Bool] = [:]
        var styles: [String: BoxTextStyle] = [:]
        var sources: [String: String] = [:]
        var sourceFormats: [String: String] = [:]
        var staticTexts: [String: String] = [:]
        var customTextBoxes: [CustomTextBox] = []
        var mediaBoxes: [MediaBox] = []
        var boxOrder: [String] = []
        var background: BackgroundConfig = BackgroundConfig()
        var options: ContentOptions = ContentOptions()
        /// Text transitions (raw values from `transitionOptions`):
        /// in = first appearance, change = slide → slide, out = clear.
        var transitionInRaw: String = "fade"
        var transitionChangeRaw: String = "fade"
        var transitionOutRaw: String = "fade"
        /// -1 = use the global transition duration.
        var transitionDurationOverride: Double = -1
        /// Per-PHASE duration overrides; -1 = the profile/general duration.
        var transitionInDuration: Double = -1
        var transitionChangeDuration: Double = -1
        var transitionOutDuration: Double = -1
        /// Per-section slide scope: "all" | "first" | "last" (e.g. show the
        /// song title only on the first slide). Keyed by section rawValue.
        var displayOn: [String: String] = [:]
        /// Per-box transition overrides (general → personalizează, like text
        /// styles). Keyed by z-order token.
        var boxTransitionOverrides: [String: BoxTransition] = [:]
        /// Custom accent colors for the editor chrome (list swatch, canvas
        /// border). Keyed by z-order token; absent = the kind's default color.
        var boxColors: [String: String] = [:]
        /// Built-in sections the operator DELETED from this presenter, by rawValue.
        ///
        /// Distinct from `visibility`: hidden means "still a casetă, currently not
        /// drawn" (the eye toggles it), removed means "not in this presenter's list
        /// at all". Their frames/styles are deliberately KEPT, so restoring a
        /// section from the add menu brings its layout back rather than resetting it.
        var removedSections: [String] = []
        /// Whether the operator deleted the LIVE media casetă from this profile.
        ///
        /// The casetă is re-seeded whenever a profile turns up without one — a
        /// theme saved before it existed carries a media profile that simply has
        /// no way to render the module's media, and applying such a theme used to
        /// leave the presenter permanently broken with no way back. Healing has to
        /// be able to tell "this theme predates the feature" from "I deleted it on
        /// purpose", and only the profile itself can say which.
        var liveMediaRemoved: Bool = false
        /// Text settings of its own, from a theme only this presenter wears.
        /// nil: the ones all presenters share.
        var text: CommonText?

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            frames = try c.decodeIfPresent([String: TextBoxFrame].self, forKey: .frames) ?? [:]
            visibility = try c.decodeIfPresent([String: Bool].self, forKey: .visibility) ?? [:]
            styles = try c.decodeIfPresent([String: BoxTextStyle].self, forKey: .styles) ?? [:]
            sources = try c.decodeIfPresent([String: String].self, forKey: .sources) ?? [:]
            sourceFormats = try c.decodeIfPresent([String: String].self, forKey: .sourceFormats) ?? [:]
            staticTexts = try c.decodeIfPresent([String: String].self, forKey: .staticTexts) ?? [:]
            customTextBoxes = try c.decodeIfPresent([CustomTextBox].self, forKey: .customTextBoxes) ?? []
            mediaBoxes = try c.decodeIfPresent([MediaBox].self, forKey: .mediaBoxes) ?? []
            boxOrder = try c.decodeIfPresent([String].self, forKey: .boxOrder) ?? []
            background = try c.decodeIfPresent(BackgroundConfig.self, forKey: .background) ?? BackgroundConfig()
            options = try c.decodeIfPresent(ContentOptions.self, forKey: .options) ?? ContentOptions()
            transitionInRaw = try c.decodeIfPresent(String.self, forKey: .transitionInRaw) ?? "fade"
            transitionChangeRaw = try c.decodeIfPresent(String.self, forKey: .transitionChangeRaw) ?? "fade"
            transitionOutRaw = try c.decodeIfPresent(String.self, forKey: .transitionOutRaw) ?? "fade"
            transitionDurationOverride = try c.decodeIfPresent(Double.self, forKey: .transitionDurationOverride) ?? -1
            transitionInDuration = try c.decodeIfPresent(Double.self, forKey: .transitionInDuration) ?? -1
            transitionChangeDuration = try c.decodeIfPresent(Double.self, forKey: .transitionChangeDuration) ?? -1
            transitionOutDuration = try c.decodeIfPresent(Double.self, forKey: .transitionOutDuration) ?? -1
            displayOn = try c.decodeIfPresent([String: String].self, forKey: .displayOn) ?? [:]
            boxTransitionOverrides = try c.decodeIfPresent([String: BoxTransition].self, forKey: .boxTransitionOverrides) ?? [:]
            boxColors = try c.decodeIfPresent([String: String].self, forKey: .boxColors) ?? [:]
            removedSections = try c.decodeIfPresent([String].self, forKey: .removedSections) ?? []
            liveMediaRemoved = try c.decodeIfPresent(Bool.self, forKey: .liveMediaRemoved) ?? false
            text = try c.decodeIfPresent(CommonText.self, forKey: .text)
        }

        /// Sensible starting layout per presenter.
        static func defaultProfile(for key: String) -> LayoutProfile {
            var p = LayoutProfile()
            p.frames = [
                TextBoxSection.verseContent.rawValue: .defaultVerse,
                TextBoxSection.reference.rawValue: .defaultReference,
                TextBoxSection.translationName.rawValue: .defaultTranslation,
                TextBoxSection.subtitle.rawValue: .defaultSubtitle,
            ]
            switch key {
            case "song":
                // Songs: lyrics + title + verse label. No Bible translation.
                // The chord chart ships hidden — enable it for a stage/musician layout.
                p.frames[TextBoxSection.chords.rawValue] = .defaultChords
                p.visibility = [
                    TextBoxSection.verseContent.rawValue: true,
                    TextBoxSection.reference.rawValue: true,
                    TextBoxSection.translationName.rawValue: false,
                    TextBoxSection.subtitle.rawValue: true,
                    TextBoxSection.chords.rawValue: false,
                ]
            case "text":
                p.visibility = [
                    TextBoxSection.verseContent.rawValue: true,
                    TextBoxSection.reference.rawValue: true,
                    TextBoxSection.translationName.rawValue: false,
                    TextBoxSection.subtitle.rawValue: false,
                ]
            case "media":
                // The module's media arrives in a real casetă rather than as a
                // hard-coded full-screen layer: full bleed to start, and from there
                // movable, resizable, reorderable, hideable and transitionable like
                // any other box.
                p.addLiveMediaBox()

                // Every built-in text box still ships hidden so a photo or video is
                // never covered by default; the profile is for overlays.
                p.visibility = [
                    TextBoxSection.verseContent.rawValue: false,
                    TextBoxSection.reference.rawValue: false,
                    TextBoxSection.translationName.rawValue: false,
                    TextBoxSection.subtitle.rawValue: false,
                ]
            default: // bible
                p.visibility = [
                    TextBoxSection.verseContent.rawValue: true,
                    TextBoxSection.reference.rawValue: true,
                    TextBoxSection.translationName.rawValue: false,
                    TextBoxSection.subtitle.rawValue: false,
                ]
            }
            return p
        }

        // MARK: The boxes in it

        /// From the back to the front. A box the stored order does not name yet
        /// is at the front; one that is gone is left out.
        func tokens(for key: String) -> [String] {
            let boxes = mediaBoxes.map { mediaToken($0.id) }
                + relevantSections(for: key).filter { !removedSections.contains($0.rawValue) }.map(sectionToken)
                + customTextBoxes.map { customToken($0.id) }
            let known = Set(boxes), stored = boxOrder.filter(known.contains), placed = Set(stored)
            return stored + boxes.filter { !placed.contains($0) }
        }

        func isVisible(_ section: TextBoxSection, for key: String) -> Bool {
            visibility[section.rawValue] ?? Self.defaultProfile(for: key).visibility[section.rawValue] ?? true
        }

        var hasLiveMediaBox: Bool { mediaBoxes.contains(where: \.isLive) }

        /// Behind everything else, so that what the layout has stays in front.
        mutating func addLiveMediaBox() {
            guard !hasLiveMediaBox else { return }
            let live = MediaBox.live()
            liveMediaRemoved = false
            // It was that box, and has a file of its own since.
            if let place = mediaBoxes.firstIndex(where: { $0.id == live.id }) { giveNewID(toMediaBoxAt: place) }
            mediaBoxes.insert(live, at: 0)
            boxOrder.insert(mediaToken(live.id), at: 0)
        }

        private mutating func giveNewID(toMediaBoxAt place: Int) {
            let old = mediaToken(mediaBoxes[place].id), id = UUID(), new = mediaToken(id)
            mediaBoxes[place].id = id
            if let last = boxOrder.lastIndex(of: old) { boxOrder[last] = new }
            boxColors[new] = boxColors.removeValue(forKey: old)
            boxTransitionOverrides[new] = boxTransitionOverrides.removeValue(forKey: old)
        }

        /// Fit for `key`. A layout for media saved before there was a box for
        /// them has nothing to draw them in; one the operator took it out of
        /// says so itself.
        func fitted(for key: String) -> LayoutProfile {
            var layout = self
            for place in layout.mediaBoxes.indices { layout.mediaBoxes[place].nameAnew() }
            // Two boxes with one id were stored: the first was drawn in the place
            // of both, and a file that was chosen was never seen.
            if Set(mediaBoxes.map(\.id)).count < mediaBoxes.count {
                var seen: Set<UUID> = []
                for place in layout.mediaBoxes.indices where !seen.insert(layout.mediaBoxes[place].id).inserted { layout.giveNewID(toMediaBoxAt: place) }
            }
            if key == "media", !liveMediaRemoved, !hasLiveMediaBox { layout.addLiveMediaBox() }
            return layout
        }

        /// This layout for another presenter: without the boxes that one does
        /// not have, which could be neither seen nor removed there but went
        /// along into its themes.
        func copied(to key: String) -> LayoutProfile {
            var copy = self
            let allowed = Set(relevantSections(for: key).map(\.rawValue))
            for section in TextBoxSection.allCases where !allowed.contains(section.rawValue) {
                let raw = section.rawValue, token = sectionToken(section)
                copy.frames[raw] = nil
                copy.visibility[raw] = nil
                copy.styles[raw] = nil
                copy.sources[raw] = nil
                copy.sourceFormats[raw] = nil
                copy.staticTexts[raw] = nil
                copy.displayOn[raw] = nil
                copy.boxTransitionOverrides[token] = nil
                copy.boxColors[token] = nil
                copy.boxOrder.removeAll { $0 == token }
            }
            let defaults = Self.defaultProfile(for: key)
            for raw in allowed where copy.visibility[raw] == nil { copy.visibility[raw] = defaults.visibility[raw] }
            // Of the other presenter: "only with a song", "only on the chorus".
            // Drawn in the editor, such a box was never on the screen.
            let scopes = Set(displayScopeOptions(for: key).map(\.raw))
            for place in copy.mediaBoxes.indices {
                if copy.mediaBoxes[place].showOnRaw != "always" { copy.mediaBoxes[place].showOnRaw = key }
                if !scopes.contains(copy.mediaBoxes[place].displayOnRaw) { copy.mediaBoxes[place].displayOnRaw = "all" }
            }
            for place in copy.customTextBoxes.indices where !scopes.contains(copy.customTextBoxes[place].displayOnRaw) { copy.customTextBoxes[place].displayOnRaw = "all" }
            copy.displayOn = copy.displayOn.mapValues { scopes.contains($0) ? $0 : "all" }
            return copy.fitted(for: key)
        }
    }

    /// A layout for every presenter, whatever was stored: nothing could be
    /// projected through one that was missing.
    static func completed(_ stored: [String: LayoutProfile]) -> [String: LayoutProfile] {
        Dictionary(uniqueKeysWithValues: profileKeys.map { ($0, (stored[$0] ?? .defaultProfile(for: $0)).fitted(for: $0)) })
    }

    /// The layouts, or what an older version stored of its only one.
    static func storedLayouts(in defaults: UserDefaults) -> [String: LayoutProfile] {
        func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        if let stored = read([String: LayoutProfile].self, "pm_layoutProfiles"), !stored.isEmpty { return completed(stored) }

        let frames: [(TextBoxSection, String)] = [(.verseContent, "pm_verseBoxFrame"), (.reference, "pm_refBoxFrame"),
                                                  (.translationName, "pm_translationBoxFrame"), (.subtitle, "pm_subtitleBoxFrame")]
        let backgrounds = read([String: BackgroundConfig].self, "pm_contentBackgrounds") ?? [:]
        let customBoxes = read([CustomTextBox].self, "pm_customTextBoxes") ?? []
        let mediaBoxes = read([MediaBox].self, "pm_mediaBoxes") ?? []
        var layouts: [String: LayoutProfile] = [:]
        for key in profileKeys {
            // Over the defaults of the presenter: from an empty layout, the
            // box for media was missing on a first start.
            var layout = LayoutProfile.defaultProfile(for: key)
            for (section, name) in frames { if let frame = read(TextBoxFrame.self, name) { layout.frames[section.rawValue] = frame.clamped() } }
            layout.styles[TextBoxSection.verseContent.rawValue] = read(BoxTextStyle.self, "pm_verseStyle")
            layout.styles[TextBoxSection.reference.rawValue] = read(BoxTextStyle.self, "pm_refStyle")
            layout.customTextBoxes = customBoxes
            layout.mediaBoxes += mediaBoxes
            layout.boxOrder = (defaults.stringArray(forKey: "pm_boxOrder") ?? []) + layout.boxOrder
            if let visible = defaults.object(forKey: "pm_verseBoxVisible") as? Bool { layout.visibility[TextBoxSection.verseContent.rawValue] = visible }
            if let background = backgrounds[key] { layout.background = background }
            layouts[key] = layout
        }
        return layouts
    }
}
