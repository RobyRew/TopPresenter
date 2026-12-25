//
//  PollViews.swift
//  TopPresenter
//
//  A question to the viewers: written here, asked on every platform at once,
//  and how it stands.
//

import SwiftUI

struct PollEditor: View {
    /// nil: everywhere.
    let only: ChatPlatform?
    let close: () -> Void
    @Environment(StreamStudio.self) private var studio
    @State private var goals: Set<ChatPlatform> = []

    var body: some View {
        @Bindable var desk = studio.polls
        let poll = desk.draft
        PopoverFrame(title: String(localized: "Ask the viewers", comment: "Button — a question with answers to choose from"), width: 380) {
            field(String(localized: "Question", comment: "Field — of a poll"), $desk.draft.question, most: Poll.questionMost)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(poll.options.indices, id: \.self) { index in
                    HStack(spacing: 6) {
                        Text(verbatim: "\(index + 1)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.secondary).frame(width: 14)
                        field(String(localized: "Answer \(index + 1)", comment: "Field — of a poll"), option(index), most: Poll.optionMost)
                        if poll.options.count > 2 {
                            Button(String(localized: "Elimină", comment: "Context menu"), systemImage: "xmark") { desk.draft.options.remove(at: index) }.labelStyle(.iconOnly).buttonStyle(.quiet)
                        }
                    }
                }
                if poll.options.count < Poll.optionsMost {
                    Button(String(localized: "Another answer", comment: "Button — of a poll"), systemImage: "plus") { desk.draft.options.append("") }.buttonStyle(.quiet).padding(.leading, 11)
                }
            }
            HStack {
                Text(String(localized: "Open for", comment: "Setting of a poll — a time"))
                Spacer()
                Picker("", selection: $desk.draft.seconds) { ForEach(Poll.lengths, id: \.self) { Text(Duration.seconds($0), format: .units(allowed: [.minutes], width: .wide)).tag($0) } }.labelsHidden().inkMenu()
            }
            if desk.platforms.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(desk.platforms, id: \.self) { platform in
                        Toggle(isOn: Binding(get: { goals.contains(platform) }, set: { if $0 { goals.insert(platform) } else { goals.remove(platform) } })) { Text(platform.name) }
                    }
                }
            }
            Text(String(localized: "Where the platform has polls, viewers press a button. Otherwise they write the number of their answer into the chat, and it is counted here.", comment: "Note under a poll"))
                .font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if !desk.prepared.isEmpty {
                    Menu {
                        ForEach(desk.prepared) { known in Button(known.question) { desk.draft = known } }
                        if desk.prepared.contains(where: { $0.id == poll.id }) {
                            Divider()
                            Button(String(localized: "Forget this one", comment: "Menu — a poll that was kept"), systemImage: "trash", role: .destructive) { desk.forget(poll.id); desk.draft = Poll() }
                        }
                    } label: { Text(String(localized: "Prepared", comment: "Menu — polls that were kept")) }.menuStyle(.button).buttonStyle(.smallTile).fixedSize()
                }
                Spacer(minLength: 0)
                Button(String(localized: "Keep", comment: "Button — a poll for later")) { desk.keep(poll) }.buttonStyle(.tile).disabled(!poll.isReady)
                    .help(String(localized: "Keeps the question for the service", comment: "Tooltip"))
                Button(String(localized: "Ask now", comment: "Button — a poll")) {
                    Task { await desk.begin(poll, on: goals) }
                    desk.draft = Poll()
                    close()
                }
                .buttonStyle(.primary).disabled(!poll.isReady || goals.isEmpty)
            }
        }
        .onAppear { goals = only.map { [$0] } ?? Set(desk.platforms) }
    }

    private func option(_ index: Int) -> Binding<String> {
        Binding(get: { [desk = studio.polls] in desk.draft.options.indices.contains(index) ? desk.draft.options[index] : "" }, set: { [desk = studio.polls] in if desk.draft.options.indices.contains(index) { desk.draft.options[index] = $0 } })
    }

    private func field(_ name: String, _ text: Binding<String>, most: Int) -> some View {
        let left = most - text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).count
        return HStack(spacing: 6) {
            TextField(name, text: text).textFieldStyle(.roundedBorder)
            if left < 10 { Text(verbatim: "\(left)").font(.system(size: 11)).monospacedDigit().foregroundStyle(left < 0 ? Palette.warning : Palette.secondary).frame(width: 22, alignment: .trailing) }
        }
    }
}

