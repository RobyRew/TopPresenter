//
//  PresentationManager+Layout.swift
//  TopPresenter
//
//  Changing the layout of a presenter, and undoing it. `key` left out: the one
//  that is being edited. Reading is `SlideLook`'s.
//

import SwiftUI

extension PresentationManager {
    /// `key` if there is such a presenter; without one, the one being edited.
    func resolvedKey(_ key: String?) -> String {
        let key = key ?? activeProfileKey
        return Self.profileKeys.contains(key) ? key : "bible"
    }

    // MARK: - The parts of a layout

    private func observation(_ key: String) -> LayoutObservation {
        if let known = layoutObservations[key] { return known }
        let new = LayoutObservation()
        layoutObservations[key] = new
        return new
    }

    /// The whole of it. The caller is told of every change: right in any case,
    /// and too much for a view that shows one box.
    func profile(_ key: String? = nil) -> LayoutProfile {
        let key = resolvedKey(key)
        _ = observation(key).whole
        return profiles[key] ?? .defaultProfile(for: key)
    }

    func readBox<T>(_ token: String, in key: String? = nil, _ read: (LayoutProfile) -> T) -> T {
        let key = resolvedKey(key)
        _ = observation(key).box(token).tick
        return read(profiles[key] ?? .defaultProfile(for: key))
    }

    /// Which boxes there are, and their order.
    func readStructure<T>(in key: String? = nil, _ read: (LayoutProfile) -> T) -> T {
        let key = resolvedKey(key)
        _ = observation(key).structure
        return read(profiles[key] ?? .defaultProfile(for: key))
    }

    func readBackground(in key: String? = nil) -> BackgroundConfig {
        let key = resolvedKey(key)
        _ = observation(key).background
        return (profiles[key] ?? .defaultProfile(for: key)).background
    }

    /// Options, transitions and own text settings.
    func readChrome<T>(in key: String? = nil, _ read: (LayoutProfile) -> T) -> T {
        let key = resolvedKey(key)
        _ = observation(key).chrome
        return read(profiles[key] ?? .defaultProfile(for: key))
    }

    /// Any change. All that show something of this layout draw it again.
    func mutateProfile(_ key: String? = nil, _ change: (inout LayoutProfile) -> Void) {
        mutate(key, change) { $0.allChanged() }
    }

    /// A change inside one box: neither which boxes there are nor their order,
    /// nor anything of the presenter's. The other boxes are not drawn again.
    func mutateBox(_ token: String, in key: String? = nil, _ change: (inout LayoutProfile) -> Void) {
        mutate(key, change) { $0.boxChanged(token) }
    }

    /// A change of the options, the transitions or the text settings. The
    /// boxes stay as they are.
    func mutateChrome(_ key: String? = nil, _ change: (inout LayoutProfile) -> Void) {
        mutate(key, change) { $0.chromeChanged() }
    }

    func mutateBackground(_ key: String, _ change: (inout BackgroundConfig) -> Void) {
        mutate(key, { change(&$0.background) }) { $0.backgroundChanged() }
    }

    private func mutate(_ key: String?, _ change: (inout LayoutProfile) -> Void, _ tell: (LayoutObservation) -> Void) {
        let key = resolvedKey(key)
        let before = profiles[key] ?? .defaultProfile(for: key)
        var layout = before
        change(&layout)
        // A control that writes the value it shows changes nothing: it is no
        // step to undo.
        guard layout != before else { return }
        registerLayoutUndo()
        profiles[key] = layout
        tell(observation(key))
        lookChanged(.layouts)
    }

    /// Every layout may be another one: a theme was put on, or a step undone.
    func allLayoutsChanged() {
        for key in Self.profileKeys { observation(key).allChanged() }
    }

    // What a test asks instead of drawing a view.
    func observationTick(profile key: String) -> UInt32 { observation(key).whole }
    func observationTick(structureIn key: String) -> UInt32 { observation(key).structure }
    func observationTick(chromeIn key: String) -> UInt32 { observation(key).chrome }
    func observationTick(box token: String, in key: String) -> UInt32 { observation(key).box(token).tick }

    /// The layout of one presenter for another as well. Not its text settings:
    /// those come with the theme a presenter wears. Copied along, they kept the
    /// other one apart from the common ones for good.
    func copyProfile(from source: String, to target: String) {
        guard source != target else { return }
        var copy = profile(source).copied(to: target)
        copy.text = profile(target).text
        mutateProfile(target) { $0 = copy }
        loadBackgroundMedia()
    }

