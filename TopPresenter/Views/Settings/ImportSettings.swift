//
//  ImportSettings.swift
//  TopPresenter
//
//  What can be imported, and the libraries that were moved aside.
//

import SwiftUI

struct ImportSettings: View {
    @State private var putAside: [PutAsideLibraries.Aside] = []

    var body: some View {
        PutAsideLibraries(libraries: putAside)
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
