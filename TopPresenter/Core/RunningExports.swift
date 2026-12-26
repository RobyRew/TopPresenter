//
//  RunningExports.swift
//  TopPresenter
//
//  Files that are being written where the operator asked for them, and jobs of
//  the library. The app waits for these before it quits.
//

import Foundation

@MainActor
enum RunningExports {
    private static var count = 0
    static var isEmpty: Bool { count == 0 }

    /// Gives back what is to be called when it is done. A second time it does
    /// nothing.
    static func begin() -> () -> Void {
        count += 1
        var isDone = false
        return {
            guard !isDone else { return }
            isDone = true
            count -= 1
            guard count == 0 else { return }
            for each in waiting { each.resume() }
            waiting = []
        }
    }

    private static var waiting: [CheckedContinuation<Void, Never>] = []

    /// ⌘Q came and waits for them (`applicationShouldTerminate`).
    static func finished() async {
        guard count > 0 else { return }
        await withCheckedContinuation { waiting.append($0) }
    }
}
