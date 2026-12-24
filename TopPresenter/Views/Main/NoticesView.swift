//
//  NoticesView.swift
//  TopPresenter
//
//  The messages of `AppNotices`, floating at the foot of the content. They used
//  to be alerts: "added to the session" stopped the keyboard, the arrows that
//  step through a song included, until OK was pressed.
//

import SwiftUI

struct NoticesView: View {
    private var notices: AppNotices { .shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            ForEach(notices.notices) { notice in
                NoticeRow(notice: notice) { notices.dismiss(notice.id) }
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(14)
        .animation(reduceMotion ? Motion.quick : Motion.standard, value: notices.notices)
    }
}

private struct NoticeRow: View {
    let notice: AppNotices.Notice
    let close: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: notice.isFailure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(notice.isFailure ? AnyShapeStyle(.orange) : AnyShapeStyle(.green))
                .accessibilityLabel(notice.isFailure
                    ? String(localized: "Error", comment: "Accessibility label") : String(localized: "Done", comment: "Button"))
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.callout.weight(.medium))
                if !notice.detail.isEmpty {
                    Text(notice.detail).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(6).textSelection(.enabled)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if let action = notice.action {
                Button(action.title) {
                    action.run()
                    close()
                }
                .controlSize(.small)
            }
            Button(String(localized: "Close", comment: "Button"), systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 460, alignment: .leading)
        .fixedSize(horizontal: true, vertical: false)
        .floatingSurface(in: RoundedRectangle(cornerRadius: Corner.floating, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
