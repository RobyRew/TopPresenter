//
//  SongsSettings.swift
//  TopPresenter
//
//  Song defaults + the operator's result-priority ladder.
//

import SwiftUI

struct SongsSettings: View {
    @Environment(SongPriorityStore.self) private var priority
    @Environment(SearchIndex.self) private var index

    @AppStorage("song_sectionLabelsInAppLanguage") private var labelsInAppLanguage = true
    @State private var asksToReset = false

    var body: some View {
        @Bindable var store = priority

        Section(String(localized: "Slide-uri", comment: "Settings section")) {
            SongSlideOptions()
            SettingToggle(String(localized: "Etichete de secțiune în limba aplicației", comment: "Setting — localized section labels"),
                          hint: String(localized: "Strofele se numerotează („2/4”) și refrenul își ia numele din limba aplicației, în loc de eticheta scrisă în fișierul importat.", comment: "Setting hint — localized section labels"),
                          isOn: $labelsInAppLanguage)
        }
        Section(String(localized: "Prioritatea rezultatelor", comment: "Settings section — result priority")) {
            SettingToggle(String(localized: "Ordonează rezultatele pe categorii", comment: "Setting label"),
                          hint: String(localized: "Când mai multe cântece se potrivesc la fel de bine cu ce ai căutat, ordinea de aici decide care apare primul. Categoriile se verifică de sus în jos; un cântec intră în prima categorie care i se potrivește.", comment: "Settings hint — result priority"),
                          isOn: $store.rules.isEnabled)
            if store.rules.isEnabled {
                ForEach(Array(store.rules.bands.enumerated()), id: \.element.id) { position, band in
                    bandEditor(position: position, band: band)
                }
                HStack {
                    Button(String(localized: "Adaugă categorie", comment: "Button"), systemImage: "plus") {
                        store.rules.bands.append(SongPriorityBand(name: String(localized: "Categorie nouă", comment: "New priority band"), facet: .songbook))
                    }
                    Spacer()
                    Button(String(localized: "Restabilește implicit", comment: "Button")) { asksToReset = true }
                        .disabled(store.rules.bands == SongPriorityRules.standard.bands)
                        .confirmationDialog(String(localized: "Revii la categoriile standard?", comment: "Confirmation title"), isPresented: $asksToReset) {
                            Button(String(localized: "Restabilește implicit", comment: "Button"), role: .destructive) { store.resetToStandard() }
                        } message: {
                            Text(String(localized: "Categoriile tale și valorile din ele se pierd.", comment: "Confirmation message"))
                        }
                }
            }
        }
    }

    /// The listed values belong to the facet the band had; kept, they would
    /// silently match nothing. Only when it is chosen here: going back to the
    /// standard bands changes it as well, and those come with their values.
    private func facet(of band: Binding<SongPriorityBand>) -> Binding<SongFacet> {
        Binding(get: { band.wrappedValue.facet }, set: { facet in
            guard facet != band.wrappedValue.facet else { return }
            var changed = band.wrappedValue
            changed.facet = facet
            changed.values = []
            band.wrappedValue = changed
        })
    }

