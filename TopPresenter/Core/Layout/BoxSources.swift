//
//  BoxSources.swift
//  TopPresenter
//
//  What a box can show: the words, everything known about them, and the clock.
//

import AppKit

extension PresentationManager {
    /// Everything the boxes can show of one slide: the one on the output, or the
    /// one a panel or the theme editor shows. Each of those used to hand over
    /// the few values it knew of, so a box with the author of a song or the time
    /// on a slide was right in one place and empty or 0:00 in another.
    struct SlideValues: Equatable {
        var mainText = ""
        /// The reference of a verse; the title of a song, a slide or a file.
        var reference = ""
        var subtitle = ""
        var translationName = ""
        /// The words of a verse by kind.
        var mainRuns: [VerseRun] = []

        var footnote = "", crossReference = "", heading = "", gloss = "", strongs = ""

        var songAuthor = "", songCopyright = "", songCCLI = "", songbook = "", songStyle = "", songKey = "", songTempo = ""
        /// What `subtitle` was made from, for a box that writes it another way.
        var part: SongPartName?
        /// The song is sung in; empty when nobody knows.
        var songLanguage = ""
        /// The words with their chords, to be drawn as they are.
        var songLines: [SongLine] = []
        /// "chorus", "verse"… as chosen in the editor; empty when it was not.
        var sectionType = ""

        /// Whose transpose and capo the chords follow.
        var chordSong = ""

        /// "image", "video" or "document".
        var mediaKind = ""
        var mediaURL: URL?
        /// Read while the file may be opened, so that no window has to open it.
        var mediaImage: NSImage?

        /// How the slide after it begins.
        var nextText = ""
        /// What a presentation says to whoever speaks.
        var notes = ""
        /// It is drawn with this and not with the look of the service.
        var design: SlideDesign?

        var slideIndex = 0
        var slideCount = 1
        /// Of a song: where the slide stands in it.
        var place = SlidePlace()
        /// Since when it is on the output.
        var shownAt: Date?

        var isFirstSlide: Bool { slideIndex <= 0 }
        var isLastSlide: Bool { slideIndex >= slideCount - 1 }
        /// "2 / 7"
        var slideNumberText: String { "\(min(slideIndex, slideCount - 1) + 1) / \(max(slideCount, 1))" }
        var hasChords: Bool { songLines.contains { !$0.chords.isEmpty } }

        /// Without what nobody sees: where it stands in the song and, when no
        /// box or layer tells that (`tellsPlace`), its number. That of a page in
        /// a document says which picture it is.
        func asSeen(tellsPlace: Bool) -> Self {
            var seen = self
            seen.place = SlidePlace()
            if !tellsPlace, mediaURL == nil { (seen.slideIndex, seen.slideCount) = (0, 1) }
            return seen
        }

        /// The kind chosen in the editor; for a song without kinds, its label.
        var isChorusSlide: Bool {
            if let part { return part.kind == .chorus }
            if !sectionType.isEmpty { return sectionType == "chorus" }
            let label = subtitle.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).trimmingCharacters(in: .whitespaces)
            return ["refren", "chorus", "cor"].contains { label.hasPrefix($0) }
        }

        /// Whether a box shown on some slides only is shown on this one.
        func matches(scope raw: String) -> Bool {
            switch raw {
            case "first": isFirstSlide
            case "last": isLastSlide
            case "chorus": isChorusSlide
            case "verses": !isChorusSlide
            default: true
            }
        }

        /// What a built-in box shows by itself.
        func text(of section: TextBoxSection) -> String {
            switch section {
            case .verseContent, .chords: mainText
            case .reference: reference
            case .translationName: translationName
            case .subtitle: subtitle
            }
        }

        /// `auto`: what the box shows without a source.
        func text(source raw: String, format: String = "", auto: String = "", staticText: String = "", now: Date = .now) -> String {
            switch raw {
            case "mainText": mainText
            case "reference": reference
            case "translation": translationName
            case "subtitle": part?.text(.init(rawValue: format) ?? .place) ?? subtitle
            case "footnote": footnote
            case "crossReference": crossReference
            case "heading": heading
            case "gloss": gloss
            case "strongs": strongs
            case "author": songAuthor
            case "copyright": songCopyright
            case "ccli": songCCLI
            case "songbook": songbook
            case "style": songStyle
            case "songKey": songKey
            case "songTempo": songTempo
            case "amen": SongLanguage.amen(songLanguage)
            case "static": staticText
            case "date", "time", "countdown", "elapsed": PresentationManager.formattedClock(source: raw, format: format, now: now)
            case "slideTimer":
                PresentationManager.formattedSpan(shownAt.map { now.timeIntervalSince($0) } ?? 0, style: ClockOptions(raw: format).style)
            case "slideNumber": slideNumberText
            case "next": nextText
            case "notes": notes
            case "mediaFile": mediaURL?.lastPathComponent ?? ""
            case "mediaName": mediaURL?.deletingPathExtension().lastPathComponent ?? ""
            case "mediaExtension": mediaURL?.pathExtension.uppercased() ?? ""
            case "mediaKind": mediaKindLabel
            default: auto
            }
        }

