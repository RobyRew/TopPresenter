//
//  PresentationManager.swift
//  TopPresenter
//
//  What is on the output, and how it looks. There is one, whichever window or
//  tab controls it.
//
//  Here: what is live, black, frozen, cleared, and the display it is on. How
//  slides look is in Core/Layout, the gallery in Core/Themes, the window, the
//  displays, the transitions and the history in Core/Output.
//

import AppKit
import SwiftData
import SwiftUI

@Observable
// Written out, and not only the project's setting: an `isolated deinit` needs
// it, and in one configuration the setting did not count.
@MainActor
@dynamicMemberLookup
final class PresentationManager {
    /// Handed in: the tests run inside the app and changed the operator's own
    /// settings.
    @ObservationIgnored let defaults: UserDefaults
    /// The files of imported themes.
    @ObservationIgnored let themeMediaRoot: URL
    let displays: OutputDisplays
    let window: OutputWindow
    /// Those besides this one.
    let screens: OutputScreens
    /// What lies over the slides, on each of them.
    let layers: Layers
    /// What one click puts on a screen.
    let scenes: OutputScenes
    /// The cameras and microphones of this Mac.
    let devices = CaptureDevices()
    /// The shapes that are streamed at this moment.
    var onAir: Set<StreamShape> = []
    func isOnAir(_ shape: StreamShape) -> Bool { onAir.contains(shape) }
    /// How the next slide begins, for whoever sings from a screen.
    @ObservationIgnored var wordsOfNext: () -> String = { "" }
    @ObservationIgnored let history = PresentationHistoryRecorder()
    @ObservationIgnored let fitter = VerseFitter()
    @ObservationIgnored let verseSlides = VerseSlideCache()
    /// Plays the video that is live.
    @ObservationIgnored weak var videoService: VideoPlayerService?

    // MARK: - The look
    //
    // Text, background and layouts. Every change registers a step to undo and is
    // saved shortly after.

    var commonText: CommonText {
        willSet { if newValue != commonText { registerLayoutUndo() } }
        didSet { if oldValue != commonText { lookChanged(.text) } }
    }
    /// `pm.fontSize` and so on.
    subscript<T>(dynamicMember path: WritableKeyPath<CommonText, T>) -> T {
        get { commonText[keyPath: path] }
        set { commonText[keyPath: path] = newValue }
    }

    /// Behind every presenter that has none of its own.
    var background: BackgroundConfig {
        willSet { if newValue != background { registerLayoutUndo() } }
        didSet { if oldValue != background { lookChanged(.background) } }
    }
    /// Clearing takes the content off and leaves the background.
    var backgroundStaysOnHide: Bool {
        willSet { if newValue != backgroundStaysOnHide { registerLayoutUndo() } }
        didSet { if oldValue != backgroundStaysOnHide { lookChanged(.background) } }
    }
    /// The files of the backgrounds: the common one and those of the presenters.
    var backgroundMedia: [String: BackgroundMedia] = [:]

    /// Read and changed through `SlideLook` and the functions beside it, which
    /// tell the views: a dictionary would tell all of them of everything.
    @ObservationIgnored var profiles: [String: LayoutProfile]
    @ObservationIgnored var layoutObservations: [String: LayoutObservation] = [:]

    var undoSteps: [LookStep] = []
    var redoSteps: [LookStep] = []
    @ObservationIgnored var isRestoringLook = false
    @ObservationIgnored var lastUndoRegistration = Date.distantPast

    /// The presenter whose layout is edited, and whose preview is shown: it goes
    /// with the module in front.
    var activeProfileKey = "bible"

    func look(in key: String? = nil) -> SlideLook { SlideLook(pm: self, key: resolvedKey(key)) }
    /// As the operator sees it: with the theme the pointer rests on.
    func previewLook(in key: String? = nil) -> SlideLook { SlideLook(pm: self, key: resolvedKey(key), held: themePreview) }
    /// Of the output: as it was when what is on it was shown.
    var outputLook: SlideLook { SlideLook(pm: self, key: outputProfileKey, held: shownLook) }

    // MARK: - Themes

    var themes: [Theme] { didSet { storeThemes() } }
    var activeThemeID: UUID? { didSet { defaults.set(activeThemeID?.uuidString, forKey: "pm_activeThemeID") } }
    /// What was made of a look since it was saved, one's own or one of the app
    /// (see "What was made of a look").
    var changedLooks: [UUID: ThemePayload] { didSet { storeChangedLooks() } }
    /// Each presenter may wear a theme of its own.
    /// Shows the Greek or Hebrew of a verse in a grid, where the theme has one.
    /// How it looks belongs to the theme. Like the look it reaches the screen
    /// with the next slide: read there itself, it changed a frozen one.
    var showsInterlinear: Bool { didSet { defaults.set(showsInterlinear, forKey: "interlinearLiveEnabled") } }
    var usesPerPresenterThemes: Bool { didSet { defaults.set(usesPerPresenterThemes, forKey: "pm_usesPerPresenterThemes") } }
    /// Kept while that is off, and counted again after it.
    var themeAssignments: [String: UUID] {
        didSet { defaults.set(try? JSONEncoder().encode(themeAssignments.mapValues(\.uuidString)), forKey: "pm_themeAssignments") }
    }
    /// The look with the theme the pointer rests on.
    var themePreview: HeldLook?
    /// What was on when its theme was deleted.
    @ObservationIgnored var deletedLooks: [ThemePayload] = []
    @ObservationIgnored var isImportingThemes = false
    /// The folder an import is copying into; no theme has its files yet.
    @ObservationIgnored var mediaBeingCopied: URL?
    @ObservationIgnored var lastThemeImportOutcome = ThemeImportOutcome.imported
    /// Files the package names and does not have, or that are not its own.
    @ObservationIgnored var lastThemeImportSkippedAssets: [String] = []

