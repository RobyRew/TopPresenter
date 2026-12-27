//
//  UISmokeTests.swift
//  TopPresenterTests
//
//  A remote control for the RUNNING app, from inside its own process: it takes
//  pictures of the app's windows and posts the mouse and key events an operator
//  produces. No unit test sees a button that does nothing or a sheet that never
//  opens; this does.
//
//  Opt-in: runs only when `TP_UI_DIR` names a folder. It reads commands from
//  `<dir>/cmd.txt` (one per line, tab-separated, appended while it runs) and
//  answers each in `<dir>/res-<n>.txt`, with pictures beside it. It acts on the
//  library of the app copy it runs in, so the copy gets its own bundle id.
//  `docs/UI-DRIVER.md` has the commands and the script that starts it.
//

import Testing
import AppKit
import AVFoundation
import CoreImage
import SwiftUI
import SwiftData
import Synchronization
@testable import TopPresenter

/// Writes down every stretch in which the main thread did not run.
///
/// Timing the answer to a command only shows the freezes of the actions that
/// were tried. This runs the whole session: a background thread asks the main
/// queue for a beat every 50 ms, and a beat that is over 250 ms late is a
/// freeze. Each one is a line in `stalls.log` — when, how long, during which
/// command, after which click or key, in which function — and the calls the main
/// thread was in are in `stall-<n>.txt`.
nonisolated final class FreezeRecorder: @unchecked Sendable {
    private let dir: URL
    private let lock = NSLock()
    private var lastBeat = DispatchTime.now().uptimeNanoseconds
    /// Asked for a beat and not answered yet.
    private var isAsked = false
    private var command = "(start)"
    private var event = ""
    private var eventAt = Date.distantPast

    init(dir: URL) { self.dir = dir }

    func note(command: String) {
        lock.withLock { self.command = command }
    }

    @MainActor func start() {
        // What a person did, too: the commands say nothing while somebody else
        // uses the copy. Which key is not written down.
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]) { [self] event in
            let place = event.locationInWindow, height = event.window?.contentView?.frame.height ?? 0
            let at = "\(Int(place.x)),\(Int(height - place.y)) in #\(event.windowNumber)"
            let text = switch event.type {
            case .keyDown: "key in #\(event.windowNumber)"
            case .scrollWheel: "scroll \(at)"
            case .leftMouseDragged: "drag \(at)"
            default: "click \(at)"
            }
            lock.withLock { self.event = text; eventAt = .now }
            return event
        }
        let stacks = MainThreadStacks()
        let thread = Thread { [self] in watch(stacks) }
        thread.name = "freeze-recorder"
        thread.start()
    }

    private func watch(_ stacks: MainThreadStacks) {
        var began: UInt64?, beganWall = Date(), about = "", number = 0
        let stamp = DateFormatter()
        stamp.dateFormat = "HH:mm:ss.SSS"
        while true {
            let ask = lock.withLock {
                defer { isAsked = true }
                return !isAsked
            }
            if ask {
                DispatchQueue.main.async { [self] in
                    lock.withLock { lastBeat = DispatchTime.now().uptimeNanoseconds; isAsked = false }
                }
            }
            usleep(stacks.count > 0 ? 10_000 : 50_000)
            let (beat, during, last, lastAt) = lock.withLock { (lastBeat, command, event, eventAt) }
            let now = DispatchTime.now().uptimeNanoseconds
            let late = now > beat ? (now - beat) / 1_000_000 : 0
            if late > 110 { stacks.take() }
            if late > 250 {
                if began == nil {
                    began = beat
                    beganWall = Date().addingTimeInterval(-Double(late) / 1000)
                    let before = beganWall.timeIntervalSince(lastAt)
                    about = during + "\t" + (before < 3 ? "\(last), \(Int(max(before, 0) * 1000)) ms before" : "-")
                }
            } else if late <= 110 {
                if let start = began {
                    let length = (beat > start ? beat - start : 0) / 1_000_000
                    number += 1
                    let (hot, tree) = stacks.report()
                    let head = "\(stamp.string(from: beganWall))\t\(length) ms\t\(about)"
                    try? (head + "\n" + tree).write(to: dir.appending(path: "stall-\(number).txt"), atomically: true, encoding: .utf8)
                    append("\(head)\t\(hot)\n")
                    began = nil
                }
                stacks.clear()
            }
        }
    }

    private func append(_ line: String) {
        let file = dir.appending(path: "stalls.log")
        if let handle = try? FileHandle(forWritingTo: file) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: file, atomically: true, encoding: .utf8)
        }
    }
}

