//
//  DeckPainter.swift
//  TopPresenter
//
//  Paints a slide of a presentation into a picture, away from the main thread.
//

import AppKit
import CoreText

nonisolated enum DeckPainter {
    /// - Parameter step: how many clicks were made on the slide; nil: all of it.
    static func image(of slide: DeckSlide, size: CGSize, pixels width: Int, step: Int? = nil) -> CGImage? {
        let scale = Double(width) / size.width, height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, height < 20_000,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        // From the top left, in points.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        let all = CGRect(origin: .zero, size: size)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(all)
        fill(CGPath(rect: all, transform: nil), all, slide.background, context)
        let hidden = hidden(in: slide, after: step)
        for shape in slide.shapes where hidden[shape.id] != .some(nil) {
            context.saveGState()
            draw(shape, without: (hidden[shape.id] ?? nil) ?? [], scale, context)
            context.restoreGState()
        }
        return context.makeImage()
    }

    /// Shapes that are not there yet, or no more: nil for all of it, or the
    /// numbers of its paragraphs.
    private static func hidden(in slide: DeckSlide, after step: Int?) -> [Int: Set<Int>?] {
        guard let step else { return [:] }
        var hidden: [Int: Set<Int>?] = [:]
        func set(_ build: DeckBuild, isHidden: Bool) {
            guard let paragraphs = build.paragraphs else { return hidden[build.shape] = isHidden ? .some(nil) : .none }
            guard case let known = hidden[build.shape] ?? [], var numbers = known else { return }
            if isHidden { numbers.formUnion(paragraphs) } else { numbers.subtract(paragraphs) }
            hidden[build.shape] = .some(numbers)
        }
        // What comes later is not there before; the first thing that happens to
        // it says so.
        var seen: Set<String> = []
        for build in slide.builds.joined() where seen.insert("\(build.shape) \(build.paragraphs.map { "\($0)" } ?? "")").inserted { set(build, isHidden: build.isEntrance) }
        for build in slide.builds.prefix(step).joined() { set(build, isHidden: !build.isEntrance) }
        return hidden
    }

    // MARK: - A shape

    private static func draw(_ shape: DeckShape, without hidden: Set<Int>, _ scale: Double, _ context: CGContext) {
        let frame = shape.frame, middle = CGPoint(x: frame.midX, y: frame.midY)
        context.translateBy(x: middle.x, y: middle.y)
        context.rotate(by: shape.rotation * .pi / 180)
        context.saveGState()
        context.scaleBy(x: shape.flipsHorizontally ? -1 : 1, y: shape.flipsVertically ? -1 : 1)
        let own = CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height)
        let drawing = DeckOutlines.path(shape.outline, in: own), path = drawing.path
        if let shadow = shape.shadow, shape.fill != .none || shape.picture != nil {
            // Shadows are measured in pixels, whatever the context is scaled to.
            context.setShadow(offset: CGSize(width: shadow.offset.width * scale, height: -shadow.offset.height * scale), blur: shadow.blur * scale, color: shadow.color.cgColor)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        if !drawing.isOpen {
            fill(path, own, shape.fill, context)
            shade(drawing.tones, shape.fill, context)
        }
        if let picture = shape.picture { draw(picture, in: own, clippedTo: path, context) }
        if shape.shadow != nil, shape.fill != .none || shape.picture != nil {
            context.endTransparencyLayer()
            context.setShadow(offset: .zero, blur: 0, color: nil)
        }
        if let line = shape.line {
            if drawing.isFramed { stroke(path, line, drawing.isOpen, context) }
            for (place, own) in drawing.lines.enumerated() { stroke(own, line, place == 0, context) }
        }
        context.restoreGState()
        if let text = shape.text, !text.paragraphs.isEmpty {
            if shape.flipsVertically { context.rotate(by: .pi) }
            DeckLettering.draw(text, in: own, of: DeckOutlines.textArea(shape.outline, in: own), without: hidden, scale, context)
        }
    }

    private static func stroke(_ path: CGPath, _ line: DeckLine, _ isOpen: Bool, _ context: CGContext) {
        let width = max(line.width, 0.1)
        context.saveGState()
        context.setStrokeColor(line.color.cgColor)
        context.setLineWidth(width)
        let dashes: [CGFloat] = switch line.dash {
        case .solid: []
        case .dots: [width, width * 2]
        case .dashes: [width * 4, width * 3]
        case .longDashes: [width * 8, width * 3]
        case .dashDot: [width * 4, width * 3, width, width * 3]
        }
        if !dashes.isEmpty { context.setLineDash(phase: 0, lengths: dashes) }
        context.addPath(path)
        context.strokePath()
        if isOpen, line.startsWithArrow || line.endsWithArrow {
            context.setLineDash(phase: 0, lengths: [])
            context.setFillColor(line.color.cgColor)
            var points: [CGPoint] = []
            path.applyWithBlock { element in
                let count = switch element.pointee.type { case .moveToPoint, .addLineToPoint: 1; case .addQuadCurveToPoint: 2; case .addCurveToPoint: 3; default: 0 }
                for i in 0 ..< count { points.append(element.pointee.points[i]) }
            }
            func head(_ tip: CGPoint, from back: CGPoint) {
                let angle = atan2(tip.y - back.y, tip.x - back.x), length = max(width * 4, 5)
                context.move(to: tip)
                for side in [-0.45, 0.45] { context.addLine(to: CGPoint(x: tip.x - cos(angle + side) * length, y: tip.y - sin(angle + side) * length)) }
                context.closePath()
                context.fillPath()
            }
            if points.count > 1 {
                if line.startsWithArrow { head(points[0], from: points[1]) }
                if line.endsWithArrow { head(points[points.count - 1], from: points[points.count - 2]) }
            }
        }
        context.restoreGState()
    }

    // MARK: - Filling

    /// The sides of a cube: the same colour or picture, lighter or darker.
    private static func shade(_ tones: [(path: CGPath, light: Double)], _ fill: DeckFill, _ context: CGContext) {
        let opacity: Double
        switch fill {
        case .none: return
        case .color(let color): opacity = color.alpha
        case .gradient, .picture: opacity = 1
        }
        for tone in tones {
            context.addPath(tone.path)
            context.setFillColor(gray: tone.light > 0 ? 1 : 0, alpha: abs(tone.light) * opacity)
            context.fillPath()
        }
    }

    private static func fill(_ path: CGPath, _ frame: CGRect, _ fill: DeckFill, _ context: CGContext) {
        switch fill {
        case .none: break
        case .color(let color):
            context.addPath(path)
            context.setFillColor(color.cgColor)
            context.fillPath(using: .evenOdd)
        case .gradient(let stops, let angle):
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.color.cgColor) as CFArray, locations: stops.map { CGFloat($0.at) }) else { return }
            context.saveGState()
            context.addPath(path)
            context.clip(using: .evenOdd)
            let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation], middle = CGPoint(x: frame.midX, y: frame.midY)
            if let angle {
                // From corner to corner, seen along the angle.
                let radians = angle * .pi / 180, across = CGFloat(cos(radians)), down = CGFloat(sin(radians))
                let reach: CGFloat = (abs(across) * frame.width + abs(down) * frame.height) / 2
                let start = CGPoint(x: middle.x - across * reach, y: middle.y - down * reach), end = CGPoint(x: middle.x + across * reach, y: middle.y + down * reach)
                context.drawLinearGradient(gradient, start: start, end: end, options: options)
            } else {
                context.translateBy(x: middle.x, y: middle.y)
                context.scaleBy(x: 1, y: frame.width > 0 ? frame.height / frame.width : 1)
                context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: frame.width / 2 * 2.squareRoot(), options: options)
            }
            context.restoreGState()
        case .picture(let picture): draw(picture, in: frame, clippedTo: path, context)
        }
    }

    private static func draw(_ picture: DeckPicture, in frame: CGRect, clippedTo path: CGPath, _ context: CGContext) {
        guard let (image, dots) = DeckImages.image(picture) else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(path)
        context.clip(using: .evenOdd)
        context.setAlpha(picture.opacity)
        // Core Graphics draws pictures from the bottom up.
        context.scaleBy(x: 1, y: -1)
        if picture.isTiled {
            let tile = CGSize(width: Double(image.width) * 72 / dots, height: Double(image.height) * 72 / dots)
            guard tile.width >= 1, tile.height >= 1 else { return }
            context.draw(image, in: CGRect(x: frame.minX, y: -frame.minY - tile.height, width: tile.width, height: tile.height), byTiling: true)
            return
        }
        let crop = picture.crop, kept = CGSize(width: 1 - crop.left - crop.right, height: 1 - crop.top - crop.bottom)
        guard kept.width > 0.001, kept.height > 0.001 else { return }
        let whole = CGSize(width: frame.width / kept.width, height: frame.height / kept.height)
        context.draw(image, in: CGRect(x: frame.minX - crop.left * whole.width, y: -(frame.minY - crop.top * whole.height) - whole.height, width: whole.width, height: whole.height))
    }
}

