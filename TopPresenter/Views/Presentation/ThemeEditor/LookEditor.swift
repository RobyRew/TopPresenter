//
//  LookEditor.swift
//  TopPresenter
//
//  How slides look: what lies on them, their letters, the background and how
//  they come and go. A window of its own, so that the service goes on behind
//  it: people see a change with the next slide.
//

import SwiftUI

extension EnvironmentValues {
    /// The look of one slide is edited, and not that of all of them.
    @Entry var editsOneSlide = false
}

struct LookEditor: View {
    /// The one slide whose look is edited; nil: the look of the app.
    struct OneSlide {
        var title: String
        /// What the canvas shows.
        var values: PresentationManager.SlideValues
    }
    var slide: OneSlide?

    @Environment(PresentationManager.self) private var pm
    @Environment(\.dismiss) private var dismiss

    @State private var selection: BoxIdentity?
    @State private var part = Part.box
    @State private var demo = TransitionDemo()
    @State private var importsThemes = false
    @State private var dialog: ThemeDialog?

    /// What is chosen at the left; the inspector shows that. It had tabs of its
    /// own, two of them called "Text", and "Background" on both sides.
    private enum Part { case box, background, text, transitions }

    var body: some View {
        HStack(spacing: 0) {
            parts.frame(width: 232)
            line
            VStack(spacing: 0) {
                EditorCanvas(selection: $selection, demo: demo, own: slide?.values)
                    .shadow(color: .black.opacity(0.3), radius: 14, y: 4)
                    .padding(36)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
                    .onTapGesture { part = .background; selection = nil }
                if slide == nil {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                    looks
                }
            }
            .background(Palette.stage)
            line
            inspector.frame(width: 320)
        }
        .frame(minWidth: 1040, minHeight: 660)
        .environment(\.editsOneSlide, slide != nil)
        .navigationTitle(name)
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        // Every presenter has boxes of its own.
        .onChange(of: pm.activeProfileKey, initial: true) { selection = first }
        // Undone, or not in the look that was put on. The inspector went on
        // with fields that changed nothing.
        .onChange(of: pm.orderedBoxTokens()) { _, boxes in if let selection, !boxes.contains(boxToken(for: selection)) { self.selection = nil } }
        .onChange(of: selection) { _, new in if new != nil { part = .box } else if part == .box { part = .background } }
        .sheet(isPresented: $importsThemes) { UniversalImportSheet(preselectedKinds: [.theme]) }
        .themeDialogs($dialog, for: pm.activeProfileKey)
    }

    /// The one in front that is seen; the words of a picture are hidden, and
    /// the editor opened on those.
    private var first: BoxIdentity? {
        let boxes = pm.orderedBoxTokens().reversed().compactMap(boxIdentity(fromToken:))
        // On a slide made from a file pictures often lie over the words.
        let words = BoxIdentity.section(.verseContent)
        if slide != nil, boxes.contains(words), pm.isBoxVisible(words) { return words }
        return boxes.first { pm.isBoxVisible($0) } ?? boxes.first
    }

    private var line: some View { Rectangle().fill(Palette.hairline).frame(width: 1) }
    private var worn: PresentationManager.Theme? { pm.looks.first { $0.id == pm.resolvedThemeID(for: pm.activeProfileKey) } }
    private var name: String { slide?.title ?? worn?.name ?? String(localized: "Look", comment: "Heading — how slides look, for all of them") }

    private var subtitle: String {
        let screen = pm.displays.picture
        return ["\(Int(screen.resolution.width)) × \(Int(screen.resolution.height))", screen.aspectRatioLabel, String(localized: "Modificările se salvează pe măsură ce le faci", comment: "Tooltip")].joined(separator: " · ")
    }

