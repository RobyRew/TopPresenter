//
//  OutputScreens.swift
//  TopPresenter
//
//  The screens besides the Room: for the stage, the foyer, a second hall. The
//  service has one position, and a linked screen draws it with a look of its
//  own: words in the Room, words with chords and the next line on the stage. A
//  screen can also go on by itself, with slides of its own.
//

import AVFoundation
import SwiftUI

struct OutputScreen: Identifiable, Codable, Equatable {
    enum Place: Codable, Hashable {
        case nowhere
        /// Of earlier versions: a window is no place any more, but something every
        /// picture can have besides.
        case window
        case display(OutputDisplay.ID)
        /// No display: it is sent, or recorded.
        case stream(StreamShape)
    }

    var id = UUID()
    var name = ""
    var place = Place.nowhere
    /// By presenter. One that is missing is drawn as in the Room.
    var looks: [String: UUID] = [:]
    /// Black and hidden words in the Room do not reach it: singers who lose
    /// their chords in the middle of a song have nothing to go by.
    var keepsWords = false
    /// Seconds a slide stays while the screen goes on by itself; 0: until the
    /// operator goes on.
    var pace = 10.0
}

extension OutputScreen {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        place = (try? c.decode(Place.self, forKey: .place)) ?? .nowhere
        looks = (try? c.decode([String: UUID].self, forKey: .looks)) ?? [:]
        keepsWords = (try? c.decode(Bool.self, forKey: .keepsWords)) ?? false
        pace = (try? c.decode(Double.self, forKey: .pace)) ?? 10
    }

    var display: OutputDisplay.ID? { if case .display(let id) = place { id } else { nil } }
    var stream: StreamShape? { if case .stream(let shape) = place { shape } else { nil } }
}

@Observable
@MainActor
final class OutputScreens {
    typealias ID = OutputScreen.ID

    /// A slide that is on one screen only, and where it goes on from there.
    struct Own {
        var cue: Cue
        var slide: PresentationManager.SlideValues
        var look: PresentationManager.HeldLook?
        /// What it began with: after the last slide it is there again.
        var first: CueSource
        /// The pictures or slides it stands among.
        var row: [UUID]
        /// Those of it that were deleted since: the way on goes by their place.
        var gone: Set<UUID> = []
        /// Without sound: that of the Room is heard.
        var video: FilmPlayer?
    }

    /// What there is to draw on a screen.
    struct Shown {
        var look: SlideLook
        /// nil: nothing but the background.
        var slide: PresentationManager.SlideValues?
        var isBlack = false
        var player: AVPlayer?
    }

    @ObservationIgnored weak var pm: PresentationManager?
    /// The windows they are drawn in. Tests have none.
    @ObservationIgnored var windows: ScreenWindows?
    /// The slide after this one, in the same row; nil: that was the last.
    /// The last one: whether somebody pressed for it and it has to be right at
    /// once, also when a file has to be read for that.
    @ObservationIgnored var following: ((CueSource, Int, [UUID], Bool) -> Cue?)?
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "pm_screens"

    /// A picture in a window of its own: to look at it, over other programs, or
    /// for another program to take it. The Room's too.
    struct InWindow: Codable, Equatable {
        var isOpen = true
        var staysOnTop = true
    }
    private(set) var inWindows: [ID: InWindow] {
        didSet { if inWindows != oldValue, let data = try? JSONEncoder().encode(inWindows) { defaults.set(data, forKey: Self.windowsKey) } }
    }
    private static let windowsKey = "pm_pictureWindows"

