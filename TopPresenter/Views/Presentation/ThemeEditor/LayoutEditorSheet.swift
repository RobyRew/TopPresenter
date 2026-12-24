//
//  LayoutEditorSheet.swift
//  TopPresenter
//
//  The theme editor: the screen on the left, what can be changed on the right.
//

import SwiftUI

struct LayoutEditorSheet: View {
    @Environment(PresentationManager.self) private var pm
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var selection: BoxIdentity? = .section(.verseContent)
    @State private var tab = Tab.box
    @State private var demo = TransitionDemo()
    @State private var importsThemes = false

    private enum Tab: CaseIterable, Identifiable {
        case box, text, background, transitions
        var id: Self { self }

        var title: String {
            switch self {
            case .box: String(localized: "Casetă", comment: "Editor tab")
            case .text: String(localized: "Text", comment: "Editor tab")
            case .background: String(localized: "Fundal", comment: "Editor tab")
            case .transitions: String(localized: "Tranziții", comment: "Editor tab")
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                EditorCanvas(selection: $selection, demo: demo)
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                inspector.frame(width: 330)
            }
        }
        .frame(minWidth: 1040, idealWidth: 1240, minHeight: 660, idealHeight: 760)
        .onAppear {
            // Opens on the presenter it was called from.
            if let key = appState.selectedSidebarItem.layoutProfileKey { pm.activeProfileKey = key }
        }
        // Every presenter has boxes of its own.
        .onChange(of: pm.activeProfileKey) { selection = pm.orderedBoxTokens().last.flatMap(boxIdentity(fromToken:)) }
        .onChange(of: selection) { _, new in if new != nil { tab = .box } }
        .sheet(isPresented: $importsThemes) { UniversalImportSheet(preselectedKinds: [.theme]) }
    }

    // MARK: Header

    private var header: some View {
        @Bindable var pm = pm
        let screen = pm.displays.target
        return HStack(spacing: 12) {
            Text(String(localized: "Editor de Teme", comment: "Theme editor title")).font(.headline)
            Picker(String(localized: "Prezentator", comment: "Theme editor — which layout is edited"), selection: $pm.activeProfileKey) {
                ForEach(PresentationManager.profileKeys, id: \.self) { Text(PresentationManager.contentKeyLabel($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(String(localized: "Fiecare prezentator are casetele, fundalul și tranzițiile lui", comment: "Tooltip"))
            ThemeMenuControl { importsThemes = true }
            Menu(String(localized: "Mai multe", comment: "Menu button"), systemImage: "ellipsis.circle") {
                Menu(String(localized: "Copiază aspectul de la", comment: "Theme editor menu — followed by a presenter")) {
                    ForEach(PresentationManager.profileKeys.filter { $0 != pm.activeProfileKey }, id: \.self) { source in
                        Button(PresentationManager.contentKeyLabel(source)) { pm.copyProfile(from: source, to: pm.activeProfileKey) }
                    }
                }
                Button(String(localized: "Readu casetele de bază la locurile lor", comment: "Theme editor menu — reset box positions")) { pm.resetAllBoxFrames() }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            Spacer()
            Text(verbatim: "\(Int(screen.resolution.width)) × \(Int(screen.resolution.height))  ·  \(screen.aspectRatioLabel)")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                .help(String(localized: "Ecranul pe care se proiectează; aspectul se potrivește singur pe altul", comment: "Tooltip"))
            Button(String(localized: "Gata", comment: "Done button")) { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .help(String(localized: "Modificările se salvează pe măsură ce le faci", comment: "Tooltip"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: Inspector

    private var inspector: some View {
        VStack(spacing: 0) {
            BoxList(selection: $selection)
            Divider()
            Picker(String(localized: "Ce modifici", comment: "Theme editor — inspector tabs"), selection: $tab) {
                ForEach(Tab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)
            .padding(.top, 10)
            // Only the chosen tab exists: four of them, kept in step, took
            // almost five times as long to open.
            Form {
                switch tab {
                case .box:
                    if let selection {
                        BoxInspectorTab(identity: selection, play: play)
                    } else {
                        InspectorHint(String(localized: "Selectează o casetă din listă sau de pe canvas.", comment: "Inspector hint"))
                    }
                case .text: TextInspectorTab()
                case .background: BackgroundInspectorTab()
                case .transitions: TransitionsInspectorTab(play: play)
                }
            }
            .formStyle(.grouped)
            .controlSize(.small)
        }
    }

    /// The effect is set first and played in the next turn: what leaves the
    /// canvas would still leave it with the one before.
    private func play(_ raw: String) {
        demo.raw = raw
        Task {
            withAnimation(.easeInOut(duration: max(pm.look().duration(of: .appear), 0.25))) { demo.run += 1 }
        }
    }
}