/// The calls the main thread is in while it does not answer.
///
/// The tool `sample` takes half a second to begin; most freezes were over by
/// then, and it stops the app itself for as long as it reads. This halts the main
/// thread for some microseconds, every 10 ms. Between halt and release nothing
/// may ask for memory: the main thread may hold the lock of the allocator.
nonisolated final class MainThreadStacks: @unchecked Sendable {
    private static let deepest = 512, most = 1500
    private let frames = UnsafeMutablePointer<UInt>.allocate(capacity: deepest * most)
    private let depths = UnsafeMutablePointer<Int>.allocate(capacity: most)
    private(set) var count = 0
    private let thread: mach_port_t, bottom: UInt, top: UInt

    @MainActor init() {
        thread = pthread_mach_thread_np(pthread_self())
        top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        bottom = top - UInt(pthread_get_stacksize_np(pthread_self()))
        // Once without a halt, so that whatever is set up at the first call is.
        take(halts: false)
        count = 0
    }

    func clear() { count = 0 }

    func take(halts: Bool = true) {
        #if arch(arm64)
        guard count < Self.most else { return }
        let stack = frames + count * Self.deepest, address: UInt64 = 0x7FFF_FFFF_FFFF
        var state = arm_thread_state64_t(), depth = 0
        var size = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        if halts, thread_suspend(thread) != KERN_SUCCESS { return }
        let isRead = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(size)) { thread_get_state(thread, ARM_THREAD_STATE64, $0, &size) }
        } == KERN_SUCCESS
        if isRead {
            stack[0] = UInt(state.__pc & address)
            stack[1] = UInt(state.__lr & address)
            depth = 2
            var frame = UInt(state.__fp & address)
            while depth < Self.deepest, frame >= bottom, frame < top - 16, frame % 8 == 0, let record = UnsafePointer<UInt>(bitPattern: frame) {
                stack[depth] = record[1] & UInt(address)
                depth += 1
                let next = record[0] & UInt(address)
                guard next > frame else { break }
                frame = next
            }
        }
        if halts { thread_resume(thread) }
        depths[count] = depth
        if isRead { count += 1 }
        #endif
    }

    // MARK: What was read

    private final class Node { var count = 0; var inner: [String: Node] = [:] }
    private var names: [UInt: (name: String, isApp: Bool)] = [:]

    private func name(_ address: UInt) -> (name: String, isApp: Bool) {
        if let known = names[address] { return known }
        var info = Dl_info(), found = (name: "?", isApp: false)
        if dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0, let file = info.dli_fname {
            let image = String(cString: file).split(separator: "/").last.map(String.init) ?? ""
            var symbol = info.dli_sname.map { String(cString: $0) } ?? "?"
            if let plain = demangled(symbol, symbol.utf8.count, nil, nil, 0) { symbol = String(cString: plain); free(plain) }
            for word in ["TopPresenter.", "SwiftUI.", "Swift.", "Foundation."] { symbol = symbol.replacingOccurrences(of: word, with: "") }
            let isOwn = image.hasPrefix("TopPresenter") && !image.contains("Tests")
            let isWrapper = ["thunk", "partial apply", "$main", "main", "protocol witness"].contains { symbol.hasPrefix($0) || symbol.hasSuffix($0) }
            found = (symbol.prefix(170) + (isOwn ? "" : "  <\(image)>"), isOwn && !isWrapper)
        }
        names[address] = found
        return found
    }

    /// The function of the app in which most of the time went, and the tree: the
    /// app's own functions, outermost first, with the calls the last one was in.
    func report() -> (hot: String, tree: String) {
        guard count > 0 else { return ("-", "") }
        let root = Node()
        for index in 0..<count {
            let stack = (0..<depths[index]).filter { $0 != 1 }.map { name(frames[index * Self.deepest + $0]) }
            let path: [String] = if let own = stack.firstIndex(where: \.isApp) {
                stack[own...].reversed().filter(\.isApp).map(\.name) + stack[max(0, own - 5)..<own].reversed().map(\.name)
            } else {
                stack.prefix(14).reversed().map(\.name)
            }
            var node = root
            root.count += 1
            for step in path {
                let next = node.inner[step] ?? Node()
                node.inner[step] = next
                next.count += 1
                node = next
            }
        }
        var lines: [String] = []
        func write(_ node: Node, _ depth: Int) {
            for (name, inner) in node.inner.sorted(by: { $0.value.count > $1.value.count }) where inner.count * 100 >= count * 6 && depth < 60 {
                lines.append(String(repeating: " ", count: depth) + "\(inner.count * 100 / count)% " + name)
                write(inner, depth + 1)
            }
        }
        write(root, 0)
        var hot = "-", node = root
        while let (name, inner) = node.inner.max(by: { $0.value.count < $1.value.count }), inner.count * 2 >= count {
            if !name.hasSuffix(">") || hot == "-" { hot = "\(inner.count * 100 / count)% \(name)" }
            node = inner
        }
        return (hot, "\(count) stacks\n" + lines.joined(separator: "\n") + "\n")
    }
}

@_silgen_name("swift_demangle")
private nonisolated func demangled(_ name: UnsafePointer<CChar>?, _ length: Int, _ buffer: UnsafeMutablePointer<CChar>?,
                                   _ size: UnsafeMutablePointer<Int>?, _ flags: UInt32) -> UnsafeMutablePointer<CChar>?

@MainActor
enum UIRemote {

    // MARK: Windows

    static var visibleWindows: [NSWindow] {
        NSApp.windows.filter { $0.isVisible && $0.contentView != nil && $0.frame.width > 30 }
    }

