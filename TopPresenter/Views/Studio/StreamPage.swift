//
//  StreamPage.swift
//  TopPresenter
//
//  Studio ▸ Stream: the picture that goes out, wide and upright, the scenes to
//  choose from, and where it goes.
//

import SwiftUI

struct StreamPage: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @State private var asksToBegin = false
    @State private var asksToEnd = false

    var body: some View {
        let broadcast = studio.broadcast
        Stage {
            StageHeader(title: AppState.SidebarItem.stream.localizedName) {
                StreamFacts()
            } actions: {
                RecordButton()
                if broadcast.isOnAir {
                    Button(String(localized: "End the stream", comment: "Button")) { asksToEnd = true }.buttonStyle(.tile)
                        .confirmationDialog(String(localized: "End the stream everywhere?", comment: "Dialog title"), isPresented: $asksToEnd) {
                            Button(String(localized: "End the stream", comment: "Button"), role: .destructive) { broadcast.end() }
                        }
                } else {
                    Button(String(localized: "Go live", comment: "Button — the stream begins")) { asksToBegin = true }.buttonStyle(.primary)
                        .disabled(!studio.isReady)
                        .confirmationDialog(String(localized: "Go live on \(names)?", comment: "Dialog title — names of platforms"), isPresented: $asksToBegin) {
                            Button(String(localized: "Go live", comment: "Button — the stream begins")) { studio.goLive() }
                        } message: {
                            Text(String(localized: "People see and hear it from this moment on.", comment: "Dialog message — the stream begins"))
                        }
                }
            }
        } content: { width in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    StreamPictures(width: width)
                    SceneCards()
                    Destinations()
                    ChatSources()
                    StreamSettings()
                }
                .frame(width: width, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .pageDetail(broadcast.isOnAir ? String(localized: "On air", comment: "State of the stream") : "")
        .onAppear { pm.screens.addStream(.wide) }
    }

    private var names: String {
        studio.broadcast.ready.map(\.name).formatted(.list(type: .and))
    }
}

/// How long, how many, and what is wrong.
private struct StreamFacts: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let broadcast = studio.broadcast
        HStack(spacing: 10) {
            if let since = broadcast.since {
                let live = broadcast.destinations.count { broadcast.state($0.id) == .live }, all = broadcast.destinations.count { broadcast.state($0.id).isTrying }
                HStack(spacing: 5) {
                    Circle().fill(Palette.live).frame(width: 7, height: 7)
                    Text(String(localized: "On air", comment: "State of the stream")).fontWeight(.semibold).foregroundStyle(Palette.live)
                    Text(since, style: .timer).monospacedDigit()
                }
                Text(String(localized: "\(live) of \(all) connected", comment: "Of the destinations of a stream"))
            } else if !studio.isReady {
                Text(broadcast.destinations.isEmpty ? String(localized: "Add a destination to go live.", comment: "Under the title of the page of the stream")
                     : String(localized: "Switch on a destination that has its key.", comment: "Under the title of the page of the stream"))
            } else {
                Text(String(localized: "One picture, sent to every destination at once.", comment: "Under the title of the page of the stream"))
            }
            if studio.silentSince != nil {
                Label(String(localized: "Nothing is heard", comment: "Warning — the stream has no sound"), systemImage: "speaker.slash.fill").foregroundStyle(Palette.warning)
            }
        }
    }
}

struct RecordButton: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        if let since = studio.broadcast.recordingSince {
            Button { Task { await studio.endRecording() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill").foregroundStyle(Palette.live)
                    Text(since, style: .timer).monospacedDigit()
                }
            }
            .buttonStyle(.tile)
            .help(String(localized: "End the recording", comment: "Tooltip"))
            .accessibilityLabel(String(localized: "End the recording", comment: "Tooltip"))
        } else {
            Button(String(localized: "Record", comment: "Button"), systemImage: "record.circle") { studio.record() }
                .buttonStyle(.tile)
                .help(String(localized: "Records the picture and the sound of the stream, also without a stream.", comment: "Tooltip"))
        }
    }
}

// MARK: - The pictures

private struct StreamPictures: View {
    let width: CGFloat
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    private var shapes: [StreamShape] {
        let used = Set(studio.broadcast.destinations.map(\.shape)).union(studio.recordsTall ? [.tall] : []).union(studio.formats.keys)
        return used.contains(.tall) ? [.wide, .tall] : [.wide]
    }

