//
//  ColorWell.swift
//  TopPresenter
//
//  A colour, in the well macOS draws today: a rounded field that opens a
//  palette, with the colour panel behind it. SwiftUI's own draws the framed one
//  of long ago.
//

import AppKit
import SwiftUI

struct ColorWell: NSViewRepresentable {
    let title: String
    @Binding var selection: Color
    let supportsOpacity: Bool

    init(_ title: String, selection: Binding<Color>, supportsOpacity: Bool) {
        self.title = title
        _selection = selection
        self.supportsOpacity = supportsOpacity
    }

    func makeNSView(context: Context) -> NSColorWell {
        let well = NSColorWell(style: .minimal)
        well.target = context.coordinator
        well.action = #selector(Coordinator.picked(_:))
        well.setContentHuggingPriority(.required, for: .horizontal)
        return well
    }

    func updateNSView(_ well: NSColorWell, context: Context) {
        context.coordinator.pick = { selection = $0 }
        well.supportsAlpha = supportsOpacity
        well.isEnabled = context.environment.isEnabled
        well.setAccessibilityLabel(title)
        // Setting the colour it has would end a drag in the panel.
        let color = NSColor(selection)
        if well.color.usingColorSpace(.sRGB) != color.usingColorSpace(.sRGB) { well.color = color }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSColorWell, context: Context) -> CGSize? { CGSize(width: 38, height: 22) }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor final class Coordinator: NSObject {
        var pick: (Color) -> Void = { _ in }
        @objc func picked(_ well: NSColorWell) { pick(Color(nsColor: well.color)) }
    }
}
