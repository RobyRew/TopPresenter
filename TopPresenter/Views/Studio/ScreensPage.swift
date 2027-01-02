//
//  ScreensPage.swift
//  TopPresenter
//
//  Studio ▸ Screens: what each screen shows, on which display it is, and the
//  table that says how each draws each kind of content.
//

import SwiftUI

struct ScreensPage: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Stage {
            StageHeader(title: AppState.SidebarItem.screens.localizedName) {
                Text(String(localized: "The service drives the linked ones. Each draws the same slide in its own look.", comment: "Under the title of the page of the screens"))
            } actions: {
                AddScreenMenu()
            }
        } content: { width in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 20, alignment: .top)], alignment: .leading, spacing: 24) {
                        RoomCard()
                        ForEach(pm.screens.all) { ScreenCard(screen: $0) }
                        if pm.screens.all.isEmpty { FirstScreens() }
                    }
                    LooksTable()
                    LayersTable()
                }
                .frame(width: width, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
        .pageDetail(String(localized: "\(pm.screens.all.count + 1) screens", comment: "Under the title of the window"))
    }
}

private struct AddScreenMenu: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Menu {
            ForEach(OutputScreens.Kind.allCases, id: \.self) { kind in
                Button { pm.screens.add(kind) } label: {
                    Label(kind.name, systemImage: kind.systemImage)
                    Text(kind.note)
                }
            }
        } label: { Label(String(localized: "Add a screen", comment: "Button"), systemImage: "plus") }
            .menuStyle(.button).buttonStyle(.smallTile).menuIndicator(.hidden).fixedSize()
    }
}

/// Beside the Room, while it is alone: what another screen is good for.
private struct FirstScreens: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(OutputScreens.Kind.allCases, id: \.self) { kind in
                Button { pm.screens.add(kind) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: kind.systemImage).font(.system(size: 14)).frame(width: 22).foregroundStyle(Palette.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(kind.name).font(.system(size: 13, weight: .semibold))
                            Text(kind.note).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.secondary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 48)
                    .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).edge(Palette.hairline) }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - The cards

/// The one people look at. What it does is in the column at the right.
private struct RoomCard: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let look = pm.outputLook, live = pm.liveContent, display = pm.displays.target
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Color.black
                if pm.isBlackScreen {
                    Image(systemName: "moon.fill").font(.system(size: 20)).foregroundStyle(.white.opacity(0.28))
                } else {
                    SlidePicture(key: look.key, slide: live.isLive ? live.slide : nil, look: look, layers: pm.layers.layers(on: Layers.room))
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Corner.slide, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Corner.slide, style: .continuous).edge(Palette.hairline) }
            .overlay { if OutputState(pm) == .live { SlideRing(state: .live) } }
            HStack {
                Text(String(localized: "Room", comment: "The main screen, that people look at")).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 4)
                if pm.position != .window { PictureWindowButton(id: Layers.room) }
                RoomMenu(label: .dots)
            }
            .frame(height: 28)
            Text(pm.position == .window ? pm.position.name : pm.displays.hasNone ? String(localized: "No second screen", comment: "Room menu — heading")
                 : "\(display.name) · \(Int(display.resolution.width)) × \(Int(display.resolution.height))")
                .font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
        }
    }
}

private struct ScreenCard: View {
    let screen: OutputScreen
    @Environment(PresentationManager.self) private var pm
    private var holdsVerses: Bool { if case .verses = pm.screens.own[screen.id]?.cue.source { true } else { false } }
    @State private var name = ""
    @State private var isAimedAt = false
    @State private var asksToRemove = false
    @State private var hasRoom = true
    @FocusState private var isNaming: Bool

