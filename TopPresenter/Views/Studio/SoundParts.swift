//
//  SoundParts.swift
//  TopPresenter
//
//  The parts of the lines of the sound: meter, fader, dial.
//

import SwiftUI

nonisolated enum Decibels {
    /// Where a level stands in a meter, from 0 to 1.
    static func meter(_ decibels: Double) -> Double { min(max((decibels + 60) / 60, 0), 1) }
    static func meter(_ value: Float) -> Double { meter(SoundMixer.Level.decibels(value)) }

    /// A fader gives the most room to where it is used the most.
    private static let law: [(decibels: Double, place: Double)] = [(-40, 0), (-30, 0.12), (-20, 0.28), (-10, 0.52), (0, 0.77), (12, 1)]
    static func fader(_ decibels: Double) -> Double { read(decibels, \.decibels, \.place) }
    static func decibels(fader place: Double) -> Double { read(place, \.place, \.decibels) }
    private static func read(_ value: Double, _ from: (((decibels: Double, place: Double)) -> Double), _ to: (((decibels: Double, place: Double)) -> Double)) -> Double {
        guard let above = law.firstIndex(where: { from($0) >= value }) else { return to(law[law.count - 1]) }
        guard above > 0 else { return to(law[0]) }
        let low = law[above - 1], high = law[above]
        return to(low) + (to(high) - to(low)) * (value - from(low)) / (from(high) - from(low))
    }

    static func words(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)))) dB" }
    static func hertz(_ value: Double) -> String { value >= 1000 ? "\((value / 1000).formatted(.number.precision(.fractionLength(0...1)))) kHz" : "\(Int(value.rounded())) Hz" }
}

/// Green to where it is loud enough, amber near the top, red where it is cut.
struct LevelMeter: View {
    /// nil: the mix.
    var of: UUID?
    var height: CGFloat = 8
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: studio.engine == nil)) { _ in
            let levels = studio.engine?.levels(), level = of.map { levels?.inputs[$0] ?? .silence } ?? levels?.mix ?? .silence
            Canvas { context, size in draw(level, size, context) }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Level", comment: "How loud an input is"))
    }

    private func draw(_ level: SoundMixer.Level, _ size: CGSize, _ context: GraphicsContext) {
        let bar = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
        context.fill(bar, with: .color(.primary.opacity(0.12)))
        var context = context
        context.clip(to: bar)
        func part(_ from: Double, _ to: Double) -> Path { Path(CGRect(x: size.width * from, y: 0, width: size.width * (to - from), height: size.height)) }
        let mean = Decibels.meter(level.mean), peak = Decibels.meter(level.peak), dim = level.isGated ? 0.4 : 1
        for (from, to, colour) in [(0.0, Decibels.meter(-12.0), Palette.meter), (Decibels.meter(-12.0), Decibels.meter(-3.0), Palette.warning), (Decibels.meter(-3.0), 1.0, Palette.live)] where mean > from {
            context.fill(part(from, min(mean, to)), with: .color(colour.opacity(dim)))
        }
        if peak > 0 { context.fill(part(max(peak - 2.0 / Double(max(size.width, 1)), 0), peak), with: .color(peak > Decibels.meter(-3.0) ? Palette.live : .primary.opacity(0.7))) }
    }
}

/// What the compressor of an input, or the limiter of the mix, takes away just
/// now; 20 decibels are all of it.
struct HeldMeter: View {
    /// nil: the mix.
    let of: UUID?
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: studio.engine == nil)) { _ in
            let held = max(of.map { studio.engine?.levels().inputs[$0]?.held ?? 0 } ?? studio.engine?.mixer.masterState().held ?? 0, 0)
            VStack(spacing: 5) {
                HStack {
                    Text(String(localized: "Held back", comment: "What the compressor or the limiter takes away just now")).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 8)
                    Text(verbatim: held < 0.5 ? "0 dB" : "−\(held.formatted(.number.precision(.fractionLength(0)))) dB").monospacedDigit()
                }
                .font(.system(size: 12))
                GeometryReader { place in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.primary.opacity(0.12))
                        Capsule().fill(Palette.warning).frame(width: place.size.width * min(held / 20, 1))
                    }
                }
                .frame(height: 4)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// It goes with the hand from where it is, and never jumps to the pointer; with
/// ⇧ five times as finely. A double click puts it back to 0, where it has a
/// mark.
struct Fader: View {
    let value: Double
    let name: String
    let set: (Double) -> Void
    @State private var begin: Double?
    @State private var moved = 0.0

    private static let knob: CGFloat = 16

    var body: some View {
        let range = SoundInput.gains
        GeometryReader { place in
            let way = max(place.size.width - Self.knob, 1), at = Decibels.fader(value), half = Self.knob / 2
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.14)).frame(height: 4)
                Capsule().fill(Palette.secondary).frame(width: way * at + half, height: 4)
                Rectangle().fill(Palette.secondary).frame(width: 1, height: 12).offset(x: way * Decibels.fader(0) + half)
                Circle().fill(.white).overlay { Circle().strokeBorder(.black.opacity(0.12)) }.shadow(color: .black.opacity(0.3), radius: 1.5, y: 0.5)
                    .frame(width: Self.knob, height: Self.knob).offset(x: way * at)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1).onChanged { drag in
                let isFine = NSEvent.modifierFlags.contains(.shift)
                if begin == nil { (begin, moved) = (at, 0) }
                guard let begin else { return }
                let step = (drag.translation.width - moved) / way * (isFine ? 0.2 : 1)
                moved = drag.translation.width
                let new = min(max(begin + step, 0), 1)
                self.begin = new
                let decibels = Decibels.decibels(fader: new)
                set(min(max(abs(decibels) < 0.4 && !isFine ? 0 : (decibels * 10).rounded() / 10, range.lowerBound), range.upperBound))
            }.onEnded { _ in begin = nil })
            .onTapGesture(count: 2) { set(0) }
        }
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(value <= range.lowerBound ? "−∞" : Decibels.words(value))
        .accessibilityAdjustableAction { set(min(max(value + ($0 == .increment ? 1 : -1), range.lowerBound), range.upperBound)) }
    }
}

/// A name, its value, and a slider under both. A double click on the value puts
/// it back.
struct DialRow: View {
    let name: String
    let value: Double
    let range: ClosedRange<Double>
    var standard: Double?
    /// Tones: an octave is as wide everywhere.
    var isLogarithmic = false
    let words: (Double) -> String
    let set: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(name).foregroundStyle(Palette.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Text(words(value)).monospacedDigit().lineLimit(1)
                    .onTapGesture(count: 2) { if let standard { set(standard) } }
                    .help(standard == nil ? "" : String(localized: "Double-click to put it back", comment: "Tooltip — on a value"))
            }
            .font(.system(size: 12))
            Slider(value: Binding(get: { isLogarithmic ? log(value) : value }, set: { set(isLogarithmic ? exp($0) : $0) }), in: isLogarithmic ? log(range.lowerBound)...log(range.upperBound) : range)
                .controlSize(.small).labelsHidden().accessibilityLabel(name).accessibilityValue(words(value))
        }
    }
}
