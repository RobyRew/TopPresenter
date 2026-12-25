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
    /// nil: one that is not here. True: only a line, with nothing inside.
    static func further(_ name: String, _ handles: [String: Double], _ f: CGRect) -> (CGPath, Bool)? {
        let w = Double(f.width), h = Double(f.height), short = min(w, h), path = CGMutablePath()
        guard w > 0, h > 0 else { return nil }
        func handle(_ name: String, _ usual: Double) -> Double { min(max(handles[name] ?? (name == "adj1" ? handles["adj"] : nil) ?? usual, -20), 20) }
        /// Degrees. In the files an angle is counted in 60,000 parts of one.
        func angle(_ name: String, _ usual: Double) -> Double { (handles[name] ?? (name == "adj1" ? handles["adj"] : nil)).map { $0 / 0.6 } ?? usual }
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
        func star(_ count: Int, _ inner: Double) {
            lines((0 ..< count * 2).map { i in
                let angle = -Double.pi / 2 + Double(i) * .pi / Double(count), reach = i % 2 == 1 ? inner : 0.5
                return p(0.5 + cos(angle) * reach, 0.5 + sin(angle) * reach)
            })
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
        case "leftBrace": brace(0, w, middle: handle("adj2", 0.5), short * handle("adj1", 0.08333)); return (path, true)
        case "rightBrace": brace(w, 0, middle: handle("adj2", 0.5), short * handle("adj1", 0.08333)); return (path, true)
        case "leftBracket": bracket(0, w, short * handle("adj1", 0.08333)); return (path, true)
        case "rightBracket": bracket(w, 0, short * handle("adj1", 0.08333)); return (path, true)
        case "bracketPair":
            let size = short * handle("adj1", 0.16667)
            bracket(0, size, size); bracket(w, w - size, size)
            return (path, true)
        case "bracePair":
            let size = short * handle("adj1", 0.08333)
            brace(0, size * 2, middle: 0.5, size); brace(w, w - size * 2, middle: 0.5, size)
            return (path, true)
        case "arc":
            let start = angle("adj1", 270)
            arc(w / 2, h / 2, w / 2, h / 2, from: start, by: sweep(start, angle("adj2", 0)))
            return (path, true)
        case "curvedConnector2":
            path.move(to: p(0, 0)); path.addCurve(to: p(1, 1), control1: p(0.5, 0), control2: p(1, 0.5))
            return (path, true)
        case "curvedConnector3", "curvedConnector4", "curvedConnector5":
            let x = handle("adj1", 0.5)
            path.move(to: p(0, 0))
            path.addCurve(to: p(x, 0.5), control1: p(x / 2, 0), control2: p(x, 0.25))
            path.addCurve(to: p(1, 1), control1: p(x, 0.75), control2: p((1 + x) / 2, 1))
            return (path, true)
        case "bentConnector4":
            let x = handle("adj1", 0.5), y = handle("adj2", 0.5)
            lines([p(0, 0), p(x, 0), p(x, y), p(1, y), p(1, 1)], closed: false)
            return (path, true)
        case "bentConnector5":
            let x = handle("adj1", 0.5), y = handle("adj2", 0.5), far = handle("adj3", 0.5)
            lines([p(0, 0), p(x, 0), p(x, y), p(far, y), p(far, 1), p(1, 1)], closed: false)
            return (path, true)

        // Corners.
        case "round1Rect": box([.cut(0), .round(short * handle("adj1", 0.16667)), .cut(0), .cut(0)])
        case "round2DiagRect":
            let one = Corner.round(short * handle("adj1", 0.16667)), other = Corner.round(short * handle("adj2", 0))
            box([one, other, one, other])
        case "snip1Rect", "flowChartPunchedCard":
            let cut = Corner.cut(short * handle("adj1", name == "snip1Rect" ? 0.16667 : 0.2))
            box(name == "snip1Rect" ? [.cut(0), cut, .cut(0), .cut(0)] : [cut, .cut(0), .cut(0), .cut(0)])
        case "snip2SameRect":
            let above = Corner.cut(short * handle("adj1", 0.16667)), below = Corner.cut(short * handle("adj2", 0))
            box([above, above, below, below])
        case "snip2DiagRect":
            let one = Corner.cut(short * handle("adj1", 0)), other = Corner.cut(short * handle("adj2", 0.16667))
            box([one, other, one, other])
        case "snipRoundRect": box([.round(short * handle("adj1", 0.16667)), .cut(short * handle("adj2", 0.16667)), .cut(0), .cut(0)])
        case "plaque": box(Array(repeating: .hollow(short * handle("adj1", 0.16667)), count: 4))
        case "foldedCorner":
            let fold = short * handle("adj1", 0.16667)
            lines([q(0, 0), q(w, 0), q(w, h - fold), q(w - fold, h), q(0, h)])
            lines([q(w - fold, h), q(w - fold * 0.8, h - fold * 0.8), q(w, h - fold)], closed: false)
        case "bevel":
            let d = short * handle("adj1", 0.125), outer = [q(0, 0), q(w, 0), q(w, h), q(0, h)], inner = [q(d, d), q(w - d, d), q(w - d, h - d), q(d, h - d)]
            for i in 0 ..< 4 { lines([outer[i], outer[(i + 1) % 4], inner[(i + 1) % 4], inner[i]]) }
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
            let start = angle("adj1", 180), way = sweep(start, angle("adj2", 0)), thick = min(handle("adj3", 0.25), 0.5) * short
            arc(w / 2, h / 2, w / 2, h / 2, from: start, by: way)
            arc(w / 2, h / 2, w / 2 - thick, h / 2 - thick, from: start + way, by: -way)
            path.closeSubpath()
        case "pie", "chord":
            let start = angle("adj1", name == "pie" ? 0 : 45)
            if name == "pie" { path.move(to: p(0.5, 0.5)) }
            arc(w / 2, h / 2, w / 2, h / 2, from: start, by: sweep(start, angle("adj2", 270)))
            path.closeSubpath()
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
            ring(w * 0.34, h * 0.35, w * 0.05, h * 0.05); ring(w * 0.66, h * 0.35, w * 0.05, h * 0.05)
            path.move(to: p(0.23, 0.72)); path.addQuadCurve(to: p(0.77, 0.72), control: p(0.5, 0.72 + handle("adj1", 0.04653) * 3.2)); path.addQuadCurve(to: p(0.23, 0.72), control: p(0.5, 0.72 + handle("adj1", 0.04653) * 3.2))
        case "cloud", "cloudCallout":
            var all = CGPath(ellipseIn: CGRect(x: f.minX + w * 0.1, y: f.minY + h * 0.2, width: w * 0.8, height: h * 0.6), transform: nil)
            var puffs = [(0.0, 0.33, 0.24, 0.34), (0.08, 0.09, 0.32, 0.42), (0.32, 0.02, 0.26, 0.38), (0.54, 0.0, 0.2, 0.32), (0.68, 0.02, 0.24, 0.36), (0.76, 0.22, 0.24, 0.4), (0.68, 0.46, 0.24, 0.4), (0.42, 0.56, 0.28, 0.44), (0.16, 0.5, 0.3, 0.42), (0.03, 0.52, 0.22, 0.32)]
            if name == "cloudCallout" {
                let x = 0.5 + handle("adj1", -0.20833), y = 0.5 + handle("adj2", 0.625)
                for (part, size) in [(0.62, 0.1), (0.82, 0.066), (1.0, 0.04)] { puffs.append((0.5 + (x - 0.5) * part - size / 2, 0.5 + (y - 0.5) * part - size / 2, size, size)) }
            }
            for puff in puffs { all = all.union(CGPath(ellipseIn: CGRect(x: f.minX + puff.0 * w, y: f.minY + puff.1 * h, width: puff.2 * w, height: puff.3 * h), transform: nil)) }
            return (all, false)
        case "can", "flowChartMagneticDisk":
            let y = min(short * handle("adj1", name == "can" ? 0.25 : 0.333), h) / 2
            path.move(to: q(0, y))
            arc(w / 2, y, w / 2, y, from: 180, by: -180)
            arc(w / 2, h - y, w / 2, y, from: 0, by: 180)
            path.closeSubpath()
            ring(w / 2, y, w / 2, y)
        case "cube":
            let d = short * handle("adj1", 0.25)
            path.addRect(CGRect(x: f.minX, y: f.minY + d, width: w - d, height: h - d))
            lines([q(0, d), q(d, 0), q(w, 0), q(w - d, d)])
            lines([q(w - d, d), q(w, 0), q(w, h - d), q(w - d, h)])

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
            var turn = switch name {
            case "curvedDownArrow": CGAffineTransform(translationX: f.minX, y: f.minY)
            case "curvedUpArrow": CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: f.minX, ty: f.maxY)
            case "curvedLeftArrow": CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: f.maxX, ty: f.minY)
            default: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: f.minX, ty: f.minY)
            }
            return (own.copy(using: &turn) ?? own, false)
        case "circularArrow", "leftCircularArrow":
            let isLeft = name == "leftCircularArrow"
            let thick = short * handle("adj1", 0.125), head = abs(angle("adj2", 19.04)), stop = angle("adj3", 340.96), start = angle("adj4", 180), wide = short * handle("adj5", 0.125)
            let across = w / 2 - wide, down = h / 2 - wide, way = isLeft ? sweep(start, stop) - 360 : sweep(start, stop), step = isLeft ? -head : head
            func at(_ degrees: Double, _ off: Double) -> CGPoint { q(w / 2 + (across + off) * cos(degrees * .pi / 180), h / 2 + (down + off) * sin(degrees * .pi / 180)) }
            arc(w / 2, h / 2, across + thick / 2, down + thick / 2, from: start, by: way)
            for point in [at(start + way, wide), at(start + way + step, 0), at(start + way, -wide)] { path.addLine(to: point) }
            arc(w / 2, h / 2, max(across - thick / 2, 1), max(down - thick / 2, 1), from: start + way, by: -way)
            path.closeSubpath()

        // Signs.
        case "lightningBolt":
            lines([(8472, 0), (12860, 6080), (11050, 6797), (16577, 12007), (14767, 12877), (21600, 21600), (10012, 14915), (12222, 13987), (5022, 9705), (7602, 8382), (0, 3890)].map { p($0.0 / 21600, $0.1 / 21600) })
        case "mathMinus": lines([p(0.1325, 0.5 - handle("adj1", 0.2352) / 2), p(0.8675, 0.5 - handle("adj1", 0.2352) / 2), p(0.8675, 0.5 + handle("adj1", 0.2352) / 2), p(0.1325, 0.5 + handle("adj1", 0.2352) / 2)])
        case "mathEqual", "mathDivide":
            let half = handle("adj1", 0.2352) / 2, gap = handle("adj2", name == "mathEqual" ? 0.1176 : 0.0588) / (name == "mathEqual" ? 2 : 1)
            if name == "mathEqual" { for y in [0.5 - gap - half * 2, 0.5 + gap] { lines([p(0.1325, y), p(0.8675, y), p(0.8675, y + half * 2), p(0.1325, y + half * 2)]) } } else {
                lines([p(0.1325, 0.5 - half), p(0.8675, 0.5 - half), p(0.8675, 0.5 + half), p(0.1325, 0.5 + half)])
                let size = h * handle("adj3", 0.1176)
                for y in [h * (0.5 - half - gap) - size, h * (0.5 + half + gap) + size] { ring(w / 2, y, size, size) }
            }
        case "mathMultiply":
            let thick = short * handle("adj1", 0.2352) / 2, long = hypot(w, h), x = h / long * thick, y = w / long * thick, near = 0.16
            func way(_ part: Double, _ side: Double, _ isFalling: Bool) -> CGPoint { isFalling ? q(w * part + x * side, h * part - y * side) : q(w * (1 - part) - x * side, h * part - y * side) }
            let one = CGMutablePath(), other = CGMutablePath()
            one.addLines(between: [way(near, 1, true), way(1 - near, 1, true), way(1 - near, -1, true), way(near, -1, true)]); one.closeSubpath()
            other.addLines(between: [way(near, 1, false), way(1 - near, 1, false), way(1 - near, -1, false), way(near, -1, false)]); other.closeSubpath()
            return (one.union(other), false)
        case "star7": star(7, handle("adj1", 0.34601))
        case "star10": star(10, handle("adj1", 0.42533))
        case "star12": star(12, handle("adj1", 0.375))
        case "star16": star(16, handle("adj1", 0.375))
        case "star24": star(24, handle("adj1", 0.375))
        case "star32": star(32, handle("adj1", 0.375))
        case "irregularSeal1": star(11, 0.32)
        case "irregularSeal2": star(13, 0.34)
        case "heptagon", "decagon", "dodecagon":
            let count = name == "heptagon" ? 7 : name == "decagon" ? 10 : 12, start = name == "heptagon" ? -Double.pi / 2 : name == "decagon" ? 0 : .pi / 12
            lines((0 ..< count).map { p(0.5 + cos(start + Double($0) * 2 * .pi / Double(count)) * 0.5, 0.5 + sin(start + Double($0) * 2 * .pi / Double(count)) * 0.5) })
        case "wave", "doubleWave":
            let y = handle("adj1", name == "wave" ? 0.125 : 0.0625), count = name == "wave" ? 1 : 2, step = 1 / Double(count)
            path.move(to: p(0, y))
            for i in 0 ..< count { let x = Double(i) * step; path.addCurve(to: p(x + step, y), control1: p(x + step / 3, y - y * 3.333), control2: p(x + step * 2 / 3, y + y * 3.333)) }
            path.addLine(to: p(1, 1 - y))
            for i in (0 ..< count).reversed() { let x = Double(i) * step; path.addCurve(to: p(x, 1 - y), control1: p(x + step * 2 / 3, 1 - y + y * 3.333), control2: p(x + step / 3, 1 - y - y * 3.333)) }
            path.closeSubpath()
        case "ribbon", "ribbon2", "ellipseRibbon", "ellipseRibbon2":
            // The band in front, and an end at each side behind it.
            let y = handle("adj1", 0.16667), half = min(max(handle("adj2", 0.5), 0.25), 0.75) / 2, isUp = name.hasSuffix("2")
            func r(_ x: Double, _ y: Double) -> CGPoint { p(x, isUp ? 1 - y : y) }
            lines([r(0.5 - half, y), r(0.5 + half, y), r(0.5 + half, 1), r(0.5 - half, 1)])
            for side in [0.0, 1.0] {
                func s(_ x: Double, _ y: Double) -> CGPoint { r(side == 0 ? x : 1 - x, y) }
                lines([s(0, 0), s(0.5 - half + 0.06, 0), s(0.5 - half + 0.06, y), s(0.5 - half, y), s(0.5 - half, 1 - y), s(0, 1 - y), s(0.125, (1 - y) / 2)])
            }

        // Flow charts.
        case "flowChartPredefinedProcess":
            for (from, to) in [(0.0, 0.125), (0.125, 0.875), (0.875, 1.0)] { path.addRect(CGRect(x: f.minX + from * w, y: f.minY, width: (to - from) * w, height: h)) }
        case "flowChartInternalStorage":
            path.addRect(CGRect(x: f.minX, y: f.minY, width: w, height: h / 8)); path.addRect(CGRect(x: f.minX, y: f.minY + h / 8, width: w / 8, height: h * 7 / 8))
            path.addRect(CGRect(x: f.minX + w / 8, y: f.minY + h / 8, width: w * 7 / 8, height: h * 7 / 8))
        case "flowChartDocument", "flowChartMultidocument":
            path.move(to: p(0, 0)); path.addLine(to: p(1, 0)); path.addLine(to: p(1, 0.8))
            path.addCurve(to: p(0, 0.934), control1: p(0.5, 0.8), control2: p(0.5, 1.12))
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
        case "flowChartMagneticTape": ring(w / 2, h / 2, w / 2, h / 2); path.move(to: p(0.5, 1)); path.addLine(to: p(1, 1)); path.addLine(to: p(1, 0.85)); path.addLine(to: p(0.85, 0.85)); path.closeSubpath()
        case "borderCallout1", "borderCallout2", "borderCallout3", "callout1", "callout2", "callout3", "accentCallout1", "accentBorderCallout1":
            path.addRect(f)
            var points = [p(handle("adj2", -0.08333), handle("adj1", 0.1875))]
            for (y, x) in [("adj3", "adj4"), ("adj5", "adj6"), ("adj7", "adj8")] { if let x = handles[x], let y = handles[y] { points.append(p(x, y)) } }
            if points.count == 1 { points.append(p(-0.38333, 1.125)) }
            lines(points, closed: false)
        default: return nil
        }
        return (path, false)
    }
}
