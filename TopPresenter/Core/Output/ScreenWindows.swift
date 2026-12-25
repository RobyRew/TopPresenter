//
//  ScreenWindows.swift
//  TopPresenter
//
//  The windows of the screens besides the Room, on their displays, and those of
//  single pictures: the Room, a screen or what is streamed, small over other
//  programs. They are made here and not by SwiftUI: that one opens them again
//  after a start on whatever display it likes, and in front of the app.
//

import AppKit
import SwiftUI

@MainActor
final class ScreenWindows: NSObject, NSWindowDelegate {
    /// A picture that is to be in a window of its own.
    struct Picture {
        var id: UUID
        var name: String
        var size: CGSize
        var staysOnTop: Bool
    }

    private var onDisplays: [OutputScreen.ID: NSPanel] = [:]
    private var pictures: [UUID: PicturePanel] = [:]
    /// nil: it fills a display and has nothing over it.
    private let content: (UUID, PicturePointer?) -> NSView
    /// The operator closed the window of one.
    private let closed: (UUID) -> Void
    /// Where new ones are put: the display the operator works on.
    private let desk: () -> NSScreen?

    init(content: @escaping (UUID, PicturePointer?) -> NSView, closed: @escaping (UUID) -> Void, desk: @escaping () -> NSScreen? = { MainWindows.front?.screen ?? .main }) {
        self.content = content
        self.closed = closed
        self.desk = desk
    }

    // MARK: - On displays

    var shown: [NSWindow] { onDisplays.values.filter(\.isVisible) }

    /// `displays`: those a screen may cover. `lay`: over or under what else is
    /// there. `bringUp`: one that is not seen yet.
    func arrange(_ screens: [OutputScreen], on displays: [OutputDisplay], lay: (NSWindow) -> Void, bringUp: (NSWindow) -> Void) {
        for id in onDisplays.keys where screens.first(where: { $0.id == id })?.display == nil { onDisplays.removeValue(forKey: id)?.close() }
        for screen in screens {
            guard let id = screen.display else { continue }
            // Unplugged: it waits, and is there again with the display.
            guard let display = displays.first(where: { $0.id == id }) else {
                onDisplays[screen.id]?.orderOut(nil)
                continue
            }
            let window = onDisplays[screen.id] ?? cover(for: screen.id)
            lay(window)
            window.setFrame(display.frame, display: true)
            bringUp(window)
        }
    }

    private func cover(for id: OutputScreen.ID) -> NSPanel {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.identifier = NSUserInterfaceItemIdentifier("screen-\(id.uuidString)")
        window.isReleasedWhenClosed = false
        window.becomesKeyOnlyIfNeeded = true
        window.hidesOnDeactivate = false
        window.isExcludedFromWindowsMenu = true
        window.backgroundColor = .black
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.contentView = Self.inside(NSView(), content(id, nil), window)
        onDisplays[id] = window
        return window
    }

    /// One view deeper: as the window's own content an `NSHostingView` sets its
    /// smallest size to nothing, and it could be made two points wide.
    fileprivate static func inside(_ holder: NSView, _ picture: NSView, _ window: NSWindow) -> NSView {
        holder.frame = NSRect(origin: .zero, size: window.contentRect(forFrameRect: window.frame).size)
        picture.frame = holder.bounds
        picture.autoresizingMask = [.width, .height]
        holder.addSubview(picture)
        return holder
    }

    // MARK: - In windows of their own

    func arrange(_ wanted: [Picture]) {
        for id in pictures.keys where !wanted.contains(where: { $0.id == id }) {
            guard let window = pictures.removeValue(forKey: id) else { continue }
            window.delegate = nil
            window.close()
        }
        for picture in wanted {
            let window = pictures[picture.id] ?? open(picture)
            window.title = picture.name
            window.keep(picture.size)
            window.stay(onTop: picture.staysOnTop)
            if !window.isVisible { window.orderFrontRegardless() }
        }
    }

    /// Under another window it counts as visible, and stays there.
    func bringForward(_ id: UUID) { pictures[id]?.orderFrontRegardless() }

