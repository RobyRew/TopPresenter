//
//  AppCommands.swift
//  TopPresenter
//
//  Created by Cosmin Calin on 17/03/2026.
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// MARK: - File Menu Commands
struct FileCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Section {
                Button(String(localized: "New service…", comment: "Menu")) {
                    LibraryAction.newSession.post()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button(String(localized: "Filă Nouă", comment: "Menu item — new tab")) {
                    // Cap the number of main windows/tabs to keep things sane
                    let mainCount = NSApp.windows.filter {
                        $0.identifier?.rawValue.hasPrefix(WindowIdentifiers.main) == true
                    }.count
                    guard mainCount < 10 else { return }
                    openWindow(id: WindowIdentifiers.main)
                }
                .keyboardShortcut("t", modifiers: [.command])
            }

            Section {
                Button(String(localized: "Open a file…", comment: "Menu item — looked at and shown without being imported")) {
                    NotificationCenter.default.post(name: .openFiles, object: nil)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }

            Section {
                Button(String(localized: "Import Bible...", comment: "Menu item")) {
                    Notification.Name.postImport(.bible)
                }
                .keyboardShortcut("i", modifiers: [.command])

                Button(String(localized: "Import Songs...", comment: "Menu item")) {
                    Notification.Name.postImport(.song)
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            }

            Section {
                Button(String(localized: "Export Bibles…", comment: "Menu item")) {
                    NotificationCenter.default.post(name: .exportBible, object: nil)
                }
                .keyboardShortcut("e", modifiers: [.command])

                Button(String(localized: "Exportă toate cântecele…", comment: "Menu — export every song"), action: LibraryAction.exportSongs.post)
                    .keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }
    }
}

// MARK: - Presentation Menu Commands
struct PresentationCommands: Commands {
    let pm: PresentationManager

    var body: some Commands {
        CommandMenu(String(localized: "Presentation", comment: "Menu title")) {
            Button(String(localized: "Put on the screen", comment: "Menu item — opens the output window")) {
                NotificationCenter.default.post(name: .startPresentation, object: nil)
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])

            Divider()

            Button(String(localized: "Black", comment: "Control button")) {
                NotificationCenter.default.post(name: .toggleBlackScreen, object: nil)
            }
            .keyboardShortcut("b", modifiers: [.command])

            Button(String(localized: "Freeze", comment: "Control button")) {
                NotificationCenter.default.post(name: .toggleFreeze, object: nil)
            }
            .keyboardShortcut("f", modifiers: [.command])

            Button(String(localized: "Hide text", comment: "Button — the words leave the output, the background stays")) {
                NotificationCenter.default.post(name: .clearOutput, object: nil)
            }
            .keyboardShortcut(.escape, modifiers: [])

            Button(String(localized: "Take off the screen", comment: "Room menu — hides the output window")) {
                NotificationCenter.default.post(name: .hideOutput, object: nil)
            }
            .keyboardShortcut(.escape, modifiers: [.command])

            Picker(String(localized: "Position", comment: "Where the slides lie: over other windows, behind them, in a window"), selection: Bindable(pm).position) { PositionChoices() }

            Menu(String(localized: "In windows of their own", comment: "Heading — pictures, small over other programs")) { PictureWindowToggles().environment(pm) }

            Divider()

            Button(String(localized: "End the service", comment: "Button — nothing follows from it any more")) {
                NotificationCenter.default.post(name: .endService, object: nil)
            }

            EditLookButton()

            Divider()

            Button(String(localized: "Increase Font Size", comment: "Menu item")) {
                NotificationCenter.default.post(name: .increaseFontSize, object: nil)
            }
            .keyboardShortcut("+", modifiers: [.command, .option])

            Button(String(localized: "Decrease Font Size", comment: "Menu item")) {
                NotificationCenter.default.post(name: .decreaseFontSize, object: nil)
            }
            .keyboardShortcut("-", modifiers: [.command, .option])

            Button(String(localized: "Reset Font Size", comment: "Menu item")) {
                NotificationCenter.default.post(name: .resetFontSize, object: nil)
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
        }
    }
}

// MARK: - View Menu Commands
struct ViewCommands: Commands {
    /// For the words only: SwiftUI brings the values of the window in front into a
    /// menu when it is opened. Until then an item that was grey without one had no
    /// shortcut either.
    @FocusedBinding(\.rightSide) private var rightSide: Bool?

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(rightSide == false ? String(localized: "Show the right side", comment: "Menu item — the column of the output") : String(localized: "Hide the right side", comment: "Menu item — the column of the output")) {
                NotificationCenter.default.post(name: .toggleRightSide, object: nil)
            }
            .keyboardShortcut("i", modifiers: [.command, .control])
            Button(String(localized: "Chat of the stream", comment: "Menu item — shows it beside the page Live, or hides it")) { NotificationCenter.default.post(name: .toggleChat, object: nil) }
                .keyboardShortcut("c", modifiers: [.command, .control])

            Divider()

