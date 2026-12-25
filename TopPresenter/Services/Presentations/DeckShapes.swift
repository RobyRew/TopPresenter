//
//  DeckShapes.swift
//  TopPresenter
//
//  The rest of PowerPoint's own shapes: brackets, arcs, bent and curved arrows,
//  cut corners, flow charts, signs. What the handles do is that of ECMA-376.
//

import CoreGraphics
import Foundation

nonisolated extension DeckOutlines {
    /// nil: one that is not here.
    static func further(_ name: String, _ handles: [String: Double], _ f: CGRect) -> Drawing? {
        let w = Double(f.width), h = Double(f.height), short = min(w, h), path = CGMutablePath()
        /// See `Drawing`.
        var isFramed = true, beside: [CGPath] = [], tones: [(path: CGPath, light: Double)] = []
        guard w > 0, h > 0 else { return nil }
        func handle(_ name: String, _ usual: Double) -> Double { min(max(handles[name] ?? (name == "adj1" ? handles["adj"] : nil) ?? usual, -20), 20) }
        /// Degrees. In the files an angle is counted in 60,000 parts of one.
        func angle(_ name: String, _ usual: Double) -> Double { (handles[name] ?? (name == "adj1" ? handles["adj"] : nil)).map { $0 / 0.6 } ?? usual }
        /// Where a line turns, in points. A narrow one can turn far outside of its
        /// box: 0.25 inch beside one that is a hundredth as wide is a part of 144.
        func turn(_ name: String, _ size: Double) -> Double { min(max((handles[name] ?? (name == "adj1" ? handles["adj"] : nil) ?? 0.5) * size, -10_000), 10_000) }
        /// An angle in a file is that of a line from the middle, and not the
        /// number the ellipse is drawn by: only in a circle they are the same.
        func seen(_ degrees: Double, _ across: Double, _ down: Double) -> Double { atan2(across * sin(degrees * .pi / 180), down * cos(degrees * .pi / 180)) * 180 / .pi }
        /// Parts of the box.
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: f.minX + x * w, y: f.minY + y * h) }
        /// Points from its corner.
        func q(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: f.minX + x, y: f.minY + y) }
        func lines(_ points: [CGPoint], closed: Bool = true) { path.addLines(between: points); if closed { path.closeSubpath() } }
        /// Clockwise from the right; it goes on from where the path is.
        func arc(_ x: Double, _ y: Double, _ across: Double, _ down: Double, from start: Double, by sweep: Double) {
            guard across > 0, down > 0 else { return }
            let place = CGAffineTransform(translationX: f.minX + x, y: f.minY + y).scaledBy(x: across, y: down)
            path.addRelativeArc(center: .zero, radius: 1, startAngle: start * .pi / 180, delta: sweep * .pi / 180, transform: place)
        }
        func ring(_ x: Double, _ y: Double, _ across: Double, _ down: Double) { path.addEllipse(in: CGRect(x: f.minX + x - across, y: f.minY + y - down, width: across * 2, height: down * 2)) }
        func sweep(_ start: Double, _ end: Double) -> Double { let way = (end - start).truncatingRemainder(dividingBy: 360); return way <= 0 ? way + 360 : way }
        /// Each corner rounded, cut or let in, from the upper left clockwise.
        enum Corner { case round(Double), cut(Double), hollow(Double) }
        func box(_ corners: [Corner]) {
            for (place, corner) in corners.enumerated() {
                let size: Double = switch corner { case .round(let size), .cut(let size), .hollow(let size): min(max(size, 0), short / 2) }
                let tip = [q(0, 0), q(w, 0), q(w, h), q(0, h)][place], back = [(0.0, 1.0), (-1.0, 0.0), (0.0, -1.0), (1.0, 0.0)][place], on = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)][place]
                let first = CGPoint(x: tip.x + back.0 * size, y: tip.y + back.1 * size), last = CGPoint(x: tip.x + on.0 * size, y: tip.y + on.1 * size)
                if place == 0 { path.move(to: first) } else { path.addLine(to: first) }
                switch corner {
                case .cut: path.addLine(to: last)
                case .round: if size > 0 { path.addArc(tangent1End: tip, tangent2End: last, radius: size) }
                case .hollow: if size > 0 { path.addArc(tangent1End: CGPoint(x: first.x + on.0 * size, y: first.y + on.1 * size), tangent2End: last, radius: size) }
                }
            }
            path.closeSubpath()
        }
        /// Corners on an ellipse that is `wide` and `high` times the box, so that
        /// the outermost ones touch its sides. nil for `inner`: no star.
        func star(_ count: Int, _ inner: Double? = nil, wide: Double = 1, high: Double = 1, isLow: Bool = false, from start: Double = -.pi / 2) {
            let wide = handles["hf"] ?? wide, high = handles["vf"] ?? high, all = inner == nil ? count : count * 2, middle = isLow ? high / 2 : 0.5
            lines((0 ..< all).map { i in
                let angle = start + Double(i) * 2 * .pi / Double(all), reach = inner.flatMap { i % 2 == 1 ? $0 : nil } ?? 0.5
                return p(0.5 + cos(angle) * reach * wide, middle + sin(angle) * reach * high)
            })
        }
        /// A path of its own, beside the one that is filled.
        func own(_ points: [CGPoint], closed: Bool = false) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            if closed { path.closeSubpath() }
            return path
        }
        func brace(_ left: Double, _ right: Double, middle: Double, _ size: Double) {
            // Bent to the left of `right`; its tip is at `left`.
            let half: Double = (left + right) / 2, most: Double = min(middle, 1 - middle) * h / 2, size = min(size, most)
            path.move(to: q(right, h))
            path.addQuadCurve(to: q(half, h - size), control: q(half, h))
            path.addLine(to: q(half, middle * h + size))
            path.addQuadCurve(to: q(left, middle * h), control: q(half, middle * h))
            path.addQuadCurve(to: q(half, middle * h - size), control: q(half, middle * h))
            path.addLine(to: q(half, size))
            path.addQuadCurve(to: q(right, 0), control: q(half, 0))
        }
        func bracket(_ back: Double, _ front: Double, _ size: Double) {
            let size = min(size, h / 2)
            path.move(to: q(front, h))
            path.addQuadCurve(to: q(back, h - size), control: q(back, h))
            path.addLine(to: q(back, size))
            path.addQuadCurve(to: q(front, 0), control: q(back, 0))
        }

        switch name {
        // Only lines.
        case "leftBrace": brace(0, w, middle: handle("adj2", 0.5), short * handle("adj1", 0.08333)); return Drawing(path: path, isOpen: true)
        case "rightBrace": brace(w, 0, middle: handle("adj2", 0.5), short * handle("adj1", 0.08333)); return Drawing(path: path, isOpen: true)
        case "leftBracket": bracket(0, w, short * handle("adj1", 0.08333)); return Drawing(path: path, isOpen: true)
        case "rightBracket": bracket(w, 0, short * handle("adj1", 0.08333)); return Drawing(path: path, isOpen: true)
        case "bracketPair":
            let size = short * handle("adj1", 0.16667)
            bracket(0, size, size); bracket(w, w - size, size)
            return Drawing(path: path, isOpen: true)
        case "bracePair":
            let size = short * handle("adj1", 0.08333)
            brace(0, size * 2, middle: 0.5, size); brace(w, w - size * 2, middle: 0.5, size)
            return Drawing(path: path, isOpen: true)
        case "arc":
            let start = seen(angle("adj1", 270), w, h)
            arc(w / 2, h / 2, w / 2, h / 2, from: start, by: sweep(start, seen(angle("adj2", 0), w, h)))
            return Drawing(path: path, isOpen: true)
        case "curvedConnector2":
            path.move(to: p(0, 0)); path.addCurve(to: p(1, 1), control1: p(0.5, 0), control2: p(1, 0.5))
            return Drawing(path: path, isOpen: true)
        case "curvedConnector3":
            let x = turn("adj1", w)
            path.move(to: q(0, 0))
            path.addCurve(to: q(x, h / 2), control1: q(x / 2, 0), control2: q(x, h / 4))
            path.addCurve(to: q(w, h), control1: q(x, h * 3 / 4), control2: q((w + x) / 2, h))
            return Drawing(path: path, isOpen: true)
        case "curvedConnector4", "curvedConnector5":
            // The fourth ends going down, the fifth turns once more.
            let x = turn("adj1", w), y = turn("adj2", h), isLast = name == "curvedConnector4", far = isLast ? w : turn("adj3", w), middle = (x + far) / 2, low = (y + h) / 2
            path.move(to: q(0, 0))
            path.addCurve(to: q(x, y / 2), control1: q(x / 2, 0), control2: q(x, y / 4))
            path.addCurve(to: q(middle, y), control1: q(x, y * 3 / 4), control2: q((x + middle) / 2, y))
            guard !isLast else { path.addCurve(to: q(w, h), control1: q((middle + w) / 2, y), control2: q(w, low)); return Drawing(path: path, isOpen: true) }
            path.addCurve(to: q(far, low), control1: q((far + middle) / 2, y), control2: q(far, (low + y) / 2))
            path.addCurve(to: q(w, h), control1: q(far, (low + h) / 2), control2: q((far + w) / 2, h))
            return Drawing(path: path, isOpen: true)
        case "bentConnector4":
            let x = turn("adj1", w), y = turn("adj2", h)
            lines([q(0, 0), q(x, 0), q(x, y), q(w, y), q(w, h)], closed: false)
            return Drawing(path: path, isOpen: true)
        case "bentConnector5":
            let x = turn("adj1", w), y = turn("adj2", h), far = turn("adj3", w)
            lines([q(0, 0), q(x, 0), q(x, y), q(far, y), q(far, h), q(w, h)], closed: false)
            return Drawing(path: path, isOpen: true)
        case "lineInv":
            lines([p(0, 1), p(1, 0)], closed: false)
            return Drawing(path: path, isOpen: true)

        // Corners.
        case "round1Rect": box([.cut(0), .round(short * handle("adj1", 0.16667)), .cut(0), .cut(0)])
        case "round2SameRect":
            let above = Corner.round(short * handle("adj1", 0.16667)), below = Corner.round(short * handle("adj2", 0))
            box([above, above, below, below])
        case "round2DiagRect":
            let one = Corner.round(short * handle("adj1", 0.16667)), other = Corner.round(short * handle("adj2", 0))
            box([one, other, one, other])
        case "snip1Rect": box([.cut(0), .cut(short * handle("adj1", 0.16667)), .cut(0), .cut(0)])
        case "snip2SameRect":
            let above = Corner.cut(short * handle("adj1", 0.16667)), below = Corner.cut(short * handle("adj2", 0))
            box([above, above, below, below])
        case "snip2DiagRect":
            let one = Corner.cut(short * handle("adj1", 0)), other = Corner.cut(short * handle("adj2", 0.16667))
            box([one, other, one, other])
        case "snipRoundRect": box([.round(short * handle("adj1", 0.16667)), .cut(short * handle("adj2", 0.16667)), .cut(0), .cut(0)])
        case "plaque": box(Array(repeating: .hollow(short * handle("adj1", 0.16667)), count: 4))
        case "foldedCorner":
            let fold = short * min(max(handle("adj1", 0.16667), 0), 0.5), crease = [q(w - fold, h), q(w - fold * 0.8, h - fold * 0.8), q(w, h - fold)]
            lines([q(0, 0), q(w, 0), q(w, h - fold), q(w - fold, h), q(0, h)])
            (beside, tones) = ([own(crease)], [(own(crease, closed: true), -0.2)])
        case "bevel":
            let d = short * handle("adj1", 0.125), outer = [q(0, 0), q(w, 0), q(w, h), q(0, h)], inner = [q(d, d), q(w - d, d), q(w - d, h - d), q(d, h - d)]
            for (i, light) in [0.2, -0.4, -0.2, 0.4].enumerated() {
                let side = [outer[i], outer[(i + 1) % 4], inner[(i + 1) % 4], inner[i]]
                lines(side)
                tones.append((own(side, closed: true), light))
            }
            lines(inner)
        case "halfFrame":
            let y = short * handle("adj1", 0.33333), x = short * handle("adj2", 0.33333)
            lines([q(0, 0), q(w, 0), q(w - y * w / h, y), q(x, y), q(x, h - x * h / w), q(0, h)])
        case "corner":
            let y = h - short * handle("adj1", 0.5), x = short * handle("adj2", 0.5)
            lines([q(0, 0), q(x, 0), q(x, y), q(w, y), q(w, h), q(0, h)])
        case "diagStripe":
            let part = handle("adj1", 0.5)
            lines([p(0, part), p(part, 0), p(1, 0), p(0, 1)])

        // Round ones.
        case "blockArc":
            let from = angle("adj1", 180), to = angle("adj2", 0), thick = min(max(handle("adj3", 0.25), 0), 0.5) * short, across = w / 2 - thick, down = h / 2 - thick
            let start = seen(from, w, h), end = seen(to, across, down)
            arc(w / 2, h / 2, w / 2, h / 2, from: start, by: sweep(start, seen(to, w, h)))
            if across > 0, down > 0 { arc(w / 2, h / 2, across, down, from: end, by: -sweep(seen(from, across, down), end)) } else { path.addLine(to: p(0.5, 0.5)) }
            path.closeSubpath()
        case "pie", "chord":
            let start = seen(angle("adj1", name == "pie" ? 0 : 45), w, h)
            if name == "pie" { path.move(to: p(0.5, 0.5)) }
            arc(w / 2, h / 2, w / 2, h / 2, from: start, by: sweep(start, seen(angle("adj2", 270), w, h)))
            path.closeSubpath()
        case "pieWedge":
            path.move(to: q(0, h)); arc(w, h, w, h, from: 180, by: 90); path.addLine(to: q(w, h)); path.closeSubpath()
        case "teardrop":
            let far = handle("adj1", 1)
            arc(w / 2, h / 2, w / 2, h / 2, from: 0, by: 270)
            path.addQuadCurve(to: p(0.5 + far / 2, 0.5 - far / 2), control: p(0.5 + far / 4, 0))
            path.addQuadCurve(to: p(1, 0.5), control: p(1, 0.5 - far / 4))
            path.closeSubpath()
        case "moon":
            let part = min(handle("adj1", 0.5), 0.875)
            path.move(to: p(1, 1))
            path.addCurve(to: p(1, 0), control1: p(-0.333, 1), control2: p(-0.333, 0))
            path.addCurve(to: p(1, 1), control1: p(part - (1 - part) * 0.333, 0.1), control2: p(part - (1 - part) * 0.333, 0.9))
            path.closeSubpath()
        case "sun":
            let part = handle("adj1", 0.25)
            ring(w / 2, h / 2, w * (0.5 - part), h * (0.5 - part))
            for i in 0 ..< 8 {
                let middle = Double(i) * .pi / 4, near = 0.5 - part * 0.75
                lines([p(0.5 + cos(middle) * 0.5, 0.5 + sin(middle) * 0.5), p(0.5 + cos(middle - 0.24) * near, 0.5 + sin(middle - 0.24) * near), p(0.5 + cos(middle + 0.24) * near, 0.5 + sin(middle + 0.24) * near)])
            }
        case "noSmoking":
            let thick = short * handle("adj1", 0.1875), across = w / 2 - thick, down = h / 2 - thick, off = asin(min(thick / 2 / max(min(across, down), 1), 1)) * 180 / .pi
            ring(w / 2, h / 2, w / 2, h / 2)
            for start in [45 + off, 225 + off] { path.move(to: q(w / 2 + across * cos(start * .pi / 180), h / 2 + down * sin(start * .pi / 180))); arc(w / 2, h / 2, across, down, from: start, by: 180 - off * 2); path.closeSubpath() }
        case "smileyFace":
            ring(w / 2, h / 2, w / 2, h / 2)
            let eyes = [0.3398, 0.6602].map { CGPath(ellipseIn: CGRect(x: f.minX + ($0 - 0.0521) * w, y: f.minY + (0.3505 - 0.0521) * h, width: w * 0.1042, height: h * 0.1042), transform: nil) }
            let bend = min(max(handle("adj1", 0.04653), -0.04653), 0.04653), mouth = CGMutablePath()
            mouth.move(to: p(0.23, 0.7646 - bend)); mouth.addQuadCurve(to: p(0.77, 0.7646 - bend), control: p(0.5, 0.7646 + bend * 3))
            (beside, tones) = ([mouth] + eyes, eyes.map { ($0, -0.2) })
        case "cloud", "cloudCallout":
            var all = CGPath(ellipseIn: CGRect(x: f.minX + w * 0.1, y: f.minY + h * 0.2, width: w * 0.8, height: h * 0.6), transform: nil)
            var puffs = [(0.0, 0.33, 0.24, 0.34), (0.08, 0.09, 0.32, 0.42), (0.32, 0.02, 0.26, 0.38), (0.54, 0.0, 0.2, 0.32), (0.68, 0.02, 0.24, 0.36), (0.76, 0.22, 0.24, 0.4), (0.68, 0.46, 0.24, 0.4), (0.42, 0.56, 0.28, 0.44), (0.16, 0.5, 0.3, 0.42), (0.03, 0.52, 0.22, 0.32)]
            if name == "cloudCallout" {
                let x = 0.5 + handle("adj1", -0.20833), y = 0.5 + handle("adj2", 0.625)
                for (part, size) in [(0.62, 0.1), (0.82, 0.066), (1.0, 0.04)] { puffs.append((0.5 + (x - 0.5) * part - size / 2, 0.5 + (y - 0.5) * part - size / 2, size, size)) }
            }
            for puff in puffs { all = all.union(CGPath(ellipseIn: CGRect(x: f.minX + puff.0 * w, y: f.minY + puff.1 * h, width: puff.2 * w, height: puff.3 * h), transform: nil)) }
            return Drawing(path: all)
        case "can", "flowChartMagneticDisk":
            let y = name == "can" ? min(short * handle("adj1", 0.25), h) / 2 : h / 6
            path.move(to: q(0, y))
            arc(w / 2, y, w / 2, y, from: 180, by: -180)
            arc(w / 2, h - y, w / 2, y, from: 0, by: 180)
            path.closeSubpath()
            ring(w / 2, y, w / 2, y)
            if name == "can" { tones = [(CGPath(ellipseIn: CGRect(x: f.minX, y: f.minY, width: w, height: y * 2), transform: nil), 0.4)] }
        case "cube":
            let d = short * handle("adj1", 0.25)
            path.addRect(CGRect(x: f.minX, y: f.minY + d, width: w - d, height: h - d))
            let top = [q(0, d), q(d, 0), q(w, 0), q(w - d, d)], side = [q(w - d, d), q(w, 0), q(w, h - d), q(w - d, h)]
            lines(top)
            lines(side)
            tones = [(own(top, closed: true), 0.2), (own(side, closed: true), -0.2)]

        // Arrows.
        case "upDownArrow":
            let thick = handle("adj1", 0.5) / 2, d = min(handle("adj2", 0.5) * short / h, 0.5)
            lines([p(0.5, 0), p(1, d), p(0.5 + thick, d), p(0.5 + thick, 1 - d), p(1, 1 - d), p(0.5, 1), p(0, 1 - d), p(0.5 - thick, 1 - d), p(0.5 - thick, d), p(0, d)])
        case "notchedRightArrow", "stripedRightArrow":
            let thick = handle("adj1", 0.5) / 2, d = handle("adj2", 0.5) * short / w, first = name == "notchedRightArrow" ? 0 : short / w * 0.15625
            if first > 0 { for (from, to) in [(0.0, 0.03125), (0.0625, 0.125)] { path.addRect(CGRect(x: f.minX + from * short, y: f.minY + (0.5 - thick) * h, width: (to - from) * short, height: thick * 2 * h)) } }
            lines([p(first, 0.5 - thick), p(1 - d, 0.5 - thick), p(1 - d, 0), p(1, 0.5), p(1 - d, 1), p(1 - d, 0.5 + thick), p(first, 0.5 + thick)] + (first == 0 ? [p(d * thick * 2, 0.5)] : []))
        case "quadArrow", "leftRightUpArrow":
            let half = short * handle("adj1", name == "quadArrow" ? 0.225 : 0.25) / 2, wide = short * handle("adj2", name == "quadArrow" ? 0.225 : 0.25), long = short * handle("adj3", name == "quadArrow" ? 0.225 : 0.25), x = w / 2
            let y = name == "quadArrow" ? h / 2 : h - wide
            let up = [q(x - half, long), q(x - wide, long), q(x, 0), q(x + wide, long), q(x + half, long), q(x + half, y - half), q(w - long, y - half), q(w - long, y - wide), q(w, y), q(w - long, y + wide), q(w - long, y + half)]
            let low = name == "quadArrow" ? [q(x + half, y + half), q(x + half, h - long), q(x + wide, h - long), q(x, h), q(x - wide, h - long), q(x - half, h - long), q(x - half, y + half)] : []
            lines(up + low + [q(long, y + half), q(long, y + wide), q(0, y), q(long, y - wide), q(long, y - half), q(x - half, y - half)])
        case "bentUpArrow":
            let thick = short * handle("adj1", 0.25), wide = short * handle("adj2", 0.25), long = short * handle("adj3", 0.25), x = w - wide
            lines([q(0, h - thick), q(x - thick / 2, h - thick), q(x - thick / 2, long), q(x - wide, long), q(x, 0), q(w, long), q(x + thick / 2, long), q(x + thick / 2, h), q(0, h)])
        case "leftUpArrow":
            let half = short * handle("adj1", 0.25) / 2, wide = short * handle("adj2", 0.25), long = short * handle("adj3", 0.25), x = w - wide, y = h - wide
            lines([q(0, y), q(long, y - wide), q(long, y - half), q(x - half, y - half), q(x - half, long), q(x - wide, long), q(x, 0), q(w, long), q(x + half, long), q(x + half, y + half), q(long, y + half), q(long, h)])
        case "bentArrow":
            let thick = short * handle("adj1", 0.25), wide = short * handle("adj2", 0.25), long = short * handle("adj3", 0.25), bend = max(min(short * handle("adj4", 0.4375), min(w - long, h - wide + thick / 2)), 0), top = wide - thick / 2
            path.move(to: q(0, h))
            path.addLine(to: q(0, top + bend)); if bend > 0 { path.addArc(tangent1End: q(0, top), tangent2End: q(bend, top), radius: bend) }
            for point in [q(w - long, top), q(w - long, 0), q(w, wide), q(w - long, wide * 2), q(w - long, wide + thick / 2)] { path.addLine(to: point) }
            let inner = max(bend - thick, 0)
            path.addLine(to: q(thick + inner, wide + thick / 2)); if inner > 0 { path.addArc(tangent1End: q(thick, wide + thick / 2), tangent2End: q(thick, h), radius: inner) }
            path.addLine(to: q(thick, h))
            path.closeSubpath()
        case "uturnArrow":
            let thick = short * handle("adj1", 0.25), wide = short * handle("adj2", 0.25), long = short * handle("adj3", 0.25), low = h * handle("adj5", 0.75), right = w - wide + thick / 2, bend = max(min(short * handle("adj4", 0.4375), right / 2), 0), inner = max(bend - thick, 0)
            path.move(to: q(0, h))
            path.addLine(to: q(0, bend)); if bend > 0 { path.addArc(tangent1End: q(0, 0), tangent2End: q(bend, 0), radius: bend) }
            path.addLine(to: q(right - bend, 0)); if bend > 0 { path.addArc(tangent1End: q(right, 0), tangent2End: q(right, bend), radius: bend) }
            for point in [q(right, low - long), q(w, low - long), q(w - wide, low), q(w - wide * 2, low - long), q(right - thick, low - long)] { path.addLine(to: point) }
            path.addLine(to: q(right - thick, thick + inner)); if inner > 0 { path.addArc(tangent1End: q(right - thick, thick), tangent2End: q(right - thick - inner, thick), radius: inner) }
            path.addLine(to: q(thick + inner, thick)); if inner > 0 { path.addArc(tangent1End: q(thick, thick), tangent2End: q(thick, thick + inner), radius: inner) }
            path.addLine(to: q(thick, h))
            path.closeSubpath()
        case "curvedRightArrow", "curvedLeftArrow", "curvedUpArrow", "curvedDownArrow":
            // Drawn as the one that comes down at the right, and turned.
            let isUpright = name == "curvedUpArrow" || name == "curvedDownArrow", wide = isUpright ? w : h, high = isUpright ? h : w
            let thick = short * handle("adj1", 0.25), head = short * handle("adj2", 0.5), long = min(short * handle("adj3", 0.25), high * 0.9), tip = wide - head / 2, across = (tip + thick / 2) / 2, own = CGMutablePath()
            func quarter(_ x: Double, _ across: Double, _ down: Double, _ start: Double, _ sweep: Double) {
                own.addRelativeArc(center: .zero, radius: 1, startAngle: start * .pi / 180, delta: sweep * .pi / 180, transform: CGAffineTransform(translationX: x, y: high).scaledBy(x: max(across, 1), y: max(down, 1)))
            }
            let stop = min(-asin(min(long / high, 1)) * 180 / .pi, -1)
            quarter(across, across, high, 180, 180 + stop)
            for point in [CGPoint(x: wide, y: high - long), CGPoint(x: tip, y: high), CGPoint(x: wide - head, y: high - long)] { own.addLine(to: point) }
            quarter(across, across - thick, high - thick * 0.6, stop, -180 - stop)
            own.closeSubpath()
            var way = switch name {
            case "curvedDownArrow": CGAffineTransform(translationX: f.minX, y: f.minY)
            case "curvedUpArrow": CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: f.minX, ty: f.maxY)
            case "curvedLeftArrow": CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: f.maxX, ty: f.minY)
            default: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: f.minX, ty: f.minY)
            }
            return Drawing(path: own.copy(using: &way) ?? own)
        case "circularArrow", "leftCircularArrow":
            let isLeft = name == "leftCircularArrow"
            let thick = short * handle("adj1", 0.125), head = abs(angle("adj2", 19.04)), stop = angle("adj3", 340.96), start = angle("adj4", 180), wide = short * handle("adj5", 0.125)
            let across = max(w / 2 - wide, 1), down = max(h / 2 - wide, 1), end = seen(stop, across, down), tip = seen(isLeft ? stop - head : stop + head, across, down)
            func at(_ degrees: Double, _ off: Double) -> CGPoint { q(w / 2 + (across + off) * cos(degrees * .pi / 180), h / 2 + (down + off) * sin(degrees * .pi / 180)) }
            func way(_ off: Double) -> (across: Double, down: Double, start: Double, sweep: Double) {
                let across = max(across + off, 1), down = max(down + off, 1), start = seen(start, across, down), all = sweep(start, end)
                return (across, down, start, isLeft ? all - 360 : all)
            }
            let outer = way(thick / 2), inner = way(-thick / 2)
            arc(w / 2, h / 2, outer.across, outer.down, from: outer.start, by: outer.sweep)
            for point in [at(end, wide), at(tip, 0), at(end, -wide)] { path.addLine(to: point) }
            arc(w / 2, h / 2, inner.across, inner.down, from: end, by: -inner.sweep)
            path.closeSubpath()
        case "swooshArrow":
            let thick = h * min(max(handle("adj1", 0.25), 0.01), 0.75), long = short * handle("adj2", 0.16667), off = short / 8 * tan(.pi / 28), x = w - long, y = short / 8, low = y + thick, far = x + thick * tan(.pi / 28)
            path.move(to: q(0, h)); path.addQuadCurve(to: q(x, y), control: q(w / 6, h / 3))
            for point in [q(x - off, 0), q(w, (low + y) / 2 - h / 20), q(far + off, low + y), q(far, low)] { path.addLine(to: point) }
            path.addQuadCurve(to: q(0, h), control: q(w / 4, low + h / 12))
            path.closeSubpath()
        case "rightArrowCallout", "leftArrowCallout", "downArrowCallout", "upArrowCallout":
            // Drawn as the one to the right, and turned.
            let isUpright = name == "downArrowCallout" || name == "upArrowCallout", isBack = name == "leftArrowCallout" || name == "upArrowCallout", long = isUpright ? h : w, high = isUpright ? w : h
            let wide = min(short * handle("adj2", 0.25), high / 2), half = min(short * handle("adj1", 0.25) / 2, wide), head = min(short * handle("adj3", 0.25), long), edge = min(long * handle("adj4", 0.64977), long - head), middle = high / 2
            let points = [(0, 0), (edge, 0), (edge, middle - half), (long - head, middle - half), (long - head, middle - wide), (long, middle), (long - head, middle + wide), (long - head, middle + half), (edge, middle + half), (edge, high), (0, high)]
            lines(points.map { point in let along = isBack ? long - point.0 : point.0; return isUpright ? q(point.1, along) : q(along, point.1) })
        case "leftRightArrowCallout", "upDownArrowCallout", "quadArrowCallout":
            // A box in the middle, with an arrow to each side.
            let isQuad = name == "quadArrowCallout", usual = isQuad ? 0.18515 : 0.25, wide = short * handle("adj2", usual), half = min(short * handle("adj1", usual) / 2, wide), head = short * handle("adj3", usual), part = handle("adj4", 0.48123)
            let isAcross = name != "upDownArrowCallout", isUpright = name != "leftRightArrowCallout", x = isAcross ? min(w * part / 2, w / 2 - head) : w / 2, y = isUpright ? min(h * part / 2, h / 2 - head) : h / 2
            func side(_ reach: Double, _ edge: Double) -> [(Double, Double)] { [(edge, -half), (reach - head, -half), (reach - head, -wide), (reach, 0), (reach - head, wide), (reach - head, half), (edge, half)] }
            var points: [CGPoint] = []
            func add(_ x: Double, _ y: Double) { points.append(q(w / 2 + x, h / 2 + y)) }
            add(-x, -y); if isUpright { for point in side(h / 2, y) { add(point.1, -point.0) } }
            add(x, -y); if isAcross { for point in side(w / 2, x) { add(point.0, point.1) } }
            add(x, y); if isUpright { for point in side(h / 2, y) { add(-point.1, point.0) } }
            add(-x, y); if isAcross { for point in side(w / 2, x) { add(-point.0, -point.1) } }
            lines(points)

        // Signs.
        case "lightningBolt":
            lines([(8472, 0), (12860, 6080), (11050, 6797), (16577, 12007), (14767, 12877), (21600, 21600), (10012, 14915), (12222, 13987), (5022, 9705), (7602, 8382), (0, 3890)].map { p($0.0 / 21600, $0.1 / 21600) })
        case "mathMinus": lines([p(0.1325, 0.5 - handle("adj1", 0.2352) / 2), p(0.8675, 0.5 - handle("adj1", 0.2352) / 2), p(0.8675, 0.5 + handle("adj1", 0.2352) / 2), p(0.1325, 0.5 + handle("adj1", 0.2352) / 2)])
        case "mathPlus":
            let thick = short * min(max(handle("adj1", 0.2352), 0), 0.7349) / 2, x = w * 0.36745, y = h * 0.36745
            lines([(-x, -thick), (-thick, -thick), (-thick, -y), (thick, -y), (thick, -thick), (x, -thick), (x, thick), (thick, thick), (thick, y), (-thick, y), (-thick, thick), (-x, thick)].map { q(w / 2 + $0.0, h / 2 + $0.1) })
        case "mathNotEqual":
            let part = min(max(handle("adj1", 0.2352), 0), 0.5), gap = min(max(handle("adj3", 0.1176), 0), 1 - part * 2) / 2, lean = (min(max(angle("adj2", 110), 70), 110) - 90) * .pi / 180
            let thick = h * part, off = h / 2 * tan(abs(lean)), long = hypot(off, h / 2), x = off - long * thick / h
            let bar = [(x, -h / 2), (x + thick * (h / 2) / long, thick * off / long - h / 2)], side: Double = lean < 0 ? -1 : 1
            var all: CGPath = own((bar + bar.map { (-$0.0, -$0.1) }).map { q(w / 2 + $0.0 * side, h / 2 + $0.1) }, closed: true)
            for y in [0.5 - gap - part, 0.5 + gap] { all = all.union(CGPath(rect: CGRect(x: f.minX + w * 0.1325, y: f.minY + y * h, width: w * 0.735, height: thick), transform: nil)) }
            return Drawing(path: all)
        case "mathEqual", "mathDivide":
            let half = handle("adj1", 0.2352) / 2, gap = handle("adj2", name == "mathEqual" ? 0.1176 : 0.0588) / (name == "mathEqual" ? 2 : 1)
            if name == "mathEqual" { for y in [0.5 - gap - half * 2, 0.5 + gap] { lines([p(0.1325, y), p(0.8675, y), p(0.8675, y + half * 2), p(0.1325, y + half * 2)]) } } else {
                lines([p(0.1325, 0.5 - half), p(0.8675, 0.5 - half), p(0.8675, 0.5 + half), p(0.1325, 0.5 + half)])
                let size = h * handle("adj3", 0.1176)
                for y in [h * (0.5 - half - gap) - size, h * (0.5 + half + gap) + size] { ring(w / 2, y, size, size) }
            }
        case "mathMultiply":
            let thick = short * handle("adj1", 0.2352) / 2, long = hypot(w, h), x = h / long * thick, y = w / long * thick, near = 0.240175
            func way(_ part: Double, _ side: Double, _ isFalling: Bool) -> CGPoint { isFalling ? q(w * part + x * side, h * part - y * side) : q(w * (1 - part) - x * side, h * part - y * side) }
            let one = CGMutablePath(), other = CGMutablePath()
            one.addLines(between: [way(near, 1, true), way(1 - near, 1, true), way(1 - near, -1, true), way(near, -1, true)]); one.closeSubpath()
            other.addLines(between: [way(near, 1, false), way(1 - near, 1, false), way(1 - near, -1, false), way(near, -1, false)]); other.closeSubpath()
            return Drawing(path: one.union(other))
        case "star4": star(4, handle("adj1", 0.125))
        case "star5": star(5, handle("adj1", 0.19098), wide: 1.05146, high: 1.10557, isLow: true)
        case "star6": star(6, handle("adj1", 0.28868), wide: 1.1547)
        case "star7": star(7, handle("adj1", 0.34601), wide: 1.02572, high: 1.0521, isLow: true)
        case "star8": star(8, handle("adj1", 0.375))
        case "star10": star(10, handle("adj1", 0.42533), wide: 1.05146)
        case "star12": star(12, handle("adj1", 0.375))
        case "star16": star(16, handle("adj1", 0.375))
        case "star24": star(24, handle("adj1", 0.375))
        case "star32": star(32, handle("adj1", 0.375))
        case "irregularSeal1":
            lines([(10800, 5800), (14522, 0), (14155, 5325), (18380, 4457), (16702, 7315), (21097, 8137), (17607, 10475), (21600, 13290), (16837, 12942), (18145, 18095), (14020, 14457), (13247, 19737), (10532, 14935), (8485, 21600), (7715, 15627), (4762, 17617), (5667, 13937), (135, 14587), (3722, 11775), (0, 8615), (4627, 7617), (370, 2295), (7312, 6320), (8352, 2295)].map { p($0.0 / 21600, $0.1 / 21600) })
        case "irregularSeal2":
            lines([(11462, 4342), (14790, 0), (14525, 5777), (18007, 3172), (16380, 6532), (21600, 6645), (16985, 9402), (18270, 11290), (16380, 12310), (18877, 15632), (14640, 14350), (14942, 17370), (12180, 15935), (11612, 18842), (9872, 17370), (8700, 19712), (7527, 18125), (4917, 21600), (4805, 18240), (1285, 17825), (3330, 15370), (0, 12877), (3935, 11592), (1172, 8270), (5372, 7817), (4502, 3625), (8550, 6382), (9722, 1887)].map { p($0.0 / 21600, $0.1 / 21600) })
        case "pentagon": star(5, wide: 1.05146, high: 1.10557, isLow: true)
        case "heptagon": star(7, wide: 1.02572, high: 1.0521, isLow: true)
        case "decagon": star(10, high: 1.05146, from: 0)
        case "dodecagon": lines([(0, 7906), (2894, 2894), (7906, 0), (13694, 0), (18706, 2894), (21600, 7906), (21600, 13694), (18706, 18706), (13694, 21600), (7906, 21600), (2894, 18706), (0, 13694)].map { p($0.0 / 21600, $0.1 / 21600) })
        case "gear6", "gear9":
            // Teeth on a ring, each a little narrower outside.
            let count = name == "gear6" ? 6 : 9, high = short * handle("adj1", name == "gear6" ? 0.15 : 0.1), slope = short * handle("adj2", name == "gear6" ? 0.03526 : 0.01763), across = max(w / 2 - high, 1), down = max(h / 2 - high, 1)
            func at(_ angle: Double, _ off: Double) -> CGPoint { q(w / 2 + (across + off) * cos(angle), h / 2 + (down + off) * sin(angle)) }
            let base = asin(min((high + slope) / 2 / min(across, down), 0.5)), top = asin(min(max(high - slope, 0) / 2 / (min(w, h) / 2), 0.5)), step = 2 * Double.pi / Double(count)
            lines((0 ..< count).flatMap { tooth in
                let middle = -Double.pi / 2 + Double(tooth) * step, rest = step - base * 2
                return [at(middle - base, 0), at(middle - top, high), at(middle + top, high)] + (0 ..< 8).map { at(middle + base + rest * Double($0) / 8, 0) }
            })
        case "funnel":
            let edge = short / 20
            path.move(to: q(0, h / 4)); arc(w / 2, h / 4, w / 2, h / 4, from: 180, by: 180)
            path.addLine(to: q(w * 0.625, h * 15 / 16)); arc(w / 2, h * 15 / 16, w / 8, h / 16, from: 0, by: 180); path.closeSubpath()
            ring(w / 2, h / 4, max(w / 2 - edge, 1), max(h / 4 - edge, 1))
        case "chartPlus", "chartX", "chartStar":
            path.addRect(f)
            isFramed = false
            if name != "chartX" { beside.append(own([p(0.5, 0), p(0.5, 1)])) }
            if name == "chartPlus" { beside.append(own([p(0, 0.5), p(1, 0.5)])) } else { beside += [own([p(0, 0), p(1, 1)]), own([p(0, 1), p(1, 0)])] }
        case "cornerTabs", "squareTabs", "plaqueTabs":
            let size = hypot(w, h) / 20
            for (x, y, right, down) in [(0.0, 0.0, 1.0, 1.0), (w, 0, -1, 1), (w, h, -1, -1), (0, h, 1, -1)] {
                path.move(to: q(x, y)); path.addLine(to: q(x + size * right, y))
                switch name {
                case "squareTabs": path.addLine(to: q(x + size * right, y + size * down)); path.addLine(to: q(x, y + size * down))
                case "plaqueTabs": path.addArc(tangent1End: q(x + size * right, y + size * down), tangent2End: q(x, y + size * down), radius: size); path.addLine(to: q(x, y + size * down))
                default: path.addLine(to: q(x, y + size * down))
                }
                path.closeSubpath()
            }
        case "wave", "doubleWave":
            let y = handle("adj1", name == "wave" ? 0.125 : 0.0625), count = name == "wave" ? 1 : 2, step = 1 / Double(count)
            path.move(to: p(0, y))
            for i in 0 ..< count { let x = Double(i) * step; path.addCurve(to: p(x + step, y), control1: p(x + step / 3, y - y * 3.333), control2: p(x + step * 2 / 3, y + y * 3.333)) }
            path.addLine(to: p(1, 1 - y))
            for i in (0 ..< count).reversed() { let x = Double(i) * step; path.addCurve(to: p(x, 1 - y), control1: p(x + step * 2 / 3, 1 - y + y * 3.333), control2: p(x + step / 3, 1 - y - y * 3.333)) }
            path.closeSubpath()
        case "ribbon", "ribbon2", "ellipseRibbon", "ellipseRibbon2":
            // The band in front, an end at each side behind it, and between them
            // the part that is folded back.
            let isUp = name.hasSuffix("2"), isBent = name.hasPrefix("ellipse"), y = min(max(handle("adj1", isBent ? 0.25 : 0.16667), 0), isBent ? 0.75 : 0.33333), half = min(max(handle("adj2", 0.5), 0.25), 0.75) / 2
            let bend = isBent ? min(max(handle("adj3", 0.125), 0), 0.25) : 0, high = max(1 - y - bend, 0.01), left = 0.5 - half, fold = left + 0.125
            /// A line across, bent as the ribbon is.
            func way(_ from: Double, _ to: Double, _ y: Double) -> [CGPoint] {
                (0 ... (isBent ? 16 : 1)).map { let x = from + (to - from) * Double($0) / (isBent ? 16 : 1), y = y + bend * 4 * x * (1 - x); return p(x, isUp ? 1 - y : y) }
            }
            lines(way(0, fold, 0) + way(fold, 1 - fold, y) + way(1 - fold, 1, 0) + way(0.875, 0.875, high / 2) + way(1, 0.5 + half, high) + way(0.5 + half, left, y + high) + way(left, 0, high) + way(0.125, 0.125, high / 2))
            for (from, to) in [(left, fold), (1 - fold, 0.5 + half)] {
                let back = way(from, to, y / 2) + way(to, from, y)
                tones.append((own(back, closed: true), -0.2))
                beside.append(own(back, closed: true))
            }
            for x in [left, 0.5 + half] { beside.append(own([way(x, x, y)[0], way(x, x, high)[0]])) }
        case "horizontalScroll", "verticalScroll":
            // Drawn lying down, and turned.
            let isUpright = name == "verticalScroll", long = isUpright ? h : w, high = isUpright ? w : h, curl = short * min(max(handle("adj1", 0.125), 0), 0.25), half = curl / 2, sheet = CGMutablePath(), dark = CGMutablePath()
            func s(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
            sheet.move(to: s(0, curl + half))
            sheet.addArc(tangent1End: s(0, curl), tangent2End: s(half, curl), radius: half)
            sheet.addLine(to: s(long - curl, curl)); sheet.addLine(to: s(long - curl, half))
            sheet.addArc(center: s(long - half, half), radius: half, startAngle: .pi, endAngle: 0, clockwise: false)
            sheet.addLine(to: s(long, high - curl - half))
            sheet.addArc(tangent1End: s(long, high - curl), tangent2End: s(long - half, high - curl), radius: half)
            sheet.addLine(to: s(curl, high - curl)); sheet.addLine(to: s(curl, high - half))
            sheet.addArc(center: s(half, high - half), radius: half, startAngle: 0, endAngle: .pi, clockwise: false)
            sheet.closeSubpath()
            // The inside of both curls.
            dark.addArc(center: s(long - half, half), radius: half, startAngle: .pi, endAngle: .pi / 2, clockwise: true); dark.addLine(to: s(long - half, half)); dark.closeSubpath()
            dark.move(to: s(curl, curl + half)); dark.addArc(center: s(half, curl + half), radius: half, startAngle: 0, endAngle: .pi, clockwise: false); dark.closeSubpath()
            let edge = CGMutablePath()
            edge.move(to: s(long - curl, curl)); edge.addLine(to: s(long - half, curl)); edge.addArc(center: s(long - half, half), radius: half, startAngle: .pi / 2, endAngle: 0, clockwise: true)
            edge.move(to: s(curl, high - curl)); edge.addLine(to: s(curl, curl + half)); edge.addArc(center: s(half, curl + half), radius: half, startAngle: 0, endAngle: .pi, clockwise: false)
            var way = isUpright ? CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: f.minX, ty: f.minY) : CGAffineTransform(translationX: f.minX, y: f.minY)
            return Drawing(path: sheet.copy(using: &way) ?? sheet, lines: [edge.copy(using: &way) ?? edge], tones: [(dark.copy(using: &way) ?? dark, -0.2)])

        // Flow charts.
        case "flowChartPredefinedProcess":
            for (from, to) in [(0.0, 0.125), (0.125, 0.875), (0.875, 1.0)] { path.addRect(CGRect(x: f.minX + from * w, y: f.minY, width: (to - from) * w, height: h)) }
        case "flowChartInternalStorage":
            path.addRect(CGRect(x: f.minX, y: f.minY, width: w, height: h / 8)); path.addRect(CGRect(x: f.minX, y: f.minY + h / 8, width: w / 8, height: h * 7 / 8))
            path.addRect(CGRect(x: f.minX + w / 8, y: f.minY + h / 8, width: w * 7 / 8, height: h * 7 / 8))
        case "flowChartTerminator":
            path.move(to: q(w * 0.1609, 0)); path.addLine(to: q(w * 0.8391, 0)); arc(w * 0.8391, h / 2, w * 0.1609, h / 2, from: -90, by: 180)
            path.addLine(to: q(w * 0.1609, h)); arc(w * 0.1609, h / 2, w * 0.1609, h / 2, from: 90, by: 180); path.closeSubpath()
        case "flowChartInputOutput": lines([p(0.2, 0), p(1, 0), p(0.8, 1), p(0, 1)])
        case "flowChartPunchedCard": lines([p(0, 0.2), p(0.2, 0), p(1, 0), p(1, 1), p(0, 1)])
        case "flowChartPunchedTape":
            path.move(to: p(0, 0.1)); arc(w / 4, h / 10, w / 4, h / 10, from: 180, by: -180); arc(w * 3 / 4, h / 10, w / 4, h / 10, from: 180, by: 180)
            path.addLine(to: p(1, 0.9)); arc(w * 3 / 4, h * 0.9, w / 4, h / 10, from: 0, by: -180); arc(w / 4, h * 0.9, w / 4, h / 10, from: 0, by: 180); path.closeSubpath()
        case "flowChartOfflineStorage":
            lines([p(0, 0), p(1, 0), p(0.5, 1)])
            beside = [own([p(0.4, 0.8), p(0.6, 0.8)])]
        case "nonIsoscelesTrapezoid": lines([q(short * handle("adj1", 0.25), 0), q(w - short * handle("adj2", 0.25), 0), q(w, h), q(0, h)])
        case "flowChartMultidocument":
            // Three sheets; the hindmost shows its right and upper edge.
            func s(_ x: Double, _ y: Double) -> CGPoint { p(x / 21600, y / 21600) }
            path.move(to: s(0, 20782)); path.addCurve(to: s(18595, 18022), control1: s(9298, 23542), control2: s(9298, 18022))
            path.addLine(to: s(18595, 3675)); path.addLine(to: s(0, 3675)); path.closeSubpath()
            path.addLines(between: [s(1532, 3675), s(1532, 1815), s(20000, 1815), s(20000, 16252)])
            path.addCurve(to: s(18595, 16352), control1: s(19298, 16252), control2: s(18595, 16352)); path.addLine(to: s(18595, 3675)); path.closeSubpath()
            path.addLines(between: [s(2972, 1815), s(2972, 0), s(21600, 0), s(21600, 14392)])
            path.addCurve(to: s(20000, 14467), control1: s(20800, 14392), control2: s(20000, 14467)); path.addLine(to: s(20000, 1815)); path.closeSubpath()
        case "flowChartDocument":
            path.move(to: p(0, 0)); path.addLine(to: p(1, 0)); path.addLine(to: p(1, 0.802))
            path.addCurve(to: p(0, 0.9339), control1: p(0.5, 0.802), control2: p(0.5, 1.1102))
            path.closeSubpath()
        case "flowChartPreparation": lines([p(0.2, 0), p(0.8, 0), p(1, 0.5), p(0.8, 1), p(0.2, 1), p(0, 0.5)])
        case "flowChartManualInput": lines([p(0, 0.2), p(1, 0), p(1, 1), p(0, 1)])
        case "flowChartManualOperation": lines([p(0, 0), p(1, 0), p(0.8, 1), p(0.2, 1)])
        case "flowChartOffpageConnector": lines([p(0, 0), p(1, 0), p(1, 0.8), p(0.5, 1), p(0, 0.8)])
        case "flowChartMerge": lines([p(0, 0), p(1, 0), p(0.5, 1)])
        case "flowChartCollate": lines([p(0, 0), p(1, 0), p(0.5, 0.5)]); lines([p(0.5, 0.5), p(1, 1), p(0, 1)])
        case "flowChartSort": lines([p(0, 0.5), p(0.5, 0), p(1, 0.5)]); lines([p(0, 0.5), p(0.5, 1), p(1, 0.5)])
        case "flowChartSummingJunction", "flowChartOr":
            // Four quarters: the lines between them make the cross.
            let start = name == "flowChartOr" ? 0.0 : 45
            for i in 0 ..< 4 { path.move(to: p(0.5, 0.5)); arc(w / 2, h / 2, w / 2, h / 2, from: start + Double(i) * 90, by: 90); path.closeSubpath() }
        case "flowChartDelay":
            path.move(to: p(0, 0)); path.addLine(to: p(0.5, 0)); arc(w / 2, h / 2, w / 2, h / 2, from: -90, by: 180); path.addLine(to: p(0, 1)); path.closeSubpath()
        case "flowChartOnlineStorage":
            path.move(to: p(1 / 6, 0)); path.addLine(to: p(1, 0)); arc(w, h / 2, w / 6, h / 2, from: -90, by: -180); path.addLine(to: p(1 / 6, 1)); arc(w / 6, h / 2, w / 6, h / 2, from: 90, by: 180); path.closeSubpath()
        case "flowChartDisplay":
            path.move(to: p(0, 0.5)); path.addLine(to: p(1 / 6, 0)); path.addLine(to: p(5 / 6, 0)); arc(w * 5 / 6, h / 2, w / 6, h / 2, from: -90, by: 180); path.addLine(to: p(1 / 6, 1)); path.closeSubpath()
        case "flowChartMagneticDrum":
            path.move(to: p(5 / 6, 0)); arc(w * 5 / 6, h / 2, w / 6, h / 2, from: -90, by: -180); path.addLine(to: p(1 / 6, 1)); arc(w / 6, h / 2, w / 6, h / 2, from: 90, by: 180); path.closeSubpath()
            ring(w * 5 / 6, h / 2, w / 6, h / 2)
        case "flowChartMagneticTape": path.move(to: p(0.5, 1)); arc(w / 2, h / 2, w / 2, h / 2, from: 90, by: 315); path.addLine(to: p(1, 0.85355)); path.addLine(to: p(1, 1)); path.closeSubpath()

        // Notes that point to something.
        case "wedgeRectCallout", "wedgeRoundRectCallout":
            // The tail stands on the side the tip lies at, in its first or its
            // second half.
            let x = w * handle("adj1", -0.20833), y = h * handle("adj2", 0.625), size = name == "wedgeRectCallout" ? 0 : short * min(max(handle("adj3", 0.16667), 0), 0.5)
            let isUpright = abs(y) > abs(x) * h / w, side = isUpright ? (y > 0 ? 2 : 0) : (x > 0 ? 1 : 3), tip = q(w / 2 + x, h / 2 + y), isOutside = size > 0 || abs(x) > w / 2 || abs(y) > h / 2
            let across = (x > 0 ? [7.0, 10] : [2, 5]).map { $0 / 12 * w }, down = (y > 0 ? [7.0, 10] : [2, 5]).map { $0 / 12 * h }
            let base = [[q(across[0], 0), q(across[1], 0)], [q(w, down[0]), q(w, down[1])], [q(across[1], h), q(across[0], h)], [q(0, down[1]), q(0, down[0])]][side], corners = [q(0, 0), q(w, 0), q(w, h), q(0, h)]
            path.move(to: q(size, 0))
            for i in 0 ..< 4 {
                if i == side, isOutside { for point in [base[0], tip, base[1]] { path.addLine(to: point) } }
                if size > 0 { path.addArc(tangent1End: corners[(i + 1) % 4], tangent2End: corners[(i + 2) % 4], radius: size) } else { path.addLine(to: corners[(i + 1) % 4]) }
            }
            path.closeSubpath()
        case "wedgeEllipseCallout":
            let x = w * handle("adj1", -0.20833), y = h * handle("adj2", 0.625), middle = atan2(y * w, x * h) * 180 / .pi
            arc(w / 2, h / 2, w / 2, h / 2, from: middle + 11, by: 338)
            path.addLine(to: q(w / 2 + x, h / 2 + y))
            path.closeSubpath()
        case "borderCallout1", "borderCallout2", "borderCallout3", "callout1", "callout2", "callout3", "accentCallout1", "accentCallout2", "accentCallout3", "accentBorderCallout1", "accentBorderCallout2", "accentBorderCallout3":
            path.addRect(f)
            isFramed = name.contains("order")
            // Each point is written with its height first.
            let usual: [Double] = switch name.last {
            case "1": [0.1875, -0.08333, 1.125, -0.38333]
            case "2": [0.1875, -0.08333, 0.1875, -0.16667, 1.125, -0.46667]
            default: [0.1875, -0.08333, 0.1875, -0.16667, 1, -0.16667, 1.12963, -0.08333]
            }
            beside = [own(stride(from: 0, to: usual.count, by: 2).map { p(handle("adj\($0 + 2)", usual[$0 + 1]), handle("adj\($0 + 1)", usual[$0])) })]
            if name.hasPrefix("accent") { beside.append(own([p(handle("adj2", usual[1]), 0), p(handle("adj2", usual[1]), 1)])) }

        // Buttons, with what they do on them.
        case _ where name.hasPrefix("actionButton"):
            path.addRect(f)
            let size = short * 0.375
            func s(_ x: Double, _ y: Double) -> CGPoint { q(w / 2 + x * size, h / 2 + y * size) }
            let signs: [CGPath] = switch name.dropFirst("actionButton".count) {
            case "ForwardNext": [own([s(-1, -1), s(1, 0), s(-1, 1)], closed: true)]
            case "BackPrevious": [own([s(1, -1), s(-1, 0), s(1, 1)], closed: true)]
            case "End": [own([s(-1, -1), s(0.5, 0), s(-1, 1)], closed: true), own([s(0.75, -1), s(1, -1), s(1, 1), s(0.75, 1)], closed: true)]
            case "Beginning": [own([s(1, -1), s(-0.5, 0), s(1, 1)], closed: true), own([s(-0.75, -1), s(-1, -1), s(-1, 1), s(-0.75, 1)], closed: true)]
            case "Home": [own([s(0, -1), s(1, 0), s(0.75, 0), s(0.75, 1), s(-0.75, 1), s(-0.75, 0), s(-1, 0)], closed: true)]
            case "Document": [own([s(-0.75, -1), s(0.25, -1), s(0.75, -0.5), s(0.75, 1), s(-0.75, 1)], closed: true)]
            case "Return": [own([s(0.5, -1), s(1, -0.5), s(0.75, -0.5), s(0.75, 0.75), s(-1, 0.75), s(-1, -0.5), s(-0.5, -0.5), s(-0.5, 0.25), s(0.25, 0.25), s(0.25, -0.5), s(0, -0.5)], closed: true)]
            case "Sound": [own([s(-1, -0.4), s(-0.45, -0.4), s(0.2, -1), s(0.2, 1), s(-0.45, 0.4), s(-1, 0.4)], closed: true)]
            default: []
            }
            (beside, tones) = (signs, signs.map { ($0, -0.4) })
        default: return nil
        }
        return Drawing(path: path, isFramed: isFramed, lines: beside, tones: tones)
    }
}