    // MARK: - Media and chords

    var videoLoopsByDefault: Bool { didSet { defaults.set(videoLoopsByDefault, forKey: "pm_videoLoopsByDefault") } }
    /// Zoom and place of the photos and videos, until the app is closed. There
    /// was one for all, set back when another file was shown: what was set
    /// before showing a photo was lost by showing it.
    var framings: [URL: MediaFraming] = [:]
    func framing(of file: URL) -> MediaFraming { framings[file] ?? MediaFraming() }

    /// By song, until the app is closed. There was one for all: preparing the
    /// next song changed the chart that was live.
    private(set) var chordSettings: [String: ChordSetting] = [:]
    func chordSetting(for song: String) -> ChordSetting { chordSettings[song] ?? ChordSetting() }
    func setChordTranspose(semitones: Int? = nil, capo: Int? = nil, forSongKey song: String) {
        var setting = chordSetting(for: song)
        if let semitones { setting.semitones = max(-11, min(11, semitones)) }
        if let capo { setting.capo = max(0, min(11, capo)) }
        chordSettings[song] = setting
    }

    // MARK: - Start

    init(defaults: UserDefaults = .standard, displays: DisplaySource = .system,
         themeMediaRoot: URL = URL.applicationSupportDirectory.appendingPathComponent("ThemeMedia", isDirectory: true),
         windows: @escaping () -> [NSWindow] = { NSApplication.shared.windows }) {
        self.defaults = defaults
        self.themeMediaRoot = themeMediaRoot
        let screens = OutputScreens(defaults: defaults)
        self.screens = screens
        layers = Layers(defaults: defaults)
        scenes = OutputScenes(defaults: defaults)
        self.displays = OutputDisplays(source: displays, defaults: defaults) { [weak screens] in screens?.displaysInUse ?? [] }
        window = OutputWindow(defaults: defaults, windows: windows)
        commonText = CommonText(storedIn: defaults)
        background = BackgroundConfig(storedIn: defaults)
        backgroundStaysOnHide = defaults.object(forKey: "pm_backgroundStaysOnHide") as? Bool ?? true
        profiles = Self.storedLayouts(in: defaults)
        themes = Self.storedThemes(in: defaults)
        activeThemeID = defaults.string(forKey: "pm_activeThemeID").flatMap(UUID.init(uuidString:))
        changedLooks = Self.storedChangedLooks(in: defaults)
        usesPerPresenterThemes = defaults.bool(forKey: "pm_usesPerPresenterThemes")
        showsInterlinear = defaults.object(forKey: "interlinearLiveEnabled") as? Bool ?? true
        themeAssignments = defaults.data(forKey: "pm_themeAssignments")
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }?.compactMapValues(UUID.init(uuidString:)) ?? [:]
        videoLoopsByDefault = defaults.object(forKey: "pm_videoLoopsByDefault") as? Bool ?? true
        // Older versions kept the theme of a presenter without its text and
        // background, which went on changing with the common ones.
        if usesPerPresenterThemes {
            let look = currentLook
            for key in themeAssignments.keys where look.profiles[key]?.text == nil {
                guard let own = look.standalone(key) else { continue }
                profiles[key] = own
                lookChanged(.layouts)
            }
        }
        loadBackgroundMedia()
        screens.pm = self
        self.displays.isInWindow = { [weak window = self.window] in window?.level == .window }
        scenes.pm = self
    }

    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    /// Once, for the manager of the app: follows the displays, and saves what is
    /// not saved yet before the app goes to the back or quits.
    func startWatching() {
        guard observers.isEmpty else { return }
        func watch(_ name: Notification.Name, _ action: @escaping @MainActor () -> Void) {
            // On the main thread, which the type of the block does not say.
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated(action)
            })
        }
        watch(NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.displaysChanged() }
        watch(NSWindow.didChangeScreenNotification) { [weak self] in self?.appWindowMoved() }
        watch(NSApplication.willTerminateNotification) { [weak self] in
            self?.storeLookNow()
            // Held back while themes are imported (`suspendThemePersistence`):
            // what was changed in the gallery meanwhile was gone.
            self?.flushThemes()
            self?.history.end()
        }
        watch(NSApplication.didResignActiveNotification) { [weak self] in self?.storeLookNow() }
        window.others = { [weak self] in self?.screens.windows?.shown ?? [] }
        window.watchSlideShows()
    }

    /// To another display, maybe. A screen whose display it was on gets its slides,
    /// and one it is on now does not cover it.
    func appWindowMoved() {
        if displays.appMoved() { screens.arrange() }
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        storeLookNow()
    }

    // MARK: - Saving the look

    enum LookPart { case layouts, text, background }
    @ObservationIgnored private var unsavedParts: Set<LookPart> = []
    @ObservationIgnored private var saving: Task<Void, Never>?

    /// Written once it has been still for a moment: every step of a slider used
    /// to write all layouts.
    func lookChanged(_ part: LookPart) {
        lookRevision &+= 1
        unsavedParts.insert(part)
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.storeLookNow() }
        }
    }

    func storeLookNow() {
        saving?.cancel()
        saving = nil
        if unsavedParts.contains(.text) { commonText.store(in: defaults) }
        if unsavedParts.contains(.background) {
            background.store(in: defaults)
            defaults.set(backgroundStaysOnHide, forKey: "pm_backgroundStaysOnHide")
        }
        if unsavedParts.contains(.layouts), let data = try? JSONEncoder().encode(profiles) { defaults.set(data, forKey: "pm_layoutProfiles") }
        if !unsavedParts.isEmpty { keepChanges() }
        unsavedParts = []
    }

    // MARK: - What is live

    private(set) var liveContent = LiveContent()
    private(set) var isBlackScreen = false
    private(set) var isFrozen = false
    /// The look that what is live was shown with. People see another one with
    /// the next slide, or by `updateScreen()`: a theme that was only tried in the
    /// middle of a verse recoloured the hall. nil: nothing is on the output, and
    /// its background follows what is set.
    private(set) var shownLook: HeldLook?
    /// The live slide was corrected since: its words as they are now.
    private(set) var correction: LiveContent?
    /// Goes up with every change of the look: `isOutOfDate` compares then.
    private(set) var lookRevision = 0
    /// The window was taken off the screen, by ⌘⎋ or with its display, while
    /// something is live.
    private(set) var isPutAway = false
    /// By ⌘⎋, live or not: no display that comes or goes brings it back, only
    /// what is shown next.
    private var isHiddenByOperator = false
    /// The same with nothing on it: then there is no slide that went, and still
    /// its window, or the background, is to be had again.
    var isAway: Bool { isPutAway || isHiddenByOperator }

    /// What happened last, for the effect that plays.
    private(set) var lastChange = SlideChange.appear
    /// The black went because of a slide, and not by its own button: it stays
    /// under the slide until that is there.
    private(set) var isShownFromBlack = false
    /// The presenter of what was last on the output: what goes, goes with the
    /// effect of its own.
    private var lastLiveKey: String?

    /// Whose layout the output has.
    /// Before anything was shown always the same one: with the presenter that is
    /// edited, the background on the projector changed with every module opened.
    var outputProfileKey: String {
        liveContent.isLive ? Self.contentKey(for: liveContent.contentType) : lastLiveKey ?? Self.contentKey(for: .blank)
    }

    /// Something is on the output, or about to be; black included.
    var isShowing: Bool { liveContent.isLive || isBlackScreen || staged != nil }

    // MARK: Asking for the output

    /// Rises with everything that is asked of the output. What takes time, as
    /// text from the internet does, keeps the number it was asked under: by
    /// another one it is too late and comes to nothing. It appeared over a
    /// cleared screen, and of two slides the first one stayed.
    @ObservationIgnored private var request = 0
    @ObservationIgnored private var filling: Task<Void, Never>?
    /// The slide whose text that is, and as what it was asked for.
    @ObservationIgnored private var fillingSlide: (slide: UUID?, cue: CueSource?, index: Int, count: Int)?
    var fillingCue: CueSource? { fillingSlide?.cue }
    /// The look and the notes that a slide was given while its text was fetched.
    @ObservationIgnored private var redressed: (slide: UUID, extras: SlideExtras)?
    /// The text of a slide is still being fetched.
    private(set) var isResolvingSlide = false

    @discardableResult
    private func nextRequest() -> Int {
        filling?.cancel()
        filling = nil
        fillingSlide = nil
        if isResolvingSlide { isResolvingSlide = false }
        request &+= 1
        return request
    }

    /// What is being fetched is not wanted any more.
    func dropPendingSlide() { if filling != nil { nextRequest() } }

    // MARK: Showing

    /// A hidden window needs to have drawn itself once for what comes onto it
    /// to be seen coming: it waits here for that long, and the window cannot be
    /// seen. What it was hidden with is still on it.
    private struct Staged {
        var content: LiveContent
        var timer: DispatchWorkItem
    }
    private var staged: Staged?
    var hasStagedShow: Bool { staged != nil }

    /// What is on the output, or is about to be.
    var nextContent: LiveContent { staged?.content ?? liveContent }

    /// What is being shown, while it is: `Cues` says it, and the content keeps
    /// it. The page of a service marks its slide, and not one of the same song
    /// shown from elsewhere.
    @ObservationIgnored var cueBeingShown: CueSource?

    /// Every way to the output ends here. A frozen one stays as it is.
    func put(_ content: LiveContent, history item: PresentationHistoryRecorder.Item?) {
        guard !isFrozen else { return }
        var content = content
        content.cue = cueBeingShown
        hidden = nil
        shows += 1
        nextRequest()
        correcting?.cancel()
        let waits = window.exists && coversDisplay && (!window.isVisible || staged != nil)
        dropStaged()
        if let item { history.begin(item) } else { history.end() }
        if content.source != .video { retireVideo(after: outputLook.duration(of: .change)) }
        guard waits else {
            showWindow()
            return mount(content)
        }
        let timer = DispatchWorkItem { [weak self] in self?.mountStaged() }
        staged = Staged(content: content, timer: timer)
        showWindow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: timer)
    }

    /// Now, whether the window has drawn itself or not.
    private func mountStaged() {
        guard let content = staged?.content else { return }
        dropStaged()
        mount(content, isFirst: true)
        window.reveal()
    }

    private func dropStaged() {
        guard let staged else { return }
        staged.timer.cancel()
        self.staged = nil
    }

    /// `isFirst`: nothing could be seen before it, whatever is live.
    private func mount(_ content: LiveContent, isFirst: Bool = false) {
        var content = content
        content.slide.shownAt = .now
        lastLiveKey = Self.contentKey(for: content.contentType)
        // Before the animation, not in it: what goes has to have its effect
        // while it is still there. Set together, it went with that of the
        // change before.
        lastChange = liveContent.isLive && !isBlackScreen && !isFirst ? .change : .appear
        isShownFromBlack = isBlackScreen
        correction = nil
        pausedByBlack = false
        withAnimation(.easeInOut(duration: look(in: lastLiveKey).duration(of: lastChange))) {
            shownLook = held(currentLook(for: content.slide))
            liveContent = content
            isBlackScreen = false
            screens.dress()
        }
    }

    // MARK: Changes that people do not see yet

    /// The live slide has other words now, or its look was changed.
    var isOutOfDate: Bool {
        guard liveContent.isLive, let shownLook else { return false }
        _ = lookRevision
        if let correction, !isSeen(correction, as: liveContent) { return true }
        if screens.isOutOfDate { return true }
        let key = outputProfileKey, look = currentLook(for: liveContent.slide), song = liveContent.chordSong
        return look.standalone(key) != shownLook.payload.standalone(key)
            || (key == "bible" && showsInterlinear != shownLook.showsInterlinear && look.standalone(key)?.options.interlinearModeRaw != "off")
            || (!song.isEmpty && chordSetting(for: song) != shownLook.chords[song] ?? ChordSetting())
    }

    /// The live slide as it is now, without showing it again: nothing new was
    /// shown, so black stays, a hidden window stays hidden and the history says
    /// nothing.
    func updateScreen() {
        guard liveContent.isLive else { return }
        var content = correction ?? liveContent
        correction = nil
        if case .bible(_, let words?) = content.source { content.slide.mainText = words.text(bibleMultiVerse) }
        content.slide.shownAt = liveContent.shownAt
        content.cue = liveContent.cue
        lastChange = .change
        withAnimation(.easeInOut(duration: outputLook.duration(of: .change))) {
            shownLook = held(currentLook(for: content.slide))
            liveContent = content
            screens.dress()
        }
    }

    /// The live slide was corrected: it waits for `updateScreen()`, or for the
    /// next slide. Under black nobody sees the words change: pressed to hide a
    /// mistake, black gave way to the mistake.
    private func correct(_ content: LiveContent) {
        var content = content
        content.slide.shownAt = liveContent.shownAt
        content.cue = liveContent.cue
        if isSeen(content, as: liveContent) || (isBlackScreen && !isFrozen) {
            correction = nil
            liveContent = content
        } else {
            correction = content
        }
    }

    /// People see no difference between them: a chorus was corrected, and the
    /// verse on the screen was "changed since it was shown".
    private func isSeen(_ new: LiveContent, as old: LiveContent) -> Bool {
        var new = new, old = old
        let tellsPlace = outputLook.tellsPlace || screens.tellsPlace
        (new.slide, old.slide) = (new.slide.asSeen(tellsPlace: tellsPlace), old.slide.asSeen(tellsPlace: tellsPlace))
        return new == old
    }

    // MARK: Black, freeze, clear

    func toggleBlack() { setBlack(!isBlackScreen) }

    /// What was taken off by `clearOutput`: it can be put back, and what comes
    /// next is counted from it.
    private(set) var hidden: LiveContent?

    func forgetHidden() { hidden = nil }

    /// Goes up with every slide that is shown.
    private(set) var shows = 0

    /// Puts back what was taken off, as it was. False: there is nothing, or it is
    /// a video, which has to be played again.
    @discardableResult
    func showHidden() -> Bool {
        guard let hidden, hidden.source != .video, !isFrozen else { return false }
        cueBeingShown = hidden.cue
        defer { cueBeingShown = nil }
        // Its words are still being corrected: they take live data from the
        // internet. Ended by this, the mistake came back, and nothing said so.
        let correcting = correcting
        self.correcting = nil
        put(hidden, history: nil)
        self.correcting = correcting
        return true
    }

    func setBlack(_ isBlack: Bool) {
        guard isBlack != isBlackScreen else { return }
        if isBlack {
            nextRequest()
            // It is there when the black goes.
            mountStaged()
            isShownFromBlack = false
            isBlackScreen = true
            silence()
            showWindow()
        } else {
            isShownFromBlack = false
            isBlackScreen = false
            if pausedByBlack, liveContent.source == .video { videoService?.play() }
            pausedByBlack = false
            settle()
        }
    }

    /// What is not seen is not heard either. It goes on when the black goes.
    private func silence() {
        guard liveContent.source == .video, let videoService, videoService.isPlaying else { return }
        videoService.pause()
        pausedByBlack = true
    }

    func toggleFreeze() { setFrozen(!isFrozen) }

    /// Frozen, the output stays as it is, look and content, while everything
    /// else can be changed.
    func setFrozen(_ freezes: Bool) {
        guard freezes != isFrozen else { return }
        if freezes {
            mountStaged()
            // With nothing on it, the background is what is held.
            if shownLook == nil { shownLook = held(currentLook) }
        }
        shownLook?.framings = freezes ? framings : nil
        isFrozen = freezes
        if !freezes, !liveContent.isLive { shownLook = nil }
    }
    @ObservationIgnored private var pausedByBlack = false
    @ObservationIgnored private var correcting: Task<Void, Never>?

    /// Takes everything off the output, black and freeze included. `thenBlack`:
    /// goes to black, with nothing to be seen in between.
    func clearOutput(thenBlack: Bool = false) {
        nextRequest()
        dropStaged()
        history.endSession()
        // With the words it has now: what was hidden to correct it came back
        // with the mistake.
        if liveContent.isLive { hidden = correction ?? liveContent }
        correction = nil
        pausedByBlack = false
        // From behind black nothing is seen going.
        let isSeen = liveContent.isLive && !isBlackScreen && !thenBlack
        let duration = isSeen ? outputLook.duration(of: .clear) : 0
        lastChange = .clear
        var transaction = Transaction(animation: isSeen ? .easeInOut(duration: duration) : nil)
        transaction.disablesAnimations = !isSeen
        withTransaction(transaction) {
            liveContent = LiveContent()
            isFrozen = false
            isShownFromBlack = false
            isBlackScreen = thenBlack
        }
        retireVideo(after: duration)
        if thenBlack { return showWindow() }
        displays.emptied()
        // Not before the effect has played: hidden at once it was cut off, and
        // the next slide came as a change from this one.
        after(duration + 0.15) {
            if !$0.liveContent.isLive, !$0.isFrozen { $0.shownLook = nil }
            $0.settle()
        }
    }

    /// Off the screen NOW, whatever is on it, and it stays live: on a single
    /// display the output covers the app itself, and this is the way back.
    func hideOutputNow() {
        isHiddenByOperator = true
        withdraw()
    }

    /// What was asked for last is live, and not to be seen or heard.
    private func withdraw() {
        nextRequest()
        mountStaged()
        videoService?.pause()
        // The end of black played it again, and it was heard in the room with
        // nothing to be seen.
        pausedByBlack = false
        putAway()
    }

    /// Pauses the video and stops it once its last picture has gone.
    private func retireVideo(after seconds: Double) {
        guard let videoService, videoService.player != nil else { return }
        videoService.pause()
        after(seconds + 0.15) { if $0.nextContent.source != .video { videoService.stop() } }
    }

    private func after(_ seconds: Double, _ action: @escaping (PresentationManager) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in if let self { action(self) } }
    }

    // MARK: - The window and its display

    /// It opened, by the app or by macOS, which opens those of the last time.
    func outputWindowOpened(_ opened: NSWindow) {
        window.prepare(opened)
        window.closeDuplicates()
        place()
        if isShowing { showWindow() } else { settle() }
    }

    private func place() {
        window.fill(displays.target)
        displays.placed()
    }

    private func showWindow() {
        if isHiddenByOperator { isHiddenByOperator = false }
        if isPutAway { isPutAway = false }
        // There is only the display the app is on: the column shows the slide,
        // and the app is not covered by it unless that display is chosen.
        guard coversDisplay else {
            if window.level == .window { screens.setInWindow(Layers.room, true, staysOnTop: false) }
            return window.hide()
        }
        if !displays.isPlaced { place() }
        window.show(isSeen: staged == nil)
    }

    private func putAway() {
        window.hide()
        if window.level == .window { screens.setInWindow(Layers.room, false) }
        if isShowing, !isPutAway { isPutAway = true }
    }

    /// With nothing on the output its window waits on its display, for the
    /// background, but not over the app: after a start it covered all of it with
    /// a theme that keeps its background.
    private func settle() {
        guard !isShowing else { return }
        place()
        let isAway = isAway
        if displays.targetIsOperators || !coversDisplay || isAway { window.hide() } else { window.show() }
        // Its window is there too, to be shared before the first slide.
        if window.level == .window, !isAway { screens.setInWindow(Layers.room, true, staysOnTop: false) }
        isPutAway = false
    }

    /// The slides fill a display: there is one, and they are not kept in a
    /// window.
    private var coversDisplay: Bool { !displays.hasNone && window.level != .window }

    /// Over everything, under the slides of PowerPoint, behind all windows, or
    /// in a window of their own. At once, with something live too.
    var position: OutputWindow.Level {
        get { window.level }
        set {
            let old = window.level
            if newValue != old { window.level = newValue }
            defer { screens.arrange() }
            // What the operator took off the screen stays off until it is asked
            // for. Off because its projector went, or with nothing on it, the
            // slides come where they are put now.
            guard newValue == .window || old == .window else { return }
            guard !(isPutAway && isHiddenByOperator) else {
                // The window it had besides is the output from now on.
                if newValue == .window { screens.setInWindow(Layers.room, false) }
                return
            }
            isHiddenByOperator = false
            if newValue == .window { window.hide() } else { screens.setInWindow(Layers.room, false) }
            moveToTarget()
            if newValue == .window { screens.bringForward(Layers.room) }
        }
    }

    /// Chosen in the toolbar or in Settings; nil: the external one, if there is
    /// any. What is live goes there with it.
    var chosenDisplay: OutputDisplay.ID? {
        get { displays.chosen }
        set {
            displays.chosen = newValue
            showOnTarget()
        }
    }

    /// The operator says where: that shows again what ⌘⎋ put away, but not on
    /// top of the app, which is what the keys were pressed for.
    private func showOnTarget() {
        if !displays.targetIsOperators { isHiddenByOperator = false }
        moveToTarget()
    }

    private func moveToTarget() {
        // The windows of the pictures have the shape of the display.
        defer { screens.arrange() }
        guard isShowing else { return settle() }
        place()
        if !isHiddenByOperator { showWindow() }
    }

    /// A display was given to another screen, or came back from it.
    func displaysSharedAnew() {
        if displays.shareAnew() == .placeAndShow { return moveToTarget() }
        if isShowing { place() } else { settle() }
    }

    func displaysChanged() {
        defer { screens.arrange() }
        // In a window the slides are on none of them: nothing went, and there is
        // nothing to ask.
        let covers = window.level != .window
        switch displays.update(isShowing: isShowing && covers, wasUsed: shows > 0 && covers) {
        case .place: if isShowing { place() } else { settle() }
        case .placeAndShow: moveToTarget()
        // A slide whose text was still being fetched came seconds later, over
        // the app and the question what to do.
        case .hide: withdraw()
        case .hideAndBlack:
            withdraw()
            // Not `setBlack`, which shows the window: on the display that is
            // left, black would cover the app.
            isShownFromBlack = false
            isBlackScreen = true
        case .stay:
            // There is a display again, and it is not on it: "On screen" stood
            // there while it was asked where to.
            if covers, displays.isNowhere, !displays.hasNone, isShowing, !isPutAway { isPutAway = true }
        }
    }

    /// "Show again", beside what was taken off. false: it is being asked where
    /// to, and this is no answer to that. Taken for one, it filled the only
    /// display that was left, over whatever was worked in.
    func showAgain() -> Bool {
        guard displays.prompt == nil else { return false }
        answer(.move)
        return true
    }

    /// The answers to what is asked when a display went or came.
    enum DisplayAnswer { case move, black, leave }

    func answer(_ answer: DisplayAnswer) {
        let prompt = displays.prompt
        displays.prompt = nil
        switch answer {
        case .move:
            if case .found = prompt {
                displays.prompt = prompt
                displays.moveToFound()
            } else if prompt == .lost {
                // Not for "Show again": that is no answer to where.
                displays.stayOnWhatIsLeft()
            }
            isHiddenByOperator = false
            moveToTarget()
            if window.level == .window { screens.bringForward(Layers.room) }
        case .black:
            isShownFromBlack = false
            isBlackScreen = true
            silence()
            // Onto another projector if there is one. On the operator's own
            // display there is nothing to black out.
            if !displays.targetIsOperators { showOnTarget() }
        case .leave: break
        }
    }
}

