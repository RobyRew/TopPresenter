//
//  LayerControls.swift
//  TopPresenter
//
//  The layers: a table with a switch for each screen, the same switches for the
//  Room beside the slides, and the window that changes one.
//

import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct AddLayerMenu: View {
    /// The new one, to be opened at once: a text says "New text" until then.
    let added: (Layer) -> Void
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Menu {
            ForEach(Layer.Kind.allCases, id: \.self) { kind in
                Button(kind.name, systemImage: kind.systemImage) { added(pm.layers.add(Layer(kind))) }
            }
            Divider()
            Button(String(localized: "Picture or video…", comment: "Menu — a new layer from a file"), systemImage: "photo") {
                guard let file = VisualFilePanel.choose(), let layer = Layer(file: file) else { return }
                added(pm.layers.add(layer))
            }
            Menu(String(localized: "Camera", comment: "Menu — a new layer"), systemImage: "video") {
                CameraChoices { added(pm.layers.add(Layer(camera: $0, isSmall: true))) }
            }
        } label: { Label(String(localized: "Add a layer", comment: "Button"), systemImage: "plus") }
            .menuStyle(.button).menuIndicator(.hidden).fixedSize()
    }
}

/// The cameras there are, or why there are none. macOS asks only when the
/// operator wants one.
struct CameraChoices: View {
    let chosen: (CaptureDevice) -> Void
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let devices = pm.devices
        switch devices.cameraAccess {
        case .unasked:
            Button(String(localized: "Allow cameras…", comment: "Menu — macOS asks whether the app may use the cameras"), systemImage: "video") { Task { await devices.ask(.video) } }
        case .denied:
            Button(String(localized: "Allow cameras in System Settings…", comment: "Menu"), systemImage: "video.slash") { CaptureDevices.openSettings(.video) }
        case .granted:
            if devices.cameras.isEmpty { Text(String(localized: "No camera is connected", comment: "Menu — in place of the cameras")) }
            ForEach(devices.cameras) { camera in Button(camera.name) { chosen(camera) } }
        }
    }
}

/// A row for each layer, a column for each screen. A switch is seen at once.
struct LayersTable: View {
    @Environment(PresentationManager.self) private var pm
    @State private var edited: Layer.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Layers", comment: "Heading — what lies over the slides")).font(.system(size: 15, weight: .semibold))
                Text(String(localized: "Over every slide until you switch them off: a clock, a logo, an announcement. A switch is seen at once.", comment: "Beside the heading of the layers"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                Spacer(minLength: 8)
                AddLayerMenu { edited = $0.id }.buttonStyle(.smallTile)
            }
            if !pm.layers.all.isEmpty { table }
        }
        .sheet(item: Binding(get: { edited.flatMap { pm.layers[$0] } }, set: { edited = $0?.id })) { LayerEditor(id: $0.id) }
    }

    private var table: some View {
        ScrollView(.horizontal) {
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 0) {
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    heading(String(localized: "Room", comment: "The main screen, that people look at"))
                    ForEach(pm.screens.all) { heading($0.name) }
                    Color.clear.frame(width: 1, height: 1)
                }
                .frame(height: 32)
                // The one in front first, as in the look editor.
                ForEach(pm.layers.all.reversed()) { layer in
                    Rectangle().fill(Palette.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        Button { edited = layer.id } label: {
                            HStack(spacing: 10) {
                                LayerPicture(layer: layer).frame(width: 58, height: 33)
                                Text(layer.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        LayerSwitch(layer: layer, screen: Layers.room, name: String(localized: "Room", comment: "The main screen, that people look at"))
                        ForEach(pm.screens.all) { LayerSwitch(layer: layer, screen: $0.id, name: $0.name) }
                        Menu { LayerMenu(layer: layer) { edited = layer.id } } label: { Image(systemName: "ellipsis") }
                            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
                            .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
                    }
                    .frame(height: 52)
                    .contextMenu { LayerMenu(layer: layer) { edited = layer.id } }
                }
            }
            .padding(.horizontal, 14)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
    }

    private func heading(_ name: String) -> some View {
        Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary).lineLimit(1)
    }
}

