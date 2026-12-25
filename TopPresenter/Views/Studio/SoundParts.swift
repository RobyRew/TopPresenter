//
//  SoundParts.swift
//  TopPresenter
//
//  The parts of a mixing desk: meter, fader, dial.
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
    var isUpright = false
    /// Beside it, from the top: what the compressor holds back.
    var showsHeld = false
    var thickness: CGFloat = 8
    @Environment(StreamStudio.self) private var studio

    init(of id: UUID?, height: CGFloat = 8) { (of, thickness) = (id, height) }
    init(upright id: UUID?, showsHeld: Bool = true, thickness: CGFloat = 10) { (of, isUpright, self.showsHeld, self.thickness) = (id, true, showsHeld, thickness) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: studio.engine == nil)) { _ in
            let levels = studio.engine?.levels(), level = of.map { levels?.inputs[$0] ?? .silence } ?? levels?.mix ?? .silence
            let held = showsHeld ? (of == nil ? studio.engine?.mixer.masterState().held : level.held) ?? 0 : 0
            Canvas { context, size in
                let place = CGRect(x: 0, y: 0, width: isUpright ? thickness : size.width, height: isUpright ? size.height : thickness)
                draw(level, in: place, context)
                if showsHeld {
                    let side = CGRect(x: thickness + 3, y: 0, width: 4, height: size.height), shape = Path(roundedRect: side, cornerRadius: 2)
                    context.fill(shape, with: .color(.primary.opacity(0.1)))
                    if held > 0.2 {
                        var inside = context
                        inside.clip(to: shape)
                        // 20 decibels are all of it.
                        inside.fill(Path(CGRect(x: side.minX, y: 0, width: 4, height: size.height * min(held / 20, 1))), with: .color(Palette.warning))
                    }
                }
            }
        }
        .frame(width: isUpright ? thickness + (showsHeld ? 7 : 0) : nil, height: isUpright ? nil : thickness)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Level", comment: "How loud an input is"))
    }

    private func draw(_ level: SoundMixer.Level, in place: CGRect, _ context: GraphicsContext) {
        let bar = Path(roundedRect: place, cornerRadius: min(place.width, place.height) / 2)
        context.fill(bar, with: .color(.primary.opacity(0.12)))
        var context = context
        context.clip(to: bar)
        func part(_ from: Double, _ to: Double) -> Path {
            Path(isUpright ? CGRect(x: 0, y: place.height * (1 - to), width: place.width, height: place.height * (to - from)) : CGRect(x: place.width * from, y: 0, width: place.width * (to - from), height: place.height))
        }
        let mean = Decibels.meter(level.mean), peak = Decibels.meter(level.peak), dim = level.isGated ? 0.4 : 1
        for (from, to, colour) in [(0.0, Decibels.meter(-12.0), Palette.meter), (Decibels.meter(-12.0), Decibels.meter(-3.0), Palette.warning), (Decibels.meter(-3.0), 1.0, Palette.live)] where mean > from {
            context.fill(part(from, min(mean, to)), with: .color(colour.opacity(dim)))
        }
        if peak > 0 {
            let line = 2 / max(isUpright ? place.height : place.width, 1)
            context.fill(part(max(peak - line, 0), peak), with: .color(peak > Decibels.meter(-3.0) ? Palette.live : .primary.opacity(0.7)))
        }
    }
}

/// It goes with the hand from where it is, and never jumps to the pointer; with
/// ⇧ five times as finely. A double click puts it back to 0.
struct Fader: View {
    let value: Double
    var range = SoundInput.gains
    let name: String
    let set: (Double) -> Void
    @State private var begin: Double?
    @State private var moved = 0.0

    private static let cap = CGSize(width: 26, height: 36)
    private static let marks = [12.0, 6, 0, -6, -12, -20, -30]

    var body: some View {
        GeometryReader { place in
            let way = place.size.height - Self.cap.height, at = Decibels.fader(value)
            ZStack(alignment: .top) {
                ForEach(Self.marks.filter { $0 <= range.upperBound }, id: \.self) { mark in
                    let y = way * (1 - Decibels.fader(mark)) + Self.cap.height / 2
                    HStack(spacing: 0) {
                        Rectangle().fill(Palette.secondary.opacity(mark == 0 ? 0.9 : 0.4)).frame(width: mark == 0 ? 9 : 6, height: 1)
                        Spacer()
                        Text(verbatim: mark > 0 ? "+\(Int(mark))" : "\(Int(mark))").font(.system(size: 9)).monospacedDigit().foregroundStyle(Palette.secondary).frame(width: 18, alignment: .trailing)
                    }
                    .frame(height: 1).offset(y: y)
                }
                RoundedRectangle(cornerRadius: 2).fill(.primary.opacity(0.16)).frame(width: 4).padding(.vertical, Self.cap.height / 2 - 4)
                cap.offset(y: way * (1 - at))
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 1).onChanged { drag in
                let isFine = NSEvent.modifierFlags.contains(.shift)
                if begin == nil { (begin, moved) = (at, 0) }
                guard let begin else { return }
                let step = -(drag.translation.height - moved) / max(way, 1) * (isFine ? 0.2 : 1)
                moved = drag.translation.height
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

    private var cap: some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(LinearGradient(colors: [Color(light: 0xFFFFFF, dark: 0x6A6A72), Color(light: 0xD9D9DE, dark: 0x45454B)], startPoint: .top, endPoint: .bottom))
            .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.hairline) }
            .overlay { Rectangle().fill(Palette.ink).frame(height: 2).padding(.horizontal, 4) }
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .frame(width: Self.cap.width, height: Self.cap.height)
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