    private func open(_ picture: Picture) -> PicturePanel {
        let window = PicturePanel(size: picture.size), name = "picture-\(picture.id.uuidString)"
        window.identifier = NSUserInterfaceItemIdentifier(name)
        window.delegate = self
        window.fill(with: content(picture.id, window.pointer))
        window.keep(picture.size)
        // Where it was the last time, unless that display is not there today.
        let hadPlace = window.setFrameUsingName(name)
        if hadPlace { window.fit() }
        if !hadPlace || !NSScreen.screens.contains(where: { $0.visibleFrame.intersection(window.frame).width >= 60 }) { place(window) }
        window.setFrameAutosaveName(name)
        pictures[picture.id] = window
        return window
    }

    /// All as high, from the right corner of the desk on, one beside the other.
    private func place(_ window: PicturePanel) {
        guard let room = desk()?.visibleFrame else { return }
        let gap = 16.0, taken = pictures.values.map(\.frame).filter { room.intersects($0) }
        let right = taken.filter { $0.minY < room.minY + 60 }.map(\.minX).min() ?? room.maxX
        let size = window.frame.size
        let x = right - gap - size.width
        window.setFrameOrigin(NSPoint(x: x >= room.minX ? x : room.maxX - gap - size.width, y: x >= room.minX ? room.minY + gap : room.midY))
    }

    /// By its button. Not `windowWillClose`: when the app quits, the windows
    /// that are open then are to be there again.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let id = pictures.first(where: { $0.value === sender })?.key else { return true }
        pictures[id] = nil
        closed(id)
        return true
    }
}

/// Whether the pointer is over a picture: only then does it have buttons.
@Observable
final class PicturePointer { var isOver = false }

/// Nothing but the picture, in its own proportions: moved by the picture itself,
/// made larger at its edges.
final class PicturePanel: NSPanel {
    let pointer = PicturePointer()
    private var proportions = CGSize.zero

    init(size: CGSize) {
        let height = 270.0, width = (height * size.width / max(size.height, 1)).rounded()
        // Never the one with the keyboard: Space and the arrows belong to the
        // main window, wherever the last click was.
        super.init(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        hidesOnDeactivate = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        backgroundColor = .black
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] { standardWindowButton(button)?.isHidden = true }
        standardWindowButton(.closeButton)?.isHidden = true
    }

    func fill(with picture: NSView) {
        contentView = ScreenWindows.inside(PictureHolder { [weak self] isOver in
            self?.pointer.isOver = isOver
            self?.standardWindowButton(.closeButton)?.isHidden = !isOver
        }, picture, self)
    }

    /// The projector was changed for one with another shape: as high as before.
    func keep(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != proportions else { return }
        proportions = size
        let shape = size.width / size.height
        contentAspectRatio = size
        contentMinSize = shape > 1 ? NSSize(width: (120 * shape).rounded(), height: 120) : NSSize(width: 120, height: (120 / shape).rounded())
        fit()
    }

    /// `setFrame` asks neither the proportions nor the smallest size: those are
    /// for the hand at the edge. The upper left corner stays.
    func fit() {
        let shape = proportions.width / proportions.height, height = max(frame.height, contentMinSize.height)
        let size = CGSize(width: (height * shape).rounded(), height: height)
        guard size != frame.size else { return }
        setFrame(NSRect(origin: NSPoint(x: frame.minX, y: frame.maxY - height), size: size), display: true)
    }

    /// Over the output too, wherever it is put.
    func stay(onTop isOnTop: Bool) {
        level = isOnTop ? NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1) : .normal
        collectionBehavior = isOnTop ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.fullScreenAuxiliary]
    }
}

private final class PictureHolder: NSView {
    private let pointed: (Bool) -> Void

    init(pointed: @escaping (Bool) -> Void) {
        self.pointed = pointed
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        // Always: the app is behind another one while people watch.
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { pointed(true) }
    override func mouseExited(with event: NSEvent) { pointed(false) }
}

/// The first click on a button in it counts, with another window in front too.
final class PictureHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
