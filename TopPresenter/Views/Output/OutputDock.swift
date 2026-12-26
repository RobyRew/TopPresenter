//
//  OutputDock.swift
//  TopPresenter
//
//  Under the buttons: the sound that plays, the other screens, the layers, the
//  look of what comes next and how it is cut into slides. Each is a line that
//  says what is set, and opens to change it. One is open at a time: all of them
//  open at once, the column was full of things nobody touches in a service.
//  What is changed here is drawn at once in the slides, and people see it with
//  the next one.
//

import SwiftUI

struct OutputDock: View {
    let page: AppState.SidebarItem

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                LiveStrip(page: page)
                SoundPlayer()
                DockLines(page: page)
            }
            .padding(8)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What is set now and then.
private struct DockLines: View {
    let page: AppState.SidebarItem

    /// Its own page says all of the screens, and has the layers under them.
    /// Beside a camera or the mixer nothing has a look.
    static func hasSome(_ page: AppState.SidebarItem, _ pm: PresentationManager) -> Bool { !page.isStudio || page != .screens && !(pm.screens.all.isEmpty && pm.layers.all.isEmpty) }

    var body: some View {
        if page != .screens {
            ScreensLine()
            LayersLine()
        }
        if !page.isStudio { LookLines(page: page) }
    }
}

/// The same lines where there is no column.
struct DockButton: View {
    let page: AppState.SidebarItem
    @Environment(PresentationManager.self) private var pm
    @State private var isOpen = false
    @AppStorage(DockPart.key) private var part = ""

    var body: some View {
        if DockLines.hasSome(page, pm) {
            let name = page.isStudio ? String(localized: "Screens and layers", comment: "Tooltip — a button that opens their settings") : String(localized: "Screens, layers and look", comment: "Tooltip — a button that opens their settings")
            Button(name, systemImage: "slider.horizontal.3") { isOpen.toggle() }
                .labelStyle(.iconOnly).buttonStyle(QuietButtonStyle(isOn: isOpen)).help(name)
                .modifier(OpensUnderSlides {
                    part = DockPart.screens.rawValue
                    isOpen = true
                })
                .popover(isPresented: $isOpen, arrowEdge: .top) {
                    let lines = VStack(spacing: 0) { DockLines(page: page) }.padding(8)
                    // Measured in a scroll view its height came after the
                    // popover was open, and the last line stood outside.
                    ViewThatFits(in: .vertical) {
                        lines
                        ScrollView { lines }
                    }
                    .frame(width: 340).frame(maxHeight: 560)
                    // It has the keyboard once something in it was clicked, and
                    // the clicker of the one who speaks did nothing.
                    .modifier(OutputKeys(isSearching: false))
                }
        }
    }
}

/// Over the bar: what plays, and what is on the air. Only while something does.
struct RunningLine: View {
    let page: AppState.SidebarItem
    @Environment(PresentationManager.self) private var pm
    @Environment(VideoPlayerService.self) private var video
    @Environment(AudioPlayerManager.self) private var audio
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let hasVideo = pm.liveContent.source == .video && video.player != nil, hasSound = !audio.currentFileName.isEmpty
        let hasStream = page != .stream && (studio.broadcast.isOnAir || studio.broadcast.isRecording)
        if hasVideo || hasSound || hasStream {
            HStack(spacing: 16) {
                if hasVideo { HStack(spacing: 8) { VideoLine(video: video, name: pm.liveContent.reference) }.frame(maxWidth: 420) }
                if hasSound { SoundPlayer(isInLine: true).frame(maxWidth: 360) }
                if hasStream { LiveStrip(page: page).frame(maxWidth: 360).padding(.leading, hasVideo || hasSound ? 0 : -8) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
    }
}

/// Slides that are dragged over it open it: what they are dropped on is inside.
private struct OpensUnderSlides: ViewModifier {
    let open: () -> Void
    @State private var isOver = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: DraggedContent.self) { _, _ in false } isTargeted: { isOver = $0 }
            .task(id: isOver) {
                guard isOver else { return }
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { open() }
            }
    }
}

