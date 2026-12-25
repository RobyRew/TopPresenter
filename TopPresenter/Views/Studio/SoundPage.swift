//
//  SoundPage.swift
//  TopPresenter
//
//  Studio ▸ Sound: the mixing desk of the stream and of recordings. Every input
//  is a strip with its fader; the one that is chosen opens below with all that
//  shapes it.
//

import AVFoundation
import SwiftUI

struct SoundPage: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @State private var chosen: SoundInput.ID?

    var body: some View {
        let desk = studio.sound
        Stage {
            StageHeader(title: AppState.SidebarItem.sound.localizedName) {
                Text(String(localized: "What is heard on the stream and in recordings. In the hall, the volume of this Mac counts.", comment: "Under the title of the page of the sound"))
            } actions: {
                Headphones()
                AddInputMenu { chosen = $0 }
            }
        } content: { width in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 12) {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(desk.inputs) { input in ChannelView(input: input, isChosen: input.id == (desk[chosen] ?? desk.inputs.first)?.id) { chosen = input.id } }
                            }
                            .padding(1)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        MasterView()
                    }
                    .frame(height: 400)
                    if let input = desk[chosen] ?? desk.inputs.first { ChannelDetail(input: input, width: width).id(input.id) }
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
}

extension SoundInput {
    var title: String { device == nil ? String(localized: "TopPresenter", comment: "An input of the sound — videos and songs the app plays") : name }
}

// MARK: - In the header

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

private struct Headphones: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        @Bindable var desk = studio.sound
        HStack(spacing: 0) {
            Button(String(localized: "Listen", comment: "Button — the mix, on headphones"), systemImage: desk.isWaiting ? "exclamationmark.triangle" : "headphones") { desk.isListening.toggle() }
                .buttonStyle(.quiet(isOn: desk.isListening))
                .help(String(localized: "Plays the mix, or what is on solo, on the headphones of this Mac. The stream does not change. With loudspeakers near a microphone it whistles.", comment: "Tooltip"))
                .accessibilityAddTraits(desk.isListening ? .isSelected : [])
            Menu {
                Picker(String(localized: "Headphones on", comment: "Menu — an output of the sound"), selection: $desk.output) {
                    Text(String(localized: "The output of macOS", comment: "Menu — an output of the sound")).tag(String?.none)
                    ForEach(desk.outputs) { Text($0.name).tag(String?.some($0.id)) }
                    // The one of last Sunday, so that its absence is seen.
                    if let output = desk.output, !desk.outputs.contains(where: { $0.id == output }) {
                        Text(String(localized: "\(desk.outputName) (not connected)", comment: "Menu — an output of the sound that is not there")).tag(String?.some(output))
                    }
                }
                .pickerStyle(.inline)
            } label: { Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)) }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(String(localized: "Headphones on", comment: "Menu — an output of the sound"))
            if desk.isWaiting { Text(String(localized: "\(desk.outputName) is not connected", comment: "Beside the button that listens — the headphones")).font(.system(size: 12)).foregroundStyle(Palette.warning).lineLimit(1) }
        }
        .task { desk.watchOutputs() }
    }
}

// MARK: - One strip