        private var mediaKindLabel: String {
            guard let kind = MediaKind(rawValue: mediaKind) else { return "" }
            // A GIF is an image that moves.
            if kind == .image, mediaURL?.pathExtension.lowercased() == "gif" { return "GIF" }
            return kind == .image ? String(localized: "Imagine", comment: "Media kind") : kind.filterLabel
        }
    }

    // MARK: - The sources to choose from

    /// The source choices a presenter offers, with PER-PRESENTER labels —
    /// Songs pull from lyrics/title/strofă, Slides from content/title, etc.
    /// The source list for a presenter: a COMMON CORE every presenter offers,
    /// then that presenter's own extras.
    ///
    /// It used to be four disjoint lists, so a media caption could not show the
    /// main text, and a slide could not show a subtitle — a casetă behaved
    /// differently depending on which presenter you happened to be editing, for no
    /// reason the operator could see. The labels still follow the edited presenter
    /// ("Versuri" in Songs, "Text verset" in Bible) because the same field means
    /// different things there; the CHOICES no longer do.
    static func sourceOptions(for key: String) -> [(raw: String, label: String)] {
        commonSourceOptions(for: key) + presenterSourceOptions(for: key) + genericSourceOptions()
    }

    /// The same options, guaranteed to contain `selection`.
    ///
    /// `presenterSourceOptions` is still disjoint per presenter — "mediaName"
    /// exists only under "media", "ccli" only under "song". A casetă keeps its
    /// `sourceRaw` when you switch the layout editor to another presenter, so
    /// the Picker ends up with a selection that matches none of its tags, and
    /// SwiftUI says so out loud:
    ///
    ///   Picker: the selection "mediaName" is invalid and does not have an
    ///   associated tag, this will give undefined results.
    ///
    /// "Undefined" is not cosmetic: the control can display the wrong row and
    /// write that wrong value back on the next interaction, silently retargeting
    /// the box. Carrying the orphan as its own entry keeps the Picker honest —
    /// the box goes on saying what it is bound to, and the operator can see that
    /// it belongs to a different presenter instead of having it quietly changed.
    static func sourceOptions(for key: String,
                              including selection: String) -> [(raw: String, label: String)] {
        var options = sourceOptions(for: key)
        guard !selection.isEmpty,
              selection != "auto", selection != "static",
              !options.contains(where: { $0.raw == selection }) else { return options }

        let label = knownSourceLabel(selection, for: key) ?? selection
        options.append((selection,
                        String(localized: "\(label) — other layout",
                               comment: "Box source belonging to a different presenter")))
        return options
    }

    /// Live fields every presenter carries, labelled in that presenter's language.
    static func commonSourceOptions(for key: String) -> [(raw: String, label: String)] {
        switch key {
        case "song":
            return [
                ("mainText", String(localized: "Versuri (live)", comment: "Box source")),
                ("reference", String(localized: "Titlu cântec (live)", comment: "Box source")),
                ("subtitle", String(localized: "Etichetă strofă (live)", comment: "Box source")),
            ]
        case "text":
            return [
                ("mainText", String(localized: "Conținut slide (live)", comment: "Box source")),
                ("reference", String(localized: "Titlu slide (live)", comment: "Box source")),
                ("subtitle", String(localized: "Subtitlu slide (live)", comment: "Box source")),
            ]
        case "media":
            return [
                ("mainText", String(localized: "Text principal (live)", comment: "Box source")),
                ("reference", String(localized: "Titlu media (live)", comment: "Box source")),
                ("subtitle", String(localized: "Subtitlu (live)", comment: "Box source")),
            ]
        default:
            return [
                ("mainText", String(localized: "Text verset (live)", comment: "Box source")),
                ("reference", String(localized: "Referință (live)", comment: "Box source")),
                ("subtitle", String(localized: "Subtitlu (live)", comment: "Box source")),
            ]
        }
    }

    /// What only this presenter can supply.
    static func presenterSourceOptions(for key: String) -> [(raw: String, label: String)] {
        switch key {
        case "song":
            return [
                ("author", String(localized: "Autor (live)", comment: "Box source")),
                ("copyright", String(localized: "Copyright (live)", comment: "Box source")),
                ("ccli", String(localized: "Număr CCLI (live)", comment: "Box source")),
                ("songbook", String(localized: "Carte de cântări (live)", comment: "Box source")),
                ("style", String(localized: "Stil (live)", comment: "Box source")),
                ("songKey", String(localized: "Tonalitate (live)", comment: "Box source")),
                ("songTempo", String(localized: "Tempo (live)", comment: "Box source")),
                ("amen", String(localized: "“Amen” in the song's language", comment: "Box source")),
            ]
        case "text":
            return []
        case "media":
            return [
                ("mediaFile", String(localized: "Nume fișier (live)", comment: "Box source — media")),
                ("mediaName", String(localized: "Nume fără extensie (live)", comment: "Box source — media")),
                ("mediaKind", String(localized: "Tip media (live)", comment: "Box source — media")),
                ("mediaExtension", String(localized: "Extensie fișier (live)", comment: "Box source — media")),
            ]
        default:
            return [
                ("translation", String(localized: "Traducere (live)", comment: "Box source")),
                ("heading", String(localized: "Titlu secțiune (live)", comment: "Box source")),
                ("footnote", String(localized: "Notă de subsol (live)", comment: "Box source")),
                ("crossReference", String(localized: "Referințe încrucișate (live)", comment: "Box source")),
                ("gloss", String(localized: "Glosă interliniară (live)", comment: "Box source")),
                ("strongs", String(localized: "Numere Strong (live)", comment: "Box source")),
            ]
        }
    }

    /// Identical everywhere: nothing here depends on what is being presented.
    static func genericSourceOptions() -> [(raw: String, label: String)] {
        [
            ("static", String(localized: "Text static", comment: "Box source")),
            ("date", String(localized: "Data curentă", comment: "Box source")),
            ("time", String(localized: "Ora curentă", comment: "Box source")),
            ("slideNumber", String(localized: "Număr slide (2 / 7)", comment: "Box source")),
            ("next", String(localized: "Next slide (live)", comment: "Box source — how the slide after this one begins")),
            ("notes", String(localized: "Notes of the slide (live)", comment: "Box source — what a PowerPoint file has written for the speaker")),
            ("countdown", String(localized: "Cronometru invers", comment: "Box source")),
            ("elapsed", String(localized: "Timp scurs", comment: "Box source")),
            ("slideTimer", String(localized: "Timp pe slide-ul curent", comment: "Box source")),
        ]
    }

    /// A source in words: in those of this presenter, else of the one that has it.
    static func sourceOptionLabel(_ raw: String, for key: String = "bible") -> String {
        knownSourceLabel(raw, for: key) ?? String(localized: "Implicit (auto)", comment: "Box source")
    }

    private static func knownSourceLabel(_ raw: String, for key: String) -> String? {
        ([key] + profileKeys).lazy.compactMap { key in sourceOptions(for: key).first { $0.raw == raw }?.label }.first
    }

    // MARK: - On which slides

    static let displayScopeOptions: [(raw: String, label: String)] = [
        ("all", String(localized: "Toate", comment: "Slide scope")),
        ("first", String(localized: "Primul", comment: "Slide scope")),
        ("last", String(localized: "Ultimul", comment: "Slide scope")),
    ]

    /// Songs additionally scope by section kind: only on the chorus (Refren /
    /// Chorus / Cor labels) or only on the verses.
    static func displayScopeOptions(for key: String) -> [(raw: String, label: String)] {
        guard key == "song" else { return displayScopeOptions }
        return displayScopeOptions + [
            ("chorus", String(localized: "Refren", comment: "Slide scope")),
            ("verses", String(localized: "Strofe", comment: "Slide scope")),
        ]
    }

    // MARK: - Clocks

    /// Formats the date/time sources. Date formats: "" (long) | "short" | "weekday".
    /// Time formats: "" (HH:MM) | "hms" (HH:MM:SS).
    /// Configuration for a time-based casetă: which preset, which time zone, and
    /// for a countdown, what it counts towards.
    ///
    /// Encoded into the box's EXISTING `sourceFormat` slot rather than new fields
    /// on `LayoutProfile`. That slot exists precisely to configure a source, and it
    /// already flows through themes, export/import and undo — so a countdown
    /// survives all of that with no schema change. The encoding is
    /// `style|tz=<identifier>|target=<ISO8601>`, and unknown segments are ignored,
    /// so an older build reads a newer string as just its style. The target is
    /// second-precision — a countdown has no use for milliseconds — so a round
    /// trip drops any fraction.
    struct ClockOptions: Equatable {
        var style: String = ""
        var timeZoneID: String = ""
        var target: Date? = nil

        init(style: String = "", timeZoneID: String = "", target: Date? = nil) {
            self.style = style
            self.timeZoneID = timeZoneID
            self.target = target
        }

        init(raw: String) {
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            style = parts.first ?? ""
            for part in parts.dropFirst() {
                if part.hasPrefix("tz=") {
                    timeZoneID = String(part.dropFirst(3))
                } else if part.hasPrefix("target=") {
                    target = ISO8601DateFormatter().date(from: String(part.dropFirst(7)))
                }
            }
        }

        var raw: String {
            var out = [style]
            if !timeZoneID.isEmpty { out.append("tz=" + timeZoneID) }
            if let target { out.append("target=" + ISO8601DateFormatter().string(from: target)) }
            return out.joined(separator: "|")
        }

        var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
        /// True when the display changes every second rather than every minute.
        var needsSeconds: Bool { style == "hms" }
    }

    /// Whether the current locale writes 13:00 rather than 1 PM.
    static var usesTwentyFourHourClock: Bool {
        let template = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "H"
        return !template.contains("a")
    }

    /// Renders a countdown/elapsed span. Always the same width family so the text
    /// does not jitter as digits change: h:mm:ss above an hour, m:ss below.
    static func formattedSpan(_ seconds: TimeInterval, style: String) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        let h = clamped / 3600, m = (clamped % 3600) / 60, sec = clamped % 60
        switch style {
        case "mmss": return String(format: "%02d:%02d", h * 60 + m, sec)
        case "hm":   return String(format: "%d:%02d", h, m)
        default:     return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec)
                                  : String(format: "%d:%02d", m, sec)
        }
    }

    static func formattedClock(source: String, format: String, now: Date) -> String {
        let options = ClockOptions(raw: format)
        switch source {
        case "date":
            switch options.style {
            case "short":
                var s = Date.FormatStyle(date: .numeric, time: .omitted)
                s.timeZone = options.timeZone
                return now.formatted(s)
            case "weekday":
                var s = Date.FormatStyle().weekday(.wide).day().month(.wide).year()
                s.timeZone = options.timeZone
                return now.formatted(s)
            default:
                var s = Date.FormatStyle(date: .long, time: .omitted)
                s.timeZone = options.timeZone
                return now.formatted(s)
            }
        case "time":
            // AM/PM is omitted on a 24-hour locale, where it means nothing, and
            // KEPT on a 12-hour one, where dropping it renders 21:00 as a bare
            // "09" — indistinguishable from nine in the morning on a projector.
            var s = Date.FormatStyle()
                .hour(usesTwentyFourHourClock ? .twoDigits(amPM: .omitted) : .defaultDigits(amPM: .abbreviated))
                .minute(.twoDigits)
            if options.style == "hms" { s = s.second(.twoDigits) }
            s.timeZone = options.timeZone
            return now.formatted(s)
        case "countdown":
            // No target set yet: show zero rather than a stale or absurd number,
            // so an unconfigured box reads as "not started" instead of wrong.
            guard let target = options.target else { return formattedSpan(0, style: options.style) }
            return formattedSpan(target.timeIntervalSince(now), style: options.style)
        case "elapsed":
            guard let target = options.target else { return formattedSpan(0, style: options.style) }
            return formattedSpan(now.timeIntervalSince(target), style: options.style)
        default:
            return ""
        }
    }

    /// How often a source changes by itself: every second, every minute, or never.
    static func clockTick(source: String, format: String) -> TimeInterval? {
        let options = ClockOptions(raw: format)
        return switch source {
        case "countdown", "elapsed", "slideTimer": options.style == "hm" ? 60 : 1
        case "time": options.needsSeconds ? 1 : 60
        case "date": 60
        default: nil
        }
    }
}
