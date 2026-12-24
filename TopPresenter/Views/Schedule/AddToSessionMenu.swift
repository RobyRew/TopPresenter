//
//  AddToSessionMenu.swift
//  TopPresenter
//
//  Reusable „Adaugă la sesiune" context-menu fragment — dropped into the Bible
//  verse menu, the Songs menu, and the Media grid menu. Lists the most recent
//  sessions plus „Sesiune nouă…", which creates a dated session instantly and
//  appends (no sheet from a dismissing context menu — rename in the Schedule tab).
//

import SwiftUI
import SwiftData

struct AddToSessionMenu: View {
    /// Built lazily on tap — nil means nothing to add (menu hidden).
    let draft: () -> SessionItemDraft?
    /// Says so in its own way; without it a notice does.
    var added: ((ServiceSchedule) -> Void)?

    @Query(sort: \ServiceSchedule.date, order: .reverse) private var schedules: [ServiceSchedule]
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        Menu {
            ForEach(schedules.prefix(8)) { schedule in
                Button {
                    if let draft = draft() { append(draft, to: schedule) }
                } label: {
                    Text(verbatim: "\(schedule.name) – \(schedule.date.formatted(date: .abbreviated, time: .omitted))")
                }
            }
            if !schedules.isEmpty { Divider() }
            Button {
                // First what goes in it: with nothing to add, an empty session
                // was left behind.
                if let draft = draft() { append(draft, to: SessionService.createSession(name: "", context: modelContext)) }
            } label: {
                Label(String(localized: "Sesiune nouă…", comment: "Menu — create session and add"),
                      systemImage: "plus")
            }
        } label: {
            Label(String(localized: "Adaugă la sesiune", comment: "Context menu"),
                  systemImage: "text.badge.plus")
        }
    }

    private func append(_ draft: SessionItemDraft, to schedule: ServiceSchedule) {
        guard SessionService.append(draft, to: schedule, context: modelContext) != nil else { return }
        if let added { return added(schedule) }
        AppNotices.shared.done(
            String(localized: "Adăugat la sesiune", comment: "Toast title"),
            String(localized: "Elementul a fost adăugat la „\(schedule.name)”.", comment: "Toast message")
        )
    }
}
