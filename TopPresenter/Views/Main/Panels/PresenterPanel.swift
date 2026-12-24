//
//  PresenterPanel.swift
//  TopPresenter
//
//  The panel beside every module: what is about to be shown, the buttons that
//  show it, what is playing, and the theme. Each module used to build its own,
//  and they had drifted: Hide beside Show in two, in place of it in two more,
//  red in one; no way to stop an audio track from the sessions panel.
//

import SwiftUI

struct PresenterPanel<Card: View, Transport: View, Extra: View>: View {
    let module: AppState.SidebarItem
    @ViewBuilder let card: () -> Card
    @ViewBuilder let transport: () -> Transport
    /// The module's own part: its quick settings, the running order.
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(contentType: module)
            Divider()
            card().padding(12)
            transport().padding(.horizontal, 12)
            OutputButtons().padding(12)
            PlayerControls()
            Divider()
            extra().frame(maxHeight: .infinity, alignment: .top)
            Divider()
            PanelFooter()
        }
        .background(.background)
    }
}

/// Which module this is, and what the output is doing.
struct PanelHeader: View {
    let contentType: AppState.SidebarItem
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        @Bindable var pm = pm
        HStack(spacing: 6) {
            Label(contentType.localizedName, systemImage: contentType.systemImage).font(.headline)
            Spacer()
            if pm.isFrozen {
                Badge(String(localized: "Frozen", comment: "Output state"), systemImage: "snowflake", tint: .orange)
            }
            if pm.isBlackScreen {
                Badge(String(localized: "Black", comment: "Control button"), systemImage: "moon.fill", tint: .orange)
            } else if pm.liveContent.isLive {
                Badge(String(localized: "LIVE", comment: "Live indicator"), systemImage: "dot.radiowaves.left.and.right", tint: .red, isSolid: true)
            }
            // Beside the picture it works on.
            Toggle(String(localized: "Edit Mode", comment: "Toolbar button"), systemImage: "rectangle.dashed", isOn: $pm.isEditMode)
                .toggleStyle(.button).buttonStyle(.borderless).labelStyle(.iconOnly)
                .disabled(contentType.layoutProfileKey == nil && !pm.isEditMode)
                .help(contentType.layoutProfileKey == nil
                      ? String(localized: "The layout is edited in Bible, Songs, Slides and Media", comment: "Toolbar tooltip — Edit Mode in Sessions")
                      : String(localized: "Toggle Edit Mode — shows layout bounds", comment: "Toolbar tooltip"))
        }
        .motion(Motion.quick, value: [pm.isFrozen, pm.isBlackScreen, pm.liveContent.isLive])
        .padding(.horizontal, 12)
        .frame(height: 38)
    }
}

// MARK: - Back, the one main button, forward

struct TransportStep {
    var isEnabled = true
    var help: String
    /// The step leaves the chapter: two chevrons, in orange.
    var leaves = false
    let action: () -> Void
}

struct TransportMain {
    var title = String(localized: "Show", comment: "Control button")
    var systemImage = "play.fill"
    var isEnabled = true
    var isStop = false
    let action: () -> Void
}

struct TransportBar<Accessory: View>: View {
    let back: TransportStep
    let main: TransportMain
    let forward: TransportStep
    @ViewBuilder var accessory: () -> Accessory
    @Environment(\.isQuickSearchOpen) private var isQuickSearchOpen

    var body: some View {
        HStack(spacing: 8) {
            button(back, symbol: "chevron.left").keyboardShortcut(.leftArrow, modifiers: [])
            Button(action: main.action) {
                Label(main.title, systemImage: main.systemImage).fontWeight(.semibold).lineLimit(1).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(main.isStop ? .red : appAccent)
            .disabled(!main.isEnabled)
            // Return starts and shows; it does not stop a running session, and
            // under ⌘K it belongs to the search.
            .keyboardShortcut(main.isStop || isQuickSearchOpen ? nil : KeyboardShortcut(.return, modifiers: []))
            accessory()
            button(forward, symbol: "chevron.right").keyboardShortcut(.rightArrow, modifiers: [])
        }
        .controlSize(.large)
    }

    private func button(_ step: TransportStep, symbol: String) -> some View {
        Button(action: step.action) {
            Image(systemName: step.leaves ? "\(symbol).2" : symbol).fontWeight(.semibold).frame(width: 18)
        }
        .buttonStyle(.bordered)
        .tint(step.leaves ? .orange : nil)
        .disabled(!step.isEnabled)
        .help(step.help)
        .accessibilityLabel(step.help)
    }
}

extension TransportBar where Accessory == EmptyView {
    init(back: TransportStep, main: TransportMain, forward: TransportStep) { self.init(back: back, main: main, forward: forward) { EmptyView() } }
}

/// What the main button would show, and where in the whole it is.
struct TransportTitle<Trailing: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage).imageScale(.small)
            Text(title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            trailing()
        }
        .font(.caption)
        .foregroundStyle(appAccent)
    }
}