/// What the look and the slides are about: the kind of slides on the page beside
/// them, where a change is seen at once, and in a service what comes next. By
/// the next slide everywhere, the page of the Bible had the settings of songs
/// beside it for as long as a song was next.
struct LookKey {
    let page: AppState.SidebarItem

    func of(_ cues: Cues, _ pm: PresentationManager) -> String {
        page.layoutProfileKey ?? cues.nextCue?.key ?? (pm.liveContent.isLive ? pm.outputProfileKey : "song")
    }
}

/// The window of the look opens with what is worked on, with the column closed
/// too.
struct LookFollowsPage: View {
    let page: AppState.SidebarItem
    @Environment(Cues.self) private var cues
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Color.clear.onChange(of: LookKey(page: page).of(cues, pm), initial: true) { _, key in pm.activeProfileKey = key }
    }
}

// MARK: - A line that opens

private enum DockPart: String {
    case sound, screens, layers, look, slides
    static let key = "openDockPart"
}

private struct DockLine<Value: View, Content: View>: View {
    let part: DockPart
    let title: String
    @ViewBuilder let value: Value
    @ViewBuilder let content: () -> Content
    @AppStorage(DockPart.key) private var open = ""

    var body: some View {
        let isOpen = open == part.rawValue
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Motion.quick) { open = isOpen ? "" : part.rawValue } } label: {
                HStack(spacing: 8) {
                    Text(title).font(.system(size: 13, weight: isOpen ? .semibold : .medium))
                    Spacer(minLength: 12)
                    if !isOpen { value.font(.system(size: 13)).foregroundStyle(Palette.secondary).truncationMode(.tail) }
                    DockChevron(isOpen: isOpen)
                }
            }
            .buttonStyle(DockLineStyle())
            .accessibilityValue(isOpen ? String(localized: "Open", comment: "State — a part of the column that is unfolded") : "")
            if isOpen { content().padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 14).transition(.opacity) }
        }
    }
}

struct DockChevron: View {
    var isOpen = false
    var body: some View {
        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.secondary).rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 10)
    }
}

/// A ground only under the pointer: closed, the lines are no more than words.
private struct DockLineStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(.primary.opacity(configuration.isPressed ? 0.12 : isHovered ? 0.06 : 0), in: .rect(cornerRadius: Corner.control, style: .continuous))
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

// MARK: - The stream

/// One line about the stream, while people watch: everything else about it is on
/// its own page.
private struct LiveStrip: View {
    let page: AppState.SidebarItem
    @Environment(StreamStudio.self) private var studio
    @Environment(AppState.self) private var appState

    var body: some View {
        let broadcast = studio.broadcast
        if page != .stream, broadcast.isOnAir || broadcast.isRecording {
            let isBad = broadcast.isOnAir && broadcast.destinations.contains { ![.off, .connecting, .live].contains(broadcast.state($0.id)) }
            Button { appState.selectedSidebarItem = .stream } label: {
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Circle().fill(Palette.live).frame(width: 7, height: 7)
                        Text(broadcast.isOnAir ? String(localized: "On air", comment: "State of the stream") : String(localized: "Recording", comment: "State")).fontWeight(.semibold).foregroundStyle(Palette.live)
                        if let since = broadcast.since { Text(since, style: .timer).monospacedDigit() }
                    }
                    if isBad { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.warning).help(String(localized: "A destination is not connected", comment: "Tooltip — of the stream")) }
                    LevelMeter(of: nil, height: 5)
                    if let viewers = studio.audience.viewers { Label(viewers.formatted(), systemImage: "eye").monospacedDigit() }
                    if studio.chat.unread > 0 { Label(studio.chat.unread.formatted(), systemImage: "bubble.left").monospacedDigit() }
                    DockChevron()
                }
                .labelStyle(TightLabelStyle()).font(.system(size: 13))
            }
            .buttonStyle(DockLineStyle())
            .help(String(localized: "To the page of the stream", comment: "Tooltip"))
        }
    }
}

