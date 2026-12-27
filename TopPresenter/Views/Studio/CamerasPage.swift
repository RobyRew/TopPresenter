//
//  CamerasPage.swift
//  TopPresenter
//
//  Studio ▸ Cameras: the picture of one camera with its stick on it, the places
//  it goes to with one click, and its light and colours.
//

import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct CamerasPage: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @State private var edited: StudioCamera?
    @State private var doomed: StudioCamera?

    var body: some View {
        let desk = studio.cameras, chosen = desk[studio.chosenCamera] ?? desk.cameras.first
        Stage {
            StageHeader(title: AppState.SidebarItem.cameras.localizedName) {
                Facts(camera: chosen)
            } actions: {
                AddCameraMenu { edited = $0 }
                // The chips with the same menu are there from the second on.
                if let chosen {
                    Menu { CameraMenu(camera: chosen, edit: { edited = chosen }, remove: { doomed = chosen }) } label: { Label(String(localized: "Mai multe", comment: "Menu"), systemImage: "ellipsis").labelStyle(.iconOnly) }
                        .menuStyle(.button).buttonStyle(.smallTile).menuIndicator(.hidden).fixedSize()
                }
            }
        } content: { width in
            if let chosen {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        if desk.cameras.count > 1 { choice(desk, chosen) }
                        CameraRoom(camera: chosen, width: width) { edited = chosen }.id(chosen.id)
                    }
                    .frame(width: width, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }
            } else { empty }
        }
        .pageDetail(String(localized: "Cameras: \(desk.cameras.count)", comment: "Under the title of the window"))
        .sheet(item: $edited) { CameraEditor(camera: $0) }
        .confirmDestructive(String(localized: "Remove the camera", comment: "Dialog title"), item: $doomed, isAlwaysAsked: doomed?.presets.isEmpty == false, message: { camera in
            camera.presets.isEmpty ? String(localized: "Are you sure you want to delete \"\(camera.name)\"? This cannot be undone.", comment: "Alert message")
                : String(localized: "“\(camera.name)” goes, with its places (\(camera.presets.count)) and its password.", comment: "Alert message — removing a camera")
        }, perform: { desk.remove($0.id) })
        .onAppear {
            if pm.devices.cameraAccess == .granted { pm.devices.watch() }
            desk.meet()
            studio.pad.watch()
        }
        .onChange(of: pm.devices.cameras) { desk.meet() }
        .onChange(of: chosen?.id, initial: true) { _, id in
            studio.chosenCamera = id
            if let id { desk.connect(id) }
        }
    }

    private func choice(_ desk: CameraDesk, _ chosen: StudioCamera) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(desk.cameras) { camera in
                    Button { studio.chosenCamera = camera.id } label: {
                        HStack(spacing: 6) {
                            Image(systemName: camera.device == nil ? "network" : "web.camera").foregroundStyle(desk.isAway(camera) ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(.primary))
                            Text(camera.name)
                        }
                    }
                    .buttonStyle(TileButtonStyle(isOn: camera.id == chosen.id, height: 32, hugs: true))
                    .contextMenu { CameraMenu(camera: camera, edit: { edited = camera }, remove: { doomed = camera }) }
                    .accessibilityAddTraits(camera.id == chosen.id ? .isSelected : [])
                }
            }
            .padding(1)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Image(systemName: "web.camera").font(.system(size: 34)).foregroundStyle(Palette.secondary)
            Text(String(localized: "Cameras on USB, on a capture card or on the network, all moved and set from here.", comment: "On the page of the cameras, while there is none")).font(.system(size: 15)).multilineTextAlignment(.center)
            switch pm.devices.cameraAccess {
            case .unasked: Button(String(localized: "Allow cameras…", comment: "Menu — macOS asks whether the app may use the cameras")) { Task { await pm.devices.ask(.video) } }.buttonStyle(.primary)
            case .denied: Button(String(localized: "Allow cameras in System Settings…", comment: "Menu")) { CaptureDevices.openSettings(.video) }.buttonStyle(.tile)
            case .granted: Text(String(localized: "Plug one in, or add one of the network.", comment: "On the page of the cameras, while there is none")).font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
        }
        .frame(maxWidth: 420, maxHeight: .infinity)
    }
}

