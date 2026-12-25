//
//  NoticeTests.swift
//  TopPresenterTests
//
//  Which messages leave by themselves, and which wait to be closed.
//

import Foundation
import Testing
@testable import TopPresenter

@MainActor
@Suite("Notices")
struct NoticeTests {
    /// A click that could not be followed is over in a moment; a save that
    /// failed is not.
    @Test func aRefusalLeavesAndAFailureStays() async throws {
        let notices = AppNotices()
        notices.patience = .milliseconds(20)
        notices.failed("The last change could not be saved")
        notices.refused("Media file not available", "Valuri.mp4")
        #expect(notices.notices.map(\.title) == ["The last change could not be saved", "Media file not available"])
        for _ in 0 ..< 200 where notices.notices.count > 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(notices.notices.map(\.title) == ["The last change could not be saved"])
    }

    /// The same click again is one message, and its time begins anew.
    @Test func theSameRefusalIsSaidOnce() {
        let notices = AppNotices()
        notices.refused("Media file not available", "Valuri.mp4")
        let first = notices.notices.first?.id
        notices.refused("Media file not available", "Valuri.mp4")
        #expect(notices.notices.count == 1 && notices.notices.first?.id != first)
    }
}