// MARK: - The other screens, the layers

private struct ScreensLine: View {
    @Environment(PresentationManager.self) private var pm
    @AppStorage(DockPart.key) private var open = ""

    var body: some View {
        let screens = pm.screens
        if !screens.all.isEmpty {
            DockLine(part: .screens, title: AppState.SidebarItem.screens.localizedName) {
                // Which of them is missing says its tile.
                if screens.all.contains(where: screens.isMissing) {
                    Label(String(localized: "Not connected", comment: "The display of a screen is unplugged"), systemImage: "cable.connector.slash").labelStyle(TightLabelStyle()).foregroundStyle(Palette.warning)
                } else {
                    let others = screens.all.compactMap(state)
                    Text((others.isEmpty ? screens.all.map(\.name) : others).formatted(.list(type: .and, width: .narrow)))
                        .foregroundStyle(others.isEmpty ? AnyShapeStyle(Palette.secondary) : AnyShapeStyle(.primary))
                }
            } content: { ScreenTiles() }
                .modifier(OpensUnderSlides { withAnimation(Motion.quick) { open = DockPart.screens.rawValue } })
        }
    }

    /// Of one that does not do as the Room does. Its tile says so, but the line
    /// is closed as soon as another is opened, and the screen stayed black.
    private func state(_ screen: OutputScreen) -> String? {
        let screens = pm.screens
        let state = screens.black.contains(screen.id) ? String(localized: "Black", comment: "Control button")
            : screens.withoutWords.contains(screen.id) ? String(localized: "Text is hidden", comment: "Output state")
            : !screens.isLinked(screen.id) ? String(localized: "On its own", comment: "A screen that does not follow the service") : nil
        return state.map { "\(screen.name): \($0)" }
    }
}

private struct LayersLine: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let layers = pm.layers
        if !layers.all.isEmpty {
            DockLine(part: .layers, title: String(localized: "Layers", comment: "Heading — what lies over the slides")) {
                let on = layers.layers(on: Layers.room)
                Text(on.isEmpty ? String(localized: "Off", comment: "No layer is switched on") : on.reversed().map(\.name).formatted(.list(type: .and, width: .narrow)))
            } content: { LayerSwitches() }
        }
    }
}

// MARK: - Looks

/// Here, in the toolbar and in the menu: straight to its window. As a message
/// it was only heard by a main window in front, and with the song editor there
/// nothing happened.
struct EditLookButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(String(localized: "Edit look…", comment: "Button"), systemImage: "paintbrush.pointed") { openWindow(id: WindowIdentifiers.lookEditor) }
            .help(String(localized: "Casetele, textul, fundalul și tranzițiile", comment: "Tooltip"))
    }
}

private struct LookLines: View {
    let page: AppState.SidebarItem
    @Environment(Cues.self) private var cues
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let key = LookKey(page: page).of(cues, pm)
        DockLine(part: .look, title: heading(key)) {
            Text(pm.resolvedThemeID(for: key).flatMap(pm.theme)?.name ?? String(localized: "Own", comment: "A look that has no name"))
        } content: { LookPicker(key: key) }
        SlidesLine(key: key)
    }

    private func heading(_ key: String) -> String {
        guard pm.usesPerPresenterThemes else { return String(localized: "Look", comment: "Heading — how slides look, for all of them") }
        return switch key {
        case "song": String(localized: "Look for songs", comment: "Heading")
        case "bible": String(localized: "Look for verses", comment: "Heading")
        case "media": String(localized: "Look for media", comment: "Heading")
        default: String(localized: "Look for presentations", comment: "Heading")
        }
    }
}