    // MARK: - The toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(String(localized: "Anulează ultima modificare", comment: "Tooltip"), systemImage: "arrow.uturn.backward") { pm.undoLayout() }
                .disabled(!pm.canUndoLayout).keyboardShortcut("z", modifiers: .command)
                .help(String(localized: "Anulează ultima modificare", comment: "Tooltip"))
            Button(String(localized: "Refă modificarea anulată", comment: "Tooltip"), systemImage: "arrow.uturn.forward") { pm.redoLayout() }
                .disabled(!pm.canRedoLayout).keyboardShortcut("z", modifiers: [.command, .shift])
                .help(String(localized: "Refă modificarea anulată", comment: "Tooltip"))
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if slide == nil { more }
            Button(String(localized: "Gata", comment: "Done button")) { dismiss() }.buttonStyle(.tile)
        }
    }

    private var more: some View {
            Menu(String(localized: "Mai multe", comment: "Menu button"), systemImage: "ellipsis") {
                Button(String(localized: "Salvează ca temă nouă…", comment: "Themes menu"), systemImage: "plus") { dialog = .save }
                if let worn { Section(worn.name) { ThemeActionsMenu(theme: worn, key: pm.activeProfileKey, dialog: $dialog) } }
                Section {
                    Menu(String(localized: "Copiază aspectul de la", comment: "Theme editor menu — followed by a presenter")) {
                        ForEach(PresentationManager.profileKeys.filter { $0 != pm.activeProfileKey }, id: \.self) { source in
                            Button(PresentationManager.contentKeyLabel(source)) { pm.copyProfile(from: source, to: pm.activeProfileKey) }
                        }
                    }
                    Button(String(localized: "Readu casetele de bază la locurile lor", comment: "Theme editor menu — reset box positions"), systemImage: "arrow.counterclockwise") { pm.resetAllBoxFrames() }
                }
                Section { ThemeLibraryMenu(key: pm.activeProfileKey, dialog: $dialog) { importsThemes = true } }
            }
            .menuIndicator(.hidden).tint(.primary)
    }

    // MARK: - What lies on the slide

    private var parts: some View {
        @Bindable var pm = pm
        return VStack(alignment: .leading, spacing: 0) {
            if slide == nil { Menu {
                Picker(String(localized: "Prezentator", comment: "Theme editor — which layout is edited"), selection: $pm.activeProfileKey) {
                    ForEach(PresentationManager.profileKeys, id: \.self) { Text(PresentationManager.contentKeyLabel($0)).tag($0) }
                }
                .pickerStyle(.inline).labelsHidden()
            } label: {
                HStack {
                    Text(PresentationManager.contentKeyLabel(pm.activeProfileKey))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.secondary)
                }
            }
            .menuStyle(.button).buttonStyle(TileButtonStyle(height: 32)).menuIndicator(.hidden)
            .accessibilityLabel(String(localized: "Prezentator", comment: "Theme editor — which layout is edited"))
            .help(String(localized: "Fiecare prezentator are casetele, fundalul și tranzițiile lui", comment: "Tooltip"))
            .padding(12) }
            BoxList(selection: $selection, isShown: part == .box) { row(.background) }
            Rectangle().fill(Palette.hairline).frame(height: 1)
            PanelHeading(String(localized: "For the whole look", comment: "Heading — settings of a look that are not of one box")).padding(.top, 6)
            // It comes and goes like the slides around it.
            VStack(spacing: 1) { row(.text); if slide == nil { row(.transitions) } }.padding(.horizontal, 10).padding(.bottom, 12)
        }
        .background(Palette.panel)
    }

    private func row(_ part: Part) -> some View {
        LayerRow(title: title(of: part), systemImage: symbol(of: part), isOpen: self.part == part) { self.part = part; selection = nil } end: { EmptyView() }
    }

    private func title(of part: Part) -> String {
        switch part {
        case .box: selection.map { boxLabel(for: $0, pm: pm) } ?? ""
        case .background: String(localized: "Fundal", comment: "Editor tab")
        case .text: String(localized: "Toate textele", comment: "Inspector group")
        case .transitions: String(localized: "Tranziții", comment: "Editor tab")
        }
    }

    private func symbol(of part: Part) -> String {
        switch part {
        case .box: selection.map { boxIcon(for: $0, pm: pm) } ?? "textbox"
        case .background: "photo"
        case .text: "textformat"
        case .transitions: "square.stack.3d.forward.dottedline"
        }
    }

    // MARK: - The looks there are

    private var looks: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(pm.looks) { theme in
                    LookCard(theme: theme, key: pm.activeProfileKey, isWorn: theme.id == worn?.id, dialog: $dialog).frame(width: 104)
                }
                Button { dialog = .save } label: {
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: Corner.small, style: .continuous).fill(Palette.raised)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .overlay { Image(systemName: "plus").font(.system(size: 15, weight: .medium)) }
                        Text(String(localized: "Save as new", comment: "Button — the look under a name of its own")).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).frame(width: 104)
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .background(Palette.panel)
    }

    // MARK: - The inspector

    private var inspector: some View {
        VStack(spacing: 0) {
            Label(title(of: part), systemImage: symbol(of: part)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 20).padding(.top, 6)
            // Only what is chosen exists: all of it, kept in step, took almost
            // five times as long to open.
            Form {
                switch part {
                case .box: if let selection { BoxInspectorTab(identity: selection, play: play) }
                case .text: TextInspectorTab()
                case .background: BackgroundInspectorTab()
                case .transitions: TransitionsInspectorTab(play: play)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .background(Palette.panel)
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
