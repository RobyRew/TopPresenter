//
//  FilePanel.swift
//  TopPresenter
//
//  Panels that stand beside the app. Run as a dialog, a panel keeps "Show" from
//  being pressed until it is answered, in the middle of a service.
//

import AppKit

extension NSSavePanel {
    private static weak var standing: NSSavePanel?

    /// True: a file was chosen. Asked for a second one while one stands, that
    /// one comes to the front.
    func answered() async -> Bool {
        if let standing = Self.standing, standing.isVisible {
            standing.makeKeyAndOrderFront(nil)
            return false
        }
        Self.standing = self
        return await begin() == .OK
    }
}
