//
//  MultilineField.swift
//  TopPresenter
//
//  A field for text of several lines. A text field that grows downwards takes
//  Return as "done" on the Mac, so a line break needed Option-Return, and in a
//  sheet Return could press its default button.
//

import SwiftUI

struct MultilineField: View {
    @Binding var text: String
    var prompt = ""
    /// It grows with its text between these, and scrolls after that.
    var lines = 3...8

    var body: some View {
        Text(verbatim: text + " ")
            .lineLimit(lines)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, 5)
            .hidden()
            .overlay(alignment: .topLeading) {
                if text.isEmpty { Text(prompt).foregroundStyle(Palette.secondary).padding(.horizontal, 5) }
            }
            .overlay { TextEditor(text: $text).font(.system(size: 13)).scrollContentBackground(.hidden) }
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor), in: shape)
            .overlay { shape.strokeBorder(.separator) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Corner.small, style: .continuous) }
}