// MARK: - Everything that can be shown

extension PresentationManager {
    /// The verses that → and ← go on from.
    var bibleLiveAnchor: BibleLiveAnchor? {
        if case .bible(let anchor, _) = nextContent.source { anchor } else { nil }
    }

    // MARK: Songs

    var liveSongID: UUID? { if case .song(let id, _) = nextContent.source { id } else { nil } }
    var liveSongVersionID: UUID? { if case .song(_, let version) = nextContent.source { version } else { nil } }

    func show(_ slide: SongSlide, of song: Song, version: SongVersion?) {
        put(LiveContent(.song(id: song.id, version: version?.id), SlideValues(slide, of: song, version: version)),
            history: .init(contentType: "song", sessionKey: song.chordKey, songKey: song.chordKey, songTitle: song.title,
                           versionName: version?.name ?? "", verseLabel: slide.part?.recorded ?? slide.label, slideIndex: slide.index))
    }

    /// Words with a title that belong to no song of the library.
    func showSongVerse(text: String, title: String, verseLabel: String, slideIndex: Int = 0, slideCount: Int = 1, sectionType: String = "",
                       lines: [SongLine] = []) {
        let key = HistoryStore.songKey(ccli: "", title: title, source: "")
        let slide = SlideValues(mainText: text, reference: title, subtitle: verseLabel, songLines: lines, sectionType: sectionType,
                                chordSong: key, slideIndex: slideIndex, slideCount: slideCount)
        put(LiveContent(.song(id: nil, version: nil), slide),
            history: .init(contentType: "song", sessionKey: key, songKey: key, songTitle: title, verseLabel: verseLabel, slideIndex: slideIndex))
    }