private struct LookPicker: View {
    let key: String
    @Environment(PresentationManager.self) private var pm
    @State private var dialog: ThemeDialog?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4), spacing: 10) {
                ForEach(pm.looks(for: key)) { LookCard(theme: $0, key: key, isWorn: $0.id == pm.resolvedThemeID(for: key), dialog: $dialog) }
            }
            HStack(spacing: 4) {
                EditLookButton().labelStyle(.titleOnly).buttonStyle(.smallTile)
                Spacer(minLength: 0)
                Menu {
                    Button(String(localized: "Salvează ca temă nouă…", comment: "Themes menu"), systemImage: "plus") { dialog = .save }
                    ThemeLibraryMenu(key: key, dialog: $dialog) {
                        NotificationCenter.default.post(name: .importFiles, object: nil, userInfo: ["kinds": [ImportKind.theme.rawValue]])
                    }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
                    .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
            }
        }
        .themeDialogs($dialog, for: key)
    }
}

/// "Aa" in the letters of a look, on its background.
struct LookCard: View {
    @Environment(PresentationManager.self) private var pm
    let theme: PresentationManager.Theme
    let key: String
    let isWorn: Bool
    @Binding var dialog: ThemeDialog?
    @State private var picture: NSImage?
    @State private var resting: Task<Void, Never>?

    var body: some View {
        let layout = theme.payload.profiles[key]
        Button { resting?.cancel(); pm.wear(theme, for: key) } label: {
            VStack(spacing: 5) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { background }
                    .overlay {
                        let text = layout?.text ?? theme.payload.text
                        Text(verbatim: "Aa").font(.custom(text.fontName, size: 17).weight(.bold)).foregroundStyle(text.textColor)
                    }
                    .clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Palette.hairline) }
                    .overlay {
                        if isWorn { RoundedRectangle(cornerRadius: Corner.small + 3, style: .continuous).strokeBorder(Color.primary, lineWidth: 2).padding(-3) }
                    }
                Text(theme.name).font(.system(size: 11, weight: isWorn ? .semibold : .regular))
                    .foregroundStyle(isWorn ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.secondary)).lineLimit(1)
            }
            .opacity(layout == nil && !pm.isBuiltIn(theme.id) ? 0.45 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(layout == nil && !pm.isBuiltIn(theme.id)
              ? String(localized: "Nu are niciun aspect pentru \(PresentationManager.contentKeyLabel(key)).", comment: "Notice — presenter name") : theme.name)
        .accessibilityAddTraits(isWorn ? .isSelected : [])
        .contextMenu { ThemeActionsMenu(theme: theme, key: key, dialog: $dialog) }
        // The slides try on the look the pointer rests on. The output does not.
        .onHover { isPointed in
            resting?.cancel()
            guard isPointed else { return pm.endThemeHoverPreview() }
            resting = Task {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                pm.prepareTheme(id: theme.id, for: key)
                try? await Task.sleep(for: .milliseconds(250))
                if !Task.isCancelled { pm.beginThemeHoverPreview(id: theme.id, for: key) }
            }
        }
        .onDisappear { resting?.cancel(); pm.endThemeHoverPreview() }
        .motion(Motion.quick, value: isWorn)
        .task(id: shown.useImage ? shown.imageBookmark : nil) {
            picture = await MediaThumbnailer.thumbnail(forBookmark: shown.useImage ? shown.imageBookmark : nil, mediaType: shown.mediaTypeRaw)
        }
    }

    /// The presenter's own background when it has one, as on the output.
    private var shown: PresentationManager.BackgroundConfig {
        if let own = theme.payload.profiles[key]?.background, own.enabled { own } else { theme.payload.background }
    }

    @ViewBuilder private var background: some View {
        Color.black
        if shown.showColor { BackgroundColors(colors: shown.colors) }
        if let picture { Image(nsImage: picture).resizable().scaledToFill().opacity(shown.opacity) }
        if shown.useImage, shown.mediaTypeRaw != "image" {
            Image(systemName: shown.mediaTypeRaw == "video" ? "play.fill" : "photo.stack")
                .font(.system(size: 8)).foregroundStyle(.white).shadow(radius: 2).padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }
}

