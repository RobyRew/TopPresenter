//
//  NewScheduleSheet.swift
//  TopPresenter
//
//  Naming and dating a new session.
//

import SwiftData
import SwiftUI

struct NewScheduleSheet: View {
    /// The session that was made, to be shown at once.
    let created: (ServiceSchedule) -> Void

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var date = Date()
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Form {
                // Without a name it is called after its date.
                TextField(String(localized: "Name", comment: "Form label"), text: $name, prompt: Text(SessionService.defaultName(for: date)))
                DatePicker(String(localized: "Date", comment: "Form label"), selection: $date, displayedComponents: .date)
                LabeledContent(String(localized: "Notes", comment: "Form label")) { MultilineField(text: $notes, lines: 3...6) }
            }
            .formStyle(.grouped)
            .navigationTitle(String(localized: "New Schedule", comment: "Sheet title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel", comment: "Button")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Create", comment: "Button")) {
                        created(SessionService.createSession(name: name, date: date, notes: notes, context: modelContext))
                        dismiss()
                    }
                }
            }
        }
        .frame(width: 420, height: 300)
    }
}
