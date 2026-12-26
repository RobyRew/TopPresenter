//
//  Typing.swift
//  TopPresenter
//
//  When a text field gives the keyboard back. macOS leaves it in the field that
//  had it last: a message was sent or a slide was written, "Show" was clicked,
//  and Space wrote a space into the field instead of showing the next slide.
//

import SwiftUI

/// In a window whose keys act on the output (`OutputKeys`) a field has the
/// keyboard while somebody types in it. A click anywhere else, Return and Escape
/// end that. What belongs to a field, or answers one of these by itself, is
/// marked with `typingArea`.
@MainActor
enum Typing {
    /// The text that has the keyboard of this window. While a popover is open, that
    /// is the one in the popover: a key pressed there comes to the window behind it.
    static func text(in window: NSWindow) -> NSText? {
        guard let text = window.firstResponder as? NSText, text.isEditable || text.isFieldEditor else { return nil }
        return text
    }

    private static let windows = NSHashTable<NSWindow>.weakObjects()

    /// The keys of this window act on the output.
    static func givesBack(in window: NSWindow) { windows.add(window) }

    private static let popovers = NSHashTable<NSPopover>.weakObjects()

    /// Escape closes it, and nothing behind it.
    static func hasPopover(over window: NSWindow) -> Bool {
        popovers.allObjects.contains { popover in
            popover.contentViewController?.view.window.map { sequence(first: $0, next: \.parent).contains(window) } == true
        }
    }

    /// Escape in a field that is empty already.
    static func closePopover() {
        guard let holder = NSApp.keyWindow.flatMap(text(in:))?.window else { return }
        popovers.allObjects.first { $0.contentViewController?.view.window === holder }?.performClose(nil)
    }

    // MARK: - What ends it

    private static var watching: [Any] = []

    /// Once, at the start of the app.
    static func watch() {
        guard watching.isEmpty else { return }
        if let events = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { event in
            guard let window = event.window else { return event }
            if event.type != .keyDown {
                // In full screen the bar with the buttons is a window of its own.
                if window.className == "NSToolbarFullScreenWindow", let page = window.parent {
                    if windows.contains(page), let text = text(in: page), text.window === page, TypingArea.around(text)?.answers.contains(.click) != true { page.makeFirstResponder(nil) }
                    return event
                }
                if isForWindow(event, window) { return event }
            }
            return see(event, in: window) ? nil : event
        }) { watching.append(events) }
        watching.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { cameBack = ProcessInfo.processInfo.systemUptime }
        })
        watching.append(NotificationCenter.default.addObserver(forName: NSPopover.willShowNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let popover = note.object as? NSPopover
            MainActor.assumeIsolated { popover.map(popovers.add) }
        })
        // Closed with the keyboard in a field of its own, a popover hands it to
        // the first field of the window behind.
        watching.append(NotificationCenter.default.addObserver(forName: NSPopover.willCloseNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let popover = note.object as? NSPopover
            MainActor.assumeIsolated {
                popovers.remove(popover)
                _ = popover?.contentViewController?.view.window?.makeFirstResponder(nil)
            }
        })
    }

    /// When the app came to the front last.
    private static var cameBack: TimeInterval = 0

    /// A click that comes back from another program, or moves the window, is for
    /// the window: whoever fetched a sentence there goes on writing. From one
    /// window of the app to another it is not, and not where it presses something
    /// at once: a verse and a slide can be dragged from behind.
    private static func isForWindow(_ click: NSEvent, _ window: NSWindow) -> Bool {
        let isBack = !NSApp.isActive || click.timestamp <= cameBack
        guard isBack || click.locationInWindow.y > window.contentLayoutRect.maxY else { return false }
        guard let hit = window.contentView?.superview?.hitTest(click.locationInWindow) else { return true }
        // A button in the bar does not move the window.
        return isBack ? !hit.acceptsFirstMouse(for: click) : hit.mouseDownCanMoveWindow
    }

    /// Before the event gets where it goes: what was typed is taken over, and
    /// another field that is clicked takes the keyboard itself. True: the event is
    /// used up.
    @discardableResult
    static func see(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard let text = text(in: window), text.window === window else { return false }
        let area = TypingArea.around(text), isOutput = windows.contains(window)
        guard event.type == .keyDown else {
            if area != nil || isOutput, area?.answers.contains(.click) != true, !isVisible(event.locationInWindow, in: area ?? field(of: text)) { window.makeFirstResponder(nil) }
            return false
        }
        let key: TypingArea.Keys? = switch event.keyCode {
        case 36, 76: .return
        case 53: .escape
        default: nil
        }
        guard let key, isOutput, event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]), area?.answers.contains(key) != true, !isComposing(text) else { return false }
        guard text.isFieldEditor else {
            // In a text of several lines Return is a line. To Escape it answers with
            // a list of words.
            if key == .escape { window.makeFirstResponder(nil) }
            return key == .escape
        }
        // The field has it first. One editor serves all fields of a window: with
        // another field behind it, the keyboard went on already.
        let field = field(of: text)
        Task { if window.firstResponder === text, self.field(of: text) === field { window.makeFirstResponder(nil) } }
        return false
    }

    /// Letters that are put together from several keys: Return and Escape are
    /// for those.
    private static func isComposing(_ text: NSText) -> Bool { (text as? NSTextView)?.hasMarkedText() == true }

    fileprivate static func field(of text: NSText) -> NSView {
        text.isFieldEditor ? text.delegate as? NSView ?? text : text.enclosingScrollView ?? text
    }

    /// What a view shows may be larger than the view: it does not clip.
    private static func isVisible(_ place: NSPoint, in view: NSView) -> Bool {
        view.convert(view.visibleRect.intersection(view.bounds), to: nil).contains(place)
    }
}

extension View {
    /// The field in here keeps the keyboard when something in here is clicked,
    /// and answers these itself.
    func typingArea(answers: TypingArea.Keys = []) -> some View { background(TypingArea(answers: answers)) }
}

struct TypingArea: NSViewRepresentable {
    struct Keys: OptionSet {
        let rawValue: Int
        static let `return` = Keys(rawValue: 1), escape = Keys(rawValue: 2)
        /// It keeps the keyboard until it is closed, wherever the click goes.
        static let click = Keys(rawValue: 4)
    }

    let answers: Keys

    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.answers = answers }

    /// The search lies over the fields of the page: the last that came counts.
    @MainActor static func around(_ text: NSText) -> Area? {
        let field = Typing.field(of: text), middle = field.convert(NSPoint(x: field.bounds.midX, y: field.bounds.midY), to: nil)
        return Area.shown.allObjects.filter { $0.window === text.window && $0.convert($0.bounds, to: nil).contains(middle) }.max { $0.place < $1.place }
    }

    final class Area: NSView {
        var answers: Keys = []
        fileprivate private(set) var place = 0
        fileprivate static let shown = NSHashTable<Area>.weakObjects()
        private static var last = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return Self.shown.remove(self) }
            Self.last += 1
            place = Self.last
            Self.shown.add(self)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
