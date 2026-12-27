//
//  OutputDisplays.swift
//  TopPresenter
//
//  The displays, which of them the output is on, and what happens when one
//  comes or goes while people are watching.
//

import AppKit

/// A display the output can be on. It used to be a position in the list of
/// screens: unplugging one and plugging it in again, or a different order, made
/// the same number another display.
struct OutputDisplay: Identifiable, Equatable {
    /// The same when it is unplugged and connected again.
    let id: String
    var name = ""
    /// Where it is among the others, in points.
    var frame: CGRect
    var scale: CGFloat = 1
    /// Of the picture itself; zero when the display does not say.
    var millimetres = CGSize.zero

    /// When there is none.
    static let assumed = OutputDisplay(id: "", frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))

    var resolution: CGSize { CGSize(width: frame.width * scale, height: frame.height * scale) }
    var aspectRatio: CGFloat { frame.height > 0 ? frame.width / frame.height : 16.0 / 9.0 }

    var aspectRatioLabel: String {
        let known: [(String, CGFloat)] = [
            ("32:9", 32.0 / 9.0), ("21:9", 21.0 / 9.0), ("16:9", 16.0 / 9.0), ("16:10", 16.0 / 10.0),
            ("3:2", 3.0 / 2.0), ("4:3", 4.0 / 3.0), ("5:4", 5.0 / 4.0), ("1:1", 1.0),
        ]
        return known.first { abs(aspectRatio - $0.1) < 0.05 }?.0 ?? String(format: "%.2f:1", aspectRatio)
    }

    var pixelsPerInch: Int {
        millimetres.width > 0 ? Int((resolution.width / (millimetres.width / 25.4)).rounded()) : (scale > 1 ? 144 : 96)
    }
}

extension OutputDisplay {
    init(_ screen: NSScreen) {
        let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
        let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
        self.init(id: uuid.map { CFUUIDCreateString(nil, $0) as String } ?? "display-\(number)", name: screen.localizedName,
                  frame: screen.frame, scale: screen.backingScaleFactor, millimetres: CGDisplayScreenSize(number))
    }
}

/// Where the displays are read from. Tests have their own.
struct DisplaySource {
    var displays: () -> [OutputDisplay]
    /// The display with the app's own window.
    var operatorDisplay: () -> OutputDisplay.ID?

    static let system = DisplaySource(
        displays: { NSScreen.screens.map { OutputDisplay($0) } },
        operatorDisplay: {
            let window = NSApplication.shared.windows.first { $0.identifier?.rawValue.hasPrefix(WindowIdentifiers.main) == true }
            return (window?.screen ?? NSScreen.main).map { OutputDisplay($0).id }
        })
}

@Observable
final class OutputDisplays {
    /// When the display with the output goes, or another one comes.
    enum ChangeAction: String, CaseIterable {
        case ask, moveToAvailable, goBlack, doNothing
    }

    /// What the operator is asked.
    enum Prompt: Equatable {
        /// The display is gone and the output is hidden.
        case lost
        /// This one was connected while something is on the output.
        case found(OutputDisplay.ID)
    }

    /// What the window has to do after a change.
    enum Step: Equatable {
        /// Fill the display it belongs on; hidden or not, as it is.
        case place
        case placeAndShow
        case hide
        case hideAndBlack
        case stay
    }

    /// Those the output can go to: without the ones another screen is on.
    private(set) var all: [OutputDisplay]
    /// All that are plugged in.
    private(set) var plugged: [OutputDisplay]
    var prompt: Prompt?
    /// The display chosen in the toolbar or in Settings; nil: the external one,
    /// if there is any.
    var chosen: OutputDisplay.ID? {
        didSet {
            defaults.set(chosen, forKey: Self.chosenKey)
            release()
        }
    }
    var onChange: ChangeAction {
        didSet { defaults.set(onChange.rawValue, forKey: Self.actionKey) }
    }

    /// Where the output stays, or was moved, for as long as something is on it.
    private var heldOn: OutputDisplay.ID?
    /// Where the window is.
    private var placedOn: OutputDisplay.ID?
    /// The display the output was taken off by unplugging it.
    private var lost: OutputDisplay.ID?

