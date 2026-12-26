//
//  SoundPage.swift
//  TopPresenter
//
//  Studio ▸ Sound: what is heard on the stream and in recordings. Every input is
//  one line, and so is the mix of all: what it is, how loud it is, how loud it
//  is made, on headphones, off. A line opens to all that shapes it, one at a
//  time.
//

import AVFoundation
import SwiftUI

struct SoundPage: View {
    @Environment(StreamStudio.self) private var studio
    /// The line that is open: `mix`, or the id of an input.
    @AppStorage("soundLine") private var open = Self.mix
    private static let mix = "mix"

    var body: some View {
        let desk = studio.sound
        Stage {
            StageHeader(title: AppState.SidebarItem.sound.localizedName) {
                Text(String(localized: "What is heard on the stream and in recordings. In the hall, the volume of this Mac counts.", comment: "Under the title of the page of the sound"))
            } actions: {}
        } content: { width in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    SoundLines {
                        MixLine(isOpen: open == Self.mix, width: width) { turn(Self.mix) }
                        if open == Self.mix { MixDetail(width: width - 32).modifier(OpenedLine()) }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(String(localized: "Inputs", comment: "Heading — microphones and mixing desks of the stream")).font(.system(size: 15, weight: .semibold))
                            Spacer(minLength: 8)
                            AddInputMenu { id in withAnimation(Motion.standard) { open = id.uuidString } }
                        }
                        SoundLines {
                            ForEach(desk.inputs) { input in
                                let id = input.id.uuidString
                                if input.id != desk.inputs.first?.id { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 50) }
                                InputLine(input: input, isOpen: open == id, width: width) { turn(id) }
                                if open == id { InputDetail(input: input, width: width - 32).modifier(OpenedLine()) }
                            }
                        }
                    }
                }
                .frame(width: width, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .pageDetail(String(localized: "Inputs: \(desk.inputs.count)", comment: "Under the title of the window — of the sound"))
        .onAppear { studio.look(true) }
        .onDisappear {
            studio.look(false)
            desk.isListening = false
        }
    }

    private func turn(_ line: String) { withAnimation(Motion.standard) { open = open == line ? "" : line } }
}

/// Lines on one card.
private struct SoundLines<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        VStack(spacing: 0, content: content).background(Palette.raised, in: shape).clipShape(shape).overlay { shape.strokeBorder(Palette.hairline) }
    }
}

private struct OpenedLine: ViewModifier {
    func body(content: Content) -> some View { content.padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 18).transition(.opacity) }
}

extension SoundInput {
    var title: String { device == nil ? String(localized: "TopPresenter", comment: "An input of the sound — videos and songs the app plays")
        : name.allSatisfy(\.isWhitespace) ? String(localized: "Input", comment: "Heading — of the sound") : name }
}

// MARK: - One more

private struct AddInputMenu: View {
    let added: (SoundInput.ID) -> Void
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let devices = pm.devices, desk = studio.sound
        // A desk with 16 channels can be added 16 times.
        let free = devices.microphones.filter { device in
            let used = desk.inputs.filter { $0.device == device.id }
            return used.isEmpty || (used.flatMap { $0.channels ?? [0, 1] }.max() ?? 0) + 1 < device.channels
        }
        Menu {
            if devices.microphoneAccess == .unasked {
                Button(String(localized: "Allow microphones…", comment: "Menu — macOS asks whether the app may use the microphones"), systemImage: "mic") { Task { await devices.ask(.audio) } }
            } else if devices.microphoneAccess == .denied {
                Button(String(localized: "Allow microphones in System Settings…", comment: "Menu"), systemImage: "mic.slash") { CaptureDevices.openSettings(.audio) }
            } else if free.isEmpty {
                Text(String(localized: "No other microphone is connected", comment: "Menu — in place of the microphones"))
            }
            ForEach(free) { device in
                let isAgain = desk.inputs.contains { $0.device == device.id }
                Button(isAgain ? String(localized: "\(device.name): next channel", comment: "Menu — another channel of a mixing desk") : device.name, systemImage: device.channels > 2 ? "slider.vertical.3" : "mic") {
                    if let id = desk.add(device) { added(id) }
                }
            }
        } label: { Label(String(localized: "Add an input", comment: "Button — a microphone or a mixing desk"), systemImage: "plus") }
            .menuStyle(.button).buttonStyle(.smallTile).menuIndicator(.hidden).fixedSize()
            .task { if devices.microphoneAccess == .granted { devices.watch() } }
    }
}

// MARK: - A line

