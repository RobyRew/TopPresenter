//
//  ScreenTiles.swift
//  TopPresenter
//
//  The screens besides the Room, small: in the column of the output, and what
//  can be done with each.
//

import SwiftData
import SwiftUI

/// Black behind it: what a screen shows, small.
struct ScreenPicture: View {
    let screen: OutputScreen
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        ZStack {
            Color.black
            if let shown = pm.screens.shown(on: screen) {
                if shown.isBlack {
                    Image(systemName: "moon.fill").font(.system(size: 16)).foregroundStyle(.white.opacity(0.28))
                } else {
                    SlidePicture(key: shown.look.key, slide: shown.slide, look: shown.look, screen: pm.screens.size(of: screen), layers: pm.layers.layers(on: screen.id))
                }
            }
        }
        .clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Palette.hairline) }
        .overlay {
            if pm.screens.isShowing(screen), !pm.screens.isMissing(screen) {
                RoundedRectangle(cornerRadius: Corner.small + 2, style: .continuous).inset(by: -2).strokeBorder(Palette.live, lineWidth: 2)
            }
        }
        .overlay(alignment: .bottomTrailing) { if pm.screens.isWaiting(screen.id) { ProgressView().controlSize(.small).padding(5) } }
        .contentShape(.rect)
    }
}

/// The others besides the Room, as many beside each other as there is room.
struct ScreenTiles: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        FlowLayout(hSpacing: 12, vSpacing: 12, isCentered: false) { ForEach(pm.screens.all) { ScreenTile(screen: $0) } }
    }
}

private struct ScreenTile: View {
    let screen: OutputScreen
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @State private var isAimedAt = false

