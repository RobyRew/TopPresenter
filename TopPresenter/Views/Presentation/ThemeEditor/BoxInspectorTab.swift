//
//  BoxInspectorTab.swift
//  TopPresenter
//
//  Everything about the selected box, in one place: where it is, what it
//  shows, how its text looks, how it arrives. The look and the effects of a
//  box used to be in the tabs of the whole presenter, under the rows they
//  replace.
//

import SwiftUI

struct BoxInspectorTab: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity
    let play: (String) -> Void

    @AppStorage("editorShowsBoxText") private var showsText = true
    @AppStorage("editorShowsBoxTransition") private var showsTransition = false

    var body: some View {
        Section(String(localized: "Poziție și Dimensiune", comment: "Inspector group")) {
            BoxFrameFields(identity: identity)
            HStack { BoxAlignButtons(identity: identity) }
                .labelStyle(.iconOnly)
                .buttonStyle(.smallTile)
                .frame(maxWidth: .infinity)
        }
        if case .media(let id) = identity {
            MediaBoxRows(id: id)
        } else {
            Section(String(localized: "Conținut", comment: "Inspector group")) { BoxContentRows(identity: identity) }
            if identity == .section(.verseContent), pm.activeProfileKey == "bible" { VerseLookSection() }
            text
        }
        FoldingSection(title: String(localized: "Tranziție proprie", comment: "Inspector group"), isExpanded: $showsTransition) {
            BoxTransitionRows(token: boxToken(for: identity), play: play)
        }
    }

    @ViewBuilder private var text: some View {
        FoldingSection(title: identity == .section(.chords) ? String(localized: "Versuri", comment: "Chord box — lyric style") : String(localized: "Text", comment: "Inspector group"),
                       isExpanded: $showsText,
                       hint: String(localized: "What you do not change here follows “All texts”.", comment: "Inspector hint — “All texts” is a row of the list at the left")) {
            TextLookRows(target: .box(identity))
            if pm.ownStyle(of: .box(identity)).isCustomized {
                Button(String(localized: "Urmează tema în toate", comment: "Button — drop every own text setting of a box")) { pm.resetLook(of: .box(identity)) }
            }
        }
        if identity == .section(.chords) {
            Section(String(localized: "Acorduri (litere)", comment: "Chord box — chord letters style")) { TextLookRows(target: .chordLetters) }
        }
    }
}

// MARK: - What a text box shows

private struct BoxContent: Equatable {
    var name = "", source = "auto", format = "", scope = "all", text = "", prefix = "", suffix = ""
}