/// The same places in every line, so that levels and volumes stand under each
/// other.
private struct SoundLine<Note: View, Buttons: View>: View {
    let systemImage: String
    var isWarning = false
    let title: String
    /// nil: the mix.
    let level: UUID?
    let gain: Double
    let volume: String
    let isOpen: Bool
    let width: CGFloat
    let set: (Double) -> Void
    let turn: () -> Void
    @ViewBuilder let note: () -> Note
    @ViewBuilder let buttons: () -> Buttons
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 14) {
            Button(action: turn) {
                HStack(spacing: 12) {
                    Image(systemName: systemImage).font(.system(size: 15)).foregroundStyle(isWarning ? Palette.warning : Palette.secondary).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 13, weight: .semibold)).truncationMode(.middle).help(title)
                        note().font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .frame(width: width < 640 ? 150 : 210)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            VStack(spacing: 7) {
                LevelMeter(of: level, height: 7)
                Fader(value: gain, name: volume, set: set).frame(height: 18)
            }
            Text(verbatim: gain <= SoundInput.gains.lowerBound ? "−∞" : Decibels.words(gain)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.secondary).frame(width: 58, alignment: .trailing)
            HStack(spacing: 6, content: buttons).frame(width: 74)
            Button(action: turn) { DockChevron(isOpen: isOpen).frame(width: 24, height: 28).contentShape(.rect) }.buttonStyle(.plain)
                .accessibilityLabel(isOpen ? String(localized: "Hide the settings", comment: "Accessibility — of an input of the sound") : String(localized: "Show the settings", comment: "Accessibility — of an input of the sound"))
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .frame(height: 64)
        .background(.primary.opacity(isHovered && !isOpen ? 0.03 : 0))
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

private struct InputLine: View {
    let input: SoundInput
    let isOpen: Bool
    let width: CGFloat
    let turn: () -> Void
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let desk = studio.sound, isThere = input.device == nil || pm.devices.microphones.contains { $0.id == input.device }
        SoundLine(systemImage: input.device == nil ? "play.rectangle" : isThere ? "mic" : "mic.slash", isWarning: !isThere, title: input.title, level: input.id, gain: input.gain,
                  volume: String(localized: "Volume of \(input.title)", comment: "Accessibility — a fader"), isOpen: isOpen, width: width, set: { new in desk.change(input.id) { $0.gain = new } }, turn: turn) {
            if isThere { Text(kind) } else { Text(String(localized: "Not connected", comment: "State of a destination")).foregroundStyle(Palette.warning) }
        } buttons: {
            let isAlone = desk.soloed.contains(input.id)
            Button { desk.solo(input.id, !isAlone) } label: { Image(systemName: "headphones") }.buttonStyle(TileButtonStyle(isOn: isAlone, height: 28))
                .help(String(localized: "Hear it alone on the headphones", comment: "Tooltip — an input of the sound")).accessibilityLabel(String(localized: "Hear it alone on the headphones", comment: "Tooltip — an input of the sound")).accessibilityAddTraits(isAlone ? .isSelected : [])
            MuteButton(input: input)
        }
        .contextMenu {
            StartsMenu(input: input)
            if input.device != nil {
                Divider()
                Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash", role: .destructive) { desk.remove(input.id) }
            }
        }
    }

    /// What it is made for; without that, where it comes from.
    private var kind: String {
        if let start = StripStart.allCases.first(where: { $0 != .plain && $0.fits(input.strip) }) { return start.name }
        if let recipe = studio.sound.recipes.first(where: { $0.strip == input.strip }) { return recipe.name }
        if !StripStart.plain.fits(input.strip) { return String(localized: "Set by hand", comment: "Under the name of an input of the sound — none of the ready-made settings") }
        return input.device == nil ? String(localized: "Videos and songs", comment: "Under the name of an input of the sound — what the app plays") : String(localized: "Untouched", comment: "Ready-made setting of an input of the sound")
    }
}

struct MuteButton: View {
    let input: SoundInput
    var hugs = false
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        Button { studio.sound.change(input.id) { $0.isMuted.toggle() } } label: { Image(systemName: input.isMuted ? "speaker.slash.fill" : "speaker.wave.2") }
            .buttonStyle(TileButtonStyle(isOn: input.isMuted, light: .ink, height: 28, hugs: hugs))
            .help(String(localized: "Mute", comment: "Button"))
            .accessibilityLabel(String(localized: "Mute", comment: "Button"))
            .accessibilityAddTraits(input.isMuted ? .isSelected : [])
    }
}

// MARK: - The mix