private struct LayerSwitch: View {
    let layer: Layer
    let screen: UUID
    let name: String
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Toggle("\(layer.name), \(name)", isOn: Binding(get: { pm.layers.isOn(layer.id, screen) }, set: { pm.layers.set(layer.id, $0, on: screen) }))
            .toggleStyle(.switch).controlSize(.small).labelsHidden()
    }
}

private struct LayerMenu: View {
    let layer: Layer
    let edit: () -> Void
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Button(String(localized: "Editează", comment: "Button"), systemImage: "pencil", action: edit)
        Button(String(localized: "Duplică", comment: "Context menu"), systemImage: "plus.square.on.square") {
            var copy = layer
            copy.id = UUID()
            pm.layers.add(copy)
        }
        Button(String(localized: "Adu în față", comment: "Z-order"), systemImage: "square.3.layers.3d.top.filled") {
            guard let place = pm.layers.all.firstIndex(where: { $0.id == layer.id }) else { return }
            pm.layers.move(from: [place], to: pm.layers.all.count)
        }
        Divider()
        Button(String(localized: "Șterge", comment: "Context menu"), systemImage: "trash", role: .destructive) { pm.layers.remove(layer.id) }
    }
}

/// The layer alone, on black.
struct LayerPicture: View {
    let layer: Layer
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let screen = pm.displays.picture.frame.size
        GeometryReader { geometry in
            LayerStack(layers: [layer], key: "song", slide: EditorSample.slide(for: "song", pm: pm, next: nil, picture: nil),
                       canvas: BoxCanvas(size: geometry.size, screen: screen), surface: .preview)
        }
        .background(.black)
        .clipShape(.rect(cornerRadius: 4, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.hairline) }
    }
}

/// Beside the slides: those of the Room. Not there while there are no layers.
struct LayerSwitches: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        if !pm.layers.all.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                DockHeading(title: String(localized: "Layers", comment: "Heading — what lies over the slides"))
                FlowLayout(hSpacing: 6, vSpacing: 6, isCentered: false) {
                    ForEach(pm.layers.all.reversed()) { layer in
                        let isOn = pm.layers.isOn(layer.id, Layers.room)
                        Button(layer.name, systemImage: layer.systemImage) { pm.layers.set(layer.id, !isOn, on: Layers.room) }
                            .buttonStyle(TileButtonStyle(isOn: isOn, height: 28, hugs: true))
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
        }
    }
}

// MARK: - Changing one