    var body: some View {
        let shapes = shapes
        // Both as high, side by side.
        let height = shapes.count > 1 ? (width - 16) / (16.0 / 9 + 9.0 / 16) : width * 9 / 16
        HStack(alignment: .top, spacing: 16) {
            ForEach(shapes, id: \.self) { shape in
                if let screen = pm.screens.stream(shape) { picture(screen, shape, height) }
            }
        }
        .onChange(of: shapes, initial: true) { for shape in shapes { pm.screens.addStream(shape) } }
    }

    private func picture(_ screen: OutputScreen, _ shape: StreamShape, _ height: CGFloat) -> some View {
        let isOnAir = pm.isOnAir(shape), corner = RoundedRectangle(cornerRadius: Corner.slide, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Color.black
                if let engine = studio.engine, studio.formats[shape] != nil {
                    EnginePicture(engine: engine, shape: shape)
                } else {
                    ScreenPicture(screen: screen)
                }
            }
            .frame(width: shape == .wide ? height * 16 / 9 : height * 9 / 16, height: height)
            .clipShape(corner)
            .overlay { corner.strokeBorder(isOnAir ? Palette.live : Palette.hairline, lineWidth: isOnAir ? 3 : 1) }
            HStack(spacing: 6) {
                Text(shape.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Menu { ScreenMenu(screen: screen) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
                    .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
            }
            .frame(width: shape == .wide ? height * 16 / 9 : height * 9 / 16, height: 24)
        }
    }
}

// MARK: - Scenes

/// One click puts a scene on the stream, wide and upright at once.
private struct SceneCards: View {
    @Environment(PresentationManager.self) private var pm
    @State private var renamed: OutputScene.ID?
    @State private var name = ""

    private var screens: [OutputScreen] { StreamShape.allCases.compactMap(pm.screens.stream) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Scenes", comment: "Heading")).font(.system(size: 15, weight: .semibold))
                Text(String(localized: "Cameras, layers and looks, changed with one click.", comment: "Beside the heading of the scenes"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
                Spacer(minLength: 8)
                AddSceneMenu().buttonStyle(.smallTile)
            }
            if !pm.scenes.all.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                    ForEach(pm.scenes.all) { card($0) }
                }
            }
        }
        .alert(String(localized: "Name of the scene", comment: "Dialog title"), isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } })) {
            TextField(String(localized: "Name", comment: "Field"), text: $name)
            Button(String(localized: "Save", comment: "Button")) { if let renamed, !name.isEmpty { pm.scenes.change(renamed) { $0.name = name } } }
            Button(String(localized: "Cancel", comment: "Button"), role: .cancel) {}
        }
    }

    private func card(_ scene: OutputScene) -> some View {
        let isOn = screens.first.map { pm.scenes.isOn(scene, $0) } == true, shape = RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
        return Button { pm.scenes.show(scene, on: screens) } label: {
            VStack(alignment: .leading, spacing: 6) {
                ScenePicture(scene: scene)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(isOn ? Palette.ink : Palette.hairline, lineWidth: isOn ? 2 : 1) }
                Text(scene.name).font(.system(size: 12, weight: isOn ? .semibold : .regular)).lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu {
            // For a camera in the hall as well.
            Button(String(localized: "Show in the Room", comment: "Menu — of a scene"), systemImage: "display") { showInRoom(scene) }
            Divider()
            Button(String(localized: "Take over what is shown now", comment: "Menu — a scene is changed to what the stream shows"), systemImage: "square.and.arrow.down") {
                guard let screen = screens.first else { return }
                pm.scenes.change(scene.id) { scene in
                    (scene.layers, scene.looks, scene.hidesWords) = (pm.layers.on[screen.id] ?? [], screen.looks, pm.screens.withoutWords.contains(screen.id))
                }
            }
            Button(String(localized: "Rename…", comment: "Menu"), systemImage: "pencil") { (name, renamed) = (scene.name, scene.id) }
            Button(String(localized: "Șterge", comment: "Context menu"), systemImage: "trash", role: .destructive) { pm.scenes.remove(scene.id) }
        }
    }

    /// Its layers; the look of the Room is that of the service.
    private func showInRoom(_ scene: OutputScene) { pm.layers.set(scene.layers.filter { pm.layers[$0] != nil }, on: Layers.room) }
}

/// A scene with the slide that is live, or an example.
private struct ScenePicture: View {
    let scene: OutputScene
    @Environment(PresentationManager.self) private var pm
    @State private var held: PresentationManager.HeldLook?

    var body: some View {
        let isLive = pm.liveContent.isLive, key = isLive ? pm.outputProfileKey : "song", id = scene.looks[key]
        let slide = isLive ? pm.liveContent.slide : EditorSample.slide(for: key, pm: pm, next: nil, picture: nil)
        SlidePicture(key: key, slide: scene.hidesWords ? nil : slide, look: SlideLook(pm: pm, key: key, held: held ?? pm.shownLook), screen: CGSize(width: 1920, height: 1080),
                     layers: pm.layers.all.filter { scene.layers.contains($0.id) })
            .task(id: id) { held = id.flatMap(pm.theme).map { pm.held(alone($0.payload, key)) } }
    }

