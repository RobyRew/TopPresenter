//
//  Scenes.swift
//  TopPresenter
//
//  A scene is what one click puts on a screen: which layers are on, how the
//  slides look there, and whether there are words at all. It is made for no
//  screen in particular.
//

import SwiftUI

struct OutputScene: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var layers: Set<Layer.ID> = []
    /// By presenter; one that is missing is drawn as in the Room.
    var looks: [String: UUID] = [:]
    var hidesWords = false
    /// Where cameras go with it, by the ids of the cameras.
    var places: [UUID: UUID] = [:]
}

extension OutputScene {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        layers = try c.decode(Set<Layer.ID>.self, forKey: .layers)
        looks = try c.decode([String: UUID].self, forKey: .looks)
        hidesWords = try c.decode(Bool.self, forKey: .hidesWords)
        places = (try? c.decode([UUID: UUID].self, forKey: .places)) ?? [:]
    }
}

@Observable
@MainActor
final class OutputScenes {
    @ObservationIgnored weak var pm: PresentationManager?
    /// A camera is sent to a place, or taken there while nobody sees it.
    @ObservationIgnored var send: (_ camera: UUID, _ place: UUID) -> Void = { _, _ in }
    @ObservationIgnored var isAt: (_ camera: UUID, _ place: UUID) -> Bool = { _, _ in true }
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "pm_scenes"
    private(set) var all: [OutputScene] {
        didSet { if all != oldValue, let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: Self.key) } }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        all = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([OutputScene].self, from: $0) } ?? []
    }

    // MARK: - Which there are

    /// What a screen shows now, by a name.
    @discardableResult
    func keep(_ screen: OutputScreen, named name: String) -> OutputScene {
        let new = scene(of: screen, named: name)
        all.append(new)
        return new
    }

    private func scene(of screen: OutputScreen, named name: String = "") -> OutputScene {
        OutputScene(name: name, layers: pm?.layers.on[screen.id] ?? [], looks: screen.looks, hidesWords: pm?.screens.withoutWords.contains(screen.id) == true)
    }

    func add(_ scene: OutputScene) { all.append(scene) }
    func remove(_ id: OutputScene.ID) { all.removeAll { $0.id == id } }
    func change(_ id: OutputScene.ID, _ change: (inout OutputScene) -> Void) {
        guard let place = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[place])
    }

    // MARK: - On a screen

    /// At once, like a layer: a camera does not wait for the next slide.
    func show(_ scene: OutputScene, on screens: [OutputScreen]) {
        guard let pm else { return }
        for (camera, place) in scene.places { send(camera, place) }
        for screen in screens {
            pm.layers.set(scene.layers.filter { pm.layers[$0] != nil }, on: screen.id)
            pm.screens.change(screen.id) { $0.looks = scene.looks }
            if pm.screens.withoutWords.contains(screen.id) != scene.hidesWords { pm.screens.toggleWords(screen.id) }
        }
        pm.screens.dress()
    }

    /// The screen shows it: a layer switched on since, or another look, and it
    /// is another one.
    func isOn(_ scene: OutputScene, _ screen: OutputScreen) -> Bool {
        let now = self.scene(of: screen)
        // Two scenes can have the same camera and differ in where it looks.
        return scene.places.allSatisfy { isAt($0.key, $0.value) } && now.looks == scene.looks && now.hidesWords == scene.hidesWords && now.layers == scene.layers.filter { pm?.layers[$0] != nil }
    }

    // MARK: - To begin with

    enum Start: CaseIterable {
        case cameraWithWords, slidesWithCamera, slides, camera

        var name: String {
            switch self {
            case .cameraWithWords: String(localized: "Camera with words", comment: "A scene")
            case .slidesWithCamera: String(localized: "Slides and a small camera", comment: "A scene")
            case .slides: String(localized: "Slides only", comment: "A scene")
            case .camera: String(localized: "Camera only", comment: "A scene")
            }
        }
        var needsCamera: Bool { self != .slides }
    }

    /// The layers it needs are made with it, or taken if they are there.
    @discardableResult
    func add(_ start: Start, _ camera: CaptureDevice?) -> OutputScene? {
        guard let pm, camera != nil || !start.needsCamera else { return nil }
        var scene = OutputScene(name: start.name)
        if let camera, start.needsCamera {
            let isSmall = start == .slidesWithCamera
            let known = pm.layers.all.first { layer in
                if case .camera(let box) = layer.content { box.device == camera.id && box.isBehind != isSmall } else { false }
            }
            scene.layers = [(known ?? pm.layers.add(Layer(camera: camera, isSmall: isSmall))).id]
        }
        if start == .cameraWithWords { scene.looks = Dictionary(uniqueKeysWithValues: ["song", "bible", "text"].map { ($0, PresentationManager.lowerThirdLookID) }) }
        scene.hidesWords = start == .camera
        all.append(scene)
        return scene
    }
}
