//
//  CameraSettings.swift
//  TopPresenter
//
//  Focus, light, white and colours of a camera: those it answers for itself,
//  and those the app does to its picture.
//

import SwiftUI

extension CameraDial {
    var name: String {
        switch self {
        case .compensation: String(localized: "Brighter or darker", comment: "Setting of a camera")
        case .bright, .brightness: String(localized: "Brightness", comment: "Setting of a camera")
        case .iris: String(localized: "Iris", comment: "Setting of a camera")
        case .shutter: String(localized: "Shutter", comment: "Setting of a camera")
        case .gain: String(localized: "Gain", comment: "Setting of a camera — of its sensor")
        case .temperature: String(localized: "Colour of the light", comment: "Setting of a camera — in Kelvin")
        case .redGain: String(localized: "Red", comment: "Setting of a camera")
        case .blueGain: String(localized: "Blue", comment: "Setting of a camera")
        case .contrast: String(localized: "Contrast", comment: "Setting of a camera")
        case .saturation: String(localized: "Colourfulness", comment: "Setting of a camera")
        case .hue: String(localized: "Hue", comment: "Setting of a camera")
        case .sharpness: String(localized: "Sharpness", comment: "Setting of a camera")
        case .focus: String(localized: "Focus", comment: "Of a camera")
        }
    }
}

struct CameraSettings: View {
    let camera: StudioCamera
    let edit: () -> Void
    @Environment(StreamStudio.self) private var studio

    private var desk: CameraDesk { studio.cameras }
    private var powers: CameraPowers { desk.link(camera.id).powers ?? CameraPowers() }
    private var status: CameraStatus { desk.statuses[camera.id] ?? CameraStatus() }

    var body: some View {
        let powers = powers
        VStack(spacing: 14) {
            if case .failed(let reason) = desk.link(camera.id) { failed(reason) }
            if powers.focuses || powers.dials[.focus] != nil || powers.switches.contains(.autoFocus) {
                CameraCard(title: String(localized: "Focus", comment: "Of a camera"), auto: auto(.autoFocus)) {
                    dials([.focus], isLocked: isOn(.autoFocus))
                    if powers.pushes.contains(.focus), !isOn(.autoFocus) { push(.focus, String(localized: "Focus once", comment: "Button — of a camera")) }
                }
            }
            if has([.compensation, .bright, .iris, .shutter, .gain]) || powers.switches.contains(.autoExposure) || powers.switches.contains(.backlight) {
                CameraCard(title: String(localized: "Light", comment: "Heading — the exposure of a camera"), auto: auto(.autoExposure)) {
                    dials([.compensation], isLocked: false)
                    dials([.bright, .iris, .shutter, .gain], isLocked: isOn(.autoExposure))
                    if powers.switches.contains(.backlight) { toggle(.backlight, String(localized: "Light from behind", comment: "Switch — of a camera: a bright window behind people")) }
                }
            }
            if has([.temperature, .redGain, .blueGain]) || powers.switches.contains(.autoWhite) {
                CameraCard(title: String(localized: "White", comment: "Heading — the white balance of a camera"), auto: auto(.autoWhite)) {
                    dials([.temperature, .redGain, .blueGain], isLocked: isOn(.autoWhite))
                    if powers.pushes.contains(.white), !isOn(.autoWhite) {
                        push(.white, String(localized: "Measure on something white", comment: "Button — of a camera"))
                    }
                }
            }
            if has([.brightness, .contrast, .saturation, .hue, .sharpness]) {
                CameraCard(title: String(localized: "Picture in the camera", comment: "Heading")) { dials([.brightness, .contrast, .saturation, .hue, .sharpness], isLocked: false) }
            }
            grade
            CameraCard(title: String(localized: "Mounting", comment: "Heading — how a camera is fixed")) {
                HStack {
                    Text(String(localized: "Hangs upside down", comment: "Switch — of a camera")).font(.system(size: 12))
                    Spacer(minLength: 8)
                    Toggle(String(localized: "Hangs upside down", comment: "Switch — of a camera"), isOn: Binding(get: { camera.isUpsideDown }, set: { new in desk.change(camera.id) { $0.isUpsideDown = new } })).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                }
                Button(String(localized: "Set up…", comment: "Button"), action: edit).buttonStyle(.smallTile)
            }
        }
    }

