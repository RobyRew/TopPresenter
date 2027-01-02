//
//  TextLook.swift
//  TopPresenter
//
//  How a text looks. The theme says it once for every text; a box may say
//  something else for any one property and keeps following the theme in the
//  rest. The two were edited by two copies of the same thirteen rows, with
//  different limits and steps, and a box had to give up following the theme
//  altogether to differ in one thing.
//

import SwiftUI

enum TextProperty: CaseIterable, Identifiable {
    case font, size, weight, color, opacity, alignment, vertical, lineSpacing, tracking, transform, padding, shadow, autoFit
    var id: Self { self }

    var title: String {
        switch self {
        case .font: String(localized: "Font", comment: "Text property")
        case .size: String(localized: "Mărime", comment: "Text property")
        case .weight: String(localized: "Grosime", comment: "Text property")
        case .color: String(localized: "Culoare", comment: "Text property")
        case .opacity: String(localized: "Opacitate", comment: "Text property")
        case .alignment: String(localized: "Aliniere", comment: "Text property")
        case .vertical: String(localized: "Pe verticală", comment: "Text property")
        case .lineSpacing: String(localized: "Între rânduri", comment: "Text property")
        case .tracking: String(localized: "Între litere", comment: "Text property")
        case .transform: String(localized: "Litere", comment: "Text property — capitals")
        case .padding: String(localized: "Margine interioară", comment: "Text property")
        case .shadow: String(localized: "Umbră", comment: "Text property")
        case .autoFit: String(localized: "Micșorează ca să încapă", comment: "Text property")
        }
    }
}

/// Which text is meant.
enum TextTarget: Hashable {
    /// What every text starts from.
    case common
    case box(BoxIdentity)
    /// The letters above the words, in the box with chords.
    case chordLetters

    /// A chart always shrinks to fit, and its letters stand where the words are.
    var properties: [TextProperty] {
        switch self {
        case .common: TextProperty.allCases
        case .box(.section(.chords)): TextProperty.allCases.filter { $0 != .autoFit }
        case .chordLetters: [.font, .size, .weight, .color, .opacity]
        case .box: TextProperty.allCases
        }
    }
}

extension PresentationManager {
    /// The look of a text, with nothing left open. `inherited`: as it would be
    /// without anything of its own. `key` left out: the presenter being edited.
    func look(of target: TextTarget, inherited: Bool = false, in key: String? = nil) -> ResolvedBoxStyle {
        let look = look(in: key), own = inherited ? BoxTextStyle() : nil
        return switch target {
        case .box(.section(let section)): look.style(of: section, own: own)
        case .chordLetters: look.chordStyle(own: own)
        case .box(.custom(let id)): look.style(ofCustom: own ?? look.customBox(id)?.style ?? BoxTextStyle())
        case .common, .box(.media): look.text.style(transform: look.options.textTransformRaw, autoFit: look.text.autoFitVerseFont)
        }
    }

    func ownStyle(of target: TextTarget, in key: String? = nil) -> BoxTextStyle {
        switch target {
        case .box(.section(let section)): boxStyle(for: section, in: key)
        case .box(.custom(let id)): customTextBox(id: id, in: key)?.style ?? BoxTextStyle()
        case .chordLetters: chordRowStyle(in: key)
        case .common, .box(.media): BoxTextStyle()
        }
    }

    private func setOwnStyle(_ style: BoxTextStyle, of target: TextTarget, in key: String?) {
        switch target {
        case .box(.section(let section)): setBoxStyle(style, for: section, in: key)
        case .chordLetters: setChordRowStyle(style, in: key)
        case .box(.custom(let id)):
            guard var box = customTextBox(id: id, in: key) else { return }
            box.style = style
            updateCustomTextBox(box, in: key)
        case .common, .box(.media): break
        }
    }

