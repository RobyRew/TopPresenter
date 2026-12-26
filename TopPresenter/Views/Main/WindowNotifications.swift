//
//  WindowNotifications.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 11/06/2026.
//
//  Multi-window (tab) support plumbing:
//  - WindowReader: captures the hosting NSWindow and opts it into native tabbing
//  - onKeyWindowNotification: like onReceive, but only the KEY window reacts —
//    with multiple tabs open, a menu command or cross-view notification must act
//    once (in the frontmost tab), not once per window.
//  - PresentationCommandRouter: app-level singleton that handles OUTPUT commands
//    (black/freeze/clear/font size) exactly once, no matter how many tabs exist.
//

import SwiftUI
import AppKit

// MARK: - Window Reader

/// Captures the hosting NSWindow into a binding and enables native window tabbing
/// for the main control windows (File ▸ Filă Nouă ⌘T merges them as tabs).
struct WindowReader: NSViewRepresentable {
    @Binding var window: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let hostWindow = view.window else { return }
            window = hostWindow
            if hostWindow.identifier?.rawValue.hasPrefix(WindowIdentifiers.main) == true {
                hostWindow.tabbingMode = .preferred
                hostWindow.tabbingIdentifier = WindowIdentifiers.main
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if window == nil {
            DispatchQueue.main.async {
                window = nsView.window
            }
        }
    }
}

// MARK: - Key-Window Notification Gating

extension View {
    /// Like `.onReceive(NotificationCenter.default.publisher(for:))` but the
    /// action only fires when this view's window is the key window. Use for any
    /// notification handler that must run ONCE app-wide (menu commands, cross-view
    /// selection messages) now that multiple tabs host the same views.
    /// - Parameter underSheet: also deliver while a sheet attached to this
    ///   window is key. Off by default: ⌘1…⌘5 pressed over the song editor
    ///   switched module underneath it, which tore the editor down and undid
    ///   its edits, and ⌘I over the import sheet rebuilt the sheet empty.
    func onKeyWindowNotification(
        _ name: Notification.Name,
        underSheet: Bool = false,
        perform action: @escaping (Notification) -> Void
    ) -> some View {
        modifier(KeyWindowNotificationModifier(name: name, underSheet: underSheet, action: action))
    }
}

private struct KeyWindowNotificationModifier: ViewModifier {
    let name: Notification.Name
    var underSheet = false
    let action: (Notification) -> Void

    @State private var window: NSWindow?

    func body(content: Content) -> some View {
        content
            .background(WindowReader(window: $window))
            .onReceive(NotificationCenter.default.publisher(for: name)) { notification in
                guard isKey || comesForward() else { return }
                action(notification)
            }
    }

    /// Settings, an editor or nothing is in front: the main window that is the
    /// next one behind answers, in front of them. The commands stood in the menu
    /// and nobody heard them.
    private func comesForward() -> Bool {
        guard let window, NSApp.modalWindow == nil, MainWindows.key == nil, MainWindows.front === window else { return false }
        // The window of the stream has a chat of its own, and no output beside it.
        // Both turned, and this one jumped in front of it.
        if name == .toggleRightSide || name == .toggleChat, MainWindows.live != nil { return false }
        window.makeKeyAndOrderFront(nil)
        // With a sheet on it, it comes to the front and that is all: ⌘I put an
        // empty import in place of the one whose files were chosen.
        return underSheet || window.attachedSheet == nil
    }

    private var isKey: Bool {
        guard let window else { return false }
        if window === NSApp.keyWindow { return true }
        guard let key = NSApp.keyWindow else { return false }
        // A sheet on this window is key: ours only for a caller that asked.
        if key.sheetParent != nil { return underSheet && key.sheetParent === window }
        // A popover or other child window of this window is still "ours".
        return key.parent === window
    }
}

/// The windows with the library, among all of the app.
@MainActor
enum MainWindows {
    static func isOne(_ window: NSWindow?) -> Bool { window?.identifier?.rawValue.hasPrefix(WindowIdentifiers.main) == true }

    /// The one that is in front, itself or with a sheet or a popover on it.
    static var key: NSWindow? { inFront(isOne) }
    /// The window of the stream, if that is it.
    static var live: NSWindow? { inFront { $0?.identifier?.rawValue.hasPrefix(WindowIdentifiers.live) == true } }

    private static func inFront(_ isIt: (NSWindow?) -> Bool) -> NSWindow? {
        guard let key = NSApp.keyWindow else { return nil }
        return [key, key.sheetParent, key.parent].compactMap { $0 }.first(where: isIt)
    }

