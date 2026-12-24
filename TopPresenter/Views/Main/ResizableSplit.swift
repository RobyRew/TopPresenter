//
//  ResizableSplit.swift
//  TopPresenter
//
//  The split of every module: its list on the left (a third of the width at
//  first), its content on the right, with a divider to drag. The place is kept
//  per module as a fraction, so another window size keeps the proportion.
//

import SwiftUI

struct ResizableSplit<Leading: View, Trailing: View>: View {
    /// The key in the settings for the fraction of the left side.
    let storageKey: String
    var defaultFraction: Double = 1.0 / 3.0
    var minLeading: CGFloat = 240
    var maxFraction: CGFloat = 0.55
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    @State private var fraction: Double = 0

    var body: some View {
        GeometryReader { geo in
            let total = geo.size.width
            let width = min(max((fraction > 0 ? fraction : stored) * total, minLeading), total * maxFraction)
            HStack(spacing: 0) {
                leading().frame(width: max(width, 0))
                PaneDivider(drags: .horizontal, value: { width }) { start, moved in
                    guard total > 0 else { return }
                    fraction = min(max(start + moved, minLeading), total * maxFraction) / total
                    UserDefaults.standard.set(fraction, forKey: storageKey)
                }
                trailing().frame(maxWidth: .infinity)
            }
        }
        .onAppear { fraction = stored }
    }

    private var stored: Double {
        let value = UserDefaults.standard.double(forKey: storageKey)
        return value > 0 ? value : defaultFraction
    }
}

/// A line between two panes with a wider strip to take hold of. Hands over
/// what `value` was when the drag began and how far it has gone; the limits
/// are the caller's.
struct PaneDivider: View {
    let drags: Axis
    let value: () -> Double
    let onDrag: (_ start: Double, _ moved: Double) -> Void

    @State private var start: Double?
    @State private var isPointed = false

    private var isAcross: Bool { drags == .horizontal }

    var body: some View {
        Color.clear
            .frame(width: isAcross ? 7 : nil, height: isAcross ? nil : 7)
            .overlay {
                Rectangle()
                    .fill(isPointed || start != nil ? AnyShapeStyle(appAccent.opacity(0.6)) : AnyShapeStyle(.separator))
                    .frame(width: isAcross ? 1 : nil, height: isAcross ? nil : 1)
            }
            .contentShape(Rectangle())
            .onHover { inside in
                // In a drag the pointer leaves the strip; the cursor stays.
                guard start == nil, inside != isPointed else { return }
                isPointed = inside
                if inside { (isAcross ? NSCursor.resizeLeftRight : .resizeUpDown).push() } else { NSCursor.pop() }
            }
            // GLOBAL: the strip moves while it is dragged, and measured against
            // itself the distance fed back into the drag and it shook.
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let from = start ?? value()
                    start = from
                    onDrag(from, isAcross ? drag.translation.width : drag.translation.height)
                }
                .onEnded { _ in start = nil })
            .onDisappear { if isPointed { NSCursor.pop() } }
    }
}