    /// The live song was edited, or is cut another way. The slide is found again
    /// as everywhere else: by rules of its own the output stood on another one
    /// than the session, and → left lines out.
    func refreshLiveSong(_ song: Song) {
        func corrected(_ content: LiveContent) -> LiveContent? {
            guard case .song(let id, let versionID) = content.source, id == song.id else { return nil }
            let version = versionID.flatMap { id in song.versions.first { $0.id == id } } ?? song.activeVersion
            let slides = SongSlideCache.slides(for: song, version: version)
            guard let place = slides.place(of: content.songSlide) else { return nil }
            return LiveContent(.song(id: song.id, version: version?.id), SlideValues(slides[place], of: song, version: version))
        }
        if let live = corrected(liveContent) { correct(live) }
        // Taken off the screen: it comes back with the words it has now.
        if let old = hidden, var new = corrected(old) {
            new.cue = old.cue
            hidden = new
        }
    }

    /// A file was written over these songs. The output stays as it is.
    func songsWereReplaced(_ songs: Set<UUID>) {
        func isOne(_ content: LiveContent?) -> Bool {
            if case .song(let id?, _) = content?.source { songs.contains(id) } else { false }
        }
        if isOne(liveContent) { liveContent.slide.place.forgetPart() }
        if isOne(staged?.content) { staged?.content.slide.place.forgetPart() }
        if isOne(correction) { correction?.slide.place.forgetPart() }
        if isOne(hidden) { hidden?.slide.place.forgetPart() }
    }

