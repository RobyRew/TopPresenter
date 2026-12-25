//
//  OutputBar.swift
//  TopPresenter
//
//  The output at the foot of the page, where its column is closed or the page
//  needs the right side for something else. All that is in the column is here
//  too: what people see, what comes next, the same buttons, and behind one more
//  the lines of the dock. What plays or is on the air has a line of its own over
//  it, for as long as it does.
//

import SwiftUI

struct OutputBar: View {
    let page: AppState.SidebarItem
    /// Narrow until it is known: too wide at first, it would stand over the edges.
    @State private var width: CGFloat = 760

    var body: some View {
        OutputRow(page: page, width: width)
            .onWidthGiven { width = $0 }
            .background(Palette.panel)
            .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }
}

/// What is in it, with as much of it as the width has room for.
struct OutputRow: View {
    let page: AppState.SidebarItem
    let width: CGFloat
    @Environment(PresentationManager.self) private var pm
    @Environment(Cues.self) private var cues

    /// Signs in place of the words on the buttons.
    private var isTight: Bool { width < 1080 }
    /// The next slide is its picture alone.
    private var isNarrow: Bool { width < 880 }

    var body: some View {
        let cue = cues.nextCue
        VStack(spacing: 0) {
            RunningLine(page: page)
            HStack(spacing: 16) {
                HStack(spacing: 10) {
                    LivePlace { LivePicture(isSmall: true) }.frame(width: picture.width, height: picture.height)
                    LiveWords(isNarrow: isNarrow)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) {
                    if cue != nil || !isNarrow {
                        PlaceButton(source: cue?.source) { NextPicture(cue: cue) }
                            .frame(width: picture.width, height: picture.height)
                            .clipShape(.rect(cornerRadius: Corner.small, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Palette.hairline) }
                            .overlay { if cue != nil { SlideRing(state: .next, corner: Corner.small) } }
                    }
                    NextWords(room: isNarrow ? .signs : width < 1300 ? .some : .plenty)
                }
                .frame(maxWidth: isNarrow ? nil : .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    ShowButtons(height: 36, isTight: true).frame(width: isTight ? 136 : 152)
                    HoldButtons(height: 36, isTight: isTight, hasKeys: false).frame(width: isTight ? 136 : 264)
                }
                HStack(spacing: 4) {
                    DockButton(page: page)
                    RoomMenu(label: isTight ? .sign : .words)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 72)
        }
    }

    private var picture: CGSize {
        let height = 44.0
        return CGSize(width: min((height * pm.displays.picture.aspectRatio).rounded(), 104), height: height)
    }
}

/// In two lines: the state, and what it is. What has to be done about it is in
/// place of the second: the name of the slide is on its picture.
struct LiveWords: View {
    /// Of a video. The bar has all of its player in a line of its own.
    var hasPlayButton = false
    /// The state gives way too. In German it is up to 186 wide, and it pushed the
    /// last button of the narrow bar under the chat.
    var isNarrow = false
    @Environment(PresentationManager.self) private var pm
    @Environment(VideoPlayerService.self) private var video
    @Environment(Cues.self) private var cues

    var body: some View {
        let state = OutputState(pm), cue = cues.live.flatMap(cues.cue)
        VStack(alignment: .leading, spacing: 3) {
            if state == .live {
                Text(String(localized: "On screen", comment: "A slide is on the output now")).font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.live)
            } else {
                OutputStateMark(state: state).minimumScaleFactor(0.8).fixedSize(horizontal: !isNarrow, vertical: true)
            }
            if state == .putAway {
                ShowAgainButton().labelStyle(.titleOnly).buttonStyle(TileButtonStyle(height: 22, hugs: true))
            } else if pm.isOutOfDate, !pm.isFrozen {
                Button(String(localized: "Update the screen", comment: "Button — the output takes over the changes now"), action: pm.updateScreen).buttonStyle(TileButtonStyle(height: 22, hugs: true))
                    .help(String(localized: "Changed since it was shown", comment: "The look or the words of the slide on the output were changed"))
            } else if pm.liveContent.isLive {
                HStack(spacing: 6) {
                    if hasPlayButton, pm.liveContent.source == .video, video.player != nil {
                        Button(video.isPlaying ? String(localized: "Pause", comment: "Video control tooltip") : String(localized: "Play", comment: "Video control tooltip"),
                               systemImage: video.isPlaying ? "pause.fill" : "play.fill", action: video.togglePlayPause)
                            .labelStyle(.iconOnly).buttonStyle(.plain).contentTransition(.symbolEffect(.replace))
                    }
                    let (title, origin) = pm.liveNames(cue)
                    let name = [title, origin == title ? "" : origin].filter { !$0.isEmpty }.joined(separator: " · ")
                    Text(name).font(.system(size: 13, weight: .semibold)).help(name)
                }
            }
        }
        .lineLimit(1)
        .motion(Motion.quick, value: state)
    }
}

/// What comes next, what is wrong with it, and the way to something else.
struct NextWords: View {
    /// How much of it there is room for.
    enum Room { case signs, some, plenty }
    var room = Room.some
    @Environment(Cues.self) private var cues

    var body: some View {
        let cue = cues.nextCue
        HStack(spacing: 8) {
            if cue == nil || room != .signs { words(cue) }
            if cue != nil {
                VStack(spacing: 2) {
                    if room == .signs, cues.isTooLong(cues.next) { TooLongSign(hasWords: false) }
                    JumpButton(isSign: room != .plenty)
                }
            }
        }
        .lineLimit(1)
    }

    private func words(_ cue: Cue?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                // At the end of a service the button stands under what it is
                // about.
                Text(cue == nil && cues.canEndService ? cues.wordsForNothing : String(localized: "Next", comment: "The slide that Show brings"))
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(cue == nil ? Palette.secondary : appAccent)
                if let cue { PlaceOfSlide(tint: cue.tint, position: cue.position) }
                if cues.isTooLong(cues.next) { TooLongSign(hasWords: false) }
            }
            if cue == nil, cues.canEndService {
                EndServiceButton(height: 22)
            } else {
                let name = cue.map { [$0.title, $0.origin].filter { !$0.isEmpty }.joined(separator: " · ") } ?? cues.wordsForNothing
                Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(cue == nil ? AnyShapeStyle(Palette.secondary) : AnyShapeStyle(.primary)).help(name)
            }
        }
    }
}
