//
//  OutputKeys.swift
//  TopPresenter
//
//  The keys that show, step and hold, on every page and from a clicker in the
//  hand of the one who speaks: they act wherever the focus is, except in a
//  field that is being typed in.
//

import SwiftUI

struct OutputKeys: ViewModifier {
    @Environment(Cues.self) private var cues
    @Environment(PresentationManager.self) private var pm
    /// Not in the window of the stream, which has no page.
    @Environment(AppState.self) private var appState: AppState?
    let isSearching: Bool

    func body(content: Content) -> some View {
        content.background(KeyCatcher { event in !isSearching && handle(event) })
    }

    private func handle(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, event.keyCode == 124, let jump = cues.runner.answering({ cues.jump }) {
            cues.choose(jump.source)
            return true
        }
        // Up, down; these go on while they are held.
        if event.keyCode == 126 || event.keyCode == 125, modifiers.isEmpty || modifiers == .shift {
            guard let step = appState?.pageKeys.step else { return false }
            step(event.keyCode == 125 ? 1 : -1, modifiers == .shift)
            return true
        }
        if modifiers == .option, (123...126).contains(event.keyCode), let turn = appState?.pageKeys.turn {
            turn(event.keyCode == 124 || event.keyCode == 125 ? 1 : -1, event.keyCode > 124)
            return true
        }
        guard modifiers.isEmpty else { return false }
        let isLive = pm.nextContent.isLive || pm.hidden != nil || pm.isBlackScreen
        switch event.keyCode {
        // Space, return, enter, page down.
        case 49, 36, 76, 121: return act(event) { cues.showNext() }
        case 116: return act(event) { cues.showPreceding() }
        // Whoever prepares with nothing on the output does not put it there by
        // looking through the slides.
        case 124: return act(event) { isLive ? cues.showNext() : cues.moveChoice(by: 1) }
        case 123: return act(event) { isLive ? cues.showPreceding() : cues.moveChoice(by: -1) }
        // It stands in the menu beside "Hide text", but macOS 15 does not ask the
        // menu for Escape alone. With nothing to hide it is for macOS: a window
        // that fills the display gets smaller.
        case 53:
            guard isLive, let window = event.window, !PresentationCommandRouter.takesEscape(window), !Typing.hasPopover(over: window) else { return false }
            return act(event) { cues.toggleHidden() }
        // Backspace, delete.
        case 51, 117:
            guard let delete = appState?.pageKeys.delete else { return false }
            return act(event, delete)
        default: break
        }
        guard let key = event.charactersIgnoringModifiers?.lowercased(), key.count == 1 else { return false }
        switch key {
        case "b": return act(event) { pm.toggleBlack() }
        case "h": return act(event) { cues.toggleHidden() }
        case "f": return act(event) { pm.toggleFreeze() }
        default:
            guard let choosePart = appState?.pageKeys.choosePart, "cgp123456789".contains(key) else { return false }
            return event.isARepeat || choosePart(key)
        }
    }

    /// A key that is held down does it once: nobody runs through a song.
    private func act(_ event: NSEvent, _ action: () -> Void) -> Bool {
        if !event.isARepeat { action() }
        return true
    }
}

/// Keys of this window, before anything in it has them.
private struct KeyCatcher: NSViewRepresentable {
    /// True: it was one of ours.
    let handle: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.handle = handle }

    final class Catcher: NSView {
        var handle: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            window.map(Typing.givesBack)
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window, event.window === window, window.attachedSheet == nil, Typing.text(in: window) == nil,
                      handle?(event) == true else { return event }
                return nil
            }
        }

        private func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        isolated deinit { stop() }
    }
}
