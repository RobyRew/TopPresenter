//
//  PresentationManager+Themes.swift
//  TopPresenter
//
//  The gallery, and wearing what is in it: one theme for every presenter, or
//  each its own.
//

import Foundation

extension PresentationManager {
    // MARK: - The look

    /// Everything a theme has, as it is now.
    var currentLook: ThemePayload {
        var look = ThemePayload()
        look.text = commonText
        look.background = background
        look.backgroundStaysOnHide = backgroundStaysOnHide
        look.profiles = profiles
        return look
    }

    /// Puts a whole look on. A presenter it does not have keeps its own; its
    /// layout used to be emptied, and nothing could be projected through it.
    func wear(_ look: ThemePayload) {
        withoutUndo {
            commonText = look.text
            background = look.background
            backgroundStaysOnHide = look.backgroundStaysOnHide
            profiles.merge(look.profiles.map { ($0, $1.fitted(for: $0)) }) { _, new in new }
        }
        allLayoutsChanged()
        lookChanged(.layouts)
        loadBackgroundMedia()
    }

    /// The look with a theme on, for `key` or for all. Putting it on and showing
    /// what it would be like both come from here. nil: it has nothing for that
    /// presenter.
    private func look(with theme: Theme, for key: String?) -> ThemePayload? {
        var look = currentLook
        if let key {
            guard let layout = theme.payload.standalone(key) else { return nil }
            look.profiles[key] = layout
        } else {
            let current = look
            look = theme.payload
            if look.profiles.isEmpty {
                look.profiles = current.profiles
            } else {
                // One the theme has nothing for keeps its text and its
                // background too, which are common to a look: a theme for the
                // Bible alone changed the songs.
                for key in Self.profileKeys where look.profiles[key] == nil {
                    if let own = current.standalone(key) { look.take(own, for: key) }
                }
            }
        }
        look.profiles = look.profiles.reduce(into: [:]) { $0[$1.key] = $1.value.fitted(for: $1.key) }
        return look
    }

    // MARK: - Putting one on

    /// On all presenters, or with a theme for each on `key`; nil: the one that
    /// is edited. False when it has nothing for that one.
    @discardableResult
    func applyTheme(id: UUID, for key: String? = nil) -> Bool {
        if usesPerPresenterThemes { return applyTheme(id: id, toProfileOnly: resolvedKey(key)) }
        guard let theme = theme(id), let look = look(with: theme, for: nil) else { return false }
        endThemeHoverPreview()
        registerLayoutUndo()
        wear(look)
        activeThemeID = id
        return true
    }

    /// On one presenter. Its text settings and its background come with it:
    /// they are common to a whole theme, and stayed behind.
    @discardableResult
    func applyTheme(id: UUID, toProfileOnly key: String) -> Bool {
        let key = resolvedKey(key)
        guard let theme = theme(id), let look = look(with: theme, for: key) else { return false }
        endThemeHoverPreview()
        registerLayoutUndo()
        wear(look)
        themeAssignments[key] = id
        return true
    }

    /// Off its own theme: like the others, with the look of the one they wear.
    func wearCommonTheme(for key: String? = nil) {
        let key = resolvedKey(key)
        registerLayoutUndo()
        var look = currentLook
        look.profiles[key] = commonLayout(for: key)
        wear(look)
        clearThemeAssignment(for: key)
    }

    /// What a presenter would look like without a theme of its own.
    private func commonLayout(for key: String) -> LayoutProfile {
        // As that theme has it, with the text it may have for this one alone.
        if let layout = activeThemeID.flatMap(theme)?.payload.profiles[key] { return layout }
        var layout = profiles[key] ?? .defaultProfile(for: key)
        layout.text = nil
        layout.background = BackgroundConfig()
        return layout
    }

    /// It has a theme of its own, or text settings that the common theme does
    /// not have for it.
    func hasOwnLook(_ key: String) -> Bool {
        if usesPerPresenterThemes, themeAssignments[key] != nil { return true }
        guard let text = readChrome(in: key, \.text) else { return false }
        return text != activeThemeID.flatMap(theme)?.payload.profiles[key]?.text
    }

