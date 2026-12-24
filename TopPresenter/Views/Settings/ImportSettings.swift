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
            LabeledContent(String(localized: "Old Romanian letters in the library", comment: "Settings row")) {
                Button(String(localized: "Correct", comment: "Button — replaces old Romanian letters")) { tasks.correctLetters() }
                    .disabled(tasks.isBusy)
            }
        } header: {
            Label(String(localized: "Romanian letters", comment: "Settings section"), systemImage: "character.textbox")
        } footer: {
            Text(String(localized: "Writes ș and ț where older files have ş and ţ, in songs and Bibles. Files are corrected as they are imported.", comment: "Settings info"))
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
                                if format.isNative { Badge(String(localized: "native", comment: "Format badge"), tint: appAccent) }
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
            Text(String(localized: "The TopPresenter formats are the only ones that survive a round trip whole — cross-references, footnotes, section headings and all.", comment: "Settings info"))
        }
        .task { putAside = await PutAsideLibraries.find() }
    }
}
