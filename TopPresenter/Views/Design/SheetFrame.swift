//
//  SheetFrame.swift
//  TopPresenter
//
//  A sheet with a list in it: what it is about, the list, and the buttons at the
//  foot with the one that does it at the right.
//

import SwiftUI

struct SheetFrame<Content: View, Buttons: View>: View {
    let title: String
    var text = ""
    var width: CGFloat = 520
    var height: CGFloat = 560
    @ViewBuilder let content: () -> Content
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 20, weight: .bold)).lineLimit(1)
                if !text.isEmpty { Text(text).font(.system(size: 13)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 14)
            line
            content().frame(maxWidth: .infinity, maxHeight: .infinity)
            line
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                buttons()
            }
            .padding(.horizontal, 24).frame(height: 64)
        }
        .frame(width: width, height: height)
        .background(Palette.panel)
    }

    private var line: some View { Rectangle().fill(Palette.hairline).frame(height: 1) }
}

/// What opens under a button: what it is about, and the settings.
struct PopoverFrame<Content: View, Corner: View>: View {
    let title: String
    var width: CGFloat = 340
    @ViewBuilder let content: () -> Content
    /// At the right of the title.
    @ViewBuilder let corner: () -> Corner

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text(title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Spacer(minLength: 8)
                corner()
            }
            .frame(minHeight: 28)
            content()
        }
        .font(.system(size: 13))
        .padding(18)
        .frame(width: width)
    }
}

extension PopoverFrame where Corner == EmptyView {
    init(title: String, width: CGFloat = 340, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, width: width, content: content, corner: { EmptyView() })
    }
}
