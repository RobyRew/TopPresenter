//
//  SongRows.swift
//  TopPresenter
//
//  A song in the list and in the grid.
//

import SwiftUI

struct SongRow: View {
    let entry: SongIndexEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.title).lineLimit(1)
            HStack(spacing: 6) {
                Text(entry.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer(minLength: 0)
                SongBadges(entry: entry)
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 8).opacity(0.5) }
        .contentShape(Rectangle())
    }
}

struct SongTile: View {
    let entry: SongIndexEntry
    let isSelected: Bool
    @Environment(PinStore.self) private var pins
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 0) {
            SongThemeSlideView(text: entry.firstLine.isEmpty ? entry.title : entry.firstLine, fontSize: 8).frame(height: 62)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.title).font(.callout.weight(.medium)).lineLimit(entry.author.isEmpty ? 2 : 1)
                if !entry.author.isEmpty { Text(entry.author).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                Spacer(minLength: 0)
                SongBadges(entry: entry)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
        }
        .frame(height: 132, alignment: .top)
        .libraryTile(isSelected: isSelected)
        .overlay(alignment: .topTrailing) {
            if isHovered || pins.isPinned(entry.id) {
                Button { pins.togglePin(entry.id) } label: { Image(systemName: pins.isPinned(entry.id) ? "pin.fill" : "pin") }
                    .buttonStyle(.bordered).buttonBorderShape(.circle).controlSize(.small)
                    .padding(4)
                    .help(pins.isPinned(entry.id) ? String(localized: "Anulează fixarea", comment: "Tooltip — unpin song")
                          : String(localized: "Fixează sus", comment: "Tooltip — pin song to top"))
            }
        }
        .onHover { isHovered = $0 }
    }
}

struct SongBadges: View {
    let entry: SongIndexEntry
    @Environment(PinStore.self) private var pins

    var body: some View {
        HStack(spacing: 4) {
            if pins.isPinned(entry.id) {
                Image(systemName: "pin.fill").foregroundStyle(appAccent)
                    .help(String(localized: "Fixat pentru această sesiune", comment: "Pinned badge"))
            }
            if entry.verified {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    .help(String(localized: "Verificat", comment: "Verified badge"))
            }
            if entry.versionCount > 1 { Badge("\(entry.versionCount)×", tint: .purple) }
            if !entry.language.isEmpty { Badge(entry.language.uppercased(), tint: .blue) }
            if !entry.songNumber.isEmpty { Badge("#\(entry.songNumber)") }
        }
        .font(.caption2)
    }
}