    var body: some View {
        let size = pm.screens.size(of: screen), width = min((56 * size.width / max(size.height, 1)).rounded(), 100)
        Menu { ScreenMenu(screen: screen) } label: {
            VStack(alignment: .leading, spacing: 5) {
                ScreenPicture(screen: screen).frame(width: width, height: 56)
                HStack(spacing: 4) {
                    Text(screen.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 2)
                    LinkSign(screen: screen)
                }
                .frame(width: width)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .overlay { if isAimedAt { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(appAccent, lineWidth: 2) } }
        .modifier(TakesOntoScreen(id: screen.id, isAimedAt: $isAimedAt))
        .help(screen.name)
    }
}

/// Whether it follows the service, and whether its display is there.
struct LinkSign: View {
    let screen: OutputScreen
    var hasWords = false
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let isLinked = pm.screens.isLinked(screen.id) && !pm.screens.isWaiting(screen.id), isMissing = pm.screens.isMissing(screen), isCovered = pm.screens.isCovered(screen)
        let words = isCovered ? String(localized: "TopPresenter is on this display", comment: "State of a screen — the window of the app is where it should be")
            : isMissing ? String(localized: "Not connected", comment: "Output state — there is no screen for it")
            : isLinked ? String(localized: "Linked", comment: "A screen that follows the service") : String(localized: "On its own", comment: "A screen that does not follow the service")
        HStack(spacing: 4) {
            Image(systemName: isCovered ? "macwindow" : isMissing ? "cable.connector.slash" : isLinked ? "link" : "arrow.triangle.branch")
            if hasWords { Text(words) }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(isMissing ? Palette.warning : Palette.secondary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .help(words)
    }
}

/// What can be done with one screen, on its tile and on its card.
struct ScreenMenu: View {
    let screen: OutputScreen
    /// On its card the page is open already.
    var opensPage = true
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    /// None in the window of the stream, which has no pages.
    @Environment(AppState.self) private var appState: AppState?

    var body: some View {
        let screens = pm.screens, isLinked = screens.isLinked(screen.id) && !screens.isWaiting(screen.id)
        Section(screen.name) {
            Toggle(String(localized: "Black", comment: "Control button"), isOn: Binding(get: { screens.black.contains(screen.id) }, set: { _ in screens.toggleBlack(screen.id) }))
            Toggle(String(localized: "Hide text", comment: "Control button — takes the words off and leaves the background"),
                   isOn: Binding(get: { screens.withoutWords.contains(screen.id) }, set: { _ in screens.toggleWords(screen.id) }))
        }
        Section {
            if !isLinked {
                Button(String(localized: "Link to the Room again", comment: "Menu — a screen that was on its own"), systemImage: "link") { screens.link(screen.id) }
                Button(String(localized: "Next slide here", comment: "Menu — of a screen on its own"), systemImage: "forward.end") { screens.turn(screen.id) }.disabled(screens.isLinked(screen.id))
                Button(String(localized: "Slide before here", comment: "Menu — of a screen on its own"), systemImage: "backward.end") { screens.turn(screen.id, by: -1) }.disabled(screens.isLinked(screen.id))
            }
            Button(String(localized: "Show the next slide only here", comment: "Menu — the screen is on its own from then on"), systemImage: "arrow.triangle.branch") {
                if let next = cues.next { cues.show(next, on: screen.id, among: cues.row(of: next)) }
            }
            .disabled(cues.next == nil)
        }
        Section {
            if screen.stream == nil {
                Picker(String(localized: "Display", comment: "Screen setup — which display it is"), selection: ScreenPlaces.binding(screen, pm)) { ScreenPlaces(screen: screen) }
            }
            Toggle(String(localized: "In a window of its own", comment: "Tooltip, menu — a picture, small over other programs"),
                   isOn: Binding(get: { screens.isInWindow(screen.id) }, set: { screens.setInWindow(screen.id, $0) }))
            if isLinked {
                Picker(String(localized: "Room is black", comment: "Setting of a screen — what it does meanwhile"),
                       selection: Binding(get: { screen.keepsWords }, set: { keeps in screens.change(screen.id) { $0.keepsWords = keeps } })) {
                    Text(String(localized: "Black too", comment: "Setting value — a screen while the Room is black")).tag(false)
                    Text(String(localized: "The words stay", comment: "Setting value — a screen while the Room is black")).tag(true)
                }
                .pickerStyle(.menu)
            }
            if opensPage, let appState {
                Button(String(localized: "Set up screens…", comment: "Menu"), systemImage: "slider.horizontal.3") { appState.selectedSidebarItem = .screens }
            }
        }
    }
}

/// Where a screen can be: on a display that nothing else is on.
struct ScreenPlaces: View {
    let screen: OutputScreen
    @Environment(PresentationManager.self) private var pm

    static func binding(_ screen: OutputScreen, _ pm: PresentationManager) -> Binding<OutputScreen.Place> {
        Binding(get: { pm.screens[screen.id]?.place ?? .nowhere }, set: { place in pm.screens.change(screen.id) { $0.place = place } })
    }

    var body: some View {
        Text(String(localized: "Nowhere", comment: "A screen that is not shown on any display")).tag(OutputScreen.Place.nowhere)
        // Its own also while the app is on it: the menu had nothing chosen then.
        ForEach(pm.displays.plugged.filter { $0.id == screen.display || $0.id != pm.displays.operators && !pm.displays.hasRoom($0.id) }) {
            Text($0.name).tag(OutputScreen.Place.display($0.id))
        }
        if let id = screen.display, !pm.displays.plugged.contains(where: { $0.id == id }) {
            Text(String(localized: "Ecranul ales (deconectat)", comment: "Picker option — the chosen display is not connected")).tag(OutputScreen.Place.display(id))
        }
    }
}

/// What a right click on a slide begins with, on every page that has slides.
struct CueMenu: View {
    let source: CueSource
    /// Of a song: what Next shows at once.
    var slide: SongSlide?
    /// The slides or pictures it stands among.
    var row: [UUID]?
    @Environment(Cues.self) private var cues

    var body: some View {
        Button(String(localized: "Make it next", comment: "Menu — the first slide of an item"), systemImage: "arrow.right.to.line") { cues.choose(source, slide: slide, among: row) }
        Button(String(localized: "Show now", comment: "Menu"), systemImage: "play.fill") { cues.show(source, among: row) }
        ShowOnScreen { source } row: { row ?? [] }
    }
}

/// In the menus of slides, songs and files; nothing while there is only the
/// Room.
struct ShowOnScreen: View {
    let source: () -> CueSource?
    var row: () -> [UUID] = { [] }
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues

    var body: some View {
        if !pm.screens.all.isEmpty {
            Menu(String(localized: "Show only on", comment: "Menu — followed by the names of the screens"), systemImage: "arrow.triangle.branch") {
                ForEach(pm.screens.all) { screen in
                    Button(screen.name) { if let source = source() { cues.show(source, on: screen.id, among: row()) } }
                }
            }
        }
    }
}

/// A song, verses or a file dropped on a screen go on there by themselves.
struct TakesOntoScreen: ViewModifier {
    let id: OutputScreen.ID
    @Binding var isAimedAt: Bool
    @Environment(Cues.self) private var cues

    func body(content: Content) -> some View {
        content.dropDestination(for: DraggedContent.self) { dropped, _ in
            guard let draft = dropped.first?.drafts.first, let source = cues.source(of: draft) else { return false }
            // The slides after its first one: the screen goes on by itself.
            let row: [UUID] = if case .slides(let deck) = draft { deck.slides.map(\.id) } else { [] }
            cues.show(source, on: id, among: row)
            return true
        } isTargeted: { isAimedAt = $0 }
    }
}
