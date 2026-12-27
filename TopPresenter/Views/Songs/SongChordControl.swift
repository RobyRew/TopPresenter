//
//  SongChordControl.swift
//  TopPresenter
//
//  The key a song with chords is played in, and the capo. DISPLAY-ONLY: it never edits the stored song — it drives
//  PresentationManager's ephemeral chord state (transpose semitones + capo), which
//  the chords casetá renders live on the output. Surfaces capo suggestions and the
//  recommended keys captured from the scrapers' `_extensions`.
//

import SwiftUI

struct SongChordControl: View {
    let song: Song
    let version: SongVersion?

    @Environment(PresentationManager.self) private var pm
    @State private var showPopover = false

    // MARK: Derived state

    private var songKey: String { song.chordKey }
    private var originalKey: String {
        if let key = song.facts(of: version)?.key, !key.isEmpty { return key }
        return song.key
    }
    private var semitones: Int { pm.chordSetting(for: songKey).semitones }
    private var capo: Int { pm.chordSetting(for: songKey).capo }

    private var soundingKey: String {
        guard !originalKey.isEmpty else { return "" }
        return ChordTransposer.transpose(originalKey, by: semitones,
                                         preferFlats: ChordTransposer.preferFlats(forKey: originalKey))
    }
    private var shapeKey: String {
        guard !soundingKey.isEmpty, capo > 0 else { return soundingKey }
        return ChordTransposer.transpose(soundingKey, by: -capo, preferFlats: ChordTransposer.preferFlats(forKey: soundingKey))
    }
    private var recommendedKeys: [String] {
        ChordTransposer.recommendedKeys(fromExtensionsJSON: song.extensionsJSON)
    }

    // MARK: Mutations (all pinned to this song)

    private func bump(_ delta: Int) {
        pm.setChordTranspose(semitones: semitones + delta, forSongKey: songKey)
    }
    private func setSounding(_ key: String) {
        let base = originalKey.isEmpty ? "C" : originalKey
        var s = ChordTransposer.semitones(fromKey: base, toKey: key)
        if s > 6 { s -= 12 }   // pick the nearer direction
        pm.setChordTranspose(semitones: s, forSongKey: songKey)
    }
    private var capoBinding: Binding<Int> {
        Binding(get: { capo }, set: { pm.setChordTranspose(capo: $0, forSongKey: songKey) })
    }
    private var chordsVisibleBinding: Binding<Bool> {
        Binding(get: { pm.isSectionVisible(.chords, in: "song") },
                set: { pm.setSectionVisible($0, for: .chords, in: "song") })
    }

    // MARK: Body

