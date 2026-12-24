//
//  BibleView.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 14/03/2026.
//

import SwiftData
import SwiftUI

/// Books and chapters of the translation beside the verses of the open
/// chapter. As a grid the books are over the chapters, as a list beside them.
struct BibleView: View {
    @Environment(LibraryManager.self) private var libraryManager
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \BibleModule.name) private var modules: [BibleModule]

    @AppStorage("bibleViewMode") private var viewMode = LibraryViewMode.list
    @AppStorage("rememberLastModule") private var remembersModule = true
    @AppStorage("defaultBibleModuleName") private var rememberedModule = ""
    @AppStorage("bibleListChaptersWidth") private var chaptersWidth = 132.0
    @AppStorage("bibleGridBooksFraction") private var booksFraction = 0.55

    var body: some View {
        Group {
            if modules.isEmpty {
                ContentUnavailableView {
                    Label(String(localized: "No Bible Modules", comment: "Empty state title"), systemImage: "book.closed")
                } description: {
                    Text(String(localized: "Import a Bible module to get started.\nSupported: .tpbible, OSIS XML, Zefania XML, MySword, USFM, Unbound Bible", comment: "Empty state message"))
                } actions: {
                    Button(String(localized: "Import Bible", comment: "Button"), systemImage: "square.and.arrow.down") { Notification.Name.postImport(.bible) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if libraryManager.selectedBibleModule == nil {
                TranslationChoice(modules: modules)
            } else {
                ResizableSplit(storageKey: "split_bible", minLeading: 280, maxFraction: 0.55) { navigation } trailing: { BibleContentPanel() }
            }
        }
        // The window opens it; one imported since then is opened here.
        .onAppear { libraryManager.openRememberedTranslation(in: modelContext) }
        .onChange(of: libraryManager.selectedBibleModule?.name) { _, name in
            if remembersModule, let name { rememberedModule = name }
        }
    }

    private var navigation: some View {
        GeometryReader { geo in
            if viewMode == .grid {
                VStack(spacing: 0) {
                    BibleBooksGrid().frame(height: geo.size.height * min(max(booksFraction, 0.25), 0.8))
                    PaneDivider(drags: .vertical, value: { booksFraction }) { start, moved in
                        booksFraction = min(max(start + moved / max(geo.size.height, 1), 0.25), 0.8)
                    }
                    BibleChaptersPanel()
                }
            } else {
                let widest = geo.size.width * 0.6
                HStack(spacing: 0) {
                    BibleBooksList()
                    // The chapters are on the right: to the left is wider.
                    PaneDivider(drags: .horizontal, value: { chaptersWidth }) { start, moved in
                        chaptersWidth = min(max(start - moved, 84), widest)
                    }
                    BibleChaptersPanel(columns: 2).frame(width: min(max(chaptersWidth, 84), widest))
                }
            }
        }
    }
}

/// Before a translation is chosen: all of them.
private struct TranslationChoice: View {
    let modules: [BibleModule]
    @Environment(LibraryManager.self) private var libraryManager

    var body: some View {
        VStack(spacing: 16) {
            ContentUnavailableView(String(localized: "Select a Bible Module", comment: "No-selection splash title"), systemImage: "books.vertical",
                                   description: Text(String(localized: "Pick a translation to browse its books, chapters and verses — then send any passage to the screen. You can switch translations anytime from the toolbar above.", comment: "No-selection splash message")))
                .fixedSize(horizontal: false, vertical: true)
            Text(String(localized: "\(modules.count) translations available", comment: "No-selection splash subheader"))
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LibraryGrid(items: modules) { module in
                Button { libraryManager.selectModule(module) } label: {
                    VStack(spacing: 2) {
                        Text(module.shortName).fontWeight(.semibold)
                        if module.name != module.shortName { Text(module.name).font(.caption).foregroundStyle(.secondary).truncationMode(.middle) }
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .libraryTile(isSelected: false)
                }
                .buttonStyle(.plain)
                .help(module.name)
            }
        }
        .padding(.top, 32)
        .frame(maxWidth: 900, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
    }
}
