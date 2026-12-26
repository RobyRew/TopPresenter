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

    /// The files Finder hands over are taken here, before SwiftUI sees them.
    /// It opened a main window for every one of them, tabs nobody asked for,
    /// each with its own lists: eight pictures made eight, and the app stood
    /// still for seconds.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(openDocuments(_:reply:)),
                                                     forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEOpenDocuments))
    }

    @objc private func openDocuments(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let files = event.paramDescriptor(forKeyword: keyDirectObject) else { return }
        let listed = files.numberOfItems > 0 ? (1...files.numberOfItems).compactMap { files.atIndex($0)?.fileURLValue } : []
        Self.deliver(listed.isEmpty ? [files.fileURLValue].compactMap { $0 } : listed)
        Self.openWindowIfNone()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Self.deliver(urls)
        Self.openWindowIfNone()
    }

    /// Without a main window nobody takes the files: as after a click on the
    /// app in the Dock, one is made. At launch SwiftUI may be about to, so it is
    /// given longer.
    private static func openWindowIfNone() {
        Task { @MainActor in
            for _ in 0 ..< (isReady ? 3 : 15) {
                if hasWindow { return }
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard !hasWindow else { return }
            _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false)
        }
    }

    private static var hasWindow: Bool { MainWindows.front != nil }

    /// A command from the menu while there is no main window: it is given to the
    /// one that opens.
    static func openWindow(for command: Notification) {
        var info = command.userInfo ?? [:]
        info["again"] = true
        let name = command.name
        nonisolated(unsafe) let given = info, object = command.object
        openWindowIfNone()
        Task { @MainActor in
            for _ in 0 ..< 25 where MainWindows.key == nil { try? await Task.sleep(for: .milliseconds(200)) }
            // Its views have to be there to hear it.
            try? await Task.sleep(for: .milliseconds(300))
            NotificationCenter.default.post(name: name, object: object, userInfo: given)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if SongEditSession.hasUnsaved, !quitsWithoutSaving() { return .terminateCancel }
        let studio = StreamStudio.current
        if let studio, !studio.mayQuit() { return .terminateCancel }
        // The last question: its answer stops the job at once. Asked before the
        // stream, "Stay on the air" kept the app open with half an import.
        if let tasks = LibraryTaskRunner.ofApp, !tasks.mayQuit() { return .terminateCancel }
        guard studio?.isWorking == true || !RunningExports.isEmpty else { return .terminateNow }
        Task {
            await studio?.close()
            await RunningExports.finished()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func quitsWithoutSaving() -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "A song has changes that are not saved", comment: "Alert title — on quitting")
        alert.informativeText = String(localized: "It is open in the song editor.", comment: "Alert message — on quitting")
        alert.addButton(withTitle: String(localized: "Continuă editarea", comment: "Dialog button"))
        alert.addButton(withTitle: String(localized: "Quit Without Saving", comment: "Alert button")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// Called once a window is up and listening for `.openFiles`.
    static func windowIsReady() {
        isReady = true
        flushSoon()
    }

    /// Hand the buffered files over a moment LATER, not now.
    ///
    /// A window answers `.openFiles` only once it knows which `NSWindow` it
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
        // Only the key window answers `.openFiles`. With none key (opened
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
            // The song editor, the settings or the window of the stream is in
            // front. The file waited behind it without a word.
            if NSApp.isActive, NSApp.modalWindow == nil, MainWindows.key == nil, NSApp.keyWindow?.sheetParent == nil,
               let main = MainWindows.front, main.attachedSheet == nil {
                main.makeKeyAndOrderFront(nil)
            }
            return
        }
        // Songs, Bibles, slides and presentations are opened and stay out of the
        // library until the operator imports them; the rest goes through the
        // same sheet as a drop (`OpenedFiles.sort`).
        NotificationCenter.default.post(name: .openFiles, object: nil, userInfo: ["urls": urls])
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