    // MARK: - The text settings
    //
    // A presenter that wears a theme of its own has those of that theme.

    func text(for key: String? = nil) -> CommonText { look(in: key).text }

    /// Of a presenter the look that is on says nothing of, only that one: a look
    /// for the songs took the size of the verses with it, and with the next one
    /// it was gone.
    func setText(for key: String? = nil, _ change: (inout CommonText) -> Void) {
        let look = resolvedThemeID(for: key).flatMap(savedTheme)?.payload.profiles ?? [:]
        if readChrome(in: key, \.text) != nil || !look.isEmpty && look[resolvedKey(key)] == nil {
            var text = text(for: key)
            change(&text)
            mutateChrome(key) { $0.text = text }
        } else {
            var text = commonText
            change(&text)
            commonText = text
        }
    }

    func textBinding<T>(_ path: WritableKeyPath<CommonText, T>, for key: String) -> Binding<T> {
        Binding(get: { self.text(for: key)[keyPath: path] }, set: { new in self.setText(for: key) { $0[keyPath: path] = new } })
    }

    // MARK: - Built-in boxes

    private func change(_ section: TextBoxSection, in key: String?, _ change: (inout LayoutProfile, String) -> Void) {
        mutateBox(Self.sectionToken(section), in: key) { change(&$0, section.rawValue) }
    }

    func boxFrame(for section: TextBoxSection, in key: String? = nil) -> TextBoxFrame { look(in: key).frame(of: section) }
    func setBoxFrame(_ frame: TextBoxFrame, for section: TextBoxSection, in key: String? = nil) {
        var frame = frame.clamped()
        // The usual frame says that nobody moved the chart (`SlideLook.frame`).
        // Put there by hand it is a place of its own: less than a point away.
        if section == .chords, frame == .defaultChords, frame != boxFrame(for: section, in: key) { frame.height -= 0.0001 }
        change(section, in: key) { $0.frames[$1] = frame }
    }
    func resetBoxFrame(for section: TextBoxSection, in key: String? = nil) { change(section, in: key) { $0.frames[$1] = Self.defaultFrame(for: section) } }
    func resetAllBoxFrames(in key: String? = nil) {
        mutateProfile(key) { layout in for section in TextBoxSection.allCases { layout.frames[section.rawValue] = Self.defaultFrame(for: section) } }
    }

    func sourceRaw(for section: TextBoxSection, in key: String? = nil) -> String { look(in: key).source(of: section) }
    func setSourceRaw(_ raw: String, for section: TextBoxSection, in key: String? = nil) { change(section, in: key) { $0.sources[$1] = raw } }

    func sourceFormat(for section: TextBoxSection, in key: String? = nil) -> String { look(in: key).sourceFormat(of: section) }
    func setSourceFormat(_ format: String, for section: TextBoxSection, in key: String? = nil) {
        change(section, in: key) { $0.sourceFormats[$1] = format }
    }

    func staticText(for section: TextBoxSection, in key: String? = nil) -> String { look(in: key).staticText(of: section) }
    func setStaticText(_ text: String, for section: TextBoxSection, in key: String? = nil) { change(section, in: key) { $0.staticTexts[$1] = text } }

    func isSectionVisible(_ section: TextBoxSection, in key: String? = nil) -> Bool { look(in: key).isVisible(section) }
    func setSectionVisible(_ visible: Bool, for section: TextBoxSection, in key: String? = nil) {
        change(section, in: key) { $0.visibility[$1] = visible }
    }

    func displayScope(for section: TextBoxSection, in key: String? = nil) -> String { look(in: key).scope(of: section) }
    func setDisplayScope(_ raw: String, for section: TextBoxSection, in key: String? = nil) { change(section, in: key) { $0.displayOn[$1] = raw } }

    func boxStyle(for section: TextBoxSection, in key: String? = nil) -> BoxTextStyle {
        readBox(Self.sectionToken(section), in: key) { $0.styles[section.rawValue] } ?? BoxTextStyle()
    }
    func setBoxStyle(_ style: BoxTextStyle, for section: TextBoxSection, in key: String? = nil) { change(section, in: key) { $0.styles[$1] = style } }
    func resolvedStyle(for section: TextBoxSection, in key: String? = nil, own: BoxTextStyle? = nil) -> ResolvedBoxStyle {
        look(in: key).style(of: section, own: own)
    }

