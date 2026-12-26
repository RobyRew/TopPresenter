//
//  Layers.swift
//  TopPresenter
//
//  Things that lie over the slides and do not belong to one: a logo, a clock, a
//  countdown, a name, an announcement, a camera. Each is made once, and is on or off for
//  every screen by itself.
//

import SwiftUI

struct Layer: Identifiable, Codable, Equatable {
    /// The boxes a look has, taken out of it.
    enum Content: Codable, Equatable {
        case text(PresentationManager.CustomTextBox)
        case media(PresentationManager.MediaBox)
        case camera(CameraBox)
        /// Out of the chat. Never kept: it goes when it is taken away.
        case message(ChatCard)
        /// How the viewers have answered. Not kept either.
        case poll(PollCard)
    }

    struct PollCard: Codable, Equatable {
        struct Option: Codable, Equatable {
            var text: String
            var votes: Int
        }
        var question: String
        var options: [Option]
        /// It can still be answered, and how: by number, in the chat.
        var isOpen: Bool
        var isByNumber: Bool

        var total: Int { options.reduce(0) { $0 + $1.votes } }
        func share(_ option: Option) -> Double { total > 0 ? Double(option.votes) / Double(total) : 0 }
    }

    struct ChatCard: Codable, Equatable {
        var author: String
        var source: String
        var text: String
    }

    struct CameraBox: Codable, Equatable {
        /// The id macOS has for it.
        var device = ""
        /// What it was called, for while it is not plugged in.
        var deviceName = ""
        var frame = PresentationManager.TextBoxFrame(x: 0, y: 0, width: 1, height: 1)
        /// Over the background and under the words.
        var isBehind = true
        var fills = true
        var isMirrored = false
        var cornerRadius = 0.0
        var opacity = 1.0
    }

    var id = UUID()
    var name = ""
    var content: Content
    /// The number of the slide, taken out of a look.
    var tellsPlace: Bool { if case .text(let box) = content { box.sourceRaw == "slideNumber" } else { false } }
    /// The letters it was made with: over another look it is still the same.
    var letters = PresentationManager.CommonText()

    var frame: PresentationManager.TextBoxFrame {
        get {
            switch content {
            case .text(let box): box.frame
            case .media(let box): box.frame
            case .camera(let box): box.frame
            case .message, .poll: .init(x: 0, y: 0, width: 1, height: 1)
            }
        }
        set {
            switch content {
            case .text(var box): box.frame = newValue.clamped(); content = .text(box)
            case .media(var box): box.frame = newValue.clamped(); content = .media(box)
            case .camera(var box): box.frame = newValue.clamped(); content = .camera(box)
            case .message, .poll: break
            }
        }
    }

    var token: String {
        switch content {
        case .text(let box): PresentationManager.customToken(box.id)
        case .media(let box): PresentationManager.mediaToken(box.id)
        case .camera, .message, .poll: ""
        }
    }

    var isBehind: Bool { if case .camera(let box) = content { box.isBehind } else { false } }

    /// A look with nothing in it but this.
    @MainActor
    func look(_ pm: PresentationManager, key: String) -> SlideLook {
        var layout = PresentationManager.LayoutProfile()
        switch content {
        case .text(var box):
            (box.isVisible, box.displayOnRaw) = (true, "all")
            layout.customTextBoxes = [box]
        case .media(var box):
            (box.isVisible, box.displayOnRaw, box.showOnRaw) = (true, "all", "always")
            layout.mediaBoxes = [box]
        case .camera, .message, .poll: break
        }
        var payload = PresentationManager.ThemePayload()
        payload.text = letters
        payload.profiles = [key: layout]
        return SlideLook(pm: pm, key: key, held: .init(payload: payload, media: [:], chords: [:]))
    }
}

@Observable
@MainActor
final class Layers {
    typealias ID = Layer.ID
    /// The Room in the list of who has which layer; the others go by the id of
    /// their screen.
    static let room = UUID(uuidString: "00000000-0000-4000-8000-0000000C0001")!

    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "pm_layers", onKey = "pm_layersOn"

    /// From the back to the front.
    private(set) var all: [Layer] { didSet { if all != oldValue { store(all, Self.key) } } }
    private(set) var on: [UUID: Set<ID>] { didSet { if on != oldValue { store(on, Self.onKey) } } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        func read<T: Decodable>(_ key: String) -> T? { defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        all = read(Self.key) ?? []
        on = read(Self.onKey) ?? [:]
    }

    private func store(_ value: some Encodable, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    subscript(id: ID) -> Layer? { all.first { $0.id == id } }

    // MARK: - Which there are

    @discardableResult
    func add(_ layer: Layer) -> Layer {
        all.append(layer)
        return layer
    }

    func change(_ id: ID, _ change: (inout Layer) -> Void) {
        guard let place = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[place])
    }

    func remove(_ id: ID) {
        withAnimation(.easeInOut(duration: 0.3)) { on = on.mapValues { $0.subtracting([id]) }.filter { !$0.value.isEmpty } }
        all.removeAll { $0.id == id }
    }

    func move(from: IndexSet, to: Int) { all.move(fromOffsets: from, toOffset: to) }

    // MARK: - Where they are on

    func layers(on screen: UUID) -> [Layer] {
        let ids = on[screen] ?? [], own = all.filter { ids.contains($0.id) }
        // Over all of them.
        return message.map { $0.screens.contains(screen) ? own + [$0.layer] : own } ?? own
    }

    /// A message out of the chat, or how a question stands, on these screens.
    struct Message: Equatable {
        let id: String
        var layer: Layer
        var screens: Set<UUID>
    }
    private(set) var message: Message?

    func show(_ new: Message?) {
        guard new != message else { return }
        withAnimation(.easeInOut(duration: 0.3)) { message = new }
    }

    func isOn(_ id: ID, _ screen: UUID) -> Bool { on[screen]?.contains(id) == true }

    /// At once: a layer is not part of the slide, and does not wait for the next.
    func set(_ id: ID, _ isOn: Bool, on screen: UUID) {
        guard self[id] != nil, self.isOn(id, screen) != isOn else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            var ids = on[screen] ?? []
            if isOn { ids.insert(id) } else { ids.remove(id) }
            on[screen] = ids.isEmpty ? nil : ids
        }
    }

    /// All of a scene.
    func set(_ ids: Set<ID>, on screen: UUID) {
        guard on[screen] ?? [] != ids else { return }
        withAnimation(.easeInOut(duration: 0.3)) { on[screen] = ids.isEmpty ? nil : ids }
    }

    /// The screen is gone.
    func forget(_ screen: UUID) { on[screen] = nil }
}
