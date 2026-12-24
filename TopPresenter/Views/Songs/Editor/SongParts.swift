//
//  SongParts.swift
//  TopPresenter
//
//  The parts of the arrangement on screen in the song editor: the words of each
//  one, and beside them the slides they are cut into.
//

import SwiftUI
import UniformTypeIdentifiers

struct SongParts: View {
    @Bindable var session: SongEditSession
    let version: SongVersion
    let showsChords: Bool
    /// Parts that opened without chords and with brackets in their words.
    /// Chords in another part made a chord of "[x2]" at the first key typed
    /// here, and it was gone from the slide.
    @State private var literal: Set<UUID> = []
    @FocusState private var typed: UUID?

    var body: some View {
        let slides = SongSlideCache.slides(for: session.song, version: version), names = version.partNames
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if showsChords {
                        Text(String(localized: "Write a chord in brackets before the syllable it is played on: [G]How great [D]thou art", comment: "Hint of the song editor"))
                            .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    }
                    ForEach(version.sortedSections) { section in
                        SongPartCard(section: section, version: version, session: session, name: names[section.sectionKey] ?? section.label,
                                     // Where it is sung first; again it is the same.
                                     slides: firstTurn(of: section.sectionKey, in: slides),
                                     showsChords: showsChords && !literal.contains(section.id),
                                     writeChords: showsChords && literal.contains(section.id) ? { literal.remove(section.id) } : nil, typed: $typed)
                    }
                    Menu {
                        ForEach(SongSectionKind.allCases, id: \.self) { kind in Button(kind.localizedName) { session.addSection(kind) } }
                    } label: {
                        Label(String(localized: "Add a part", comment: "Menu — of a song"), systemImage: "plus")
                    }
                    .menuStyle(.button).buttonStyle(.tile).menuIndicator(.hidden).fixedSize()
                }
                .padding(24)
                .motion(Motion.standard, value: version.sortedSections.map(\.id))
            }
            .onAppear { scroll.scrollTo(session.sectionID, anchor: .center) }
            .onChange(of: session.sectionID) { _, id in withAnimation(Motion.standard) { scroll.scrollTo(id) } }
            .onChange(of: session.asked) { withAnimation(Motion.standard) { scroll.scrollTo(session.sectionID, anchor: .center) } }
        }
        .onChange(of: version.id, initial: true) { literal = Set(version.sections.filter { !$0.hasChords && $0.plainText.contains("[") }.map(\.id)) }
        .onChange(of: typed) { if let typed { session.sectionID = typed } }
    }

    private func firstTurn(of key: String, in slides: [SongSlide]) -> [SongSlide] {
        let own = slides.filter { $0.sectionKey == key }, first = own.first?.place.turn
        return own.filter { $0.place.turn == first }
    }
}

private struct DraggedSection: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.robyrew.toppresenter.song-section"))
    }
}

private struct SongPartCard: View {
    @Bindable var section: SongSection
    let version: SongVersion
    let session: SongEditSession
    let name: String
    let slides: [SongSlide]
    let showsChords: Bool
    /// Its brackets are words until this is asked for.
    let writeChords: (() -> Void)?
    var typed: FocusState<UUID?>.Binding
    @State private var isTarget = false
    @State private var isNaming = false

