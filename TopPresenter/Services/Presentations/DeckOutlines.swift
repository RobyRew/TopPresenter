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
    struct Drawing {
        /// Filled, with its edge drawn round it.
        var path: CGPath
        /// Only a line, with nothing inside.
        var isOpen = false
        var isFramed = true
        /// Drawn beside it and never filled: what leads from a note to what it
        /// is about, a crease, a mouth. The first one takes the arrowheads.
        var lines: [CGPath] = []
        /// Parts of it that are lighter, or darker below zero: the side of a
        /// cube.
        var tones: [(path: CGPath, light: Double)] = []
    }

    static func path(_ outline: DeckShape.Outline, in frame: CGRect) -> Drawing {
        switch outline {
        case .path(let path):
            var place = CGAffineTransform(translationX: frame.minX, y: frame.minY).scaledBy(x: max(frame.width, 0.01), y: max(frame.height, 0.01))
            return Drawing(path: path.copy(using: &place) ?? path)
        case .preset(let name, let handles): return preset(name, handles, frame)
        }
    }

    /// Where the words are.
    static func textArea(_ outline: DeckShape.Outline, in frame: CGRect) -> CGRect {
        guard case .preset(let name, let handles) = outline, frame.width > 0, frame.height > 0 else { return frame }
        let w = Double(frame.width), h = Double(frame.height), short = min(w, h)
        func handle(_ name: String, _ usual: Double, _ least: Double = 0, _ most: Double = 1) -> Double { min(max(handles[name] ?? (name == "adj1" ? handles["adj"] : nil) ?? usual, least), most) }
        /// Parts of the box, from the left, the top, the right and the bottom.
        func inside(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> CGRect {
            let left = min(max(left, 0), 1), top = min(max(top, 0), 1), right = min(max(right, 0), 1 - left), bottom = min(max(bottom, 0), 1 - top)
            return CGRect(x: frame.minX + left * w, y: frame.minY + top * h, width: (1 - left - right) * w, height: (1 - top - bottom) * h)
        }
        func evenly(_ size: Double) -> CGRect { inside(size / w, size / h, size / w, size / h) }
        switch name {
        case "ellipse", "flowChartConnector", "flowChartOr", "flowChartSummingJunction", "flowChartMagneticTape", "wedgeEllipseCallout", "donut", "smileyFace", "noSmoking": return inside(0.146, 0.146, 0.146, 0.146)
        case "roundRect", "flowChartAlternateProcess": return evenly(radius(handles, frame) * 0.29289)
        case "wedgeRoundRectCallout": return evenly(short * handle("adj3", 0.16667, 0, 0.5) * 0.29289)
        case "plaque": return evenly(short * handle("adj1", 0.16667, 0, 0.5) * 0.70711)
        case "bevel", "frame": return evenly(short * handle("adj1", 0.125, 0, 0.5))
        case "octagon": return evenly(short * handle("adj1", 0.29289, 0, 0.5) / 2)
        case "diamond", "flowChartDecision": return inside(0.25, 0.25, 0.25, 0.25)
        case "triangle", "flowChartExtract":
            let left = handle("adj1", 0.5) / 2
            return inside(left, 0.5, 0.5 - left, 0)
        case "flowChartMerge": return inside(0.25, 0, 0.25, 0.5)
        case "rtTriangle": return inside(1 / 12, 7 / 12, 5 / 12, 1 / 12)
        case "trapezoid":
            let part = min(handle("adj1", 0.25, 0, 100) * short / w * 2, 1) / 3
            return inside(part, part, part, 0)
        case "plus":
            let size = short * handle("adj1", 0.25, 0, 0.5)
            return w > h ? inside(0, size / h, 0, size / h) : inside(size / w, 0, size / w, 0)
        case "homePlate": return inside(0, 0, handle("adj1", 0.5, 0, 100) * short / w / 2, 0)
        case "chevron":
            let size = handle("adj1", 0.5, 0, 100) * short / w
            return size < 0.5 ? inside(size, 0, size, 0) : frame
        case "rightArrow", "leftArrow", "leftRightArrow", "notchedRightArrow":
            let above = 0.5 - handle("adj1", 0.5) / 2, head = min(handle("adj2", 0.5, 0, 100) * short / w, 1), free = head * (1 - above * 2)
            return inside(name == "leftArrow" || name == "leftRightArrow" ? head - free : name == "notchedRightArrow" ? free : 0, above, name == "leftArrow" ? 0 : head - free, above)
        case "downArrow", "upArrow", "upDownArrow":
            let beside = 0.5 - handle("adj1", 0.5) / 2, head = min(handle("adj2", 0.5, 0, 100) * short / h, 1), left = head * beside * 2
            return inside(beside, name == "downArrow" ? 0 : left, beside, name == "upArrow" ? 0 : left)
        case "rightArrowCallout": return inside(0, 0, 1 - handle("adj4", 0.64977), 0)
        case "leftArrowCallout": return inside(1 - handle("adj4", 0.64977), 0, 0, 0)
        case "downArrowCallout": return inside(0, 0, 0, 1 - handle("adj4", 0.64977))
        case "upArrowCallout": return inside(0, 1 - handle("adj4", 0.64977), 0, 0)
        case "leftRightArrowCallout": let beside = 0.5 - handle("adj4", 0.48123) / 2; return inside(beside, 0, beside, 0)
        case "upDownArrowCallout": let above = 0.5 - handle("adj4", 0.48123) / 2; return inside(0, above, 0, above)
        case "quadArrowCallout": let round = 0.5 - handle("adj4", 0.48123) / 2; return inside(round, round, round, round)
        case "can":
            let lid = short * handle("adj1", 0.25, 0, 100) / 2 / h
            return inside(0, lid * 2, 0, lid)
        case "cube":
            let deep = short * handle("adj1", 0.25)
            return inside(0, deep / h, deep / w, 0)
        case "foldedCorner": return inside(0, 0, 0, short * handle("adj1", 0.16667, 0, 0.5) / h)
        case "heart": return inside(1 / 6, 0.25, 1 / 6, 1 / 3)
        case "cloud", "cloudCallout": return inside(0.1378, 0.151, 0.2089, 0.1974)
        case "ribbon", "ellipseRibbon": let beside = 0.5 - handle("adj2", 0.5, 0.25, 0.75) / 2; return inside(beside, handle("adj1", name == "ribbon" ? 0.16667 : 0.25), beside, 0)
        case "ribbon2", "ellipseRibbon2": let beside = 0.5 - handle("adj2", 0.5, 0.25, 0.75) / 2; return inside(beside, 0, beside, handle("adj1", name == "ribbon2" ? 0.16667 : 0.25))
        case "horizontalScroll": let size = short * handle("adj1", 0.125, 0, 0.25); return inside(size / w, size / h, size / 2 / w, size / h)
        case "verticalScroll": let size = short * handle("adj1", 0.125, 0, 0.25); return inside(size / w, size / h, size / w, size / 2 / h)
        case "flowChartInputOutput", "flowChartManualOperation", "flowChartPreparation": return inside(0.2, 0, 0.2, 0)
        case "flowChartPredefinedProcess": return inside(0.125, 0, 0.125, 0)
        case "flowChartInternalStorage": return inside(0.125, 0.125, 0, 0)
        case "flowChartDocument": return inside(0, 0, 0, 0.198)
        case "flowChartMultidocument": return inside(0, 0.1701, 0.1391, 0.1657)
        case "flowChartTerminator": return inside(0.0471, 0.1464, 0.0471, 0.1464)
        case "flowChartManualInput", "flowChartPunchedCard": return inside(0, 0.2, 0, 0)
        case "flowChartPunchedTape": return inside(0, 0.2, 0, 0.2)
        case "flowChartOffpageConnector": return inside(0, 0, 0, 0.2)
        case "flowChartMagneticDisk": return inside(0, 1 / 3, 0, 1 / 6)
        case "flowChartMagneticDrum": return inside(1 / 6, 0, 1 / 3, 0)
        case "flowChartOnlineStorage", "flowChartDisplay": return inside(1 / 6, 0, 1 / 6, 0)
        case "flowChartDelay": return inside(0, 0.1464, 0.1464, 0.1464)
        default: return frame
        }
    }

    private static func radius(_ handles: [String: Double], _ frame: CGRect) -> Double { min(frame.width, frame.height) * min(max(handles["adj"] ?? handles["adj1"] ?? 0.16667, 0), 0.5) }

    private static func preset(_ name: String, _ handles: [String: Double], _ f: CGRect) -> Drawing {
        let w = f.width, h = f.height, short = min(w, h)
        func handle(_ name: String, _ usual: Double) -> Double { handles[name] ?? (name == "adj1" ? handles["adj"] : nil) ?? usual }
        /// Corners as parts of the box.
        func corners(_ points: [(Double, Double)]) -> Drawing {
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: f.minX + $0.0 * w, y: f.minY + $0.1 * h) })
            path.closeSubpath()
            return Drawing(path: path)
        }
        switch name {
        case "line", "straightConnector1":
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: f.minX, y: f.minY), CGPoint(x: f.maxX, y: f.maxY)])
            return Drawing(path: path, isOpen: true)
        case "bentConnector3", "bentConnector2":
            let path = CGMutablePath(), x = f.minX + w * (name == "bentConnector2" ? 1 : handle("adj1", 0.5))
            path.addLines(between: [CGPoint(x: f.minX, y: f.minY), CGPoint(x: x, y: f.minY), CGPoint(x: x, y: f.maxY), CGPoint(x: f.maxX, y: f.maxY)])
            return Drawing(path: path, isOpen: true)
        case "ellipse", "flowChartConnector": return Drawing(path: CGPath(ellipseIn: f, transform: nil))
        case "roundRect", "flowChartAlternateProcess":
            let r = radius(handles, f)
            return Drawing(path: CGPath(roundedRect: f, cornerWidth: r, cornerHeight: r, transform: nil))
        case "triangle", "flowChartExtract":
            return corners([(handle("adj1", 0.5), 0), (1, 1), (0, 1)])
        case "rtTriangle": return corners([(0, 0), (1, 1), (0, 1)])
        case "diamond", "flowChartDecision": return corners([(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)])
        case "parallelogram":
            let d = handle("adj1", 0.25) * short / w
            return corners([(d, 0), (1, 0), (1 - d, 1), (0, 1)])
        case "trapezoid":
            let d = handle("adj1", 0.25) * short / w
            return corners([(d, 0), (1 - d, 0), (1, 1), (0, 1)])
        case "hexagon":
            let d = handle("adj1", 0.25) * short / w
            return corners([(d, 0), (1 - d, 0), (1, 0.5), (1 - d, 1), (d, 1), (0, 0.5)])
        case "octagon":
            let x = handle("adj1", 0.29289) * short / w, y = handle("adj1", 0.29289) * short / h
            return corners([(x, 0), (1 - x, 0), (1, y), (1, 1 - y), (1 - x, 1), (x, 1), (0, 1 - y), (0, y)])
        case "homePlate":
            let d = handle("adj1", 0.5) * short / w
            return corners([(0, 0), (1 - d, 0), (1, 0.5), (1 - d, 1), (0, 1)])
        case "chevron":
            let d = handle("adj1", 0.5) * short / w
            return corners([(0, 0), (1 - d, 0), (1, 0.5), (1 - d, 1), (0, 1), (d, 0.5)])
        case "plus":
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
            return Drawing(path: path)
        case "donut", "frame":
            let path = CGMutablePath(), d = handle("adj1", name == "donut" ? 0.25 : 0.125) * short
            if name == "donut" { path.addEllipse(in: f); path.addEllipse(in: f.insetBy(dx: d, dy: d)) } else { path.addRect(f); path.addRect(f.insetBy(dx: d, dy: d)) }
            return Drawing(path: path)
        default: return further(name, handles, f) ?? Drawing(path: CGPath(rect: f, transform: nil))
        }
    }
}