    private func failed(_ reason: String) -> some View {
        CameraCard(title: String(localized: "Not connected", comment: "State of a destination")) {
            Text(reason).font(.system(size: 12)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(String(localized: "Try again", comment: "Button")) { desk.connect(camera.id) }.buttonStyle(.smallTile)
                Button(String(localized: "Set up…", comment: "Button"), action: edit).buttonStyle(.smallTile)
            }
        }
    }

    // MARK: - In the camera

    private func has(_ dials: [CameraDial]) -> Bool { dials.contains { powers.dials[$0] != nil } }
    private func isOn(_ which: CameraSwitch) -> Bool { powers.switches.contains(which) && status.switches[which] == true }

    private func auto(_ which: CameraSwitch) -> Binding<Bool>? {
        powers.switches.contains(which) ? Binding(get: { status.switches[which] ?? false }, set: { desk.turn(camera.id, which, $0) }) : nil
    }

    private func toggle(_ which: CameraSwitch, _ name: String) -> some View {
        HStack {
            Text(name).font(.system(size: 12))
            Spacer(minLength: 8)
            Toggle(name, isOn: Binding(get: { status.switches[which] ?? false }, set: { desk.turn(camera.id, which, $0) })).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
    }

    private func push(_ push: CameraPush, _ name: String) -> some View { Button(name) { desk.push(camera.id, push) }.buttonStyle(.smallTile) }

    @ViewBuilder private func dials(_ all: [CameraDial], isLocked: Bool) -> some View {
        ForEach(all.filter { powers.dials[$0] != nil }, id: \.self) { dial in
            if let range = powers.dials[dial], range.low < range.high {
                DialRow(name: dial.name, value: min(max(status.dials[dial] ?? range.standard ?? range.low, range.low), range.high), range: range.low...range.high, standard: range.standard, words: { words(dial, $0, range) }) { new in
                    let step = range.step > 0 ? range.step : 1
                    desk.set(camera.id, dial, range.low + ((new - range.low) / step).rounded() * step)
                }
                .disabled(isLocked).opacity(isLocked ? 0.5 : 1)
            }
        }
    }

    /// The numbers of a maker mean nothing to anybody else: how far it is.
    private func words(_ dial: CameraDial, _ value: Double, _ range: CameraPowers.Range) -> String {
        dial == .temperature && range.high > 1000 ? "\(Int(value)) K" : ((value - range.low) / (range.high - range.low)).formatted(.percent.precision(.fractionLength(0)))
    }

    // MARK: - In the app

    private var grade: some View {
        let grade = camera.grade
        func set(_ change: @escaping (inout Grade) -> Void) { desk.change(camera.id) { change(&$0.grade) } }
        func part(_ value: Double) -> String { Int((value * 100).rounded()).formatted(.number.sign(strategy: .always(includingZero: false))) }
        return CameraCard(title: String(localized: "Colours in TopPresenter", comment: "Heading — of the picture of a camera"), corner: {
            if grade != .plain { Button(String(localized: "Reset", comment: "Button")) { set { $0 = .plain } }.buttonStyle(.quiet).padding(.trailing, -9) }
        }) {
            DialRow(name: String(localized: "Brighter or darker", comment: "Setting of a camera"), value: grade.exposure, range: Grade.exposures, standard: 0, words: { $0.formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))) }) { new in set { $0.exposure = abs(new) < 0.06 ? 0 : new } }
            DialRow(name: String(localized: "Contrast", comment: "Setting of a camera"), value: grade.contrast, range: Grade.contrasts, standard: 1, words: { part($0 - 1) }) { new in set { $0.contrast = abs(new - 1) < 0.02 ? 1 : new } }
            DialRow(name: String(localized: "Colourfulness", comment: "Setting of a camera"), value: grade.saturation, range: Grade.saturations, standard: 1, words: { part($0 - 1) }) { new in set { $0.saturation = abs(new - 1) < 0.04 ? 1 : new } }
            DialRow(name: String(localized: "Cold or warm", comment: "Setting of a camera — its colours"), value: grade.warmth, range: Grade.shades, standard: 0, words: part) { new in set { $0.warmth = abs(new) < 0.04 ? 0 : new } }
            DialRow(name: String(localized: "Green or magenta", comment: "Setting of a camera — its colours"), value: grade.tint, range: Grade.shades, standard: 0, words: part) { new in set { $0.tint = abs(new) < 0.04 ? 0 : new } }
        }
    }
}

