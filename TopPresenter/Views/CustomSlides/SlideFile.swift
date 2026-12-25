//
//  SlideFile.swift
//  TopPresenter
//
//  Slides as a file, and what they are called.
//

import AppKit
import UniformTypeIdentifiers

enum SlideFile {
    static func save(_ slides: [PresentationSlide], as deck: SlideDecks.Deck? = nil) {
        guard !slides.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: TopPresenterFormat.slides.fileExtension) ?? .json]
        panel.nameFieldStringValue = ExportNaming.filename(deck?.name ?? (slides.count == 1 ? slides[0].displayTitle : String(localized: "Slides", comment: "Default deck name")), format: .slides)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try SlideDeckArchiveService.export(slides, as: deck).write(to: url, options: .atomic)
            AppNotices.shared.done(String(localized: "Slides exported", comment: "Notice"), url.lastPathComponent)
        } catch {
            AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
        }
    }
}

extension PresentationSlide {
    var displayTitle: String {
        if !title.isEmpty { return title }
        let line = content.firstLine
        return line.isEmpty ? String(localized: "Untitled", comment: "Placeholder") : line
    }

    /// The live data it quotes: what makes a slide dynamic.
    var tokenCount: Int { SlideTemplate.tokenCount(title) + SlideTemplate.tokenCount(subtitle) + SlideTemplate.tokenCount(content) }
}