    // MARK: Slides of one's own

    var liveCustomSlideID: UUID? { if case .text(let slide) = nextContent.source { slide } else { nil } }

    func showCustomText(text: String, title: String, subtitle: String = "", slideIndex: Int = 0, slideCount: Int = 1, slideID: UUID? = nil,
                        brought: SlideExtras = .init()) {
        put(LiveContent(.text(slide: slideID), SlideValues(mainText: text, reference: title, subtitle: subtitle, notes: brought.notes, design: brought.design,
                                                           slideIndex: slideIndex, slideCount: slideCount)),
            history: .init(contentType: "custom", sessionKey: "custom:" + title, songTitle: title, slideIndex: slideIndex))
    }

    /// With {{…}} in it, the slide is shown once those are filled in: some come
    /// from the internet and take seconds. The task that does it, if any.
    @discardableResult
    func presentCustomSlide(title: String, subtitle: String = "", content: String, slideID: UUID? = nil, slideIndex: Int = 0, slideCount: Int = 1,
                            brought: SlideExtras = .init(), context: SlideTokenContext?) -> Task<Void, Never>? {
        guard !isFrozen else { return nil }
        guard let context, [title, subtitle, content].contains(where: SlideTemplate.containsTokens) else {
            showCustomText(text: content, title: title, subtitle: subtitle, slideIndex: slideIndex, slideCount: slideCount, slideID: slideID, brought: brought)
            return nil
        }
        let mine = nextRequest(), cue = cueBeingShown
        isResolvingSlide = true
        fillingSlide = (slideID, cue, slideIndex, slideCount)
        redressed = nil
        let task = Task { [weak self] in
            let filled = await SlideTokenResolver.resolveSlide(title: title, subtitle: subtitle, content: content, context: context)
            guard let self, request == mine else { return }
            // Done with, also where the output was frozen meanwhile: it counted
            // as on its way for good, and a later edit of it put it on.
            nextRequest()
            cueBeingShown = cue
            defer { cueBeingShown = nil }
            showCustomText(text: filled.content, title: filled.title, subtitle: filled.subtitle, slideIndex: slideIndex,
                           slideCount: slideCount, slideID: slideID, brought: newest(brought, of: slideID))
        }
        filling = task
        return task
    }