private struct Facts: View {
    let camera: StudioCamera?
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        if let camera {
            let link = studio.cameras.link(camera.id), isAway = studio.cameras.isAway(camera)
            HStack(spacing: 14) {
                switch link {
                case _ where isAway: Text(String(localized: "Not connected", comment: "Output state — there is no screen for it"))
                case .none: Text(String(localized: "Moved and coloured in TopPresenter", comment: "How a camera is controlled"))
                case .asking: Text(String(localized: "Asking the camera what it can do…", comment: "State of a camera"))
                case .ready(let powers): Text(powers.model.isEmpty ? kind(camera) : "\(powers.model) · \(kind(camera))")
                case .failed(let reason): Label(reason, systemImage: "exclamationmark.triangle.fill").labelStyle(TightLabelStyle()).foregroundStyle(Palette.warning)
                }
                if let name = studio.pad.name { Label(name, systemImage: "gamecontroller").labelStyle(TightLabelStyle()) }
            }
        }
    }

    private func kind(_ camera: StudioCamera) -> String {
        switch camera.reach {
        case .none: ""
        case .usb: "USB"
        case .visca: "VISCA"
        case .onvif: "ONVIF"
        }
    }
}

struct CameraMenu: View {
    let camera: StudioCamera
    let edit: () -> Void
    let remove: () -> Void
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let desk = studio.cameras
        Button(String(localized: "Set up…", comment: "Button"), systemImage: "slider.horizontal.3", action: edit)
        if camera.reach != .none { Button(String(localized: "Connect again", comment: "Menu — a camera"), systemImage: "arrow.clockwise") { desk.disconnect(camera.id); desk.connect(camera.id) } }
        if desk.link(camera.id).powers?.listsPlaces == true { Button(String(localized: "Take over the places in the camera", comment: "Menu"), systemImage: "square.and.arrow.down") { Task { await desk.adopt(camera.id) } } }
        Divider()
        // One that is plugged in would be there again at once.
        Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash", role: .destructive, action: remove).disabled(camera.device != nil && desk.isThere(camera))
    }
}

// MARK: - Adding

private struct AddCameraMenu: View {
    let edit: (StudioCamera) -> Void
    @Environment(PresentationManager.self) private var pm
    @State private var found: [FoundCamera]?
    @State private var isOpen = false

    var body: some View {
        Button(String(localized: "Add a camera", comment: "Button"), systemImage: "plus") { isOpen = true }.buttonStyle(.smallTile)
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                PopoverFrame(title: String(localized: "Camera on the network", comment: "Heading"), width: 320) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let found {
                            if found.isEmpty { Text(String(localized: "None has answered. One that is not found can be added by its address.", comment: "After a search for cameras")).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
                            ForEach(found) { camera in
                                Button { choose(camera) } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "web.camera")
                                        Text(camera.name.isEmpty ? camera.host : camera.name).lineLimit(1)
                                        Spacer(minLength: 8)
                                        if !camera.name.isEmpty { Text(camera.host).font(.system(size: 11)).monospacedDigit().foregroundStyle(Palette.secondary) }
                                    }
                                }
                                .buttonStyle(TileButtonStyle(height: 32))
                            }
                        } else {
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(String(localized: "Searching…", comment: "State — of the network, for cameras")).foregroundStyle(Palette.secondary) }.frame(height: 32)
                        }
                    }
                    HStack {
                        Button(String(localized: "Add by its address…", comment: "Button — a camera")) { choose(nil) }.buttonStyle(.smallTile)
                        Spacer(minLength: 0)
                    }
                    if pm.devices.cameraAccess != .granted {
                        Text(String(localized: "Cameras on USB are here by themselves, once macOS allows the cameras.", comment: "Note")).font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .task {
                    found = nil
                    found = await CameraSearch.run()
                }
            }
    }

    private func choose(_ found: FoundCamera?) {
        isOpen = false
        var new = StudioCamera()
        if let found { (new.name, new.reach) = (found.name, .onvif(host: found.host, port: found.port)) }
        edit(new)
    }
}

