//
//  LivePage.swift
//  TopPresenter
//
//  Studio ▸ Live: everything of the stream in one room. The picture and its
//  scenes in the middle, how each destination is doing on one side, and those
//  who watch on the other. It is the same in a window of its own, for a second
//  display.
//

import SwiftUI

struct LivePage: View {
    var isWindow = false
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio
    @Environment(\.openWindow) private var openWindow
    @State private var focus: LiveFocus?
    @State private var showsSettings = false
    @State private var me = UUID().uuidString

    var body: some View {
        Stage {
            StageHeader(title: AppState.SidebarItem.stream.localizedName) {
                LiveFacts()
            } actions: {
                if !isWindow {
                    Button(String(localized: "Open in a window of its own", comment: "Tooltip — the page of the stream"), systemImage: "macwindow.badge.plus") { openWindow(id: WindowIdentifiers.live) }
                        .labelStyle(.iconOnly).help(String(localized: "Open in a window of its own", comment: "Tooltip — the page of the stream"))
                }
                Button(String(localized: "Picture, recordings, accounts", comment: "Tooltip — the settings of the stream"), systemImage: "gearshape") { showsSettings = true }
                    .labelStyle(.iconOnly).help(String(localized: "Picture, recordings, accounts", comment: "Tooltip — the settings of the stream"))
                    .padding(.trailing, 6)
                RecordButton()
                LiveButton()
            }
        } content: { width in
            LiveRoom(width: width, focus: $focus) { showsSettings = true }
        }
        .pageDetail(studio.broadcast.isOnAir ? String(localized: "On air", comment: "State of the stream") : "")
        .sheet(isPresented: $showsSettings) { LiveSettings() }
        .onAppear {
            pm.screens.addStream(.wide)
            studio.look(true)
            studio.audience.watch(true, because: me)
        }
        .onDisappear {
            studio.look(false)
            studio.audience.watch(false, because: me)
        }
        .onChange(of: studio.broadcast.destinations.map(\.id)) { _, ids in if let one = focus?.destination, !ids.contains(one) { focus = nil } }
    }
}

/// Side by side as far as there is room: three columns in a wide window, two
/// beside the output column, one in a narrow place.
private struct LiveRoom: View {
    let width: CGFloat
    @Binding var focus: LiveFocus?
    let settings: () -> Void

    var body: some View {
        if width >= 1180 {
            let side = min(max(width * 0.25, 320), 400)
            HStack(alignment: .top, spacing: 20) {
                ScrollView { StreamCards(focus: $focus).padding(.vertical, 20) }.frame(width: side)
                middle(width - side * 2 - 40)
                LiveChat(focus: $focus, settings: settings).frame(width: side).padding(.vertical, 16)
            }
            .frame(width: width)
        } else if width >= 720 {
            let side = min(max(width * 0.38, 300), 340)
            HStack(alignment: .top, spacing: 20) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        StreamPictures(width: width - side - 20)
                        SceneCards()
                        StreamCards(focus: $focus)
                        SoundSummary()
                    }
                    .padding(.vertical, 20)
                }
                LiveChat(focus: $focus, settings: settings).frame(width: side).padding(.vertical, 16)
            }
            .frame(width: width)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    StreamPictures(width: width)
                    SceneCards()
                    LiveChat(focus: $focus, settings: settings).frame(height: 460)
                    StreamCards(focus: $focus)
                    SoundSummary()
                }
                .frame(width: width, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
            }
        }
    }

    private func middle(_ width: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                StreamPictures(width: width)
                SceneCards()
                SoundSummary()
            }
            .padding(.vertical, 20)
        }
        .frame(width: width)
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
    @Environment(PresentationManager.self) private var pm
    @Environment(StreamStudio.self) private var studio

    private var shapes: [StreamShape] {
        let used = Set(studio.broadcast.destinations.map(\.shape)).union(studio.recordsTall ? [.tall] : []).union(studio.formats.keys)
        return used.contains(.tall) ? [.wide, .tall] : [.wide]
    }

    var body: some View {
        let shapes = shapes
        // Both as high, side by side.
        let height = shapes.count > 1 ? (width - 16) / (16.0 / 9 + 9.0 / 16) : width * 9 / 16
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
                Menu { ScreenMenu(screen: screen) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize().padding(.trailing, -9)
                    .accessibilityLabel(String(localized: "Mai multe", comment: "Menu button"))
            }
            .frame(width: shape == .wide ? height * 16 / 9 : height * 9 / 16, height: 24)
        }
    }
}