    /// What the slides are drawn for. With no display for them it is the size of
    /// the last one there was, not of the display the app is on: a service made
    /// on a laptop was cut for the laptop and stood differently on the projector.
    var picture: OutputDisplay {
        guard hasNone else { return target }
        return OutputDisplay(id: "", frame: CGRect(origin: .zero, size: lastSize ?? OutputDisplay.assumed.frame.size))
    }
    private var lastSize: CGSize?

    @ObservationIgnored private let source: DisplaySource
    @ObservationIgnored private let taken: () -> Set<OutputDisplay.ID>
    @ObservationIgnored private let defaults: UserDefaults
    private static let chosenKey = "pm_outputDisplay"
    private static let actionKey = "pm_screenDisconnectAction"
    private static let sizeKey = "pm_lastOutputSize"

    init(source: DisplaySource, defaults: UserDefaults, taken: @escaping () -> Set<OutputDisplay.ID> = { [] }) {
        self.source = source
        self.defaults = defaults
        self.taken = taken
        let plugged = source.displays(), taken = taken()
        self.plugged = plugged
        all = plugged.filter { !taken.contains($0.id) }
        chosen = defaults.string(forKey: Self.chosenKey)
        onChange = defaults.string(forKey: Self.actionKey).flatMap(ChangeAction.init) ?? .ask
        if let size = defaults.string(forKey: Self.sizeKey).map(NSSizeFromString), size.width > 0, size.height > 0 { lastSize = size }
        lastOperators = source.operatorDisplay()
    }

    private func read() {
        let taken = taken()
        plugged = source.displays()
        all = plugged.filter { !taken.contains($0.id) }
    }

    /// The display with the app's own window.
    var operators: OutputDisplay.ID? {
        _ = lastOperators
        return source.operatorDisplay()
    }
    /// The window is asked where it is, and a view that did was not told when it
    /// was moved: "TopPresenter is on this display" stayed there.
    private var lastOperators: OutputDisplay.ID?

    /// Whether the app's window is on another display than when this was asked last.
    func appMoved() -> Bool {
        let now = source.operatorDisplay()
        guard now != lastOperators else { return false }
        lastOperators = now
        return true
    }
    /// Those with neither the app nor the output nor another screen on them.
    var free: [OutputDisplay] { all.filter { $0.id != operators && !hasRoom($0.id) } }
    /// The slides are kept in a window, and cover none of them.
    @ObservationIgnored var isInWindow: () -> Bool = { false }
    /// The slides are on it, or will be with the next one.
    func hasRoom(_ id: OutputDisplay.ID) -> Bool { !hasNone && !isInWindow() && id == target.id }

    /// Another screen took a display or gave one back. The output stays where it
    /// is: none was plugged in, so there is nothing to ask either.
    func shareAnew() -> Step {
        let hadNone = hasNone
        read()
        if all.count > 1 { mayCoverApp = false }
        if hadNone, !hasNone { return .placeAndShow }
        if let placedOn, connected(placedOn) != nil, placedOn != operators { heldOn = placedOn }
        return .place
    }

    private func connected(_ id: OutputDisplay.ID?) -> OutputDisplay? { id.flatMap { id in all.first { $0.id == id } } }

    /// Where the output belongs.
    var target: OutputDisplay { connected(heldOn) ?? connected(chosen) ?? all.last ?? .assumed }

    /// The output would cover the operator's own window: there is one display,
    /// or it is on the display the app is on.
    var targetIsOperators: Bool { all.count <= 1 || target.id == source.operatorDisplay() }

    /// The operator said that the output may cover the only display there is.
    private var mayCoverApp = false
    /// There is no display for the output: only the one the app is on, and nobody
    /// chose that one.
    var hasNone: Bool { all.count <= 1 && connected(chosen) == nil && !mayCoverApp }
    /// The answer to `.lost`: on the display that is left. Said while there are
    /// two, it was still in force when the projector was unplugged later, and
    /// the next slide covered the app.
    func stayOnWhatIsLeft() { mayCoverApp = all.count <= 1 }

    /// The window is where the output belongs.
    var isPlaced: Bool { placedOn == target.id }
    var isNowhere: Bool { placedOn == nil }
    /// The window fills `target` now. There is none for it: the one the app is
    /// on is not where it was. Held there when the projector came back, the next
    /// slide covered the app.
    func placed() {
        placedOn = hasNone ? nil : target.id
        guard !hasNone, target.frame.size != lastSize else { return }
        lastSize = target.frame.size
        defaults.set(NSStringFromSize(target.frame.size), forKey: Self.sizeKey)
    }