// MARK: - One camera

private struct CameraRoom: View {
    let camera: StudioCamera
    let width: CGFloat
    let edit: () -> Void

    var body: some View {
        // The settings beside the picture where both have room.
        let isWide = width >= 860, side: CGFloat = 290, picture = isWide ? width - side - 20 : width
        if isWide {
            HStack(alignment: .top, spacing: 20) {
                main(picture)
                CameraSettings(camera: camera, edit: edit).frame(width: side)
            }
        } else {
            VStack(alignment: .leading, spacing: 20) {
                main(picture)
                CameraSettings(camera: camera, edit: edit)
            }
        }
    }

    private func main(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            CameraStand(camera: camera, width: width)
            CameraPlaces(camera: camera)
        }
        .frame(width: width)
    }
}

/// The picture, with what moves it.
private struct CameraStand: View {
    let camera: StudioCamera
    let width: CGFloat
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @State private var grabbed: Framing?

    var body: some View {
        let desk = studio.cameras, powers = desk.link(camera.id).powers, shape = RoundedRectangle(cornerRadius: Corner.slide, style: .continuous)
        let isOnAir = pm.layers.all.contains { layer in
            guard case .camera(let box) = layer.content, box.device == camera.source else { return false }
            return StreamShape.allCases.contains { shape in pm.isOnAir(shape) && pm.screens.stream(shape).map { pm.layers.isOn(layer.id, $0.id) } == true }
        }
        ZStack {
            Color.black
            if pm.devices.mayShow(camera.source), desk.isAway(camera) {
                Label(String(localized: "Not connected", comment: "Output state — there is no screen for it"), systemImage: "cable.connector.slash").font(.system(size: 13)).foregroundStyle(.white.opacity(0.8))
            } else if pm.devices.mayShow(camera.source) { CameraFrame(feed: pm.devices.feed(camera.source)) } else if pm.devices.cameraAccess != .granted {
                Button(String(localized: "Allow cameras…", comment: "Menu — macOS asks whether the app may use the cameras")) {
                    if pm.devices.cameraAccess == .denied { CaptureDevices.openSettings(.video) } else { Task { await pm.devices.ask(.video) } }
                }
                .buttonStyle(.tile)
            }
        }
        .frame(width: width, height: width * 9 / 16)
        // Without a motor the picture itself is taken by the hand.
        .gesture(desk.hasMotor(camera.id) ? nil : grab)
        .simultaneousGesture(MagnifyGesture().onChanged { pinch in
            if grabbed == nil { grabbed = camera.framing }
            guard let begin = grabbed else { return }
            desk.change(camera.id) { $0.framing.zoom = begin.zoom * pinch.magnification }
        }.onEnded { _ in grabbed = nil })
        .overlay(alignment: .bottomLeading) { CameraStick { across, up in desk.pull(camera.id) { ($0.pan, $0.tilt) = (across, up) } }.padding(16) }
        .overlay(alignment: .bottomTrailing) {
            HStack(alignment: .bottom, spacing: 10) {
                if powers?.focuses == true, desk.statuses[camera.id]?.switches[.autoFocus] != true {
                    Rocker(up: "camera.macro", down: "mountain.2", name: String(localized: "Focus", comment: "Of a camera")) { value in desk.pull(camera.id) { $0.focus = value } }
                        .help(String(localized: "Focus: up for near, down for far", comment: "Tooltip"))
                }
                Rocker(up: "plus.magnifyingglass", down: "minus.magnifyingglass", name: String(localized: "Zoom", comment: "Of a camera")) { value in desk.pull(camera.id) { $0.zoom = value } }
            }
            .padding(16)
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                if camera.framing.zoom > 1.01 { Text(verbatim: "\(camera.framing.zoom.formatted(.number.precision(.fractionLength(1))))×").font(.system(size: 12, weight: .semibold)).monospacedDigit().padding(.horizontal, 10).frame(height: 28).floatingSurface(in: .capsule) }
                Button { desk.home(camera.id) } label: { Image(systemName: "house").font(.system(size: 13, weight: .medium)).frame(width: 32, height: 28).contentShape(.capsule) }
                    .buttonStyle(.plain).floatingSurface(in: .capsule)
                    .help(String(localized: "To the middle, with all of the picture", comment: "Tooltip — a camera")).accessibilityLabel(String(localized: "To the middle, with all of the picture", comment: "Tooltip — a camera"))
            }
            .padding(12)
        }
        .overlay(alignment: .topLeading) {
            if isOnAir { Text(String(localized: "On air", comment: "State of the stream")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 10).frame(height: 26).background(Palette.liveFill, in: .capsule).padding(12) }
        }
        .overlay(alignment: .bottom) {
            if let fault = desk.faults[camera.id] { Text(fault).font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(minHeight: 28).floatingSurface(in: .capsule).padding(.bottom, 16) }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(isOnAir ? Palette.live : Palette.hairline, lineWidth: isOnAir ? 3 : 1) }
        .environment(\.colorScheme, .dark)
        .onDisappear { desk.pull(camera.id) { $0 = .init() } }
    }

    private var grab: some Gesture {
        DragGesture(minimumDistance: 3).onChanged { drag in
            if grabbed == nil { grabbed = camera.framing }
            guard let begin = grabbed, begin.zoom > 1 else { return }
            studio.cameras.change(camera.id) { camera in
                camera.framing.x = begin.x - drag.translation.width / width / begin.zoom
                camera.framing.y = begin.y - drag.translation.height / (width * 9 / 16) / begin.zoom
            }
        }
        .onEnded { _ in grabbed = nil }
    }
}

