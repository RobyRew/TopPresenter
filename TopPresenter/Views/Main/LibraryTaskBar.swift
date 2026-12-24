//
//  LibraryTaskBar.swift
//  TopPresenter
//
//  The strip that appears at the bottom of the window while a long library job
//  runs — and the reason the app is usable while it does.
//
//  It replaces a beach ball. Importing seventy Bibles or deleting them again is
//  minutes of work, and the only thing the operator used to see was a frozen
//  window and a spinning cursor, with no way to tell a slow job from a hung
//  one. This says which item, how far in, how long it has taken and roughly how
//  long is left — and offers the one button that matters, Stop.
//

import SwiftUI

struct LibraryTaskBar: View {
    @Environment(LibraryTaskRunner.self) private var tasks

    var body: some View {
        if tasks.progress.isRunning { strip.transition(.move(edge: .bottom).combined(with: .opacity)) }
    }

    private var strip: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(tasks.progress.statusLine).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 12)
                LibraryTaskTiming()
                LibraryTaskStop().controlSize(.small)
            }
            ProgressView(value: tasks.progress.fraction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct LibraryTaskStop: View {
    @Environment(LibraryTaskRunner.self) private var tasks

    var body: some View {
        if tasks.progress.canStop {
            Button(String(localized: "Stop", comment: "Button")) { tasks.cancel() }.disabled(tasks.progress.isCancelled)
        }
    }
}

/// How long the job has taken and how long is left, moving while one long file
/// is worked on. Only this text is drawn each second: the whole strip used to
/// be made anew, by an identity that changed with the clock.
struct LibraryTaskTiming: View {
    @Environment(LibraryTaskRunner.self) private var tasks

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Text(tasks.progress.timingLine).font(.system(size: 12)).monospacedDigit().foregroundStyle(Palette.secondary)
        }
    }
}