/// The question that is open, or the last one until it is put away.
struct PollStand: View {
    let running: RunningPoll
    let only: ChatPlatform?
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let votes = running.votes(only.flatMap { running.ways[$0] == nil ? nil : $0 }), total = votes.reduce(0, +), most = votes.max() ?? 0
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(running.poll.question).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 8)
                if running.isOpen {
                    Text(timerInterval: running.began...max(running.ends, running.began), countsDown: true).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.secondary)
                } else {
                    Text(String(localized: "Closed", comment: "State of a poll")).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
            }
            VStack(spacing: 5) {
                ForEach(Array(running.poll.answers.enumerated()), id: \.offset) { index, answer in
                    bar(answer, votes[index], total, isFirst: votes[index] == most && most > 0)
                }
            }
            // Beside the buttons it took the room of their names.
            Text(details(total)).font(.system(size: 11)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button(String(localized: "On the picture", comment: "Button — the results of a poll"), systemImage: "tv") { studio.putPoll(!studio.pollIsOnPicture) }.buttonStyle(.tile(isOn: studio.pollIsOnPicture))
                    .accessibilityAddTraits(studio.pollIsOnPicture ? .isSelected : [])
                if running.isOpen {
                    Button(String(localized: "Close", comment: "Button")) { Task { await studio.polls.end() } }.buttonStyle(.smallTile)
                } else {
                    Button(String(localized: "Put away", comment: "Button — a poll that is over")) {
                        if studio.pollIsOnPicture { studio.putPoll(false) }
                        Task { await studio.polls.putAway() }
                    }
                    .buttonStyle(.smallTile)
                }
            }
            .fixedSize()
            if studio.pollIsOnPicture, let name = studio.pollRefusals.values.sorted().first { RefusalNote(name: name) }
            ForEach(notes, id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Palette.warning).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(14)
    }

    private func bar(_ answer: String, _ votes: Int, _ total: Int, isFirst: Bool) -> some View {
        let share = total > 0 ? Double(votes) / Double(total) : 0, shape = RoundedRectangle(cornerRadius: Corner.small, style: .continuous)
        return HStack(spacing: 8) {
            Text(answer).fontWeight(isFirst ? .semibold : .regular).lineLimit(1)
            Spacer(minLength: 6)
            Text(verbatim: "\(votes.formatted()) · \(share.formatted(.percent.precision(.fractionLength(0))))").monospacedDigit()
        }
        .font(.system(size: 12))
        .padding(.horizontal, 9).frame(height: 28)
        .background(alignment: .leading) { GeometryReader { place in Rectangle().fill(.primary.opacity(isFirst ? 0.2 : 0.11)).frame(width: place.size.width * share) }.motion(Motion.standard, value: votes) }
        .background(.primary.opacity(0.05), in: shape).clipShape(shape)
        .accessibilityElement(children: .combine)
    }

    /// How many, and at which platform.
    private func details(_ total: Int) -> String {
        let parts = ChatPlatform.allCases.filter { running.ways[$0] != nil }
        guard only == nil, parts.count > 1 else { return String(localized: "Votes: \(total)", comment: "How many have answered a question") }
        return parts.map { "\($0.name) \(running.votes(of: $0).reduce(0, +).formatted())" }.joined(separator: " · ")
    }

    /// Why a platform does not ask by itself.
    private var notes: [String] {
        ChatPlatform.allCases.compactMap { platform in
            if case .counted(let reason?) = running.ways[platform] { String(localized: "\(platform.name) did not take the poll: \(reason) The numbers in its chat are counted.", comment: "Note under a poll — a platform, its reason") } else { nil }
        }
    }
}