    private func alone(_ look: PresentationManager.ThemePayload, _ key: String) -> PresentationManager.ThemePayload {
        var look = look
        if let layout = look.standalone(key) { look.profiles = [key: layout] }
        return look
    }
}

private struct AddSceneMenu: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let devices = pm.devices
        Menu {
            // Without a camera: why there is none.
            if devices.cameras.isEmpty { CameraChoices { _ in } }
            ForEach(devices.cameras) { camera in
                Section(camera.name) {
                    ForEach(OutputScenes.Start.allCases.filter(\.needsCamera), id: \.self) { start in Button(start.name) { add(start, camera) } }
                }
            }
            Divider()
            Button(OutputScenes.Start.slides.name) { add(.slides, nil) }
            Button(String(localized: "What the stream shows now", comment: "Menu — a new scene"), systemImage: "square.and.arrow.down") {
                guard let screen = pm.screens.stream(.wide) else { return }
                pm.scenes.keep(screen, named: String(localized: "Scene \(pm.scenes.all.count + 1)", comment: "Name of a new scene"))
            }
        } label: { Label(String(localized: "Add a scene", comment: "Button"), systemImage: "plus") }
            .menuStyle(.button).menuIndicator(.hidden).fixedSize()
            .task { if devices.cameraAccess == .granted { devices.watch() } }
    }

    private func add(_ start: OutputScenes.Start, _ camera: CaptureDevice?) {
        guard let scene = pm.scenes.add(start, camera) else { return }
        pm.scenes.show(scene, on: StreamShape.allCases.compactMap(pm.screens.stream))
    }
}

// MARK: - Where it goes

private struct Destinations: View {
    @Environment(StreamStudio.self) private var studio
    @State private var edited: StreamDestination?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Destinations", comment: "Heading — where the stream goes")).font(.system(size: 15, weight: .semibold))
                if !studio.broadcast.ready.isEmpty {
                    // Half as much again: what YouTube advises at the least.
                    let needed = (Double(studio.broadcast.upload) * 1.5 / 1_000_000).rounded(.up)
                    Text(String(localized: "Together they need an upload of \(needed.formatted()) Mbit/s.", comment: "Beside the heading of the destinations"))
                        .font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Menu {
                    ForEach(StreamPlatform.allCases, id: \.self) { platform in Button(platform.name) { edited = studio.broadcast.add(platform) } }
                } label: { Label(String(localized: "Add a destination", comment: "Button"), systemImage: "plus") }
                    .menuStyle(.button).buttonStyle(.smallTile).menuIndicator(.hidden).fixedSize()
            }
            if !studio.broadcast.destinations.isEmpty {
                VStack(spacing: 0) {
                    ForEach(studio.broadcast.destinations) { destination in
                        if destination.id != studio.broadcast.destinations.first?.id { Rectangle().fill(Palette.hairline).frame(height: 1) }
                        DestinationRow(destination: destination) { edited = destination }
                    }
                }
                .padding(.horizontal, 14)
                .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
            }
        }
        .sheet(item: $edited) { DestinationEditor(id: $0.id) }
    }
}

private struct DestinationRow: View {
    let destination: StreamDestination
    let edit: () -> Void
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @State private var asksToRemove = false

