//
//  PowerPointSongImporter.swift
//  TopPresenter
//
//  Songs kept as PowerPoint files. `Deck` is the presentation as it is drawn;
//  `SlideDeckSong` turns its slides into verses, a chorus and a play order.
//
//  Everything is read in this process: a helper such as /usr/bin/ditto does
//  not inherit the sandbox's access to the file the user chose.
//

import Foundation

nonisolated final class PowerPointSongImporter: SongImporter {
    var format: SupportedSongFormat { .powerPoint }

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        let deck: Deck
        do {
            deck = try Deck(contentsOf: fileURL)
        } catch BinaryPowerPoint.ReadError.encrypted {
            throw SongImportError.invalidFormat(String(localized: "the presentation is protected with a password", comment: "Import error"))
        } catch {
            throw SongImportError.invalidFormat(String(localized: "not a PowerPoint presentation", comment: "Import error"))
        }
        guard let song = SlideDeckSong.result(fileName: fileURL.deletingPathExtension().lastPathComponent, deck: deck) else { throw SongImportError.noSongsFound }
        return song
    }
}
