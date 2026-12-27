//
//  OutputColumn.swift
//  TopPresenter
//
//  The right side of the pages, and the same on all of them: what people see,
//  what comes next, and the few buttons that change what they see. Nothing of
//  it moves, whatever is open beside it: the hand finds Black without looking.
//  What is set now and then is under it, in lines that open. Without the column
//  the same is at the foot of the page: `OutputBar`.
//

import SwiftUI

struct OutputColumn: View {
    /// The page beside it: its presenter's look is in the dock while nothing is
    /// next.
    let page: AppState.SidebarItem
    let width: CGFloat
    /// The window is low: everything a little smaller, in the same order.
    let isLow: Bool
    @Environment(PresentationManager.self) private var pm

    private var inside: CGFloat { width - 32 }

    /// As wide as the column, with the sides of the screen people look at; a
    /// screen that is nearly square is narrower instead of pushing down the
    /// buttons.
    private var picture: CGSize {
        let aspect = pm.displays.picture.aspectRatio, height = min(inside / aspect, isLow ? 191 : 216).rounded()
        return CGSize(width: min((height * aspect).rounded(), inside), height: height)
    }

    var body: some View {
        let picture = picture
        VStack(alignment: .leading, spacing: 0) {
            OutputHeader().frame(height: 28)
            LivePlace { LivePicture() }
                .frame(width: picture.width, height: picture.height)
                .frame(maxWidth: .infinity)
                .padding(.top, isLow ? 6 : 8)
            LiveLine().frame(height: 28).padding(.top, isLow ? 6 : 8)
            NextSlide(isLow: isLow).frame(height: isLow ? 70 : 104).padding(.top, isLow ? 8 : 12)
            // Room for the ring of the next slide: it lay on the buttons.
            ShowButtons().padding(.top, isLow ? 6 : 20)
            HoldButtons(height: isLow ? 36 : 44).padding(.top, isLow ? 6 : 8)
            Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, -16).padding(.top, isLow ? 8 : 16)
            OutputDock(page: page).padding(.horizontal, -16)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.panel)
    }
}

// MARK: - What the output is doing

/// Every state has its own words. "On screen" never stands there while no
/// display takes the picture.
enum OutputState: Equatable {
    case nothing, live, black, frozen, wordsHidden, putAway, noScreen

    init(_ pm: PresentationManager) {
        // First: with black taken off the screen "Black is on" stood there, and
        // nothing to bring it back.
        self = if pm.isPutAway { .putAway }
        else if pm.isBlackScreen { .black }
        else if pm.isFrozen { .frozen }
        else if pm.liveContent.isLive { pm.hasScreen ? .live : .noScreen }
        else if pm.hidden != nil { .wordsHidden }
        else { .nothing }
    }
}

private struct OutputHeader: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let state = OutputState(pm)
        HStack(spacing: 8) {
            OutputStateMark(state: state).transition(.opacity)
            if state == .putAway {
                ShowAgainButton().labelStyle(.titleOnly).buttonStyle(.smallTile)
            }
            Spacer(minLength: 8)
            RoomMenu()
        }
        .motion(Motion.quick, value: state)
    }
}

/// Back onto the screen it was taken off.
struct ShowAgainButton: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(String(localized: "Show again", comment: "Button — the output was taken off its screen"), systemImage: "rectangle.on.rectangle") {
            guard !pm.showAgain() else { return }
            // Where to is asked in a main window: from the menu bar of macOS it
            // may not be in sight, or be closed.
            NSApp.activate()
            if let window = MainWindows.front { window.makeKeyAndOrderFront(nil) } else { openWindow(id: WindowIdentifiers.main) }
        }
    }
}

struct OutputStateMark: View {
    let state: OutputState

