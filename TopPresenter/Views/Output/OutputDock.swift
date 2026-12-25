//
//  OutputDock.swift
//  TopPresenter
//
//  Under the buttons: the look of what comes next, how it is cut into slides,
//  and the players. What is changed here is drawn at once in the slides, and
//  people see it with the next one.
//

import SwiftUI

struct OutputDock: View {
    let page: AppState.SidebarItem
    @Environment(Cues.self) private var cues
    @Environment(PresentationManager.self) private var pm

    /// What it is about: the kind of slides on the page beside it, where a
    /// change is seen at once, and in a service what comes next. By the next
    /// slide everywhere, the page of the Bible had the settings of songs beside
    /// it for as long as a song was next.
    private var key: String {
        page.layoutProfileKey ?? cues.nextCue?.key ?? (pm.liveContent.isLive ? pm.outputProfileKey : "song")
    }

    var body: some View {
        let key = key
        VStack(spacing: 0) {
            LiveStrip(page: page)
            looks(key)
        }
        // The window of the look opens with it.
        .onChange(of: key, initial: true) { _, key in pm.activeProfileKey = key }
    }

    private func looks(_ key: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Players()
                LayerSwitches().padding(.bottom, pm.layers.all.isEmpty ? 0 : 12)
                LookPicker(key: key)
                SlideOptions(key: key)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// One line about the stream, on every page while people watch: everything else
/// about it is on its own page.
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
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.secondary)
                }
                .labelStyle(TightLabelStyle()).font(.system(size: 12)).lineLimit(1)
            }
            .buttonStyle(TileButtonStyle(height: 32))
            .help(String(localized: "To the page of the stream", comment: "Tooltip"))
            .padding(.horizontal, 16).padding(.top, 10)
        }
    }
}

struct DockHeading<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 2) {
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 6)
            HStack(spacing: 2) { trailing() }.labelStyle(.titleOnly).buttonStyle(.quiet).padding(.trailing, -9)
        }
        .frame(height: 28)
    }
}

extension DockHeading where Trailing == EmptyView {
    init(title: String) { self.init(title: title) { EmptyView() } }
}

private struct DockDivider: View {
    var body: some View { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.vertical, 12) }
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

private struct LookPicker: View {
    let key: String
    @Environment(PresentationManager.self) private var pm
    @State private var dialog: ThemeDialog?

    private var heading: String {
        guard pm.usesPerPresenterThemes else { return String(localized: "Look", comment: "Heading — how slides look, for all of them") }
        return switch key {
        case "song": String(localized: "Look for songs", comment: "Heading")
        case "bible": String(localized: "Look for verses", comment: "Heading")
        case "media": String(localized: "Look for media", comment: "Heading")
        default: String(localized: "Look for presentations", comment: "Heading")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DockHeading(title: heading) {
                EditLookButton()
                Menu {
                    Button(String(localized: "Salvează ca temă nouă…", comment: "Themes menu"), systemImage: "plus") { dialog = .save }
                    ThemeLibraryMenu(key: key, dialog: $dialog) {
                        NotificationCenter.default.post(name: .importFiles, object: nil, userInfo: ["kinds": [ImportKind.theme.rawValue]])
                    }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 4), spacing: 10) {
                ForEach(pm.looks(for: key)) { LookCard(theme: $0, key: key, isWorn: $0.id == pm.resolvedThemeID(for: key), dialog: $dialog) }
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
                try? await Task.sleep(for: .milliseconds(350))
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
private struct SlideOptions: View {
    let key: String

    var body: some View {
        switch key {
        case "song":
            DockDivider()
            DockHeading(title: String(localized: "Slides of songs", comment: "Heading — how they are cut and what is on them"))
            SongSlideOptions()
        case "bible":
            DockDivider()
            DockHeading(title: String(localized: "Slides of verses", comment: "Heading — how they are cut and what is on them"))
            VerseSlideOptions()
        case "media":
            DockDivider()
            MediaSlideOptions()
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

/// The sound and the video that are loaded, wherever they were started from.
private struct Players: View {
    @Environment(AudioPlayerManager.self) private var audio
    @Environment(VideoPlayerService.self) private var video
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        if !audio.currentFileName.isEmpty {
            PlayerRow(name: audio.currentFileName, systemImage: "waveform",
                      time: "\(audio.formattedCurrentTime) / \(audio.formattedDuration)",
                      progress: Binding(get: { audio.progress }, set: { audio.seekToProgress($0) }),
                      isPlaying: audio.isPlaying, playPause: audio.togglePlayPause,
                      stopHelp: String(localized: "Stop", comment: "Button"), stop: audio.stop,
                      isMuted: audio.isMuted, mute: audio.toggleMute,
                      volume: Binding(get: { Double(audio.volume) }, set: { audio.setVolume(Float($0)) })) {
                Button(String(localized: "Back 10 seconds", comment: "Player tooltip"), systemImage: "gobackward.10") { audio.skipBackward() }
                Button(String(localized: "Forward 10 seconds", comment: "Player tooltip"), systemImage: "goforward.10") { audio.skipForward() }
                speed
            }
            DockDivider()
        }
        if video.player != nil {
            PlayerRow(name: video.currentFileName, systemImage: "film",
                      time: "\(video.formattedCurrentTime) / \(video.formattedDuration)",
                      progress: Binding(get: { video.progress }, set: { video.seek(to: $0 * video.duration) }),
                      isPlaying: video.isPlaying, playPause: video.togglePlayPause,
                      stopHelp: String(localized: "Stop and clear output", comment: "Video control tooltip"), stop: { pm.clearOutput() },
                      isMuted: video.isMuted, mute: video.toggleMute,
                      volume: Binding(get: { Double(video.volume) }, set: { video.setVolume(Float($0)) })) {
                Button(String(localized: "Start again at the end", comment: "Player tooltip — this video only"), systemImage: "repeat") { video.isLooping.toggle() }
                    .buttonStyle(QuietButtonStyle(isOn: video.isLooping))
                    .help(String(localized: "Start again at the end", comment: "Player tooltip — this video only"))
                    .accessibilityAddTraits(video.isLooping ? .isSelected : [])
            }
            DockDivider()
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

private struct PlayerRow<Extras: View>: View {
    let name: String, systemImage: String, time: String
    @Binding var progress: Double
    let isPlaying: Bool, playPause: () -> Void
    let stopHelp: String, stop: () -> Void
    let isMuted: Bool, mute: () -> Void
    @Binding var volume: Double
    @ViewBuilder let extras: () -> Extras

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: systemImage).foregroundStyle(Palette.secondary)
                Text(name).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Text(time).font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            Slider(value: $progress, in: 0...1).controlSize(.small)
            HStack(spacing: 2) {
                Button(isPlaying ? String(localized: "Pause", comment: "Video control tooltip") : String(localized: "Play", comment: "Video control tooltip"),
                       systemImage: isPlaying ? "pause.fill" : "play.fill", action: playPause)
                    .contentTransition(.symbolEffect(.replace))
                Button(stopHelp, systemImage: "stop.fill", action: stop).help(stopHelp)
                extras()
                Spacer(minLength: 4)
                Button(String(localized: "Mute", comment: "Video control tooltip"),
                       systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", action: mute)
                Slider(value: $volume, in: 0...1).controlSize(.small).frame(width: 84)
                    .accessibilityLabel(String(localized: "Volume", comment: "Accessibility label"))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.quiet)
            .padding(.leading, -9)
        }
    }
}
