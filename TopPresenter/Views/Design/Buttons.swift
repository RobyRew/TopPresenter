//
//  Buttons.swift
//  TopPresenter
//
//  Three kinds of button: the one that shows, tiles for what holds the output
//  or stands on its own, and quiet ones for everything else.
//

import SwiftUI

/// The one thing to press on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 44
    /// Around its words, instead of all the width there is.
    var hugs = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: height > 36 ? 10 : 8, style: .continuous)
        configuration.label
            .font(.system(size: height > 36 ? 15 : 13, weight: .semibold))
            .lineLimit(1)
            .padding(.horizontal, hugs ? 16 : 8)
            .frame(maxWidth: hugs ? nil : .infinity, minHeight: height)
            .foregroundStyle(isEnabled ? AnyShapeStyle(.white) : AnyShapeStyle(Palette.secondary))
            .background(isEnabled ? AnyShapeStyle(appAccentFill) : AnyShapeStyle(Palette.raised), in: shape)
            .overlay { shape.edge(isEnabled ? AnyShapeStyle(.white.opacity(0.14)) : AnyShapeStyle(Palette.hairline), lineWidth: isEnabled ? 0.5 : 1) }
            .brightness(configuration.isPressed ? -0.08 : 0)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
            .contentShape(.rect)
    }
}

/// A ground of its own that stays lit while it is on.
struct TileButtonStyle: ButtonStyle {
    enum Light {
        /// Black, hidden words: nobody may forget them.
        case ink
        case held
        /// A switch: loop, notes.
        case toggle

        var fill: Color { switch self { case .ink: Palette.ink; case .held: Palette.heldFill; case .toggle: Palette.toggleFill } }
        var words: Color { self == .ink ? Palette.onInk : .white }
    }

    var isOn = false
    var light = Light.toggle
    var height: CGFloat = 44
    var size: CGFloat = 12
    var weight = Font.Weight.medium
    var hugs = false
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: height > 36 ? Corner.card : Corner.control, style: .continuous)
        configuration.label
            .font(.system(size: size, weight: weight))
            .lineLimit(1)
            .padding(.horizontal, hugs ? 12 : 8)
            .frame(maxWidth: hugs ? nil : .infinity, minHeight: height)
            .foregroundStyle(isOn ? AnyShapeStyle(light.words) : isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .background(isOn ? AnyShapeStyle(light.fill) : AnyShapeStyle(isHovered && isEnabled ? Palette.raisedHover : Palette.raised), in: shape)
            .overlay { shape.edge(Palette.hairline, lineWidth: 1) }
            .contentShape(.rect)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}

/// Beside a title or in a list: a shape only under the pointer.
struct QuietButtonStyle: ButtonStyle {
    var isOn = false
    var height: CGFloat = 28
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Corner.control, style: .continuous)
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .frame(minWidth: 28, minHeight: height)
            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .background(.primary.opacity(!isEnabled ? 0 : configuration.isPressed ? 0.16 : isOn ? 0.12 : isHovered ? 0.08 : 0), in: shape)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

/// The key that does the same, printed on its button.
struct KeyHint: View {
    let key: String
    /// On a coloured ground: paler than the words it could not be read.
    var isOnFill = false
    init(_ key: String, isOnFill: Bool = false) {
        self.key = key
        self.isOnFill = isOnFill
    }

    var body: some View {
        Text(key).font(.system(size: 11, weight: isOnFill ? .semibold : .medium)).opacity(isOnFill ? 1 : 0.7).accessibilityHidden(true)
    }
}

extension View {
    /// Escape does it too, beside the key the button has: it takes only one.
    func alsoEscape(_ perform: @escaping () -> Void) -> some View {
        background { Button("", action: perform).keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }

    /// A menu of values beside its name: the value in ink with its arrows. Drawn
    /// by macOS it takes the accent, which here says what comes next.
    func inkMenu() -> some View { modifier(InkMenu()) }
}

private struct InkMenu: ViewModifier {
    @Environment(\.isInSettings) private var isInSettings

    @ViewBuilder
    func body(content: Content) -> some View {
        if isInSettings { content.fixedSize() } else { content.buttonStyle(.borderless).tint(.primary).fixedSize() }
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// Around its words, for a page or a sheet.
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle(height: 32, hugs: true) }
}

extension ButtonStyle where Self == TileButtonStyle {
    static var tile: TileButtonStyle { TileButtonStyle(height: 32, hugs: true) }
    /// Beside a title or a field.
    static var smallTile: TileButtonStyle { TileButtonStyle(height: 28, hugs: true) }
    static func tile(isOn: Bool) -> TileButtonStyle { TileButtonStyle(isOn: isOn, height: 28, hugs: true) }
}

extension ButtonStyle where Self == QuietButtonStyle {
    static var quiet: QuietButtonStyle { QuietButtonStyle() }
    static func quiet(isOn: Bool) -> QuietButtonStyle { QuietButtonStyle(isOn: isOn) }
}
