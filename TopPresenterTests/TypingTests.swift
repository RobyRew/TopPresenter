//
//  TypingTests.swift
//  TopPresenterTests
//
//  When a text field gives the keyboard back.
//

import AppKit
import Testing
@testable import TopPresenter

@MainActor
@Suite(.serialized)
struct TypingTests {
    /// Two fields, the lower one 100 to 130 points from the foot, and an area
    /// around it where that is asked for.
    @MainActor private final class Room {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        let field = NSTextField(frame: NSRect(x: 100, y: 100, width: 200, height: 30))
        let other = NSTextField(frame: NSRect(x: 100, y: 200, width: 200, height: 30))
        let area = TypingArea.Area(frame: NSRect(x: 50, y: 50, width: 300, height: 100))

        init(isOutput: Bool = true, answers: TypingArea.Keys? = nil) {
            window.isReleasedWhenClosed = false
            window.contentView?.addSubview(field)
            window.contentView?.addSubview(other)
            if let answers {
                area.answers = answers
                window.contentView?.addSubview(area)
            }
            if isOutput { Typing.givesBack(in: window) }
            window.makeFirstResponder(field)
        }

        var isTyping: Bool { Typing.text(in: window) != nil }

        func click(_ x: CGFloat, _ y: CGFloat) throws {
            Typing.see(try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)), in: window)
        }

        func key(_ code: UInt16, _ letter: String, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                          characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code))
        }

        /// The answer to Return comes a turn later.
        func enter(_ modifiers: NSEvent.ModifierFlags = []) async throws {
            Typing.see(try key(36, "\r", modifiers), in: window)
            for _ in 0..<5 { await Task.yield() }
        }
    }

    @Test func aClickElsewhereEndsIt() throws {
        let room = Room()
        try #require(room.isTyping)
        try room.click(200, 115)
        #expect(room.isTyping, "in the field itself")
        try room.click(200, 60)
        #expect(!room.isTyping)
    }

    @Test func whatBelongsToAFieldLeavesItThere() throws {
        let room = Room(answers: [])
        try room.click(60, 60)
        #expect(room.isTyping, "a button beside it")
        try room.click(60, 250)
        #expect(!room.isTyping)
        // The other field is not in that area.
        room.window.makeFirstResponder(room.other)
        try room.click(60, 60)
        #expect(!room.isTyping)
    }

    /// ⌘K: "Show" in the column beside it is clicked while the search is open, and
    /// without the keyboard no key of the search was answered any more.
    @Test func theSearchKeepsItWhateverIsClicked() async throws {
        let room = Room(answers: [.return, .escape, .click])
        try room.click(60, 250)
        try await room.enter()
        #expect(room.isTyping)
    }

    @Test func returnEndsItUnlessTheFieldAnswersIt() async throws {
        let room = Room()
        try await room.enter(.option)
        #expect(room.isTyping, "a new line")
        try await room.enter()
        #expect(!room.isTyping)
        let chat = Room(answers: .return)
        try await chat.enter()
        #expect(chat.isTyping)
    }

    @Test func returnThatLedToAnotherFieldLeavesItThere() async throws {
        let room = Room()
        Typing.see(try room.key(36, "\r"), in: room.window)
        room.window.makeFirstResponder(room.other)
        for _ in 0..<5 { await Task.yield() }
        #expect(room.isTyping)
    }

    @Test func escapeEndsItUnlessTheFieldAnswersIt() async throws {
        let room = Room()
        #expect(!Typing.see(try room.key(53, "\u{1b}"), in: room.window), "the field has it first")
        for _ in 0..<5 { await Task.yield() }
        #expect(!room.isTyping)
        let filter = Room(answers: [.return, .escape])
        Typing.see(try filter.key(53, "\u{1b}"), in: filter.window)
        for _ in 0..<5 { await Task.yield() }
        #expect(filter.isTyping)
    }

    /// It opened the list of words that macOS offers there.
    @Test func escapeLeavesATextOfSeveralLines() throws {
        let room = Room(), text = NSTextView(frame: NSRect(x: 100, y: 20, width: 200, height: 60))
        room.window.contentView?.addSubview(text)
        room.window.makeFirstResponder(text)
        #expect(!Typing.see(try room.key(36, "\r"), in: room.window))
        #expect(room.isTyping, "a new line")
        #expect(Typing.see(try room.key(53, "\u{1b}"), in: room.window))
        #expect(!room.isTyping)
    }

    /// The editor of a song, the settings: a form is filled in there.
    @Test func otherWindowsKeepIt() async throws {
        let room = Room(isOutput: false)
        try room.click(60, 250)
        try await room.enter()
        #expect(room.isTyping)
        // A filter lets go of it everywhere, as before.
        let filter = Room(isOutput: false, answers: [.return, .escape])
        try filter.click(60, 250)
        #expect(!filter.isTyping)
    }
}
