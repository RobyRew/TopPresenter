//
//  SongsSettings.swift
//  TopPresenter
//
//  Song defaults + the operator's result-priority ladder.
//

import SwiftUI

struct SongsSettings: View {
    @Environment(SongPriorityStore.self) private var priority

    @State private var asksToReset = false

    var body: some View {
        @Bindable var store = priority

        Section(String(localized: "Slide-uri", comment: "Settings section")) {
            SongSlideOptions()
            PartWordsRow()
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
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)

                valueList(binding)
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 8) {
                Text("\(position + 1).")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.secondary)
                TextField(String(localized: "Nume", comment: "Rename field"), text: binding.name).labelsHidden().textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                Text(binding.wrappedValue.facet.localizedName)
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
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
        .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Palette.secondary)
    }

    @ViewBuilder
    private func valueList(_ band: Binding<SongPriorityBand>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(band.wrappedValue.values.enumerated()), id: \.offset) { i, value in
                HStack(spacing: 6) {
                    Text("\(i + 1)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.secondary)
                        .frame(width: 16, alignment: .trailing)
                    Text(band.wrappedValue.facet.label(for: value)).lineLimit(1)
                    Spacer()
                    orderButtons(isFirst: i == 0, isLast: i >= band.wrappedValue.values.count - 1) { swapValue(band, i, i + $0) } remove: {
                        band.wrappedValue.values.remove(at: i)
                    }
                }
                .font(.system(size: 13))
            }

            ValueMenu(band: band)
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
}

/// "Refren" over a Romanian song and "Chorus" over an English one.
private struct PartWordsRow: View {
    @AppStorage(TextSettings.partWords) private var chosen = ""

    var body: some View {
        // Nothing chosen: what the switch of the earlier versions says.
        Picker(selection: Binding(get: { SongPartWords(rawValue: chosen) ?? .current }, set: { chosen = $0.rawValue })) {
            Text(String(localized: "In the song's language", comment: "Setting value — the parts of a song")).tag(SongPartWords.song)
            Text(String(localized: "In the app's language", comment: "Setting value — the parts of a song")).tag(SongPartWords.app)
            Text(String(localized: "As the song itself says", comment: "Setting value — the parts of a song")).tag(SongPartWords.file)
        } label: {
            Text(String(localized: "Verse and chorus are named", comment: "Setting — in which language the slides name the parts of a song"))
            Text(String(localized: "How a box writes them, “2/4” or “Verse 2”, is chosen in the look editor.", comment: "Setting hint — the parts of a song"))
        }
    }
}

/// Offered from the LIBRARY rather than typed: a book name that does not match
/// the songs exactly ranks nothing, and there is no way to tell from the settings
/// screen that it silently did nothing.
private struct ValueMenu: View {
    @Binding var band: SongPriorityBand
    @Environment(SearchIndex.self) private var index
    @State private var counted: (facet: SongFacet, values: [(value: String, folded: String)])?

    private struct Wanted: Equatable { let facet: SongFacet, generation: Int }

    private var options: [String] {
        guard let counted, counted.facet == band.facet else { return [] }
        let taken = Set(band.values.map(searchFold))
        return counted.values.lazy.filter { !taken.contains($0.folded) }.prefix(40).map(\.value)
    }

    var body: some View {
        let options = options
        Menu {
            ForEach(options, id: \.self) { option in
                Button(band.facet.label(for: option)) { band.values.append(option) }
            }
        } label: {
            Label(String(localized: "Adaugă valoare", comment: "Button"), systemImage: "plus.circle")
                .font(.system(size: 12))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        // Not counted yet, or every one is in the list.
        .disabled(options.isEmpty)
        .task(id: Wanted(facet: band.facet, generation: index.songsGeneration)) {
            let facet = band.facet, values = await facet.ranked(in: index.songs)
            if !Task.isCancelled { counted = (facet, values) }
        }
    }
}
