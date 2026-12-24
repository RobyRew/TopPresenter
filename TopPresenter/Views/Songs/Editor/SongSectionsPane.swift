//
//  SongSectionsPane.swift
//  TopPresenter
//
//  The words of an arrangement: its slides as they will be shown, the order
//  they are sung in and a card for each section.
//

import SwiftUI
import UniformTypeIdentifiers

struct SongSectionsPane: View {
    @Bindable var session: SongEditSession
    @State private var showsChords = false
    /// Sections that opened without chords and with brackets in their words.
    /// Chords in another section made a chord of "[x2]" at the first key typed
    /// here, and it was gone from the slide.
    @State private var literal: Set<UUID> = []
    @State private var showsOrder = false
    @FocusState private var typed: UUID?

    var body: some View {
        if let version = session.version {
            let slides = SongSlideCache.slides(for: session.song, version: version)
            VStack(spacing: 0) {
                SongSlideStrip(slides: slides, current: session.section?.sectionKey) { key in
                    session.sectionID = version.sections.first { $0.sectionKey == key }?.id
                }
                Divider()
                bar(version)
                Divider()
                cards(version, labels: Dictionary(slides.map { ($0.sectionKey, $0.label) }, uniquingKeysWith: { first, _ in first }))
            }
            .onChange(of: version.id, initial: true) {
                showsChords = version.sections.contains(where: \.hasChords)
                literal = Set(version.sections.filter { !$0.hasChords && $0.plainText.contains("[") }.map(\.id))
            }
            .onChange(of: typed) { if let typed { session.sectionID = typed } }
        } else {
            ContentUnavailableView(String(localized: "Nicio versiune", comment: "Empty"), systemImage: "music.note")
        }
    }

    private func bar(_ version: SongVersion) -> some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(SongSectionKind.allCases, id: \.self) { kind in Button(kind.localizedName) { session.addSection(kind) } }
            } label: {
                Label(String(localized: "Adaugă strofă", comment: "Button"), systemImage: "plus")
            } primaryAction: {
                session.addSection(.verse)
            }
            .fixedSize()
            Button(String(localized: "Ordinea", comment: "Button — in which order the sections are sung"), systemImage: "list.number") { showsOrder = true }
                .help(String(localized: "Ordinea în care se cântă strofele, cu refrenul de câte ori e nevoie", comment: "Tooltip"))
                .popover(isPresented: $showsOrder, arrowEdge: .bottom) { SongPlayOrder(version: version) }
            Spacer()
            Toggle(String(localized: "Acorduri", comment: "Toggle — chords in the song editor"), systemImage: "guitars",
                   isOn: Binding(get: { showsChords }, set: { showsChords = $0; literal = [] }))
                .toggleStyle(.button)
                .help(String(localized: "Scrie acordurile între paranteze: [G]Mare ești [D]Tu", comment: "Hint"))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func cards(_ version: SongVersion, labels: [String: String]) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(version.sortedSections) { section in
                        SongSectionCard(section: section, version: version, session: session, label: labels[section.sectionKey] ?? section.label,
                                        showsChords: showsChords && !literal.contains(section.id), typed: $typed)
                    }
                }
                .padding(12)
                .motion(Motion.standard, value: version.sortedSections.map(\.id))
            }
            .overlay {
                if version.sections.isEmpty {
                    ContentUnavailableView(String(localized: "Nicio strofă", comment: "Empty"), systemImage: "text.alignleft",
                                           description: Text(String(localized: "Adaugă una cu butonul de sus.", comment: "Empty — a section of a song")))
                }
            }
            .onAppear { scroll.scrollTo(session.sectionID, anchor: .center) }
            .onChange(of: session.sectionID) { _, id in withAnimation(Motion.standard) { scroll.scrollTo(id) } }
        }
    }
}

/// The slides the words make, live. A click goes to the section.
private struct SongSlideStrip: View {
    let slides: [SongSlide]
    let current: String?
    let choose: (String) -> Void

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(slides) { slide in
                        SongSlideThumbnail(slide: slide, isSelected: slide.sectionKey == current, show: nil)
                            .frame(width: 168)
                            .onTapGesture { choose(slide.sectionKey) }
                    }
                }
                .padding(12)
            }
            .scrollIndicators(.never)
            .frame(height: 146)
            .onChange(of: current, initial: true) { _, key in
                withAnimation(Motion.standard) { scroll.scrollTo(slides.first { $0.sectionKey == key }?.id) }
            }
        }
    }
}

private extension SongSection {
    var hasChords: Bool { lines.contains { !$0.chords.isEmpty } }
}

/// What the handle of a card drags. Of a type of its own: as plain text, its
/// id was put into the words of whichever verse it was let go over.
private struct DraggedSection: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "com.robyrew.toppresenter.song-section"))
    }
}

private struct SongSectionCard: View {
    @Bindable var section: SongSection
    let version: SongVersion
    let session: SongEditSession
    /// What the slides of the section are called.
    let label: String
    let showsChords: Bool
    var typed: FocusState<UUID?>.Binding
    @State private var isTarget = false

