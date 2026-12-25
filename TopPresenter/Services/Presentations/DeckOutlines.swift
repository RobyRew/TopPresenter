//
//  DeckOutlines.swift
//  TopPresenter
//
//  The shapes PowerPoint has by name. Those that are not here are drawn as
//  their box: the words in them are what counts.
//

import CoreGraphics
import Foundation

nonisolated enum DeckOutlines {
    /// True beside it: a line, that is not filled.
    static func path(_ outline: DeckShape.Outline, in frame: CGRect) -> (CGPath, isOpen: Bool) {
        switch outline {
        case .path(let path):
            var place = CGAffineTransform(translationX: frame.minX, y: frame.minY).scaledBy(x: max(frame.width, 0.01), y: max(frame.height, 0.01))
            return (path.copy(using: &place) ?? path, false)
        case .preset(let name, let handles): return preset(name, handles, frame)
        }
    }

    /// Where the words are.
    static func textArea(_ outline: DeckShape.Outline, in frame: CGRect) -> CGRect {
        guard case .preset(let name, let handles) = outline else { return frame }
        switch name {
        case "ellipse", "flowChartConnector": return frame.insetBy(dx: frame.width * 0.146, dy: frame.height * 0.146)
        case "roundRect":
            let inset = radius(handles, frame) * 0.29
            return frame.insetBy(dx: inset, dy: inset)
        case "diamond", "flowChartDecision": return frame.insetBy(dx: frame.width / 4, dy: frame.height / 4)
        case "triangle": return CGRect(x: frame.minX + frame.width / 4, y: frame.midY, width: frame.width / 2, height: frame.height / 2)
        default: return frame
        }
    }

    private static func radius(_ handles: [String: Double], _ frame: CGRect) -> Double { min(frame.width, frame.height) * min(max(handles["adj"] ?? handles["adj1"] ?? 0.16667, 0), 0.5) }

    private static func preset(_ name: String, _ handles: [String: Double], _ f: CGRect) -> (CGPath, isOpen: Bool) {
        let w = f.width, h = f.height, short = min(w, h)
        func handle(_ name: String, _ usual: Double) -> Double { handles[name] ?? (name == "adj1" ? handles["adj"] : nil) ?? usual }
        /// Corners as parts of the box.
        func corners(_ points: [(Double, Double)]) -> (CGPath, Bool) {
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: f.minX + $0.0 * w, y: f.minY + $0.1 * h) })
            path.closeSubpath()
            return (path, false)
        }
        func regular(_ count: Int, inner: Double? = nil, from start: Double = -.pi / 2) -> (CGPath, Bool) {
            let all = inner == nil ? count : count * 2
            return corners((0 ..< all).map { i in
                let angle = start + Double(i) * 2 * .pi / Double(all), reach = inner != nil && i % 2 == 1 ? inner! : 0.5
                return (0.5 + cos(angle) * reach, 0.5 + sin(angle) * reach)
            })
        }
        switch name {
        case "line", "straightConnector1":
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: f.minX, y: f.minY), CGPoint(x: f.maxX, y: f.maxY)])
            return (path, true)
        case "bentConnector3", "bentConnector2":
            let path = CGMutablePath(), x = f.minX + w * (name == "bentConnector2" ? 1 : handle("adj1", 0.5))
            path.addLines(between: [CGPoint(x: f.minX, y: f.minY), CGPoint(x: x, y: f.minY), CGPoint(x: x, y: f.maxY), CGPoint(x: f.maxX, y: f.maxY)])
            return (path, true)
        case "ellipse", "flowChartConnector": return (CGPath(ellipseIn: f, transform: nil), false)
        case "roundRect", "flowChartAlternateProcess":
            let r = radius(handles, f)
            return (CGPath(roundedRect: f, cornerWidth: r, cornerHeight: r, transform: nil), false)
        case "flowChartTerminator": return (CGPath(roundedRect: f, cornerWidth: short / 2, cornerHeight: short / 2, transform: nil), false)
        case "round2SameRect":
            let r = short * min(handle("adj1", 0.16667), 0.5), path = CGMutablePath()
            path.move(to: CGPoint(x: f.minX, y: f.maxY))
            path.addArc(tangent1End: CGPoint(x: f.minX, y: f.minY), tangent2End: CGPoint(x: f.midX, y: f.minY), radius: r)
            path.addArc(tangent1End: CGPoint(x: f.maxX, y: f.minY), tangent2End: CGPoint(x: f.maxX, y: f.midY), radius: r)
            path.addLine(to: CGPoint(x: f.maxX, y: f.maxY))
            path.closeSubpath()
            return (path, false)
        case "triangle", "flowChartExtract":
            return corners([(handle("adj1", 0.5), 0), (1, 1), (0, 1)])
        case "rtTriangle": return corners([(0, 0), (1, 1), (0, 1)])
        case "diamond", "flowChartDecision": return corners([(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)])
        case "parallelogram", "flowChartInputOutput":
            let d = handle("adj1", 0.25) * short / w
            return corners([(d, 0), (1, 0), (1 - d, 1), (0, 1)])
        case "trapezoid":
            let d = handle("adj1", 0.25) * short / w
            return corners([(d, 0), (1 - d, 0), (1, 1), (0, 1)])
        case "pentagon": return regular(5)
        case "hexagon":
            let d = handle("adj1", 0.25) * short / w
            return corners([(d, 0), (1 - d, 0), (1, 0.5), (1 - d, 1), (d, 1), (0, 0.5)])
        case "octagon":
            let x = handle("adj1", 0.29289) * short / w, y = handle("adj1", 0.29289) * short / h
            return corners([(x, 0), (1 - x, 0), (1, y), (1, 1 - y), (1 - x, 1), (x, 1), (0, 1 - y), (0, y)])
        case "star4": return regular(4, inner: handle("adj1", 0.125))
        case "star5": return regular(5, inner: handle("adj1", 0.19098))
        case "star6": return regular(6, inner: handle("adj1", 0.28868))
        case "star8": return regular(8, inner: handle("adj1", 0.375))
        case "homePlate":
            let d = handle("adj1", 0.5) * short / w
            return corners([(0, 0), (1 - d, 0), (1, 0.5), (1 - d, 1), (0, 1)])
        case "chevron":
            let d = handle("adj1", 0.5) * short / w
            return corners([(0, 0), (1 - d, 0), (1, 0.5), (1 - d, 1), (0, 1), (d, 0.5)])
        case "plus", "mathPlus":
            let x = handle("adj1", 0.25) * short / w, y = handle("adj1", 0.25) * short / h
            return corners([(x, 0), (1 - x, 0), (1 - x, y), (1, y), (1, 1 - y), (1 - x, 1 - y), (1 - x, 1), (x, 1), (x, 1 - y), (0, 1 - y), (0, y), (x, y)])
        case "rightArrow", "leftArrow":
            let thick = handle("adj1", 0.5) / 2, d = handle("adj2", 0.5) * short / w, isLeft = name == "leftArrow"
            let right: [(Double, Double)] = [(0, 0.5 - thick), (1 - d, 0.5 - thick), (1 - d, 0), (1, 0.5), (1 - d, 1), (1 - d, 0.5 + thick), (0, 0.5 + thick)]
            return corners(isLeft ? right.map { (1 - $0.0, $0.1) } : right)
        case "downArrow", "upArrow":
            let thick = handle("adj1", 0.5) / 2, d = handle("adj2", 0.5) * short / h, isUp = name == "upArrow"
            let down: [(Double, Double)] = [(0.5 - thick, 0), (0.5 - thick, 1 - d), (0, 1 - d), (0.5, 1), (1, 1 - d), (0.5 + thick, 1 - d), (0.5 + thick, 0)]
            return corners(isUp ? down.map { ($0.0, 1 - $0.1) } : down)
        case "leftRightArrow":
            let thick = handle("adj1", 0.5) / 2, d = min(handle("adj2", 0.5) * short / w, 0.5)
            return corners([(0, 0.5), (d, 0), (d, 0.5 - thick), (1 - d, 0.5 - thick), (1 - d, 0), (1, 0.5), (1 - d, 1), (1 - d, 0.5 + thick), (d, 0.5 + thick), (d, 1)])
        case "heart":
            let path = CGMutablePath()
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: f.minX + x * w, y: f.minY + y * h) }
            path.move(to: p(0.5, 0.25))
            path.addCurve(to: p(0.5, 1), control1: p(0.708, -0.333), control2: p(1.521, 0.25))
            path.addCurve(to: p(0.5, 0.25), control1: p(-0.521, 0.25), control2: p(0.292, -0.333))
            path.closeSubpath()
            return (path, false)
        case "donut", "frame":
            let path = CGMutablePath(), d = handle("adj1", name == "donut" ? 0.25 : 0.125) * short
            if name == "donut" { path.addEllipse(in: f); path.addEllipse(in: f.insetBy(dx: d, dy: d)) } else { path.addRect(f); path.addRect(f.insetBy(dx: d, dy: d)) }
            return (path, false)
        case "wedgeRectCallout", "wedgeRoundRectCallout", "wedgeEllipseCallout":
            let tip = CGPoint(x: f.midX + handle("adj1", -0.20833) * w, y: f.midY + handle("adj2", 0.625) * h), path = CGMutablePath()
            let body = name == "wedgeRectCallout" ? CGPath(rect: f, transform: nil) : name == "wedgeEllipseCallout" ? CGPath(ellipseIn: f, transform: nil)
                : CGPath(roundedRect: f, cornerWidth: short * 0.16667, cornerHeight: short * 0.16667, transform: nil)
            let angle = atan2(tip.y - f.midY, tip.x - f.midX), wide = short * 0.12
            path.addLines(between: [tip, CGPoint(x: f.midX - sin(angle) * wide, y: f.midY + cos(angle) * wide), CGPoint(x: f.midX + sin(angle) * wide, y: f.midY - cos(angle) * wide)])
            path.closeSubpath()
            return (body.union(path), false)
        default: return further(name, handles, f) ?? (CGPath(rect: f, transform: nil), false)
        }
    }
}
