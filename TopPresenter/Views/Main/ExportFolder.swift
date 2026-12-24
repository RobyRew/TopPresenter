//
//  ExportFolder.swift
//  TopPresenter
//
//  The folder several files are exported to, and what becomes of the ones it
//  has under the same names. The panel for a folder asks nothing, unlike the
//  one for a file, and an earlier export with changes made by hand was gone.
//

import AppKit

enum ExportFolder {
    /// `taken`: names not to be used again; those of the folder's files when
    /// they are to be kept. nil when the operator went back.
    static func ask(_ message: String, making names: () -> [String]) -> (folder: URL, taken: Set<String>)? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.message = message
        panel.prompt = String(localized: "Export Here", comment: "Panel button")
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }

        let present = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.map { $0.lowercased() } ?? [])
        let again = names().filter { present.contains($0.lowercased()) }
        guard let first = again.first else { return (folder, []) }
        let alert = NSAlert()
        alert.messageText = again.count == 1
            ? String(localized: "“\(first)” is already in this folder", comment: "Alert title — export")
            : String(localized: "\(again.count) of the exported items are already in this folder", comment: "Alert title — export")
        alert.informativeText = String(localized: "Replacing writes over the files of the same name. Keeping both adds a number to the new ones.", comment: "Alert message — export")
        alert.addButton(withTitle: String(localized: "Keep Both", comment: "Alert button"))
        alert.addButton(withTitle: String(localized: "Replace", comment: "Alert button"))
        alert.addButton(withTitle: String(localized: "Cancel", comment: "Alert button"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return (folder, present)
        case .alertSecondButtonReturn: return (folder, [])
        default: return nil
        }
    }
}
