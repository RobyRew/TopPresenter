//
//  LivePage.swift
//  TopPresenter
//
//  Studio ▸ Live: everything of the stream in one room. Its pictures over the
//  whole page, the scenes and the destinations under them. Those who watch are
//  the right side of the window, where a button of the toolbar closes them. It
//  is the same in a window of its own, for a second display.
//

import SwiftUI

/// What is chosen on the page of the stream. The chat beside it is about the same.
@Observable
final class LiveDesk {
    var focus: LiveFocus?
    var showsSettings = false
}

struct LivePage: View {
    var isWindow = false
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @Environment(\.openWindow) private var openWindow
    @Environment(LiveDesk.self) private var desk
    @State private var me = UUID().uuidString

    var body: some View {
        @Bindable var desk = desk
        Stage {
            StageHeader(title: AppState.SidebarItem.stream.localizedName) {
                LiveFacts()
            } actions: {
                if !isWindow {
                    Button(String(localized: "Open in a window of its own", comment: "Tooltip — the page of the stream"), systemImage: "macwindow.badge.plus") { openWindow(id: WindowIdentifiers.live) }
                        .labelStyle(.iconOnly).help(String(localized: "Open in a window of its own", comment: "Tooltip — the page of the stream"))
                }
                Button(String(localized: "Picture, recordings, accounts", comment: "Tooltip — the settings of the stream"), systemImage: "gearshape") { desk.showsSettings = true }
                    .labelStyle(.iconOnly).help(String(localized: "Picture, recordings, accounts", comment: "Tooltip — the settings of the stream"))
                    .padding(.trailing, 6)
                RecordButton()
                LiveButton()
            }
        } content: { width in
            LiveRoom(width: width, focus: $desk.focus)
        }
        .pageDetail(studio.broadcast.isOnAir ? String(localized: "On air", comment: "State of the stream") : "")
        .sheet(isPresented: $desk.showsSettings) { LiveSettings() }
        .onAppear {
            pm.screens.addStream(.wide)
            studio.look(true)
            studio.audience.watch(true, because: me)
        }
        .onDisappear {
            studio.look(false)
            studio.audience.watch(false, because: me)
        }
        .onChange(of: studio.broadcast.destinations.map(\.id)) { _, ids in if let one = desk.focus?.destination, !ids.contains(one) { desk.focus = nil } }
    }
}

/// The chat, as the right side of a window.
struct LiveSide: View {
    /// Of the page and the chat together: the buttons under the page need theirs.
    let room: CGFloat
    @Environment(LiveDesk.self) private var desk
    @AppStorage("liveChatWidth") private var width = Double(Column.outputNarrow)

    private var widest: CGFloat { min(max(room - 760, 300), 480) }
    private var shown: CGFloat { min(max(width, 300), widest) }

    var body: some View {
        @Bindable var desk = desk
        HStack(spacing: 0) {
            PaneDivider(value: { shown }) { start, moved in width = min(max(start - moved, 300), widest) }
            LiveChat(focus: $desk.focus) { desk.showsSettings = true }.frame(width: shown)
        }
    }
}

/// On a second display, with the same button for the chat in its bar.
struct LiveWindow: View {
    @State private var showsChat = RightSide.wasOpen(RightSide.chatKey)
    @State private var desk = LiveDesk()
    @State private var room: CGFloat = 1440

    var body: some View {
        let isOpen = RightSide.binding($showsChat, RightSide.chatKey)
        HStack(spacing: 0) {
            LivePage(isWindow: true).frame(maxWidth: .infinity)
            if showsChat { LiveSide(room: room).transition(.move(edge: .trailing)) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .environment(desk)
            .toolbar { ToolbarItem(placement: .primaryAction) { RightSideButton(side: RightSide(isChat: true, isOpen: isOpen)) } }
            .focusedSceneValue(\.rightSide, isOpen)
            .onKeyWindowNotification(.toggleRightSide) { _ in isOpen.wrappedValue.toggle() }
    }
}

/// The pictures first. Under them what is changed while people watch, the
/// scenes, beside what is only looked at: how each destination is doing.
private struct LiveRoom: View {
    let width: CGFloat
    @Binding var focus: LiveFocus?
    @State private var height: CGFloat = 680

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // Never so high that the scenes under them are out of sight.
                StreamPictures(width: width, highest: max(height * 0.56, 260))
                if width >= 720 {
                    HStack(alignment: .top, spacing: 28) {
                        VStack(alignment: .leading, spacing: 26) {
                            SceneCards()
                            SoundSummary()
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        StreamCards(focus: $focus).frame(width: min(max(width * 0.42, 320), 420))
                    }
                } else {
                    SceneCards()
                    StreamCards(focus: $focus)
                    SoundSummary()
                }
            }
            .frame(width: width, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
}

// MARK: - On the air

/// How long, how many, how much, and what is wrong.
private struct LiveFacts: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        let broadcast = studio.broadcast
        HStack(spacing: 14) {
            if let since = broadcast.since {
                let live = broadcast.destinations.count { broadcast.state($0.id) == .live }, all = broadcast.destinations.count { broadcast.state($0.id).isTrying }
                HStack(spacing: 5) {
                    Circle().fill(Palette.live).frame(width: 7, height: 7)
                    Text(String(localized: "On air", comment: "State of the stream")).fontWeight(.semibold).foregroundStyle(Palette.live)
                    Text(since, style: .timer).monospacedDigit()
                }
                if live < all { Text(String(localized: "\(live) of \(all) connected", comment: "Of the destinations of a stream")).foregroundStyle(Palette.warning) }
                if let viewers = studio.audience.viewers {
                    Label(viewers.formatted(), systemImage: "eye").monospacedDigit().help(String(localized: "Watching now, on all platforms that tell it", comment: "Tooltip — a number of viewers"))
                }
                let speed = broadcast.destinations.reduce(0) { $0 + (broadcast.state($1.id) == .live ? broadcast.lines[$1.id]?.speed ?? 0 : 0) }
                if speed > 0 { Label(speed.megabits, systemImage: "arrow.up").monospacedDigit().help(String(localized: "What leaves this Mac, for all destinations together", comment: "Tooltip — a speed")) }
            } else if !studio.isReady {
                Text(broadcast.destinations.isEmpty ? String(localized: "Add a destination to go live.", comment: "Under the title of the page of the stream")
                     : String(localized: "Switch on a destination that has its key.", comment: "Under the title of the page of the stream"))
            } else {
                Text(String(localized: "One picture, sent to every destination at once.", comment: "Under the title of the page of the stream"))
            }
            if studio.silentSince != nil {
                Label(String(localized: "Nothing is heard", comment: "Warning — the stream has no sound"), systemImage: "speaker.slash.fill").foregroundStyle(Palette.warning)
            }
            if studio.lateLately > 30 {
                Label(String(localized: "This Mac is too busy", comment: "Warning — it cannot draw all pictures of the stream"), systemImage: "gauge.with.dots.needle.100percent").foregroundStyle(Palette.warning)
                    .help(String(localized: "Pictures it did not draw in the last ten seconds: \(studio.lateLately). Close other programs, or choose a smaller picture.", comment: "Tooltip"))
            }
        }
        .labelStyle(TightLabelStyle())
    }
}

/// The sign close to its words.
struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.icon.imageScale(.small); configuration.title } }
}