private struct MixLine: View {
    let isOpen: Bool
    let width: CGFloat
    let turn: () -> Void
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let desk = studio.sound
        SoundLine(systemImage: "dot.radiowaves.left.and.right", title: String(localized: "On the stream", comment: "Heading — the level of the whole mix"), level: nil, gain: desk.master.gain,
                  volume: String(localized: "Volume of the stream", comment: "Accessibility — a fader"), isOpen: isOpen, width: width, set: { desk.master.gain = $0 }, turn: turn) {
            if desk.isWaiting {
                // With its name it did not fit, and what was cut off was the warning.
                Text(String(localized: "Headphones missing", comment: "Warning — the ones that were chosen are not connected")).foregroundStyle(Palette.warning)
                    .help(String(localized: "\(desk.outputName) is not connected", comment: "Beside the button that listens — the headphones"))
            } else { LoudnessWords() }
        } buttons: { Headphones() }
    }
}

/// The mix, or what is alone, on the headphones of this Mac. Which ones is in the
/// opened line: beside the arrow that opens it, a second arrow was mistaken for
/// it.
private struct Headphones: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let desk = studio.sound
        Button { desk.isListening.toggle() } label: { Image(systemName: desk.isWaiting ? "exclamationmark.triangle" : "headphones") }
            .buttonStyle(TileButtonStyle(isOn: desk.isListening, height: 28))
            .help(String(localized: "Plays the mix, or what is on solo, on the headphones of this Mac. The stream does not change. With loudspeakers near a microphone it whistles.", comment: "Tooltip"))
            .accessibilityLabel(String(localized: "Listen", comment: "Button — the mix, on headphones"))
            .accessibilityAddTraits(desk.isListening ? .isSelected : [])
            .task { desk.watchOutputs() }
        // Where the inputs have "Mute".
        Color.clear.frame(height: 28)
    }
}

private struct HeadphonesRow: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        @Bindable var desk = studio.sound
        HStack {
            Text(String(localized: "Headphones on", comment: "Menu — an output of the sound")).foregroundStyle(Palette.secondary).fixedSize()
            Picker(String(localized: "Headphones on", comment: "Menu — an output of the sound"), selection: $desk.output) {
                Text(String(localized: "The output of macOS", comment: "Menu — an output of the sound")).tag(String?.none)
                ForEach(desk.outputs) { Text($0.name).tag(String?.some($0.id)) }
                // The one of last Sunday, so that its absence is seen.
                if let output = desk.output, !desk.outputs.contains(where: { $0.id == output }) {
                    Text(String(localized: "\(desk.outputName) (not connected)", comment: "Menu — an output of the sound that is not there")).tag(String?.some(output))
                }
            }
            .labelsHidden().inkMenu()
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
    }
}

/// Is it good? The numbers are in the line when it is opened.
struct LoudnessWords: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 2, paused: studio.engine == nil)) { _ in
            switch (studio.engine?.mixer.masterState().loudness ?? .init()).verdict(studio.sound.master.target) {
            case .silent: Text(String(localized: "Silent", comment: "How loud the stream is: nothing is heard just now"))
            case .low: Text(String(localized: "Too quiet", comment: "How loud the stream is")).foregroundStyle(Palette.warning)
            case .good: Text(String(localized: "Loud enough", comment: "How loud the stream is: as it should be"))
            case .high: Text(String(localized: "Too loud", comment: "How loud the stream is")).foregroundStyle(Palette.warning)
            }
        }
    }
}

/// How loud it is to the ear, what it is kept at, and that it is never cut.
private struct MixDetail: View {
    let width: CGFloat
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        @Bindable var desk = studio.sound
        VStack(alignment: .leading, spacing: 18) {
            LoudnessView(target: desk.master.target)
            let layout = width >= 560 ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            layout {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $desk.master.keepsLoudness) { Text(String(localized: "Keep it even", comment: "Switch — the loudness of the stream")).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.mini)
                    Text(String(localized: "Raises quiet parts and lowers loud ones slowly, up to 12 dB, so that nobody has to reach for the volume.", comment: "Tooltip"))
                        .font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                DialRow(name: String(localized: "Loudness", comment: "Setting of the stream's sound"), value: desk.master.target, range: MasterSetting.targets, standard: -14, words: { "\($0.formatted(.number.precision(.fractionLength(0)))) LUFS" }) { desk.master.target = $0.rounded() }
                VStack(alignment: .leading, spacing: 10) {
                    DialRow(name: String(localized: "Never above", comment: "Setting of the stream's sound — the limiter"), value: desk.master.ceiling, range: MasterSetting.ceilings, standard: -1, words: Decibels.words) { desk.master.ceiling = ($0 * 10).rounded() / 10 }
                    HeldMeter(of: nil)
                }
            }
            // The whole width: the names of some devices are long.
            HeadphonesRow()
        }
    }
}