private struct BoxContentRows: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity

    var body: some View {
        let content = Binding(get: { read() }, set: { write($0) })
        let source = content.wrappedValue.source
        // The chords are drawn from the song and nothing else.
        if identity == .section(.chords) { ScopeRow(scope: content.scope) } else { rows(content, source) }
    }

    @ViewBuilder private func rows(_ content: Binding<BoxContent>, _ source: String) -> some View {
        if !identity.isBuiltIn {
            InspectorRow(String(localized: "Nume", comment: "Rename field")) { TextField("", text: content.name, prompt: Text(boxLabel(for: identity, pm: pm))) }
        }
        InspectorRow(String(localized: "Sursă", comment: "Box source")) {
            Picker("", selection: content.source) {
                // What this box is for, first.
                if identity.isBuiltIn { Text(String(localized: "Implicit (auto)", comment: "Box source option")).tag("auto"); Divider() }
                ForEach(PresentationManager.sourceOptions(for: pm.activeProfileKey, including: source), id: \.raw) { Text($0.label).tag($0.raw) }
            }
        }
        .help(boxSourceDescription(for: identity, pm: pm))
        ClockRows(source: source, raw: content.format)
        if source == "subtitle" || source == "auto" && identity == .section(.subtitle), pm.activeProfileKey == "song" { PartStyleRow(raw: content.format) }
        if source == "static" {
            MultilineField(text: content.text, prompt: String(localized: "Text…", comment: "Static text placeholder"), lines: 2...5)
        } else if !identity.isBuiltIn, source != "auto" {
            InspectorRow(String(localized: "Text before", comment: "Field — words of one's own before what a box shows")) {
                TextField("", text: content.prefix, prompt: Text(String(localized: "ex. „Ref: ”", comment: "Box prefix placeholder")))
            }
            InspectorRow(String(localized: "Text after", comment: "Field — words of one's own after what a box shows")) {
                TextField("", text: content.suffix, prompt: Text(String(localized: "ex. „ (NTR)”", comment: "Box suffix placeholder")))
            }
        }
        ScopeRow(scope: content.scope)
    }

    private func read() -> BoxContent {
        switch identity {
        case .section(let section):
            BoxContent(source: pm.sourceRaw(for: section), format: pm.sourceFormat(for: section),
                       scope: pm.displayScope(for: section), text: pm.staticText(for: section))
        case .custom(let id):
            pm.customTextBox(id: id).map {
                BoxContent(name: $0.name, source: $0.sourceRaw, format: $0.sourceFormatRaw, scope: $0.displayOnRaw,
                           text: $0.text, prefix: $0.prefix, suffix: $0.suffix)
            } ?? BoxContent()
        case .media: BoxContent()
        }
    }

    private func write(_ new: BoxContent) {
        let old = read()
        switch identity {
        case .section(let section):
            if new.source != old.source { pm.setSourceRaw(new.source, for: section) }
            if new.format != old.format { pm.setSourceFormat(new.format, for: section) }
            if new.scope != old.scope { pm.setDisplayScope(new.scope, for: section) }
            if new.text != old.text { pm.setStaticText(new.text, for: section) }
        case .custom(let id):
            guard new != old, var box = pm.customTextBox(id: id) else { return }
            (box.name, box.sourceRaw, box.sourceFormatRaw, box.displayOnRaw) = (new.name, new.source, new.format, new.scope)
            (box.text, box.prefix, box.suffix) = (new.text, new.prefix, new.suffix)
            pm.updateCustomTextBox(box)
        case .media: break
        }
    }
}

/// On which slides a box is there. Not asked when it lies on one slide only.
private struct ScopeRow: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(\.editsOneSlide) private var editsOneSlide
    @Binding var scope: String

    var body: some View {
        if !editsOneSlide { row }
    }

    private var row: some View {
        InspectorRow(String(localized: "Pe slide-urile", comment: "Setting label — on which slides a box shows")) {
            Picker("", selection: $scope) {
                ForEach(PresentationManager.displayScopeOptions(for: pm.activeProfileKey), id: \.raw) { Text($0.label).tag($0.raw) }
            }
        }
        .help(String(localized: "Pe ce slide-uri apare caseta — ex. titlul cântecului doar pe primul, „Amin.” doar pe ultimul", comment: "Tooltip"))
    }
}

/// How the part of a song is written, each way shown on a verse and a chorus.
private struct PartStyleRow: View {
    @Binding var raw: String

    var body: some View {
        // In the words of the app: the songs of a service may be in several languages.
        let language = SongPartWords.current == .app ? "" : EditorSample.songLanguage
        let verse = SongPartName(kind: .verse, number: 2, count: 3, language: language), chorus = SongPartName(kind: .chorus, language: language)
        InspectorRow(String(localized: "Format", comment: "Setting label — of a date or clock")) {
            Picker("", selection: Binding(get: { SongPartName.Style(rawValue: raw) ?? .place }, set: { raw = $0.rawValue })) {
                ForEach(SongPartName.Style.allCases, id: \.self) { Text(verbatim: "\(verse.text($0)) · \(chorus.text($0))").tag($0) }
            }
        }
        .help(SongPartWords.current == .file ? String(localized: "The slides name the parts as the song itself does (Settings ▸ Songs), so this changes nothing.", comment: "Tooltip — how the parts of a song are written")
              : String(localized: "The words follow the language of the song (Settings ▸ Songs).", comment: "Tooltip — how the parts of a song are written"))
        .disabled(SongPartWords.current == .file)
    }
}

/// Dates, clocks and countdowns: how they are written, where, and until when.
/// All of it is in the one string the box keeps for its source.
private struct ClockRows: View {
    let source: String
    @Binding var raw: String