    /// The box says this itself.
    func isOwn(_ property: TextProperty, of target: TextTarget, in key: String? = nil) -> Bool {
        let style = ownStyle(of: target, in: key)
        guard style.isCustomized else { return false }
        return switch property {
        case .font: !style.fontName.isEmpty
        case .size: style.fontSize > 0
        case .weight: !style.weightRaw.isEmpty
        case .color: !style.colorHex.isEmpty
        // The one property stored without a value for "as the theme says".
        case .opacity: abs(style.opacity - look(of: target, inherited: true, in: key).opacity) > 0.001
        case .alignment: !style.hAlignRaw.isEmpty
        case .vertical: !style.vAlignRaw.isEmpty
        case .lineSpacing: style.lineSpacing >= 0
        case .tracking: style.tracking != nil
        case .transform: !style.transformRaw.isEmpty
        case .padding: style.padding >= 0
        case .shadow: !style.shadowMode.isEmpty || style.shadowRadius >= 0 || !style.shadowColorHex.isEmpty
        case .autoFit: !style.autoFitMode.isEmpty
        }
    }

    /// Changes one property and leaves the others to the theme.
    func change(_ property: TextProperty, of target: TextTarget, in key: String? = nil, _ edit: (inout ResolvedBoxStyle) -> Void) {
        var look = look(of: target, in: key)
        edit(&look)
        if target == .common { return setCommon(property, from: look, in: key) }
        var style = ownStyle(of: target, in: key)
        if !style.isCustomized {
            // Values left from an earlier time do not count while the box
            // follows the theme: they do not come back with the first change.
            style = BoxTextStyle()
            style.isCustomized = true
            style.opacity = self.look(of: target, inherited: true, in: key).opacity
        }
        switch property {
        case .font: style.fontName = look.fontName.isEmpty ? "System" : look.fontName
        case .size: style.fontSize = look.fontSize
        case .weight: style.weightRaw = BoxTextStyle.weightRaw(look.weight)
        case .color: style.colorHex = look.color.toHex()
        case .opacity: style.opacity = look.opacity
        case .alignment: style.hAlignRaw = Self.alignmentRaw(look.hAlign)
        case .vertical: style.vAlignRaw = look.vAlignRaw
        case .lineSpacing: style.lineSpacing = look.lineSpacing
        case .tracking: style.tracking = look.tracking
        case .transform: style.transformRaw = look.transformRaw
        case .padding: style.padding = look.padding
        case .shadow:
            style.shadowMode = look.shadowEnabled ? "on" : "off"
            style.shadowRadius = look.shadowRadius
            style.shadowColorHex = look.shadowColor.toHexWithAlpha()
        case .autoFit: style.autoFitMode = look.autoFit ? "on" : "off"
        }
        setOwnStyle(style, of: target, in: key)
    }

    /// Back to what the theme says.
    func reset(_ property: TextProperty, of target: TextTarget, in key: String? = nil) {
        var style = ownStyle(of: target, in: key)
        switch property {
        case .font: style.fontName = ""
        case .size: style.fontSize = 0
        case .weight: style.weightRaw = ""
        case .color: style.colorHex = ""
        case .opacity: style.opacity = look(of: target, inherited: true, in: key).opacity
        case .alignment: style.hAlignRaw = ""
        case .vertical: style.vAlignRaw = ""
        case .lineSpacing: style.lineSpacing = -1
        case .tracking: style.tracking = nil
        case .transform: style.transformRaw = ""
        case .padding: style.padding = -1
        case .shadow: (style.shadowMode, style.shadowRadius, style.shadowColorHex) = ("", -1, "")
        case .autoFit: style.autoFitMode = ""
        }
        setOwnStyle(style, of: target, in: key)
        // Nothing of its own left: the opacity follows the theme again too.
        if !TextProperty.allCases.contains(where: { isOwn($0, of: target, in: key) }) { resetLook(of: target, in: key) }
    }

    func resetLook(of target: TextTarget, in key: String? = nil) { setOwnStyle(BoxTextStyle(), of: target, in: key) }