/// LUFS: loudness as the platforms measure it.
private struct LoudnessView: View {
    let target: Double
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 5, paused: studio.engine == nil)) { _ in
            let state = studio.engine?.mixer.masterState() ?? .init(), loudness = state.loudness
            VStack(alignment: .leading, spacing: 12) {
                scale(loudness.short)
                HStack(alignment: .top, spacing: 16) {
                    LiveNumber(value: words(loudness.short, "LUFS"), name: String(localized: "Now", comment: "The loudness of the last seconds"))
                    LiveNumber(value: words(loudness.whole, "LUFS"), name: String(localized: "On average", comment: "The loudness since the beginning"))
                    LiveNumber(value: words(loudness.peak, "dB"), name: String(localized: "Highest peak", comment: "Of the sound"))
                    LiveNumber(value: "\(state.ride.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false)))) dB", name: String(localized: "Raised by", comment: "How much is added to keep the loudness"))
                    Button(String(localized: "Measure anew", comment: "Button — the loudness"), systemImage: "arrow.counterclockwise") { studio.engine?.mixer.measureAnew() }.labelStyle(.iconOnly).buttonStyle(.quiet).padding(.trailing, -9)
                        .help(String(localized: "Measure anew", comment: "Button — the loudness"))
                }
            }
        }
    }

    private func words(_ value: Double, _ unit: String) -> String { value <= Loudness.silence ? "–" : "\(value.formatted(.number.precision(.fractionLength(1)))) \(unit)" }

    /// From -36 to -6, with the part where it should be.
    private func scale(_ value: Double) -> some View {
        VStack(spacing: 4) {
            GeometryReader { place in
                let width = place.size.width, at = { (value: Double) in Self.place(value) * width }, isRight = abs(value - target) <= 2
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.1)).frame(height: 8)
                    Capsule().fill(Palette.meter.opacity(0.4)).frame(width: at(target + 2) - at(target - 2), height: 8).offset(x: at(target - 2))
                    if value > Loudness.silence { Capsule().fill(isRight ? Palette.meter : Palette.warning).frame(width: 5, height: 18).offset(x: at(value) - 2.5) }
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 18)
            GeometryReader { place in
                ForEach([-36, -30, -24, -18, -12, -6], id: \.self) { mark in
                    Text(verbatim: "\(mark)").font(.system(size: 10)).monospacedDigit().foregroundStyle(Palette.secondary).fixedSize()
                        .position(x: min(max(Self.place(Double(mark)) * place.size.width, 9), place.size.width - 6), y: 6)
                }
            }
            .frame(height: 12)
        }
        .accessibilityHidden(true)
    }

    private static func place(_ value: Double) -> CGFloat { min(max((value + 36) / 30, 0), 1) }
}

// MARK: - Ready-made settings

extension StripStart {
    /// The level of the room is not part of it.
    func fits(_ strip: StripSetting) -> Bool {
        var mine = setting
        mine.trim = strip.trim
        return mine == strip
    }

    var name: String {
        switch self {
        case .plain: String(localized: "Untouched", comment: "Ready-made setting of an input of the sound")
        case .speech: String(localized: "Speech", comment: "Ready-made setting of an input of the sound")
        case .singing: String(localized: "Singing", comment: "Ready-made setting of an input of the sound")
        case .choir: String(localized: "Choir", comment: "Ready-made setting of an input of the sound")
        case .instrument: String(localized: "Instrument", comment: "Ready-made setting of an input of the sound")
        case .desk: String(localized: "Mixing desk", comment: "Ready-made setting of an input of the sound — the finished mix of a desk")
        }
    }
    var systemImage: String {
        switch self {
        case .plain: "circle.slash"
        case .speech: "person.wave.2"
        case .singing: "music.mic"
        case .choir: "person.3"
        case .instrument: "guitars"
        case .desk: "slider.vertical.3"
        }
    }
}

struct StartsMenu: View {
    let input: SoundInput
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let desk = studio.sound
        ForEach(StripStart.allCases, id: \.self) { start in Button(start.name, systemImage: start.systemImage) { desk.apply(start, to: input.id) } }
        if !desk.recipes.isEmpty {
            Section(String(localized: "Own", comment: "Menu — settings of the sound that were kept")) {
                ForEach(desk.recipes) { recipe in Button(recipe.name) { desk.apply(recipe, to: input.id) } }
            }
        }
    }
}
