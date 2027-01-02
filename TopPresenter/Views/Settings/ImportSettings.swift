//
//  ImportSettings.swift
//  TopPresenter
//
//  What can be imported, and the libraries that were moved aside.
//

import SwiftUI

struct ImportSettings: View {
    @Environment(LibraryTaskRunner.self) private var tasks
    @State private var putAside: [PutAsideLibraries.Aside] = []

    var body: some View {
        PutAsideLibraries(libraries: putAside)
        Section {
            LabeledContent(String(localized: "Songs and Bibles that are here already", comment: "Settings row")) {
                Button(String(localized: "Correct", comment: "Button — replaces old Romanian letters, separates lines and stanzas, takes chords and credits out of the words")) { tasks.correctLetters() }
                    .disabled(tasks.isBusy)
            }
        } header: {
            Label(String(localized: "Letters and lines", comment: "Settings section"), systemImage: "character.textbox")
        } footer: {
            SettingsNote(String(localized: "Writes ș and ț where older files have ş and ţ. Takes out of the words what nobody sings: chords go over their line, “Chorus:” and “Refren” begin a part, and credits go to the copyright and the notes. In PowerPoint songs that an earlier version imported, it also separates lines and stanzas that run together. New files are corrected as they are imported.", comment: "Settings info"))
        }
        // From `ImportCatalog`, so the list is what the importer accepts.
        ForEach(ImportKind.allCases) { kind in
            let formats = ImportCatalog.importable.filter { $0.kind == kind }
            if !formats.isEmpty {
                Section {
                    ForEach(formats) { format in
                        LabeledContent {
                            Text(format.fileExtensions.map { ".\($0)" }.joined(separator: "  "))
                        } label: {
                            HStack(spacing: 6) {
                                Text(format.displayName)
                                if format.isNative { Badge(String(localized: "native", comment: "Format badge")) }
                            }
                        }
                    }
                } header: {
                    Label(kind.displayName, systemImage: kind.systemImage)
                }
            }
        }
        Section {
        } footer: {
            SettingsNote(String(localized: "The TopPresenter formats are the only ones that survive a round trip whole — cross-references, footnotes, section headings and all.", comment: "Settings info"))
        }
        .task { putAside = await PutAsideLibraries.find() }
    }
}