            ForEach(Array(AppState.SidebarItem.numbered.enumerated()), id: \.element) { place, module in
                Button(module.localizedName) { module.open() }
                    .keyboardShortcut(KeyEquivalent(Character("\(place + 1)")), modifiers: [.command])
            }

            Divider()

            SlideSizeButtons()

            Divider()

            Button(String(localized: "Presentation History", comment: "Menu item")) { AppState.SidebarItem.history.open() }
                .keyboardShortcut("y", modifiers: [.command])

            Divider()

            Button(String(localized: "Focus Search", comment: "Menu item")) {
                NotificationCenter.default.post(name: .focusSearch, object: SearchRequest())
            }
            .keyboardShortcut("l", modifiers: [.command])

            Button(String(localized: "Quick Search", comment: "Menu item")) {
                NotificationCenter.default.post(name: .quickSearch, object: nil)
            }
            .keyboardShortcut("k", modifiers: [.command])
        }
    }
}

/// More slides beside each other, or fewer and larger ones, on every page.
private struct SlideSizeButtons: View {
    @AppStorage(SlideColumns.key) private var moreOrLess = 0

    var body: some View {
        Button(String(localized: "Larger slides", comment: "Menu item")) { moreOrLess = max(moreOrLess - 1, -4) }
            .keyboardShortcut("+", modifiers: [.command])
        Button(String(localized: "Smaller slides", comment: "Menu item")) { moreOrLess = min(moreOrLess + 1, 4) }
            .keyboardShortcut("-", modifiers: [.command])
        Button(String(localized: "Usual size", comment: "Menu item — of the slides on a page")) { moreOrLess = 0 }
            .keyboardShortcut("0", modifiers: [.command])
    }
}

// MARK: - Updater (app menu, beside "About")
struct UpdaterCommands: Commands {
    @ObservedObject var updater: UpdateController
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(String(localized: "Caută actualizări…", comment: "Menu item")) {
                updater.checkForUpdates()
            }
            .disabled(!updater.canCheckForUpdates)
        }
    }
}

// MARK: - Help Menu Commands
struct HelpCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button(String(localized: "TopPresenter Help", comment: "Menu item")) {
                NSWorkspace.shared.open(URL(string: "https://github.com/RobyRew/TopPresenter")!)
            }

            Divider()

            Button(String(localized: "Keyboard Shortcuts", comment: "Menu item")) {
                NotificationCenter.default.post(name: .showKeyboardShortcuts, object: nil)
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])

            Divider()

            Button(String(localized: "About TopPresenter", comment: "Menu item")) {
                NSApplication.shared.orderFrontStandardAboutPanel(
                    options: [
                        .applicationName: "TopPresenter",
                        .applicationVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
                        .version: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "",
                        .credits: NSAttributedString(
                            string: "Professional worship presentation software for macOS.\n© 2026 TopPresenter",
                            attributes: [
                                .font: NSFont.systemFont(ofSize: 11),
                                .foregroundColor: NSColor.secondaryLabelColor
                            ]
                        )
                    ]
                )
            }
        }
    }
}