/// A camera's picture, and why there is none.
private struct CameraFrame: View {
    let feed: CameraFeed

    var body: some View {
        ZStack {
            CameraView(feed: feed, fills: false)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                if feed.count == 0 || feed.fault != nil {
                    VStack(spacing: 8) {
                        if let fault = feed.fault { Image(systemName: "video.slash").font(.system(size: 22)); Text(fault).font(.system(size: 13)).multilineTextAlignment(.center) } else { ProgressView().controlSize(.small) }
                    }
                    .foregroundStyle(.white.opacity(0.8)).frame(maxWidth: 360).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

/// Pulled away from its middle it moves the camera, faster the further; let go
/// it comes back and the camera stops.
private struct CameraStick: View {
    /// To the right and up are positive.
    let pull: (Double, Double) -> Void
    @State private var place = CGSize.zero

    private static let size: CGFloat = 124, knob: CGFloat = 48

    var body: some View {
        let way = (Self.size - Self.knob) / 2
        ZStack {
            ForEach(Array(["chevron.up", "chevron.right", "chevron.down", "chevron.left"].enumerated()), id: \.offset) { index, sign in
                Image(systemName: sign).font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.7))
                    .offset(x: index == 1 ? 50 : index == 3 ? -50 : 0, y: index == 0 ? -50 : index == 2 ? 50 : 0)
            }
            Circle().fill(.white.opacity(0.92)).frame(width: Self.knob, height: Self.knob).shadow(color: .black.opacity(0.35), radius: 5, y: 2).offset(place)
        }
        .frame(width: Self.size, height: Self.size)
        .floatingSurface(in: .circle)
        .contentShape(.circle)
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            // Pressed beside the middle it goes there at once, as a pad does.
            var x = drag.location.x - Self.size / 2, y = drag.location.y - Self.size / 2
            let length = hypot(x, y)
            if length > way { (x, y) = (x / length * way, y / length * way) }
            place = CGSize(width: x, height: y)
            func value(_ part: CGFloat) -> Double { abs(part) < 0.12 ? 0 : Double(part) }
            pull(value(x / way), value(-y / way))
        }.onEnded { _ in
            withAnimation(Motion.quick) { place = .zero }
            pull(0, 0)
        })
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Turn the camera", comment: "Accessibility — the stick of a camera"))
        .accessibilityActions {
            // Half a second each.
            Button(String(localized: "Left", comment: "Where an input is heard")) { nudge(-0.5, 0) }
            Button(String(localized: "Right", comment: "Where an input is heard")) { nudge(0.5, 0) }
            Button(String(localized: "Up", comment: "Direction of a camera")) { nudge(0, 0.5) }
            Button(String(localized: "Down", comment: "Direction of a camera")) { nudge(0, -0.5) }
        }
    }

