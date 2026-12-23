//
//  AppNotices.swift
//  TopPresenter
//
//  What the app has to tell the operator without stopping them: a line at the
//  foot of the window. Something done goes by itself; something that failed
//  stays until it is closed.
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
    }

    private(set) var notices: [Notice] = []

    func done(_ title: String, _ detail: String = "") {
        let notice = Notice(title: title, detail: detail, isFailure: false)
        // The newest of these is enough: adding ten songs to a session one by
        // one is not ten lines to read.
        notices.removeAll { !$0.isFailure }
        notices.append(notice)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            self?.dismiss(notice.id)
        }
    }

    /// Said once: a full disk fails every save, and each slide makes one.
    func failed(_ title: String, _ detail: String = "") {
        guard !notices.contains(where: { $0.isFailure && $0.title == title && $0.detail == detail }) else { return }
        notices.append(Notice(title: title, detail: detail, isFailure: true))
        // What does not fit on screen is not read.
        while notices.count > 4 { notices.removeFirst() }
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