/// The pictures of the slides that were painted last: a background is on each.
nonisolated enum DeckImages {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: [(bytes: DeckBytes, changes: [DeckPicture.Change], image: CGImage, dots: Double)] = []

    static func image(_ picture: DeckPicture) -> (CGImage, dots: Double)? {
        if let known = lock.withLock({ kept.first { $0.bytes === picture.bytes && $0.changes == picture.changes } }) { return (known.image, known.dots) }
        guard let source = CGImageSourceCreateWithData(picture.bytes.data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(source) > 0 else { return nil }
        let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any], dots = facts?[kCGImagePropertyDPIWidth] as? Double ?? 72
        // Upright, and no larger than a wall needs: a photo of 50 million dots
        // is 200 MB in memory.
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 4096, kCGImageSourceCreateThumbnailWithTransform: false] as CFDictionary
        let width = facts?[kCGImagePropertyPixelWidth] as? Int ?? 0, height = facts?[kCGImagePropertyPixelHeight] as? Int ?? 0
        guard var image = max(width, height) > 4096 ? CGImageSourceCreateThumbnailAtIndex(source, 0, options) : CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        if !picture.changes.isEmpty { image = changed(image, picture.changes) ?? image }
        lock.withLock {
            kept.append((picture.bytes, picture.changes, image, dots > 0 ? dots : 72))
            if kept.count > 6 { kept.removeFirst() }
        }
        return (image, dots > 0 ? dots : 72)
    }

    /// Dot by dot. No larger than a wall needs, because of the time.
    private static func changed(_ image: CGImage, _ changes: [DeckPicture.Change]) -> CGImage? {
        let part = min(1920 / Double(max(image.width, image.height, 1)), 1), width = max(Int(Double(image.width) * part), 1), height = max(Int(Double(image.height) * part), 1)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let dots = context.data?.bindMemory(to: UInt8.self, capacity: width * height * 4) else { return nil }
        // Three tables of what each brightness becomes, and which part of the
        // three colours makes the brightness.
        for change in changes {
            var tables = [[UInt8]](), isGray = true
            func table(_ value: (Double) -> Double) -> [UInt8] { (0 ..< 256).map { UInt8(min(max(value(Double($0) / 255), 0), 1) * 255 + 0.5) } }
            switch change {
            case .gray: tables = Array(repeating: table { $0 }, count: 3)
            case .between(let dark, let light): tables = [(dark.red, light.red), (dark.green, light.green), (dark.blue, light.blue)].map { ends in table { ends.0 + (ends.1 - ends.0) * $0 } }
            case .light(let brighter, let contrast):
                isGray = false
                tables = Array(repeating: table { ($0 - 0.5) * (contrast < 0 ? 1 + contrast : 1 / max(1 - contrast, 0.01)) + 0.5 + brighter }, count: 3)
            case .split(let at): tables = Array(repeating: table { $0 >= at ? 1 : 0 }, count: 3)
            case .without(let color):
                let own = [color.red, color.green, color.blue].map { Int(($0 * 255).rounded()) }
                for at in stride(from: 0, to: width * height * 4, by: 4) where dots[at + 3] == 255 {
                    // A dot that was packed as a photo is not exactly it.
                    if abs(Int(dots[at]) - own[0]) < 8, abs(Int(dots[at + 1]) - own[1]) < 8, abs(Int(dots[at + 2]) - own[2]) < 8 { for part in 0 ..< 4 { dots[at + part] = 0 } }
                }
                continue
            }
            tables[0].withUnsafeBufferPointer { red in tables[1].withUnsafeBufferPointer { green in tables[2].withUnsafeBufferPointer { blue in
                for at in stride(from: 0, to: width * height * 4, by: 4) {
                    let alpha = Int(dots[at + 3])
                    guard alpha > 0 else { continue }
                    // What is seen through in part is stored darker.
                    func full(_ value: UInt8) -> Int { alpha == 255 ? Int(value) : min(Int(value) * 255 / alpha, 255) }
                    func stored(_ value: UInt8) -> UInt8 { alpha == 255 ? value : UInt8(Int(value) * alpha / 255) }
                    var (r, g, b) = (full(dots[at]), full(dots[at + 1]), full(dots[at + 2]))
                    if isGray { r = (r * 299 + g * 587 + b * 114) / 1000; (g, b) = (r, r) }
                    (dots[at], dots[at + 1], dots[at + 2]) = (stored(red[r]), stored(green[g]), stored(blue[b]))
                }
            } } }
        }
        return context.makeImage()
    }
}