    @ViewBuilder
    private func bandEditor(position: Int, band: SongPriorityBand) -> some View {
        @Bindable var store = priority
        let binding = Binding(
            get: { store.rules.bands.indices.contains(position) ? store.rules.bands[position] : band },
            set: { if store.rules.bands.indices.contains(position) { store.rules.bands[position] = $0 } })

        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                Picker(String(localized: "După", comment: "Picker — which song property a band groups by"),
                       selection: facet(of: binding)) {
                    ForEach(SongFacet.allCases) { facet in
                        Text(facet.localizedName).tag(facet)
                    }
                }
                Toggle(isOn: binding.restrictedToValues) {
                    Text(String(localized: "Doar valorile de mai jos", comment: "Toggle — restrict band to listed values"))
                }
                .toggleStyle(.checkbox)
                Text(binding.wrappedValue.restrictedToValues
                     ? String(localized: "Intră doar cântecele cu una dintre valorile listate.",
                              comment: "Hint — restricted band")
                     : String(localized: "Intră orice cântec care are această proprietate; cele listate trec în față.",
                              comment: "Hint — open band"))
                    .font(.caption).foregroundStyle(.secondary)

                valueList(binding)
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 8) {
                Text("\(position + 1).")
                    .font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                TextField(String(localized: "Nume", comment: "Rename field"), text: binding.name).labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                Text(binding.wrappedValue.facet.localizedName)
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Toggle(binding.wrappedValue.name, isOn: binding.isEnabled).labelsHidden().controlSize(.mini)
                orderButtons(isFirst: position == 0, isLast: position >= store.rules.bands.count - 1) { move(position, by: $0) } remove: {
                    store.rules.bands.remove(at: position)
                }
            }
        }
    }

    private func orderButtons(isFirst: Bool, isLast: Bool, move: @escaping (Int) -> Void, remove: @escaping () -> Void) -> some View {
        Group {
            Button(String(localized: "Mută în sus", comment: "Menu"), systemImage: "chevron.up") { move(-1) }
                .help(String(localized: "Mută în sus", comment: "Menu")).disabled(isFirst)
            Button(String(localized: "Mută în jos", comment: "Menu"), systemImage: "chevron.down") { move(1) }
                .help(String(localized: "Mută în jos", comment: "Menu")).disabled(isLast)
            Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash", role: .destructive) { remove() }
                .help(String(localized: "Elimină", comment: "Context menu"))
        }
        .labelStyle(.iconOnly).buttonStyle(.borderless)
    }

    @ViewBuilder
    private func valueList(_ band: Binding<SongPriorityBand>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(band.wrappedValue.values.enumerated()), id: \.offset) { i, value in
                HStack(spacing: 6) {
                    Text("\(i + 1)").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                        .frame(width: 16, alignment: .trailing)
                    Text(value).lineLimit(1)
                    Spacer()
                    orderButtons(isFirst: i == 0, isLast: i >= band.wrappedValue.values.count - 1) { swapValue(band, i, i + $0) } remove: {
                        band.wrappedValue.values.remove(at: i)
                    }
                }
                .font(.callout)
            }

            // Offered from the LIBRARY rather than typed: a book name that does
            // not match the songs exactly ranks nothing, and there is no way to
            // tell from the settings screen that it silently did nothing.
            let options = suggestions(for: band.wrappedValue.facet,
                                      excluding: Set(band.wrappedValue.values.map(searchFold)))
            Menu {
                if options.isEmpty {
                    Text(String(localized: "Nimic în bibliotecă", comment: "Empty value suggestions"))
                } else {
                    ForEach(options, id: \.self) { option in
                        Button(option) { band.wrappedValue.values.append(option) }
                    }
                }
            } label: {
                Label(String(localized: "Adaugă valoare", comment: "Button"), systemImage: "plus.circle")
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(options.isEmpty)
        }
        .padding(.leading, 4)
    }

    // MARK: Helpers

    private func move(_ position: Int, by delta: Int) {
        let target = position + delta
        guard priority.rules.bands.indices.contains(position),
              priority.rules.bands.indices.contains(target) else { return }
        priority.rules.bands.swapAt(position, target)
    }

    private func swapValue(_ band: Binding<SongPriorityBand>, _ a: Int, _ b: Int) {
        guard band.wrappedValue.values.indices.contains(a),
              band.wrappedValue.values.indices.contains(b) else { return }
        band.wrappedValue.values.swapAt(a, b)
    }

    /// The values this facet actually has in the library, most common first.
    ///
    /// Read off the search projections, so it costs no SwiftData work and shows
    /// exactly the strings ranking will compare against.
    ///
    /// Counted once per facet per index generation. Every open value list
    /// used to walk all 40 000 songs again on each keystroke in a band's name.
    private func suggestions(for facet: SongFacet, excluding taken: Set<String>) -> [String] {
        if suggestionCache.generation != index.songsGeneration {
            suggestionCache.generation = index.songsGeneration
            suggestionCache.ranked = [:]
        }
        let ranked: [(value: String, folded: String)]
        if let hit = suggestionCache.ranked[facet.rawValue] {
            ranked = hit
        } else {
            var counts: [String: Int] = [:]
            for entry in index.songs {
                let value = facet.value(of: entry)
                if !value.isEmpty { counts[value, default: 0] += 1 }
            }
            ranked = counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
                .map { ($0.key, searchFold($0.key)) }
            suggestionCache.ranked[facet.rawValue] = ranked
        }
        var out: [String] = []
        for item in ranked where !taken.contains(item.folded) {
            out.append(item.value)
            if out.count == 40 { break }
        }
        return out
    }

    /// Not observed: filling it must not re-render the tab.
    private final class SuggestionCache {
        var generation = -1
        var ranked: [String: [(value: String, folded: String)]] = [:]
    }
    @State private var suggestionCache = SuggestionCache()
}

/// How a song is cut into slides: here, and in the panel beside the songs,
/// where they are changed while people watch.
struct SongSlideOptions: View {
    @AppStorage("song_maxLinesPerSlide") private var maxLines = 6
    @AppStorage("song_bilingual") private var isBilingual = false
    @AppStorage("song_repeatBracket") private var bracket = "none"
    @AppStorage("song_repeatCount") private var count = "times"

    var body: some View {
        LabeledContent(String(localized: "Linii pe slide", comment: "Setting label")) {
            Stepper(value: $maxLines, in: 0...20) {
                Text(maxLines == 0 ? String(localized: "Nelimitat", comment: "Setting value") : "\(maxLines)").monospacedDigit()
            }
        }
        .help(String(localized: "Câte rânduri de versuri intră pe un slide înainte ca strofa să fie tăiată în două.", comment: "Setting hint — lines per slide"))
        Toggle(String(localized: "Linie de traducere (bilingv)", comment: "Setting label"), isOn: $isBilingual)
        Picker(String(localized: "Paranteze de repetare", comment: "Setting label"), selection: $bracket) {
            Text(String(localized: "Fără", comment: "Repeat style")).tag("none")
            Text(verbatim: "/: :/").tag("slash")
            Text(verbatim: "‖: :‖").tag("bar")
            Text(verbatim: "|: :|").tag("pipe")
        }
        Picker(String(localized: "Număr de repetări", comment: "Setting label"), selection: $count) {
            Text(String(localized: "Fără", comment: "Repeat count")).tag("none")
            Text(verbatim: "(×N)").tag("times")
            Text(verbatim: "bis/ter").tag("bister")
        }
    }
}
