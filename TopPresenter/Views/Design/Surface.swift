//
//  Surface.swift
//  TopPresenter
//
//  The measures every screen shares, and the one look for things that float
//  over the content (messages, the task strip, ⌘K, the drop target). Content
//  itself stays opaque: glass is for what lies on top of it.
//

import SwiftUI

enum Corner {
    static let small: CGFloat = 6
    /// Buttons in a page, fields, rows.
    static let control: CGFloat = 8
    static let slide: CGFloat = 9
    static let card: CGFloat = 10
    static let panel: CGFloat = 12
    static let floating: CGFloat = 18
}

enum Motion {
    /// A state that answers the pointer: hover, selection, a switch.
    static let quick = Animation.snappy(duration: 0.18)
    /// Something that arrives, leaves or changes size.
    static let standard = Animation.smooth(duration: 0.28)
}

extension InsettableShape {
    /// The line round a card, a field, a slide. It takes no clicks: drawn as a
    /// line, a shape of some sizes has its exact middle for its own too, and a
    /// click there did not reach the button under it (277 × 47, 30 high with a
    /// line of 2).
    func edge(_ colour: some ShapeStyle, lineWidth: CGFloat = 1) -> some View { strokeBorder(colour, lineWidth: lineWidth).allowsHitTesting(false) }
    func edge(_ colour: some ShapeStyle, style: StrokeStyle) -> some View { strokeBorder(colour, style: style).allowsHitTesting(false) }
}

extension View {
    /// Liquid Glass where the system has it; the same shape in material, with
    /// a hairline and a shadow, before macOS 26.
    @ViewBuilder
    func floatingSurface<S: InsettableShape>(in shape: S) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay { shape.edge(.separator, lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        }
    }

    /// Moves with `animation`, or not at all with Reduce Motion on.
    func motion<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(MotionModifier(animation: animation, value: value))
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View { content.animation(reduceMotion ? nil : animation, value: value) }
}

/// A key of the keyboard.
struct KeyCap: View {
    let key: String

    init(_ key: String) { self.key = key }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Text(key)
            .font(.system(.caption, design: .rounded, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(.quaternary, in: shape)
            .overlay { shape.edge(.separator, lineWidth: 0.5) }
    }
}

/// The small capsule that says what something is or in which state: a kind, a
/// canon, a count, "active".
struct Badge: View {
    let text: String
    var systemImage: String?
    var tint: Color?
    /// White on the colour, for the one that is on.
    var isSolid = false

    init(_ text: String, systemImage: String? = nil, tint: Color? = nil, isSolid: Bool = false) {
        self.text = text; self.systemImage = systemImage; self.tint = tint; self.isSolid = isSolid
    }

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage { Image(systemName: systemImage).imageScale(.small) }
            Text(text).monospacedDigit()
        }
        .font(.caption2.weight(.medium))
        .lineLimit(1)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .foregroundStyle(isSolid ? AnyShapeStyle(.white) : tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
        .background(isSolid ? AnyShapeStyle(tint ?? appAccent) : AnyShapeStyle((tint ?? .secondary).opacity(0.14)), in: Capsule())
        .fixedSize()
    }
}
