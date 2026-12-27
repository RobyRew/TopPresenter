//
//  ScreenSetup.swift
//  TopPresenter
//
//  The screen people look at: which display it is, how its window lies there,
//  and what happens when the display goes.
//

import SwiftUI

struct ScreenSetup: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        @Bindable var pm = pm
        @Bindable var displays = pm.displays
        let display = pm.displays.target
        VStack(alignment: .leading, spacing: 0) {
            Text(String(localized: "Room", comment: "The main screen, that people look at")).font(.system(size: 17, weight: .bold))
            Text(pm.position == .window ? pm.position.name : pm.displays.hasNone ? String(localized: "There is only this display. Connect a projector or a second screen, or choose this one to have the slides cover it.", comment: "Screen setup")
                 : "\(Int(display.resolution.width)) × \(Int(display.resolution.height)) · \(display.aspectRatioLabel) · \(display.pixelsPerInch) PPI")
                .font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
            SettingRow(title: String(localized: "Display", comment: "Screen setup — which display it is")) {
                Picker(String(localized: "Display", comment: "Screen setup — which display it is"), selection: $pm.chosenDisplay) { DisplayChoices() }.fixedSize()
            }
            SettingRow(title: String(localized: "Position", comment: "Where the slides lie: over other windows, behind them, in a window")) {
                Picker(String(localized: "Position", comment: "Where the slides lie: over other windows, behind them, in a window"), selection: $pm.position) { PositionChoices() }
                    .fixedSize()
            }
            Text(pm.position.note).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
            SettingRow(title: String(localized: "When it is unplugged", comment: "Screen setup")) {
                Picker(String(localized: "When it is unplugged", comment: "Screen setup"), selection: $displays.onChange) {
                    Text(String(localized: "Întreabă", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.ask)
                    Text(String(localized: "Mută pe alt ecran", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.moveToAvailable)
                    Text(String(localized: "Ecran negru", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.goBlack)
                    Text(String(localized: "Nu face nimic", comment: "Disconnect option")).tag(OutputDisplays.ChangeAction.doNothing)
                }
                .fixedSize()
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}

/// Where the slides lie, in every menu that asks.
struct PositionChoices: View {
    var body: some View {
        ForEach(OutputWindow.Level.allCases, id: \.self) { Label($0.name, systemImage: $0.systemImage).tag($0) }
    }
}

extension OutputWindow.Level {
    var name: String {
        switch self {
        case .alwaysOnTop: String(localized: "On top of everything", comment: "Position of the slides on their display")
        case .floating: String(localized: "Just under PowerPoint", comment: "Position of the slides on their display")
        case .normal: String(localized: "Among other windows", comment: "Position of the slides on their display")
        case .behindDesktop: String(localized: "Behind all windows", comment: "Position of the slides on their display")
        case .window: String(localized: "In a window", comment: "Position of the slides: in a window that can be moved")
        }
    }

    var note: String {
        switch self {
        case .alwaysOnTop: String(localized: "Nothing covers the slides, whatever is opened on that display.", comment: "Note under a position of the slides")
        case .floating: String(localized: "Over other windows. While PowerPoint, Keynote or Impress shows slides on the whole display, those are in front.", comment: "Note under a position of the slides")
        case .normal: String(localized: "A window that is clicked on that display comes in front of the slides.", comment: "Note under a position of the slides")
        case .behindDesktop: String(localized: "In place of the desktop picture: every window is in front of the slides.", comment: "Note under a position of the slides")
        case .window: String(localized: "No display is covered. The window can be moved, made larger, and shared in a video call.", comment: "Note under a position of the slides")
        }
    }

    var systemImage: String {
        switch self {
        case .alwaysOnTop: "square.3.layers.3d.top.filled"
        case .floating: "square.3.layers.3d.middle.filled"
        case .normal: "square.3.layers.3d"
        case .behindDesktop: "square.3.layers.3d.bottom.filled"
        case .window: "macwindow"
        }
    }
}

/// The displays the output can go to.
struct DisplayChoices: View {
    @Environment(PresentationManager.self) private var pm

    var body: some View {
        Text(String(localized: "Auto", comment: "Picker option")).tag(nil as OutputDisplay.ID?)
        ForEach(pm.displays.all) { Text($0.name).tag($0.id as OutputDisplay.ID?) }
        // It is taken again once it is back.
        if let chosen = pm.chosenDisplay, !pm.displays.all.contains(where: { $0.id == chosen }) {
            Text(String(localized: "Ecranul ales (deconectat)", comment: "Picker option — the chosen display is not connected")).tag(chosen as OutputDisplay.ID?)
        }
    }
}