    var body: some View {
        let screens = pm.screens, isLinked = screens.isLinked(screen.id) && !screens.isWaiting(screen.id)
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Color.black
                ScreenPicture(screen: screen).aspectRatio(aspect, contentMode: .fit)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Corner.slide, style: .continuous))
            .overlay { if isAimedAt { RoundedRectangle(cornerRadius: Corner.slide, style: .continuous).edge(appAccent, lineWidth: 2) } }
            .modifier(TakesOntoScreen(id: screen.id, isAimedAt: $isAimedAt))
            HStack(spacing: 6) {
                TextField(String(localized: "Name", comment: "Field"), text: $name)
                    .textFieldStyle(.plain).font(.system(size: 15, weight: .semibold))
                    .focused($isNaming)
                    .onExitCommand { name = screen.name }
                    .onChange(of: isNaming) { if !isNaming { rename() } }
                    .onChange(of: screen.name, initial: true) { name = screen.name }
                LinkSign(screen: screen, hasWords: hasRoom).fixedSize()
                PictureWindowButton(id: screen.id)
                Menu {
                    ScreenMenu(screen: screen, opensPage: false)
                    if screen.stream == nil {
                        Divider()
                        Button(String(localized: "Remove this screen", comment: "Menu"), systemImage: "trash", role: .destructive) { asksToRemove = true }
                    }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
                    .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
            }
            .frame(height: 28)
            // The name comes before the word "Linked": "Stream, upright" was cut
            // in a narrow window.
            .background {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(name).font(.system(size: 15, weight: .semibold))
                        LinkSign(screen: screen, hasWords: true)
                        Color.clear.frame(width: 58)
                    }
                    .fixedSize().onAppear { hasRoom = true }
                    Color.clear.onAppear { hasRoom = false }
                }
                .hidden().accessibilityHidden(true)
            }
            HStack(spacing: 8) {
                Button(String(localized: "Black", comment: "Control button")) { screens.toggleBlack(screen.id) }
                    .buttonStyle(TileButtonStyle(isOn: screens.black.contains(screen.id), light: .ink, height: 28, hugs: true))
                Button(String(localized: "Hide text", comment: "Button — the words leave the output, the background stays")) { screens.toggleWords(screen.id) }
                    .buttonStyle(TileButtonStyle(isOn: screens.withoutWords.contains(screen.id), light: .ink, height: 28, hugs: true))
                Spacer(minLength: 0)
                if !isLinked {
                    HStack(spacing: 8) {
                        Button(String(localized: "Slide before here", comment: "Menu — of a screen on its own"), systemImage: "chevron.left") { screens.turn(screen.id, by: -1) }
                        Button(String(localized: "Next slide here", comment: "Menu — of a screen on its own"), systemImage: "chevron.right") { screens.turn(screen.id) }
                    }
                    .labelStyle(.iconOnly).buttonStyle(.smallTile)
                    // Its first one is on its way.
                    .disabled(screens.isLinked(screen.id))
                }
            }
            // With nothing to choose from it said "Nowhere" on every card.
            if screen.stream == nil, screen.display != nil || pm.displays.plugged.count > 1 { CardRow(String(localized: "Display", comment: "Screen setup — which display it is")) {
                Picker(String(localized: "Display", comment: "Screen setup — which display it is"), selection: ScreenPlaces.binding(screen, pm)) { ScreenPlaces(screen: screen) }
            } }
            if !isLinked {
                // Verses have nothing after them.
                if !holdsVerses { CardRow(String(localized: "Goes on after", comment: "Setting of a screen on its own")) {
                    Picker(String(localized: "Goes on after", comment: "Setting of a screen on its own"), selection: value(\.pace)) {
                        Text(String(localized: "By hand", comment: "Setting value — a screen goes on when it is told to")).tag(0.0)
                        ForEach(paces, id: \.self) { Text(Duration.seconds($0).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))).tag($0) }
                    }
                } }
                Button(String(localized: "Link to the Room again", comment: "Menu — a screen that was on its own"), systemImage: "link") { screens.link(screen.id) }
                    .buttonStyle(.smallTile)
            }
        }
        .confirmationDialog(String(localized: "Remove “\(screen.name)”?", comment: "Dialog title — a screen"), isPresented: $asksToRemove) {
            Button(String(localized: "Elimină", comment: "Context menu"), role: .destructive) { screens.remove(screen.id) }
        } message: { Text(String(localized: "Its window closes. Looks and slides stay as they are.", comment: "Dialog message — a screen is removed")) }
    }

    private var aspect: CGFloat {
        let size = pm.screens.size(of: screen)
        return size.height > 0 ? size.width / size.height : 16 / 9
    }
    private var paces: [Double] { Set([5.0, 10, 15, 20, 30, 60, screen.pace]).filter { $0 > 0 }.sorted() }

    private func value<T>(_ path: WritableKeyPath<OutputScreen, T>) -> Binding<T> {
        Binding(get: { screen[keyPath: path] }, set: { new in pm.screens.change(screen.id) { $0[keyPath: path] = new } })
    }

    private func rename() {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if new.isEmpty { name = screen.name } else { pm.screens.change(screen.id) { $0.name = new } }
    }
}