    func chordRowStyle(in key: String? = nil) -> BoxTextStyle {
        readBox(Self.sectionToken(.chords), in: key) { $0.styles[Self.chordRowStyleKey] } ?? BoxTextStyle()
    }
    func setChordRowStyle(_ style: BoxTextStyle, in key: String? = nil) { change(.chords, in: key) { layout, _ in layout.styles[Self.chordRowStyleKey] = style } }
    func resolvedChordRowStyle(in key: String? = nil, own: BoxTextStyle? = nil) -> ResolvedBoxStyle { look(in: key).chordStyle(own: own) }

    /// Taken out of this presenter. What it was like is kept: it comes back as
    /// it left.
    func removeSection(_ section: TextBoxSection, in key: String? = nil) {
        mutateProfile(key) { if !$0.removedSections.contains(section.rawValue) { $0.removedSections.append(section.rawValue) } }
    }
    func restoreSection(_ section: TextBoxSection, in key: String? = nil) {
        mutateProfile(key) {
            $0.removedSections.removeAll { $0 == section.rawValue }
            // Hidden, it would come back as a row that shows nothing.
            $0.visibility[section.rawValue] = true
        }
    }
    func restorableSections(in key: String? = nil) -> [TextBoxSection] {
        let key = resolvedKey(key)
        return readStructure(in: key) { layout in Self.relevantSections(for: key).filter { layout.removedSections.contains($0.rawValue) } }
    }
    func isSectionRemoved(_ section: TextBoxSection, in key: String? = nil) -> Bool { look(in: key).isRemoved(section) }

    // MARK: - Boxes of one's own

    func customTextBox(id: UUID, in key: String? = nil) -> CustomTextBox? { look(in: key).customBox(id) }

    @discardableResult
    func addCustomTextBox(in key: String? = nil) -> CustomTextBox {
        var box = CustomTextBox()
        box.text = String(localized: "Text nou", comment: "Default text of a newly added custom text box")
        let offset = Double(profile(key).customTextBoxes.count % 5) * 0.04
        box.frame = TextBoxFrame(x: 0.30 + offset, y: 0.42 + offset, width: 0.40, height: 0.12).clamped()
        mutateProfile(key) { $0.customTextBoxes.append(box) }
        return box
    }
    func removeCustomTextBox(id: UUID, in key: String? = nil) { mutateProfile(key) { $0.customTextBoxes.removeAll { $0.id == id } } }
    func updateCustomTextBox(_ box: CustomTextBox, in key: String? = nil) {
        mutateBox(Self.customToken(box.id), in: key) { layout in
            guard let place = layout.customTextBoxes.firstIndex(where: { $0.id == box.id }) else { return }
            layout.customTextBoxes[place] = box
            layout.customTextBoxes[place].frame = box.frame.clamped()
        }
    }
    func duplicateCustomTextBox(id: UUID, in key: String? = nil) -> CustomTextBox? {
        guard var copy = customTextBox(id: id, in: key) else { return nil }
        copy.id = UUID()
        copy.frame.x += 0.03
        copy.frame.y += 0.03
        copy.frame = copy.frame.clamped()
        mutateProfile(key) { $0.customTextBoxes.append(copy) }
        return copy
    }

    func mediaBox(id: UUID, in key: String? = nil) -> MediaBox? { look(in: key).mediaBox(id) }

    /// nil when the file cannot be opened.
    @discardableResult
    func addMediaBox(url: URL, in key: String? = nil) -> MediaBox? {
        guard let bookmark = Self.makeBookmark(for: url) else { return nil }
        var box = MediaBox()
        box.fileName = url.lastPathComponent
        box.bookmarkData = bookmark
        box.mediaTypeRaw = Self.mediaType(forExtension: url.pathExtension)
        let offset = Double(profile(key).mediaBoxes.count % 4) * 0.04
        box.frame = TextBoxFrame(x: 0.74 - offset, y: 0.05 + offset, width: 0.20, height: 0.18).clamped()
        mutateProfile(key) { $0.mediaBoxes.append(box) }
        return box
    }
    func removeMediaBox(id: UUID, in key: String? = nil) {
        mutateProfile(key) { layout in
            // The box for the media of the module is given back to a layout
            // that has none, unless it was taken out here.
            if layout.mediaBoxes.contains(where: { $0.id == id && $0.isLive }) { layout.liveMediaRemoved = true }
            layout.mediaBoxes.removeAll { $0.id == id }
        }
    }
    func updateMediaBox(_ box: MediaBox, in key: String? = nil) {
        mutateBox(Self.mediaToken(box.id), in: key) { layout in
            guard let place = layout.mediaBoxes.firstIndex(where: { $0.id == box.id }) else { return }
            // With a file of its own it is not the one for the media any more, and
            // another was put in its place.
            if layout.mediaBoxes[place].isLive != box.isLive { layout.liveMediaRemoved = !box.isLive }
            layout.mediaBoxes[place] = box
            layout.mediaBoxes[place].frame = box.frame.clamped()
        }
    }

