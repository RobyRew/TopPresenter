//
//  SecondClick.swift
//  TopPresenter
//
//  For what goes away with the first click, as a card does when its song
//  opens: the second click would land on what took its place.
//

import AppKit

@MainActor
enum SecondClick {
    private static var monitor: Any?
    private static var turn = 0

    /// `perform` instead of the next click, when it makes this a double click.
    static func take(_ perform: @escaping @MainActor () -> Void) {
        stop()
        turn += 1
        let turn = turn
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            let isSecond = event.clickCount == 2
            MainActor.assumeIsolated {
                stop()
                if isSecond { perform() }
            }
            return isSecond ? nil : event
        }
        Task {
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            if turn == Self.turn { stop() }
        }
    }

    private static func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