    /// The text of a slide was corrected, or its look. Where that slide is live,
    /// it waits as a corrected song does. Taken off the screen, it comes back
    /// corrected.
    func refreshLiveSlide(_ id: UUID, title: String, subtitle: String, content: String, brought: SlideExtras = .init(), context: SlideTokenContext?) {
        if let filling = fillingSlide, filling.slide == id {
            // Still on its way, with the words it had. It stays what was asked
            // for: a text of a service was shown as of none.
            cueBeingShown = filling.cue
            defer { cueBeingShown = nil }
            presentCustomSlide(title: title, subtitle: subtitle, content: content, slideID: id, slideIndex: filling.index, slideCount: filling.count,
                               brought: brought, context: context)
            return
        }
        func isOne(_ content: LiveContent?) -> Bool { if case .text(id)? = content?.source { true } else { false } }
        guard isOne(liveContent) || isOne(staged?.content) || isOne(hidden) else { return }
        // By another correction or another slide it is out of date, and not by
        // black or ⌘⎋: pressed to hide the mistake, they kept it there.
        correcting?.cancel()
        // The look of another slide that is still on its way stays.
        if redressed?.slide == id { redressed = nil }
        correcting = Task { [weak self] in
            var words = (title: title, subtitle: subtitle, content: content)
            if let context, [title, subtitle, content].contains(where: SlideTemplate.containsTokens) {
                let filled = await SlideTokenResolver.resolveSlide(title: title, subtitle: subtitle, content: content, context: context)
                words = (filled.title, filled.subtitle, filled.content)
            }
            guard let self, !Task.isCancelled else { return }
            let brought = newest(brought, of: id)
            func corrected(_ content: LiveContent) -> LiveContent {
                var content = content
                content.slide.mainText = words.content
                content.slide.reference = words.title
                content.slide.subtitle = words.subtitle
                (content.slide.design, content.slide.notes) = (brought.design, brought.notes)
                return content
            }
            if isOne(liveContent) { correct(corrected(liveContent)) }
            if let waiting = staged?.content, isOne(waiting) { staged?.content = corrected(waiting) }
            if let old = hidden, isOne(old) { hidden = corrected(old) }
        }
    }

