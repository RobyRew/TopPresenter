//
//  RunningExports.swift
//  TopPresenter
//
//  Files that are being written where the operator asked for them. The app
//  waits for these before it quits.
//

import AppKit

@MainActor
enum RunningExports {
    private static var count = 0
    static var isEmpty: Bool { count == 0 }

    /// Gives back what is to be called when it is done, once.
    static func begin() -> () -> Void {
        count += 1
        return {
            count -= 1
            if count == 0, isQuitting { NSApp.reply(toApplicationShouldTerminate: true) }
        }
    }

    /// ⌘Q came and waits for them (`applicationShouldTerminate`).
    static var isQuitting = false
}