// MARK: - Slides

/// How what comes next is cut into slides, and what is drawn with it.
private struct SlidesLine: View {
    let key: String
    @Environment(PresentationManager.self) private var pm
    @AppStorage("song_maxLinesPerSlide") private var lines = 6
    @AppStorage(VerseCut.blockKey) private var verses = 1

    var body: some View {
        switch key {
        case "song":
            DockLine(part: .slides, title: String(localized: "Slides of songs", comment: "Heading — how they are cut and what is on them")) {
                Text(lines == 0 ? String(localized: "Nelimitat", comment: "Setting value") : String(localized: "\(lines) lines", comment: "How many lines of a song a slide has"))
            } content: { VStack(spacing: 0) { SongSlideOptions() } }
        case "bible":
            DockLine(part: .slides, title: String(localized: "Slides of verses", comment: "Heading — how they are cut and what is on them")) {
                Text(verses == 0 ? String(localized: "As many as fit", comment: "Setting value — verses on a slide") : String(localized: "\(verses) verses", comment: "Verse count"))
            } content: { VStack(alignment: .leading, spacing: 0) { VerseSlideOptions() } }
        case "media":
            DockLine(part: .slides, title: String(localized: "Pictures and videos", comment: "Heading — how they fill the screen")) {
                Text(pm.liveMediaFillRaw == "fill" ? String(localized: "Fill the screen", comment: "Setting value") : String(localized: "Whole picture", comment: "Setting value"))
            } content: { VStack(spacing: 0) { MediaSlideOptions() } }
        default: EmptyView()
        }
    }
}

/// How a song is cut into slides: here, and in Settings.
struct SongSlideOptions: View {
    @AppStorage("song_maxLinesPerSlide") private var maxLines = 6
    @AppStorage("song_bilingual") private var isBilingual = false
    @AppStorage("song_repeatBracket") private var bracket = "none"
    @AppStorage("song_repeatCount") private var count = "times"

    var body: some View {
        SettingRow(title: String(localized: "Second language", comment: "Setting — the translation of a line under it")) {
            Toggle(String(localized: "Second language", comment: "Setting — the translation of a line under it"), isOn: $isBilingual)
                .toggleStyle(.switch).controlSize(.small)
        }
        SettingRow(title: String(localized: "Lines on a slide", comment: "Setting"),
                   help: String(localized: "Câte rânduri de versuri intră pe un slide înainte ca strofa să fie tăiată în două.", comment: "Setting hint — lines per slide")) {
            HStack(spacing: 6) {
                Text(maxLines == 0 ? String(localized: "Nelimitat", comment: "Setting value") : "\(maxLines)").font(.system(size: 13).monospacedDigit())
                Stepper(String(localized: "Lines on a slide", comment: "Setting"), value: $maxLines, in: 0...20)
            }
        }
        SettingRow(title: String(localized: "Repeats", comment: "Setting — how lines sung again are marked")) {
            Menu {
                Picker(String(localized: "Paranteze de repetare", comment: "Setting label"), selection: $bracket) {
                    Text(String(localized: "No signs", comment: "Repeat style")).tag("none")
                    Text(verbatim: "/: … :/").tag("slash")
                    Text(verbatim: "‖: … :‖").tag("bar")
                    Text(verbatim: "|: … :|").tag("pipe")
                }
                Picker(String(localized: "Număr de repetări", comment: "Setting label"), selection: $count) {
                    Text(String(localized: "No number", comment: "Repeat count")).tag("none")
                    Text(verbatim: "(×2)").tag("times")
                    Text(verbatim: "bis").tag("bister")
                }
            } label: { MenuLabel(repeats) }
                .pickerStyle(.inline).menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
        }
    }

