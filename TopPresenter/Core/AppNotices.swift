//
//  AppNotices.swift
//  TopPresenter
//
//  What the app has to tell the operator without stopping them: a line at the
//  foot of the window. Something done goes by itself, and so does a click that
//  could not be followed: who made it was looking. Something that failed, and
//  the end of a long task, stays until it is closed.
//

import Foundation
import SwiftData

@Observable
final class AppNotices {
    static let shared = AppNotices()

    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let detail: String
        let isFailure: Bool
        /// Until it is closed.
        var stays = false
        /// What can be done about it.
        var action: Action?

        struct Action {
            let title: String
            let run: () -> Void
        }

        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }

    private(set) var notices: [Notice] = []

    /// `stays`: of a task of minutes, whose end nobody was looking at.
    func done(_ title: String, _ detail: String = "", stays: Bool = false) {
        let notice = Notice(title: title, detail: detail, isFailure: false, stays: stays)
        // The newest of these is enough: adding ten songs to a session one by
        // one is not ten lines to read.
        notices.removeAll { !$0.isFailure && (stays || !$0.stays) }
        notices.append(notice)
        if !stays { dismiss(notice.id, after: .seconds(4)) }
    }

    /// The click just made could not be followed, and nothing was lost. Left
    /// standing, two of these covered the numbers of a stream for as long as it
    /// ran.
    func refused(_ title: String, _ detail: String = "") {
        let notice = Notice(title: title, detail: detail, isFailure: true)
        notices.removeAll { $0.isFailure && $0.title == title && $0.detail == detail }
        add(failure: notice)
        dismiss(notice.id, after: patience)
    }

    /// How long a refusal can be read.
    var patience = Duration.seconds(8)

    private func dismiss(_ id: UUID, after time: Duration) {
        Task { [weak self] in
            try? await Task.sleep(for: time)
            self?.dismiss(id)
        }
    }

    private func add(failure notice: Notice) {
        notices.append(notice)
        // What does not fit on screen is not read.
        while notices.count > 4 { notices.removeFirst() }
    }

    /// Said once: a full disk fails every save, and each slide makes one.
    func failed(_ title: String, _ detail: String = "", action: Notice.Action? = nil) {
        guard !notices.contains(where: { $0.isFailure && $0.title == title && $0.detail == detail }) else { return }
        add(failure: Notice(title: title, detail: detail, isFailure: true, action: action))
    }

    /// The library does one long job at a time.
    func busy() {
        refused(String(localized: "Another library task is still running", comment: "Notice"),
                String(localized: "Try again when it finishes.", comment: "Notice"))
    }

    func dismiss(_ id: UUID) { notices.removeAll { $0.id == id } }
}

extension ModelContext {
    /// Saves, and says so when it could not. What was changed stays in the
    /// context, so the next save takes it along. These saves were `try?`: with
    /// a full disk the app went on as if the change had been kept.
    @discardableResult
    func saveOrReport() -> Bool {
        do {
            try save()
            return true
        } catch {
            AppNotices.shared.failed(
                String(localized: "The last change could not be saved", comment: "Save failure title"),
                error.localizedDescription)
            return false
        }
    }
}