    var body: some View {
        switch state {
        case .nothing: Text(String(localized: "Nothing on screen", comment: "Output state")).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary)
        case .live: StateMark(text: String(localized: "On screen", comment: "A slide is on the output now"), fill: Palette.liveFill)
        case .black: StateMark(text: String(localized: "Black is on", comment: "Output state"), systemImage: "moon.fill", fill: Palette.ink, words: Palette.onInk)
        case .frozen: StateMark(text: String(localized: "Frozen", comment: "Output state"), systemImage: "snowflake", fill: Palette.heldFill)
        case .wordsHidden: StateMark(text: String(localized: "Text is hidden", comment: "Output state"), systemImage: "eye.slash.fill", fill: Palette.ink, words: Palette.onInk)
        case .putAway: StateMark(text: String(localized: "Off the screen", comment: "Output state — the output window was hidden"), systemImage: "rectangle.slash", fill: Palette.warningFill, words: Palette.onWarning)
        case .noScreen: StateMark(text: String(localized: "Not connected", comment: "Output state — there is no screen for it"), systemImage: "cable.connector.slash", fill: Palette.warningFill, words: Palette.onWarning)
        }
    }
}

/// The screen people look at, which display it is, and what can be done with it.
struct RoomMenu: View {
    /// Dots beside its name, on the page of the screens; its sign alone, where
    /// there is no room for the word.
    enum Look { case words, sign, dots }
    var label = Look.words
    @Environment(PresentationManager.self) private var pm
    @Environment(\.openSettings) private var openSettings
    @State private var showsSetup = false

    var body: some View {
        @Bindable var pm = pm
        let display = pm.displays.target
        Menu {
            Section(pm.position == .window ? pm.position.name : pm.displays.hasNone ? String(localized: "No second screen", comment: "Room menu — heading")
                                        : "\(display.name) · \(Int(display.resolution.width)) × \(Int(display.resolution.height))") {
                Picker(String(localized: "Screen", comment: "Room menu"), selection: $pm.chosenDisplay) { DisplayChoices() }
                    .pickerStyle(.inline).labelsHidden()
            }
            Picker(String(localized: "Position", comment: "Where the slides lie: over other windows, behind them, in a window"), selection: $pm.position) { PositionChoices() }
                .pickerStyle(.menu)
            Divider()
            if pm.isAway {
                ShowAgainButton()
            } else {
                Button(String(localized: "Take off the screen", comment: "Room menu — hides the output window"), systemImage: "rectangle.slash") { pm.hideOutputNow() }
            }
            // Kept in a window it has one.
            if pm.position == .window {
                Toggle(String(localized: "Stay on top", comment: "Button, menu — a small window over other programs"),
                       isOn: Binding(get: { pm.screens.staysOnTop(Layers.room) }, set: { pm.screens.setStaysOnTop(Layers.room, $0) }))
                    .disabled(pm.isAway)
            } else {
                Toggle(String(localized: "In a window of its own", comment: "Tooltip, menu — a picture, small over other programs"),
                       isOn: Binding(get: { pm.screens.isInWindow(Layers.room) }, set: { pm.screens.setInWindow(Layers.room, $0) }))
            }
            Button(String(localized: "Look for screens again", comment: "Room menu"), systemImage: "arrow.clockwise") { pm.displaysChanged() }
            Button(String(localized: "Screen setup…", comment: "Room menu"), systemImage: "slider.horizontal.3") { showsSetup = true }
        } label: {
            HStack(spacing: 6) {
                if label == .dots { Image(systemName: "ellipsis") } else {
                    Image(systemName: "display")
                    if label == .words { Text(String(localized: "Room", comment: "The main screen, that people look at")) }
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.secondary)
                }
            }
        }
        .menuStyle(.button)
        .buttonStyle(.quiet)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.trailing, -9)
        .accessibilityLabel(String(localized: "Room", comment: "The main screen, that people look at"))
        .help(label == .sign ? String(localized: "Room", comment: "The main screen, that people look at") : String(localized: "The screen people look at", comment: "Tooltip"))
        .popover(isPresented: $showsSetup, arrowEdge: .bottom) { ScreenSetup() }
    }
}