extension Double {
    /// Of bits a second.
    var megabits: String { "\((self / 1_000_000).formatted(.number.precision(.fractionLength(1)))) Mbit/s" }
}

private struct LiveButton: View {
    @Environment(StreamStudio.self) private var studio
    @State private var asksToBegin = false
    @State private var asksToEnd = false

    var body: some View {
        if studio.broadcast.isOnAir {
            Button(String(localized: "End the stream", comment: "Button")) { asksToEnd = true }.buttonStyle(.tile)
                .confirmationDialog(String(localized: "End the stream everywhere?", comment: "Dialog title"), isPresented: $asksToEnd) {
                    Button(String(localized: "End the stream", comment: "Button"), role: .destructive) { studio.broadcast.end() }
                }
        } else {
            Button(String(localized: "Go live", comment: "Button — the stream begins")) { asksToBegin = true }.buttonStyle(.primary)
                .disabled(!studio.isReady)
                .confirmationDialog(String(localized: "Go live on \(names)?", comment: "Dialog title — names of platforms"), isPresented: $asksToBegin) {
                    Button(String(localized: "Go live", comment: "Button — the stream begins")) { studio.goLive() }
                } message: {
                    Text(String(localized: "People see and hear it from this moment on.", comment: "Dialog message — the stream begins"))
                }
        }
    }

    private var names: String { studio.broadcast.ready.map(\.name).formatted(.list(type: .and)) }
}

struct RecordButton: View {
    @Environment(StreamStudio.self) private var studio

    var body: some View {
        if let since = studio.broadcast.recordingSince {
            Button { Task { await studio.endRecording() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill").foregroundStyle(Palette.live)
                    Text(since, style: .timer).monospacedDigit()
                }
            }
            .buttonStyle(.tile)
            .help(String(localized: "End the recording", comment: "Tooltip"))
            .accessibilityLabel(String(localized: "End the recording", comment: "Tooltip"))
        } else {
            Button(String(localized: "Record", comment: "Button"), systemImage: "record.circle") { studio.record() }
                .buttonStyle(.tile)
                .help(String(localized: "Records the picture and the sound of the stream, also without a stream.", comment: "Tooltip"))
        }
    }
}

// MARK: - The pictures

private struct StreamPictures: View {
    let width: CGFloat
    let highest: CGFloat
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    private var shapes: [StreamShape] {
        let used = Set(studio.broadcast.destinations.map(\.shape)).union(studio.recordsTall ? [.tall] : []).union(studio.formats.keys)
        return used.contains(.tall) ? [.wide, .tall] : [.wide]
    }

    var body: some View {
        let shapes = shapes
        // Both as high, side by side.
        let height = min(shapes.count > 1 ? (width - 16) / (16.0 / 9 + 9.0 / 16) : width * 9 / 16, highest).rounded()
        HStack(alignment: .top, spacing: 16) {
            ForEach(shapes, id: \.self) { shape in
                if let screen = pm.screens.stream(shape) { picture(screen, shape, height) }
            }
        }
        .onChange(of: shapes, initial: true) { for shape in shapes { pm.screens.addStream(shape) } }
    }

    private func picture(_ screen: OutputScreen, _ shape: StreamShape, _ height: CGFloat) -> some View {
        let isOnAir = pm.isOnAir(shape), corner = RoundedRectangle(cornerRadius: Corner.slide, style: .continuous)
        return VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Color.black
                if let engine = studio.engine, studio.formats[shape] != nil {
                    EnginePicture(engine: engine, shape: shape)
                } else {
                    ScreenPicture(screen: screen)
                }
            }
            .frame(width: shape == .wide ? height * 16 / 9 : height * 9 / 16, height: height)
            .clipShape(corner)
            .overlay { corner.strokeBorder(isOnAir ? Palette.live : Palette.hairline, lineWidth: isOnAir ? 3 : 1) }
            HStack(spacing: 6) {
                Text(shape.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                PictureWindowButton(id: screen.id)
                Menu { ScreenMenu(screen: screen) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
                    .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
            }
            .frame(width: shape == .wide ? height * 16 / 9 : height * 9 / 16, height: 24)
        }
    }
}
