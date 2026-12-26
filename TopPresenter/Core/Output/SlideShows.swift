//
//  SlideShows.swift
//  TopPresenter
//
//  The slides of other programs. "Just under PowerPoint" means over every other
//  window, and under the slides of PowerPoint for as long as it shows them:
//  whoever speaks starts their own slides, and with the last one what
//  TopPresenter shows is there again. Nobody touches anything for it.
//

import AppKit

// Written out for its `isolated deinit`: see `PresentationManager`.
@MainActor
final class SlideShows {
    /// What covers a display just now, among the windows of all programs.
    nonisolated struct Show: Equatable {
        var window: Int
        var level: Int
        /// Counted from the top of the first display, as macOS does for all
        /// programs together.
        var frame: CGRect
    }

    /// PowerPoint, Keynote under its old name and its new one, Impress.
    private static let programs = ["com.microsoft.Powerpoint", "com.apple.iWork.Keynote", "com.apple.Keynote", "org.libreoffice.script"]

    /// The windows that make way.
    private let windows: () -> [NSWindow]
    private var timer: Timer?
    private var tokens: [any NSObjectProtocol] = []

    init(windows: @escaping () -> [NSWindow]) { self.windows = windows }

    /// No program says that its slides begin: it is looked at twice a second,
    /// and at once when another program comes to the front.
    var isWatching: Bool {
        get { timer != nil }
        set {
            guard newValue != isWatching else { return }
            timer?.invalidate()
            timer = nil
            let center = NSWorkspace.shared.notificationCenter
            for token in tokens { center.removeObserver(token) }
            tokens = []
            guard newValue else { return }
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            tokens = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification].map {
                center.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
            }
            look()
        }
    }

    private static let own = OutputWindow.Level.floating.windowLevel

    private func look() {
        let windows = windows().filter(\.isVisible)
        guard !windows.isEmpty else { return }
        let (shows, order) = Self.running()
        for window in windows {
            guard let show = Self.over(Self.frame(of: window), among: shows) else {
                if window.level != Self.own {
                    window.level = Self.own
                    window.orderFrontRegardless()
                }
                continue
            }
            // Higher than ours it is in front by itself.
            guard show.level <= Self.own.rawValue else { continue }
            let isUnder = (order[window.windowNumber] ?? -1) > (order[show.window] ?? -1)
            if window.level.rawValue != show.level || !isUnder { put(window, under: show) }
        }
    }

    /// One that is not seen yet, where slides are shown just now. false: there
    /// are none, or they are in front of it by themselves.
    func putUnder(_ window: NSWindow) -> Bool {
        guard isWatching, let show = Self.over(Self.frame(of: window), among: Self.running().0), show.level <= Self.own.rawValue else { return false }
        put(window, under: show)
        return true
    }

    private func put(_ window: NSWindow, under show: Show) {
        window.level = NSWindow.Level(show.level)
        window.order(.below, relativeTo: show.window)
    }

    /// Counted as in `Show`.
    private static func frame(of window: NSWindow) -> CGRect {
        let frame = window.frame, top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
    }

    /// The one that covers all of a display: the window PowerPoint is worked in
    /// leaves the menu bar free.
    nonisolated static func over(_ frame: CGRect, among shows: [Show]) -> Show? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        return shows.first {
            let common = $0.frame.intersection(frame)
            return !common.isNull && common.width * common.height >= frame.width * frame.height * 0.99
        }
    }

    /// Their windows, and the place of every window from front to back.
    private static func running() -> ([Show], [Int: Int]) {
        let ids = Set(programs.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }.map(\.processIdentifier))
        guard !ids.isEmpty, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return ([], [:]) }
        var shows: [Show] = [], order: [Int: Int] = [:]
        for (place, info) in list.enumerated() {
            guard let number = info[kCGWindowNumber as String] as? Int else { continue }
            order[number] = place
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, ids.contains(owner), let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { continue }
            shows.append(Show(window: number, level: info[kCGWindowLayer as String] as? Int ?? 0, frame: frame))
        }
        return (shows, order)
    }

    isolated deinit { isWatching = false }
}