// MARK: - The large picture

/// Alone: the whole column would be drawn anew with every slide.
struct LivePlace<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(Cues.self) private var cues
    var body: some View { PlaceButton(source: cues.live, content: content) }
}

struct LivePicture: View {
    /// In the bar and in the menu bar of macOS.
    var isSmall = false
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let state = OutputState(pm), look = pm.outputLook, live = pm.liveContent
        let corner = isSmall ? Corner.small : Corner.slide, shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            Color.black
            if pm.isBlackScreen {
                Image(systemName: "moon.fill").font(.system(size: isSmall ? 14 : 26)).foregroundStyle(.white.opacity(0.28))
            } else if live.isLive || look.backgroundStays {
                SlidePicture(key: look.key, slide: live.isLive ? live.slide : nil, look: look, layers: pm.layers.layers(on: Layers.room))
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(Palette.hairline) }
        .overlay {
            // Red round it: people see it. Without a screen the words above say
            // what is wrong.
            switch state {
            case .live: SlideRing(state: .live, corner: corner)
            case .frozen: shape.inset(by: isSmall ? -2 : -4).strokeBorder(Palette.held, lineWidth: isSmall ? 2 : 3)
            case .nothing, .black, .wordsHidden, .noScreen, .putAway: EmptyView()
            }
        }
        .overlay(alignment: .bottomTrailing) { if pm.isResolvingSlide { ProgressView().controlSize(.small).padding(8) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(live.isLive && !pm.isBlackScreen ? "\(live.reference) \(live.mainText)" : String(localized: "Nothing on screen", comment: "Output state"))
    }
}

/// What it is: the part, its place, the song. The next slide says the same in
/// the same order. Of a video, its player.
private struct LiveLine: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(VideoPlayerService.self) private var video
    @Environment(Cues.self) private var cues

    var body: some View {
        HStack(spacing: 8) {
            if pm.liveContent.source == .video, video.player != nil {
                VideoLine(video: video, name: pm.liveContent.reference, isOutOfDate: pm.isOutOfDate && !pm.isFrozen)
            } else if pm.liveContent.isLive {
                let slide = pm.liveContent.slide, cue = cues.live.flatMap(cues.cue)
                let (title, origin) = pm.liveNames(cue)
                Text(title).font(.system(size: 15, weight: .bold)).layoutPriority(2)
                PlaceOfSlide(tint: cue?.tint, position: cue?.position ?? Cue.position(slide.slideIndex, of: slide.slideCount)).layoutPriority(1)
                // What has to be done about it is in place of what it is of, as
                // in the bar: on a line of its own under the next slide, it
                // seemed to be about that one, and lay on the button Show.
                if pm.isOutOfDate, !pm.isFrozen {
                    Spacer(minLength: 0)
                    UpdateButton().layoutPriority(3)
                } else if origin != title {
                    Text(origin).font(.system(size: 13, weight: .medium))
                }
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The words or the look of the live slide were changed, and people see the old
/// ones.
struct UpdateButton: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Button(String(localized: "Update the screen", comment: "Button — the output takes over the changes now"), action: pm.updateScreen)
            .buttonStyle(TileButtonStyle(height: 22, hugs: true))
            .help(String(localized: "Changed since it was shown", comment: "The look or the words of the slide on the output were changed"))
            .accessibilityHint(String(localized: "Changed since it was shown", comment: "The look or the words of the slide on the output were changed"))
    }
}

extension PresentationManager {
    /// What the slide on the output is called, and what it is of.
    func liveNames(_ cue: Cue?) -> (title: String, origin: String) {
        let slide = liveContent.slide
        return switch liveContent.contentType {
        // As its card is called. What the slide says of itself can be "1/3".
        case .song: (cue?.title ?? (slide.subtitle.isEmpty ? slide.reference : slide.subtitle), slide.reference)
        case .bible: (BibleBookLocalization.localizedReference(slide.reference), slide.translationName)
        default: (slide.reference.isEmpty ? cue?.title ?? "" : slide.reference, "")
        }
    }
}

/// "2 of 7", behind the colour of its part.
struct PlaceOfSlide: View {
    let tint: Color?
    let position: String

    var body: some View {
        if tint != nil || !position.isEmpty {
            HStack(spacing: 5) {
                if let tint { RoundedRectangle(cornerRadius: 2).fill(tint).frame(width: 4, height: 12) }
                if !position.isEmpty { Text(position).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary) }
            }
            .fixedSize()
        }
    }
}

/// Alone: the time changes ten times a second.
struct VideoLine: View {
    let video: VideoPlayerService
    let name: String
    /// The button that takes over the changes is in place of the slider.
    var isOutOfDate = false
    @State private var choosesVolume = false