    /// The box the media of the module are drawn in.
    @discardableResult
    func addLiveMediaBox(in key: String? = nil) -> MediaBox? {
        mutateProfile(key) { $0.addLiveMediaBox() }
        return readStructure(in: key) { $0.mediaBoxes.first(where: \.isLive) }
    }
    func canAddLiveMediaBox(in key: String? = nil) -> Bool { !readStructure(in: key, \.hasLiveMediaBox) }

    /// "fit" or "fill", of that box.
    var liveMediaFillRaw: String {
        get { liveMediaBox?.contentModeRaw ?? "fit" }
        set {
            guard var box = liveMediaBox else { return }
            box.contentModeRaw = newValue
            updateMediaBox(box, in: "media")
        }
    }
    /// Adds the box the media are drawn in, or shows the one that is hidden.
    func showLiveMediaBox() {
        mutateProfile("media") { layout in
            layout.addLiveMediaBox()
            for place in layout.mediaBoxes.indices where layout.mediaBoxes[place].isLive { layout.mediaBoxes[place].isVisible = true }
        }
    }
    var showsLiveMedia: Bool { profile("media").mediaBoxes.contains { $0.isLive && $0.isVisible } }

    private var liveMediaBox: MediaBox? {
        readStructure(in: "media") { $0.mediaBoxes.first(where: \.isLive)?.id }.flatMap { mediaBox(id: $0, in: "media") }
    }

    // MARK: - All kinds of boxes

    func orderedBoxTokens(in key: String? = nil) -> [String] { look(in: key).tokens }

    /// From the back to the front.
    func setBoxOrder(_ tokens: [String], in key: String? = nil) { mutateProfile(key) { $0.boxOrder = tokens } }

    /// Up (towards the front) or down by some places.
    func moveBoxToken(_ token: String, offset: Int, in key: String? = nil) {
        let order = orderedBoxTokens(in: key)
        guard let place = order.firstIndex(of: token) else { return }
        moveBoxToken(token, to: place + offset, in: key)
    }
    func moveBoxTokenToEdge(_ token: String, front: Bool, in key: String? = nil) { moveBoxToken(token, to: front ? .max : 0, in: key) }
    private func moveBoxToken(_ token: String, to place: Int, in key: String?) {
        var order = orderedBoxTokens(in: key)
        guard let from = order.firstIndex(of: token) else { return }
        order.remove(at: from)
        order.insert(token, at: min(max(place, 0), order.count))
        setBoxOrder(order, in: key)
    }

    /// Its colour in the editor.
    func boxColorHex(forToken token: String, in key: String? = nil) -> String? { readBox(token, in: key) { $0.boxColors[token] } }
    func setBoxColorHex(_ hex: String?, forToken token: String, in key: String? = nil) {
        mutateBox(token, in: key) { $0.boxColors[token] = (hex?.isEmpty == false) ? hex : nil }
    }

    func boxTransitionOverride(forToken token: String, in key: String? = nil) -> BoxTransition {
        readBox(token, in: key) { $0.boxTransitionOverrides[token] } ?? BoxTransition()
    }
    func setBoxTransitionOverride(_ own: BoxTransition, forToken token: String, in key: String? = nil) {
        mutateBox(token, in: key) { $0.boxTransitionOverrides[token] = own == BoxTransition() ? nil : own }
    }

    // MARK: - Of the presenter

    func contentOptions(for key: String) -> ContentOptions { look(in: key).options }
    func setContentOptions(_ options: ContentOptions, for key: String) { mutateChrome(key) { $0.options = options } }

    /// An effect, or how long it takes; −1: as long as the general one.
    func setTransition<T>(_ path: WritableKeyPath<LayoutProfile, T>, to value: T, in key: String? = nil) {
        mutateChrome(key) { $0[keyPath: path] = value }
    }

    // MARK: Background: "common", or a presenter