struct LayerEditor: View {
    let id: Layer.ID
    @Environment(PresentationManager.self) private var pm
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let layer = pm.layers[id] {
            VStack(spacing: 0) {
                canvas(layer).padding(20)
                Form {
                    switch layer.content {
                    case .text(let box): text(box)
                    case .media(let box): media(box)
                    case .camera(let box): camera(box)
                    case .message, .poll: EmptyView()
                    }
                    place(layer)
                    TextField(String(localized: "Name", comment: "Field"), text: value(\.name, layer))
                }
                .formStyle(.grouped).scrollContentBackground(.hidden)
                HStack {
                    Spacer()
                    Button(String(localized: "Gata", comment: "Done button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.defaultAction)
                }
                .padding(16)
            }
            .frame(width: 560, height: 700)
            .background(Palette.panel)
        }
    }

    /// Dragged to its place over the slide that is on the screen.
    private func canvas(_ layer: Layer) -> some View {
        let display = pm.displays.picture, key = pm.liveContent.isLive ? pm.outputProfileKey : "song"
        let slide = pm.liveContent.isLive ? pm.liveContent.slide : EditorSample.slide(for: key, pm: pm, next: nil, picture: nil)
        return Color.black
            .aspectRatio(display.aspectRatio, contentMode: .fit)
            .overlay { SlidePicture(key: key, slide: slide) }
            .overlay {
                GeometryReader { geometry in
                    let rect = layer.frame.rect(in: geometry.size)
                    LayerStack(layers: [layer], key: key, slide: slide, canvas: BoxCanvas(size: geometry.size, screen: display.frame.size), surface: .preview)
                    Rectangle().strokeBorder(appAccent, lineWidth: 1).contentShape(.rect)
                        .frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
                        .modifier(MovesLayer(id: id, size: geometry.size))
                }
            }
            .clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
    }

    @ViewBuilder
    private func text(_ box: PresentationManager.CustomTextBox) -> some View {
        switch box.sourceRaw {
        case "static":
            MultilineField(text: Binding(get: { box.text }, set: { new in
                // It is called what it says, until it is given a name.
                let isNamed = pm.layers[id].map { $0.name != Layer.Kind.text.name && $0.name != Self.name(of: box.text) } == true
                self.box(\.text, box).wrappedValue = new
                if !isNamed { pm.layers.change(id) { $0.name = Self.name(of: new) } }
            }))
        case "countdown":
            DatePicker(String(localized: "Until", comment: "Countdown — the time it runs to"), selection: Binding(
                get: { PresentationManager.ClockOptions(raw: box.sourceFormatRaw).target ?? .now },
                set: { new in
                    var options = PresentationManager.ClockOptions(raw: box.sourceFormatRaw)
                    options.target = new
                    self.box(\.sourceFormatRaw, box).wrappedValue = options.raw
                }))
        default: EmptyView()
        }
        LabeledContent(String(localized: "Mărime", comment: "Setting label")) {
            HStack {
                Slider(value: self.box(\.style.fontSize, box).snapped(2), in: 16...320)
                Text("\(Int(box.style.fontSize))").monospacedDigit().foregroundStyle(Palette.secondary).frame(width: 32, alignment: .trailing)
            }
        }
        Picker(String(localized: "Aliniere", comment: "Text property"), selection: self.box(\.style.hAlignRaw, box)) {
            Image(systemName: "text.alignleft").tag("leading")
            Image(systemName: "text.aligncenter").tag("center")
            Image(systemName: "text.alignright").tag("trailing")
        }
        .pickerStyle(.segmented)
    }

    private static func name(of text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return line.isEmpty ? Layer.Kind.text.name : String(line.prefix(40))
    }

    @ViewBuilder
    private func media(_ box: PresentationManager.MediaBox) -> some View {
        LabeledContent(String(localized: "Opacitate", comment: "Text property")) {
            Slider(value: Binding(get: { box.opacity }, set: { new in change { $0.opacity = new } }), in: 0.1...1)
        }
    }

    @ViewBuilder
    private func camera(_ box: Layer.CameraBox) -> some View {
        Picker(String(localized: "Camera", comment: "Menu — a new layer"), selection: Binding(get: { box.device }, set: { id in
            guard let device = pm.devices.cameras.first(where: { $0.id == id }) else { return }
            changeCamera { ($0.device, $0.deviceName) = (device.id, device.name) }
        })) {
            ForEach(pm.devices.cameras) { Text($0.name).tag($0.id) }
            if !pm.devices.cameras.contains(where: { $0.id == box.device }) {
                Text(String(localized: "\(box.deviceName), not connected", comment: "A camera that is missing")).tag(box.device)
            }
        }
        Picker(String(localized: "Lies", comment: "Setting of a camera — behind or in front of the words"), selection: camera(\.isBehind, box)) {
            Text(String(localized: "Behind the words", comment: "Where a camera lies")).tag(true)
            Text(String(localized: "Over the words", comment: "Where a camera lies")).tag(false)
        }
        .pickerStyle(.segmented)
        Toggle(String(localized: "Fill the frame", comment: "Setting of a camera — the edges are cut"), isOn: camera(\.fills, box))
        Toggle(String(localized: "Mirrored", comment: "Setting of a camera"), isOn: camera(\.isMirrored, box))
        Toggle(String(localized: "The whole screen", comment: "Setting of a camera"), isOn: Binding(get: { box.frame.width >= 1 && box.frame.height >= 1 }, set: { isWhole in
            changeCamera { $0.frame = isWhole ? .init(x: 0, y: 0, width: 1, height: 1) : .init(x: 0.69, y: 0.66, width: 0.28, height: 0.28) }
        }))
        LabeledContent(String(localized: "Mărime", comment: "Setting label")) {
            Slider(value: Binding(get: { box.frame.width }, set: { new in
                changeCamera { box in
                    let right = box.frame.x + box.frame.width > 0.9, low = box.frame.y + box.frame.height > 0.9, old = box.frame
                    box.frame.width = new
                    box.frame.height = new
                    // It grows away from the edge it stands at.
                    if right { box.frame.x = old.x + old.width - new }
                    if low { box.frame.y = old.y + old.height - new }
                    box.frame = box.frame.clamped()
                }
            }), in: 0.1...1)
        }
        LabeledContent(String(localized: "Rounded corners", comment: "Setting of a camera")) { Slider(value: camera(\.cornerRadius, box).snapped(4), in: 0...120) }
        LabeledContent(String(localized: "Opacitate", comment: "Text property")) { Slider(value: camera(\.opacity, box), in: 0.1...1) }
    }

    private func camera<T>(_ path: WritableKeyPath<Layer.CameraBox, T>, _ box: Layer.CameraBox) -> Binding<T> {
        Binding(get: { box[keyPath: path] }, set: { new in changeCamera { $0[keyPath: path] = new } })
    }

    private func changeCamera(_ change: @escaping (inout Layer.CameraBox) -> Void) {
        pm.layers.change(id) { layer in
            guard case .camera(var box) = layer.content else { return }
            change(&box)
            layer.content = .camera(box)
        }
    }

    private func place(_ layer: Layer) -> some View {
        LabeledContent(String(localized: "Place", comment: "Where a layer lies on the screen")) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow {
                        ForEach(0..<3, id: \.self) { column in
                            Button { move(layer, column, row) } label: { Circle().frame(width: 6, height: 6).frame(width: 28, height: 20).contentShape(.rect) }
                                .buttonStyle(.quiet)
                        }
                    }
                }
            }
        }
    }

    /// Into a corner, to an edge or to the middle, a little off the edge.
    private func move(_ layer: Layer, _ column: Int, _ row: Int) {
        let frame = layer.frame, margin = 0.03
        func along(_ place: Int, _ length: Double) -> Double { [margin, (1 - length) / 2, 1 - margin - length][place] }
        withAnimation(Motion.quick) {
            pm.layers.change(id) { $0.frame = .init(x: along(column, frame.width), y: along(row, frame.height), width: frame.width, height: frame.height) }
        }
    }

    private func value<T>(_ path: WritableKeyPath<Layer, T>, _ layer: Layer) -> Binding<T> {
        Binding(get: { layer[keyPath: path] }, set: { new in pm.layers.change(id) { $0[keyPath: path] = new } })
    }

    private func box<T>(_ path: WritableKeyPath<PresentationManager.CustomTextBox, T>, _ box: PresentationManager.CustomTextBox) -> Binding<T> {
        Binding(get: { box[keyPath: path] }, set: { new in
            pm.layers.change(id) { layer in
                guard case .text(var box) = layer.content else { return }
                box[keyPath: path] = new
                layer.content = .text(box)
            }
        })
    }

    private func change(_ change: @escaping (inout PresentationManager.MediaBox) -> Void) {
        pm.layers.change(id) { layer in
            guard case .media(var box) = layer.content else { return }
            change(&box)
            layer.content = .media(box)
        }
    }
}

private struct MovesLayer: ViewModifier {
    let id: Layer.ID
    let size: CGSize
    @Environment(PresentationManager.self) private var pm
    @State private var start: PresentationManager.TextBoxFrame?

    func body(content: Content) -> some View {
        content.gesture(DragGesture(minimumDistance: 1).onChanged { drag in
            guard let layer = pm.layers[id], size.width > 0, size.height > 0 else { return }
            let from = start ?? layer.frame
            start = from
            var frame = from
            frame.x = min(max(from.x + drag.translation.width / size.width, 0), 1 - from.width)
            frame.y = min(max(from.y + drag.translation.height / size.height, 0), 1 - from.height)
            pm.layers.change(id) { $0.frame = frame }
        }.onEnded { _ in start = nil })
    }
}