    var body: some View {
        Button(video.isPlaying ? String(localized: "Pause", comment: "Video control tooltip") : String(localized: "Play", comment: "Video control tooltip"),
               systemImage: video.isPlaying ? "pause.fill" : "play.fill", action: video.togglePlayPause)
            .labelStyle(.iconOnly).buttonStyle(.smallTile).contentTransition(.symbolEffect(.replace))
        if isOutOfDate {
            UpdateButton()
            Spacer(minLength: 0)
        } else {
            Slider(value: Binding(get: { video.progress }, set: { video.seek(to: $0 * video.duration) }), in: 0...1).controlSize(.small)
                .accessibilityLabel(name)
        }
        Text(verbatim: "-" + Duration.seconds(max(video.duration - video.currentTime, 0)).formatted(.time(pattern: .minuteSecond)))
            .font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary)
        LoopButton(video: video)
        Button(String(localized: "Volume", comment: "Accessibility label"),
               systemImage: video.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill") { choosesVolume.toggle() }
            .labelStyle(.iconOnly).buttonStyle(.quiet)
            .help(String(localized: "Volume", comment: "Accessibility label"))
            .popover(isPresented: $choosesVolume, arrowEdge: .bottom) {
                HStack(spacing: 6) {
                    VolumeControls(isMuted: video.isMuted, mute: video.toggleMute, volume: Binding(get: { Double(video.volume) }, set: { video.setVolume(Float($0)) }), width: 140)
                }
                .padding(12)
            }
    }
}

/// This film only: how it is for all of them is said in the options of the slide.
struct LoopButton: View {
    let video: VideoPlayerService

    var body: some View {
        Button(String(localized: "Start again at the end", comment: "Player tooltip — this video only"), systemImage: "repeat") { video.isLooping.toggle() }
            .labelStyle(.iconOnly).buttonStyle(QuietButtonStyle(isOn: video.isLooping))
            .help(String(localized: "Start again at the end", comment: "Player tooltip — this video only"))
            .accessibilityAddTraits(video.isLooping ? .isSelected : [])
    }
}

struct VolumeControls: View {
    let isMuted: Bool, mute: () -> Void
    @Binding var volume: Double
    var width = 84.0