    var body: some View {
        let broadcast = studio.broadcast, state = broadcast.state(destination.id)
        HStack(spacing: 12) {
            Toggle(destination.name, isOn: Binding(get: { state.isTrying || (!broadcast.isOnAir && destination.isOn) }, set: { turn($0) }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .disabled(broadcast.missing(destination) != nil)
            VStack(alignment: .leading, spacing: 2) {
                Text(destination.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(details).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            DestinationState(state: state, health: broadcast.health[destination.id], missing: broadcast.missing(destination), isStill: isStill)
            Menu {
                Button(String(localized: "Editează", comment: "Button"), systemImage: "pencil", action: edit)
                Divider()
                Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash", role: .destructive) { asksToRemove = true }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
                .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
        }
        .frame(minHeight: 52)
        .confirmationDialog(String(localized: "Remove “\(destination.name)”?", comment: "Dialog title — a destination of the stream"), isPresented: $asksToRemove) {
            Button(String(localized: "Elimină", comment: "Context menu"), role: .destructive) { broadcast.remove(destination.id) }
        } message: { Text(String(localized: "Its stream key is taken out of the keychain of this Mac.", comment: "Dialog message")) }
    }

    /// Facebook and Instagram end or hide a stream that is only slides.
    private var isStill: Bool {
        guard destination.platform.needsMovement, let screen = pm.screens.stream(destination.shape) else { return false }
        return !pm.layers.layers(on: screen.id).contains { if case .camera = $0.content { true } else { false } }
    }

    private var details: String {
        let format = studio.formats[destination.shape] ?? studio.broadcast.quality.format(destination.shape)
        return [destination.name == destination.platform.name ? "" : destination.platform.name, destination.shape.name, "\(format.width) × \(format.height)"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// While the others are on the air it begins or ends at once.
    private func turn(_ isOn: Bool) {
        studio.broadcast.change(destination.id) { $0.isOn = isOn }
        guard studio.broadcast.isOnAir else { return }
        if isOn { studio.begin(destination) } else { studio.broadcast.end(destination.id) }
    }
}

private struct DestinationState: View {
    let state: Broadcast.State
    let health: Broadcast.Health?
    let missing: Broadcast.Missing?
    let isStill: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(colour).frame(width: 7, height: 7)
            Text(words).font(.system(size: 12)).foregroundStyle(isWarning ? Palette.warning : Palette.secondary).lineLimit(2).multilineTextAlignment(.trailing).monospacedDigit()
        }
        .frame(maxWidth: 320, alignment: .trailing)
    }

    private var isSlow: Bool { (health?.dropped ?? 0) > 0 }
    private var isWarning: Bool {
        switch state {
        case .off: missing != nil || isStill
        case .retrying, .refused: true
        case .live: isSlow
        case .connecting: false
        }
    }
    private var colour: Color { isWarning ? Palette.warning : state == .live ? Palette.live : Palette.secondary }

    private var words: String {
        switch state {
        case .off:
            switch missing {
            case .key: String(localized: "Its key is missing", comment: "State of a destination")
            case .address: String(localized: "Its address is missing", comment: "State of a destination")
            case nil: isStill ? String(localized: "Slides alone are not enough here: add a camera", comment: "State of a destination — the platform ends a stream whose picture does not move")
                : String(localized: "Ready", comment: "State of a destination")
            }
        case .connecting: String(localized: "Connecting…", comment: "State of a destination")
        case .live:
            if let health, isSlow {
                String(localized: "The internet is too slow. Pictures left out: \(health.dropped)", comment: "State of a destination")
            } else {
                String(localized: "On air", comment: "State of the stream") + (health.map { $0.speed > 0 ? " · \(($0.speed / 1_000_000).formatted(.number.precision(.fractionLength(1)))) Mbit/s" : "" } ?? "")
            }
        case .retrying(let times): String(localized: "Not connected. Try \(times + 1) follows by itself.", comment: "State of a destination")
        case .refused(let reason): String(localized: "Refused: \(reason)", comment: "State of a destination — with the words of the platform")
        }
    }
}

/// How large, and where recordings go.
private struct StreamSettings: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        @Bindable var studio = studio
        @Bindable var broadcast = studio.broadcast
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Picture and recording", comment: "Heading")).font(.system(size: 15, weight: .semibold))
            VStack(spacing: 0) {
                row(String(localized: "Wide picture", comment: "Setting of the stream")) {
                    Picker("", selection: $broadcast.quality) {
                        ForEach(Broadcast.Quality.allCases, id: \.self) { quality in
                            let format = quality.format(.wide)
                            Text(verbatim: "\(format.height)p\(format.rate) · \((Double(format.bits) / 1_000_000).formatted()) Mbit/s").tag(quality)
                        }
                    }
                    .disabled(!broadcast.shapesInUse.isEmpty)
                }
                Rectangle().fill(Palette.hairline).frame(height: 1)
                row(String(localized: "Record the upright picture too", comment: "Setting of the recording")) {
                    Toggle("", isOn: $studio.recordsTall).toggleStyle(.switch).disabled(broadcast.isRecording)
                }
                Rectangle().fill(Palette.hairline).frame(height: 1)
                row(String(localized: "Recordings", comment: "Setting — the folder they are kept in")) {
                    HStack(spacing: 10) {
                        if let folder = studio.folder {
                            Button(folder.lastPathComponent) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }.buttonStyle(.link)
                        }
                        Button(String(localized: "Choose a folder…", comment: "Button")) { studio.chooseFolder() }.disabled(broadcast.isRecording)
                    }
                }
            }
            .padding(.horizontal, 14)
            .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline) }
        }
    }

    private func row(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 13))
            Spacer(minLength: 8)
            control().labelsHidden().controlSize(.small).fixedSize()
        }
        .frame(minHeight: 40)
    }
}
