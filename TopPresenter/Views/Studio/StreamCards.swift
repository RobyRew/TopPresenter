//
//  StreamCards.swift
//  TopPresenter
//
//  The destinations of the stream, each with how it is doing: how fast the
//  line is, how good, how many watch. The one that is chosen shows all that is
//  known of it.
//

import SwiftUI

/// What the page is about: one platform with its chat, or nil for all of them.
struct LiveFocus: Hashable {
    var platform: StreamPlatform
    /// Of two channels at the same platform.
    var destination: StreamDestination.ID?
}

struct StreamCards: View {
    @Binding var focus: LiveFocus?
    @Environment(StreamStudio.self) private var studio
    @State private var edited: StreamDestination?

    var body: some View {
        let destinations = studio.broadcast.destinations
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(String(localized: "Destinations", comment: "Heading — where the stream goes")).font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 8)
                add.menuStyle(.button).buttonStyle(.smallTile).menuIndicator(.hidden).fixedSize()
            }
            // How many it was at most is read when it is over.
            if studio.audience.viewers != nil || studio.audience.most > 0 { AudienceCard(isChosen: focus == nil) { focus = nil } }
            ForEach(destinations) { destination in
                DestinationCard(destination: destination, isFirst: destinations.first { $0.platform == destination.platform }?.id == destination.id, isChosen: isChosen(destination)) {
                    focus = isChosen(destination) ? nil : LiveFocus(platform: destination.platform, destination: destination.id)
                } edit: { edited = destination }
            }
            if destinations.isEmpty { nothing }
            if !studio.broadcast.ready.isEmpty {
                // Half as much again: what YouTube advises at the least.
                let needed = (Double(studio.broadcast.upload) * 1.5 / 1_000_000).rounded(.up)
                Text(String(localized: "Together they need an upload of \(needed.formatted()) Mbit/s.", comment: "Beside the heading of the destinations"))
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(item: $edited) { DestinationEditor($0) }
    }

    private var add: some View {
        Menu {
            ForEach(StreamPlatform.allCases, id: \.self) { platform in Button(platform.name) { edited = StreamDestination(platform) } }
        } label: { Label(String(localized: "Add a destination", comment: "Button"), systemImage: "plus") }
    }

    private var nothing: some View {
        Text(String(localized: "YouTube, Facebook, Twitch and others, as many at once as the internet carries. Each needs its stream key once.", comment: "In place of the destinations of the stream"))
            .font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .overlay { RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4])) }
    }

    private func isChosen(_ destination: StreamDestination) -> Bool {
        guard let focus, focus.platform == destination.platform else { return false }
        return focus.destination.map { $0 == destination.id } ?? (studio.broadcast.destinations.first { $0.platform == destination.platform }?.id == destination.id)
    }
}

private extension View {
    func liveCard(_ isChosen: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        return padding(14).background(Palette.raised, in: shape).overlay { shape.strokeBorder(isChosen ? Palette.ink : Palette.hairline, lineWidth: isChosen ? 1.5 : 1) }.contentShape(shape)
    }
}

/// A number with what it is under it.
struct LiveNumber: View {
    let value: String
    let name: String
    var isWarning = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(isWarning ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(.primary)).lineLimit(1).minimumScaleFactor(0.8)
            Text(name).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// All who watch, wherever they do.
private struct AudienceCard: View {
    let isChosen: Bool
    let choose: () -> Void
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let audience = studio.audience
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "All platforms", comment: "Heading of a card")).font(.system(size: 13, weight: .semibold))
            HStack(spacing: 12) {
                if let viewers = audience.viewers { LiveNumber(value: viewers.formatted(), name: String(localized: "watching now", comment: "Under a number of viewers")) }
                if audience.most > 0 { LiveNumber(value: audience.most.formatted(), name: String(localized: "at most", comment: "Under the highest number of viewers")) }
            }
            if isChosen, audience.samples.count > 2 { LiveGraph(samples: audience.samples) { Int($0.rounded()).formatted() }.frame(height: 110) }
        }
        // No ring for "all": that is how it is when nothing was chosen.
        .liveCard(false)
        .onTapGesture(perform: choose)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}

private struct DestinationCard: View {
    let destination: StreamDestination
    /// Of its platform: the account belongs to one channel only.
    let isFirst: Bool
    let isChosen: Bool
    let choose: () -> Void
    let edit: () -> Void
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @Environment(\.openURL) private var openURL
    @State private var asksToRemove = false
    @State private var asksToEnd = false