    var body: some View {
        Button(String(localized: "Mute", comment: "Video control tooltip"),
               systemImage: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill", action: mute)
            .labelStyle(.iconOnly).buttonStyle(.quiet)
        Slider(value: $volume, in: 0...1).controlSize(.small).frame(width: width)
            .accessibilityLabel(String(localized: "Volume", comment: "Accessibility label"))
    }
}

// MARK: - What comes next

private struct NextSlide: View {
    let isLow: Bool
    @Environment(Cues.self) private var cues
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let cue = cues.nextCue, height: CGFloat = isLow ? 70 : 104, isTooLong = cues.isTooLong(cues.next)
        let size = CGSize(width: min((height * pm.displays.picture.aspectRatio).rounded(), isLow ? 124 : 184), height: height)
        HStack(alignment: .top, spacing: 12) {
            PlaceButton(source: cue?.source) { NextPicture(cue: cue) }
                .frame(width: size.width, height: size.height)
                .clipShape(.rect(cornerRadius: Corner.slide - 1, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.slide - 1, style: .continuous).strokeBorder(Palette.hairline) }
                .overlay { if cue != nil { SlideRing(state: .next, corner: Corner.slide - 1) } }
                .contentTransition(.opacity)
            VStack(alignment: .leading, spacing: isLow ? 0 : 1) {
                if !isLow {
                    Text(String(localized: "Next", comment: "The slide that Show brings"))
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(cue == nil ? Palette.secondary : appAccent)
                }
                Text(cue?.title ?? cues.wordsForNothing)
                    .font(.system(size: isLow ? 14 : 17, weight: .bold)).minimumScaleFactor(0.8).lineLimit(cue == nil ? 2 : 1).truncationMode(.head)
                    .foregroundStyle(cue == nil ? AnyShapeStyle(Palette.secondary) : AnyShapeStyle(.primary))
                if let cue {
                    if isLow {
                        HStack(spacing: 6) {
                            PlaceOfSlide(tint: cue.tint, position: cue.position)
                            Text(cue.origin).font(.system(size: 12)).lineLimit(1)
                        }
                    } else {
                        PlaceOfSlide(tint: cue.tint, position: cue.position)
                        // Two lines where nothing stands under it.
                        if !cue.origin.isEmpty { Text(cue.origin).font(.system(size: 13, weight: .medium)).lineLimit(cues.jump == nil && !isTooLong ? 2 : 1) }
                    }
                }
                if isTooLong { TooLongSign() }
                Spacer(minLength: 0)
                if cue == nil, cues.canEndService { EndServiceButton() } else { JumpButton() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .contain)
    }
}

struct TooLongSign: View {
    var hasWords = true

    var body: some View {
        let words = String(localized: "Too long, drawn smaller", comment: "Of the next slide"), why = String(localized: "There is more text than its box holds at the size that is set. Put fewer verses on a slide, or make the letters smaller.", comment: "Tooltip")
        HStack(spacing: 5) {
            Image(systemName: "exclamationmark.triangle.fill")
            if hasWords { Text(words).minimumScaleFactor(0.8) }
        }
        .font(.system(size: 11, weight: .medium)).foregroundStyle(Palette.warning).lineLimit(1)
        .accessibilityElement(children: .ignore).accessibilityLabel(words)
        .help(hasWords ? why : words + "\n" + why)
    }
}

struct EndServiceButton: View {
    var height: CGFloat = 28
    @Environment(Cues.self) private var cues

    var body: some View {
        Button(String(localized: "End the service", comment: "Button — nothing follows from it any more"), action: cues.endService).buttonStyle(TileButtonStyle(height: height, hugs: true))
            .help(String(localized: "Nothing comes next from it any more. The screen stays as it is.", comment: "Tooltip"))
    }
}

extension Cues {
    /// Its last slide is on the output, and it goes on running.
    var canEndService: Bool { current?.service.map { runner.activeScheduleID == $0.schedule } ?? false }

    /// In place of the next slide, when there is none.
    var wordsForNothing: String {
        current?.service != nil ? String(localized: "End of the service", comment: "Nothing follows the slide on the output")
            : current != nil ? String(localized: "Nothing follows", comment: "Nothing follows the slide on the output")
            : String(localized: "Choose a slide", comment: "Nothing is on the output and nothing is chosen")
    }
}

/// Back to what follows the screen, or on to the next item of the service.
struct JumpButton: View {
    /// Where it goes is in its tooltip then.
    var isSign = false
    @Environment(Cues.self) private var cues