private struct CameraCard<Content: View, Corner: View>: View {
    let title: String
    var auto: Binding<Bool>?
    @ViewBuilder let corner: () -> Corner
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: TopPresenter.Corner.card, style: .continuous)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                corner()
                if let auto {
                    Text(String(localized: "Automatic", comment: "Switch — a camera sets it by itself")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    Toggle(String(localized: "Automatic", comment: "Switch — a camera sets it by itself"), isOn: auto).toggleStyle(.switch).controlSize(.mini).labelsHidden()
                }
            }
            .frame(height: 20)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Palette.raised, in: shape)
        .overlay { shape.strokeBorder(Palette.hairline) }
    }
}

extension CameraCard where Corner == EmptyView {
    init(title: String, auto: Binding<Bool>? = nil, @ViewBuilder content: @escaping () -> Content) { self.init(title: title, auto: auto, corner: { EmptyView() }, content: content) }
}

// MARK: - Setting one up

/// Only the address is asked for: the app finds out the language by itself.
struct CameraEditor: View {
    let camera: StudioCamera
    @Environment(StreamStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss

    private enum Way: String, CaseIterable { case none, usb, onvif, visca }
    @State private var name = ""
    @State private var way = Way.none
    @State private var host = ""
    @State private var port = ""
    @State private var line = ViscaCamera.Line.udp
    @State private var user = ""
    /// nil: the one that is there stays.
    @State private var password: String?
    @State private var address = ""
    @State private var isAsking = false
    @State private var found: String?
    @State private var fault: String?
    @State private var asking: Task<Void, Never>?

    private var isOnNetwork: Bool { camera.device == nil }
    private var isNew: Bool { studio.cameras[camera.id] == nil }

    var body: some View {
        SheetFrame(title: isNew ? String(localized: "Add a camera", comment: "Button") : camera.name, text: String(localized: "The address is on the camera's own page or in its menu. TopPresenter finds out how to move it and where its picture is.", comment: "Under the title — setting up a camera"), width: 520, height: 600) {
            Form {
                Section {
                    TextField(String(localized: "Name", comment: "Field"), text: $name)
                    LabeledContent(String(localized: "Address", comment: "Field — of a camera on the network")) {
                        HStack(spacing: 8) {
                            TextField("", text: $host, prompt: Text(verbatim: "192.168.1.88")).labelsHidden().onSubmit(ask)
                            Button(String(localized: "Find out", comment: "Button — how a camera is controlled"), action: ask).disabled(host.trimmingCharacters(in: .whitespaces).isEmpty || isAsking)
                        }
                    }
                    TextField(String(localized: "User", comment: "Field — of a camera"), text: $user)
                    SecureField(String(localized: "Password", comment: "Field"), text: Binding(get: { password ?? "" }, set: { password = $0 }), prompt: Text(isNew || camera.user.isEmpty ? "" : String(localized: "Saved in the keychain", comment: "In the field of a stream key that is there already")))
                } footer: {
                    HStack(spacing: 6) {
                        if isAsking { ProgressView().controlSize(.small) }
                        if let fault { Text(fault).foregroundStyle(Palette.warning) } else if let found { Label(found, systemImage: "checkmark.circle.fill").foregroundStyle(Palette.meter) }
                    }
                    .font(.system(size: 12)).frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                }
                Section(String(localized: "By hand", comment: "Heading — settings of a camera")) {
                    Picker(String(localized: "Moved by", comment: "Setting — how a camera is controlled"), selection: $way) {
                        Text(String(localized: "Nothing: only in TopPresenter", comment: "Setting — how a camera is controlled")).tag(Way.none)
                        if !isOnNetwork { Text(verbatim: "USB").tag(Way.usb) }
                        Text(verbatim: "ONVIF").tag(Way.onvif)
                        Text(verbatim: "VISCA").tag(Way.visca)
                    }
                    if way == .visca {
                        Picker(String(localized: "Line", comment: "Setting — TCP or UDP"), selection: $line) {
                            Text(verbatim: "UDP").tag(ViscaCamera.Line.udp)
                            Text(verbatim: "TCP").tag(ViscaCamera.Line.tcp)
                            Text(verbatim: "Sony").tag(ViscaCamera.Line.sony)
                        }
                    }
                    if way == .visca || way == .onvif { TextField(String(localized: "Port", comment: "Field — of a camera on the network"), text: $port, prompt: Text(verbatim: way == .onvif ? "80" : "\(line.port)")) }
                    if isOnNetwork { TextField(String(localized: "Picture", comment: "Field — the address of the picture of a camera"), text: $address, prompt: Text(verbatim: "rtsp://192.168.1.88:554/1")) }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
        } buttons: {
            Button(String(localized: "Cancel", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
            Button(String(localized: "Save", comment: "Button"), action: save).buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(!isReady)
        }
        .onAppear(perform: read)
        .onDisappear { asking?.cancel() }
    }

    private var isReady: Bool {
        guard isOnNetwork else { return true }
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty ? way != .none && !host.trimmingCharacters(in: .whitespaces).isEmpty : RtspCamera.address(address) != nil
    }

    private func read() {
        (name, user, address) = (camera.name, camera.user, camera.address)
        switch camera.reach {
        case .none: way = .none
        case .usb: way = .usb
        case .visca(let host, let port, let line): (way, self.host, self.port, self.line) = (.visca, host, port.map(String.init) ?? "", line)
        case .onvif(let host, let port): (way, self.host, self.port) = (.onvif, host, port.map(String.init) ?? "")
        }
        if isNew, !host.isEmpty { ask() }
    }

    private func ask() {
        let host = host.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty else { return }
        (isAsking, fault, found) = (true, nil, nil)
        asking?.cancel()
        asking = Task {
            // What stands in the keychain is meant as long as nothing is typed.
            let typed = isNew ? password ?? "" : password
            let login = DeviceLogin(name: user, password: typed != nil ? typed! : await studio.cameras.password(of: camera.id))
            do {
                let answer = try await CameraFinder.ask(host, port: UInt16(port), login)
                guard !Task.isCancelled else { return }
                switch answer.reach {
                case .visca(_, _, let line): (way, self.line) = (.visca, line)
                case .onvif(_, let port): (way, self.port) = (.onvif, port.map(String.init) ?? "")
                default: break
                }
                if isOnNetwork, address.isEmpty, let stream = answer.powers.stream { address = stream.absoluteString }
                if name.isEmpty { name = answer.powers.model.isEmpty ? host : answer.powers.model }
                found = [answer.powers.model.isEmpty ? way.rawValue.uppercased() : answer.powers.model,
                         answer.powers.moves ? String(localized: "turns", comment: "What a camera can do") : "", answer.powers.zooms ? String(localized: "zooms", comment: "What a camera can do") : "",
                         answer.powers.focuses ? String(localized: "focuses", comment: "What a camera can do") : ""].filter { !$0.isEmpty }.joined(separator: " · ")
            } catch {
                guard !Task.isCancelled else { return }
                fault = error.localizedDescription
            }
            isAsking = false
        }
    }

    private func save() {
        var new = camera
        let host = host.trimmingCharacters(in: .whitespaces), port = UInt16(port)
        new.name = name.trimmingCharacters(in: .whitespaces)
        if new.name.isEmpty { new.name = host.isEmpty ? String(localized: "Camera", comment: "Layer") : host }
        (new.user, new.address) = (user.trimmingCharacters(in: .whitespaces), address.trimmingCharacters(in: .whitespacesAndNewlines))
        var password = password
        // `rtsp://name:password@…`, as many papers print it: the password goes
        // where the others are.
        if let (url, login) = RtspCamera.address(new.address), let login {
            new.address = url.absoluteString
            if new.user.isEmpty { (new.user, password) = (login.name, login.password) }
        }
        new.reach = switch way {
        case .none: .none
        case .usb: .usb
        case .onvif: .onvif(host: host, port: port)
        case .visca: .visca(host: host, port: port, line: line)
        }
        guard studio.cameras.add(new, password: password) else {
            fault = String(localized: "macOS did not take the key into the keychain.", comment: "Error")
            return
        }
        studio.chosenCamera = new.id
        studio.cameras.connect(new.id)
        dismiss()
    }
}