// MARK: - Black, freeze, clear

struct OutputButtons: View {
    var body: some View {
        HStack(spacing: 8) {
            BlackToggle()
            FreezeToggle()
            Spacer(minLength: 0)
            ClearButton()
        }
        .lineLimit(1)
    }
}

/// On means the output is held back from what the panel shows, so both are
/// orange while on, here and in the toolbar.
struct BlackToggle: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Toggle(isOn: Binding(get: { pm.isBlackScreen }, set: { _ in pm.toggleBlack() })) {
            Label(String(localized: "Black", comment: "Control button"), systemImage: pm.isBlackScreen ? "moon.fill" : "moon")
        }
        .toggleStyle(.button)
        .tint(.orange)
        .help(String(localized: "Toggle Black Screen", comment: "Toolbar tooltip"))
    }
}

struct FreezeToggle: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Toggle(isOn: Binding(get: { pm.isFrozen }, set: { _ in pm.toggleFreeze() })) {
            Label(String(localized: "Freeze", comment: "Control button"), systemImage: "snowflake")
        }
        .toggleStyle(.button)
        .tint(.orange)
        .help(String(localized: "Îngheață ieșirea — modifici liber fără să se vadă pe ecran", comment: "Toolbar tooltip"))
    }
}

/// What clearing can do besides clearing: the menu of the button, and the
/// choice for a deep press in Settings.
enum ClearAction: String, CaseIterable, Identifiable {
    case clear, goBlack, gotoBible, gotoSongs, gotoMedia, clearAll, freeze

    static let menu: [ClearAction] = [.goBlack, .gotoBible, .gotoSongs, .gotoMedia, .clearAll]
    static let deepPress: [ClearAction] = [.clearAll, .goBlack, .gotoBible, .gotoSongs, .gotoMedia, .freeze]
    static let deepPressKey = "forceTouchClearAction"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .clear: String(localized: "Golește Ecranul", comment: "Clear menu")
        case .goBlack: String(localized: "Golește și Ecran Negru", comment: "Clear menu")
        case .gotoBible: String(localized: "Golește și Mergi la Biblie", comment: "Clear menu")
        case .gotoSongs: String(localized: "Golește și Mergi la Cântece", comment: "Clear menu")
        case .gotoMedia: String(localized: "Golește și Mergi la Media", comment: "Clear menu")
        case .clearAll: String(localized: "Golește Tot (ecran + selecție)", comment: "Clear menu")
        case .freeze: String(localized: "Îngheață Prezentarea", comment: "Force touch option")
        }
    }

    var systemImage: String {
        switch self {
        case .clear: "xmark.rectangle"
        case .goBlack: "moon.fill"
        case .gotoBible: "book.closed"
        case .gotoSongs: "music.note.list"
        case .gotoMedia: "photo.on.rectangle"
        case .clearAll: "trash"
        case .freeze: "snowflake"
        }
    }

    func perform(_ pm: PresentationManager, _ appState: AppState, _ library: LibraryManager) {
        if self == .freeze { return pm.toggleFreeze() }
        pm.clearOutput(thenBlack: self == .goBlack)
        switch self {
        case .gotoBible: appState.selectedSidebarItem = .bible
        case .gotoSongs: appState.selectedSidebarItem = .songs
        case .gotoMedia: appState.selectedSidebarItem = .media
        case .clearAll:
            library.clearVerseSelection()
            library.isAutoFillActive = false
        case .clear, .goBlack, .freeze: break
        }
    }
}

struct ClearButton: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(AppState.self) private var appState
    @Environment(LibraryManager.self) private var library
    @AppStorage(ClearAction.deepPressKey) private var deepPress = ClearAction.clearAll.rawValue
    /// When a deep press last ran its action.
    @State private var deepPressedAt: Date?

    private var deepAction: ClearAction { ClearAction(rawValue: deepPress) ?? .clearAll }

    var body: some View {
        Menu {
            ForEach(ClearAction.menu) { action in
                if action == .clearAll { Divider() }
                Button(action.title, systemImage: action.systemImage) { action.perform(pm, appState, library) }
            }
        } label: {
            Label(String(localized: "Clear", comment: "Control button"), systemImage: ClearAction.clear.systemImage)
        } primaryAction: {
            // The deep press's own mouse-up still arrives here, and clearing
            // would lift the black screen or freeze it had just set.
            if let deepPressedAt, Date.now.timeIntervalSince(deepPressedAt) < 1.5 {
                self.deepPressedAt = nil
            } else {
                pm.clearOutput()
            }
        }
        .menuStyle(.button)
        .fixedSize()
        .overlay {
            ForceTouchDetector {
                deepPressedAt = .now
                deepAction.perform(pm, appState, library)
            }
        }
        .help(String(localized: "Clear Output (Force Touch: \(deepAction.title))", comment: "Tooltip"))
    }
}