    var body: some View {
        if let jump = cues.jump, let cue = cues.cue(jump.source) {
            let (whole, part) = Self.name(cue, isBack: isBack(jump), next: cues.nextCue)
            Button { cues.choose(jump.source) } label: {
                HStack(spacing: 5) {
                    Image(systemName: isBack(jump) ? "arrow.uturn.backward" : "forward.end.fill").imageScale(.small).foregroundStyle(Palette.secondary)
                    if !isSign {
                        HStack(spacing: 0) {
                            Text(whole).truncationMode(.tail)
                            if !part.isEmpty { Text(verbatim: " · \(part)").fixedSize() }
                        }
                    }
                }
            }
            .buttonStyle(TileButtonStyle(height: 24, hugs: true))
            .accessibilityLabel([whole, part].filter { !$0.isEmpty }.joined(separator: " · "))
            .help((isSign ? [whole, part].filter { !$0.isEmpty }.joined(separator: " · ") + "\n" : "")
                  + purpose(jump))
        }
    }

    private func isBack(_ jump: Cues.Jump) -> Bool { if case .on = jump { false } else { true } }

    private func purpose(_ jump: Cues.Jump) -> String {
        switch jump {
        case .back: String(localized: "What follows the slide on the screen comes next again", comment: "Tooltip")
        case .resume: String(localized: "Go on with the service", comment: "Tooltip — back to it from something else")
        case .on: String(localized: "Go on with the next item (⌘→)", comment: "Tooltip")
        }
    }

    /// Where it goes: the item that follows, or the slide to come back to, with
    /// its song when that is another one. The next film was called "Video" here.
    static func name(_ cue: Cue, isBack: Bool, next: Cue?) -> (whole: String, part: String) {
        if cue.origin.isEmpty || cue.key == "bible" || cue.isWhole { return (cue.title, "") }
        guard isBack else { return (cue.origin, "") }
        return cue.origin == next?.origin ? (cue.title, "") : (cue.origin, cue.title)
    }
}

/// The slide as Show would bring it, with its live data filled in.
struct NextPicture: View {
    let cue: Cue?
    @Environment(SearchIndex.self) private var index
    @Environment(\.modelContext) private var context
    @State private var filled: (source: CueSource, values: PresentationManager.SlideValues)?

    var body: some View {
        ZStack {
            Palette.stage
            switch cue?.kind {
            case .slide:
                if let cue { SlidePicture(key: cue.key, slide: filled?.source == cue.source ? filled?.values : cue.values) }
            case .sound: Image(systemName: "waveform").font(.system(size: 26)).foregroundStyle(Palette.secondary)
            case .black:
                Color.black
                Image(systemName: "moon.fill").font(.system(size: 20)).foregroundStyle(.white.opacity(0.4))
            case nil: EmptyView()
            }
        }
        .task(id: cue.map { [$0.values.mainText, $0.values.reference, $0.values.subtitle] }) {
            filled = nil
            guard let cue, cue.key == "text" else { return }
            let words = cue.values
            guard [words.reference, words.subtitle, words.mainText].contains(where: SlideTemplate.containsTokens) else { return }
            // Typing settles first. What a web address answered is kept.
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let texts = await SlideTokenResolver.resolveSlide(title: words.reference, subtitle: words.subtitle, content: words.mainText,
                                                              context: SlideTokenContext(index: index, modelContext: context))
            guard !Task.isCancelled else { return }
            var values = words
            values.reference = texts.title
            values.subtitle = texts.subtitle
            values.mainText = texts.content
            filled = (cue.source, values)
        }
    }
}

// MARK: - The buttons

/// In force while ⌘K is open too: whoever looks for the next song has a service
/// going on. Its keys are not, they write.
struct ShowButtons: View {
    var height: CGFloat = 44
    /// Back as its sign alone, and no key on Show: the two words lay over each
    /// other in every language but English.
    var isTight = false
    @Environment(Cues.self) private var cues
    @Environment(\.isQuickSearchOpen) private var isQuickSearchOpen

