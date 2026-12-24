//
//  SlideTransitions.swift
//  TopPresenter
//
//  How what is projected comes, changes and goes.
//

import SwiftUI

/// How far in a slide is, for every effect there is.
///
/// One type for all of them: a view keeps the type of transition it came with.
/// With a type for each effect, a slide that was cleared went as slides change,
/// and one that was changed went as the first one had come.
struct SlideEffect: ViewModifier, Animatable {
    let raw: String
    /// 0: away. 1: in its place.
    var progress: Double
    var isLeaving = false

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let away = 1 - progress
        content
            .blur(radius: blur * away)
            .scaleEffect(1 + (scale - 1) * away)
            .rotation3DEffect(.degrees(raw == "flip" ? 75 * away : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
            .offset(y: rise * away)
            .modifier(OwnSizeOffset(x: edge.width * away, y: edge.height * away))
            .opacity(raw == "none" ? (isLeaving && progress < 1 ? 0 : 1) : progress)
    }

    private var blur: CGFloat {
        switch raw {
        case "blur": 12
        case "blurZoom": 14
        case "fall": 10
        default: 0
        }
    }

    private var scale: CGFloat {
        switch raw {
        case "zoomIn": 0.85
        case "zoomOut": 1.15
        case "blurZoom": 0.92
        case "fall": 1.25
        default: 1
        }
    }

    private var rise: CGFloat { raw == "riseSoft" ? 36 : raw == "dropSoft" ? -36 : 0 }

    /// Where it comes from, in sizes of its own.
    private var edge: CGSize {
        switch raw {
        case "slideUp": CGSize(width: 0, height: 1)
        case "slideDown": CGSize(width: 0, height: -1)
        case "slideLeft": CGSize(width: 1, height: 0)
        case "slideRight": CGSize(width: -1, height: 0)
        default: .zero
        }
    }
}

private nonisolated struct OwnSizeOffset: GeometryEffect {
    let x: CGFloat, y: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: x * size.width, y: y * size.height))
    }
}

extension PresentationManager {
    /// What happened to the output last; each has an effect and a duration.
    enum SlideChange: String {
        /// Something came onto an empty output.
        case appear
        /// One slide after another.
        case change
        case clear
    }

    static let transitionOptions: [(raw: String, label: String)] = [
        ("none", String(localized: "Fără", comment: "Transition")),
        ("fade", String(localized: "Estompare", comment: "Transition")),
        ("zoomIn", String(localized: "Zoom +", comment: "Transition")),
        ("zoomOut", String(localized: "Zoom −", comment: "Transition")),
        ("slideUp", String(localized: "Glisare sus", comment: "Transition")),
        ("slideDown", String(localized: "Glisare jos", comment: "Transition")),
        ("slideLeft", String(localized: "Glisare stânga", comment: "Transition")),
        ("slideRight", String(localized: "Glisare dreapta", comment: "Transition")),
        ("riseSoft", String(localized: "Ridicare fină", comment: "Transition")),
        ("dropSoft", String(localized: "Coborâre fină", comment: "Transition")),
        ("blur", String(localized: "Blur", comment: "Transition")),
        ("blurZoom", String(localized: "Blur + Zoom", comment: "Transition")),
        ("fall", String(localized: "Cădere", comment: "Transition")),
        ("flip", String(localized: "Rotire 3D", comment: "Transition")),
    ]

    static func transition(in raw: String, out: String) -> AnyTransition {
        .asymmetric(insertion: .modifier(active: SlideEffect(raw: raw, progress: 0), identity: SlideEffect(raw: raw, progress: 1)),
                    removal: .modifier(active: SlideEffect(raw: out, progress: 0, isLeaving: true),
                                       identity: SlideEffect(raw: out, progress: 1, isLeaving: true)))
    }
}

extension SlideLook {
    func duration(of change: PresentationManager.SlideChange) -> Double {
        chrome { layout in
            let own = switch change {
            case .appear: layout.transitionInDuration
            case .change: layout.transitionChangeDuration
            case .clear: layout.transitionOutDuration
            }
            if own >= 0 { return own }
            return layout.transitionDurationOverride >= 0 ? layout.transitionDurationOverride : PresentationDefaults.transitionDuration
        }
    }

    /// The effect of a box. From one slide to the next the old one goes as the
    /// new one comes; a box may have an effect and a time of its own.
    func transition(of token: String, for change: PresentationManager.SlideChange) -> AnyTransition {
        let own = box(token) { $0.boxTransitionOverrides[token] } ?? PresentationManager.BoxTransition()
        func part(_ raw: String, _ common: KeyPath<PresentationManager.LayoutProfile, String>) -> String {
            own.isCustomized && !raw.isEmpty ? raw : chrome { $0[keyPath: common] }
        }
        let isChange = change == .change
        let effect = PresentationManager.transition(in: isChange ? part(own.changeRaw, \.transitionChangeRaw) : part(own.inRaw, \.transitionInRaw),
                                                    out: isChange ? part(own.changeRaw, \.transitionChangeRaw) : part(own.outRaw, \.transitionOutRaw))
        // Always with its animation, own or common: one type here too.
        let time = own.isCustomized && own.duration >= 0 ? own.duration : duration(of: change)
        return effect.animation(.easeInOut(duration: time).delay(own.isCustomized ? own.delay : 0))
    }
}
