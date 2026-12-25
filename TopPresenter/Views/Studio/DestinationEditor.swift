//
//  DestinationEditor.swift
//  TopPresenter
//
//  Address and key of a destination. The key goes into the keychain of this
//  Mac and is not shown again.
//

import SwiftUI

struct DestinationEditor: View {
    let id: StreamDestination.ID
    @Environment(StreamStudio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var draft: StreamDestination?
    @State private var key = ""
    @State private var isRefused = false

    var body: some View {
        if let destination = draft ?? studio.broadcast.destinations.first(where: { $0.id == id }) {
            let platform = destination.platform
            VStack(spacing: 0) {
                Form {
                    Section {
                        TextField(String(localized: "Name", comment: "Field"), text: value(\.name, destination))
                        if platform.onlyShape == nil {
                            Picker(String(localized: "Shape", comment: "Of the picture of a stream: wide or upright"), selection: value(\.shape, destination)) {
                                ForEach(StreamShape.allCases, id: \.self) { Text($0.name).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            // Platforms end a stream whose picture changes its shape.
                            .disabled(studio.broadcast.state(id).isTrying)
                        }
                    } header: { Text(platform.name).font(.system(size: 17, weight: .bold)).foregroundStyle(.primary) }
                    Section {
                        TextField(String(localized: "Address", comment: "Field — of a streaming server"), text: value(\.address, destination), prompt: Text(verbatim: "rtmps://"))
                        SecureField(String(localized: "Stream key", comment: "Field"), text: $key,
                                    prompt: Text(studio.broadcast.hasKey(id) ? String(localized: "Saved in the keychain", comment: "In the field of a stream key that is there already") : String(localized: "Paste it here", comment: "In an empty field")))
                        if let page = platform.keyPage {
                            LabeledContent(String(localized: "Both are on its page", comment: "Address and key of a stream")) {
                                Button(String(localized: "Open the page", comment: "Button")) { openURL(page) }
                            }
                        }
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let note = platform.note { Text(note) }
                            Text(String(localized: "Whoever has the key can stream in your name. It stays in the keychain of this Mac.", comment: "Note under the field of a stream key"))
                            if isRefused {
                                Text(String(localized: "macOS did not take the key into the keychain.", comment: "Error")).foregroundStyle(Palette.warning)
                            }
                        }
                        .font(.system(size: 11)).foregroundStyle(Palette.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .formStyle(.grouped).scrollContentBackground(.hidden).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button(String(localized: "Cancel", comment: "Button")) { dismiss() }.buttonStyle(.tile).keyboardShortcut(.cancelAction)
                    Button(String(localized: "Save", comment: "Button")) { save(destination) }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
                }
                .padding(16)
            }
            .frame(width: 480)
            .background(Palette.panel)
        }
    }

    private func value<T>(_ path: WritableKeyPath<StreamDestination, T>, _ destination: StreamDestination) -> Binding<T> {
        Binding(get: { destination[keyPath: path] }, set: { new in
            var changed = destination
            changed[keyPath: path] = new
            draft = changed
        })
    }

    private func save(_ destination: StreamDestination) {
        // Some give both in one line. It is taken apart, or the key would stand
        // in the settings and on the screen, where anybody can read it.
        if key.isEmpty, !studio.broadcast.hasKey(id), let whole = RTMPAddress(destination.address, key: "") {
            guard studio.broadcast.setKey(whole.key, for: id) else { return isRefused = true }
            var apart = destination
            apart.address = whole.url
            keep(apart)
            // To be seen once: what is the address, and what the key.
            return draft = apart
        }
        if !key.isEmpty, !studio.broadcast.setKey(key.trimmingCharacters(in: .whitespacesAndNewlines), for: id) { return isRefused = true }
        keep(destination)
        dismiss()
    }

    private func keep(_ destination: StreamDestination) {
        studio.broadcast.change(id) { kept in
            kept = destination
            kept.address = destination.address.trimmingCharacters(in: .whitespacesAndNewlines)
            if kept.name.isEmpty { kept.name = kept.platform.name }
        }
    }
}

extension StreamPlatform {
    /// What has to be there first. From the pages of the platforms:
    /// docs/STREAMING.md.
    var note: String? {
        switch self {
        case .tiktok: String(localized: "TikTok gives a key only to some accounts. It allows no QR codes and no names of other platforms in the picture.", comment: "Note on a streaming platform")
        case .instagram: String(localized: "Instagram shows the upright picture, and ends a stream after one hour, or four.", comment: "Note on a streaming platform")
        case .telegram: String(localized: "In the channel: Live Stream, then “Stream with…”. Begin the stream there first.", comment: "Note on a streaming platform")
        default: nil
        }
    }
}