    /// A theme for each presenter, or one for all. The looks go with it: only
    /// the switch used to change, and the output went on wearing the themes that
    /// the gallery said nobody wore. Which presenter had which is kept.
    func setUsesPerPresenterThemes(_ isOn: Bool) {
        guard isOn != usesPerPresenterThemes else { return }
        registerLayoutUndo()
        var look = currentLook
        for (key, id) in themeAssignments {
            if !isOn { look.profiles[key] = commonLayout(for: key) } else if let own = theme(id)?.payload.standalone(key) { look.profiles[key] = own }
        }
        // Text of its own without a theme it came from: what the common theme
        // says of it, with nothing left that would keep it apart from the others.
        if !isOn, let common = activeThemeID.flatMap(theme)?.payload {
            for (key, layout) in common.profiles where themeAssignments[key] == nil { look.profiles[key]?.text = layout.text }
        }
        usesPerPresenterThemes = isOn
        wear(look)
    }

    // MARK: - Which one is on

    func theme(_ id: UUID) -> Theme? { themes.first { $0.id == id } ?? Self.builtInLooks.first { $0.id == id } }

    /// A presenter without a theme of its own wears the common one.
    func resolvedThemeID(for key: String? = nil) -> UUID? {
        guard usesPerPresenterThemes else { return activeThemeID }
        return themeAssignments[resolvedKey(key)] ?? activeThemeID
    }

    /// Of the presenter that is edited.
    var currentTheme: Theme? { resolvedThemeID().flatMap(theme) }

    func clearThemeAssignment(for key: String? = nil) { themeAssignments[resolvedKey(key)] = nil }

    /// With one theme for all, which presenter had which is only remembered.
    func presentersUsing(themeID: UUID) -> [String] {
        usesPerPresenterThemes ? themeAssignments.filter { $0.value == themeID }.keys.sorted() : []
    }

    // MARK: - Resting on a card
    //
    // The operator sees the theme, on the preview and in the editor. Nothing of
    // the current look is touched and the output knows nothing of it: it used to
    // be put on for as long as the pointer rested, which a save or a quit in that
    // moment made final.

    var isHoverPreviewingTheme: Bool { themePreview != nil }

    func beginThemeHoverPreview(id: UUID, for key: String? = nil) {
        guard let theme = theme(id), let look = look(with: theme, for: usesPerPresenterThemes ? resolvedKey(key) : nil) else { return }
        themePreview = held(look)
    }

    /// The pointer is on its card: its photo is read while it comes to rest.
    func prepareTheme(id: UUID, for key: String? = nil) {
        guard let payload = theme(id)?.payload else { return }
        for config in [payload.background, payload.profiles[resolvedKey(key)]?.background].compactMap(\.self) where config.useImage {
            if let file = config.imageBookmark.flatMap(Self.resolveBookmark), Self.mediaType(forExtension: file.pathExtension) == "image" { Photos.prepare(file) }
        }
    }

    func endThemeHoverPreview() {
        if themePreview != nil { themePreview = nil }
    }

    /// A look with what is needed to draw it. Files that are open are not
    /// opened again.
    func held(_ look: ThemePayload) -> HeldLook {
        var media: [String: BackgroundMedia] = [:]
        for slot in [Self.commonBackground] + Self.profileKeys {
            let config = slot == Self.commonBackground ? look.background : (look.profiles[slot]?.background ?? BackgroundConfig())
            // Of the slide before, too: slides of a presentation share theirs,
            // and read anew it faded into itself.
            let open = Array(media.values) + Array(backgroundMedia.values) + Array(shownLook?.media.values ?? [:].values)
            media[slot] = open.first { $0.bookmark == config.imageBookmark } ?? BackgroundMedia.open(config)?.media
        }
        return HeldLook(payload: look, media: media, chords: chordSettings, showsInterlinear: showsInterlinear)
    }

    // MARK: - Saving

    @discardableResult
    func saveCurrentAsTheme(named name: String, formatRaw: String = "all") -> Theme {
        let theme = Theme(name: name, formatRaw: formatRaw, payload: currentLook)
        themes.append(theme)
        activeThemeID = theme.id
        return theme
    }

    /// Only what one presenter wears: the four may be wearing four themes.
    @discardableResult
    func saveCurrentAsTheme(named name: String, onlyProfile key: String) -> Theme {
        let key = resolvedKey(key)
        let layout = currentLook.standalone(key) ?? .defaultProfile(for: key)
        let theme = Theme(name: name, formatRaw: key, payload: ThemePayload(layout, of: key, backgroundStaysOnHide: backgroundStaysOnHide))
        themes.append(theme)
        if usesPerPresenterThemes {
            // It wears it now, with text and background of its own: it went on
            // changing with those of the others.
            var look = currentLook
            look.profiles[key] = layout
            wear(look)
            themeAssignments[key] = theme.id
        } else {
            activeThemeID = theme.id
        }
        return theme
    }

