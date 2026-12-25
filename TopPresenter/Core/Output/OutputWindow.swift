//
//  OutputWindow.swift
//  TopPresenter
//
//  The window the output is drawn in.
//

import AppKit

@Observable
final class OutputWindow {
    /// Where the slides lie among everything else on that display. Kept under
    /// the names of earlier versions.
    enum Level: String, CaseIterable {
        case alwaysOnTop
        /// Over other windows, and under the slides of PowerPoint.
        case floating
        case normal
        case behindDesktop
        /// They cover no display: they are in a window that can be moved.
        case window

        var windowLevel: NSWindow.Level {
            switch self {
            // Over the menu bar too: every display has one of its own.
            case .alwaysOnTop, .floating, .window: .statusBar
            case .normal: .normal
            // Over the wallpaper with its icons and widgets, under every window.
            // One under the desktop it had the level of the wallpaper, and which
            // of the two was seen was left to chance.
            case .behindDesktop: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 20)
            }
        }

        /// In every space. Slides of PowerPoint that fill a display have a space
        /// of their own: what lies under them is not in it.
        var behavior: NSWindow.CollectionBehavior {
            self == .floating ? [.canJoinAllSpaces, .stationary] : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        }
    }

    var level: Level {
        didSet {
            defaults.set(level.rawValue, forKey: Self.levelKey)
            if level != .window {
                covering = level
                defaults.set(level.rawValue, forKey: Self.coveringKey)
            }
            if let window { lay(window) }
            watchSlideShows()
        }
    }
    /// Where those lie that cover a display. Kept in a window the Room covers
    /// none, and the other screens stay as they lay.
    @ObservationIgnored private var covering: Level

    /// The windows of the other screens lie as this one does.
    @ObservationIgnored var others: () -> [NSWindow] = { [] }
    @ObservationIgnored private lazy var slideShows = SlideShows { [weak self] in self.map { ($0.window.map { [$0] } ?? []) + $0.others() } ?? [] }

    func lay(_ window: NSWindow) {
        // Not over the slides of PowerPoint for the moment until they are seen.
        if covering != .floating || !slideShows.isWatching { window.level = covering.windowLevel }
        window.collectionBehavior = covering.behavior
    }

    /// Not in front of the slides of PowerPoint first and behind them half a
    /// second later.
    func bringUp(_ window: NSWindow) {
        if !window.isVisible, !slideShows.putUnder(window) { window.orderFrontRegardless() }
    }

    /// Where to look for the window. The app's own list of windows is there once
    /// per process: a second `PresentationManager`, as every test has, hid and
    /// showed the window of the first.
    @ObservationIgnored private let windows: () -> [NSWindow]
    @ObservationIgnored private let defaults: UserDefaults
    private static let levelKey = "pm_windowLevel", coveringKey = "pm_coveringLevel"

    init(defaults: UserDefaults, windows: @escaping () -> [NSWindow]) {
        self.windows = windows
        self.defaults = defaults
        let level = defaults.string(forKey: Self.levelKey).flatMap(Level.init) ?? .alwaysOnTop
        self.level = level
        covering = level != .window ? level : defaults.string(forKey: Self.coveringKey).flatMap(Level.init) ?? .alwaysOnTop
    }

    /// Not in tests: they have no other programs.
    func watchSlideShows() { slideShows.isWatching = covering == .floating }

    private var all: [NSWindow] { windows().filter { $0.identifier?.rawValue == WindowIdentifiers.presentation } }
    private var window: NSWindow? { all.first }

    var exists: Bool { window != nil }
    var isVisible: Bool { window?.isVisible ?? false }

    /// macOS may open the window of the last time again, besides the one opened
    /// at launch: the second lay over the output and nothing reached it.
    func closeDuplicates() {
        for extra in all.dropFirst() {
            extra.orderOut(nil)
            extra.close()
        }
    }

    /// `isSeen`: false until what comes onto it is there. The last picture it
    /// was hidden with is still in it.
    func show(isSeen: Bool = true) {
        closeDuplicates()
        guard let window else { return }
        window.alphaValue = isSeen ? 1 : 0
        bringUp(window)
    }

    func reveal() { window?.alphaValue = 1 }

    func hide() { window?.orderOut(nil) }

    func fill(_ display: OutputDisplay) {
        closeDuplicates()
        guard let window else { return }
        prepare(window)
        window.setFrame(display.frame, display: true, animate: false)
    }

    /// No frame and no colour of its own, out of the way of the pointer, in
    /// every space.
    func prepare(_ window: NSWindow) {
        window.identifier = NSUserInterfaceItemIdentifier(WindowIdentifiers.presentation)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.styleMask = [.borderless]
        lay(window)
        window.ignoresMouseEvents = true
    }
}
