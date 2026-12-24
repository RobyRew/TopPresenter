//
//  SoundPage.swift
//  TopPresenter
//
//  Studio ▸ Sound: what is heard on the stream and in the recording, how loud
//  each is, and whether it is there at all.
//

import AVFoundation
import SwiftUI

struct SoundPage: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        Stage {
            StageHeader(title: AppState.SidebarItem.sound.localizedName) {
                Text(String(localized: "What is heard on the stream and in recordings. In the hall, the volume of this Mac counts.", comment: "Under the title of the page of the sound"))
            } actions: { AddInputMenu() }
        } content: { width in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(studio.sound.inputs) { InputRow(input: $0) }
                    MixRow()
                }
                .frame(width: width, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .pageDetail(String(localized: "Inputs: \(studio.sound.inputs.count)", comment: "Under the title of the window — of the sound"))
        .onAppear { studio.look(true) }
        .onDisappear { studio.look(false) }
    }
}

private struct AddInputMenu: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let devices = pm.devices, known = Set(studio.sound.inputs.compactMap(\.device))
        Menu {
            if devices.microphoneAccess == .unasked {
                Button(String(localized: "Allow microphones…", comment: "Menu — macOS asks whether the app may use the microphones"), systemImage: "mic") { Task { await devices.ask(.audio) } }
            } else if devices.microphoneAccess == .denied {
                Button(String(localized: "Allow microphones in System Settings…", comment: "Menu"), systemImage: "mic.slash") { CaptureDevices.openSettings(.audio) }
            } else if devices.microphones.allSatisfy({ known.contains($0.id) }) {
                Text(String(localized: "No other microphone is connected", comment: "Menu — in place of the microphones"))
            }
            ForEach(devices.microphones.filter { !known.contains($0.id) }) { device in Button(device.name, systemImage: "mic") { studio.sound.add(device) } }
        } label: { Label(String(localized: "Add an input", comment: "Button — a microphone or a mixing desk"), systemImage: "plus") }
            .menuStyle(.button).menuIndicator(.hidden).fixedSize()
            .task { if devices.microphoneAccess == .granted { devices.watch() } }
    }
}

extension SoundInput {
    var title: String { device == nil ? String(localized: "Videos and sounds of TopPresenter", comment: "An input of the sound") : name }
}

private struct InputRow: View {
    let input: SoundInput
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let isThere = input.device == nil || pm.devices.microphones.contains { $0.id == input.device }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: input.device == nil ? "play.rectangle" : "mic").font(.system(size: 14)).foregroundStyle(Palette.secondary).frame(width: 20)
                Text(input.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                if !isThere, pm.devices.microphoneAccess == .granted {
                    Text(String(localized: "Not connected", comment: "Output state — there is no screen for it")).font(.system(size: 12)).foregroundStyle(Palette.warning)
                }
                Spacer(minLength: 8)
                if input.device != nil { delay }
                MuteButton(input: input)
                if input.device != nil {
                    Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "xmark") { studio.sound.remove(input.id) }.labelStyle(.iconOnly).buttonStyle(.quiet).padding(.trailing, -9)
                }
            }
            .frame(height: 28)
            HStack(spacing: 14) {
                LevelMeter(of: input.id)
                GainSlider(input: input).frame(width: 220)
            }
        }
        .padding(14)
        .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
    }

    private var delay: some View {
        HStack(spacing: 6) {
            Text(String(localized: "Later by", comment: "Setting of a microphone — a delay")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            Text(verbatim: "\(Int(input.delay)) ms").font(.system(size: 12)).monospacedDigit().frame(width: 52, alignment: .trailing)
            Stepper("", value: Binding(get: { input.delay }, set: { new in studio.sound.change(input.id) { $0.delay = new } }), in: 0...1000, step: 10).labelsHidden().controlSize(.small)
        }
        .help(String(localized: "The picture of a camera comes later than the sound. Clap your hands before it and set this until both fit.", comment: "Tooltip"))
    }
}

struct MuteButton: View {
    let input: SoundInput
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        Button(String(localized: "Mute", comment: "Button"), systemImage: input.isMuted ? "speaker.slash.fill" : "speaker.wave.2") { studio.sound.change(input.id) { $0.isMuted.toggle() } }
            .labelStyle(.iconOnly)
            .buttonStyle(TileButtonStyle(isOn: input.isMuted, light: .ink, height: 28, hugs: true))
            .help(String(localized: "Mute", comment: "Button"))
            .accessibilityAddTraits(input.isMuted ? .isSelected : [])
    }
}

struct GainSlider: View {
    let input: SoundInput
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: Binding(get: { input.gain }, set: { new in studio.sound.change(input.id) { $0.gain = abs(new) < 0.7 ? 0 : new } }).snapped(0.5), in: SoundInput.gains)
                .accessibilityLabel(String(localized: "Volume", comment: "Slider"))
            Text(verbatim: input.gain <= SoundInput.gains.lowerBound ? "−∞" : "\(input.gain.formatted(.number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))) dB")
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.secondary).frame(width: 44, alignment: .trailing)
        }
    }
}

/// What goes out, after the faders.
private struct MixRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "On the stream", comment: "Heading — the level of the whole mix")).font(.system(size: 13, weight: .semibold))
            LevelMeter(of: nil)
        }
        .padding(14)
        .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
    }
}

/// Green to where it is loud enough, amber near the top, red where it is cut.
struct LevelMeter: View {
    /// nil: the mix.
    var of: UUID?
    var height: CGFloat = 8
    @Environment(StreamStudio.self) private var studio

    init(of id: UUID?, height: CGFloat = 8) { (of, self.height) = (id, height) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { _ in
            let levels = studio.engine?.levels(), level = of.map { levels?.inputs[$0] ?? .silence } ?? levels?.mix ?? .silence
            Canvas { context, size in
                let bar = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
                context.fill(bar, with: .color(.primary.opacity(0.12)))
                context.clip(to: bar)
                let mean = part(level.mean), peak = part(level.peak)
                for (from, to, colour) in [(0.0, part(decibels: -12), Palette.meter), (part(decibels: -12), part(decibels: -3), Palette.warning), (part(decibels: -3), 1.0, Palette.live)] where mean > from {
                    context.fill(Path(CGRect(x: from * size.width, y: 0, width: (min(mean, to) - from) * size.width, height: size.height)), with: .color(colour))
                }
                if peak > 0 { context.fill(Path(CGRect(x: max(peak * size.width - 2, 0), y: 0, width: 2, height: size.height)), with: .color(peak > part(decibels: -3) ? Palette.live : .primary.opacity(0.7))) }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Level", comment: "How loud an input is"))
    }

    private func part(_ value: Float) -> Double { part(decibels: SoundMixer.Level.decibels(value)) }
    private func part(decibels: Double) -> Double { min(max((decibels + 60) / 60, 0), 1) }
}

/// Beside the slides, once there is a microphone: the page has the rest.
struct SoundDock: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        if !studio.sound.microphones.isEmpty || studio.broadcast.isOnAir {
            VStack(alignment: .leading, spacing: 8) {
                DockHeading(title: String(localized: "Sound of the stream", comment: "Heading"))
                ForEach(studio.sound.inputs) { input in
                    HStack(spacing: 8) {
                        MuteButton(input: input)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(input.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                            LevelMeter(of: input.id, height: 5)
                        }
                        GainSlider(input: input).frame(width: 130)
                    }
                    .frame(height: 32)
                }
            }
            .padding(.bottom, 14)
        }
    }
}