    private func nudge(_ across: Double, _ up: Double) {
        pull(across, up)
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            pull(0, 0)
        }
    }
}

/// Up and down, with a spring: the further, the faster.
private struct Rocker: View {
    let up: String
    let down: String
    let name: String
    let pull: (Double) -> Void
    @State private var place: CGFloat = 0

    private static let size = CGSize(width: 44, height: 124), knob: CGFloat = 36

    var body: some View {
        let way = (Self.size.height - Self.knob) / 2
        ZStack {
            VStack { Image(systemName: up); Spacer(); Image(systemName: down) }.font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.75)).padding(.vertical, 11)
            Capsule().fill(.white.opacity(0.92)).frame(width: Self.knob, height: 28).shadow(color: .black.opacity(0.35), radius: 4, y: 2).offset(y: place)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .floatingSurface(in: .capsule)
        .contentShape(.capsule)
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            place = min(max(drag.location.y - Self.size.height / 2, -way), way)
            let part = Double(-place / way)
            pull(abs(part) < 0.12 ? 0 : part)
        }.onEnded { _ in
            withAnimation(Motion.quick) { place = 0 }
            pull(0)
        })
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAdjustableAction { step in
            pull(step == .increment ? 0.5 : -0.5)
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                pull(0)
            }
        }
    }
}

// MARK: - Places

private struct CameraPlaces: View {
    let camera: StudioCamera
    @Environment(StreamStudio.self) private var studio
    @State private var renamed: CameraPreset?
    @State private var name = ""
    @State private var aimed: CameraPreset.ID?
    @State private var doomed: CameraPreset?