    var body: some View {
        HStack(spacing: 8) {
            Button { cues.showPreceding() } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left").fontWeight(.semibold)
                    if !isTight { Text(String(localized: "Back", comment: "Button — the slide before this one")) }
                }
            }
            .buttonStyle(TileButtonStyle(height: height, size: 13))
            .frame(width: isTight ? height + 4 : 88)
            .accessibilityLabel(String(localized: "Back", comment: "Button — the slide before this one"))
            .disabled(!cues.canGoBack)
            .help(String(localized: "The slide before (←)", comment: "Tooltip"))
            Button { cues.showNext() } label: {
                HStack {
                    Spacer(minLength: 0)
                    Text(String(localized: "Show", comment: "Control button"))
                    Spacer(minLength: 0)
                }
                .overlay(alignment: .trailing) { if !isTight { KeyHint(String(localized: "space", comment: "The name of the space bar, printed on a button"), isOnFill: cues.next != nil).padding(.trailing, 6).opacity(isQuickSearchOpen ? 0 : 1) } }
            }
            .buttonStyle(PrimaryButtonStyle(height: height))
            .disabled(cues.next == nil)
            .help(String(localized: "Show the next slide (space, ⏎, →)", comment: "Tooltip"))
        }
    }
}

/// Each as wide as the others, in every language: the hand learns where they
/// are.
struct HoldButtons: View {
    var height: CGFloat = 44
    /// Their signs alone, where there is no room for the words.
    var isTight = false
    var hasKeys = true
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        HStack(spacing: 8) {
            Button { pm.toggleBlack() } label: { HoldLabel(text: String(localized: "Black", comment: "Control button"), key: hasKeys ? "B" : nil, sign: isTight ? "moon.fill" : nil) }
                .buttonStyle(TileButtonStyle(isOn: pm.isBlackScreen, light: .ink, height: height, size: 13, weight: .semibold))
                .help(String(localized: "Black picture; the slide stays under it (B)", comment: "Tooltip"))
                .accessibilityAddTraits(pm.isBlackScreen ? .isSelected : [])
            HideTextButton(height: height, isTight: isTight, hasKey: hasKeys)
            Button { pm.toggleFreeze() } label: { HoldLabel(text: String(localized: "Freeze", comment: "Control button"), key: hasKeys ? "F" : nil, sign: isTight ? "snowflake" : nil) }
                .buttonStyle(TileButtonStyle(isOn: pm.isFrozen, light: .held, height: height, size: 13, weight: .semibold))
                .help(String(localized: "Îngheață ieșirea — modifici liber fără să se vadă pe ecran", comment: "Toolbar tooltip"))
                .accessibilityAddTraits(pm.isFrozen ? .isSelected : [])
        }
    }
}

/// Its key at the end; where a language leaves no room for it, the words alone.
private struct HoldLabel: View {
    let text: String
    let key: String?
    var sign: String?
    @Environment(\.isQuickSearchOpen) private var isQuickSearchOpen

    var body: some View {
        if let sign {
            Image(systemName: sign).accessibilityLabel(text)
        } else if let key {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    Text(text)
                    Spacer(minLength: 5)
                    KeyHint(key).opacity(isQuickSearchOpen ? 0 : 1)
                }
                .padding(.horizontal, 2)
                Text(text)
            }
        } else {
            Text(text)
        }
    }
}

/// The words go and the background stays; again, and they are back. A deep
/// press does more, as chosen in Settings.
private struct HideTextButton: View {
    let height: CGFloat
    let isTight: Bool
    let hasKey: Bool
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    /// Not in the menu bar of macOS, which has no pages.
    @Environment(AppState.self) private var appState: AppState?
    @Environment(LibraryManager.self) private var library: LibraryManager?
    @AppStorage(ClearAction.deepPressKey) private var deepPress = ClearAction.clearAll.rawValue
    @State private var deepPressedAt: Date?