    func backgroundConfig(for slot: String) -> BackgroundConfig {
        slot == Self.commonBackground ? background : readBackground(in: slot)
    }

    func setBackgroundConfig(_ config: BackgroundConfig, for slot: String) {
        if slot == Self.commonBackground { background = config } else { mutateBackground(slot) { $0 = config } }
        loadBackgroundMedia()
    }

    /// False when the file cannot be opened.
    @discardableResult
    func setBackgroundMedia(from url: URL, for slot: String = PresentationManager.commonBackground) -> Bool {
        guard let bookmark = Self.makeBookmark(for: url) else { return false }
        var config = backgroundConfig(for: slot)
        config.imageBookmark = bookmark
        config.imageName = url.lastPathComponent
        config.mediaTypeRaw = Self.mediaType(forExtension: url.pathExtension)
        config.useImage = true
        setBackgroundConfig(config, for: slot)
        return backgroundMedia[slot] != nil
    }

    func removeBackgroundMedia(for slot: String = PresentationManager.commonBackground) {
        var config = backgroundConfig(for: slot)
        config.imageBookmark = nil
        config.imageName = ""
        config.mediaTypeRaw = "image"
        config.useImage = false
        setBackgroundConfig(config, for: slot)
    }

    /// Opens the files of the backgrounds, those that are not open already. A
    /// background whose file is gone has none: the picture of the theme before
    /// it stayed up.
    func loadBackgroundMedia() {
        for slot in [Self.commonBackground] + Self.profileKeys {
            let config = slot == Self.commonBackground ? background : (profiles[slot]?.background ?? BackgroundConfig())
            if let open = backgroundMedia[slot], open.bookmark == config.imageBookmark { continue }
            let opened = BackgroundMedia.open(config)
            if opened?.media != backgroundMedia[slot] { backgroundMedia[slot] = opened?.media }
            guard let renewed = opened?.renewed else { continue }
            // Not a change of the look: nothing to undo.
            if slot == Self.commonBackground {
                withoutUndo { background.imageBookmark = renewed }
            } else {
                profiles[slot]?.background.imageBookmark = renewed
                lookChanged(.layouts)
            }
        }
    }

    // MARK: - Undo

    /// Before a change of the look. Changes less than 0.8 seconds apart are one
    /// step: a drag, a slider.
    func registerLayoutUndo() {
        guard !isRestoringLook else { return }
        let now = Date.now, pause = now.timeIntervalSince(lastUndoRegistration)
        lastUndoRegistration = now
        guard pause > 0.8 else { return }
        keepChanges()
        undoSteps.append(currentStep)
        if undoSteps.count > 30 { undoSteps.removeFirst() }
        redoSteps.removeAll()
    }

    var canUndoLayout: Bool { !undoSteps.isEmpty }
    var canRedoLayout: Bool { !redoSteps.isEmpty }

    func undoLayout() {
        keepChanges()
        guard let step = undoSteps.popLast() else { return }
        redoSteps.append(currentStep)
        restore(step)
    }

    func redoLayout() {
        keepChanges()
        guard let step = redoSteps.popLast() else { return }
        undoSteps.append(currentStep)
        restore(step)
    }

    /// The look, and which theme it is of: undoing a theme left its name marked
    /// as the one in use.
    struct LookStep {
        var payload: ThemePayload
        var activeTheme: UUID?
        var usesPerPresenter: Bool
        var assignments: [String: UUID]
        /// Of the looks that are not on, too: "Back to how it was saved" can be
        /// chosen for any of them.
        var changedLooks: [UUID: ThemePayload]
    }

    private var currentStep: LookStep {
        LookStep(payload: currentLook, activeTheme: activeThemeID, usesPerPresenter: usesPerPresenterThemes, assignments: themeAssignments, changedLooks: changedLooks)
    }

    private func restore(_ step: LookStep) {
        wear(step.payload)
        // A theme may have been deleted since.
        activeThemeID = step.activeTheme.flatMap(theme)?.id
        usesPerPresenterThemes = step.usesPerPresenter
        themeAssignments = step.assignments.filter { theme($0.value) != nil }
        changedLooks = step.changedLooks.filter { savedTheme($0.key) != nil }
        lastUndoRegistration = .distantPast
    }

    func withoutUndo(_ change: () -> Void) {
        let before = isRestoringLook
        isRestoringLook = true
        defer { isRestoringLook = before }
        change()
    }
}