    var body: some View {
        Button { showPopover = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "guitars").foregroundStyle(isChanged ? AnyShapeStyle(appAccent) : AnyShapeStyle(.primary))
                Text(chipLabel)
            }
        }
        .help(String(localized: "Acorduri și transpunere", comment: "Tooltip"))
        .popover(isPresented: $showPopover, arrowEdge: .bottom) { popover }
    }

    private var isChanged: Bool { semitones != 0 || capo > 0 }

    private var chipLabel: String {
        var s = soundingKey.isEmpty ? String(localized: "Acorduri", comment: "Chords chip") : soundingKey
        if semitones != 0 { s += String(format: " (%+d)", semitones) }
        if capo > 0 { s += " · Capo \(capo)" }
        return s
    }

    // MARK: Popover

    private var popover: some View {
        PopoverFrame(title: String(localized: "Acorduri", comment: "Popover title")) {
            HStack(spacing: 12) {
                step(String(localized: "Un semiton mai jos", comment: "Transpose button"), "minus", by: -1).disabled(semitones <= -11)
                VStack(spacing: 2) {
                    Text(soundingKey.isEmpty ? "—" : soundingKey).font(.system(size: 24, weight: .bold))
                    Text(String(format: "%+d", semitones) + " " + String(localized: "semitonuri", comment: "semitones"))
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.secondary)
                }
                .frame(maxWidth: .infinity)
                step(String(localized: "Un semiton mai sus", comment: "Transpose button"), "plus", by: 1).disabled(semitones >= 11)
            }
            .padding(12)
            .background(Palette.raised, in: .rect(cornerRadius: Corner.card, style: .continuous))

            VStack(spacing: 4) {
                if !originalKey.isEmpty {
                    SettingRow(title: String(localized: "Ton original", comment: "Original key")) { Text(originalKey).fontWeight(.semibold) }
                    SettingRow(title: String(localized: "Tonul de acum", comment: "Chords — the key it is played in now")) {
                        // The minor ones for a song in minor: "D" over a song in
                        // Am made it Dm. The key it is in is spelled as above.
                        let wheel = ChordTransposer.isMinor(originalKey) ? ChordTransposer.minorWheel : ChordTransposer.keyWheel
                        let now = wheel.first { ChordTransposer.pitchClass(of: $0) == ChordTransposer.pitchClass(of: soundingKey) } ?? soundingKey
                        Picker(String(localized: "Tonul de acum", comment: "Chords — the key it is played in now"), selection: Binding(get: { now }, set: { setSounding($0) })) {
                            // Written in a way that is none of the wheel: "Hm".
                            if !wheel.contains(now) { Text(now).tag(now) }
                            ForEach(wheel, id: \.self) { Text($0 == now ? soundingKey : $0).tag($0) }
                        }
                        .fixedSize()
                    }
                }
                SettingRow(title: String(localized: "Capo", comment: "Capo")) {
                    HStack(spacing: 8) {
                        if capo > 0, !shapeKey.isEmpty {
                            Text(String(localized: "forme în \(shapeKey)", comment: "shapes in key")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                        }
                        Text("\(capo)").fontWeight(.semibold).monospacedDigit()
                        Stepper(String(localized: "Capo", comment: "Capo"), value: capoBinding, in: 0...11)
                    }
                }
                SettingRow(title: String(localized: "Arată acordurile pe ecran", comment: "Show chords on output")) {
                    Toggle(String(localized: "Arată acordurile pe ecran", comment: "Show chords on output"), isOn: chordsVisibleBinding).toggleStyle(.switch).controlSize(.small)
                }
            }

            if !soundingKey.isEmpty {
                let suggestions = ChordTransposer.capoSuggestions(forSoundingKey: soundingKey)
                if !suggestions.isEmpty {
                    chipRow(String(localized: "Capo sugerat", comment: "Suggested capo"),
                            items: suggestions.map { s in (label: "\(s.capo) · \(s.shapeKey)", isOn: s.capo == capo, action: { capoBinding.wrappedValue = s.capo }) })
                }
            }
            if !recommendedKeys.isEmpty {
                chipRow(String(localized: "Tonalități recomandate", comment: "Recommended keys"),
                        items: recommendedKeys.map { k in (label: k, isOn: ChordTransposer.pitchClass(of: k) == ChordTransposer.pitchClass(of: soundingKey), action: { setSounding(k) }) })
            }
            Text(String(localized: "Doar afișare — nu modifică acordurile salvate.", comment: "Display-only note"))
                .font(.system(size: 12)).foregroundStyle(Palette.secondary)
        } corner: {
            if isChanged {
                Button(String(localized: "Resetează", comment: "Reset transpose")) { pm.setChordTranspose(semitones: 0, capo: 0, forSongKey: songKey) }.buttonStyle(.quiet)
            }
        }
    }

    private func step(_ title: String, _ systemImage: String, by delta: Int) -> some View {
        Button(title, systemImage: systemImage) { bump(delta) }.labelStyle(.iconOnly).buttonStyle(.smallTile).help(title)
    }

    private func chipRow(_ title: String, items: [(label: String, isOn: Bool, action: () -> Void)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12)).foregroundStyle(Palette.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        Button(item.label, action: item.action).buttonStyle(.tile(isOn: item.isOn))
                    }
                }
            }
        }
    }
}
