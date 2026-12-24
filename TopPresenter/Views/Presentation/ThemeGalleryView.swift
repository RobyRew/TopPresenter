//
//  ThemeGalleryView.swift
//  TopPresenter
//
//  The saved themes as cards, at the foot of a presenter's panel.
//

import SwiftUI

struct ThemeGalleryView: View {
    @Environment(PresentationManager.self) private var pm
    @State private var dialog: ThemeDialog?

    var body: some View {
        @Bindable var pm = pm
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(String(localized: "Teme", comment: "Theme gallery title")).font(.subheadline.weight(.semibold))
                if pm.usesPerPresenterThemes {
                    // A session shows what belongs to all of them: whose theme
                    // it is cannot be told from the module that is open.
                    Picker(String(localized: "Prezentator", comment: "Theme editor — which layout is edited"), selection: $pm.activeProfileKey) {
                        ForEach(PresentationManager.profileKeys, id: \.self) { Text(PresentationManager.contentKeyLabel($0)).tag($0) }
                    }
                    .labelsHidden().controlSize(.small).fixedSize()
                }
                Spacer()
                Button(String(localized: "Salvează aspectul curent ca temă nouă", comment: "Tooltip"), systemImage: "plus") { dialog = .save }
                    .help(String(localized: "Salvează aspectul curent ca temă nouă", comment: "Tooltip"))
                Menu(String(localized: "Mai multe", comment: "Menu button"), systemImage: "ellipsis.circle") {
                    ThemeLibraryMenu(dialog: $dialog) {
                        NotificationCenter.default.post(name: .importFiles, object: nil, userInfo: ["kinds": [ImportKind.theme.rawValue]])
                    }
                }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .fixedSize()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            if pm.themes.isEmpty {
                Text(String(localized: "Nicio temă salvată", comment: "Themes menu"))
                    .font(.callout).foregroundStyle(.secondary).padding(.horizontal, 12)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(pm.themes) { ThemeCard(theme: $0, key: pm.activeProfileKey, isWorn: $0.id == pm.resolvedThemeID(), dialog: $dialog) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.never)
                .frame(height: 92)
            }
        }
        .themeDialogs($dialog)
    }
}

/// The background of a theme, with the boxes of one presenter drawn over it.
private struct ThemeCard: View {
    @Environment(PresentationManager.self) private var pm
    let theme: PresentationManager.Theme
    let key: String
    let isWorn: Bool
    @Binding var dialog: ThemeDialog?

    @State private var picture: NSImage?
    @State private var resting: Task<Void, Never>?

    private static let size = CGSize(width: 112, height: 63)

    var body: some View {
        let look = theme.payload.profiles[key]
        Button { resting?.cancel(); pm.wear(theme) } label: {
            VStack(spacing: 4) {
                ZStack {
                    background
                    ThemeSketch(profile: look ?? .defaultProfile(for: key), key: key, textColor: (look?.text ?? theme.payload.text).textColor)
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .clipShape(RoundedRectangle(cornerRadius: Corner.small))
                .overlay {
                    RoundedRectangle(cornerRadius: Corner.small)
                        .strokeBorder(isWorn ? AnyShapeStyle(appAccent) : AnyShapeStyle(.separator), lineWidth: isWorn ? 2.5 : 1)
                }
                Text(theme.name).font(.caption).lineLimit(1).foregroundStyle(isWorn ? .primary : .secondary)
            }
            .frame(width: Self.size.width)
            .opacity(look == nil ? 0.45 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(look == nil ? String(localized: "Nu are niciun aspect pentru \(PresentationManager.contentKeyLabel(key)).", comment: "Notice — presenter name") : theme.name)
        .accessibilityAddTraits(isWorn ? .isSelected : [])
        .contextMenu { ThemeActionsMenu(theme: theme, dialog: $dialog) }
        // The panel tries on the theme the pointer rests on. The output does not.
        .onHover { isPointed in
            resting?.cancel()
            guard isPointed else { return pm.endThemeHoverPreview() }
            resting = Task {
                try? await Task.sleep(for: .milliseconds(350))
                if !Task.isCancelled { pm.beginThemeHoverPreview(id: theme.id) }
            }
        }
        .onDisappear { resting?.cancel(); pm.endThemeHoverPreview() }
        .motion(Motion.quick, value: isWorn)
        .task(id: shown.useImage ? shown.imageBookmark : nil) {
            picture = await MediaThumbnailer.thumbnail(forBookmark: shown.useImage ? shown.imageBookmark : nil, mediaType: shown.mediaTypeRaw)
        }
    }

    /// The presenter's own background when it has one, as on the projector.
    private var shown: PresentationManager.BackgroundConfig {
        if let own = theme.payload.profiles[key]?.background, own.enabled { own } else { theme.payload.background }
    }

    @ViewBuilder private var background: some View {
        Color.black
        if shown.showColor { Color(hex: shown.colorHex) ?? .black }
        if let picture {
            Image(nsImage: picture).resizable().scaledToFill().opacity(shown.opacity)
                .frame(width: Self.size.width, height: Self.size.height).clipped()
        }
        if shown.useImage, shown.mediaTypeRaw != "image" {
            Image(systemName: shown.mediaTypeRaw == "video" ? "play.fill" : "photo.stack")
                .font(.caption2).foregroundStyle(.white).shadow(radius: 2).padding(4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        }
    }
}

/// Where the boxes are: letters for the words, a bar for each of the others.
private struct ThemeSketch: View {
    let profile: PresentationManager.LayoutProfile
    let key: String
    let textColor: Color

    var body: some View {
        Canvas { context, size in
            for section in PresentationManager.relevantSections(for: key)
            where profile.visibility[section.rawValue] ?? true && !profile.removedSections.contains(section.rawValue) {
                guard let frame = profile.frames[section.rawValue] else { continue }
                let rect = frame.rect(in: size)
                let color = profile.styles[section.rawValue].flatMap { Color(hex: $0.colorHex) } ?? textColor
                if section == .verseContent {
                    context.draw(Text(verbatim: "Aa").font(.system(size: max(rect.height * 0.42, 9), weight: .semibold)).foregroundStyle(color),
                                 at: CGPoint(x: rect.midX, y: rect.midY))
                } else {
                    let height = max(rect.height * 0.35, 2)
                    context.fill(Path(roundedRect: CGRect(x: rect.midX - rect.width * 0.35, y: rect.midY - height / 2, width: rect.width * 0.7, height: height), cornerRadius: 1),
                                 with: .color(color.opacity(0.5)))
                }
            }
        }
    }
}
