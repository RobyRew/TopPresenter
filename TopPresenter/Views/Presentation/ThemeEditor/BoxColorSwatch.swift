//
//  BoxColorSwatch.swift
//  TopPresenter
//

import SwiftUI

/// The little color square of a box row — CLICK it to recolor the box
/// (editor chrome only: list swatch + canvas border). Hover shows a ring.
struct BoxColorSwatch: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity

    @State private var showsPicker = false
    @State private var hovering = false

    var body: some View {
        let token = boxToken(for: identity)

        Button {
            showsPicker = true
        } label: {
            RoundedRectangle(cornerRadius: 2)
                .fill(boxColor(for: identity, pm: pm).opacity(0.85))
                .frame(width: 10, height: 10)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .strokeBorder(.white.opacity(hovering ? 0.9 : 0), lineWidth: 1)
                )
                .scaleEffect(hovering ? 1.25 : 1.0)
                .motion(Motion.quick, value: hovering)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .pointerStyle(.link)
        .help(String(localized: "Schimbă culoarea casetei (doar în editor)", comment: "Tooltip"))
        .popover(isPresented: $showsPicker, arrowEdge: .bottom) {
            VStack(spacing: 10) {
                ColorPicker(
                    String(localized: "Culoarea casetei", comment: "Color picker label"),
                    selection: Binding(
                        get: { boxColor(for: identity, pm: pm) },
                        set: { pm.setBoxColorHex($0.toHex(), forToken: token) }
                    ),
                    supportsOpacity: false
                )
                .controlSize(.small)

                Button(String(localized: "Culoarea implicită", comment: "Button")) {
                    pm.setBoxColorHex(nil, forToken: token)
                }
                .controlSize(.small)
            }
            .padding(12)
        }
    }
}