    var body: some View {
        let options = Binding(get: { PresentationManager.ClockOptions(raw: raw) }, set: { raw = $0.raw })
        let isSpan = source == "countdown" || source == "elapsed"
        if isSpan || ["date", "time", "slideTimer"].contains(source) {
            InspectorRow(String(localized: "Format", comment: "Setting label — of a date or clock")) {
                Picker("", selection: options.style) {
                    switch source {
                    case "date":
                        Text(String(localized: "Lung", comment: "Date format")).tag("")
                        Text(String(localized: "Scurt", comment: "Date format")).tag("short")
                        Text(String(localized: "Cu ziua săptămânii", comment: "Date format")).tag("weekday")
                    case "time":
                        Text(String(localized: "Ore : minute", comment: "Time format")).tag("")
                        Text(String(localized: "Cu secunde", comment: "Time format")).tag("hms")
                    default:
                        Text(String(localized: "Auto (m:ss / h:mm:ss)", comment: "Span format")).tag("")
                        Text(String(localized: "Doar minute : secunde", comment: "Span format")).tag("mmss")
                        Text(String(localized: "Doar ore : minute", comment: "Span format")).tag("hm")
                    }
                }
            }
        }
        if source == "date" || source == "time" {
            InspectorRow(String(localized: "Fus orar", comment: "Setting label")) {
                Picker("", selection: options.timeZoneID) {
                    Text(String(localized: "Local", comment: "Time zone — device default")).tag("")
                    Divider()
                    ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
                }
            }
        }
        if isSpan {
            InspectorRow(source == "countdown" ? String(localized: "Până la", comment: "Setting label — countdown target") : String(localized: "De la", comment: "Setting label — elapsed since")) {
                if options.wrappedValue.target == nil {
                    // 0:00 stays on screen until there is a moment to count to.
                    Button(String(localized: "Alege momentul…", comment: "Button — countdown target")) { options.wrappedValue.target = Self.nextFullHour }
                } else {
                    DatePicker("", selection: Binding(get: { options.wrappedValue.target ?? .now }, set: { options.wrappedValue.target = $0 }),
                               displayedComponents: [.date, .hourAndMinute])
                }
            }
        }
    }

    private static var nextFullHour: Date {
        Calendar.current.nextDate(after: .now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? .now
    }
}

// MARK: - A media box

private struct MediaBoxRows: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(\.editsOneSlide) private var editsOneSlide
    let id: UUID

    var body: some View {
        let box = Binding(get: { pm.mediaBox(id: id) ?? .init() }, set: { pm.updateMediaBox($0) })
        Section(String(localized: "Conținut", comment: "Inspector group")) {
            InspectorRow(String(localized: "Nume", comment: "Rename field")) {
                TextField("", text: box.name, prompt: Text(boxLabel(for: .media(id), pm: pm)))
            }
            // Only the look for media has any to draw.
            if !editsOneSlide, pm.activeProfileKey == "media" || box.wrappedValue.isLive {
                InspectorRow(String(localized: "Sursă", comment: "Box source")) {
                    Picker("", selection: box.sourceRaw) {
                        Text(String(localized: "Media în direct", comment: "Media box source")).tag("live")
                        Text(String(localized: "Fișier propriu", comment: "Media box source")).tag("file")
                    }
                }
                .help(String(localized: "„În direct” urmărește modulul Media; „fișier propriu” rămâne fix", comment: "Tooltip"))
            }
            if box.wrappedValue.sourceRaw != "live" {
                InspectorRow(String(localized: "Fișier", comment: "Inspector group")) {
                    // Of a slide it is a copy with a name made of figures.
                    Text(editsOneSlide ? "" : box.wrappedValue.fileName).foregroundStyle(Palette.secondary).lineLimit(1).truncationMode(.middle)
                    Button(String(localized: "Înlocuiește…", comment: "Replace media button")) { replaceFile() }
                }
                if box.wrappedValue.mediaTypeRaw == "video" {
                    InspectorHint(String(localized: "Videoclipurile rulează în buclă, fără sunet, doar pe ecranul de proiecție.", comment: "Inspector hint"))
                }
            }
            ScopeRow(scope: box.displayOnRaw)
            // A box belongs to one presenter's layout, so what is left to
            // choose is whether it stays up between two slides.
            if !editsOneSlide {
                Toggle(isOn: Binding(get: { box.wrappedValue.showOnRaw == "always" }, set: { box.wrappedValue.showOnRaw = $0 ? "always" : pm.activeProfileKey })) {
                    Text(String(localized: "Rămâne și când nu proiectezi nimic", comment: "Setting label — media box"))
                }
            }
        }
        Section(String(localized: "Aspect", comment: "Inspector group")) {
            InspectorRow(String(localized: "Încadrare media", comment: "Setting label")) {
                Picker("", selection: box.contentModeRaw) {
                    Text(String(localized: "Încadrează", comment: "Content mode")).tag("fit")
                    Text(String(localized: "Umple", comment: "Content mode")).tag("fill")
                }
                .pickerStyle(.segmented)
            }
            InspectorSlider(String(localized: "Opacitate", comment: "Text property"), value: box.opacity, in: 0.05...1, step: 0.05, unit: .percent)
            InspectorSlider(String(localized: "Colțuri rotunde", comment: "Setting label"), value: box.cornerRadius, in: 0...80, step: 2)
            InspectorSlider(String(localized: "Margini estompate", comment: "Setting label"), value: box.edgeFeather, in: 0...60, step: 2)
        }
    }