    private var kind: SongSectionKind { .classify(section.type) }
    private var isOpen: Bool { session.section?.id == section.id }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.card, style: .continuous) }

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                header
                words
            }
            VStack(alignment: .trailing, spacing: 8) {
                if slides.isEmpty {
                    Text(version.playOrder.contains(section.sectionKey) ? String(localized: "Nothing to show in it yet", comment: "Of a part in the song editor without words")
                         : String(localized: "Not in the order: it has no slides.", comment: "Of a part in the song editor")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                        .frame(width: 200, height: 112).background(.primary.opacity(0.05), in: .rect(cornerRadius: Corner.slide, style: .continuous))
                }
                ForEach(slides) { slide in
                    SlidePicture(key: "song", slide: .init(slide, of: session.song, version: version))
                        .frame(width: 200, height: 112)
                        .clipShape(.rect(cornerRadius: Corner.slide, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Corner.slide, style: .continuous).strokeBorder(Palette.hairline) }
                }
            }
        }
        .padding(14)
        .background(isOpen ? Palette.chosen : .clear, in: shape)
        .background(Palette.raised, in: shape)
        // Blue only for the place a part is dragged to: a ring in it means "comes
        // next" in the window beside this one.
        .overlay { shape.strokeBorder(isTarget ? appAccent : isOpen ? Color.primary.opacity(0.45) : Palette.hairline, lineWidth: isTarget ? 2 : isOpen ? 1.5 : 1) }
        .contentShape(shape)
        .onTapGesture { typed.wrappedValue = section.id }
        .dropDestination(for: DraggedSection.self) { dropped, _ in
            guard let moved = version.sections.first(where: { $0.id == dropped.first?.id }) else { return false }
            version.move(moved, to: section)
            return true
        } isTargeted: { isTarget = $0 }
        .motion(Motion.quick, value: isOpen)
        .motion(Motion.quick, value: isTarget)
        .contextMenu { actions }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Capsule().fill(kind.color).frame(width: 4, height: 16)
            Menu {
                Picker(String(localized: "Tip", comment: "Kind of a song section"), selection: Binding(get: { kind }, set: { version.setKind($0, of: section) })) {
                    ForEach(SongSectionKind.allCases, id: \.self) { Text($0.localizedName).tag($0) }
                }
                .pickerStyle(.inline)
            } label: { MenuLabel(name).font(.system(size: 13, weight: .semibold)) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help(String(localized: "What kind of part it is", comment: "Tooltip"))
            // The slides name the parts themselves, in the app's language,
            // unless told not to. A name of its own still goes into the files.
            if kind == .other || !songSectionLabelsInAppLanguage || isNaming {
                TextField(String(localized: "Etichetă", comment: "Field"), text: $section.label).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
            }
            Spacer(minLength: 0)
            Stepper(value: $section.repeatCount, in: 1...8) {
                Text(section.repeatCount == 1 ? String(localized: "Sung once", comment: "Of a part of a song, beside a stepper")
                     : String(localized: "Sung \(section.repeatCount) times", comment: "Of a part of a song, beside a stepper"))
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(section.repeatCount == 1 ? AnyShapeStyle(Palette.secondary) : AnyShapeStyle(.primary))
            }
                .fixedSize()
                .help(String(localized: "De câte ori se cântă", comment: "Tooltip"))
            Image(systemName: "line.3.horizontal").foregroundStyle(Palette.secondary).frame(width: 24, height: 24).contentShape(.rect)
                .draggable(DraggedSection(id: section.id))
                .help(String(localized: "Trage pentru reordonare", comment: "Tooltip"))
            MoreMenu { actions }
        }
        .frame(height: 28)
    }

    @ViewBuilder private var actions: some View {
        let sorted = version.sortedSections, index = sorted.firstIndex { $0.id == section.id } ?? 0
        if !version.playOrder.contains(section.sectionKey) {
            Button(String(localized: "Add to the order", comment: "Menu — a part of the song, once more"), systemImage: "text.append") { version.playOrder += [section.sectionKey] }
        }
        Button(String(localized: "Mută în sus", comment: "Menu"), systemImage: "arrow.up") { version.move(section, to: sorted[index - 1]) }.disabled(index == 0)
        Button(String(localized: "Mută în jos", comment: "Menu"), systemImage: "arrow.down") { version.move(section, to: sorted[index + 1]) }.disabled(index >= sorted.count - 1)
        Button(String(localized: "Duplicate", comment: "Menu"), systemImage: "plus.square.on.square") { session.duplicate(section) }
        if kind != .other, songSectionLabelsInAppLanguage {
            Toggle(String(localized: "Own name for files", comment: "Menu — of a part of a song: a field for its name"), systemImage: "character.cursor.ibeam", isOn: $isNaming)
        }
        if let writeChords {
            Button(String(localized: "Read brackets as chords", comment: "Menu — of a part of a song"), systemImage: "music.note", action: writeChords)
        }
        Divider()
        Button(String(localized: "Delete “\(name)”", comment: "Menu — a part of a song"), systemImage: "trash", role: .destructive) { session.remove(section) }
    }

    /// As tall as its text: a field that scrolls inside a page that scrolls
    /// hides half of a long verse.
    private var words: some View {
        let font = Font.system(size: 15, design: showsChords ? .monospaced : .default)
        return Text(verbatim: text.wrappedValue + " ")
            .font(font).lineSpacing(5)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .topLeading)
            .padding(.horizontal, 5)
            .hidden()
            .overlay {
                TextEditor(text: text).font(font).lineSpacing(5).scrollDisabled(true).scrollContentBackground(.hidden)
                    .focused(typed, equals: section.id)
            }
            .padding(.vertical, 6).padding(.horizontal, 4)
            .background(.primary.opacity(0.045), in: .rect(cornerRadius: Corner.control, style: .continuous))
            .onAppear {
                guard session.sectionToType == section.id else { return }
                session.sectionToType = nil
                typed.wrappedValue = section.id
            }
    }

    /// The words as they are typed. Translations are not in the text, nor are
    /// the chords while they are hidden: they are carried over.
    private var text: Binding<String> {
        Binding(
            get: { showsChords ? songLinesToChordPro(section.lines) : section.plainText },
            set: { new in
                let lines = showsChords ? songChordProToLines(new) : new.components(separatedBy: "\n").map { SongLine(text: $0) }
                section.lines = SongLineEditing.merging(lines, into: section.lines, keepChords: !showsChords)
            })
    }
}