    static var front: NSWindow? {
        NSApp.orderedWindows.first { isOne($0) && $0.isVisible } ?? NSApp.windows.first { isOne($0) && $0.isMiniaturized }
    }
}

// MARK: - Presentation Command Router

/// Handles output-wide menu commands exactly once. These act on the shared
/// PresentationManager, so they must NOT be handled per-window: with three tabs
/// open, ⌘B toggling black three times would be a no-op (or worse).
@MainActor
final class PresentationCommandRouter {
    private var tokens: [any NSObjectProtocol] = []

    init(pm: PresentationManager, cues: Cues) {
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ handler: @escaping @MainActor () -> Void) {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                // queue: .main guarantees main-thread delivery; the observer
                // closure is typed nonisolated @Sendable, so assert isolation.
                MainActor.assumeIsolated(handler)
            })
        }

        // A key that is held down does it once: the words came and went at the
        // speed of the repeat.
        on(.toggleBlackScreen) { if !Self.isHeld { pm.toggleBlack() } }
        on(.toggleFreeze) { if !Self.isHeld { pm.toggleFreeze() } }
        on(.clearOutput) {
            guard !Self.isHeld else { return }
            // Where the menu has Escape before the window in front: pressed to close
            // the settings, a popover or the search, or to empty a field, it took
            // the words off the projector. macOS 15 does not ask the menu for
            // Escape alone; there it comes from `OutputKeys`.
            if let event = NSApp.currentEvent, event.type == .keyDown, let key = NSApp.keyWindow, Self.takesEscape(key) {
                // In the question about a display, the answer that moves nothing
                // has Return, and a button has one key.
                if pm.displays.prompt != nil, key.sheetParent != nil {
                    if !key.performKeyEquivalent(with: event) { pm.answer(.leave) }
                } else {
                    key.sendEvent(event)
                }
            } else {
                cues.toggleHidden()
            }
        }
        on(.endService) { cues.endService() }
        on(.startPresentation) {
            guard pm.window.exists else { return }
            guard pm.hasScreen || pm.displays.prompt != nil else {
                pm.answer(.move)
                // It is said in a main window.
                if MainWindows.key == nil { MainWindows.front?.makeKeyAndOrderFront(nil) }
                return AppNotices.shared.done(String(localized: "No second screen is connected", comment: "Notice — the output has no display"),
                                              String(localized: "To use this one, choose it in the menu “Room”.", comment: "Notice"))
            }
            pm.answer(.move)
        }
        // With the last main window closed there is none to come forward.
        for name in [Notification.Name.importFiles, .openFiles, .exportBible, .showKeyboardShortcuts, .openModule, .libraryAction, .quickSearch, .focusSearch, .toggleChat] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { note in
                nonisolated(unsafe) let note = note
                MainActor.assumeIsolated {
                    // It has a chat of its own.
                    if name == .toggleChat, MainWindows.live != nil { return }
                    guard let window = MainWindows.key ?? MainWindows.front else {
                        if note.userInfo?["again"] == nil { OpenFileRouter.openWindow(for: note) }
                        return
                    }
                    // Nobody takes it there; macOS beeps at this too.
                    guard window.attachedSheet != nil, name != .importFiles, name != .openFiles else { return }
                    // The import has a field of its own for ⌘L.
                    let request = note.object as? SearchRequest
                    Task { if request?.isTaken != true { NSSound.beep() } }
                }
            })
        }
        on(.hideOutput) { pm.hideOutputNow() }
        for (name, step) in Self.sizes {
            on(name) { if !Self.isSlideLook(NSApp.keyWindow) { pm.stepMainTextSize(by: step) } }
        }
    }

    /// The words on the screen larger, smaller, as they were. The window with the
    /// look of one slide answers for that slide.
    static let sizes: [(name: Notification.Name, step: Double?)] = [(.increaseFontSize, 2), (.decreaseFontSize, -2), (.resetFontSize, nil)]

    private static func isSlideLook(_ window: NSWindow?) -> Bool {
        [window, window?.parent, window?.sheetParent].contains { $0?.identifier?.rawValue.hasPrefix(WindowIdentifiers.slideLook) == true }
    }

    private static var isHeld: Bool { NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } == true }

    /// It closes this window or empties a field in it.
    static func takesEscape(_ window: NSWindow) -> Bool {
        let id = window.identifier?.rawValue ?? ""
        let isOurs = MainWindows.isOne(window) || id.hasPrefix(WindowIdentifiers.presentation) || id.hasPrefix(WindowIdentifiers.live)
        return !isOurs || (window.firstResponder as? NSText)?.isEditable == true
    }

    // isolated deinit (SE-0371): main-actor teardown may read the isolated tokens.
    isolated deinit {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }
}