private struct CardRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control

    init(_ title: String, @ViewBuilder control: () -> Control) { self.title = title; self.control = control() }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12)).foregroundStyle(Palette.secondary).lineLimit(1)
            Spacer(minLength: 4)
            control.labelsHidden().controlSize(.small).fixedSize()
        }
        .frame(height: 24)
    }
}

// MARK: - The table

/// The one place that says what is where: a row for each kind of content, a
/// column for each screen.
private struct LooksTable: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Looks", comment: "Heading")).font(.system(size: 15, weight: .semibold))
                Text(String(localized: "How each screen draws each kind of content. People see a change with the next slide.", comment: "Beside the heading of the table of looks"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 0) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        heading(String(localized: "Room", comment: "The main screen, that people look at"))
                        ForEach(pm.screens.all) { heading($0.name) }
                    }
                    .frame(height: 32)
                    ForEach(["song", "bible", "text", "media"], id: \.self) { key in
                        Rectangle().fill(Palette.hairline).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            Label(PresentationManager.contentKeyLabel(key), systemImage: symbol(key)).font(.system(size: 13, weight: .medium)).fixedSize()
                            LookCell(key: key, screen: nil)
                            ForEach(pm.screens.all) { LookCell(key: key, screen: $0) }
                        }
                        .frame(height: 52)
                    }
                }
                .padding(.horizontal, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).edge(Palette.hairline) }
        }
    }

    private func heading(_ name: String) -> some View {
        Text(name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary).lineLimit(1)
    }

    private func symbol(_ key: String) -> String {
        switch key {
        case "song": "music.note"
        case "bible": "book"
        case "media": "photo"
        default: "rectangle.stack"
        }
    }
}

private struct LookCell: View {
    let key: String
    /// nil: the Room.
    let screen: OutputScreen?
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let id = screen == nil ? pm.resolvedThemeID(for: key) : screen?.looks[key], theme = id.flatMap(pm.theme)
        Menu {
            if screen != nil {
                choice(String(localized: "As in the Room", comment: "Look of a screen"), nil, isOn: theme == nil)
                Divider()
            }
            ForEach(pm.looks(for: key)) { choice($0.name, $0.id, isOn: $0.id == theme?.id) }
        } label: {
            HStack(spacing: 8) {
                LookPicture(key: key, theme: screen == nil ? nil : theme).frame(width: 58, height: 33)
                Text(theme?.name ?? (screen == nil ? String(localized: "Own", comment: "A look that has no name") : String(localized: "As in the Room", comment: "Look of a screen")))
                    .font(.system(size: 13)).foregroundStyle(theme == nil && screen != nil ? AnyShapeStyle(Palette.secondary) : AnyShapeStyle(.primary)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Palette.secondary)
            }
            .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("\(screen?.name ?? String(localized: "Room", comment: "The main screen, that people look at")), \(PresentationManager.contentKeyLabel(key))")
    }

    private func choice(_ name: String, _ id: UUID?, isOn: Bool) -> some View {
        Toggle(name, isOn: Binding(get: { isOn }, set: { _ in choose(id) }))
    }

    private func choose(_ id: UUID?) {
        if let screen { return pm.screens.setLook(id, for: key, on: screen.id) }
        guard let id else { return }
        // One cell is one kind of content: with a look for all of them, the
        // whole column would change.
        pm.setUsesPerPresenterThemes(true)
        // The one it has already stays as it is, with what was changed in it.
        if pm.themeAssignments[key] != id { pm.applyTheme(id: id, toProfileOnly: key) }
    }
}