    private func setCommon(_ property: TextProperty, from look: ResolvedBoxStyle, in key: String?) {
        if property == .transform {
            var options = contentOptions(for: resolvedKey(key))
            options.textTransformRaw = look.transformRaw
            return setContentOptions(options, for: resolvedKey(key))
        }
        setText(for: key) { text in
            switch property {
            case .font: text.fontName = look.fontName.isEmpty ? "System" : look.fontName
            case .size: text.fontSize = look.fontSize
            case .weight: text.globalWeightRaw = BoxTextStyle.weightRaw(look.weight)
            case .color: text.textColorHex = look.color.toHex()
            case .opacity: text.globalTextOpacity = look.opacity
            case .alignment: text.textAlignmentRaw = Self.alignmentRaw(look.hAlign)
            case .vertical: text.globalVAlignRaw = look.vAlignRaw
            case .lineSpacing: text.lineSpacing = look.lineSpacing
            case .tracking: text.letterTracking = look.tracking
            case .padding: text.padding = look.padding
            case .shadow:
                text.shadowEnabled = look.shadowEnabled
                text.shadowRadius = look.shadowRadius
                text.shadowColorHex = look.shadowColor.toHexWithAlpha()
            case .autoFit: text.autoFitVerseFont = look.autoFit
            case .transform: break
            }
        }
    }

    /// The size of the main text: of its box alone, for the slider in the panel
    /// and ⌘+ alike. The keys changed every text of every presenter, or this box,
    /// by whether it had a size of its own already.
    func mainTextSize(in key: String? = nil) -> Binding<Double> {
        let box = TextTarget.box(.section(.verseContent))
        return Binding(get: { self.look(of: box, in: key).fontSize },
                       set: { size in
                           let size = min(max(size, PresentationDefaults.minFontSize), PresentationDefaults.maxFontSize)
                           self.change(.size, of: box, in: key) { $0.fontSize = size }
                       })
    }

    /// ⌘+ and ⌘−, or with nil ⌘0: the words on the output, whatever module is
    /// open. With no words on it, or frozen, those that are being prepared. The
    /// keys changed the presenter being edited while another one was live, and
    /// under a photo a box that nobody saw.
    func stepMainTextSize(by points: Double?) {
        let live = look(in: outputProfileKey)
        // A chart with chords is there in place of the words, and its letters
        // have a size of their own.
        let isChart = liveContent.isLive && !isFrozen && live.chordsReplaceVerse(liveContent.slide)
        let isOnOutput = isChart || liveContent.isLive && !isFrozen && live.isVisible(.verseContent) && !live.isRemoved(.verseContent)
        let key = isOnOutput ? outputProfileKey : activeProfileKey
        let targets: [TextTarget] = isChart ? [.box(.section(.chords)), .chordLetters] : [.box(.section(.verseContent))]
        guard let points else {
            // A chart without a size of its own has that of the words.
            let followed: [TextTarget] = isChart && !isOwn(.size, of: targets[0], in: key) ? [.box(.section(.verseContent))] : []
            return (targets + followed).forEach { reset(.size, of: $0, in: key) }
        }
        let sizes = targets.map { look(of: $0, in: key).fontSize }
        let size = min(max(sizes[0] + points, PresentationDefaults.minFontSize), PresentationDefaults.maxFontSize)
        guard size != sizes[0] else { return }
        for (target, old) in zip(targets, sizes) { change(.size, of: target, in: key) { $0.fontSize = old * size / sizes[0] } }
    }
}

/// The rows, for the theme and for a box alike.
struct TextLookRows: View {
    @Environment(PresentationManager.self) private var pm
    let target: TextTarget

    var body: some View { ForEach(target.properties) { row($0) } }

