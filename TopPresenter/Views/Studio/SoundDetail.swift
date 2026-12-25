//
//  SoundDetail.swift
//  TopPresenter
//
//  All that shapes one input of the sound. What it is, first: a voice, a choir,
//  a desk. By hand it goes on in three parts: its tones on a curve that is
//  pulled with the pointer over what is heard, its noise and its loud moments,
//  and where it comes from.
//

import SwiftUI

struct InputDetail: View {
    let input: SoundInput
    let width: CGFloat
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @AppStorage("soundPart") private var part = Part.tones
    @State private var band = 1
    @State private var asksForName = false
    @State private var name = ""

    enum Part: String { case tones, peaks, source }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            starts
            Picker("", selection: $part) {
                Text(String(localized: "Tones", comment: "Heading — the equalizer")).tag(Part.tones)
                Text(String(localized: "Noise and peaks", comment: "Part of the settings of an input of the sound — gate, de-esser, compressor")).tag(Part.peaks)
                Text(String(localized: "Input", comment: "Heading — of the sound")).tag(Part.source)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            switch part {
            case .tones: tones
            case .peaks: peaks
            case .source: source
            }
        }
        .alert(String(localized: "Name of the setting", comment: "Dialog title — of the sound"), isPresented: $asksForName) {
            TextField(String(localized: "Name", comment: "Field"), text: $name)
            Button(String(localized: "Save", comment: "Button")) { if !name.isEmpty { studio.sound.keepRecipe(of: input.id, named: name) } }
            Button(String(localized: "Cancel", comment: "Button"), role: .cancel) {}
        }
    }

    private func change(_ change: (inout StripSetting) -> Void) { studio.sound.change(input.id) { change(&$0.strip) } }

    /// Side by side while each has room.
    private func columns<Content: View>(_ isWide: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
        return layout { content() }
    }

    // MARK: - What it is

    private var starts: some View {
        let desk = studio.sound
        return FlowLayout(hSpacing: 6, vSpacing: 6, isCentered: false) {
            ForEach(StripStart.allCases, id: \.self) { start in
                let isOn = start.fits(input.strip)
                Button(start.name, systemImage: start.systemImage) { desk.apply(start, to: input.id) }.buttonStyle(.tile(isOn: isOn)).accessibilityAddTraits(isOn ? .isSelected : [])
            }
            ForEach(desk.recipes) { recipe in
                let isOn = recipe.strip == input.strip
                Button(recipe.name) { desk.apply(recipe, to: input.id) }.buttonStyle(.tile(isOn: isOn)).accessibilityAddTraits(isOn ? .isSelected : [])
                    .contextMenu { Button(String(localized: "Remove a setting", comment: "Menu — of the sound"), systemImage: "trash", role: .destructive) { desk.removeRecipe(recipe.id) } }
            }
            Menu {
                Button(String(localized: "Keep this setting…", comment: "Menu — of the sound"), systemImage: "plus") { (name, asksForName) = (input.title, true) }
                if !desk.recipes.isEmpty {
                    Menu(String(localized: "Remove a setting", comment: "Menu — of the sound")) { ForEach(desk.recipes) { recipe in Button(recipe.name, role: .destructive) { desk.removeRecipe(recipe.id) } } }
                }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
        }
    }

    // MARK: - Tones

    private var tones: some View {
        let strip = input.strip, band = min(band, strip.bands.count - 1), one = strip.bands[band], isWide = width >= 680
        return columns(isWide) {
            EqualizerView(strip: strip, chosen: $band, change: change).frame(height: isWide ? 262 : 200).disabled(!strip.hasEqualizer).opacity(strip.hasEqualizer ? 1 : 0.5)
                // What is heard is drawn behind the curve.
                .onChange(of: input.id, initial: true) { old, new in
                    if old != new { studio.engine?.mixer.unwatch(old) }
                    studio.engine?.mixer.watch(new)
                }
                .onChange(of: studio.engine == nil) { studio.engine?.mixer.watch(input.id) }
                .onDisappear { studio.engine?.mixer.unwatch(input.id) }
            VStack(alignment: .leading, spacing: 14) {
                SoundPart(title: String(localized: "Equalizer", comment: "Switch — of an input of the sound, over its four bands"), isOn: strip.hasEqualizer, turn: { new in change { $0.hasEqualizer = new } }) {
                    HStack(spacing: 6) {
                        ForEach(strip.bands.indices, id: \.self) { index in
                            Button("\(index + 1)") { self.band = index }.buttonStyle(TileButtonStyle(isOn: index == band, height: 28)).help(name(index))
                                .accessibilityLabel(name(index)).accessibilityAddTraits(index == band ? .isSelected : [])
                        }
                        Button(String(localized: "Flat", comment: "Button — the equalizer changes nothing")) { change { strip in for index in strip.bands.indices { strip.bands[index].gain = 0 } } }.buttonStyle(.quiet).disabled(strip.bands.allSatisfy { $0.gain == 0 })
                    }
                    DialRow(name: name(band), value: one.frequency, range: StripSetting.frequencies, isLogarithmic: true, words: Decibels.hertz) { new in change { $0.bands[band].frequency = new } }
                    DialRow(name: String(localized: "Louder or quieter", comment: "Setting of the equalizer"), value: one.gain, range: StripSetting.gains, standard: 0, words: Decibels.words) { new in change { $0.bands[band].gain = abs(new) < 0.4 ? 0 : (new * 10).rounded() / 10 } }
                    // A shelf has none: the space stays, so that nothing jumps.
                    DialRow(name: String(localized: "Narrowness", comment: "Setting of the equalizer"), value: one.width, range: StripSetting.widths, standard: 1, isLogarithmic: true, words: { $0.formatted(.number.precision(.fractionLength(1))) }) { new in change { $0.bands[band].width = new } }
                        .disabled(one.kind != .bell).opacity(one.kind == .bell ? 1 : 0.4)
                }
                SoundPart(title: String(localized: "Cut rumble", comment: "Switch — low tones are taken out"), isOn: strip.lowCut.isOn, turn: { new in change { $0.lowCut.isOn = new } }) {
                    DialRow(name: String(localized: "Below", comment: "Setting — a frequency, all under it is taken out"), value: strip.lowCut.frequency, range: StripSetting.lowCuts, standard: 90, isLogarithmic: true, words: Decibels.hertz) { new in change { $0.lowCut.frequency = new } }
                }
            }
            .frame(width: isWide ? 250 : nil)
        }
    }

    private func name(_ index: Int) -> String {
        switch index {
        case 0: String(localized: "Low", comment: "A band of the equalizer")
        case 1: String(localized: "Low middle", comment: "A band of the equalizer")
        case 2: String(localized: "High middle", comment: "A band of the equalizer")
        default: String(localized: "High", comment: "A band of the equalizer")
        }
    }

    // MARK: - Where it comes from

    private var source: some View {
        let desk = studio.sound, strip = input.strip, channels = pm.devices.microphones.first { $0.id == input.device }?.channels ?? 1
        return columns(width >= 560) {
            VStack(alignment: .leading, spacing: 14) {
                if input.device != nil {
                    HStack(spacing: 10) {
                        Text(String(localized: "Name", comment: "Field")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                        TextField(String(localized: "Name", comment: "Field"), text: Binding(get: { input.name }, set: { new in desk.change(input.id) { $0.name = new } })).textFieldStyle(.roundedBorder).labelsHidden()
                    }
                }
                if channels > 1 {
                    HStack {
                        Text(String(localized: "Channels", comment: "Setting — which channels of a mixing desk")).foregroundStyle(Palette.secondary)
                        Spacer(minLength: 8)
                        Picker("", selection: Binding(get: { input.channels ?? [0, 1] }, set: { new in desk.change(input.id) { $0.channels = new } })) {
                            ForEach(Array(stride(from: 0, to: channels - 1, by: 2)), id: \.self) { Text(verbatim: "\($0 + 1) + \($0 + 2)").tag([$0, $0 + 1]) }
                            Divider()
                            ForEach(0..<channels, id: \.self) { Text(verbatim: "\($0 + 1)").tag([$0, $0]) }
                        }
                        .labelsHidden().inkMenu()
                    }
                    .font(.system(size: 12))
                }
                DialRow(name: String(localized: "Sensitivity", comment: "Setting — the level at which an input comes in"), value: strip.trim, range: StripSetting.trims, standard: 0, words: Decibels.words) { new in change { $0.trim = abs(new) < 0.6 ? 0 : (new * 2).rounded() / 2 } }
                DialRow(name: String(localized: "Left and right", comment: "Setting — where an input is heard"), value: input.pan, range: -1...1, standard: 0, words: side) { new in desk.change(input.id) { $0.pan = abs(new) < 0.06 ? 0 : (new * 50).rounded() / 50 } }
                if input.device != nil {
                    DialRow(name: String(localized: "Later by", comment: "Setting of a microphone — a delay"), value: input.delay, range: SoundInput.delays, standard: 0, words: { "\(Int($0)) ms" }) { new in desk.change(input.id) { $0.delay = (new / 5).rounded() * 5 } }
                        .help(String(localized: "The picture of a camera comes later than the sound. Clap your hands before it and set this until both fit.", comment: "Tooltip"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(get: { input.leads }, set: { new in desk.change(input.id) { $0.leads = new; if new { $0.yields = false } } })) { Text(String(localized: "Others are lowered while somebody speaks here", comment: "Switch — of an input of the sound")).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
                Toggle(isOn: Binding(get: { input.yields }, set: { new in desk.change(input.id) { $0.yields = new; if new { $0.leads = false } } })) { Text(String(localized: "Is lowered while somebody speaks", comment: "Switch — of an input of the sound")).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
                if input.device != nil {
                    Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash", role: .destructive) { desk.remove(input.id) }.buttonStyle(.smallTile).padding(.top, 6)
                }
            }
            .toggleStyle(.switch).controlSize(.mini).font(.system(size: 12))
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func side(_ value: Double) -> String {
        value == 0 ? String(localized: "Middle", comment: "Where an input is heard") : "\(value < 0 ? String(localized: "Left", comment: "Where an input is heard") : String(localized: "Right", comment: "Where an input is heard")) \(Int(abs(value) * 100)) %"
    }

    // MARK: - Noise, sharp sounds, loud moments

    private var peaks: some View {
        let gate = input.strip.gate, soft = input.strip.softener, press = input.strip.compressor
        return columns(width >= 620) {
            SoundPart(title: String(localized: "Noise in pauses", comment: "Heading — the noise gate"), isOn: gate.isOn, turn: { new in change { $0.gate.isOn = new } }) {
                DialRow(name: String(localized: "Closes under", comment: "Setting of the noise gate"), value: gate.threshold, range: StripSetting.gates, standard: -48, words: Decibels.words) { new in change { $0.gate.threshold = new.rounded() } }
                DialRow(name: String(localized: "Quieter by", comment: "Setting of the noise gate"), value: gate.range, range: StripSetting.ranges, standard: 14, words: { "\(Int($0.rounded())) dB" }) { new in change { $0.gate.range = new.rounded() } }
            }
            SoundPart(title: String(localized: "Sharp S sounds", comment: "Heading — the de-esser"), isOn: soft.isOn, turn: { new in change { $0.softener.isOn = new } }) {
                DialRow(name: String(localized: "Softens above", comment: "Setting of the de-esser — a level"), value: soft.threshold, range: StripSetting.thresholds, standard: -30, words: Decibels.words) { new in change { $0.softener.threshold = new.rounded() } }
                DialRow(name: String(localized: "From the tone", comment: "Setting of the de-esser — a frequency"), value: soft.frequency, range: 3000...12_000, standard: 6500, isLogarithmic: true, words: Decibels.hertz) { new in change { $0.softener.frequency = new } }
            }
            SoundPart(title: String(localized: "Loud moments", comment: "Heading — the compressor"), isOn: press.isOn, turn: { new in change { $0.compressor.isOn = new } }) {
                DialRow(name: String(localized: "Holds back above", comment: "Setting of the compressor — a level"), value: press.threshold, range: StripSetting.thresholds, standard: -20, words: Decibels.words) { new in change { $0.compressor.threshold = new.rounded() } }
                DialRow(name: String(localized: "How strongly", comment: "Setting of the compressor — a ratio"), value: press.ratio, range: StripSetting.ratios, standard: 3, isLogarithmic: true, words: { "\($0.formatted(.number.precision(.fractionLength(1)))) : 1" }) { new in change { $0.compressor.ratio = (new * 10).rounded() / 10 } }
                DialRow(name: String(localized: "Raise all by", comment: "Setting of the compressor"), value: press.makeUp, range: StripSetting.makeUps, standard: 0, words: Decibels.words) { new in change { $0.compressor.makeUp = (new * 2).rounded() / 2 } }
                HeldMeter(of: input.id)
            }
        }
    }
}

/// A name with its switch, and what it does under both.
private struct SoundPart<Content: View>: View {
    let title: String
    let isOn: Bool
    let turn: (Bool) -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Toggle(title, isOn: Binding(get: { isOn }, set: { turn($0) })).toggleStyle(.switch).controlSize(.mini).labelsHidden()
            }
            .frame(height: 20)
            Group(content: content).disabled(!isOn).opacity(isOn ? 1 : 0.5)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - The curve

/// What the tones of an input become: 20 Hz to 20 kHz across, 18 decibels up
/// and down.
nonisolated enum ToneCurve {
    static let rate = 44_100.0, low = 20.0, high = 20_000.0, top = 18.0

    static func x(_ frequency: Double, _ width: CGFloat) -> CGFloat { width * log(frequency / low) / log(high / low) }
    static func frequency(_ x: CGFloat, _ width: CGFloat) -> Double { low * pow(high / low, min(max(x / max(width, 1), 0), 1)) }
    static func y(_ decibels: Double, _ height: CGFloat) -> CGFloat { height / 2 * (1 - min(max(decibels, -top), top) / top) }
    static func decibels(_ y: CGFloat, _ height: CGFloat) -> Double { top * (1 - Double(y / max(height / 2, 1))) }

    static func path(_ strip: StripSetting, _ size: CGSize) -> Path {
        var shapes = strip.hasEqualizer ? strip.bands.filter { $0.gain != 0 }.map { Biquad.Shape.of($0, rate: rate) } : []
        if strip.lowCut.isOn { shapes += [0.5412, 1.3066].map { .lowCut(strip.lowCut.frequency, width: $0, rate: rate) } }
        return Path { path in
            for x in stride(from: 0, through: size.width, by: 2) {
                let frequency = frequency(x, size.width), point = CGPoint(x: x, y: y(shapes.reduce(0) { $0 + $1.decibels(at: frequency, rate: rate) }, size.height))
                if x == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }
}

/// The points are pulled: across for the tone, up and down for how loud. Behind
/// them is what is heard now.
private struct EqualizerView: View {
    let strip: StripSetting
    @Binding var chosen: Int
    let change: ((inout StripSetting) -> Void) -> Void
    @Environment(StreamStudio.self) private var studio
    @State private var spectrum = Spectrum()

    var body: some View {
        GeometryReader { place in
            let size = place.size
            ZStack(alignment: .topLeading) {
                grid
                TimelineView(.animation(minimumInterval: 1 / 24, paused: studio.engine == nil)) { _ in
                    let bands = studio.engine.map { spectrum.take($0.mixer.watchedSound(), rate: ToneCurve.rate) } ?? []
                    Canvas { context, size in
                        guard !bands.isEmpty else { return }
                        // -84 decibels at the foot, 0 at the top.
                        let step = size.width / CGFloat(bands.count), points = bands.enumerated().map { CGPoint(x: (CGFloat($0) + 0.5) * step, y: size.height * (1 - CGFloat(max($1 + 84, 0) / 84))) }
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: size.height))
                        for point in points { path.addLine(to: point) }
                        path.addLine(to: CGPoint(x: size.width, y: size.height))
                        context.fill(path, with: .color(Palette.meter.opacity(0.28)))
                    }
                }
                Canvas { context, size in context.stroke(ToneCurve.path(strip, size), with: .color(Palette.ink), style: StrokeStyle(lineWidth: 2, lineJoin: .round)) }.allowsHitTesting(false)
                ForEach(strip.bands.indices, id: \.self) { index in handle(index, size) }
            }
            .coordinateSpace(.named("curve"))
        }
        .background(Palette.stage)
        .clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Palette.hairline) }
    }

    private var grid: some View {
        Canvas { context, size in
            for frequency in [50.0, 100, 200, 500, 1000, 2000, 5000, 10_000] {
                let x = ToneCurve.x(frequency, size.width)
                context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.primary.opacity(0.07)))
                context.draw(Text(verbatim: frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))").font(.system(size: 9)).foregroundStyle(Palette.secondary), at: CGPoint(x: x + 3, y: size.height - 8), anchor: .leading)
            }
            for decibels in [-12.0, -6, 0, 6, 12] {
                let y = ToneCurve.y(decibels, size.height)
                context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.primary.opacity(decibels == 0 ? 0.2 : 0.07)))
                context.draw(Text(verbatim: decibels > 0 ? "+\(Int(decibels))" : "\(Int(decibels))").font(.system(size: 9)).foregroundStyle(Palette.secondary), at: CGPoint(x: 4, y: y - 7), anchor: .leading)
            }
        }
        .accessibilityHidden(true)
    }

    private func handle(_ index: Int, _ size: CGSize) -> some View {
        let band = strip.bands[index], isChosen = index == chosen
        return Circle().fill(isChosen ? Palette.ink : Palette.raised).frame(width: 22, height: 22)
            .overlay { Circle().strokeBorder(Palette.ink, lineWidth: 1.5) }
            .overlay { Text(verbatim: "\(index + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(isChosen ? Palette.onInk : Palette.ink) }
            .contentShape(.circle.inset(by: -6))
            .position(x: ToneCurve.x(band.frequency, size.width), y: ToneCurve.y(band.gain, size.height))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("curve")).onChanged { drag in
                chosen = index
                change { strip in
                    strip.bands[index].frequency = min(max(ToneCurve.frequency(drag.location.x, size.width), StripSetting.frequencies.lowerBound), StripSetting.frequencies.upperBound)
                    let gain = min(max(ToneCurve.decibels(drag.location.y, size.height), StripSetting.gains.lowerBound), StripSetting.gains.upperBound)
                    strip.bands[index].gain = abs(gain) < 0.5 ? 0 : (gain * 10).rounded() / 10
                }
            })
            .simultaneousGesture(TapGesture(count: 2).onEnded { change { $0.bands[index].gain = 0 } })
            .simultaneousGesture(TapGesture().onEnded { chosen = index })
            .accessibilityElement()
            .accessibilityLabel(String(localized: "Band \(index + 1)", comment: "Accessibility — of the equalizer"))
            .accessibilityValue("\(Decibels.hertz(band.frequency)), \(Decibels.words(band.gain))")
            .accessibilityAdjustableAction { step in change { strip in strip.bands[index].gain = min(max(strip.bands[index].gain + (step == .increment ? 1 : -1), StripSetting.gains.lowerBound), StripSetting.gains.upperBound) } }
    }
}

// MARK: - On the page of the stream

/// The same lines, shorter, for whoever runs the stream: is it heard, and is it
/// loud enough. The rest is on its page.
struct SoundSummary: View {
    @Environment(StreamStudio.self) private var studio
    @Environment(AppState.self) private var appState: AppState?

    var body: some View {
        let desk = studio.sound, shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(AppState.SidebarItem.sound.localizedName).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 8)
                if let appState { Button(String(localized: "Mixer", comment: "Button — opens the page of the sound"), systemImage: "slider.vertical.3") { appState.selectedSidebarItem = .sound }.buttonStyle(.smallTile) }
            }
            VStack(spacing: 0) {
                line(String(localized: "On the stream", comment: "Heading — the level of the whole mix"), nil) { LoudnessWords().font(.system(size: 11)).foregroundStyle(Palette.secondary) } button: {
                    Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 13)).foregroundStyle(Palette.secondary)
                }
                ForEach(desk.inputs) { input in
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                    line(input.title, input.id) {} button: { MuteButton(input: input) }
                }
            }
            .padding(.horizontal, 12)
            .background(Palette.raised, in: shape)
            .overlay { shape.strokeBorder(Palette.hairline) }
        }
    }

    private func line(_ name: String, _ level: UUID?, @ViewBuilder note: () -> some View, @ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 12) {
            button().frame(width: 34)
            VStack(alignment: .leading, spacing: 1) {
                // The end says which channel of a desk it is.
                Text(name).font(.system(size: 12, weight: .medium)).truncationMode(.middle).help(name)
                note()
            }
            .lineLimit(1).frame(minWidth: 110, maxWidth: 210, alignment: .leading)
            LevelMeter(of: level, height: 6).frame(minWidth: 100, maxWidth: .infinity)
        }
        .frame(height: 44)
    }
}