    /// The current look in place of what the theme had. With a theme for each,
    /// only of `key`; nil: the presenter that is edited.
    func updateTheme(id: UUID, for key: String? = nil) {
        guard let place = themes.firstIndex(where: { $0.id == id }) else { return }
        guard usesPerPresenterThemes else {
            themes[place].payload = currentLook
            return
        }
        let key = resolvedKey(key)
        guard let layout = currentLook.standalone(key) else { return }
        if Array(themes[place].payload.profiles.keys) == [key] {
            themes[place].payload = ThemePayload(layout, of: key, backgroundStaysOnHide: backgroundStaysOnHide)
        } else {
            themes[place].payload.take(layout, for: key)
        }
    }

    func renameTheme(id: UUID, to name: String) {
        guard let place = themes.firstIndex(where: { $0.id == id }) else { return }
        themes[place].name = name
    }

    /// The presenter it is meant for, or "all".
    func setFormat(_ format: String, ofTheme id: UUID) {
        guard let place = themes.firstIndex(where: { $0.id == id }), themes[place].formatRaw != format else { return }
        themes[place].formatRaw = format
    }

    /// Not one that a presenter wears: that one would lose its look with nothing
    /// to say why. Who wears it; empty when it was deleted.
    @discardableResult
    func deleteTheme(id: UUID) -> [String] {
        let wearers = presentersUsing(themeID: id)
        guard wearers.isEmpty else { return wearers }
        themes.removeAll { $0.id == id }
        if activeThemeID == id { activeThemeID = nil }
        let left = themeAssignments.filter { $0.value != id }
        if left != themeAssignments { themeAssignments = left }
        removeUnusedMedia(ofTheme: id)
        return []
    }

    // MARK: - Combining

    /// One theme out of several: the Bible from this one, the songs from that.
    /// `picks`: a theme for each presenter; one left out has its current look.
    /// It copies them, and is a theme like any other.
    ///
    /// The text settings and the background are common to a theme. They are those
    /// of `base`, or of the first presenter's; the others bring their own along.
    @discardableResult
    func combineThemes(picks: [String: UUID], base: UUID? = nil, name: String? = nil) -> Theme? {
        let chosen = Self.profileKeys.compactMap { key in picks[key].flatMap(theme).map { (key, $0) } }
        guard let first = chosen.first?.1 else { return nil }
        let base = base.flatMap(theme) ?? first
        var payload = base.payload, names: [String] = []
        let current = currentLook
        for key in Self.profileKeys {
            let source = chosen.first { $0.0 == key }?.1
            if let source, !names.contains(source.name) { names.append(source.name) }
            if let layout = source?.payload.standalone(key) ?? current.standalone(key) { payload.take(layout, for: key) }
        }
        let combined = Theme(name: uniqueThemeName(name ?? Self.combinedThemeName(from: names)), payload: payload)
        themes.append(combined)
        return combined
    }

    /// "Galaxie + Default"; of one theme alone it is a copy.
    static func combinedThemeName(from sources: [String]) -> String {
        switch sources.count {
        case 0: String(localized: "Temă combinată", comment: "Default name for a combined theme")
        case 1: sources[0] + " " + String(localized: "(copie)", comment: "Combined theme name — single source")
        default: sources.joined(separator: " + ")
        }
    }

    /// Two cards with one name could not be told apart.
    func uniqueThemeName(_ wanted: String) -> String {
        let taken = Set(looks.map(\.name))
        guard taken.contains(wanted) else { return wanted }
        return (2...).lazy.map { "\(wanted) \($0)" }.first { !taken.contains($0) } ?? wanted
    }

    // MARK: - Keeping them

    /// While many are imported: every change writes the whole gallery. Always
    /// with `defer { flushThemes() }` behind it, or they are gone at the next
    /// start.
    func suspendThemePersistence() { isImportingThemes = true }

    func flushThemes() {
        guard isImportingThemes else { return }
        isImportingThemes = false
        storeThemes()
    }

    func storeThemes() {
        guard !isImportingThemes, let data = try? JSONEncoder().encode(themes) else { return }
        defaults.set(data, forKey: "pm_themes")
    }

    /// The gallery as it was stored. What cannot be read is kept under another
    /// name: the next theme that was saved wrote over all of it.
    static func storedThemes(in defaults: UserDefaults) -> [Theme] {
        guard let data = defaults.data(forKey: "pm_themes") else { return [] }
        if let themes = try? JSONDecoder().decode([Theme].self, from: data) { return themes }
        defaults.set(data, forKey: "pm_themesUnreadable")
        return []
    }
}