    /// The words were taken off, or nothing was on it when a display changed. It
    /// stays on the display it was held on, for as long as that is there: given
    /// up here, hiding the words moved the background to another screen, and
    /// the words came back on that one.
    ///
    /// Not on the display of the app, when there is another: the next slide
    /// covered the app there, with a projector connected.
    func emptied() {
        if connected(heldOn) == nil || (all.count > 1 && heldOn == source.operatorDisplay()) { heldOn = nil }
        lost = nil
        prompt = nil
    }

    /// Another one was chosen: nothing holds it any more.
    private func release() {
        mayCoverApp = false
        heldOn = nil
        lost = nil
        prompt = nil
    }

    /// A display came, went or changed its size. `isShowing`: something is on
    /// the output, black included. `wasUsed`: something was, and its background
    /// is there still.
    func update(isShowing: Bool, wasUsed: Bool = false) -> Step {
        let before = Set(all.map(\.id)), hadNone = hasNone
        read()
        if all.count > 1 { mayCoverApp = false }
        guard isShowing else {
            emptied()
            // With the words hidden, the background went to the display that was
            // connected last, and the words after it.
            if wasUsed, heldOn == nil, connected(chosen) == nil, let placedOn, connected(placedOn) != nil, placedOn != source.operatorDisplay(), !before.contains(target.id) { heldOn = placedOn }
            return .place
        }
        // The first one there is for the output. It was nowhere until now, so
        // there is nothing to ask and nothing to hold: held on the display of
        // the app, the next slide covered that, and the projector stayed empty.
        if hadNone, !hasNone, lost == nil {
            heldOn = nil
            return .placeAndShow
        }
        if case let .found(id)? = prompt, connected(id) == nil { prompt = nil }
        if let placedOn, connected(placedOn) == nil { return lose(placedOn) }
        if let lost, connected(lost) != nil {
            self.lost = nil
            return arrive(lost, isBack: true)
        }
        // Hidden since its display went: one unplugging is announced several
        // times. Another projector in its place is asked about.
        guard let placedOn else { return onChange == .ask && !hasNone && !before.contains(target.id) ? arrive(target.id, isBack: false) : .stay }
        if target.id == placedOn { return .place }
        guard before.contains(target.id) else { return arrive(target.id, isBack: false) }
        // None is new: they stand in another order.
        heldOn = placedOn
        return .place
    }

    private func lose(_ id: OutputDisplay.ID) -> Step {
        heldOn = nil
        lost = id
        // It is nowhere until it is placed again.
        placedOn = nil
        switch onChange {
        case .ask:
            // Asked first, with the output hidden. Moved to the display that is
            // left before asking, it covered the app and this very question.
            prompt = .lost
            return .hide
        case .moveToAvailable:
            stayOnWhatIsLeft()
            return .placeAndShow
        case .goBlack: return .hideAndBlack
        case .doNothing:
            stayOnWhatIsLeft()
            return .place
        }
    }

    /// `isBack`: the output was on it before.
    private func arrive(_ id: OutputDisplay.ID, isBack: Bool) -> Step {
        switch onChange {
        case .ask:
            // A running output is not taken away: everything stays until answered.
            heldOn = placedOn
            prompt = .found(id)
            return placedOn == nil ? .stay : .place
        case .moveToAvailable:
            // Its own display takes it back, and any projector does from the
            // display the app is on, whether the output had to go there or began
            // there. From a projector that is still there no other one takes it:
            // a second screen that was connected had the service, and the first
            // one the desktop.
            guard isBack || placedOn == source.operatorDisplay() else {
                heldOn = placedOn
                return .place
            }
            heldOn = id
            return .placeAndShow
        case .goBlack, .doNothing:
            // Another display does not concern the output; its own takes it back.
            heldOn = isBack ? id : placedOn
            return isBack && onChange == .goBlack ? .placeAndShow : .place
        }
    }

    /// The answer to `.found`.
    func moveToFound() {
        guard case let .found(id)? = prompt, connected(id) != nil else { return }
        heldOn = id
        prompt = nil
    }
}