private struct ChannelView: View {
    let input: SoundInput
    let isChosen: Bool
    let choose: () -> Void
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let desk = studio.sound, isThere = input.device == nil || pm.devices.microphones.contains { $0.id == input.device }, shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        VStack(spacing: 8) {
            VStack(spacing: 5) {
                Image(systemName: input.device == nil ? "play.rectangle" : isThere ? "mic" : "mic.slash").font(.system(size: 13)).foregroundStyle(isThere ? Palette.secondary : Palette.warning).frame(height: 16)
                Text(input.title).font(.system(size: 12, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center).frame(height: 30, alignment: .top).help(input.title)
            }
            CurveView(strip: input.strip).frame(height: 30)
            HStack(spacing: 6) {
                LevelMeter(upright: input.id)
                Fader(value: input.gain, name: String(localized: "Volume of \(input.title)", comment: "Accessibility — a fader")) { new in desk.change(input.id) { $0.gain = new } }
            }
            Text(verbatim: input.gain <= SoundInput.gains.lowerBound ? "−∞" : Decibels.words(input.gain)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.secondary)
            HStack(spacing: 5) {
                let isAlone = desk.soloed.contains(input.id)
                Button { desk.solo(input.id, !isAlone) } label: { Image(systemName: "headphones") }.buttonStyle(TileButtonStyle(isOn: isAlone, height: 28))
                    .help(String(localized: "Hear it alone on the headphones", comment: "Tooltip — an input of the sound")).accessibilityLabel(String(localized: "Hear it alone on the headphones", comment: "Tooltip — an input of the sound")).accessibilityAddTraits(isAlone ? .isSelected : [])
                MuteButton(input: input)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 12)
        .frame(width: 112)
        .background(Palette.raised, in: shape)
        .overlay { shape.strokeBorder(isChosen ? Palette.ink : Palette.hairline, lineWidth: isChosen ? 1.5 : 1) }
        .contentShape(shape)
        .onTapGesture(perform: choose)
        .contextMenu {
            StartsMenu(input: input)
            if input.device != nil {
                Divider()
                Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash", role: .destructive) { desk.remove(input.id) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(input.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityAction(.default, choose)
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

/// What goes out: how loud it is to the ear, and that it is never cut.
private struct MasterView: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        @Bindable var desk = studio.sound
        let shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 8) {
                Text(String(localized: "On the stream", comment: "Heading — the level of the whole mix")).font(.system(size: 12, weight: .semibold)).lineLimit(1).frame(height: 20)
                HStack(spacing: 6) {
                    LevelMeter(upright: nil)
                    Fader(value: desk.master.gain, range: MasterSetting.gains, name: String(localized: "Volume of the stream", comment: "Accessibility — a fader")) { desk.master.gain = $0 }
                }
                Text(Decibels.words(desk.master.gain)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.secondary)
            }
            .frame(width: 92)
            VStack(alignment: .leading, spacing: 14) {
                LoudnessView(target: desk.master.target)
                Toggle(isOn: $desk.master.keepsLoudness) { Text(String(localized: "Keep it even", comment: "Switch — the loudness of the stream")).font(.system(size: 12)) }.toggleStyle(.switch).controlSize(.mini)
                    .help(String(localized: "Raises quiet parts and lowers loud ones slowly, up to 12 dB, so that nobody has to reach for the volume.", comment: "Tooltip"))
                DialRow(name: String(localized: "Loudness", comment: "Setting of the stream's sound"), value: desk.master.target, range: MasterSetting.targets, standard: -14, words: { "\($0.formatted(.number.precision(.fractionLength(0)))) LUFS" }) { desk.master.target = $0.rounded() }
                DialRow(name: String(localized: "Never above", comment: "Setting of the stream's sound — the limiter"), value: desk.master.ceiling, range: MasterSetting.ceilings, standard: -1, words: Decibels.words) { desk.master.ceiling = ($0 * 10).rounded() / 10 }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(width: 320)
        .background(Palette.raised, in: shape)
        .overlay { shape.strokeBorder(Palette.hairline) }
    }
}

/// LUFS: loudness as the platforms measure it.
struct LoudnessView: View {
    let target: Double
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 5, paused: studio.engine == nil)) { _ in
            let state = studio.engine?.mixer.masterState() ?? .init(), loudness = state.loudness
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(words(loudness.short)).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                    Text(verbatim: "LUFS").font(.system(size: 11)).foregroundStyle(Palette.secondary)
                    Spacer(minLength: 0)
                    Button(String(localized: "Measure anew", comment: "Button — the loudness"), systemImage: "arrow.counterclockwise") { studio.engine?.mixer.measureAnew() }.labelStyle(.iconOnly).buttonStyle(.quiet).padding(.trailing, -9)
                        .help(String(localized: "Measure anew", comment: "Button — the loudness"))
                }
                scale(loudness.short)
                VStack(spacing: 3) {
                    fact(String(localized: "On average", comment: "The loudness since the beginning"), words(loudness.whole), "LUFS")
                    fact(String(localized: "Highest peak", comment: "Of the sound"), words(loudness.peak), "dB")
                    fact(String(localized: "Raised by", comment: "How much is added to keep the loudness"), state.ride.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))), "dB")
                }
            }
        }
    }

    private func words(_ value: Double) -> String { value <= Loudness.silence ? "–" : value.formatted(.number.precision(.fractionLength(1))) }

    /// From -36 to -6, with the part where it should be.
    private func scale(_ value: Double) -> some View {
        GeometryReader { place in
            let width = place.size.width, at = { (value: Double) in min(max((value + 36) / 30, 0), 1) * width }, isRight = abs(value - target) <= 2
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.1))
                Capsule().fill(Palette.meter.opacity(0.35)).frame(width: at(target + 1) - at(target - 1)).offset(x: at(target - 1))
                if value > Loudness.silence { Capsule().fill(isRight ? Palette.meter : value > target ? Palette.warning : Palette.ink.opacity(0.7)).frame(width: 4, height: 14).offset(x: at(value) - 2) }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }

    private func fact(_ name: String, _ value: String, _ unit: String) -> some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(Palette.secondary).lineLimit(1)
            Spacer(minLength: 4)
            Text(value).monospacedDigit()
            Text(unit).foregroundStyle(Palette.secondary)
        }
        .font(.system(size: 11))
    }
}

// MARK: - Ready-made settings

extension StripStart {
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