    /// The slide that the text of a service was made from has another look or other
    /// notes. The text keeps its words, and they are not filled in again: the
    /// time in them would be another one.
    func refreshLiveSlide(_ id: UUID, brought: SlideExtras) {
        // Its text can be on its way at this moment, with the look it had.
        redressed = (id, brought)
        func isOne(_ content: LiveContent?) -> Bool { if case .text(id)? = content?.source { true } else { false } }
        func dressed(_ content: LiveContent) -> LiveContent {
            var content = content
            (content.slide.design, content.slide.notes) = (brought.design, brought.notes)
            return content
        }
        if isOne(liveContent) {
            let now = correction ?? liveContent, new = dressed(now)
            if new != now { correct(new) }
        }
        if let waiting = staged?.content, isOne(waiting) { staged?.content = dressed(waiting) }
        if let old = hidden, isOne(old) { hidden = dressed(old) }
    }

    private func newest(_ extras: SlideExtras, of slide: UUID?) -> SlideExtras {
        if let redressed, redressed.slide == slide { redressed.extras } else { extras }
    }

    // MARK: Photos, videos, documents

    /// The picture is read now, while the file may be opened. False when it
    /// cannot be. A video is played by `videoService`.
    @discardableResult
    func showMedia(_ kind: MediaKind, url: URL) -> Bool {
        guard !isFrozen else { return true }
        let image = kind == .image ? Photos.picture(at: url) : nil
        if kind == .image, image == nil { return false }
        put(LiveContent(kind == .video ? .video : .image, SlideValues(mediaKind: kind, url: url, image: image)), history: nil)
        return true
    }