    /// "/: … :/ (×2)", as a line that is sung again will stand on the slide.
    private var repeats: String {
        let line = switch bracket { case "slash": "/: … :/"; case "bar": "‖: … :‖"; case "pipe": "|: … :|"; default: "" }
        let times = switch count { case "times": "(×2)"; case "bister": "bis"; default: "" }
        let signs = [line, times].filter { !$0.isEmpty }.joined(separator: " ")
        return signs.isEmpty ? String(localized: "Not marked", comment: "Setting value — lines that are sung again") : signs
    }
}

struct VerseSlideOptions: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @AppStorage(VerseCut.blockKey) private var block = 1

    var body: some View {
        let textSize = pm.mainTextSize(in: "bible")
        let marksJesus = pm.textBinding(\.wocStyleEnabled, for: "bible"), jesusColor = pm.textBinding(\.wocColorHex, for: "bible")
        SettingRow(title: String(localized: "Verses on a slide", comment: "Setting")) {
            Picker(String(localized: "Verses on a slide", comment: "Setting"), selection: $block) {
                ForEach([1, 2, 3, 4, 5, 6], id: \.self) { Text(verbatim: "\($0)").tag($0) }
                Divider()
                Text(String(localized: "As many as fit", comment: "Setting value — verses on a slide")).tag(0)
            }
            .inkMenu()
        }
        if block == 0, cues.holdsOneVerse(cues.next ?? cues.live) {
            Text(String(localized: "At this size one verse fits.", comment: "Under the setting how many verses go on a slide")).font(.system(size: 11)).foregroundStyle(Palette.secondary)
        }
        SettingRow(title: String(localized: "Mărime text", comment: "Setting label")) {
            HStack(spacing: 6) {
                Slider(value: textSize, in: PresentationDefaults.minFontSize...PresentationDefaults.maxFontSize).controlSize(.small).frame(width: 130)
                Text(verbatim: "\(Int(textSize.wrappedValue))").font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary).frame(width: 26, alignment: .trailing)
            }
        }
        SettingRow(title: String(localized: "Cuvintele lui Isus în roșu", comment: "Setting label")) {
            HStack(spacing: 8) {
                if marksJesus.wrappedValue {
                    ColorWell(String(localized: "Culoare", comment: "Label"),
                                selection: Binding(get: { Color(hex: jesusColor.wrappedValue) ?? .red }, set: { jesusColor.wrappedValue = $0.toHex() }), supportsOpacity: false)
                }
                Toggle(String(localized: "Cuvintele lui Isus în roșu", comment: "Setting label"), isOn: marksJesus).toggleStyle(.switch).controlSize(.small)
            }
            .labelsHidden()
        }
        if pm.contentOptions(for: "bible").interlinearModeRaw != "off" {
            SettingRow(title: String(localized: "Afișează interliniar (grilă)", comment: "Setting label")) {
                Toggle(String(localized: "Afișează interliniar (grilă)", comment: "Setting label"), isOn: Bindable(pm).showsInterlinear).toggleStyle(.switch).controlSize(.small)
            }
        }
    }
}

struct MediaSlideOptions: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(VideoPlayerService.self) private var video

    var body: some View {
        @Bindable var pm = pm
        SettingRow(title: String(localized: "Fit", comment: "Setting — how a picture fills the screen")) {
            Picker(String(localized: "Fit", comment: "Setting — how a picture fills the screen"), selection: $pm.liveMediaFillRaw) {
                Text(String(localized: "Whole picture", comment: "Setting value")).tag("fit")
                Text(String(localized: "Fill the screen", comment: "Setting value")).tag("fill")
            }
            .inkMenu()
        }
        .disabled(pm.canAddLiveMediaBox(in: "media"))
        SettingRow(title: String(localized: "At the end of a video", comment: "Setting")) {
            Picker(String(localized: "At the end of a video", comment: "Setting"),
                   selection: Binding(get: { pm.videoLoopsByDefault }, set: { pm.videoLoopsByDefault = $0; video.isLooping = $0 })) {
                Text(String(localized: "Start again", comment: "Setting value — a video that has ended")).tag(true)
                Text(String(localized: "Keep the last picture", comment: "Setting value — a video that has ended")).tag(false)
            }
            .inkMenu()
        }
    }
}

