//
//  Theme.swift
//  TopPresenter
//
//  A theme: a whole look under a name. Every field is read with a default, so
//  the themes and packages of an older version keep opening.
//

import SwiftUI

extension PresentationManager {
    struct Theme: Identifiable, Codable, Equatable {
        var id = UUID()
        var name: String
        /// The presenter it was saved for, or "all".
        var formatRaw = "all"

        func suits(_ key: String) -> Bool { formatRaw == "all" || formatRaw == key }
        var payload: ThemePayload

        init(id: UUID = UUID(), name: String, formatRaw: String = "all", payload: ThemePayload) {
            self.id = id
            self.name = name
            self.formatRaw = formatRaw
            self.payload = payload
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            name = try c.decodeIfPresent(String.self, forKey: .name) ?? PresentationDefaults.themeName
            formatRaw = try c.decodeIfPresent(String.self, forKey: .formatRaw) ?? "all"
            payload = try c.decodeIfPresent(ThemePayload.self, forKey: .payload) ?? ThemePayload()
        }
    }

    /// Everything a look is made of: what the presenters have in common, and
    /// the layout of each. In JSON the common part has no level of its own.
    @dynamicMemberLookup
    struct ThemePayload: Codable, Equatable {
        var text = CommonText()
        var background = BackgroundConfig.common
        /// Clearing the output takes the content off and leaves the background.
        var backgroundStaysOnHide = true
        /// By presenter. One that is missing keeps the look it has when the
        /// theme is put on.
        var profiles: [String: LayoutProfile] = [:]

        subscript<T>(dynamicMember path: WritableKeyPath<CommonText, T>) -> T {
            get { text[keyPath: path] }
            set { text[keyPath: path] = newValue }
        }

        // MARK: One presenter of a theme

        /// The layout of a presenter with everything it needs to look so among
        /// presenters that wear other themes: its text and its background.
        func standalone(_ key: String) -> LayoutProfile? {
            guard var layout = profiles[key] else { return nil }
            if layout.text == nil { layout.text = text }
            if !layout.background.enabled {
                layout.background = background
                layout.background.enabled = true
            }
            return layout
        }

        /// A theme of one presenter: what that one wears is what the theme says.
        init(_ layout: LayoutProfile, of key: String, backgroundStaysOnHide: Bool) {
            if let own = layout.text { text = own }
            if layout.background.enabled {
                background = layout.background
                background.enabled = false
            }
            self.backgroundStaysOnHide = backgroundStaysOnHide
            take(layout, for: key)
        }

        /// Takes in a layout, and leaves out of it what the theme says anyway.
        mutating func take(_ layout: LayoutProfile, for key: String) {
            var layout = layout
            if layout.text == text { layout.text = nil }
            var own = layout.background
            own.enabled = background.enabled
            if own == background { layout.background = BackgroundConfig() }
            profiles[key] = layout
        }

        // MARK: Reading and writing

        init() {}

        private enum CodingKeys: String, CodingKey {
            case backgroundEnabled, backgroundStaysOnHide, backgroundColorHex, backgroundEndColorHex, backgroundOpacity
            case useBackgroundImage, backgroundImageBookmark, backgroundImageName, backgroundMediaTypeRaw, profiles
        }

        /// The one layout all presenters shared in the first version.
        private enum FlatKeys: String, CodingKey {
            case frames, visibility, styles, sources, sourceFormats, staticTexts
            case customTextBoxes, mediaBoxes, boxOrder, contentBackgrounds, contentOptions
        }

