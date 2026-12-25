//
//  Layer+New.swift
//  TopPresenter
//
//  What a new layer begins as, and one made out of a box of a look.
//

import SwiftUI

extension Layer {
    enum Kind: CaseIterable { case text, clock, countdown, reference }

    init(_ kind: Kind, now: Date = .now) {
        var box = PresentationManager.CustomTextBox()
        box.style.isCustomized = true
        box.style.weightRaw = "semibold"
        switch kind {
        case .text:
            box.text = String(localized: "Text nou", comment: "Default text of a newly added custom text box")
            // Over the words: at the foot is the title of the song.
            (box.frame, box.style.fontSize) = (.init(x: 0.05, y: 0.02, width: 0.9, height: 0.1), 48)
        case .clock:
            box.sourceRaw = "time"
            (box.frame, box.style.fontSize, box.style.hAlignRaw) = (.init(x: 0.76, y: 0.03, width: 0.2, height: 0.08), 44, "trailing")
        case .countdown:
            box.sourceRaw = "countdown"
            // Ten minutes from now, on the full minute.
            let target = Date(timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate + 600) / 60).rounded(.up) * 60)
            box.sourceFormatRaw = PresentationManager.ClockOptions(target: target).raw
            (box.frame, box.style.fontSize) = (.init(x: 0.25, y: 0.38, width: 0.5, height: 0.24), 160)
        case .reference:
            box.sourceRaw = "reference"
            (box.frame, box.style.fontSize, box.style.hAlignRaw) = (.init(x: 0.05, y: 0.86, width: 0.6, height: 0.08), 44, "leading")
        }
        self.init(name: kind.name, content: .text(box))
    }

    /// A picture or a video of its own; nil when the file cannot be opened.
    init?(file: URL) {
        guard let bookmark = PresentationManager.makeBookmark(for: file) else { return nil }
        var box = PresentationManager.MediaBox()
        (box.fileName, box.bookmarkData) = (file.lastPathComponent, bookmark)
        box.mediaTypeRaw = PresentationManager.mediaType(forExtension: file.pathExtension)
        self.init(name: file.deletingPathExtension().lastPathComponent, content: .media(box))
    }

    init(camera: CaptureDevice, isSmall: Bool = false) {
        var box = CameraBox(device: camera.id, deviceName: camera.name)
        if isSmall { (box.isBehind, box.frame, box.cornerRadius) = (false, .init(x: 0.68, y: 0.64, width: 0.29, height: 0.29), 16) }
        self.init(name: camera.name, content: .camera(box))
    }

    var systemImage: String {
        switch content {
        case .camera: "video"
        case .message: "text.bubble"
        case .poll: "chart.bar"
        case .text(let box):
            switch box.sourceRaw {
            case "time", "date": "clock"
            case "countdown", "elapsed": "timer"
            case "static": "textbox"
            default: "text.quote"
            }
        case .media(let box): box.mediaTypeRaw == "video" ? "film" : "photo"
        }
    }
}

extension Layer.Kind {
    var name: String {
        switch self {
        case .text: String(localized: "Text", comment: "A new layer")
        case .clock: String(localized: "Clock", comment: "A new layer")
        case .countdown: String(localized: "Countdown", comment: "A new layer")
        case .reference: String(localized: "Reference", comment: "A new layer — the verse or the song that is on the screen")
        }
    }
    var systemImage: String {
        switch self {
        case .text: "textbox"
        case .clock: "clock"
        case .countdown: "timer"
        case .reference: "text.quote"
        }
    }
}

extension PresentationManager {
    /// The box of a look as a layer; the look keeps its own. nil: what is in it
    /// is of the slide, and there is none without.
    func layer(from identity: BoxIdentity, in key: String? = nil) -> Layer? {
        let look = look(in: key), name = boxLabel(for: identity, pm: self)
        switch identity {
        case .section: return nil
        case .custom(let id):
            guard var box = look.customBox(id) else { return nil }
            box.id = UUID()
            return Layer(name: name, content: .text(box), letters: look.text)
        case .media(let id):
            guard var box = look.mediaBox(id), !box.isLive else { return nil }
            box.id = UUID()
            return Layer(name: name, content: .media(box), letters: look.text)
        }
    }
}
