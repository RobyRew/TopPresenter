//
//  SongExport.swift
//  TopPresenter
//
//  Where to put exported songs.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SongExport {
    /// Some collections, or every song, as `.tpsong` files in a folder.
    static func askForFolder(_ collections: [SongCollection]?, tasks: LibraryTaskRunner) {
        guard let (folder, taken) = ExportFolder.ask(
            String(localized: "Choose a folder for the exported songs", comment: "Panel message"),
            making: { tasks.exportFolders(of: collections) }) else { return }
        if !tasks.exportSongs(collections: collections, to: folder, taken: taken) { AppNotices.shared.busy() }
    }

    static func askForFile(_ song: Song) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: TopPresenterFormat.song.fileExtension) ?? .json]
        panel.nameFieldStringValue = ExportNaming.filename(song.title, format: .song)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ExportService.exportSongToTopPresenterJSON(song).write(to: url, atomically: true, encoding: .utf8)
            AppNotices.shared.done(String(localized: "Song exported", comment: "Notice"), url.lastPathComponent)
        } catch {
            AppNotices.shared.failed(String(localized: "Export Failed", comment: "Alert title"), error.localizedDescription)
        }
    }
}