    private func replaceFile() {
        guard let url = VisualFilePanel.choose(), var box = pm.mediaBox(id: id) else { return }
        guard let bookmark = PresentationManager.makeBookmark(for: url) else {
            AppNotices.shared.failed(String(localized: "Fișierul nu poate fi folosit", comment: "Notice"), url.lastPathComponent)
            return
        }
        box.bookmarkData = bookmark
        box.fileName = url.lastPathComponent
        box.mediaTypeRaw = PresentationManager.mediaType(forExtension: url.pathExtension)
        pm.updateMediaBox(box)
    }
}

// MARK: - The effects of a box

private struct BoxTransitionRows: View {
    @Environment(PresentationManager.self) private var pm
    let token: String
    let play: (String) -> Void

    var body: some View {
        let own = Binding(get: { pm.boxTransitionOverride(forToken: token) }, set: { pm.setBoxTransitionOverride($0, forToken: token) })
        Toggle(String(localized: "Personalizează tranziția", comment: "Customize toggle"), isOn: own.isCustomized)
        if own.wrappedValue.isCustomized {
            TransitionEffectRow(title: String(localized: "Intrare", comment: "Transition phase"), raw: own.inRaw, inherited: pm.readChrome(\.transitionInRaw), play: play)
            TransitionEffectRow(title: String(localized: "Între slide-uri", comment: "Transition phase"), raw: own.changeRaw, inherited: pm.readChrome(\.transitionChangeRaw), play: play)
            TransitionEffectRow(title: String(localized: "Ieșire", comment: "Transition phase"), raw: own.outRaw, inherited: pm.readChrome(\.transitionOutRaw), play: play)
            // One after the other: the title first, the words after it.
            InspectorSlider(String(localized: "Întârziere", comment: "Setting label"), value: own.delay, in: 0...3, step: 0.05, unit: .seconds)
            InspectorSlider(String(localized: "Durată", comment: "Setting label"),
                            value: Binding(get: { own.wrappedValue.duration >= 0 ? own.wrappedValue.duration : pm.look().duration(of: .appear) },
                                           set: { own.wrappedValue.duration = $0 }),
                            in: 0...3, step: 0.05, unit: .seconds,
                            reset: own.wrappedValue.duration >= 0 ? { own.wrappedValue.duration = -1 } : nil)
        }
    }
}

// MARK: - Only for a verse

