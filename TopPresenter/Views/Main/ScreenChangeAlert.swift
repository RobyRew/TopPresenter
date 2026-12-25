//
//  ScreenChangeAlert.swift
//  TopPresenter
//
//  What to do with the output when a display comes or goes. After a display is
//  lost the output is already hidden when this asks.
//

import SwiftUI

struct ScreenChangeAlert: ViewModifier {
    @Environment(PresentationManager.self) private var pm

    func body(content: Content) -> some View {
        let isLost = pm.displays.prompt == .lost
        // Return shows the next slide, and the question comes by itself: pressed
        // for the slide, it took the picture off the projector, or put it over
        // the app. It brings the picture back where there is none any more.
        let isNowhere = pm.displays.isNowhere
        content.alert(
            isLost ? String(localized: "Ecran Deconectat", comment: "Alert title") : String(localized: "Ecran Nou Detectat", comment: "Alert title"),
            isPresented: Binding(get: { pm.displays.prompt != nil }, set: { if !$0 { pm.displays.prompt = nil } })
        ) {
            if isLost {
                Button(String(localized: "Mută pe alt ecran", comment: "Alert button")) { pm.answer(.move) }
                Button(String(localized: "Ecran Negru", comment: "Alert button")) { pm.answer(.black) }
                Button(String(localized: "Lasă ascuns", comment: "Alert button"), role: .cancel) { pm.answer(.leave) }
                    .keyboardShortcut(.defaultAction)
                // No fourth one: macOS draws three, and gives the keys to none then.
            } else {
                Button(String(localized: "Mută prezentarea acolo", comment: "Alert button")) { pm.answer(.move) }
                    .keyboardShortcut(isNowhere ? .defaultAction : nil)
                Button(String(localized: "Lasă cum e", comment: "Alert button"), role: .cancel) { pm.answer(.leave) }
                    .keyboardShortcut(isNowhere ? .cancelAction : .defaultAction)
            }
        } message: {
            Text(isLost ? String(localized: "Ecranul de prezentare a fost deconectat. Ieșirea este ascunsă până alegi. Ce dorești să faci?", comment: "Alert message")
                 : String(localized: "S-a conectat un ecran nou. Muți prezentarea pe el?", comment: "Alert message"))
        }
    }
}