// MARK: - What is playing

/// The sound that is loaded, wherever it was started from. A video has its
/// controls under its picture: it stops when it leaves the screen.
private struct SoundPlayer: View {
    /// Its controls open over it, not under it.
    var isInLine = false
    @Environment(AudioPlayerManager.self) private var audio
    @AppStorage(DockPart.key) private var open = ""
    @State private var showsControls = false

    var body: some View {
        if !audio.currentFileName.isEmpty {
            let isOpen = isInLine ? showsControls : open == DockPart.sound.rawValue
            HStack(spacing: 0) {
                Button(audio.isPlaying ? String(localized: "Pause", comment: "Video control tooltip") : String(localized: "Play", comment: "Video control tooltip"),
                       systemImage: audio.isPlaying ? "pause.fill" : "play.fill", action: audio.togglePlayPause)
                    .labelStyle(.iconOnly).buttonStyle(.quiet).contentTransition(.symbolEffect(.replace))
                Button {
                    if isInLine { showsControls.toggle() } else { withAnimation(Motion.quick) { open = isOpen ? "" : DockPart.sound.rawValue } }
                } label: {
                    HStack(spacing: 8) {
                        Text(audio.currentFileName).font(.system(size: 13, weight: .medium)).truncationMode(.middle)
                        Spacer(minLength: 8)
                        Text(verbatim: "\(audio.formattedCurrentTime) / \(audio.formattedDuration)").font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary).fixedSize()
                        DockChevron(isOpen: isOpen)
                    }
                }
                .buttonStyle(DockLineStyle())
                .popover(isPresented: $showsControls, arrowEdge: .top) { controls.padding(14).frame(width: 320).modifier(OutputKeys(isSearching: false)) }
            }
            if isOpen, !isInLine { controls.padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 14).transition(.opacity) }
        }
    }

    private var controls: some View {
        VStack(spacing: 6) {
            Slider(value: Binding(get: { audio.progress }, set: { audio.seekToProgress($0) }), in: 0...1).controlSize(.small)
            HStack(spacing: 2) {
                Button(String(localized: "Stop", comment: "Button"), systemImage: "stop.fill", action: audio.stop).help(String(localized: "Stop", comment: "Button"))
                Button(String(localized: "Back 10 seconds", comment: "Player tooltip"), systemImage: "gobackward.10") { audio.skipBackward() }
                Button(String(localized: "Forward 10 seconds", comment: "Player tooltip"), systemImage: "goforward.10") { audio.skipForward() }
                speed
                Spacer(minLength: 4)
                VolumeControls(isMuted: audio.isMuted, mute: audio.toggleMute, volume: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) }))
            }
            .labelStyle(.iconOnly).buttonStyle(.quiet).padding(.leading, -9)
        }
    }

    private var speed: some View {
        Menu {
            Picker(String(localized: "Speed", comment: "Player menu"),
                   selection: Binding(get: { audio.playbackSpeed }, set: { audio.setPlaybackSpeed($0) })) {
                ForEach([0.5, 0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { Text(verbatim: "\($0.formatted())×").tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Text(verbatim: "\(audio.playbackSpeed.formatted())×").monospacedDigit()
        }
        .menuStyle(.button).menuIndicator(.hidden).fixedSize()
        .help(String(localized: "Speed", comment: "Player menu"))
    }
}
