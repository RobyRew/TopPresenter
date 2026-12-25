//
//  MenuBarPanel.swift
//  TopPresenter
//
//  In the menu bar of macOS, over every other program: whoever speaks from
//  PowerPoint, or looks something up in a browser, has the output at hand
//  without looking for TopPresenter.
//

import SwiftUI

struct MenuBarPanel: View {
    static let key = "showsMenuBarItem"
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let cue = cues.nextCue
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                LivePicture(isSmall: true).frame(width: size.width, height: size.height)
                LiveWords(hasPlayButton: true)
                Spacer(minLength: 0)
            }
            HStack(spacing: 12) {
                NextPicture(cue: cue)
                    .frame(width: size.width, height: size.height)
                    .clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Palette.hairline) }
                    .overlay { if cue != nil { SlideRing(state: .next, corner: Corner.small) } }
                NextWords()
                Spacer(minLength: 0)
            }
            VStack(spacing: 8) {
                ShowButtons(height: 36)
                HoldButtons(height: 36)
            }
            line
            VStack(alignment: .leading, spacing: 2) {
                heading(String(localized: "Position", comment: "Where the slides lie: over other windows, behind them, in a window"))
                ForEach(OutputWindow.Level.allCases, id: \.self) { position($0) }
            }
            let pictures = pm.screens.picturesToChoose
            if !pictures.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    heading(String(localized: "In windows of their own", comment: "Heading — pictures, small over other programs"))
                    FlowLayout(hSpacing: 6, vSpacing: 6, isCentered: false) {
                        ForEach(pictures, id: \.self) { id in
                            let isOpen = pm.screens.isInWindow(id)
                            Button(pm.screens.name(of: id), systemImage: isOpen ? "pip.exit" : "pip.enter") { pm.screens.setInWindow(id, !isOpen) }
                                .buttonStyle(.tile(isOn: isOpen)).accessibilityAddTraits(isOpen ? .isSelected : [])
                        }
                    }
                }
            }
            line
            HStack {
                Button(String(localized: "Open TopPresenter", comment: "Button — in the menu bar of macOS"), action: open).buttonStyle(.quiet).padding(.leading, -9)
                Spacer(minLength: 8)
                // Beside the picture it is where a slide was taken off.
                if !pm.isPutAway {
                    Group {
                        if pm.isAway { ShowAgainButton().labelStyle(.titleOnly) } else { Button(String(localized: "Take off the screen", comment: "Room menu — hides the output window")) { pm.hideOutputNow() } }
                    }
                    .buttonStyle(.quiet).padding(.trailing, -9)
                }
            }
        }
        .padding(16)
        .frame(width: 340)
        .modifier(OutputKeys(isSearching: false))
    }

    private var size: CGSize { CGSize(width: min((54 * pm.displays.picture.aspectRatio).rounded(), 124), height: 54) }
    private var line: some View { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.horizontal, -16) }
    private func heading(_ text: String) -> some View { Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.secondary) }

    private func position(_ level: OutputWindow.Level) -> some View {
        let isOn = pm.position == level
        return Button { pm.position = level } label: {
            HStack(spacing: 10) {
                Image(systemName: level.systemImage).font(.system(size: 13)).foregroundStyle(isOn ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.secondary)).frame(width: 18)
                Text(level.name).font(.system(size: 13, weight: isOn ? .semibold : .regular))
                Spacer(minLength: 8)
                if isOn { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)) }
            }
        }
        .buttonStyle(PanelLineStyle())
        .padding(.horizontal, -8)
        .help(level.note)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func open() {
        NSApp.activate()
        if let window = MainWindows.front { window.makeKeyAndOrderFront(nil) } else { openWindow(id: WindowIdentifiers.main) }
    }
}

private struct PanelLineStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1).padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 28)
            .background(.primary.opacity(configuration.isPressed ? 0.14 : isHovered ? 0.08 : 0), in: .rect(cornerRadius: Corner.small, style: .continuous))
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

/// The sign itself says what nobody may forget: black, frozen, hidden words.
struct MenuBarSign: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        let state = OutputState(pm)
        Image(systemName: sign(state)).accessibilityLabel("TopPresenter")
    }

    private func sign(_ state: OutputState) -> String {
        switch state {
        case .nothing: "play.rectangle"
        case .live: "play.rectangle.fill"
        case .black: "moon.fill"
        case .frozen: "snowflake"
        case .wordsHidden: "eye.slash.fill"
        case .putAway: "rectangle.slash"
        case .noScreen: "play.rectangle"
        }
    }
}
