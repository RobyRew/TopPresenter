//
//  TextBoxEditOverlay.swift
//  TopPresenter
//
//  Moving and sizing boxes on the canvas.
//

import SwiftUI

/// Overlay that draws every fixed box (built-in, custom text, media) and lets
/// the user move and resize them by direct manipulation, with right-click menus.
struct TextBoxEditOverlay: View {
    @Environment(PresentationManager.self) private var pm

    let canvasSize: CGSize
    /// When false (preview card), hidden boxes are not drawn at all — no dashed
    /// border ghosts in the previewer. The editor keeps them visible for editing.
    var showsHiddenBoxes: Bool = true
    /// Optional selection — the Layout Editor binds this; the preview card doesn't.
    var selection: Binding<BoxIdentity?> = .constant(nil)

    /// Stable coordinate space for drag math — translations measured here don't
    /// feed back into the gesture when the box moves under the cursor (no jitter).
    static let canvasSpace = "textBoxEditCanvas"

    /// The ACTIVE profile's boxes — already restricted to the sections relevant
    /// to that presenter (Songs has no Bible translation box, etc.).
    @State private var renaming: BoxIdentity?

    private var identities: [BoxIdentity] {
        var result = pm.orderedBoxTokens().compactMap { boxIdentity(fromToken: $0) }
        if !showsHiddenBoxes {
            result = result.filter { pm.isBoxVisible($0) }
        }
        return result
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(identities, id: \.self) { identity in
                TextBoxHandle(identity: identity, canvasSize: canvasSize, selection: selection, renaming: $renaming)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
        .coordinateSpace(name: Self.canvasSpace)
        .renameBoxAlert($renaming)
    }
}

/// One interactive box: drag the body to move, drag a corner handle to resize,
/// click to select, right-click for the full action menu.
struct TextBoxHandle: View {
    @Environment(PresentationManager.self) private var pm

    let identity: BoxIdentity
    let canvasSize: CGSize
    var selection: Binding<BoxIdentity?>
    @Binding var renaming: BoxIdentity?

    /// Frame at the start of the current gesture (move or resize).
    @State private var gestureStartFrame: PresentationManager.TextBoxFrame?

    private var isSelected: Bool { selection.wrappedValue == identity }
    private var isHidden: Bool { !pm.isBoxVisible(identity) }

    private enum Corner: CaseIterable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var resizePosition: FrameResizePosition {
            switch self {
            case .topLeading: return .topLeading
            case .topTrailing: return .topTrailing
            case .bottomLeading: return .bottomLeading
            case .bottomTrailing: return .bottomTrailing
            }
        }
    }

    var body: some View {
        let frame = pm.boxFrame(for: identity)
        let rect = frame.rect(in: canvasSize)
        let color = boxColor(for: identity, pm: pm)

        ZStack {
            // Box body — faint fill + colored border; drag to move, click to select
            RoundedRectangle(cornerRadius: 3)
                .fill(color.opacity(isSelected ? 0.14 : 0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(
                            color.opacity(isSelected ? 1.0 : 0.7),
                            style: StrokeStyle(lineWidth: isSelected ? 2.5 : 1.5, dash: isHidden ? [4, 3] : [])
                        )
                )
                .contentShape(Rectangle())
                .pointerStyle(.grabIdle)
                .onTapGesture { selection.wrappedValue = identity }
                .gesture(moveGesture)
                .help(boxSourceDescription(for: identity, pm: pm))

            Label(boxLabel(for: identity, pm: pm), systemImage: isHidden ? "eye.slash" : boxIcon(for: identity, pm: pm))
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(color.opacity(0.85), in: Capsule())
                .padding(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)

            // Corner resize handles
            ForEach(Array(Corner.allCases.enumerated()), id: \.offset) { _, corner in
                handleView(for: corner, in: rect, color: color)
            }
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
        .opacity(isHidden ? 0.45 : 1.0)
        .contextMenu { BoxActionsMenu(identity: identity, selection: selection, renaming: $renaming) }
        .motion(Motion.quick, value: isSelected)
    }

    // MARK: Move

    private var moveGesture: some Gesture {
        // Translation measured in the overlay's stable coordinate space —
        // measuring in the box's own (moving) space causes jitter/shaking.
        DragGesture(minimumDistance: 1, coordinateSpace: .named(TextBoxEditOverlay.canvasSpace))
            .onChanged { value in
                let start = gestureStartFrame ?? pm.boxFrame(for: identity)
                if gestureStartFrame == nil {
                    gestureStartFrame = start
                    selection.wrappedValue = identity
                }

                var frame = start
                frame.x = start.x + value.translation.width / canvasSize.width
                frame.y = start.y + value.translation.height / canvasSize.height
                pm.setBoxFrame(frame, for: identity)
            }
            .onEnded { _ in
                gestureStartFrame = nil
                pm.storeLookNow()
            }
    }

    // MARK: Resize

    @ViewBuilder
    private func handleView(for corner: Corner, in rect: CGRect, color: Color) -> some View {
        let handleSize: CGFloat = 9
        RoundedRectangle(cornerRadius: 2)
            .fill(.white)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(color, lineWidth: 1.5))
            .frame(width: handleSize, height: handleSize)
            .contentShape(Rectangle().inset(by: -5))
            .pointerStyle(.frameResize(position: corner.resizePosition))
            .gesture(resizeGesture(for: corner))
            .offset(handleOffset(for: corner, in: rect))
    }

    private func handleOffset(for corner: Corner, in rect: CGRect) -> CGSize {
        let halfW = rect.width / 2
        let halfH = rect.height / 2
        switch corner {
        case .topLeading: return CGSize(width: -halfW, height: -halfH)
        case .topTrailing: return CGSize(width: halfW, height: -halfH)
        case .bottomLeading: return CGSize(width: -halfW, height: halfH)
        case .bottomTrailing: return CGSize(width: halfW, height: halfH)
        }
    }

    private func resizeGesture(for corner: Corner) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(TextBoxEditOverlay.canvasSpace))
            .onChanged { value in
                let start = gestureStartFrame ?? pm.boxFrame(for: identity)
                if gestureStartFrame == nil {
                    gestureStartFrame = start
                    selection.wrappedValue = identity
                }

                let dx = value.translation.width / canvasSize.width
                let dy = value.translation.height / canvasSize.height
                let minSize = PresentationManager.TextBoxFrame.minSize
                var frame = start

                switch corner {
                case .topLeading:
                    frame.x = min(start.x + dx, start.x + start.width - minSize)
                    frame.y = min(start.y + dy, start.y + start.height - minSize)
                    frame.width = start.width - (frame.x - start.x)
                    frame.height = start.height - (frame.y - start.y)
                case .topTrailing:
                    frame.y = min(start.y + dy, start.y + start.height - minSize)
                    frame.width = max(start.width + dx, minSize)
                    frame.height = start.height - (frame.y - start.y)
                case .bottomLeading:
                    frame.x = min(start.x + dx, start.x + start.width - minSize)
                    frame.width = start.width - (frame.x - start.x)
                    frame.height = max(start.height + dy, minSize)
                case .bottomTrailing:
                    frame.width = max(start.width + dx, minSize)
                    frame.height = max(start.height + dy, minSize)
                }
                pm.setBoxFrame(frame, for: identity)
            }
            .onEnded { _ in
                gestureStartFrame = nil
                pm.storeLookNow()
            }
    }
}
