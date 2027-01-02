//
//  SongFactsForm.swift
//  TopPresenter
//
//  What is known about a song besides its words.
//

import SwiftUI

struct SongFactsForm: View {
    let session: SongEditSession
    @Bindable var song: Song

    var body: some View {
        Form {
            Section {
                TextField(String(localized: "Titlu", comment: "Field"), text: $song.title)
                WordsField(String(localized: "Alte titluri", comment: "Field"), words: $song.titles)
            }
            if let version = session.version, let facts = session.factsVersion {
                if song.versions.count > 1 { ArrangementFields(session: session, version: version) }
                FactFields(facts: facts, title: song.title)
                    .disabled(!session.hasOwnFacts)
            }
            if !song.editLog.isEmpty {
                Section(String(localized: "Istoric modificări", comment: "Tooltip")) {
                    // The newest; an old song can have hundreds.
                    ForEach(Array(song.editLog.sorted { $0.date > $1.date }.prefix(40).enumerated()), id: \.offset) { _, entry in
                        LabeledContent(entry.summary) { Text(entry.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(Palette.secondary) }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
    }
}

/// What an arrangement is called and whether it has facts of its own.
private struct ArrangementFields: View {
    let session: SongEditSession
    @Bindable var version: SongVersion
    /// What is being typed: also "Versiunea 1" on the way to a longer name.
    @State private var typed: String?
    @FocusState private var isNaming

    /// Empty where nobody gave it a name: the number a file gave it is not the
    /// one in the menu above.
    private var name: Binding<String> {
        Binding(get: { typed ?? (version.isNamed ? version.name : "") },
                set: { new in
                    guard new != name.wrappedValue else { return }
                    typed = new
                    session.rename(version, to: new)
                })
    }

    var body: some View {
        Section {
            LabeledContent(String(localized: "Arrangement", comment: "Heading — which one of a song is edited")) { ArrangementMenu(session: session).frame(width: 240) }
            TextField(String(localized: "Numele versiunii", comment: "Field"), text: name, prompt: Text(version.shownName))
                .focused($isNaming)
                .onChange(of: isNaming) { typed = nil }
                .onChange(of: version.id) { typed = nil }
            if !session.isOriginal {
                Toggle(isOn: Binding(get: { version.overridesMetadata }, set: { session.setOwnFacts($0) })) {
                    Text(String(localized: "Date proprii pentru versiune", comment: "Toggle"))
                    Text(String(localized: "Fără ele sunt cele ale versiunii originale.", comment: "Hint under the toggle „Date proprii pentru versiune”"))
                }
                // Said of this arrangement alone, as its fingerings are. With
                // facts of its own they are in the form below.
                if !version.overridesMetadata, !version.notes.isEmpty {
                    LabeledContent(String(localized: "Notes", comment: "Form label")) { MultilineField(text: $version.notes) }
                }
            }
        }
    }
}

private struct FactFields: View {
    @Bindable var facts: SongVersion
    let title: String

    var body: some View {
        Section {
            TextField(String(localized: "Titlu pe ecran", comment: "Field — title shown on the output"), text: $facts.displayTitle, prompt: Text(title))
            TextField(String(localized: "Autor", comment: "Field"), text: $facts.author)
            TextField(String(localized: "Versuri de", comment: "Field"), text: $facts.authorWords)
            TextField(String(localized: "Muzica de", comment: "Field"), text: $facts.authorMusic)
            TextField(String(localized: "Traducere de", comment: "Field"), text: $facts.authorTranslation)
            TextField(String(localized: "Copyright", comment: "Field"), text: $facts.copyright)
            TextField(String(localized: "CCLI", comment: "Field"), text: $facts.ccliNumber)
        }
        Section {
            LabeledContent(String(localized: "Carte de cântări", comment: "Field")) { SongbookChooser(selection: $facts.songbookName) }
            TextField(String(localized: "Nr. carte", comment: "Field"), text: $facts.songbookNumber)
            TextField(String(localized: "Limbă", comment: "Field"), text: $facts.language)
            TextField(String(localized: "Stil", comment: "Field"), text: $facts.style)
            WordsField(String(localized: "Topics", comment: "Field — what a song is about"), words: $facts.themes)
        }
        Section {
            TextField(String(localized: "Ton", comment: "Field"), text: $facts.key)
            Stepper(value: $facts.capo, in: 0...11) {
                LabeledContent(String(localized: "Capo", comment: "Field — guitar capo")) { Text(facts.capo == 0 ? "—" : "\(facts.capo)").monospacedDigit() }
            }
            TextField(String(localized: "Tempo", comment: "Field"), text: $facts.tempo)
            TextField(String(localized: "Măsură", comment: "Field — time signature"), text: $facts.timeSignature, prompt: Text(verbatim: "4/4"))
            Picker(String(localized: "Repetare", comment: "Field"), selection: $facts.repeatStyle) {
                Text(String(localized: "Implicit", comment: "Option")).tag("")
                Text(String(localized: "Fără", comment: "Option")).tag("none")
                Text(verbatim: "/: :/").tag("slash")
                Text(verbatim: "‖: :‖").tag("bar")
                Text(verbatim: "|: :|").tag("pipe")
                Text(verbatim: "(×N)").tag("times")
                Text(verbatim: "bis/ter").tag("bister")
            }
            .help(String(localized: "Cum se scrie pe ecran că o strofă se repetă", comment: "Tooltip"))
        }
        Section {
            LabeledContent(String(localized: "Notes", comment: "Form label")) { MultilineField(text: $facts.notes) }
        }
    }
}

/// Several words or titles in one field, separated by commas. The text is kept
/// here while it is typed: written through the list at every key, a comma went
/// away as soon as it was there.
private struct WordsField: View {
    let label: String
    @Binding var words: [String]
    @State private var text = ""

    init(_ label: String, words: Binding<[String]>) {
        self.label = label
        _words = words
    }

    var body: some View {
        TextField(label, text: $text, prompt: Text(String(localized: "separate prin virgulă", comment: "Hint")))
            // Only what was typed: an entry with a comma in it reads as two, and
            // showing it was enough to take it apart.
            .onChange(of: text) { if text != words.joined(separator: ", "), parsed != words { words = parsed } }
            .onChange(of: words, initial: true) { if parsed != words { text = words.joined(separator: ", ") } }
    }

    private var parsed: [String] {
        text.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