        init(from decoder: Decoder) throws {
            text = try CommonText(from: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            background.showColor = try c.decodeIfPresent(Bool.self, forKey: .backgroundEnabled) ?? background.showColor
            background.colorHex = try c.decodeIfPresent(String.self, forKey: .backgroundColorHex) ?? background.colorHex
            background.endColorHex = try c.decodeIfPresent(String.self, forKey: .backgroundEndColorHex) ?? ""
            background.opacity = try c.decodeIfPresent(Double.self, forKey: .backgroundOpacity) ?? background.opacity
            background.useImage = try c.decodeIfPresent(Bool.self, forKey: .useBackgroundImage) ?? false
            background.imageBookmark = try c.decodeIfPresent(Data.self, forKey: .backgroundImageBookmark)
            background.imageName = try c.decodeIfPresent(String.self, forKey: .backgroundImageName) ?? ""
            background.mediaTypeRaw = try c.decodeIfPresent(String.self, forKey: .backgroundMediaTypeRaw) ?? "image"
            backgroundStaysOnHide = try c.decodeIfPresent(Bool.self, forKey: .backgroundStaysOnHide) ?? true
            // A presenter this version does not know has nothing to show it.
            profiles = (try c.decodeIfPresent([String: LayoutProfile].self, forKey: .profiles) ?? [:])
                .filter { PresentationManager.profileKeys.contains($0.key) }
            if profiles.isEmpty { profiles = try Self.flatLayouts(decoder.container(keyedBy: FlatKeys.self)) }
        }

        private static func flatLayouts(_ c: KeyedDecodingContainer<FlatKeys>) throws -> [String: LayoutProfile] {
            var base = LayoutProfile()
            base.frames = try c.decodeIfPresent([String: TextBoxFrame].self, forKey: .frames) ?? [:]
            base.visibility = try c.decodeIfPresent([String: Bool].self, forKey: .visibility) ?? [:]
            base.styles = try c.decodeIfPresent([String: BoxTextStyle].self, forKey: .styles) ?? [:]
            base.sources = try c.decodeIfPresent([String: String].self, forKey: .sources) ?? [:]
            base.sourceFormats = try c.decodeIfPresent([String: String].self, forKey: .sourceFormats) ?? [:]
            base.staticTexts = try c.decodeIfPresent([String: String].self, forKey: .staticTexts) ?? [:]
            base.customTextBoxes = try c.decodeIfPresent([CustomTextBox].self, forKey: .customTextBoxes) ?? []
            base.mediaBoxes = try c.decodeIfPresent([MediaBox].self, forKey: .mediaBoxes) ?? []
            base.boxOrder = try c.decodeIfPresent([String].self, forKey: .boxOrder) ?? []
            let backgrounds = try c.decodeIfPresent([String: BackgroundConfig].self, forKey: .contentBackgrounds) ?? [:]
            let options = try c.decodeIfPresent([String: ContentOptions].self, forKey: .contentOptions) ?? [:]
            guard base != LayoutProfile() || !backgrounds.isEmpty || !options.isEmpty else { return [:] }
            return Dictionary(uniqueKeysWithValues: PresentationManager.profileKeys.map { key in
                var layout = base
                if layout.visibility.isEmpty { layout.visibility = LayoutProfile.defaultProfile(for: key).visibility }
                layout.background = backgrounds[key] ?? BackgroundConfig()
                layout.options = options[key] ?? ContentOptions()
                return (key, layout)
            })
        }

        func encode(to encoder: Encoder) throws {
            try text.encode(to: encoder)
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(background.showColor, forKey: .backgroundEnabled)
            try c.encode(background.colorHex, forKey: .backgroundColorHex)
            if !background.endColorHex.isEmpty { try c.encode(background.endColorHex, forKey: .backgroundEndColorHex) }
            try c.encode(background.opacity, forKey: .backgroundOpacity)
            try c.encode(background.useImage, forKey: .useBackgroundImage)
            try c.encodeIfPresent(background.imageBookmark, forKey: .backgroundImageBookmark)
            try c.encode(background.imageName, forKey: .backgroundImageName)
            try c.encode(background.mediaTypeRaw, forKey: .backgroundMediaTypeRaw)
            try c.encode(backgroundStaysOnHide, forKey: .backgroundStaysOnHide)
            try c.encode(profiles, forKey: .profiles)
        }
    }
}
