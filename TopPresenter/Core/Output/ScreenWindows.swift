//
//  ScreenWindows.swift
//  TopPresenter
//
//  The windows of the screens besides the Room. They are made here and not by
//  SwiftUI: that one opens them again after a start on whatever display it
//  likes, and in front of the app.
//

import AppKit

@MainActor
final class ScreenWindows: NSObject, NSWindowDelegate {
    private struct Made {
        let window: NSPanel
        let isOnDisplay: Bool
    }
    private var made: [OutputScreen.ID: Made] = [:]
    private let content: (OutputScreen.ID) -> NSView
    /// The operator closed the window of one.
    private let closed: (OutputScreen.ID) -> Void

    init(content: @escaping (OutputScreen.ID) -> NSView, closed: @escaping (OutputScreen.ID) -> Void) {
        self.content = content
        self.closed = closed
    }

    /// `displays`: those a screen may cover.
    func arrange(_ screens: [OutputScreen], on displays: [OutputDisplay], level: NSWindow.Level) {
        for id in made.keys where !screens.contains(where: { $0.id == id }) { close(id) }
        for screen in screens {
            switch screen.place {
            case .nowhere, .stream: close(screen.id)
            case .window:
                let window = window(of: screen, isOnDisplay: false)
                window.title = screen.name
                if !window.isVisible { window.orderFront(nil) }
            case .display(let id):
                // Unplugged: it waits, and is there again with the display.
                guard let display = displays.first(where: { $0.id == id }) else {
                    made[screen.id]?.window.orderOut(nil)
                    continue
                }
                let window = window(of: screen, isOnDisplay: true)
                window.level = level
                window.setFrame(display.frame, display: true)
                window.orderFrontRegardless()
            }
        }
    }

    private func close(_ id: OutputScreen.ID) {
        guard let window = made.removeValue(forKey: id)?.window else { return }
        window.delegate = nil
        window.close()
    }

    private func window(of screen: OutputScreen, isOnDisplay: Bool) -> NSPanel {
        if let known = made[screen.id], known.isOnDisplay == isOnDisplay { return known.window }
        close(screen.id)
        // Never the one with the keyboard: Space and the arrows belong to the
        // main window, wherever the last click was.
        let style: NSWindow.StyleMask = isOnDisplay ? [.borderless, .nonactivatingPanel] : [.titled, .closable, .resizable, .nonactivatingPanel]
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: style, backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("screen-\(screen.id.uuidString)")
        window.isReleasedWhenClosed = false
        window.becomesKeyOnlyIfNeeded = true
        window.hidesOnDeactivate = false
        window.isFloatingPanel = false
        window.backgroundColor = .black
        // One view deeper: as the window's own content an `NSHostingView` sets
        // its smallest size to nothing, and it could be made two points wide.
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 360)), picture = content(screen.id)
        picture.frame = holder.bounds
        picture.autoresizingMask = [.width, .height]
        holder.addSubview(picture)
        window.contentView = holder
        window.isExcludedFromWindowsMenu = isOnDisplay
        if isOnDisplay {
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        } else {
            window.level = .normal
            window.contentAspectRatio = NSSize(width: 16, height: 9)
            window.contentMinSize = NSSize(width: 320, height: 180)
            window.delegate = self
            window.center()
            // After the smallest size: one that was kept smaller gets that.
            window.setFrameAutosaveName("screen-\(screen.id.uuidString)")
        }
        made[screen.id] = Made(window: window, isOnDisplay: isOnDisplay)
        return window
    }

    /// By its red button. Not `windowWillClose`: when the app quits, the windows
    /// that are open then are to be there again.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let id = made.first(where: { $0.value.window === sender })?.key else { return true }
        made[id] = nil
        closed(id)
        return true
    }
}
