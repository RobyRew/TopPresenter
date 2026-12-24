//
//  OutputWindow.swift
//  TopPresenter
//
//  The window the output is drawn in.
//

import AppKit

@Observable
final class OutputWindow {
    /// Above or below what else is on that display.
    enum Level: String, CaseIterable {
        case normal, floating, alwaysOnTop, behindDesktop

        var windowLevel: NSWindow.Level {
            switch self {
            case .normal: .normal
            case .floating: .floating
            case .alwaysOnTop: .statusBar
            case .behindDesktop: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
            }
        }
    }

    var level: Level {
        didSet {
            defaults.set(level.rawValue, forKey: Self.levelKey)
            window?.level = level.windowLevel
        }
    }

    /// Where to look for the window. The app's own list of windows is there once
    /// per process: a second `PresentationManager`, as every test has, hid and
    /// showed the window of the first.
    @ObservationIgnored private let windows: () -> [NSWindow]
    @ObservationIgnored private let defaults: UserDefaults
    private static let levelKey = "pm_windowLevel"

    init(defaults: UserDefaults, windows: @escaping () -> [NSWindow]) {
        self.windows = windows
        self.defaults = defaults
        level = defaults.string(forKey: Self.levelKey).flatMap(Level.init) ?? .alwaysOnTop
    }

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
        if !window.isVisible { window.orderFront(nil) }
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
        window.level = level.windowLevel
        window.styleMask = [.borderless]
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.ignoresMouseEvents = true
    }
}
