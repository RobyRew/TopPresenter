//
//  PresenterTabs.swift
//  TopPresenter
//
//  What a presenter's boxes have in common: the text, the background, how
//  things come and go.
//

import SwiftUI

struct TextInspectorTab: View {
    var body: some View {
        Section {
            TextLookRows(target: .common)
        } footer: {
            InspectorHint(String(localized: "One box can look different: choose it in the list and change it there.", comment: "Inspector hint"))
        }
    }
}

// MARK: - Background

struct BackgroundInspectorTab: View {
    @Environment(PresentationManager.self) private var pm
    /// It has only its own background.
    @Environment(\.editsOneSlide) private var editsOneSlide

    var body: some View {
        @Bindable var pm = pm
        let key = pm.activeProfileKey
        let common = PresentationManager.commonBackground, own = look(key)
        if editsOneSlide { Section { rows(key) } } else {
        Section(PresentationManager.contentKeyLabel(key)) {
            Toggle(String(localized: "Fundal personalizat", comment: "Setting label"), isOn: own.enabled)
                .help(String(localized: "Înlocuiește fundalul comun doar pentru acest prezentator", comment: "Tooltip"))
            if own.wrappedValue.enabled { rows(key) }
        }
        Section {
            rows(common)
        } header: {
            Text(String(localized: "Fundalul comun", comment: "Inspector group — background of every presenter"))
        } footer: {
            if own.wrappedValue.enabled { InspectorHint(String(localized: "Aici nu se vede: prezentatorul ales are fundalul lui.", comment: "Inspector hint")) }
        }
        Section {
            Toggle(String(localized: "Rămâne după golirea ecranului", comment: "Setting label — background"), isOn: $pm.backgroundStaysOnHide)
                .help(String(localized: "Golirea ia de pe ecran conținutul, nu și fundalul.", comment: "Tooltip"))
        }
        }
    }

    private func look(_ slot: String) -> Binding<PresentationManager.BackgroundConfig> {
        Binding(get: { pm.backgroundConfig(for: slot) }, set: { pm.setBackgroundConfig($0, for: slot) })
    }

    private func rows(_ slot: String) -> some View {
        BackgroundRows(look: look(slot), choose: { url in
            if !pm.setBackgroundMedia(from: url, for: slot) { MediaPresenter.reportUnavailable(url.lastPathComponent) }
        }, remove: { pm.removeBackgroundMedia(for: slot) })
    }
}

/// A colour, a picture or video over it, or neither.
private struct BackgroundRows: View {
    @Binding var look: PresentationManager.BackgroundConfig
    let choose: (URL) -> Void
    let remove: () -> Void

    var body: some View {
        InspectorRow(String(localized: "Culoare de fundal", comment: "Setting label")) {
            if look.showColor {
                ColorWell("", selection: Binding(get: { Color(hex: look.colorHex) ?? .black }, set: { look.colorHex = $0.toHex() }), supportsOpacity: false)
            }
            Toggle("", isOn: $look.showColor).toggleStyle(.switch)
        }
        .help(String(localized: "Fără culoare și fără imagine, ecranul de proiecție rămâne transparent.", comment: "Tooltip"))
        if look.showColor {
            InspectorRow(String(localized: "Second colour below", comment: "Setting label — the background goes from one colour to another")) {
                if !look.endColorHex.isEmpty {
                    ColorWell("", selection: Binding(get: { Color(hex: look.endColorHex) ?? .black }, set: { look.endColorHex = $0.toHex() }), supportsOpacity: false)
                }
                Toggle("", isOn: Binding(get: { !look.endColorHex.isEmpty }, set: { look.endColorHex = $0 ? look.colorHex : "" })).toggleStyle(.switch)
            }
        }
        InspectorRow(String(localized: "Imagine sau video", comment: "Setting label")) {
            Button(look.useImage ? String(localized: "Înlocuiește…", comment: "Replace media button") : String(localized: "Alege…", comment: "Button")) {
                if let url = VisualFilePanel.choose() { choose(url) }
            }
        }
        if look.useImage {
            HStack(spacing: 10) {
                BackgroundMediaThumb(bookmark: look.imageBookmark, mediaType: look.mediaTypeRaw, opacity: look.opacity)
                Text(look.imageName).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                Spacer(minLength: 0)
                Button(String(localized: "Elimină imaginea de fundal", comment: "Tooltip"), systemImage: "xmark.circle.fill", action: remove)
                    .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                    .help(String(localized: "Elimină imaginea de fundal", comment: "Tooltip"))
            }
            InspectorSlider(String(localized: "Opacitate", comment: "Text property"), value: $look.opacity, in: 0...1, step: 0.01, unit: .percent)
        }
    }
}

// MARK: - Transitions

struct TransitionsInspectorTab: View {
    @Environment(PresentationManager.self) private var pm
    let play: (String) -> Void

    var body: some View {
        phase(String(localized: "Intrare", comment: "Transition phase"), .appear, \.transitionInRaw, \.transitionInDuration)
            .help(String(localized: "Când apare ceva pe un ecran gol", comment: "Tooltip"))
        phase(String(localized: "Între slide-uri", comment: "Transition phase"), .change, \.transitionChangeRaw, \.transitionChangeDuration)
            .help(String(localized: "De la un verset la altul, de la o strofă la alta", comment: "Tooltip"))
        phase(String(localized: "Ieșire", comment: "Transition phase"), .clear, \.transitionOutRaw, \.transitionOutDuration)
            .help(String(localized: "Când golești ecranul", comment: "Tooltip"))
    }

    private func phase(_ title: String, _ change: PresentationManager.SlideChange, _ effect: WritableKeyPath<PresentationManager.LayoutProfile, String>,
                       _ own: WritableKeyPath<PresentationManager.LayoutProfile, Double>) -> some View {
        Section(title) {
            TransitionEffectRow(title: String(localized: "Efect", comment: "Setting label — transition"),
                                raw: Binding(get: { pm.readChrome { $0[keyPath: effect] } }, set: { pm.setTransition(effect, to: $0) }), play: play)
            InspectorSlider(String(localized: "Durată", comment: "Setting label"),
                            value: Binding(get: { pm.look().duration(of: change) }, set: { pm.setTransition(own, to: $0) }),
                            in: 0...3, step: 0.05, unit: .seconds,
                            reset: pm.readChrome { $0[keyPath: own] } >= 0 ? { pm.setTransition(own, to: -1) } : nil)
        }
    }
}
