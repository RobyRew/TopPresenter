//
//  OpenFileRouter.swift
//  TopPresenter
//
//  Double-clicking a TopPresenter file in Finder opens it here.
//
//  `.tptheme` and `.tpschedule` have been declared in Info.plist since they
//  existed, and double-clicking one did nothing at all: the declaration says
//  "this app owns the type", but nothing was listening for the open event.
//
//  THE TIMING PROBLEM, and why this buffers.
//
//  `application(_:open:)` fires as part of launch. On a COLD launch — the
//  common case, since the operator is double-clicking a file precisely because
//  the app is not running — it arrives before any window has a body, so posting
//  a notification then would shout into an empty room and the file would be
//  silently dropped. So URLs are held until a window says it is listening, and
//  delivered then. On a warm launch the window is already listening and the
//  buffer is drained immediately.
//

import AppKit
import SwiftUI

@MainActor
final class OpenFileRouter: NSObject, NSApplicationDelegate {

    // STATIC, and that matters: `@NSApplicationDelegateAdaptor` constructs its
    // own instance, so an instance-level buffer would be filled by the delegate
    // AppKit talks to and read from a different object entirely — the file
    // would vanish and the bug would look like "sometimes it just doesn't
    // open". Process-wide state is what this actually is.
    private static var pending: [URL] = []
    private static var isReady = false

    func application(_ application: NSApplication, open urls: [URL]) {
        Self.deliver(urls)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !RunningExports.isEmpty else { return .terminateNow }
        RunningExports.isQuitting = true
        return .terminateLater
    }

    /// Called once a window is up and listening for `.importFiles`.
    static func windowIsReady() {
        isReady = true
        flushSoon()
    }

    /// Hand the buffered files over a moment LATER, not now.
    ///
    /// A window answers `.importFiles` only once it knows which `NSWindow` it
    /// is in, and it learns that a turn of the main queue after it appears
    /// (`WindowReader`). Posting at the instant a new window became key
    /// reached a listener that did not know itself yet: the files left
    /// `pending`, nobody took them, and nothing imported. That is what
    /// happened to a file opened while only the output window was open.
    private static func flushSoon() {
        guard !pending.isEmpty, flush == nil else { return }
        flush = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            flush = nil
            let buffered = pending
            pending = []
            post(buffered)
        }
    }

    private static var flush: Task<Void, Never>?

    private static func deliver(_ urls: [URL]) {
        guard isReady else {
            pending.append(contentsOf: urls)
            return
        }
        post(urls)
    }

    private static func post(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        // Only the key window answers `.importFiles`. With none key (opened
        // with `open -g`, or the operator clicked elsewhere during launch) the
        // files were lost; they wait for the next window to become key.
        //
        // And only a main window with no sheet or alert over it: the listener
        // does not answer under a sheet, so a file opened from Finder while
        // the song editor, the shortcuts sheet or an alert was up was taken
        // out of `pending`, posted to nobody and lost. It waits until the
        // window is key again, which is what closing the sheet does.
        guard let key = NSApp.keyWindow, key.sheetParent == nil, key.attachedSheet == nil,
              key.identifier?.rawValue.hasPrefix(WindowIdentifiers.main) == true else {
            pending.append(contentsOf: urls)
            waitForKeyWindow()
            return
        }
        // Opened files go through the SAME sheet as a drop or a picked
        // selection — the operator sees what will happen before it happens,
        // and a file already in the library is recognised rather than doubled.
        NotificationCenter.default.post(name: .importFiles, object: nil, userInfo: ["urls": urls])
    }

    private static var keyObserver: NSObjectProtocol?

    private static func waitForKeyWindow() {
        guard keyObserver == nil else { return }
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                if let observer = keyObserver { NotificationCenter.default.removeObserver(observer) }
                keyObserver = nil
                flushSoon()
            }
        }
    }
}