    @ViewBuilder private func row(_ property: TextProperty) -> some View {
        let title = property.title
        let reset = target != .common && pm.isOwn(property, of: target) ? { pm.reset(property, of: target) } : nil
        switch property {
        case .font:
            InspectorRow(title, reset: reset) {
                FontFamilyPicker(leading: [("", String(localized: "System", comment: "Font option"))], selection: value(property, \.fontName))
            }
        case .size:
            InspectorSlider(title, value: value(property, \.fontSize), in: 8...200, step: 2, unit: .points, reset: reset)
                .help(String(localized: "Pentru un ecran de 1080 de puncte înălțime; pe altul se schimbă odată cu el.", comment: "Tooltip"))
        case .weight:
            InspectorRow(title, reset: reset) {
                Picker(title, selection: value(property, \.weight)) {
                    Text(String(localized: "Regular", comment: "Weight")).tag(Font.Weight.regular)
                    Text(String(localized: "Semibold", comment: "Weight")).tag(Font.Weight.semibold)
                    Text(String(localized: "Bold", comment: "Weight")).tag(Font.Weight.bold)
                }
            }
        case .color:
            InspectorRow(title, reset: reset) { ColorWell(title, selection: value(property, \.color), supportsOpacity: false) }
        case .opacity:
            InspectorSlider(title, value: value(property, \.opacity), in: 0...1, step: 0.01, unit: .percent, reset: reset)
        case .alignment:
            InspectorRow(title, reset: reset) {
                Picker(title, selection: value(property, \.hAlign)) {
                    icon("text.alignleft", String(localized: "La stânga", comment: "Alignment")).tag(TextAlignment.leading)
                    icon("text.aligncenter", String(localized: "La mijloc", comment: "Alignment")).tag(TextAlignment.center)
                    icon("text.alignright", String(localized: "La dreapta", comment: "Alignment")).tag(TextAlignment.trailing)
                }
                .pickerStyle(.segmented)
            }
        case .vertical:
            InspectorRow(title, reset: reset) {
                Picker(title, selection: value(property, \.vAlignRaw)) {
                    icon("arrow.up.to.line", String(localized: "Sus", comment: "Alignment")).tag("top")
                    icon("arrow.down.and.line.horizontal.and.arrow.up", String(localized: "La mijloc", comment: "Alignment")).tag("center")
                    icon("arrow.down.to.line", String(localized: "Jos", comment: "Alignment")).tag("bottom")
                }
                .pickerStyle(.segmented)
            }
        case .lineSpacing:
            InspectorSlider(title, value: value(property, \.lineSpacing), in: 0...5, step: 0.1, unit: .tenths, reset: reset)
        case .tracking:
            InspectorSlider(title, value: value(property, \.tracking), in: -2...30, step: 0.5, unit: .tenths, reset: reset)
        case .transform:
            InspectorRow(title, reset: reset) {
                Picker(title, selection: value(property, \.transformRaw)) {
                    Text(String(localized: "Normal", comment: "Text transform")).tag("none")
                    Text(String(localized: "MAJUSCULE", comment: "Text transform")).tag("upper")
                    Text(String(localized: "minuscule", comment: "Text transform")).tag("lower")
                }
            }
        case .padding:
            InspectorSlider(title, value: value(property, \.padding), in: 0...300, step: 5, reset: reset)
        case .shadow:
            InspectorRow(title, reset: reset) {
                if pm.look(of: target).shadowEnabled {
                    ColorWell(title, selection: value(property, \.shadowColor), supportsOpacity: true)
                }
                Toggle(title, isOn: value(property, \.shadowEnabled)).toggleStyle(.switch)
            }
            if pm.look(of: target).shadowEnabled {
                InspectorSlider(String(localized: "Întinderea umbrei", comment: "Text property"), value: value(property, \.shadowRadius), in: 0...50, step: 0.5)
            }
        case .autoFit:
            InspectorRow(title, reset: reset) { Toggle(title, isOn: value(property, \.autoFit)).toggleStyle(.switch) }
        }
    }

    private func icon(_ name: String, _ label: String) -> some View { Image(systemName: name).accessibilityLabel(label) }

    private func value<V>(_ property: TextProperty, _ path: WritableKeyPath<PresentationManager.ResolvedBoxStyle, V>) -> Binding<V> {
        Binding(get: { pm.look(of: target)[keyPath: path] },
                set: { new in pm.change(property, of: target) { $0[keyPath: path] = new } })
    }
}
