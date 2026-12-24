//
//  BoxFrameFields.swift
//  TopPresenter
//

import SwiftUI

/// Compact X / Y / W / H fields (in % of screen) for one box.
struct BoxFrameFields: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
            GridRow {
                percentField(String(localized: "X", comment: "Box position field"), keyPath: \.x,
                             help: String(localized: "Poziția orizontală (% din lățimea ecranului)", comment: "Tooltip"))
                percentField(String(localized: "Y", comment: "Box position field"), keyPath: \.y,
                             help: String(localized: "Poziția verticală (% din înălțimea ecranului)", comment: "Tooltip"))
            }
            GridRow {
                percentField(String(localized: "W", comment: "Box size field"), keyPath: \.width,
                             help: String(localized: "Lățimea casetei (% din ecran)", comment: "Tooltip"))
                percentField(String(localized: "H", comment: "Box size field"), keyPath: \.height,
                             help: String(localized: "Înălțimea casetei (% din ecran)", comment: "Tooltip"))
            }
        }
    }

    @ViewBuilder
    private func percentField(
        _ label: String,
        keyPath: WritableKeyPath<PresentationManager.TextBoxFrame, Double>,
        help: String
    ) -> some View {
        // One read per field: the getters below used to call boxFrame() again on
        // every control, so showing four fields cost eight profile lookups.
        let current = pm.boxFrame(for: identity)[keyPath: keyPath] * 100
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Palette.secondary)
                .frame(width: 14, alignment: .trailing)
            TextField(
                "",
                value: Binding(
                    get: { current.rounded() },
                    set: { newValue in
                        var frame = pm.boxFrame(for: identity)
                        frame[keyPath: keyPath] = newValue / 100
                        pm.setBoxFrame(frame, for: identity)
                    }
                ),
                format: .number.precision(.fractionLength(0))
            )
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .frame(minWidth: 44, maxWidth: .infinity)
            Stepper(
                "",
                value: Binding(
                    get: { current },
                    set: { newValue in
                        var frame = pm.boxFrame(for: identity)
                        frame[keyPath: keyPath] = newValue / 100
                        pm.setBoxFrame(frame, for: identity)
                    }
                ).snapped(1), in: 0...100)
            .labelsHidden()
            .controlSize(.small)
            Text("%")
                .font(.system(size: 11))
                .foregroundStyle(Palette.secondary)
        }
        .help(help)
    }
}
