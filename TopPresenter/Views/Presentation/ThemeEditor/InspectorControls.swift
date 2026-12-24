//
//  InspectorControls.swift
//  TopPresenter
//
//  The rows of the theme editor's inspector.
//

import SwiftUI
import UniformTypeIdentifiers

/// Name and control. `reset` puts the way back to the common setting next to
/// the name; without it there is nothing to go back from.
struct InspectorRow<Control: View>: View {
    let title: String
    var reset: (() -> Void)?
    @ViewBuilder let control: Control

    init(_ title: String, reset: (() -> Void)? = nil, @ViewBuilder control: () -> Control) {
        self.title = title; self.reset = reset; self.control = control()
    }

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) { control }.labelsHidden()
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if let reset {
                    Button(String(localized: "Revino la setarea comună", comment: "Tooltip"), systemImage: "arrow.uturn.backward", action: reset)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .imageScale(.small)
                        .foregroundStyle(appAccent)
                        .help(String(localized: "Revino la setarea comună", comment: "Tooltip"))
                        .transition(.opacity)
                }
            }
        }
        .motion(Motion.quick, value: reset == nil)
    }
}

/// A slider with its value beside it, in one column down the inspector.
struct InspectorSlider: View {
    enum Unit {
        case points, percent, seconds, number, tenths

        func text(_ value: Double) -> String {
            switch self {
            case .points: "\(Int(value.rounded())) pt"
            case .percent: value.formatted(.percent.precision(.fractionLength(0)))
            case .seconds: "\(value.formatted(.number.precision(.fractionLength(0...2)))) s"
            case .number: "\(Int(value.rounded()))"
            case .tenths: value.formatted(.number.precision(.fractionLength(1)))
            }
        }
    }

    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var unit = Unit.number
    var reset: (() -> Void)?

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, unit: Unit = .number, reset: (() -> Void)? = nil) {
        self.title = title; self._value = value; self.range = range; self.step = step; self.unit = unit; self.reset = reset
    }

    var body: some View {
        InspectorRow(title, reset: reset) {
            // Not `step:` — see `snapped`.
            Slider(value: $value.snapped(step), in: range) { Text(title) }
            Text(unit.text(value)).monospacedDigit().foregroundStyle(Palette.secondary).frame(width: 46, alignment: .trailing)
        }
    }
}

/// A line that explains the rows above it.
struct InspectorHint: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// Rows that fold away. The heading stands over them like every other one.
struct FoldingSection<Rows: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    var hint = ""
    @ViewBuilder let rows: Rows

    var body: some View {
        Section {
            if isExpanded { rows }
        } header: {
            Button { withAnimation(Motion.standard) { isExpanded.toggle() } } label: {
                HStack(spacing: 6) {
                    Text(title)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } footer: {
            if isExpanded, !hint.isEmpty { InspectorHint(hint) }
        }
    }
}

/// An effect, and a button that plays it on the canvas.
struct TransitionEffectRow: View {
    let title: String
    @Binding var raw: String
    /// What plays while the box follows the presenter: offered as a choice.
    var inherited: String?
    let play: (String) -> Void

    var body: some View {
        InspectorRow(title) {
            Picker(title, selection: Binding(get: { raw }, set: { raw = $0; preview($0) })) {
                if inherited != nil {
                    Text(String(localized: "Ca prezentatorul", comment: "Transition option — follows the presenter")).tag("")
                    Divider()
                }
                ForEach(PresentationManager.transitionOptions, id: \.raw) { Text($0.label).tag($0.raw) }
            }
            Button(String(localized: "Previzualizează efectul pe canvas", comment: "Tooltip"), systemImage: "play.circle") { preview(raw) }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(String(localized: "Previzualizează efectul pe canvas", comment: "Tooltip"))
        }
    }

    private func preview(_ raw: String) { play(raw.isEmpty ? inherited ?? "fade" : raw) }
}

/// Pictures and videos for a background or a box.
enum VisualFilePanel {
    static func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .movie]
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
