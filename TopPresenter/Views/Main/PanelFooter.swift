//
//  PanelFooter.swift
//  TopPresenter
//
//  The foot of every presenter's panel: its themes and the way to change them.
//

import SwiftUI

struct PanelFooter: View {
    var body: some View {
        VStack(spacing: 8) {
            ThemeGalleryView()
            Button { NotificationCenter.default.post(name: .openLayoutEditor, object: nil) } label: {
                Label(String(localized: "Editor de Teme", comment: "Open theme editor button"), systemImage: "paintbrush.pointed").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .padding(.horizontal, 12)
            .help(String(localized: "Casetele, textul, fundalul și tranzițiile", comment: "Tooltip"))
        }
        .padding(.vertical, 8)
    }
}