// MARK: - Notification Names
nonisolated extension Notification.Name {
    // File
    static let exportBible = Notification.Name("TopPresenter.exportBible")

    // Presentation
    static let startPresentation = Notification.Name("TopPresenter.startPresentation")
    static let toggleBlackScreen = Notification.Name("TopPresenter.toggleBlackScreen")
    static let toggleFreeze = Notification.Name("TopPresenter.toggleFreeze")
    static let clearOutput = Notification.Name("TopPresenter.clearOutput")
    static let hideOutput = Notification.Name("TopPresenter.hideOutput")
    static let toggleRightSide = Notification.Name("TopPresenter.toggleRightSide")
    static let toggleChat = Notification.Name("TopPresenter.toggleChat")
    static let endService = Notification.Name("TopPresenter.endService")
    static let increaseFontSize = Notification.Name("TopPresenter.increaseFontSize")
    static let decreaseFontSize = Notification.Name("TopPresenter.decreaseFontSize")
    static let resetFontSize = Notification.Name("TopPresenter.resetFontSize")

    // View / Navigation
    /// userInfo "module": the `SidebarItem` the front window goes to.
    static let openModule = Notification.Name("TopPresenter.openModule")
    /// userInfo "action": a `LibraryAction` for the front window.
    static let libraryAction = Notification.Name("TopPresenter.libraryAction")
    static let focusSearch = Notification.Name("TopPresenter.focusSearch")
    static let quickSearch = Notification.Name("TopPresenter.quickSearch")

    // Import and the library
    /// The ONE import entry point. userInfo: "urls" -> [URL] (optional — an
    /// empty sheet opens on its drop zone), "kinds" -> [String] raw
    /// `ImportKind` values to preselect when opened from a specific library.
    static let importFiles = Notification.Name("TopPresenter.importFiles")
    /// Files opened in Finder or with "Open a file…": userInfo "urls" -> [URL];
    /// without any the panel asks which.
    static let openFiles = Notification.Name("TopPresenter.openFiles")

    /// Open the import sheet with one kind ticked. The other files of a folder
    /// are listed too, but not included on their own.
    static func postImport(_ kind: ImportKind, of files: [URL] = []) {
        NotificationCenter.default.post(name: .importFiles, object: nil, userInfo: ["kinds": [kind.rawValue], "urls": files])
    }

    /// The song/media/session library changed (import, edit, delete) —
    /// SearchIndex listens and schedules a debounced background rebuild.
    static let libraryDidChange = Notification.Name("TopPresenter.libraryDidChange")

    /// A new edition of a Bible has taken over the "id" in `userInfo`, and the
    /// one it replaces ("old", a `PersistentIdentifier`) is about to be deleted.
    /// Posted on the main thread and answered before the deletion.
    static let bibleWillBeReplaced = Notification.Name("TopPresenter.bibleWillBeReplaced")

    /// An import writes over these songs (`userInfo["songs"]`, ids), and did.
    /// Posted on the main thread around each batch.
    nonisolated static let songsWillBeReplaced = Notification.Name("TopPresenter.songsWillBeReplaced")
    nonisolated static let songsWereReplaced = Notification.Name("TopPresenter.songsWereReplaced")

    /// Rows are about to go: `userInfo["rows"]` is a `DoomedRows`.
    static let libraryWillDelete = Notification.Name("TopPresenter.libraryWillDelete")

    /// Every window lets go of what it has selected among them before this
    /// returns. Bulk deletes run as SQL, which leaves a selected object pointing
    /// at a row that is gone, and only the window that gave the command used to
    /// clear its own.
    static func postWillDelete(_ rows: DoomedRows) {
        NotificationCenter.default.post(name: .libraryWillDelete, object: nil, userInfo: ["rows": rows])
    }

    /// `userInfo` key on `.libraryDidChange`: the `ImportKind` raw values that
    /// actually changed. Absent means "assume everything", which is what every
    /// poster did before and what any future one gets for free.
    static let changedKindsKey = "TopPresenter.changedKinds"

    /// Announce a library change, naming what moved.
    ///
    /// Call this rather than posting `.libraryDidChange` bare. An un-named post
    /// means "assume everything", and assuming everything means `SearchIndex`
    /// re-walks the whole song library — three full-table fetches — because a
    /// session was renamed or a photo was deleted. At 40k songs that walk is
    /// seconds of store contention with the main thread.
    /// nonisolated like the bare `post` it replaces — import and maintenance
    /// call sites are off the main actor, and `NotificationCenter` is safe to
    /// post from anywhere (`SearchIndex` observes on `.main`).
    nonisolated static func postLibraryChange(_ kinds: ImportKind...) {
        NotificationCenter.default.post(
            name: .libraryDidChange, object: nil,
            userInfo: [Notification.Name.changedKindsKey: kinds.map(\.rawValue)])
    }

    /// `userInfo` key: the `UUID`s of the songs a `.song` change touched.
    static let changedSongIDsKey = "TopPresenter.changedSongIDs"

    /// Announce a change to SPECIFIC songs — an edit, a verified toggle, a move
    /// between collections, a creation.
    ///
    /// Naming the songs is what lets `SearchIndex` update those entries in
    /// place rather than re-walk the library. Use `postLibraryChange(.song)`
    /// for anything that cannot name them (an import batch, a bulk delete) and
    /// the index falls back to the full rebuild.
    nonisolated static func postSongChange(_ ids: [UUID]) {
        NotificationCenter.default.post(
            name: .libraryDidChange, object: nil,
            userInfo: [Notification.Name.changedKindsKey: [ImportKind.song.rawValue],
                       Notification.Name.changedSongIDsKey: ids])
    }

    // Layout

    // Help
    static let showKeyboardShortcuts = Notification.Name("TopPresenter.showKeyboardShortcuts")
}

nonisolated enum DoomedRows: Sendable {
    case bibles([UUID]), songs([UUID]), collections([UUID]), allSongs
}

/// What the "+" menu, the menu bar and the empty states ask of the module that
/// owns it. The front window goes to that module first when it shows another.
enum LibraryAction: String {
    case newSong, newSession, newSlide, addToSession, exportSongs, exportSlides, exportHistory

    var module: AppState.SidebarItem {
        switch self {
        case .newSong, .exportSongs: .songs
        case .newSession, .addToSession: .schedule
        case .newSlide, .exportSlides: .customSlides
        case .exportHistory: .history
        }
    }

    func post() { NotificationCenter.default.post(name: .libraryAction, object: nil, userInfo: ["action": rawValue]) }

    static func from(_ note: Notification) -> LibraryAction? { (note.userInfo?["action"] as? String).flatMap(LibraryAction.init) }
}

extension AppState.SidebarItem {
    /// Take the front window to this module.
    func open() { NotificationCenter.default.post(name: .openModule, object: nil, userInfo: ["module": rawValue]) }
}