    private var isOn: Bool { pm.hidden != nil && !pm.liveContent.isLive && !pm.isBlackScreen }
    /// Without a window of the app there is no page to go to.
    private var deepAction: ClearAction {
        let chosen = ClearAction(rawValue: deepPress) ?? .clearAll
        return appState == nil && [.gotoBible, .gotoSongs, .gotoMedia].contains(chosen) ? .clear : chosen
    }

    var body: some View {
        Button {
            // The deep press's own mouse-up still arrives here, and would take
            // back what it did.
            if let deepPressedAt, Date.now.timeIntervalSince(deepPressedAt) < 1.5 { self.deepPressedAt = nil } else { cues.toggleHidden() }
        } label: {
            HoldLabel(text: String(localized: "Hide text", comment: "Button — the words leave the output, the background stays"), key: hasKey ? "H" : nil, sign: isTight ? "eye.slash.fill" : nil)
        }
        .buttonStyle(TileButtonStyle(isOn: isOn, light: .ink, height: height, size: 13, weight: .semibold))
        .disabled(!isOn && !pm.isShowing)
        .overlay {
            ForceTouchDetector {
                deepPressedAt = .now
                deepAction.perform(pm, cues, appState, library)
            }
        }
        .contextMenu {
            ForEach(appState == nil ? [.goBlack] : ClearAction.menu) { action in
                if action == .clearAll { Divider() }
                Button(action.title, systemImage: action.systemImage) { action.perform(pm, cues, appState, library) }
            }
        }
        .help(String(localized: "The words leave the screen, the background stays (H). A deep press: \(deepAction.title)", comment: "Tooltip"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// What taking the words off can do besides: the menu of the button, and the
/// choice for a deep press in Settings.
enum ClearAction: String, CaseIterable, Identifiable {
    case clear, goBlack, gotoBible, gotoSongs, gotoMedia, clearAll, freeze

    static let menu: [ClearAction] = [.goBlack, .gotoBible, .gotoSongs, .gotoMedia, .clearAll]
    static let deepPress: [ClearAction] = [.clearAll, .goBlack, .gotoBible, .gotoSongs, .gotoMedia, .freeze]
    static let deepPressKey = "forceTouchClearAction"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clear: String(localized: "Golește Ecranul", comment: "Clear menu")
        case .goBlack: String(localized: "Golește și Ecran Negru", comment: "Clear menu")
        case .gotoBible: String(localized: "Golește și Mergi la Biblie", comment: "Clear menu")
        case .gotoSongs: String(localized: "Golește și Mergi la Cântece", comment: "Clear menu")
        case .gotoMedia: String(localized: "Golește și Mergi la Media", comment: "Clear menu")
        case .clearAll: String(localized: "Golește Tot (ecran + selecție)", comment: "Clear menu")
        case .freeze: String(localized: "Îngheață Prezentarea", comment: "Force touch option")
        }
    }

    var systemImage: String {
        switch self {
        case .clear: "xmark.rectangle"
        case .goBlack: "moon.fill"
        case .gotoBible: "book.closed"
        case .gotoSongs: "music.note.list"
        case .gotoMedia: "photo.on.rectangle"
        case .clearAll: "trash"
        case .freeze: "snowflake"
        }
    }

    func perform(_ pm: PresentationManager, _ cues: Cues, _ appState: AppState?, _ library: LibraryManager?) {
        if self == .freeze { return pm.toggleFreeze() }
        pm.clearOutput(thenBlack: self == .goBlack)
        switch self {
        case .gotoBible: appState?.selectedSidebarItem = .bible
        case .gotoSongs: appState?.selectedSidebarItem = .songs
        case .gotoMedia: appState?.selectedSidebarItem = .media
        case .clearAll:
            library?.clearVerseSelection()
            cues.forget()
        case .clear, .goBlack, .freeze: break
        }
    }
}