    private var kind: SongSectionKind { .classify(section.type) }
    private var isCurrent: Bool { session.section?.id == section.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            words
        }
        .padding(10)
        .padding(.leading, 4)
        .background(isCurrent ? AnyShapeStyle(kind.color.opacity(0.10)) : AnyShapeStyle(.quaternary.opacity(0.4)), in: shape)
        .overlay(alignment: .leading) { Capsule().fill(kind.color).frame(width: 3).padding(.vertical, 10).padding(.leading, 4) }
        .overlay { shape.strokeBorder(isTarget ? appHighlight : isCurrent ? kind.color : .clear, lineWidth: isTarget ? 2 : 1) }
        .contentShape(shape)
        .onTapGesture { typed.wrappedValue = section.id }
        .dropDestination(for: DraggedSection.self) { dropped, _ in
            guard let moved = version.sections.first(where: { $0.id == dropped.first?.id }) else { return false }
            version.move(moved, to: section)
            return true
        } isTargeted: { isTarget = $0 }
        .motion(Motion.quick, value: isCurrent)
        .motion(Motion.quick, value: isTarget)
        .contextMenu { actions }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.card, style: .continuous) }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                .draggable(DraggedSection(id: section.id))
                .help(String(localized: "Trage pentru reordonare", comment: "Tooltip"))
            Picker(String(localized: "Tip", comment: "Kind of a song section"), selection: Binding(get: { kind }, set: { version.setKind($0, of: section) })) {
                ForEach(SongSectionKind.allCases, id: \.self) { Text($0.localizedName).tag($0) }
            }
            .labelsHidden().fixedSize()
            // The slides name the sections themselves, in the app's language,
            // unless told not to: a field for it then would change nothing.
            if kind == .other || !songSectionLabelsInAppLanguage {
                TextField(String(localized: "Etichetă", comment: "Field"), text: $section.label).frame(maxWidth: 180)
            } else {
                Text(label).foregroundStyle(.secondary)
            }
            Spacer()
            Stepper(value: $section.repeatCount, in: 1...8) { Text(verbatim: "×\(section.repeatCount)").monospacedDigit() }
                .fixedSize()
                .help(String(localized: "De câte ori se cântă", comment: "Tooltip"))
            Menu(String(localized: "Mai multe", comment: "Menu button"), systemImage: "ellipsis.circle") { actions }
                .menuStyle(.button).buttonStyle(.borderless).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
        }
        .controlSize(.small)
    }

    @ViewBuilder private var actions: some View {
        let sorted = version.sortedSections
        let index = sorted.firstIndex { $0.id == section.id } ?? 0
        Button(String(localized: "Mută în sus", comment: "Menu"), systemImage: "arrow.up") { version.move(section, to: sorted[index - 1]) }.disabled(index == 0)
        Button(String(localized: "Mută în jos", comment: "Menu"), systemImage: "arrow.down") { version.move(section, to: sorted[index + 1]) }
            .disabled(index >= sorted.count - 1)
        Button(String(localized: "Duplică strofa", comment: "Tooltip"), systemImage: "plus.square.on.square") { session.duplicate(section) }
        Divider()
        Button(String(localized: "Șterge strofa", comment: "Menu"), systemImage: "trash", role: .destructive) { session.remove(section) }
    }

    /// As tall as its text: a field that scrolls inside a page that scrolls
    /// hides half of a long verse.
    private var words: some View {
        let font: Font = showsChords ? .body.monospaced() : .body
        return Text(verbatim: text.wrappedValue + " ")
            .font(font)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            .padding(.horizontal, 5)
            .hidden()
            .overlay {
                TextEditor(text: text).font(font).scrollDisabled(true).scrollContentBackground(.hidden)
                    .focused(typed, equals: section.id)
            }
            .padding(6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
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

/// The order an arrangement is sung in, where a chorus can come after each
/// verse. It could only be imported; what was typed here showed the sections
/// one after the other, and the file's own order stayed hidden.
private struct SongPlayOrder: View {
    let version: SongVersion

    private struct Step: Identifiable { let id = UUID(); let key: String }
    @State private var steps: [Step] = []

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(steps) { step in
                    let section = version.sections.first { $0.sectionKey == step.key }
                    HStack(spacing: 8) {
                        Circle().fill(songTypeColor(section?.type ?? "")).frame(width: 7, height: 7)
                        Text(section.map(name) ?? step.key).lineLimit(1)
                        Spacer()
                        Button(String(localized: "Scoate din ordine", comment: "Tooltip — of a step in the play order"), systemImage: "minus.circle") {
                            steps.removeAll { $0.id == step.id }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                        .disabled(steps.count == 1)
                    }
                }
                .onMove { steps.move(fromOffsets: $0, toOffset: $1) }
            }
            Divider()
            HStack {
                Menu(String(localized: "Adaugă", comment: "Button"), systemImage: "plus") {
                    ForEach(version.sortedSections) { section in Button(name(section)) { steps.append(Step(key: section.sectionKey)) } }
                }
                .fixedSize()
                Spacer()
                Button(String(localized: "O dată fiecare", comment: "Button — each section once, in the order they are listed")) { load(version.sortedSections.map(\.sectionKey)) }
                    .disabled(steps.map(\.key) == version.sortedSections.map(\.sectionKey))
            }
            .padding(10)
        }
        .frame(width: 280, height: 340)
        .onAppear { load(version.playOrder) }
        // Not when it is only shown: an imported order that lists every section
        // once would be stored in another form, as a change nobody made.
        .onChange(of: steps.map(\.key)) { _, keys in if !keys.isEmpty, keys != version.playOrder { version.playOrder = keys } }
    }

    private func load(_ keys: [String]) { steps = keys.map { Step(key: $0) } }

    /// By its kind and its first line: two verses are told apart by that.
    private func name(_ section: SongSection) -> String {
        let line = section.plainText.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.isEmpty ? songTypeLabel(section.type) : "\(songTypeLabel(section.type)) · \(line)"
    }
}
