//
//  TextBoxEditOverlay.swift
//  TopPresenter
//
//  Moving and sizing boxes on the canvas.
//

import SwiftUI

/// The frames of the boxes over the slide. Only the chosen one has corners to
/// drag, a strong line and its name; the others a thin line, so that the slide
/// can be seen.
struct TextBoxEditOverlay: View {
    @Environment(PresentationManager.self) private var pm

    let canvasSize: CGSize
    @Binding var selection: BoxIdentity?
    @State private var renaming: BoxIdentity?

    /// Stable coordinate space for drag math — translations measured here don't
    /// feed back into the gesture when the box moves under the cursor (no jitter).
    static let canvasSpace = "textBoxEditCanvas"

    /// The ACTIVE profile's boxes — already restricted to the sections relevant
    /// to that presenter (Songs has no Bible translation box, etc.). A hidden one
    /// only while it is chosen in the list: a drag at a corner took one that
    /// nobody saw.
    private var boxes: [BoxIdentity] {
        pm.orderedBoxTokens().compactMap(boxIdentity(fromToken:)).filter { pm.isBoxVisible($0) || $0 == selection }
    }

    var body: some View {
        let boxes = boxes
        ZStack(alignment: .topLeading) {
            ForEach(boxes, id: \.self) { BoxBody(identity: $0, canvasSize: canvasSize, selection: $selection, renaming: $renaming) }
            // Over all of them: its corners can lie on another box.
            if let selection, boxes.contains(selection) { ChosenBox(identity: selection, canvasSize: canvasSize).id(selection) }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        .coordinateSpace(name: Self.canvasSpace)
        .renameBoxAlert($renaming)
    }
}

/// Where a box is: drag it to move it, click to choose it, right-click for the
/// menu.
private struct BoxBody: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity
    let canvasSize: CGSize
    @Binding var selection: BoxIdentity?
    @Binding var renaming: BoxIdentity?
    /// Where it was when the drag began.
    @State private var start: PresentationManager.TextBoxFrame?
    @State private var isPointed = false

    var body: some View {
        let rect = pm.boxFrame(for: identity).rect(in: canvasSize), shape = RoundedRectangle(cornerRadius: 3)
        ZStack {
            if selection != identity {
                // A dark line beside the light one, for a slide that is light.
                shape.strokeBorder(.black.opacity(isPointed ? 0.5 : 0.2), lineWidth: 2)
                shape.strokeBorder(.white.opacity(isPointed ? 0.85 : 0.35), lineWidth: 1)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .overlay(alignment: .topLeading) { if isPointed, selection != identity { BoxTag(identity: identity) } }
        .contentShape(.rect)
        .pointerStyle(.grabIdle)
        .onHover { isPointed = $0 }
        .onTapGesture { selection = identity }
        .gesture(move)
        .help(boxSourceDescription(for: identity, pm: pm))
        .contextMenu { BoxActionsMenu(identity: identity, selection: $selection, renaming: $renaming) }
        .position(x: rect.midX, y: rect.midY)
    }

    private var move: some Gesture {
        // Translation measured in the overlay's stable coordinate space —
        // measuring in the box's own (moving) space causes jitter/shaking.
        DragGesture(minimumDistance: 1, coordinateSpace: .named(TextBoxEditOverlay.canvasSpace))
            .onChanged { value in
                let from = start ?? pm.boxFrame(for: identity)
                if start == nil {
                    start = from
                    selection = identity
                }
                var frame = from
                frame.x = from.x + value.translation.width / canvasSize.width
                frame.y = from.y + value.translation.height / canvasSize.height
                pm.setBoxFrame(frame, for: identity)
            }
            .onEnded { _ in
                start = nil
                pm.storeLookNow()
            }
    }
}

/// Its name, over its upper left corner and not on its words.
private struct BoxTag: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity

    var body: some View {
        HStack(spacing: 5) {
            if pm.isBoxVisible(identity) {
                RoundedRectangle(cornerRadius: 2).fill(boxColor(for: identity, pm: pm)).frame(width: 8, height: 8)
            } else {
                Image(systemName: "eye.slash")
            }
            Text(boxLabel(for: identity, pm: pm))
        }
        .font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize()
        .padding(.horizontal, 6).frame(height: 18)
        .background(Palette.raised, in: .rect(cornerRadius: 4, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Palette.hairline) }
        .offset(y: -22)
        .allowsHitTesting(false)
    }
}

/// The line, the name and the four corners of the chosen box.
private struct ChosenBox: View {
    @Environment(PresentationManager.self) private var pm
    let identity: BoxIdentity
    let canvasSize: CGSize
    @State private var start: PresentationManager.TextBoxFrame?

    private enum Corner: CaseIterable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var pointer: FrameResizePosition {
            switch self {
            case .topLeading: .topLeading
            case .topTrailing: .topTrailing
            case .bottomLeading: .bottomLeading
            case .bottomTrailing: .bottomTrailing
            }
        }
        var alignment: Alignment {
            switch self {
            case .topLeading: .topLeading
            case .topTrailing: .topTrailing
            case .bottomLeading: .bottomLeading
            case .bottomTrailing: .bottomTrailing
            }
        }
        /// Its middle on the corner of the box.
        var offset: CGSize {
            CGSize(width: self == .topLeading || self == .bottomLeading ? -4 : 4, height: self == .topLeading || self == .topTrailing ? -4 : 4)
        }
    }

    var body: some View {
        let rect = pm.boxFrame(for: identity).rect(in: canvasSize), color = boxColor(for: identity, pm: pm)
        RoundedRectangle(cornerRadius: 3)
            .strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: pm.isBoxVisible(identity) ? [] : [5, 4]))
            .allowsHitTesting(false)
            .overlay(alignment: .topLeading) { BoxTag(identity: identity) }
            .overlay {
                ForEach(Corner.allCases, id: \.self) { corner in
                    handle(corner, color).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: corner.alignment)
                }
            }
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }

    private func handle(_ corner: Corner, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(.white)
            .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(color, lineWidth: 1.5) }
            .frame(width: 8, height: 8)
            .contentShape(Rectangle().inset(by: -6))
            .pointerStyle(.frameResize(position: corner.pointer))
            .gesture(resize(corner))
            .offset(corner.offset)
    }

    private func resize(_ corner: Corner) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(TextBoxEditOverlay.canvasSpace))
            .onChanged { value in
                let from = start ?? pm.boxFrame(for: identity)
                if start == nil { start = from }
                let dx = value.translation.width / canvasSize.width, dy = value.translation.height / canvasSize.height
                let least = PresentationManager.TextBoxFrame.minSize
                var frame = from
                if corner == .topLeading || corner == .bottomLeading {
                    frame.x = min(from.x + dx, from.x + from.width - least)
                    frame.width = from.width - (frame.x - from.x)
                } else {
                    frame.width = max(from.width + dx, least)
                }
                if corner == .topLeading || corner == .topTrailing {
                    frame.y = min(from.y + dy, from.y + from.height - least)
                    frame.height = from.height - (frame.y - from.y)
                } else {
                    frame.height = max(from.height + dy, least)
                }
                pm.setBoxFrame(frame, for: identity)
            }
            .onEnded { _ in
                start = nil
                pm.storeLookNow()
            }
    }
}
