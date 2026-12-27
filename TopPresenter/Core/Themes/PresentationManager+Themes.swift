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
    /// is edited. False when it has nothing for that one. With what was made of
    /// it since it was saved; the one that is on already goes back to that.
    @discardableResult
    func applyTheme(id: UUID, for key: String? = nil) -> Bool {
        if usesPerPresenterThemes { return applyTheme(id: id, toProfileOnly: resolvedKey(key)) }
        keepChanges()
        guard let theme = activeThemeID == id ? savedTheme(id) : theme(id), let look = look(with: theme, for: nil) else { return false }
        endThemeHoverPreview()
        registerLayoutUndo()
        if activeThemeID == id { changedLooks[id] = nil } else if activeThemeID == nil { keepUnnamed() } else {
            for key in theme.payload.profiles.keys.sorted() { keepUnnamed(of: key) }
        }
        wear(look)
        activeThemeID = id
        return true
    }

    /// On one presenter. Its text settings and its background come with it:
    /// they are common to a whole theme, and stayed behind.
    @discardableResult
    func applyTheme(id: UUID, toProfileOnly key: String) -> Bool {
        let key = resolvedKey(key), isOn = usesPerPresenterThemes && themeAssignments[key] == id
        keepChanges()
        guard let theme = isOn ? savedTheme(id) : theme(id), let look = look(with: theme, for: key) else { return false }
        endThemeHoverPreview()
        registerLayoutUndo()
        keepUnnamed(of: key)
        wear(look)
        themeAssignments[key] = id
        // Of this presenter alone: another may wear it as it was changed.
        if isOn { keepChanges() }
        return true
    }

    /// Off its own theme: like the others, with the look of the one they wear.
    func wearCommonTheme(for key: String? = nil) {
        let key = resolvedKey(key)
        keepChanges()
        registerLayoutUndo()
        var look = currentLook
        // Without a theme of its own it wears the common one already, with text
        // of its own in it: that is what goes.
        let isOther = usesPerPresenterThemes && themeAssignments[key] != nil
        look.profiles[key] = commonLayout(for: key, of: activeThemeID.flatMap(isOther ? theme : savedTheme))
        wear(look)
        clearThemeAssignment(for: key)
    }

    /// What a presenter would look like without a theme of its own.
    private func commonLayout(for key: String, of theme: Theme?) -> LayoutProfile {
        // As that theme has it, with the text it may have for this one alone.
        if let layout = theme?.payload.profiles[key] { return layout }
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
        return text != activeThemeID.flatMap(savedTheme)?.payload.profiles[key]?.text
    }

    /// A theme for each presenter, or one for all. The looks go with it: only
    /// the switch used to change, and the output went on wearing the themes that
    /// the gallery said nobody wore. Which presenter had which is kept.
    func setUsesPerPresenterThemes(_ isOn: Bool) {
        guard isOn != usesPerPresenterThemes else { return }
        keepChanges()
        registerLayoutUndo()
        var look = currentLook
        for (key, id) in themeAssignments {
            if !isOn { look.profiles[key] = commonLayout(for: key, of: activeThemeID.flatMap(theme)) } else if let own = theme(id)?.payload.standalone(key) { look.profiles[key] = own }
        }
        // Text of its own without a theme it came from goes: nothing is left that
        // would keep it apart from the others. Where the common theme has some for
        // it, that stays, with what was changed in it.
        if !isOn, let common = activeThemeID.flatMap(savedTheme)?.payload {
            for (key, layout) in common.profiles where themeAssignments[key] == nil && layout.text == nil { look.profiles[key]?.text = nil }
        }
        usesPerPresenterThemes = isOn
        wear(look)
    }

    /// At the first start of all.
    func wearFirstLook() {
        guard let look = savedTheme(Self.plainLookID).flatMap({ look(with: $0, for: nil) }) else { return }
        wear(look)
        activeThemeID = Self.plainLookID
    }

    // MARK: - Which one is on

    /// As it was saved, or as the app brings it.
    func savedTheme(_ id: UUID) -> Theme? { themes.first { $0.id == id } ?? Self.builtInLooks.first { $0.id == id } }

    /// With what was made of it since.
    func theme(_ id: UUID) -> Theme? { savedTheme(id).map(withChanges) }

    func withChanges(_ theme: Theme) -> Theme {
        guard let changed = changedLooks[theme.id] else { return theme }
        var theme = theme
        theme.payload = changed
        return theme
    }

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

    /// The names of what wears a look: the Room, or its presenters, single
    /// screens, and the scenes that put it on.
    func wearers(of look: UUID) -> [String] {
        let room = usesPerPresenterThemes ? Self.profileKeys.filter { resolvedThemeID(for: $0) == look }.map(Self.contentKeyLabel)
            : activeThemeID == look ? [String(localized: "Room", comment: "The main screen, that people look at")] : []
        return room + screens.all.filter { $0.looks.values.contains(look) }.map(\.name) + scenes.all.filter { $0.looks.values.contains(look) }.map(\.name)
    }

    // MARK: - What was made of a look
    //
    // The editor changes what is worn, and says that it saves as one goes. It did
    // for the slides, and with the next look that was put on all of it was gone,
    // for the app's looks and for one's own. It is kept beside the look now, by
    // which it is drawn and worn from then on, on every screen; the look as it
    // was saved stays, to go back to.

    /// Of every look that is on. Called when the look is stored, and before
    /// another one is put on.
    func keepChanges() {
        guard !isRestoringLook else { return }
        var changed = changedLooks
        let worn = Set((usesPerPresenterThemes ? Array(themeAssignments.values) : []) + [activeThemeID].compactMap(\.self))
        for id in worn {
            guard let saved = savedTheme(id) else { continue }
            let now = wornPayload(of: saved)
            changed[id] = now == saved.payload ? nil : now
        }
        if changed != changedLooks { changedLooks = changed }
    }

    /// The look `theme` with what its wearers look like now. What it has nothing
    /// for is not made a part of it.
    private func wornPayload(of theme: Theme) -> ThemePayload {
        var payload = changedLooks[theme.id] ?? theme.payload
        let current = currentLook, isCommon = activeThemeID == theme.id
        if isCommon {
            payload.text = current.text
            payload.background = current.background
            payload.backgroundStaysOnHide = current.backgroundStaysOnHide
        }
        for key in theme.payload.profiles.keys where resolvedThemeID(for: key) == theme.id {
            if isCommon, !(usesPerPresenterThemes && themeAssignments[key] != nil) {
                payload.profiles[key] = current.profiles[key]
            } else if let own = current.standalone(key) {
                payload.take(own, for: key)
            }
            // Put on, a layout is made whole, and taken in again it leaves out what
            // the theme says anyway. That is not a change.
            guard let saved = theme.payload.profiles[key] else { continue }
            var again = theme.payload
            if let own = again.standalone(key) { again.take(own.fitted(for: key), for: key) }
            if payload.profiles[key] == saved.fitted(for: key) || payload.profiles[key] == again.profiles[key] { payload.profiles[key] = saved }
        }
        return payload
    }

    /// Without a name there is nothing to keep it by: it gets one. nil: that of
    /// all presenters. Not what no one ever changed, or a theme that was deleted
    /// while it was on. A theme for the songs has nothing for the Bible: what was
    /// made of that one while it was on has no name either.
    private func keepUnnamed(of key: String? = nil) {
        if let key {
            guard resolvedThemeID(for: key).flatMap(savedTheme)?.payload.profiles[key] == nil else { return }
            // As it came with a look that was on before. The text and the
            // background it only follows are those of the look that is on, and
            // are kept with that one.
            var now = currentLook
            if let common = activeThemeID.flatMap(savedTheme)?.payload { (now.text, now.background) = (common.text, common.background) }
            let worn = now.standalone(key)?.fitted(for: key)
            guard !(looks.map(\.payload) + deletedLooks).contains(where: { Self.isSame($0.standalone(key)?.fitted(for: key), worn) }) else { return }
        } else {
            guard activeThemeID == nil else { return }
        }
        func part(_ look: ThemePayload) -> ThemePayload? {
            guard let key else { return look }
            return look.standalone(key).map { ThemePayload($0, of: key, backgroundStaysOnHide: look.backgroundStaysOnHide) }
        }
        guard let look = part(currentLook), look != part(Self.plainLook), !deletedLooks.contains(where: { part($0) == look }), !themes.contains(where: { $0.payload == look }) else { return }
        themes.append(Theme(name: uniqueThemeName(String(localized: "My look", comment: "Name of a look that had none and was changed for another")),
                            formatRaw: key ?? "all", payload: look))
    }

    /// A file that was moved has a new bookmark, on the slides alone. Another
    /// file may have the same name.
    private static func isSame(_ one: LayoutProfile?, _ other: LayoutProfile?) -> Bool {
        guard var one, var other else { return false }
        func files(of layout: inout LayoutProfile) -> [Data?] {
            let files = [layout.background.imageBookmark] + layout.mediaBoxes.map(\.bookmarkData)
            layout.background.imageBookmark = nil
            for place in layout.mediaBoxes.indices { layout.mediaBoxes[place].bookmarkData = nil }
            return files
        }
        let old = files(of: &one), new = files(of: &other)
        return one == other && zip(old, new).allSatisfy { old, new in
            old == new || old.flatMap(resolveBookmark)?.standardizedFileURL == new.flatMap(resolveBookmark)?.standardizedFileURL
        }
    }

    private static let plainLook: ThemePayload = {
        var look = ThemePayload()
        for key in profileKeys { look.profiles[key] = .defaultProfile(for: key) }
        return look
    }()

    func isChanged(_ id: UUID) -> Bool { changedLooks[id] != nil }

    /// As it was saved, for whoever wears it and for the next one. `before`: how
    /// it was saved until now, when a newer file of it has just come.
    func undoChanges(of id: UUID, from before: ThemePayload? = nil) {
        keepChanges()
        guard changedLooks[id] != nil, let saved = savedTheme(id) else { return }
        registerLayoutUndo()
        changedLooks[id] = nil
        var look = currentLook
        if activeThemeID == id {
            var old = look
            (old.text, old.background) = (before?.text ?? saved.payload.text, before?.background ?? saved.payload.background)
            (look.text, look.background, look.backgroundStaysOnHide) = (saved.payload.text, saved.payload.background, saved.payload.backgroundStaysOnHide)
            // Without one of its own a presenter follows the text and the
            // background of all: given them as its own, it stopped doing so.
            // One the look has nothing for follows them where they are the
            // same: those of a newer look for the Bible are not for the songs.
            for key in Self.profileKeys where !usesPerPresenterThemes || themeAssignments[key] == nil {
                if let layout = saved.payload.profiles[key] {
                    look.profiles[key] = layout
                } else if !saved.payload.profiles.isEmpty, let own = old.standalone(key) {
                    look.take(own, for: key)
                }
            }
        }
        if usesPerPresenterThemes {
            for (key, worn) in themeAssignments where worn == id { if let own = saved.payload.standalone(key) { look.profiles[key] = own } }
        }
        if look != currentLook { wear(look) }
    }

    func storeChangedLooks() {
        guard !changedLooks.isEmpty else { return defaults.removeObject(forKey: "pm_changedLooks") }
        let named = Dictionary(uniqueKeysWithValues: changedLooks.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(named) { defaults.set(data, forKey: "pm_changedLooks") }
    }

    static func storedChangedLooks(in defaults: UserDefaults) -> [UUID: ThemePayload] {
        let named = defaults.data(forKey: "pm_changedLooks").flatMap { try? JSONDecoder().decode([String: ThemePayload].self, from: $0) } ?? [:]
        return Dictionary(uniqueKeysWithValues: named.compactMap { name, look in UUID(uuidString: name).map { ($0, look) } })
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
        // The changes have a name of their own now, and leave the look they were made of.
        if !usesPerPresenterThemes, let old = activeThemeID { changedLooks[old] = nil }
        activeThemeID = theme.id
        return theme
    }

    /// Only what one presenter wears: the four may be wearing four themes.
    @discardableResult
    func saveCurrentAsTheme(named name: String, onlyProfile key: String) -> Theme {
        let key = resolvedKey(key)
        keepChanges()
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
            // Its text and background are those of this presenter. With the
            // common ones still on, it counted as changed from the start.
            if let look = look(with: theme, for: nil), look != currentLook { wear(look) }
            activeThemeID = theme.id
        }
        return theme
    }

    /// The current look in place of what the theme had. With a theme for each,
    /// only of `key`; nil: the presenter that is edited.
    func updateTheme(id: UUID, for key: String? = nil) {
        guard let place = themes.firstIndex(where: { $0.id == id }) else { return }
        keepChanges()
        let key = resolvedKey(key)
        var layout: LayoutProfile?
        if !usesPerPresenterThemes {
            themes[place].payload = currentLook
        } else if let worn = currentLook.standalone(key) {
            if Array(themes[place].payload.profiles.keys) == [key] {
                themes[place].payload = ThemePayload(worn, of: key, backgroundStaysOnHide: backgroundStaysOnHide)
            } else {
                themes[place].payload.take(worn, for: key)
                layout = worn
            }
        }
        // What they were changes of is no more: ⌘Z of something else put them
        // back over the look that had just been brought up to date. Those made
        // of it for another presenter stay.
        let saved = themes[place].payload
        func settle(_ changed: inout [UUID: ThemePayload]) {
            guard var look = changed[id] else { return }
            if let layout { look.take(layout, for: key) }
            changed[id] = layout == nil || look == saved ? nil : look
        }
        settle(&changedLooks)
        for step in undoSteps.indices { settle(&undoSteps[step].changedLooks) }
        for step in redoSteps.indices { settle(&redoSteps[step].changedLooks) }
        keepChanges()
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
        if let theme = theme(id) { deletedLooks.append(theme.payload) }
        themes.removeAll { $0.id == id }
        changedLooks[id] = nil
        if activeThemeID == id {
            activeThemeID = nil
            deletedLooks.append(currentLook)
        }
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
