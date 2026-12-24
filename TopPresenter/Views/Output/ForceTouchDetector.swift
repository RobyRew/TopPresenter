//
//  ForceTouchDetector.swift
//  TopPresenter
//

import SwiftUI

/// Detects a Force Touch (deep press) over its bounds via a local event monitor.
/// A monitor is required because the view passes clicks through to the button
/// underneath (hitTest returns nil), so it never receives pressure events directly.
struct ForceTouchDetector: NSViewRepresentable {
    let onForceTouch: () -> Void

    func makeNSView(context: Context) -> ForceTouchNSView {
        let view = ForceTouchNSView()
        view.onForceTouch = onForceTouch
        return view
    }

    func updateNSView(_ nsView: ForceTouchNSView, context: Context) {
        nsView.onForceTouch = onForceTouch
    }

    static func dismantleNSView(_ nsView: ForceTouchNSView, coordinator: ()) {
        nsView.removeMonitor()
    }

    class ForceTouchNSView: NSView {
        var onForceTouch: (() -> Void)?
        private var didTrigger = false
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                removeMonitor()
            } else if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .pressure) { [weak self] event in
                    self?.handlePressure(event)
                    return event
                }
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private func handlePressure(_ event: NSEvent) {
            guard event.window === window else { return }
            let location = convert(event.locationInWindow, from: nil)

            // Stage 2 = Force Touch (deep press) within our bounds
            if event.stage == 2, !didTrigger, bounds.contains(location) {
                didTrigger = true
                NSHapticFeedbackManager.defaultPerformer.perform(
                    .alignment,
                    performanceTime: .now
                )
                onForceTouch?()
            }

            if event.stage == 0 {
                didTrigger = false
            }
        }

        // Pass through regular clicks to the button underneath
        override func hitTest(_ point: NSPoint) -> NSView? {
            return nil
        }

        // isolated deinit (SE-0371): runs on the main actor — NSEvent monitor
        // teardown touches NSView-isolated state.
        isolated deinit {
            removeMonitor()
        }
    }
}
