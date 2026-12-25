//
//  SlidePage.swift
//  TopPresenter
//
//  One slide, open to be changed: its words, and what it brings from the
//  PowerPoint file it was made from.
//

import SwiftData
import SwiftUI

struct SlidePage: View {
    @Bindable var slide: PresentationSlide
    let among: [PresentationSlide]
    /// nil: one's own slides.
    let deck: SlideDecks.Deck?
    let delete: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.openWindow) private var openWindow
    @Environment(LibraryManager.self) private var library
    @Environment(Cues.self) private var cues
    @State private var cursor: TextSelection?
    /// What the output knows of it.
    @State private var given: Words?

    private var place: Int { among.firstIndex { $0.id == slide.id } ?? 0 }
    private var source: CueSource { .slide(slide.id) }

    var body: some View {
        Stage { header } content: { width in
            ScrollView {
                let layout = width >= 760 ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                layout {
                    fields.frame(maxWidth: .infinity)
                    picture.frame(maxWidth: width >= 760 ? 420 : .infinity)
                }
                .padding(24)
            }
        }
        .onAppear { given = Words(slide) }
        .task(id: Words(slide)) {
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { save() }
        }
        .onDisappear(perform: save)
    }

    /// What is saved a moment after it was changed.
    private struct Words: Equatable {
        let texts: [String], design: Data?, wearsDesign: Bool
        init(_ slide: PresentationSlide) { (texts, design, wearsDesign) = ([slide.title, slide.subtitle, slide.content, slide.notes], slide.designData, slide.wearsDesign) }
    }

    private var header: some View {
        StageHeader(title: slide.displayTitle) {
            BackButton(title: deck?.name ?? String(localized: "Own slides", comment: "Row — the slides written in the app")) { library.openSlide = nil }
            FactLine(Cue.position(place, of: among.count)).padding(.leading, 8)
        } actions: {
            NeighbourButtons(canGoBack: place > 0, canGoOn: place + 1 < among.count) { library.openSlide = among[place + $0].id }
            MoreMenu {
                Button(String(localized: "Export slide…", comment: "Context menu"), systemImage: "square.and.arrow.up") { SlideFile.save([slide]) }
                Divider()
                Button(String(localized: "Delete", comment: "Context menu"), systemImage: "trash", role: .destructive, action: delete)
            }
        } tile: {
            HStack(spacing: 8) {
                Button(String(localized: "Make it next", comment: "Menu — the first slide of an item")) { save(); cues.choose(source, among: among.map(\.id)) }
                    .buttonStyle(.smallTile).disabled(cues.next == source)
                AddToServiceButton { .text(title: slide.title, content: slide.content, subtitle: slide.subtitle, slide: slide.id) }
            }
        }
    }

    // MARK: - The words

    private var fields: some View {
        let design = SlideDesign.of(slide)
        return VStack(alignment: .leading, spacing: 16) {
            field(String(localized: "Title", comment: "Text field"), $slide.title)
            if let design, design.layout.visibility[TextBoxSection.reference.rawValue] == false, slide.wearsDesign, !slide.title.isEmpty {
                Text(String(localized: "On the slide itself the title is part of the picture. This one is for the lists.", comment: "Under a field — a title that a PowerPoint file has as a drawing")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            // A slide of a file has its own places for its texts.
            if design == nil || !slide.wearsDesign || !slide.subtitle.isEmpty { field(String(localized: "Subtitle", comment: "Text field"), $slide.subtitle) }
            VStack(alignment: .leading, spacing: 6) {
                label(String(localized: "Text", comment: "Label — the words of a slide"))
                TextEditor(text: $slide.content, selection: $cursor)
                    .font(.system(size: 15)).scrollContentBackground(.hidden)
                    .padding(8).frame(minHeight: 180)
                    .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.hairline) }
                SlideTokenToolbar(insert: insert)
            }
            if let design, slide.wearsDesign {
                ForEach(design.layout.customTextBoxes.filter { $0.sourceRaw == "static" }) { box in
                    VStack(alignment: .leading, spacing: 6) {
                        label(String(localized: "Another text", comment: "Label — a text box of a slide besides the title and the main one"))
                        MultilineField(text: text(of: box.id), lines: 1...6)
                            .padding(8)
                            .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.hairline) }
                    }
                }
            }
            if design != nil || !slide.notes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    label(String(localized: "Notes", comment: "Form label"))
                    MultilineField(text: $slide.notes, lines: 2...8)
                        .padding(8)
                        .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.hairline) }
                        .help(String(localized: "Seen by you and on a screen for the stage, not by the room", comment: "Tooltip — the notes of a slide"))
                }
            }
        }
    }

    private func text(of box: UUID) -> Binding<String> {
        Binding(get: { SlideDesign.of(slide)?.layout.customTextBoxes.first { $0.id == box }?.text ?? "" }, set: { new in
            slide.changeDesign { layout in
                if let place = layout.customTextBoxes.firstIndex(where: { $0.id == box }) { layout.customTextBoxes[place].text = new }
            }
        })
    }

    private func label(_ title: String) -> some View { Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.secondary) }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            label(title)
            TextField(title, text: text).textFieldStyle(.plain).font(.system(size: 15)).padding(.horizontal, 10).frame(height: 34)
                .background(Palette.raised, in: .rect(cornerRadius: Corner.control, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: Corner.control, style: .continuous).strokeBorder(Palette.hairline) }
        }
    }

    // MARK: - The picture

    /// As the output will draw it, with its live data.
    private var picture: some View {
        let words = cues.words(of: slide)
        return VStack(alignment: .leading, spacing: 12) {
            SlideCard(title: String(localized: "On the screen it looks like this", comment: "Caption — preview of a slide"), state: cues.live == source ? .live : cues.next == source ? .next : .idle) {
                SlidePicture(key: "text", slide: .init(words, slide.extras))
            }
            if slide.tokenCount > 0 {
                Text(String(localized: "The live data is read again each time the slide is shown.", comment: "Editor hint")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            if slide.designData != nil {
                SettingRow(title: String(localized: "With the look of the file", comment: "Menu — slides made from a PowerPoint file; off, they have the look of the app"),
                           help: String(localized: "Off, its words are shown with your look, like every other slide.", comment: "Tooltip")) {
                    Toggle(String(localized: "With the look of the file", comment: "Menu — slides made from a PowerPoint file; off, they have the look of the app"), isOn: $slide.wearsDesign).toggleStyle(.switch).controlSize(.small)
                }
                Button(String(localized: "Change its look…", comment: "Button — places, letters, pictures and background of one slide"), systemImage: "paintbrush.pointed") { save(); openWindow(id: WindowIdentifiers.slideLook, value: slide.id) }
                    .buttonStyle(.smallTile).disabled(!slide.wearsDesign)
            } else {
                Button(String(localized: "Give it a look of its own…", comment: "Button — one slide that does not look like the others"), systemImage: "paintbrush.pointed") {
                    save()
                    openWindow(id: WindowIdentifiers.slideLook, value: slide.id)
                }
                .buttonStyle(.smallTile)
            }
        }
    }

    /// Where it is on the screen, the new words wait for the next Show.
    private func save() {
        guard slide.modelContext != nil else { return }
        // Something else may have saved it already.
        if context.hasChanges { context.saveOrReport() }
        let words = Words(slide)
        if words != given { given = words; cues.wordsChanged(of: slide) }
    }

    /// Where the cursor is; at the end without one.
    private func insert(_ token: String) {
        if case .selection(let range)? = cursor?.indices, range.upperBound <= slide.content.endIndex {
            slide.content.replaceSubrange(range, with: token)
        } else {
            slide.content += (slide.content.isEmpty || slide.content.last?.isWhitespace == true ? "" : " ") + token
        }
        cursor = nil
    }
}
