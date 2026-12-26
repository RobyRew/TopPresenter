//
//  SceneCards.swift
//  TopPresenter
//
//  The scenes, each as the picture it makes.
//

import SwiftUI

/// One click puts a scene on the stream, wide and upright at once.
struct SceneCards: View {
    @Environment(PresentationManager.self) private var pm
    @State private var renamed: OutputScene.ID?
    @State private var name = ""
    @State private var doomed: OutputScene?

    private var screens: [OutputScreen] { StreamShape.allCases.compactMap(pm.screens.stream) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Scenes", comment: "Heading")).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 8)
                AddSceneMenu().buttonStyle(.smallTile)
            }
            if pm.scenes.all.isEmpty {
                Text(String(localized: "Cameras, layers and looks, changed with one click.", comment: "Beside the heading of the scenes"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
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
        .confirmDestructive(String(localized: "Delete the scene", comment: "Dialog title"), item: $doomed, name: \.name) { pm.scenes.remove($0.id) }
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
            ScenePlaces(scene: scene)
            Button(String(localized: "Rename…", comment: "Menu"), systemImage: "pencil") { (name, renamed) = (scene.name, scene.id) }
            Button(String(localized: "Șterge", comment: "Context menu"), systemImage: "trash", role: .destructive) { doomed = scene }
        }
    }

    /// Its layers; the look of the Room is that of the service.
    private func showInRoom(_ scene: OutputScene) { pm.layers.set(scene.layers.filter { pm.layers[$0] != nil }, on: Layers.room) }
}

/// Where its cameras go when it is chosen.
private struct ScenePlaces: View {
    let scene: OutputScene
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let sources = Set(pm.layers.all.filter { scene.layers.contains($0.id) }.compactMap { layer in if case .camera(let box) = layer.content { box.device } else { nil } })
        ForEach(studio.cameras.cameras.filter { sources.contains($0.source) && !$0.presets.isEmpty }) { camera in
            Picker(String(localized: "\(camera.name) goes to", comment: "Menu — of a scene: a place the camera is sent to"), selection: Binding(get: { scene.places[camera.id] }, set: { new in pm.scenes.change(scene.id) { $0.places[camera.id] = new } })) {
                Text(String(localized: "Stays where it is", comment: "Menu — of a scene: a camera is not moved")).tag(UUID?.none)
                ForEach(camera.presets) { Text($0.name).tag(UUID?.some($0.id)) }
            }
        }
    }
}

/// A scene with the slide that is live, or an example.
private struct ScenePicture: View {
    let scene: OutputScene
    @Environment(PresentationManager.self) private var pm
    @State private var held: PresentationManager.HeldLook?

    /// The look itself too: changed, imported again or deleted, it is under the
    /// same id.
    private struct Worn: Equatable { let key: String, look: PresentationManager.Theme? }

    var body: some View {
        let isLive = pm.liveContent.isLive, key = isLive ? pm.outputProfileKey : "song", worn = Worn(key: key, look: scene.looks[key].flatMap(pm.theme))
        let slide = isLive ? pm.liveContent.slide : EditorSample.slide(for: key, pm: pm, next: nil, picture: nil)
        SlidePicture(key: key, slide: scene.hidesWords ? nil : slide, look: SlideLook(pm: pm, key: key, held: held ?? pm.shownLook), screen: CGSize(width: 1920, height: 1080),
                     layers: pm.layers.all.filter { scene.layers.contains($0.id) })
            // The same look has a part for songs and one for the Bible.
            .task(id: worn) { held = worn.look.map { pm.held(alone($0.payload, key)) } }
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