    /// The PDF or PowerPoint file on the output and the page of it.
    var liveDocument: (url: URL, page: Int, count: Int)? {
        if case .document(let url, let page, let count) = nextContent.source { (url, page, count) } else { nil }
    }

    /// Its pages are its slides, those of PowerPoint once for each click. False
    /// when the file cannot be opened.
    @discardableResult
    func showDocument(url: URL, page: Int) -> Bool {
        guard !isFrozen else { return true }
        // A page is turned long after whoever opened the file closed it.
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        let contents = DocumentPages.contents(of: url), count = contents.pageCount, page = min(max(page, 0), max(count - 1, 0))
        guard count > 0, let image = DocumentPages.picture(url: url, page: page) else { return false }
        let sheet = contents.sheet(of: page) ?? page
        var slide = SlideValues(mediaKind: .document, url: url, image: image, page: sheet, pages: contents.sheets.count)
        slide.notes = contents.sheets[sheet].notes
        put(LiveContent(.document(url, page: page, count: count), slide), history: nil)
        if page + 1 < count { DocumentPages.prepare(url: url, page: page + 1) }
        return true
    }

    /// Stops at both ends: past the last page a document does not begin again.
    func turnDocumentPage(by pages: Int) {
        guard let (url, page, count) = liveDocument, (0..<count).contains(page + pages) else { return }
        showDocument(url: url, page: page + pages)
    }
}