private struct VerseLookSection: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @AppStorage("editorShowsVerseLook") private var isExpanded = false

    var body: some View {
        let marksJesus = pm.textBinding(\.wocStyleEnabled, for: "bible"), jesusColor = pm.textBinding(\.wocColorHex, for: "bible")
        let options = Binding(get: { pm.contentOptions(for: "bible") }, set: { pm.setContentOptions($0, for: "bible") })
        FoldingSection(title: String(localized: "Verset", comment: "Inspector group — verse text"), isExpanded: $isExpanded) {
            Toggle(String(localized: "Evidențiază cuvintele lui Isus", comment: "Setting label"), isOn: marksJesus)
                .help(String(localized: "Pentru Bibliile în care aceste cuvinte sunt marcate.", comment: "Tooltip"))
            if marksJesus.wrappedValue {
                InspectorRow(String(localized: "Culoarea lor", comment: "Setting label — words of Jesus"),
                             reset: jesusColor.wrappedValue == Self.red ? nil : { jesusColor.wrappedValue = Self.red }) {
                    ColorWell("", selection: Binding(get: { Color(hex: jesusColor.wrappedValue) ?? .red }, set: { jesusColor.wrappedValue = $0.toHex() }), supportsOpacity: false)
                }
            }
            several(options)
            interlinear(options)
        }
    }

    private static let red = "C0392B"

    @ViewBuilder private func several(_ options: Binding<PresentationManager.ContentOptions>) -> some View {
        InspectorRow(String(localized: "Mai multe versete", comment: "Setting label")) {
            Picker("", selection: options.multiVerseLayoutRaw) {
                Text(String(localized: "În linie", comment: "Multi-verse layout")).tag("inline")
                Text(String(localized: "Rând nou", comment: "Multi-verse layout")).tag("newLine")
            }
            .pickerStyle(.segmented)
        }
        Toggle(String(localized: "Afișează numărul fiecărui verset", comment: "Setting label"), isOn: options.multiVerseShowNumbers)
        Toggle(String(localized: "Text personalizat la multi-verset", comment: "Setting label"), isOn: options.multiVerseCustomEnabled)
        if options.wrappedValue.multiVerseCustomEnabled {
            MultilineField(text: options.multiVerseCustomText, prompt: "{verses} — {ref}", lines: 2...4)
            InspectorHint(String(localized: "Simboluri: {verses} = versetele, {ref} = referința, {n} = câte versete. Fără {verses}, versetele se adaugă la final.", comment: "Custom template hint"))
        }
    }

    @ViewBuilder private func interlinear(_ options: Binding<PresentationManager.ContentOptions>) -> some View {
        let mode = options.wrappedValue.interlinearModeRaw
        InspectorRow(String(localized: "Interliniar", comment: "Inspector group")) {
            Picker("", selection: options.interlinearModeRaw) {
                Text(String(localized: "Dezactivat", comment: "Interlinear mode")).tag("off")
                Text(String(localized: "Doar sens", comment: "Interlinear mode")).tag("gloss")
                Text(String(localized: "Complet", comment: "Interlinear mode")).tag("full")
            }
        }
        if mode != "off" {
            let runs = EditorSample.slide(for: "bible", pm: pm, next: cues.nextCue, picture: nil).mainRuns
            if !interlinearHasContent(runs, options: options.wrappedValue) {
                Label(String(localized: "Versetul ales nu are cuvinte cu numere Strong sau sensuri.", comment: "Inspector hint"), systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12)).foregroundStyle(Palette.warning)
            }
            Toggle(String(localized: "Afișează pe ecran", comment: "Setting label"), isOn: Bindable(pm).showsInterlinear)
            annotation(String(localized: "Sens", comment: "Annotation row"), options.interlinearShowGloss, options.interlinearGlossColorHex, options.interlinearGlossScale)
            if mode == "full" {
                annotation(String(localized: "Strong", comment: "Annotation row"), options.interlinearShowStrong, options.interlinearStrongColorHex, options.interlinearStrongScale)
                annotation(String(localized: "Morfologie", comment: "Annotation row"), options.interlinearShowMorph, options.interlinearMorphColorHex, options.interlinearMorphScale)
            }
            InspectorSlider(String(localized: "Între coloane", comment: "Setting label"), value: options.interlinearColumnSpacing, in: 2...40, step: 1)
            InspectorSlider(String(localized: "Între rânduri", comment: "Text property"), value: options.interlinearRowSpacing, in: 0...14, step: 1)
        }
    }

    /// A row under the words: there or not, its colour, its size next to theirs.
    @ViewBuilder private func annotation(_ title: String, _ isOn: Binding<Bool>, _ hex: Binding<String>, _ scale: Binding<Double>) -> some View {
        InspectorRow(title, reset: hex.wrappedValue.isEmpty ? nil : { hex.wrappedValue = "" }) {
            if isOn.wrappedValue {
                Slider(value: scale, in: 0.25...1) { Text(title) }
                ColorWell("", selection: Binding(get: { Color(hex: hex.wrappedValue) ?? .gray }, set: { hex.wrappedValue = $0.toHex() }), supportsOpacity: false)
            }
            Toggle(title, isOn: isOn).toggleStyle(.switch)
        }
    }
}