    static func window(_ token: String) -> NSWindow? {
        if let n = Int(token) { return NSApp.windows.first { $0.windowNumber == n } }
        let main = NSApp.windows.first {
            ($0.identifier?.rawValue ?? "").hasPrefix(WindowIdentifiers.main) && $0.isVisible
        }
        switch token {
        case "main": return main
        case "sheet": return main?.attachedSheet ?? NSApp.windows.first { $0.isSheet && $0.isVisible }
        case "output":
            return NSApp.windows.first {
                ($0.identifier?.rawValue ?? "").hasPrefix(WindowIdentifiers.presentation) && $0.isVisible
            }
        default:
            // "top": the sheet when one is up, else the key window, else main.
            return main?.attachedSheet ?? NSApp.keyWindow ?? main
        }
    }

    static func describe(_ w: NSWindow) -> String {
        "#\(w.windowNumber) id=\(w.identifier?.rawValue ?? "-") title=\"\(w.title)\" "
        + "\(Int(w.frame.width))x\(Int(w.frame.height)) "
        + (w.isSheet ? "sheet " : "") + (w.isKeyWindow ? "key " : "")
        + "class=\(Swift.type(of: w))"
    }

    /// The window's frame view at one pixel per point, so picture coordinates
    /// are window coordinates (origin top-left).
    static func png(of window: NSWindow, scale: CGFloat = 1) -> Data? {
        guard let view = window.contentView?.superview ?? window.contentView else { return nil }
        let size = view.bounds.size
        guard size.width >= 1, size.height >= 1,
              let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        drawFilms(in: view, over: rep)
        return rep.representation(using: .png, properties: [:])
    }

