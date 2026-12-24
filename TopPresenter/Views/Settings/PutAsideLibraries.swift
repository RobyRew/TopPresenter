//
//  PutAsideLibraries.swift
//  TopPresenter
//
//  Libraries `StoreRecovery` moved aside because they did not open. Shown only
//  when there is one: until now a library that was moved aside could be looked
//  at in Finder and that was all.
//

import AppKit
import SwiftData
import SwiftUI

struct PutAsideLibraries: View {
    struct Aside: Identifiable, Sendable {
        let folder: URL
        let date: Date?
        let size: Int
        var id: String { folder.lastPathComponent }
    }

    /// Looked for by the page: a section that is not there yet runs no task,
    /// so the one that looked for them here never did.
    let libraries: [Aside]
    @State private var requested = StoreRecovery.requestedReturn(label: "library")
    @State private var chosen: Aside?

    var body: some View {
        // A section of a form that is not there when it has nothing to say.
        Group {
            if !libraries.isEmpty {
                Section {
                    ForEach(libraries) { library in row(library) }
                } header: {
                    Text(String(localized: "Libraries moved aside", comment: "Settings section"))
                } footer: {
                    SettingsNote(String(localized: "These could not be opened and were kept. A library that is brought back changes places with the current one.", comment: "Settings footer"))
                }
            }
        }
        .confirmationDialog(
            String(localized: "Bring this library back?", comment: "Confirmation title"),
            isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }), presenting: chosen
        ) { library in
            Button(String(localized: "Bring Back at Next Launch", comment: "Button")) {
                StoreRecovery.requestReturn(of: library.folder, label: "library")
                requested = library.id
            }
            Button(String(localized: "Cancel", comment: "Alert button"), role: .cancel) {}
        } message: { _ in
            Text(String(localized: "When TopPresenter starts next, the current library is moved aside and this one takes its place. If it still does not open, nothing is lost.", comment: "Confirmation message"))
        }
    }

    private func row(_ library: Aside) -> some View {
        LabeledContent {
            if requested == library.id {
                Button(String(localized: "Cancel", comment: "Alert button")) {
                    StoreRecovery.cancelReturn(label: "library")
                    requested = nil
                }
            } else {
                Button(String(localized: "Show in Finder", comment: "Button")) {
                    NSWorkspace.shared.activateFileViewerSelecting([library.folder])
                }
                Button(String(localized: "Bring Back…", comment: "Button")) { chosen = library }
            }
        } label: {
            Text(library.date?.formatted(date: .long, time: .shortened) ?? library.id)
            Text(requested == library.id
                ? String(localized: "Comes back at the next launch", comment: "Settings status")
                : library.size.formatted(.byteCount(style: .file)))
        }
    }

    static func find() async -> [Aside] {
        let store = TopPresenterApp.container.configurations.first?.url
        return await Task.detached {
            guard let store else { return [] }
            return StoreRecovery.putAside(beside: store, label: "library").map { folder in
                let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
                let size = names.reduce(0) { total, name in
                    total + ((try? FileManager.default.attributesOfItem(atPath: folder.appending(path: name).path)[.size] as? Int) ?? 0)
                }
                let date = (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate
                return Aside(folder: folder, date: date, size: size)
            }
        }.value
    }
}