    var body: some View {
        let broadcast = studio.broadcast, state = broadcast.state(destination.id), line = broadcast.lines[destination.id], count = isFirst ? studio.audience.counts[destination.platform] : nil
        VStack(alignment: .leading, spacing: 12) {
            head(state)
            // A number is there once it is known, and not any more when nothing
            // is sent: "Good connection" stood beside "Off".
            let isMeasured = line?.samples.isEmpty == false && state == .live
            if isMeasured || count?.numbers.viewers != nil {
                HStack(spacing: 10) {
                    // Many platforms never tell it: a dash there said nothing.
                    if let viewers = count?.numbers.viewers { LiveNumber(value: viewers.formatted(), name: String(localized: "watching", comment: "Under a number of viewers")) }
                    if let line, isMeasured {
                        LiveNumber(value: (line.speed / 1_000_000).formatted(.number.precision(.fractionLength(1))), name: "Mbit/s", isWarning: line.grade == .poor)
                        LineQuality(grade: line.grade).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            if let words = warning(state, line) {
                Label(words, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true)
            }
            if isChosen { more(line, count) } else if let line, state == .live, line.samples.count > 2 { graph(line, isSmall: true).frame(height: 28) }
        }
        .liveCard(isChosen)
        .onTapGesture(perform: choose)
        .accessibilityElement(children: .contain)
        .confirmationDialog(String(localized: "Remove “\(destination.name)”?", comment: "Dialog title — a destination of the stream"), isPresented: $asksToRemove) {
            Button(String(localized: "Elimină", comment: "Context menu"), role: .destructive) { broadcast.remove(destination.id) }
        } message: { Text(String(localized: "Its stream key is taken out of the keychain of this Mac.", comment: "Dialog message")) }
    }

    private func head(_ state: Broadcast.State) -> some View {
        let broadcast = studio.broadcast
        return HStack(spacing: 10) {
            Toggle(destination.name, isOn: Binding(get: { state.isTrying || (!broadcast.isOnAir && destination.isOn) }, set: { turn($0) }))
                .toggleStyle(.switch).controlSize(.small).labelsHidden()
                .disabled(broadcast.missing(destination) != nil && !state.isTrying)
                .confirmationDialog(String(localized: "End the stream on \(destination.name)?", comment: "Dialog title — one destination of the stream"), isPresented: $asksToEnd) {
                    Button(String(localized: "End it there", comment: "Dialog button — one destination of the stream"), role: .destructive) { end() }
                } message: { Text(String(localized: "Whoever watches there sees the end. The others go on.", comment: "Dialog message — one destination of the stream")) }
            VStack(alignment: .leading, spacing: 1) {
                Button(action: choose) { Text(destination.name).font(.system(size: 13, weight: .semibold)).lineLimit(1) }.buttonStyle(.plain)
                HStack(spacing: 5) {
                    Circle().fill(state == .live ? Palette.live : state.isTrying ? Palette.warning : Palette.secondary.opacity(0.6)).frame(width: 6, height: 6)
                    Text(words(state)).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Menu {
                Button(String(localized: "Editează", comment: "Button"), systemImage: "pencil", action: edit)
                if let page = destination.platform.keyPage { Button(String(localized: "Open its page", comment: "Menu — the page of a platform"), systemImage: "safari") { openURL(page) } }
                Divider()
                Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "trash", role: .destructive) { asksToRemove = true }
            } label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
                .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
        }
    }

    // MARK: - All that is known

    @ViewBuilder private func more(_ line: LineStatistics?, _ count: Audience.Count?) -> some View {
        if let line, line.samples.count > 2 {
            VStack(alignment: .leading, spacing: 6) {
                heading(String(localized: "Speed", comment: "Heading of a graph — of the line to a platform"))
                graph(line, isSmall: false).frame(height: 130)
            }
        }
        if let count, count.samples.count > 2 {
            VStack(alignment: .leading, spacing: 6) {
                heading(String(localized: "Viewers", comment: "Heading of a graph"))
                LiveGraph(samples: count.samples) { Int($0.rounded()).formatted() }.frame(height: 110)
            }
        }
        if let health = count?.health, health.grade != nil || !health.issues.isEmpty { PlatformHealth(name: destination.platform.name, health: health) }
        if studio.accounts.rights(destination.platform).contains(.title), isFirst { TitleField(platform: destination.platform, title: count?.numbers.title ?? "") }
        if let fault = count?.fault { Text(fault).font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
        facts(line, count)
        if let note { Text(note).font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
    }

    private func heading(_ text: String) -> some View { Text(text).font(.system(size: 12, weight: .semibold)) }

    private func graph(_ line: LineStatistics, isSmall: Bool) -> some View {
        LiveGraph(samples: line.samples.map { .init(time: $0.time, value: $0.speed) }, goal: line.goal, isSmall: isSmall) { ($0 / 1_000_000).formatted(.number.precision(.fractionLength(1))) }
            .accessibilityLabel(String(localized: "Speed", comment: "Heading of a graph — of the line to a platform"))
    }

    private func facts(_ line: LineStatistics?, _ count: Audience.Count?) -> some View {
        let format = studio.formats[destination.shape] ?? studio.broadcast.quality.format(destination.shape)
        return VStack(spacing: 6) {
            fact(String(localized: "Picture", comment: "Fact of a stream"), "\(format.width) × \(format.height) · \(format.rate)/s · H.264")
            fact(String(localized: "Sound", comment: "Fact of a stream"), "AAC · 128 kbit/s · 44,1 kHz")
            if let line, !line.samples.isEmpty {
                if studio.broadcast.state(destination.id) == .live {
                    HStack { Text(String(localized: "Connected since", comment: "Fact of a stream")).foregroundStyle(Palette.secondary); Spacer(minLength: 8); Text(line.since, style: .timer).monospacedDigit() }
                }
                fact(String(localized: "Sent", comment: "Fact of a stream — how much"), Int64(line.bytes).formatted(.byteCount(style: .file)))
                fact(String(localized: "Pictures left out", comment: "Fact of a stream"), line.dropped.formatted(), isWarning: line.droppedLately > 0)
                if let trip = line.now?.trip { fact(String(localized: "There and back", comment: "Fact of a stream — milliseconds to the platform"), "\(Int(trip * 1000)) ms", isWarning: line.reasons.contains(.far)) }
                if let now = line.now { fact(String(localized: "Sent twice", comment: "Fact of a stream — the part that was lost on the way"), now.resent.formatted(.percent.precision(.fractionLength(1))), isWarning: line.reasons.contains(.resent)) }
                fact(String(localized: "Interruptions", comment: "Fact of a stream"), line.breaks.formatted(), isWarning: line.isBroken)
            }
            if let most = count?.most, most > 0 { fact(String(localized: "Viewers at most", comment: "Fact of a stream"), most.formatted()) }
            if let likes = count?.numbers.likes { fact(String(localized: "Likes", comment: "Fact of a stream"), likes.formatted()) }
            if let category = count?.numbers.category, !category.isEmpty { fact(String(localized: "Category", comment: "Fact of a stream"), category) }
        }
        .font(.system(size: 12))
    }

    private func fact(_ name: String, _ value: String, isWarning: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(Palette.secondary)
            Spacer(minLength: 8)
            Text(value).monospacedDigit().foregroundStyle(isWarning ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(.primary)).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }

    // MARK: - Words

    private var note: String? {
        guard studio.accounts.rights(destination.platform).isEmpty else { return nil }
        if LiveAccounts.platforms.contains(destination.platform) { return String(localized: "Connect the account in the settings of this page to see viewers here.", comment: "Note on a card of a platform") }
        return destination.platform == .own ? nil : String(localized: "\(destination.platform.name) shows viewers and comments only on its own page.", comment: "Note on a card of a platform")
    }

    private func words(_ state: Broadcast.State) -> String {
        let shape = destination.shape.name
        return switch state {
        case .off:
            switch studio.broadcast.missing(destination) {
            case .key: String(localized: "Its key is missing", comment: "State of a destination")
            case .address: String(localized: "Its address is missing", comment: "State of a destination")
            case nil: "\(destination.isOn ? String(localized: "Ready", comment: "State of a destination") : String(localized: "Off", comment: "State of a destination")) · \(shape)"
            }
        case .connecting: String(localized: "Connecting…", comment: "State of a destination")
        case .live: "\(String(localized: "On air", comment: "State of the stream")) · \(shape)"
        case .retrying: String(localized: "Not connected", comment: "State of a destination")
        case .refused: String(localized: "Refused", comment: "State of a destination")
        }
    }

    /// What is wrong, and what helps.
    private func warning(_ state: Broadcast.State, _ line: LineStatistics?) -> String? {
        switch state {
        case .off: return destination.isOn && studio.broadcast.missing(destination) == nil && isStill ? String(localized: "Slides alone are not enough here: add a camera", comment: "State of a destination — the platform ends a stream whose picture does not move") : nil
        case .connecting: return studio.broadcast.askedForKey.contains(destination.id) ? String(localized: "macOS asks whether TopPresenter may read this key. It goes on when the question is answered.", comment: "State of a destination — a window of the system is open") : nil
        case .retrying(let times): return String(localized: "Not connected. Try \(times + 1) follows by itself.", comment: "State of a destination")
        case .refused(let reason): return String(localized: "Refused: \(reason)", comment: "State of a destination — with the words of the platform")
        case .live:
            switch line?.reasons.first {
            case .dropped, .slow: return String(localized: "The internet is too slow for this stream. Choose a smaller picture, or switch a destination off.", comment: "Warning on a card of a platform")
            case .waiting: return String(localized: "Pictures wait to be sent.", comment: "Warning on a card of a platform")
            case .resent: return String(localized: "The line loses data. A cable is safer than Wi-Fi.", comment: "Warning on a card of a platform")
            case .far: return String(localized: "The way to the platform is long: pictures arrive later.", comment: "Warning on a card of a platform")
            case .broken, nil: return isStill ? String(localized: "Slides alone are not enough here: add a camera", comment: "State of a destination — the platform ends a stream whose picture does not move") : nil
            }
        }
    }

    /// Facebook and Instagram end or hide a stream that is only slides.
    private var isStill: Bool {
        guard destination.platform.needsMovement, let screen = pm.screens.stream(destination.shape) else { return false }
        return !pm.layers.layers(on: screen.id).contains { if case .camera = $0.content { true } else { false } }
    }

    /// While the others are on the air it begins at once, and ends when it is
    /// said twice: many platforms do not go on with a broadcast that has ended.
    private func turn(_ isOn: Bool) {
        if !isOn, studio.broadcast.state(destination.id).isTrying { return asksToEnd = true }
        studio.broadcast.change(destination.id) { $0.isOn = isOn }
        if isOn, studio.broadcast.isOnAir { studio.begin(destination) }
    }

    private func end() {
        studio.broadcast.change(destination.id) { $0.isOn = false }
        studio.broadcast.end(destination.id)
    }
}

/// Bars, and the word for them.
struct LineQuality: View {
    let grade: LiveGrade?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: "cellularbars", variableValue: grade.map { $0 == .good ? 1 : $0 == .fair ? 0.6 : 0.3 } ?? 0).font(.system(size: 12))
                Text(words).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(grade == .good ? AnyShapeStyle(Palette.meter) : grade == nil ? AnyShapeStyle(Palette.secondary) : AnyShapeStyle(Palette.warning))
            .frame(height: 18)
            Text(String(localized: "connection", comment: "Under the quality of a line")).font(.system(size: 11)).foregroundStyle(Palette.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var words: String {
        switch grade {
        case .good: String(localized: "Good", comment: "Quality of a line")
        case .fair: String(localized: "Uneven", comment: "Quality of a line")
        case .poor: String(localized: "Poor", comment: "Quality of a line")
        case nil: "–"
        }
    }
}

/// What the platform says about the picture that arrives there.
private struct PlatformHealth: View {
    let name: String
    let health: LiveHealth

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(String(localized: "What \(name) receives", comment: "Heading — the platform's opinion of the stream")).font(.system(size: 12, weight: .semibold))
                Spacer(minLength: 8)
                if let grade = health.grade {
                    Text(grade == .good ? String(localized: "Good", comment: "Quality of a line") : grade == .fair ? String(localized: "Uneven", comment: "Quality of a line") : String(localized: "Poor", comment: "Quality of a line"))
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(grade == .good ? Palette.meter : Palette.warning)
                }
            }
            ForEach(health.issues, id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// The title people see over the video, changed while it runs.
private struct TitleField: View {
    let platform: StreamPlatform
    let title: String
    @Environment(StreamStudio.self) private var studio
    @State private var isSending = false
    @State private var fault: String?

    private var new: String { (studio.titles[platform] ?? title).trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        // While somebody writes, what the platform tells does not go over it.
        let text = Binding(get: { studio.titles[platform] ?? title }, set: { studio.titles[platform] = $0 == title ? nil : $0 })
        VStack(alignment: .leading, spacing: 6) {
            Text(String(localized: "Title", comment: "Field — of a broadcast")).font(.system(size: 12, weight: .semibold))
            HStack(spacing: 8) {
                TextField(String(localized: "Title", comment: "Field — of a broadcast"), text: text, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder).labelsHidden().onSubmit(send)
                    .onExitCommand { studio.titles[platform] = nil }
                if new != title, !new.isEmpty { Button(String(localized: "Change", comment: "Button — the title of a broadcast"), action: send).buttonStyle(.smallTile).disabled(isSending) }
            }
            if let fault { Text(fault).font(.system(size: 11)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func send() {
        guard new != title, !new.isEmpty, !isSending else { return }
        isSending = true
        let sent = new
        Task {
            do {
                try await studio.accounts.rename(platform, sent)
                fault = nil
                await studio.audience.ask()
                if new == sent { studio.titles[platform] = nil }
            } catch let notYet as ChatNotYet { fault = notYet.text } catch { fault = error.localizedDescription }
            isSending = false
        }
    }
}