    private(set) var all: [OutputScreen] {
        didSet { if all != oldValue, let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: Self.key) } }
    }
    private(set) var own: [ID: Own] = [:]
    /// Held by themselves, whatever the Room does.
    private(set) var black: Set<ID> = []
    private(set) var withoutWords: Set<ID> = []
    /// The looks of the linked ones, as they were when the slide was shown.
    private var worn: [ID: PresentationManager.HeldLook] = [:]
    @ObservationIgnored private var turning: [ID: Task<Void, Never>] = [:]
    /// Until the live data of its slide was read.
    private var waiting: [ID: Task<Void, Never>] = [:]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        var all = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([OutputScreen].self, from: $0) } ?? []
        var inWindows = defaults.data(forKey: Self.windowsKey).flatMap { try? JSONDecoder().decode([ID: InWindow].self, from: $0) } ?? [:]
        let old = all.indices.filter { all[$0].place == .window }
        for index in old {
            all[index].place = .nowhere
            if inWindows[all[index].id] == nil { inWindows[all[index].id] = InWindow(staysOnTop: false) }
        }
        // Written here: what is set in an `init` does not reach `didSet`, and a
        // window that was closed was there again after every start.
        if !old.isEmpty {
            if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: Self.key) }
            if let data = try? JSONEncoder().encode(inWindows) { defaults.set(data, forKey: Self.windowsKey) }
        }
        self.all = all
        self.inWindows = inWindows
    }

    subscript(id: ID) -> OutputScreen? { all.first { $0.id == id } }
    func stream(_ shape: StreamShape) -> OutputScreen? { all.first { $0.stream == shape } }
    func isLinked(_ id: ID) -> Bool { own[id] == nil }
    /// A slide of its own is on its way to it. Until then it looked as if nothing
    /// had been dropped on it, and "Link to the Room again" was not offered.
    func isWaiting(_ id: ID) -> Bool { waiting[id] != nil }
    var displaysInUse: Set<OutputDisplay.ID> { Set(all.compactMap(\.display)) }

    // MARK: - Which there are

    enum Kind: CaseIterable { case stage, room, foyer }

    /// On the first display that is free, else in a window: pressed with
    /// nothing to show for it, the button seemed to do nothing.
    @discardableResult
    func add(_ kind: Kind) -> OutputScreen {
        var screen = OutputScreen(name: unusedName(kind.name))
        if kind == .stage {
            screen.looks = Dictionary(uniqueKeysWithValues: PresentationManager.profileKeys.map { ($0, PresentationManager.stageLookID) })
            screen.keepsWords = true
        }
        if let free = pm?.displays.free.first { screen.place = .display(free.id) } else { inWindows[screen.id] = InWindow() }
        all.append(screen)
        dress()
        placesChanged()
        return screen
    }

    /// The picture that is streamed or recorded, made when it is needed first.
    @discardableResult
    func addStream(_ shape: StreamShape) -> OutputScreen {
        if let known = stream(shape) { return known }
        let screen = OutputScreen(name: shape.screenName, place: .stream(shape))
        all.append(screen)
        dress()
        return screen
    }

    private func unusedName(_ name: String) -> String {
        let names = Set(all.map(\.name))
        return names.contains(name) ? (2...).lazy.map { "\(name) \($0)" }.first { !names.contains($0) } ?? name : name
    }

    func remove(_ id: ID) {
        stopTurning(id)
        stopWaiting(id)
        own[id] = nil
        worn[id] = nil
        black.remove(id)
        withoutWords.remove(id)
        inWindows[id] = nil
        pm?.layers.forget(id)
        all.removeAll { $0.id == id }
        placesChanged()
    }

    func change(_ id: ID, _ change: (inout OutputScreen) -> Void) {
        guard let index = all.firstIndex(where: { $0.id == id }) else { return }
        var screen = all[index]
        change(&screen)
        guard screen != all[index] else { return }
        let old = all[index]
        // A display takes one screen: the other one gives it up.
        if let display = screen.display, display != old.display {
            for other in all.indices where other != index && all[other].display == display { all[other].place = .nowhere }
        }
        all[index] = screen
        if screen.place != old.place { placesChanged() } else if screen.name != old.name { arrange() }
        if screen.pace != old.pace, own[id] != nil { turnLater(id) }
    }

    /// The Room keeps off the displays that are taken here.
    private func placesChanged() {
        pm?.displaysSharedAnew()
        arrange()
    }

    /// Every window to its display.
    func arrange() {
        guard let pm, let windows else { return }
        windows.arrange(all, on: pm.displays.plugged.filter { $0.id != pm.displays.operators }, lay: pm.window.lay, bringUp: pm.window.bringUp)
        windows.arrange(pictures.compactMap { id in
            guard let inWindow = inWindows[id], inWindow.isOpen else { return nil }
            return ScreenWindows.Picture(id: id, name: name(of: id), size: size(of: id), staysOnTop: inWindow.staysOnTop)
        })
    }

    // MARK: - In windows of their own

    /// All there are: the Room, then the others.
    var pictures: [ID] { [Layers.room] + all.map(\.id) }
    /// Those whose window is opened and closed as one likes. Kept in a window,
    /// the Room has it for as long as it is on the screen: closed as one of
    /// these, nobody saw the slides, and "On screen" stood over them.
    var picturesToChoose: [ID] { pm?.window.level == .window ? all.map(\.id) : pictures }

    func name(of id: ID) -> String { self[id]?.name ?? String(localized: "Room", comment: "The main screen, that people look at") }

    private func size(of id: ID) -> CGSize { self[id].map(size) ?? pm?.displays.picture.frame.size ?? OutputDisplay.assumed.frame.size }

    func isInWindow(_ id: ID) -> Bool { inWindows[id]?.isOpen == true }
    /// As it was the last time it had a window.
    func staysOnTop(_ id: ID) -> Bool { inWindows[id]?.staysOnTop ?? true }

    /// `staysOnTop`: for one that never had a window.
    func setInWindow(_ id: ID, _ isOpen: Bool, staysOnTop: Bool = true) {
        guard isOpen != isInWindow(id) else { return }
        inWindows[id] = InWindow(isOpen: isOpen, staysOnTop: inWindows[id]?.staysOnTop ?? staysOnTop)
        arrange()
    }

    func bringForward(_ id: ID) { windows?.bringForward(id) }

    func setStaysOnTop(_ id: ID, _ isOnTop: Bool) {
        inWindows[id]?.staysOnTop = isOnTop
        arrange()
    }

    /// By the button of the window. The Room that was only there is off the
    /// screen with it: the slides do not jump onto a display for that.
    func windowWasClosed(_ id: ID) {
        inWindows[id]?.isOpen = false
        if id == Layers.room, pm?.window.level == .window { pm?.hideOutputNow() }
    }

    // MARK: - What they show

    func shown(on screen: OutputScreen) -> Shown? {
        guard let pm else { return nil }
        let isHidden = withoutWords.contains(screen.id), isBlack = black.contains(screen.id)
        if let own = own[screen.id] {
            return Shown(look: SlideLook(pm: pm, key: own.cue.key, held: own.look), slide: isHidden ? nil : own.slide,
                         isBlack: isBlack || own.cue.kind == .black, player: own.video?.drawn)
        }
        let live = pm.liveContent.isLive ? pm.liveContent : screen.keepsWords ? pm.hidden : nil
        let key = live.map { PresentationManager.contentKey(for: $0.contentType) } ?? pm.outputProfileKey
        return Shown(look: SlideLook(pm: pm, key: key, held: worn[screen.id] ?? pm.shownLook), slide: isHidden ? nil : live?.slide,
                     isBlack: isBlack || (pm.isBlackScreen && !screen.keepsWords), player: live?.source == .video ? pm.videoService?.player : nil)
    }

    /// Something of it can be seen: for the sign on its tile.
    func isShowing(_ screen: OutputScreen) -> Bool {
        if let shape = screen.stream { return pm?.isOnAir(shape) == true }
        guard screen.place != .nowhere || isInWindow(screen.id), let shown = shown(on: screen) else { return false }
        return shown.slide != nil && !shown.isBlack
    }

    /// The window of the app is on its display.
    func isCovered(_ screen: OutputScreen) -> Bool { screen.display != nil && screen.display == pm?.displays.operators }

    /// Its display is not plugged in, or the app is on it.
    func isMissing(_ screen: OutputScreen) -> Bool {
        guard let id = screen.display, let pm else { return false }
        return id == pm.displays.operators || !pm.displays.plugged.contains { $0.id == id }
    }

    /// The size it is drawn for. In a window it is that of the picture, as wide
    /// as the window is made.
    func size(of screen: OutputScreen) -> CGSize {
        if let shape = screen.stream { return size(of: shape) }
        return screen.display.flatMap { id in pm?.displays.plugged.first { $0.id == id } }?.frame.size ?? OutputDisplay.assumed.frame.size
    }

    /// The words of both are set for it, however many points are sent: a slide
    /// breaks its lines the same way in 720 lines as in 1080.
    func size(of shape: StreamShape) -> CGSize { shape == .wide ? CGSize(width: 1920, height: 1080) : CGSize(width: 1080, height: 1920) }

    // MARK: - The look of each

    /// nil: it is drawn as in the Room.
    private func payload(of screen: OutputScreen, _ key: String) -> PresentationManager.ThemePayload? {
        guard let id = screen.looks[key], var payload = pm?.theme(id)?.payload, let layout = payload.standalone(key) else { return nil }
        payload.profiles = [key: layout]
        return payload
    }

    private func look(of screen: OutputScreen, _ key: String) -> PresentationManager.HeldLook? {
        guard let pm, let payload = payload(of: screen, key) else { return nil }
        guard var held = worn[screen.id] ?? own[screen.id]?.look, held.payload == payload else { return pm.held(payload) }
        // The files behind it are open.
        held.chords = pm.chordSettings
        held.showsInterlinear = pm.showsInterlinear
        return held
    }

    /// The Room shows a slide: the linked ones draw it with the look they have
    /// now.
    func dress() {
        guard let pm, !all.isEmpty else { return }
        let key = pm.outputProfileKey
        var looks: [ID: PresentationManager.HeldLook] = [:]
        for screen in all where isLinked(screen.id) { looks[screen.id] = look(of: screen, key) }
        worn = looks
    }

    /// A linked one would look another way with the next slide.
    var isOutOfDate: Bool {
        guard let pm, pm.liveContent.isLive else { return false }
        return all.contains { isLinked($0.id) && payload(of: $0, pm.outputProfileKey) != worn[$0.id]?.payload }
    }

    /// The Room by a layer, or one that shows what the Room shows, has the number
    /// of the slide on it, or a box for the first or the last one.
    var tellsPlace: Bool {
        guard let pm else { return false }
        return pm.layers.layers(on: Layers.room).contains(where: \.tellsPlace) || all.contains {
            isLinked($0.id) && (SlideLook(pm: pm, key: pm.outputProfileKey, held: worn[$0.id] ?? pm.shownLook).tellsPlace || pm.layers.layers(on: $0.id).contains(where: \.tellsPlace))
        }
    }

    func setLook(_ look: UUID?, for key: String, on id: ID) { change(id) { $0.looks[key] = look } }

    // MARK: - Held by themselves

    func toggleBlack(_ id: ID) { if withAnimation(.easeInOut(duration: 0.2), { black.toggle(id) }) { dropWaiting(id) } }
    func toggleWords(_ id: ID) { if withAnimation(.easeInOut(duration: 0.2), { withoutWords.toggle(id) }) { dropWaiting(id) } }

    /// A slide that was on its way took the black off again when it came.
    private func dropWaiting(_ id: ID) {
        guard waiting[id] != nil else { return }
        stopWaiting(id)
        turnLater(id)
    }

    // MARK: - On its own

    /// `row`: the slides or pictures it stands among. With live data on its way it
    /// is shown when that is there, as in the Room.
    func show(_ cue: Cue, among row: [UUID] = [], on id: ID, first: CueSource? = nil, isByItself: Bool = false) {
        stopWaiting(id)
        guard Self.reading(cue) != nil else { return put(cue, among: row, on: id, first: first, isByItself: isByItself) }
        waiting[id] = Task { [weak self] in
            var cue = cue
            while let reading = Self.reading(cue) {
                await reading.value
                guard let self, !Task.isCancelled else { return }
                // It may have been deleted meanwhile.
                if let following {
                    guard let new = following(cue.source, 0, row, false) else {
                        self.waiting[id] = nil
                        return turnLater(id)
                    }
                    cue = new
                }
            }
            self?.waiting[id] = nil
            self?.put(cue, among: row, on: id, first: first, isByItself: isByItself)
        }
    }

    private static func reading(_ cue: Cue) -> Task<Void, Never>? {
        guard cue.key == "text" else { return nil }
        return FilledSlides.shared.reading(.init(title: cue.values.reference, subtitle: cue.values.subtitle, content: cue.values.mainText))
    }

    private func stopWaiting(_ id: ID) { waiting.removeValue(forKey: id)?.cancel() }

    /// The slides a screen of its own goes round in, after some were moved or
    /// added. It went on in the old order until they were put on it again.
    func reorder(_ row: [UUID], on id: ID) {
        guard var it = own[id] else { return }
        let old = it.row
        var row = row
        if case .slide(let first) = it.first, first == old.first(where: { !it.gone.contains($0) }), let new = row.first { it.first = .slide(new) }
        // The one it shows, or began with, was deleted. Without its place in the
        // row nothing came after it, and the screen stood still.
        it.gone = []
        for id in [it.first.ownID, it.cue.source.ownID].compactMap(\.self) where !row.contains(id) {
            guard let place = old.firstIndex(of: id) else { continue }
            let before = old[..<place].last { row.contains($0) }
            row.insert(id, at: before.flatMap { row.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
            it.gone.insert(id)
        }
        guard row != old || it.gone != own[id]?.gone else { return }
        it.row = row
        own[id] = it
    }

    private func put(_ cue: Cue, among row: [UUID], on id: ID, first: CueSource?, isByItself: Bool) {
        guard let screen = self[id], let pm, cue.kind != .sound else { return }
        var slide = cue.values
        slide.shownAt = .now
        let old = own[id]
        let video = slide.mediaKind == MediaKind.video.rawValue ? slide.mediaURL.map { FilmPlayer($0, repeats: false) } : nil
        video?.ready = { [weak self, weak video] _ in
            // On a screen that goes on by itself it comes round again and again.
            guard let self, let video, !video.isPlayable, let file = slide.mediaURL, refused.insert(file).inserted || !isByItself else { return }
            video.tellIfUnplayable()
        }
        video?.play()
        let new = Own(cue: cue, slide: slide, look: look(of: screen, cue.key) ?? pm.held(pm.currentLook(for: slide)), first: first ?? cue.source, row: row, gone: old?.row == row ? old?.gone ?? [] : [], video: video)
        withAnimation(.easeInOut(duration: SlideLook(pm: pm, key: cue.key, held: new.look).duration(of: old == nil ? .appear : .change))) {
            own[id] = new
            // Nobody asked for the next one of a screen that goes on by itself.
            if !isByItself {
                black.remove(id)
                withoutWords.remove(id)
            }
        }
        turnLater(id)
    }

    /// Back to the service, wherever that is by now.
    func link(_ id: ID) {
        stopWaiting(id)
        guard own[id] != nil else { return }
        stopTurning(id)
        withAnimation(.easeInOut(duration: 0.3)) {
            own[id] = nil
            dress()
        }
    }

    /// After the last one it begins again.
    func turn(_ id: ID, by step: Int = 1, isByItself: Bool = false) {
        // Not over the slide somebody has chosen, which is still on its way.
        guard let own = own[id], !isByItself || waiting[id] == nil else { return }
        guard let cue = cue(after: own, by: step, isPressed: !isByItself) else {
            // All of them were deleted: the next one that is written follows.
            if isByItself { turnLater(id) }
            return
        }
        // One picture alone stays: shown again and again, it faded every ten
        // seconds. So does a film alone, which is repeated.
        guard cue.source != own.cue.source else {
            if let video = own.video, !isByItself || video.hasEnded {
                video.seek(to: 0)
                video.play()
            }
            return turnLater(id)
        }
        show(cue, among: own.row, on: id, first: own.first, isByItself: isByItself)
    }

    private func cue(after own: Own, by step: Int = 1, isPressed: Bool = false) -> Cue? {
        if let next = following?(own.cue.source, step, own.row, isPressed) { return next }
        guard step > 0 else { return nil }
        // The first one may have been deleted: the one after it. The screen stood
        // still at the end of its row.
        return following?(own.first, 0, own.row, isPressed) ?? following?(own.first, 1, own.row, isPressed)
    }

    /// Films macOS does not know, that this was said of.
    @ObservationIgnored private var refused: Set<URL> = []

    private func stopTurning(_ id: ID) { turning.removeValue(forKey: id)?.cancel() }

    /// A video is shown to its end.
    private func turnLater(_ id: ID) {
        stopTurning(id)
        guard let own = own[id] else { return }
        let pace = self[id]?.pace ?? 0
        // Also a film that was taken out of the library since: nothing follows it.
        own.video?.repeats = pace > 0 && cue(after: own).map { $0.source == own.cue.source } ?? true
        guard pace > 0 else { return }
        // A passage that was put there is what is meant to stand there: it went
        // on through the whole book.
        if case .verses = own.cue.source { return }
        turning[id] = Task { [weak self] in
            await own.video?.loaded()
            let length = own.video?.length ?? 0
            try? await Task.sleep(for: .seconds(max(pace, length)))
            guard !Task.isCancelled else { return }
            // It may have been written again. Nobody waits for this one, so its
            // pages are counted away from the main thread.
            if own.slide.mediaKind == MediaKind.document.rawValue, let file = own.slide.mediaURL { _ = await DocumentPages.contents(ofFileAt: file) }
            if !Task.isCancelled { self?.turn(id, isByItself: true) }
        }
    }
}

extension StreamShape {
    var screenName: String {
        switch self {
        case .wide: String(localized: "Stream", comment: "The picture that is streamed")
        case .tall: String(localized: "Stream, upright", comment: "The picture that is streamed to phones, higher than wide")
        }
    }
    var name: String {
        switch self {
        case .wide: String(localized: "Wide", comment: "Shape of a stream, 16:9")
        case .tall: String(localized: "Upright", comment: "Shape of a stream, 9:16")
        }
    }
}

extension OutputScreens.Kind {
    var name: String {
        switch self {
        case .stage: String(localized: "Stage", comment: "A screen for those who sing and speak")
        case .room: String(localized: "Second room", comment: "A screen that shows the same as the first")
        case .foyer: String(localized: "Foyer", comment: "A screen outside the hall")
        }
    }
    var note: String {
        switch self {
        case .stage: String(localized: "Words with chords, the next line and the time", comment: "What a screen for the stage shows")
        case .room: String(localized: "The same as the Room", comment: "What a second screen shows")
        case .foyer: String(localized: "Like the Room, until you drop slides of its own on it", comment: "What a screen in the foyer shows")
        }
    }
    var systemImage: String {
        switch self {
        case .stage: "music.mic"
        case .room: "rectangle.on.rectangle"
        case .foyer: "arrow.triangle.branch"
        }
    }
}

private extension Set {
    /// In it afterwards.
    mutating func toggle(_ element: Element) -> Bool {
        if remove(element) != nil { return false }
        insert(element)
        return true
    }
}