    var body: some View {
        let desk = studio.cameras
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Places", comment: "Heading — where a camera goes with one click")).font(.system(size: 15, weight: .semibold))
                Text(String(localized: "Where it looks, how near, and its colours.", comment: "Beside the heading of the places of a camera")).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
                Spacer(minLength: 8)
                pace(desk)
                Button(String(localized: "Keep this place", comment: "Button — of a camera"), systemImage: "plus") { Task { await desk.keep(camera.id) } }.buttonStyle(.smallTile)
            }
            if !camera.presets.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 190), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                    ForEach(Array(camera.presets.enumerated()), id: \.element.id) { index, preset in card(preset, index + 1, desk) }
                }
            }
        }
        .confirmDestructive(String(localized: "Delete the place", comment: "Dialog title — of a camera"), item: $doomed, name: \.name) { desk.remove(camera.id, preset: $0.id) }
        .alert(String(localized: "Name of the place", comment: "Dialog title — of a camera"), isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } })) {
            TextField(String(localized: "Name", comment: "Field"), text: $name)
            Button(String(localized: "Save", comment: "Button")) { if let renamed, !name.isEmpty { desk.change(camera.id, preset: renamed.id) { $0.name = name } } }
            Button(String(localized: "Cancel", comment: "Button"), role: .cancel) {}
        }
    }

    private func pace(_ desk: CameraDesk) -> some View {
        let isMotor = desk.hasMotor(camera.id)
        return Menu {
            if isMotor {
                Picker(String(localized: "How fast it goes there", comment: "Menu — a camera, to a place"), selection: Binding(get: { nearest(camera.speed, [0.15, 0.35, 0.6, 1]) }, set: { new in desk.change(camera.id) { $0.speed = new } })) {
                    Text(String(localized: "Very slowly", comment: "Speed of a camera")).tag(0.15)
                    Text(String(localized: "Slowly", comment: "Speed of a camera")).tag(0.35)
                    Text(String(localized: "Evenly", comment: "Speed of a camera")).tag(0.6)
                    Text(String(localized: "Fast", comment: "Speed of a camera")).tag(1.0)
                }
                .pickerStyle(.inline)
            } else {
                Picker(String(localized: "How long the way takes", comment: "Menu — a camera, to a place"), selection: Binding(get: { nearest(camera.length, [0, 0.8, 1.5, 3, 6, 12]) }, set: { new in desk.change(camera.id) { $0.length = new } })) {
                    Text(String(localized: "At once", comment: "Speed of a camera")).tag(0.0)
                    ForEach([0.8, 1.5, 3, 6, 12], id: \.self) { Text(verbatim: "\($0.formatted()) s").tag($0) }
                }
                .pickerStyle(.inline)
            }
        } label: { Label(String(localized: "Way", comment: "Menu — how a camera goes to a place"), systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
            .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
    }

    private func nearest(_ value: Double, _ all: [Double]) -> Double { all.min { abs($0 - value) < abs($1 - value) } ?? value }

    private func card(_ preset: CameraPreset, _ number: Int, _ desk: CameraDesk) -> some View {
        let isOn = desk.places[camera.id] == preset.id, shape = RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
        return Button { desk.go(camera.id, to: preset.id) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    Color(white: 0.14)
                    if let image = desk.picture(preset.id) { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) } else { Image(systemName: "web.camera").font(.system(size: 20)).foregroundStyle(.white.opacity(0.5)) }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(shape)
                .overlay(alignment: .topLeading) { Text(verbatim: "\(number)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(.white).frame(minWidth: 20, minHeight: 20).background(.black.opacity(0.55), in: .rect(cornerRadius: 5)).padding(5) }
                .overlay { shape.strokeBorder(isOn ? Palette.ink : aimed == preset.id ? Palette.secondary : Palette.hairline, lineWidth: isOn || aimed == preset.id ? 2 : 1) }
                HStack(spacing: 5) {
                    Text(preset.name).font(.system(size: 12, weight: isOn ? .semibold : .regular)).lineLimit(1)
                    if preset.dials != nil { Image(systemName: "sun.max").font(.system(size: 9)).foregroundStyle(Palette.secondary).help(String(localized: "With its light", comment: "Tooltip — a place of a camera")) }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .draggable(preset.id.uuidString) { Text(preset.name).padding(8) }
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first.flatMap(UUID.init), camera.presets.contains(where: { $0.id == id }) else { return false }
            desk.move(camera.id, preset: id, before: preset.id)
            return true
        } isTargeted: { aimed = $0 ? preset.id : aimed == preset.id ? nil : aimed }
        .contextMenu {
            Button(String(localized: "Take over where it looks now", comment: "Menu — a place of a camera"), systemImage: "square.and.arrow.down") { Task { await desk.keep(camera.id, as: preset.id, withLight: preset.dials != nil) } }
            if desk.link(camera.id).powers?.dials.isEmpty == false {
                // Only the light of now: where it looks is another entry.
                Toggle(String(localized: "With its light", comment: "Tooltip — a place of a camera"), isOn: Binding(get: { preset.dials != nil }, set: { isOn in
                    let now = isOn ? desk.statuses[camera.id] : nil
                    desk.change(camera.id, preset: preset.id) { ($0.dials, $0.switches) = (now?.dials, now?.switches) }
                }))
            }
            Button(String(localized: "Rename…", comment: "Menu"), systemImage: "pencil") { (name, renamed) = (preset.name, preset) }
            Divider()
            Button(String(localized: "Șterge", comment: "Context menu"), systemImage: "trash", role: .destructive) { doomed = preset }
        }
    }
}