    /// `cacheDisplay` leaves the layer black that shows a camera or the picture
    /// of the stream: what it shows at this moment is drawn in its place.
    private static func drawFilms(in root: NSView, over rep: NSBitmapImageRep) {
        guard let context = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return }
        func look(_ view: NSView) {
            guard !view.isHiddenOrHasHiddenAncestor else { return }
            for layer in [view.layer].compactMap(\.self) + (view.layer?.sublayers ?? []) {
                let picture: CIImage
                if let layer = layer as? AVSampleBufferDisplayLayer, let film = layer.sampleBufferRenderer.displayedPixelBuffer() { picture = CIImage(cvPixelBuffer: film) }
                // The video of the Room in another window.
                else if view is MirrorView, let contents = layer.contents, CFGetTypeID(contents as CFTypeRef) == IOSurfaceGetTypeID() { picture = CIImage(ioSurface: contents as! IOSurfaceRef) }
                else { continue }
                let place = root.convert(view.bounds, from: view)
                guard let image = CIContext().createCGImage(picture, from: picture.extent) else { continue }
                let whole = CGRect(x: place.minX, y: root.isFlipped ? root.bounds.height - place.maxY : place.minY, width: place.width, height: place.height)
                let scale = min(whole.width / picture.extent.width, whole.height / picture.extent.height), size = CGSize(width: picture.extent.width * scale, height: picture.extent.height * scale)
                context.saveGState()
                context.clip(to: whole.intersection(root.bounds))
                context.draw(image, in: CGRect(x: whole.midX - size.width / 2, y: whole.midY - size.height / 2, width: size.width, height: size.height))
                context.restoreGState()
            }
            view.subviews.forEach(look)
        }
        look(root)
    }

    // MARK: Events

    static func settle(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }

    static func mouse(_ type: NSEvent.EventType, _ window: NSWindow, _ point: CGPoint,
                      clicks: Int = 1, flags: NSEvent.ModifierFlags = []) -> NSEvent? {
        let location = CGPoint(x: point.x, y: window.frame.height - point.y)
        let pressing = type == .leftMouseDown || type == .rightMouseDown || type == .leftMouseDragged
        return NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: flags,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: clicks, pressure: pressing ? 1 : 0)
    }

    /// The view an event at `point` lands on.
    static func target(_ window: NSWindow, _ point: CGPoint) -> NSView? {
        guard let root = window.contentView?.superview ?? window.contentView else { return nil }
        let location = CGPoint(x: point.x, y: window.frame.height - point.y)
        return root.hitTest(location) ?? window.contentView
    }

    /// Events go straight to the view under the point, not through
    /// `NSApp.sendEvent`: a test host is rarely the active app, and a window
    /// that is not key spends the first click on becoming key.
    ///
    /// An AppKit control's `mouseDown` runs its own loop and takes the
    /// mouse-up from the queue; a SwiftUI view returns at once and wants
    /// `mouseUp` called. The up is queued first and delivered by hand only when
    /// nothing took it.
    @discardableResult
    static func click(_ window: NSWindow, _ point: CGPoint, count: Int = 1, right: Bool = false,
                      flags: NSEvent.ModifierFlags = [], toHitView: Bool = false) async -> String {
        var note = ""
        // The active app with this window key (or its sheet): the events take
        // the same road as an operator's, through the application's queue.
        if NSApp.isActive, !toHitView, window.isKeyWindow || window.attachedSheet == nil {
            if !window.isKeyWindow, window.canBecomeKey, window.attachedSheet == nil { window.makeKeyAndOrderFront(nil) }
            for i in 1...max(1, count) {
                guard let down = mouse(right ? .rightMouseDown : .leftMouseDown, window, point, clicks: i, flags: flags),
                      let up = mouse(right ? .rightMouseUp : .leftMouseUp, window, point, clicks: i, flags: flags)
                else { return "no event" }
                NSApp.postEvent(down, atStart: false)
                NSApp.postEvent(up, atStart: false)
                await settle(90)
            }
            return "posted to the app (\(target(window, point).map { "\(Swift.type(of: $0))" } ?? "-"))"
        }
        for i in 1...max(1, count) {
            guard let hit = target(window, point),
                  let down = mouse(right ? .rightMouseDown : .leftMouseDown, window, point, clicks: i, flags: flags),
                  let up = mouse(right ? .rightMouseUp : .leftMouseUp, window, point, clicks: i, flags: flags)
            else { return "no view at point" }
            // A row of a List: the table selects, as it does when the row's
            // own view lets the click pass up the responder chain.
            var view = hit
            if !toHitView, !(hit is NSControl) {
                var ancestor: NSView? = hit
                while let a = ancestor {
                    if a is NSTableView { view = a; break }
                    ancestor = a.superview
                }
            }
            if view.acceptsFirstResponder { window.makeFirstResponder(view) }
            NSApp.postEvent(up, atStart: false)
            if right { view.rightMouseDown(with: down) } else { view.mouseDown(with: down) }
            let mask: NSEvent.EventTypeMask = right ? .rightMouseUp : .leftMouseUp
            let leftOver = NSApp.nextEvent(matching: mask, until: .distantPast, inMode: .default, dequeue: true) != nil
            if leftOver {
                if right { view.rightMouseUp(with: up) } else { view.mouseUp(with: up) }
            }
            note = "\(Swift.type(of: view)) (\(leftOver ? "up delivered by hand" : "up taken by the control"))"
            await settle(70)
        }
        return note
    }

    /// Opens the menu under a point, says what is in it, and presses one of its
    /// items or closes it again. An open menu runs a loop of its own, in which the
    /// next command was never read: a timer in that loop reads and closes it.
    static func pop(_ window: NSWindow, _ point: CGPoint, right: Bool, press path: [String], picture file: URL) async -> String {
        var found: [String] = [], note = ""
        let opened = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { event in
            nonisolated(unsafe) let menu = event.object as? NSMenu
            MainActor.assumeIsolated {
                guard let menu, found.isEmpty else { return }
                found = ["(open)"]
                let look = Timer(timeInterval: 0.5, repeats: false) { _ in
                    MainActor.assumeIsolated {
                        if let shown = NSApp.windows.last(where: { $0.isVisible && "\(Swift.type(of: $0))".contains("Menu") }), let data = png(of: shown, scale: 2) { try? data.write(to: file) }
                        found = popLines(menu)
                        var level: NSMenu? = menu, chosen: (NSMenu, Int)?
                        for title in path {
                            guard let list = level, let place = list.items.firstIndex(where: { $0.title.caseInsensitiveCompare(title) == .orderedSame }) else { chosen = nil; note = "no item \"\(title)\""; break }
                            chosen = (list, place)
                            level = list.items[place].submenu
                            level?.update()
                        }
                        menu.cancelTrackingWithoutAnimation()
                        guard let (list, place) = chosen else { return }
                        guard list.items[place].isEnabled else { note = "it is disabled"; return }
                        note = "pressed"
                        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { list.performActionForItem(at: place) } }
                    }
                }
                RunLoop.main.add(look, forMode: .common)
            }
        }
        defer { NotificationCenter.default.removeObserver(opened) }
        let clicked = await click(window, point, right: right)
        await settle(1100)
        return found.isEmpty ? "no menu opened (\(clicked))" : (found + [note]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// `-` a line, `✓` ticked, `·` without a sign, `(off)` cannot be pressed.
    private static func popLines(_ menu: NSMenu, depth: Int = 0) -> [String] {
        menu.items.flatMap { item -> [String] in
            let indent = String(repeating: "  ", count: depth)
            guard !item.isSeparatorItem else { return [indent + "-"] }
            let name = item.title.isEmpty ? item.attributedTitle?.string ?? "" : item.title
            let line = indent + (item.state == .on ? "✓ " : "") + (item.image == nil ? "· " : "") + (name.isEmpty ? "(NO NAME)" : name) + (item.isEnabled ? "" : " (off)")
            guard let sub = item.submenu, depth < 2 else { return [line] }
            sub.update()
            return [line + " >"] + popLines(sub, depth: depth + 1)
        }
    }

    /// The chain of views under a point, deepest first.
    static func chain(_ window: NSWindow, _ point: CGPoint) -> String {
        var out: [String] = []
        var view = target(window, point)
        while let v = view, out.count < 12 {
            out.append("\(Swift.type(of: v)) \(Int(v.frame.width))x\(Int(v.frame.height))")
            view = v.superview
        }
        return out.joined(separator: " < ")
    }

    static func drag(_ window: NSWindow, from a: CGPoint, to b: CGPoint) async {
        guard let view = target(window, a), let down = mouse(.leftMouseDown, window, a),
              let up = mouse(.leftMouseUp, window, b) else { return }
        // Queued for a control that tracks the drag in its own loop.
        var queued: [NSEvent] = []
        for step in 1...8 {
            let t = CGFloat(step) / 8
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            if let move = mouse(.leftMouseDragged, window, p) { queued.append(move) }
        }
        queued.append(up)
        for event in queued { NSApp.postEvent(event, atStart: false) }
        view.mouseDown(with: down)
        while let left = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantPast,
                                         inMode: .default, dequeue: true) {
            if left.type == .leftMouseUp { view.mouseUp(with: left) } else { view.mouseDragged(with: left) }
            await settle(20)
        }
        await settle(80)
    }

    static func scroll(_ window: NSWindow, _ point: CGPoint, dy: Int32) {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                               wheel1: dy, wheel2: 0, wheel3: 0),
              let ns = NSEvent(cgEvent: cg) else { return }
        // A scroll event has no window of its own: hand it to the view under
        // the point, the way the window would.
        let location = CGPoint(x: point.x, y: window.frame.height - point.y)
        let root = window.contentView?.superview ?? window.contentView
        let target = root?.hitTest(root?.convert(location, from: nil) ?? location)
        (target ?? window.contentView)?.scrollWheel(with: ns)
    }

    static let keyCodes: [String: UInt16] = [
        "return": 36, "enter": 76, "tab": 48, "space": 49, "delete": 51, "escape": 53,
        "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119,
        "pageup": 116, "pagedown": 121, "forwarddelete": 117,
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
        "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, ",": 43, ".": 47,
        "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
    ]
    static let keyCharacters: [String: String] = [
        "return": "\r", "enter": "\u{3}", "tab": "\t", "space": " ", "delete": "\u{7F}",
        "escape": "\u{1B}", "left": "\u{F702}", "right": "\u{F703}", "down": "\u{F701}",
        "up": "\u{F700}", "home": "\u{F729}", "end": "\u{F72B}", "pageup": "\u{F72C}",
        "pagedown": "\u{F72D}", "forwarddelete": "\u{F728}",
    ]

    /// "cmd+shift+s", "return", "down".
    static func key(_ combo: String, in window: NSWindow?) async -> String {
        var flags: NSEvent.ModifierFlags = []
        var name = ""
        for part in combo.lowercased().split(separator: "+").map(String.init) {
            switch part {
            case "cmd": flags.insert(.command)
            case "shift": flags.insert(.shift)
            case "alt", "opt": flags.insert(.option)
            case "ctrl": flags.insert(.control)
            default: name = part
            }
        }
        guard let code = keyCodes[name] else { return "unknown key \(name)" }
        // A keyboard sends "K" for ⇧⌘K: with "k" the menu took it for ⌘K.
        let chars = keyCharacters[name] ?? name
        guard let window = window ?? NSApp.keyWindow else { return "no window" }
        func event(_ type: NSEvent.EventType) -> NSEvent? {
            NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: chars, charactersIgnoringModifiers: flags.contains(.shift) ? chars.uppercased() : chars, isARepeat: false, keyCode: code)
        }
        guard let down = event(.keyDown), let up = event(.keyUp) else { return "no event" }
        var handledBy = "first responder"
        if NSApp.isActive, window.isKeyWindow {
            NSApp.postEvent(down, atStart: false)
            NSApp.postEvent(up, atStart: false)
            handledBy = "the app's queue"
        } else if !flags.intersection([.command, .control]).isEmpty {
            // A shortcut: the window's views first, then the menu bar.
            if window.performKeyEquivalent(with: down) { handledBy = "window key equivalent" }
            else if NSApp.mainMenu?.performKeyEquivalent(with: down) == true { handledBy = "menu key equivalent" }
            else {
                (window.firstResponder ?? window).keyDown(with: down)
                handledBy = "first responder (no key equivalent took it)"
            }
        } else {
            (window.firstResponder ?? window).keyDown(with: down)
            (window.firstResponder ?? window).keyUp(with: up)
        }
        await settle(120)
        return "key \(combo) → \(handledBy) in #\(window.windowNumber) (\(String(describing: window.firstResponder.map { Swift.type(of: $0) })))"
    }

    static func typeText(_ text: String, in window: NSWindow?) -> String {
        guard let window = window ?? NSApp.keyWindow else { return "no window" }
        if let editor = window.firstResponder as? NSTextView {
            editor.insertText(text, replacementRange: editor.selectedRange())
            return "typed \(text.count) characters into \(Swift.type(of: editor))"
        }
        return "first responder takes no text: \(String(describing: window.firstResponder.map { Swift.type(of: $0) }))"
    }

    // MARK: Menus

    static func menuLines(_ menu: NSMenu, depth: Int = 0, into out: inout [String]) {
        menu.update()
        for item in menu.items where !item.isSeparatorItem {
            let key = item.keyEquivalent.isEmpty ? "" : "  [\(item.keyEquivalent)]"
            out.append(String(repeating: "  ", count: depth) + item.title
                       + (item.isEnabled ? "" : " (disabled)") + key)
            if let sub = item.submenu, depth < 2 { menuLines(sub, depth: depth + 1, into: &out) }
        }
    }

    static func pressMenu(_ path: [String]) -> String {
        guard var menu = NSApp.mainMenu else { return "no main menu" }
        for (i, title) in path.enumerated() {
            menu.update()
            guard let index = menu.items.firstIndex(where: {
                $0.title.caseInsensitiveCompare(title) == .orderedSame
            }) else {
                return "no item \"\(title)\" in: " + menu.items.map(\.title).filter { !$0.isEmpty }.joined(separator: " | ")
            }
            let item = menu.items[index]
            if i == path.count - 1 {
                guard item.isEnabled else { return "\"\(title)\" is disabled" }
                // From the run loop, as a click does. From here it ran inside the
                // main queue, and a question (`runModal`) held all of it up.
                nonisolated(unsafe) let last = menu
                RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { last.performActionForItem(at: index) } }
                return "pressed " + path.joined(separator: " > ")
            }
            guard let sub = item.submenu else { return "\"\(title)\" has no submenu" }
            menu = sub
        }
        return "empty path"
    }

    // MARK: Library facts

    static func facts(_ what: String) -> String {
        let context = ModelContext(TopPresenterApp.container)
        var out: [String] = []
        func count<T: PersistentModel>(_ type: T.Type) -> Int {
            (try? context.fetchCount(FetchDescriptor<T>())) ?? -1
        }
        if what == "n" {
            // Two cheap counts, for polling an import: counting every table
            // of a 1.7-million-verse store takes half a second by itself.
            out.append("songs \(count(Song.self)) · bibles \(count(BibleModule.self))")
        } else if what == "counts" || what.isEmpty {
            out.append("songs \(count(Song.self)) · versions \(count(SongVersion.self)) · sections \(count(SongSection.self)) · verses(cache) \(count(SongVerse.self))")
            out.append("bibles \(count(BibleModule.self)) · books \(count(BibleBook.self)) · bible verses \(count(BibleVerse.self))")
            out.append("collections \(count(SongCollection.self)) · sessions \(count(ServiceSchedule.self)) · media \(count(MediaItem.self))")
        } else if what == "songs" {
            var d = FetchDescriptor<Song>(sortBy: [SortDescriptor(\.title)])
            d.fetchLimit = 60
            for s in (try? context.fetch(d)) ?? [] {
                out.append("\(s.title) | nr \(s.songNumber) | author \(s.author) | versions \(s.versions.count) | cache \(s.verses.count) | collection \(s.collection?.name ?? "-")")
            }
        } else if what.hasPrefix("song:") {
            let title = String(what.dropFirst(5))
            let d = FetchDescriptor<Song>(predicate: #Predicate { $0.title == title })
            for s in (try? context.fetch(d)) ?? [] {
                out.append("SONG \(s.title) | id \(s.id) | author \(s.author) | key \(s.key) | searchText \(s.searchText.prefix(160))")
                for v in s.sortedVersions {
                    out.append("  VERSION \(v.name) lang=\(v.language) original=\(v.id.uuidString == s.originalVersionID) sections=\(v.sections.count)")
                    for sec in v.sortedSections {
                        out.append("    [\(sec.label)|\(sec.type)] " + sec.plainText.replacingOccurrences(of: "\n", with: " / ").prefix(120))
                    }
                }
                out.append("  CACHE " + s.sortedVerses.map { "[\($0.label)] " + $0.text.replacingOccurrences(of: "\n", with: " / ").prefix(50) }.joined(separator: " ‖ "))
            }
            if out.isEmpty { out.append("no song titled \(title)") }
        } else if what == "bibles" {
            for m in (try? context.fetch(FetchDescriptor<BibleModule>())) ?? [] {
                out.append("\(m.name) | \(m.abbreviation) | lang \(m.language) | books \(m.books.count)")
            }
        } else if what.hasPrefix("verseindex") {
            // The verse index of one Bible, built the way the app builds it:
            // `verseindex:<abbreviation>` (first module when none is given).
            let wanted = what.contains(":") ? String(what.split(separator: ":", maxSplits: 1)[1]) : ""
            let modules = (try? context.fetch(FetchDescriptor<BibleModule>())) ?? []
            guard let module = modules.first(where: { wanted.isEmpty || $0.abbreviation == wanted }) else {
                return "no module \(wanted)"
            }
            let moduleID = module.id
            out.append("module \(module.abbreviation) | \(module.name) | id \(moduleID) | books \(module.books.count)")
            let stamp = VerseIndexCache.stamp(moduleID: moduleID, in: context)
            out.append("stamp \(String(describing: stamp))")
            if let stamp {
                let cached = VerseIndexCache.load(moduleID: moduleID, stamp: stamp)
                out.append("disk cache: \(cached.map { "\($0.verses.count) verses, \($0.books.count) books" } ?? "none")")
            }
            let clock = ContinuousClock()
            var built = "nil"
            let elapsed = clock.measure {
                do {
                    if let payload = try SearchIndexBuilder.buildVersesFromColumns(
                        moduleID: moduleID, container: TopPresenterApp.container) {
                        built = "\(payload.verses.count) verses, \(payload.books.count) books, \(payload.tokens.tokens.count) tokens"
                    }
                } catch {
                    built = "THREW \(error)"
                }
            }
            out.append("from columns: \(built) in \(elapsed)")
        } else if what == "sessions" {
            for s in (try? context.fetch(FetchDescriptor<ServiceSchedule>())) ?? [] {
                out.append("\(s.name) | items \(s.items.count): " + s.sortedItems.map { "\($0.itemType):\($0.title)" }.joined(separator: ", "))
            }
        } else {
            out.append("unknown: counts | songs | song:<title> | bibles | sessions")
        }
        return out.joined(separator: "\n")
    }

    // MARK: Commands

    static func execute(_ line: String, index: Int, dir: URL) async -> String {
        let parts = line.components(separatedBy: "\t")
        let verb = parts[0]
        func arg(_ i: Int) -> String { parts.count > i ? parts[i] : "" }
        func number(_ i: Int) -> CGFloat { CGFloat(Double(arg(i)) ?? 0) }

        switch verb {
        case "shot":
            var out: [String] = []
            for w in visibleWindows {
                let wide = w.frame.width > 1500
                let name = "shot-\(index)-\(w.windowNumber).png"
                if let data = png(of: w, scale: Double(arg(1)).map { CGFloat($0) } ?? (wide ? 0.5 : 1)) {
                    try? data.write(to: dir.appending(path: name))
                    out.append(describe(w) + (wide ? " scale=0.5" : "") + " → " + name)
                } else {
                    out.append(describe(w) + " → (no picture)")
                }
            }
            return out.isEmpty ? "no visible window" : out.joined(separator: "\n")
        case "windows":
            return NSApp.windows.map { describe($0) + ($0.isVisible ? "" : " hidden") }.joined(separator: "\n")
        case "click", "dclick", "rclick", "vclick":
            guard let w = window(arg(1)) else { return "no window \(arg(1))" }
            let note = await click(w, CGPoint(x: number(2), y: number(3)),
                        count: verb == "dclick" ? 2 : 1, right: verb == "rclick",
                        flags: arg(4) == "cmd" ? .command : arg(4) == "shift" ? .shift : [],
                        toHitView: verb == "vclick")
            await settle(250)
            return "\(verb) #\(w.windowNumber) at \(Int(number(2))),\(Int(number(3))) → \(note)"
        case "pop", "rpop":
            guard let w = window(arg(1)) else { return "no window \(arg(1))" }
            let file = dir.appending(path: "menu-\(index).png")
            let path = arg(4).isEmpty ? [] : arg(4).components(separatedBy: ">").map { $0.trimmingCharacters(in: .whitespaces) }
            return await pop(w, CGPoint(x: number(2), y: number(3)), right: verb == "rpop", press: path, picture: file)
        case "hit":
            guard let w = window(arg(1)) else { return "no window \(arg(1))" }
            return chain(w, CGPoint(x: number(2), y: number(3)))
        case "drag":
            guard let w = window(arg(1)) else { return "no window \(arg(1))" }
            await drag(w, from: CGPoint(x: number(2), y: number(3)), to: CGPoint(x: number(4), y: number(5)))
            return "dragged"
        case "scroll":
            guard let w = window(arg(1)) else { return "no window \(arg(1))" }
            scroll(w, CGPoint(x: number(2), y: number(3)), dy: Int32(number(4)))
            await settle(150)
            return "scrolled"
        case "type":
            return typeText(arg(2).replacingOccurrences(of: "\\n", with: "\n"), in: window(arg(1)))
        case "key":
            return await key(arg(2), in: window(arg(1)))
        case "focus":
            guard let w = window(arg(1)) else { return "no window" }
            let responder = w.firstResponder
            var text = ""
            if let editor = responder as? NSTextView { text = " text=\"\(editor.string.prefix(200))\"" }
            return "first responder \(String(describing: responder.map { Swift.type(of: $0) }))\(text) · key window #\(NSApp.keyWindow?.windowNumber ?? 0) · app active \(NSApp.isActive)"
        case "activate":
            NSApp.activate(ignoringOtherApps: true)
            window(arg(1).isEmpty ? "main" : arg(1))?.makeKeyAndOrderFront(nil)
            await settle(300)
            return "active \(NSApp.isActive) · key #\(NSApp.keyWindow?.windowNumber ?? 0)"
        case "language":
            // Read when the app starts: `quit` and start again.
            if arg(1).isEmpty { UserDefaults.standard.removeObject(forKey: AppLanguage.overrideKey) } else { UserDefaults.standard.set([arg(1)], forKey: AppLanguage.overrideKey) }
            return "from the next start: \(arg(1).isEmpty ? "the language of macOS" : arg(1))"
        case "recordings":
            // A folder of the test copy, in place of the panel that asks for it.
            let folder = URL.documentsDirectory.appending(path: "Recordings")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            UserDefaults.standard.set(PresentationManager.makeBookmark(for: folder), forKey: "stream_folder")
            return "recordings in \(folder.path)"
        case "toolbar":
            guard let bar = window(arg(1))?.toolbar else { return "no toolbar" }
            return bar.items.map { item in
                let view = item.view, frame = view.map { $0.convert($0.bounds, to: nil) } ?? .zero
                return "\(item.itemIdentifier.rawValue) visible \(item.isVisible) x \(Int(frame.minX)) width \(Int(frame.width))"
            }.joined(separator: "\n")
        case "menus":
            var out: [String] = []
            if let menu = NSApp.mainMenu { menuLines(menu, into: &out) }
            return out.joined(separator: "\n")
        case "menu":
            let result = pressMenu(arg(1).components(separatedBy: ">").map { $0.trimmingCharacters(in: .whitespaces) })
            await settle(300)
            return result
        case "open":
            let urls = arg(1).components(separatedBy: "|").map { URL(fileURLWithPath: $0) }
            // The event itself, to this process, as Finder sends it.
            let event = NSAppleEventDescriptor.appleEvent(withEventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenDocuments),
                                                          targetDescriptor: .currentProcess(), returnID: AEReturnID(kAutoGenerateReturnID),
                                                          transactionID: AETransactionID(kAnyTransactionID))
            let list = NSAppleEventDescriptor.list()
            for (place, url) in urls.enumerated() { list.insert(NSAppleEventDescriptor(fileURL: url), at: place + 1) }
            event.setParam(list, forKeyword: keyDirectObject)
            do { try event.sendEvent(options: .noReply, timeout: 5) } catch { return "not sent: \(error.localizedDescription)" }
            await settle(500)
            return "opened \(urls.count) file(s)"
        case "drop":
            // What a drop on the window, a library's Import button and the
            // menu items all post.
            let urls = arg(1).components(separatedBy: "|").map { URL(fileURLWithPath: $0) }
            NotificationCenter.default.post(name: .importFiles, object: nil, userInfo: ["urls": urls])
            await settle(700)
            return "posted importFiles with \(urls.count) url(s)"
        case "db":
            return facts(arg(1))
        case "indextime":
            // The song catalogue: opened as at launch, with nothing to do, and
            // (`indextime full`) made again from nothing.
            guard let catalog = SongCatalog(container: TopPresenterApp.container) else { return "no catalogue" }
            let clock = ContinuousClock()
            var out: [String] = []
            do {
                var count = 0
                out.append("load \(try await clock.measure { count = try await catalog.load()?.entries.count ?? 0 }) (\(count))")
                out.append("sync with nothing new \(try await clock.measure { _ = try await catalog.sync() })")
                if arg(1) == "full" {
                    await catalog.reset()
                    let start = clock.now
                    let first = Mutex<Duration?>(nil)
                    _ = try await catalog.sync(titles: { _ in first.withLock { $0 = clock.now - start } })
                    out.append("from nothing: titles \(first.withLock { $0.map { "\($0)" } ?? "—" }), all \(clock.now - start)")
                }
            } catch { out.append("failed: \(error)") }
            return out.joined(separator: " · ")
        case "size":
            guard let w = window(arg(1)) else { return "no window" }
            var frame = w.frame
            frame.origin.y += frame.height - number(3)
            frame.size = CGSize(width: number(2), height: number(3))
            w.setFrame(frame, display: true)
            return describe(w)
        case "appearance":
            NSApp.appearance = NSAppearance(named: arg(1) == "dark" ? .darkAqua : .aqua)
            return arg(1)
        case "wait":
            await settle(Int(number(1)))
            return "waited"
        case "quit":
            return "bye"
        default:
            return "unknown verb \(verb)"
        }
    }

    static func run(dir: URL, recorder: FreezeRecorder? = nil) async {
        let commands = dir.appending(path: "cmd.txt")
        var done = 0
        var idleTicks = 0
        try? "ready\n".write(to: dir.appending(path: "ready.txt"), atomically: true, encoding: .utf8)
        // 20 minutes without a command ends the session.
        while idleTicks < 6000 {
            let lines = ((try? String(contentsOf: commands, encoding: .utf8)) ?? "")
                .components(separatedBy: "\n").filter { !$0.isEmpty }
            guard lines.count > done else {
                idleTicks += 1
                await settle(200)
                continue
            }
            idleTicks = 0
            let line = lines[done]
            done += 1
            recorder?.note(command: "[\(done)] " + line.replacingOccurrences(of: "\t", with: " "))
            let result = await execute(line, index: done, dir: dir)
            try? result.write(to: dir.appending(path: "res-\(done).txt"), atomically: true, encoding: .utf8)
            if line == "quit" { return }
        }
    }
}

@Suite("UI remote", .serialized,
       .enabled(if: ProcessInfo.processInfo.environment["TP_UI_DIR"] != nil))
@MainActor
struct UISmokeTests {
    @Test func remoteControl() async throws {
        let dir = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["TP_UI_DIR"]))
        // From the first moment: what the app does on its own after launch
        // (opening the store, building the index) is part of what is timed.
        let recorder = FreezeRecorder(dir: dir)
        recorder.start()
        await UIRemote.settle(1500)
        await UIRemote.run(dir: dir, recorder: recorder)
    }
}
