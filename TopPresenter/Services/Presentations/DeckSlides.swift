//
//  DeckSlides.swift
//  TopPresenter
//
//  Makes slides of this app out of the slides of a PowerPoint file. The words
//  and the pictures of a slide become boxes that can be changed; what has no
//  equal here (shapes, lines, turned letters, tables) is painted into the
//  background, where it stands as it stood.
//
//  Screens are 16:9 and many files are 4:3. Such a slide stands in the middle
//  at its full height, and what reached from edge to edge there does so here.
//

import AppKit
@preconcurrency import CoreGraphics
import Foundation

/// A slide on its way to becoming one of ours. Places are parts of the picture.
nonisolated struct DeckSlideDraft: Sendable {
    struct Words: Sendable, Equatable {
        var text = ""
        var frame = CGRect.zero
        var font = "", size = 0.0, isBold = false
        var color = DeckColor.white
        /// As the layouts say it.
        var align = "leading", anchor = "top"
        var lineSpacing = 0.0, tracking = 0.0
        var isUppercase = false, hasShadow = false
    }

    struct Picture: Sendable, Equatable {
        var file = "", type = "image"
        var frame = CGRect.zero
        var opacity = 1.0
    }

    enum Part: Sendable, Equatable { case title(Words), words(Words), text(Words), picture(Picture) }

    /// From the back to the front.
    var parts: [Part] = []
    /// What a title says that is painted: the slide is still called so.
    var paintedTitle = ""
    /// Behind everything, "RRGGBB"; to the bottom it becomes the other one.
    var color = "000000", endColor = ""
    var background: String?
    var notes = ""
}

nonisolated enum DeckSlides {
    struct Made: Sendable {
        var slides: [DeckSlideDraft] = []
        /// What the document calls itself.
        var title = ""
        var leftOut: Set<DeckGap> = []
        /// Of the whole file, to know it again.
        var source = ""
    }

    /// Reads the file and puts its pictures into `folder`.
    @concurrent static func make(ofFileAt url: URL, into folder: URL, onProgress: @Sendable (Double) -> Void = { _ in }) async throws -> Made {
        let isOpened = url.startAccessingSecurityScopedResource()
        defer { if isOpened { url.stopAccessingSecurityScopedResource() } }
        let deck: Deck
        do {
            deck = try Deck(contentsOf: url)
        } catch BinaryPowerPoint.ReadError.encrypted {
            throw SongImportError.invalidFormat(String(localized: "the presentation is protected with a password", comment: "Import error"))
        } catch {
            throw SongImportError.invalidFormat(String(localized: "not a PowerPoint presentation", comment: "Import error"))
        }
        guard !deck.slides.isEmpty else { throw SongImportError.invalidFormat(String(localized: "the presentation has no slides", comment: "Import error")) }
        var made = Made(title: deck.title, source: (try? Data(contentsOf: url, options: .mappedIfSafe)).map { ContentFingerprint.digest(of: $0) } ?? "")
        for (place, slide) in deck.slides.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool { made.slides.append(try draft(of: slide, in: deck.size) { try SlideMedia.store($0, type: $1, in: folder) }) }
            made.leftOut.formUnion(slide.leftOut)
            onProgress(Double(place + 1) / Double(deck.slides.count))
        }
        return made
    }

    // MARK: - One slide

    /// `store` keeps a picture and says what it is called there.
    static func draft(of slide: DeckSlide, in size: CGSize, store: (Data, String) throws -> String) rethrows -> DeckSlideDraft {
        let wall = Wall(size), shapes = slide.shapes.map(wall.place)
        var draft = DeckSlideDraft(notes: slide.notes)

        // The words.
        let cells = Dictionary(grouping: shapes, by: \.id).filter { $0.value.count > 1 }
        /// Something lies over it that lets nothing through: it is not seen, and
        /// is painted where nobody sees it either.
        func isCovered(_ place: Int) -> Bool {
            let frame = shapes[place].frame
            return shapes[(place + 1)...].contains { over in
                guard over.isOpaque else { return false }
                let common = over.frame.intersection(frame)
                return !common.isNull && common.width * common.height > frame.width * frame.height * 0.8
            }
        }
        var texts = shapes.indices.filter { place in
            let shape = shapes[place]
            guard shape.isOwn, shape.role != .margin, cells[shape.id] == nil, let text = shape.text, !isCovered(place) else { return false }
            return shape.rotation == 0 && !shape.flipsVertically && text.turn == .none && text.rotation == 0 && !text.fillsBox && text.lines.contains { $0.contains { !$0.isWhitespace } }
        }
        func lines(_ place: Int) -> [String] { shapes[place].text?.lines.filter { !$0.allSatisfy(\.isWhitespace) } ?? [] }
        func letters(_ place: Int) -> Int { lines(place).reduce(0) { $0 + $1.count } }
        func area(_ place: Int) -> CGFloat { shapes[place].frame.width * shapes[place].frame.height }
        var title = texts.first { shapes[$0].role == .title }
        // Many write the whole verse into the title.
        if let long = title, lines(long).count > (texts.count == 1 ? 1 : 2) || letters(long) > 60, texts.allSatisfy({ letters($0) <= letters(long) }) { title = nil }
        let others = texts.filter { $0 != title }, most = others.map(letters).max() ?? 0
        // The place for the words has them, unless it is only a line beside them.
        let written = others.filter { shapes[$0].role != .other && letters($0) * 2 > most }
        let main = written.max { (area($0), letters($0)) < (area($1), letters($1)) } ?? others.max { letters($0) < letters($1) }
        // A drawing with many words is a drawing.
        if texts.count > 10 { texts = [title, main].compactMap(\.self).sorted() }
        if title == nil, let painted = shapes.indices.first(where: { shapes[$0].role == .title && !texts.contains($0) && !isCovered($0) }) { draft.paintedTitle = lines(painted).joined(separator: " ") }

        // The pictures, unless something that is painted lies over them.
        var painted: [DeckShape] = [], pictures: [Int: DeckPicture] = [:]
        for place in shapes.indices.reversed() {
            var shape = shapes[place]
            if texts.contains(place) { shape.text = nil }
            guard shape.isSeen else { continue }
            if !painted.contains(where: { $0.frame.intersects(shape.frame) }), let picture = own(shape, wall) { pictures[place] = picture } else { painted.append(shape) }
        }
        painted.reverse()

        for place in shapes.indices {
            if let picture = pictures[place], let made = try stored(picture, shapes[place].frame, wall, store) { draft.parts.append(.picture(made)) }
            guard texts.contains(place), let words = words(of: shapes[place], wall) else { continue }
            draft.parts.append(place == title ? .title(words) : place == main ? .words(words) : .text(words))
        }

        // What is behind them.
        switch slide.background {
        case .color(let color): draft.color = color.hex
        case .gradient(let stops, _): draft.color = stops.first?.color.hex ?? "000000"
        case .none: draft.color = "FFFFFF"
        case .picture: break
        }
        if painted.isEmpty {
            switch slide.background {
            case .none, .color: return draft
            case .gradient(let stops, angle: 90) where stops.count == 2 && stops[0].at < stops[1].at:
                draft.endColor = stops[1].color.hex
                return draft
            default: break
            }
        }
        let behind = DeckSlide(background: wall.widened(slide.background), shapes: painted)
        guard let image = DeckPainter.image(of: behind, size: wall.size, pixels: 1920) else { return draft }
        let isPhoto = behind.background.isShaded || painted.contains { $0.picture != nil || $0.fill.isShaded }
        if let file = encoded(image, asPhoto: isPhoto) { draft.background = try store(file, isPhoto ? "jpg" : "png") }
        return draft
    }

    // MARK: - Pictures

    /// A picture that can be a box: lying straight, with nothing around it, and
    /// large enough to be taken hold of.
    private static func own(_ shape: DeckShape, _ wall: Wall) -> DeckPicture? {
        guard shape.isOwn, let picture = shape.picture, !picture.isTiled, shape.rotation == 0, !shape.flipsHorizontally, !shape.flipsVertically, shape.line == nil, shape.shadow == nil,
              shape.text == nil, case .preset("rect", _) = shape.outline else { return nil }
        let seen = shape.frame.intersection(CGRect(origin: .zero, size: wall.size))
        guard seen.width >= wall.size.width * 0.05, seen.height >= wall.size.height * 0.05 else { return nil }
        // The whole wall: that is the background.
        return seen.width >= wall.size.width * 0.95 && seen.height >= wall.size.height * 0.95 ? nil : picture
    }

    private static func stored(_ picture: DeckPicture, _ frame: CGRect, _ wall: Wall, _ store: (Data, String) throws -> String) rethrows -> DeckSlideDraft.Picture? {
        guard let (image, _) = DeckImages.image(picture) else { return nil }
        let seen = frame.intersection(CGRect(origin: .zero, size: wall.size)), width = Double(image.width), height = Double(image.height)
        // What is cut off in the file, and what hangs over the edge.
        let shown = CGRect(x: picture.crop.left, y: picture.crop.top, width: max(1 - picture.crop.left - picture.crop.right, 0.001), height: max(1 - picture.crop.top - picture.crop.bottom, 0.001))
        let part = CGRect(x: shown.minX + (seen.minX - frame.minX) / frame.width * shown.width, y: shown.minY + (seen.minY - frame.minY) / frame.height * shown.height,
                          width: seen.width / frame.width * shown.width, height: seen.height / frame.height * shown.height)
        var made = DeckSlideDraft.Picture(frame: wall.part(seen), opacity: picture.opacity)

        let isWhole = part.insetBy(dx: 0.002, dy: 0.002).contains(CGRect(x: 0.003, y: 0.003, width: 0.994, height: 0.994)) || (abs(part.minX) < 0.002 && abs(part.minY) < 0.002 && abs(part.width - 1) < 0.004 && abs(part.height - 1) < 0.004)
        let isInProportion = abs(width / height / (seen.width / seen.height) - 1) < 0.02
        // As it is in the file, moving ones too.
        if isWhole, isInProportion, picture.changes.isEmpty, let type = type(of: picture.bytes.start), case let data = picture.bytes.data, type == "gif" || data.count < 1_500_000 {
            made.file = try store(data, type)
            made.type = type == "gif" ? "gif" : "image"
            return made
        }
        let dots = CGRect(x: part.minX * width, y: part.minY * height, width: part.width * width, height: part.height * height)
        guard let cut = isWhole ? image : image.cropping(to: dots.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))) else { return nil }
        // Pulled to the proportions it is shown in, and no larger than a wall
        // needs.
        let most = 1920 * seen.width / wall.size.width * 1.25, across = min(Double(cut.width), most), tall = across * seen.height / seen.width
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(cut.alphaInfo)
        guard across >= 1, tall >= 1, let context = CGContext(data: nil, width: Int(across.rounded()), height: Int(tall.rounded()), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                              bitmapInfo: (isOpaque ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(cut, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        guard let small = context.makeImage(), let file = encoded(small, asPhoto: isOpaque) else { return nil }
        made.file = try store(file, isOpaque ? "jpg" : "png")
        return made
    }

    /// Of those that can be shown from their file.
    private static func type(of start: [UInt8]) -> String? {
        start.starts(with: [0xFF, 0xD8, 0xFF]) ? "jpg" : start == [0x89, 0x50, 0x4E, 0x47] ? "png" : start == [0x47, 0x49, 0x46, 0x38] ? "gif" : nil
    }

    private static func encoded(_ image: CGImage, asPhoto: Bool) -> Data? {
        let dots = NSBitmapImageRep(cgImage: image)
        return asPhoto ? dots.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) : dots.representation(using: .png, properties: [:])
    }

    // MARK: - Words

    private static func words(of shape: DeckShape, _ wall: Wall) -> DeckSlideDraft.Words? {
        guard let text = shape.text, let style = most(text.paragraphs.flatMap(\.runs).map { ($0.style, $0.text.count) }) else { return nil }
        var words = DeckSlideDraft.Words()
        var letters = style
        letters.size *= text.scale
        let font = DeckFonts.font(letters, 1), natural = font.ascender - font.descender + font.leading

        let first = text.paragraphs.first { $0.runs.contains { !$0.text.allSatisfy(\.isWhitespace) } } ?? DeckParagraph()
        // Empty lines at the top and at the end are only distance.
        var lines = lines(of: text, letters: letters.size, from: first)
        let above = lines.prefix { $0.isEmpty }.count
        lines.removeFirst(above)
        let below = lines.reversed().prefix { $0.isEmpty }.count
        lines.removeLast(below)
        guard !lines.isEmpty else { return nil }
        words.text = lines.joined(separator: "\n")

        words.font = style.isItalic ? font.fontName : DeckFonts.name(style.font)
        words.isBold = style.isBold && !style.isItalic
        words.size = letters.size * wall.points
        words.color = style.color
        words.isUppercase = style.isUppercase
        words.hasShadow = style.hasShadow
        words.tracking = style.tracking * wall.points
        words.align = switch first.align {
        case .left, .justified: first.isRightToLeft ? "trailing" : "leading"
        case .center: "center"
        case .right: "trailing"
        }
        words.anchor = switch text.anchor { case .top: "top"; case .middle: "center"; case .bottom: "bottom" }

        // Its place, without the edges of the box.
        var frame = shape.frame
        let inner = CGRect(x: frame.minX + text.insets.left + max(first.margin + min(first.indent, 0), 0), y: frame.minY + text.insets.top, width: 0, height: 0)
        let room = CGSize(width: frame.maxX - text.insets.right - inner.minX, height: frame.maxY - text.insets.bottom - inner.minY)
        if room.width > natural, room.height > 0 { frame = CGRect(origin: inner.origin, size: room) }

        // How far its lines stand from each other.
        func space(_ space: DeckParagraph.Space) -> Double { switch space { case .lines(let part): part * natural; case .points(let points): points * text.scale } }
        var between: Double = switch first.lineSpacing {
        case .lines(let part): (part - text.lineReduction - 1) * natural
        case .points(let points): points * text.scale - natural
        }
        between = max(between, 0)
        func size(_ width: Double) -> CGSize {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = between
            return NSAttributedString(string: words.isUppercase ? words.text.uppercased() : words.text, attributes: [.font: font, .paragraphStyle: style]).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).size
        }
        let paragraphs = text.paragraphs.count - above - below
        if paragraphs > 1 {
            let count = max((size(frame.width).height / (natural + between)).rounded(), Double(paragraphs))
            between += Double(paragraphs - 1) * (space(first.before) + space(first.after)) / max(count - 1, 1)
        }
        words.lineSpacing = between * wall.points

        frame.origin.y += Double(above) * (natural + between)
        frame.size.height = max(frame.height - Double(above + below) * (natural + between), natural)

        // Without a line break where it had none, and as far over the edge of
        // its box as it went there.
        let slack = frame.width * 0.03 + 2, longest = size(.greatestFiniteMagnitude).width
        // A line in smaller letters gets those of the rest: it still is one line.
        let isBroken = text.wraps && text.paragraphs.contains { paragraph in
            let line = NSMutableAttributedString()
            for run in paragraph.runs {
                var style = run.style
                style.size *= text.scale
                line.append(NSAttributedString(string: run.text, attributes: [.font: DeckFonts.font(style, 1)]))
            }
            return line.boundingRect(with: CGSize(width: Double.greatestFiniteMagnitude, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]).width > frame.width + slack
        }
        let wide = isBroken ? frame.width : max(longest, frame.width)
        let width = wide + slack, height = max(size(width).height * 1.04, frame.height)
        frame.origin.x -= words.align == "center" ? (width - frame.width) / 2 : words.align == "trailing" ? width - frame.width : 0
        if !text.shrinks { frame.origin.y -= words.anchor == "center" ? (height - frame.height) / 2 : words.anchor == "bottom" ? height - frame.height : 0 }
        frame.size = CGSize(width: width, height: text.shrinks ? frame.height : height)
        words.frame = wall.part(frame.intersection(CGRect(origin: .zero, size: wall.size)))
        return words.frame.width > 0 && words.frame.height > 0 ? words : nil
    }

    /// As it stands there, with the signs and numbers before its paragraphs. A
    /// box of ours has one edge: what stands further in than `first` gets wide
    /// spaces, as wide as `letters` each, or the points under a point stood in
    /// one row with it.
    private static func lines(of text: DeckText, letters: Double, from first: DeckParagraph) -> [String] {
        func edge(_ paragraph: DeckParagraph) -> Double { max(paragraph.margin + min(paragraph.indent, 0), 0) }
        func further(_ paragraph: DeckParagraph) -> String {
            guard letters > 0, !paragraph.isRightToLeft, paragraph.align == .left || paragraph.align == .justified else { return "" }
            return String(repeating: "\u{2003}", count: Int(min(max((edge(paragraph) - edge(first)) / letters, 0), 12).rounded()))
        }
        var counts: [Int: Int] = [:]
        return text.paragraphs.flatMap { paragraph -> [String] in
            var lines = paragraph.runs.map(\.words).joined().unicodeScalars.split(omittingEmptySubsequences: false) { [0x0A, 0x0B, 0x0D, 0x2028, 0x2029].contains($0.value) }.map { String(String.UnicodeScalarView($0)).trimmingCharacters(in: .whitespaces) }
            let isEmpty = lines.allSatisfy(\.isEmpty)
            for level in counts.keys where level > paragraph.level { counts[level] = nil }
            switch paragraph.bullet {
            case .none: if !isEmpty { counts[paragraph.level] = nil }
            case .sign(let sign): if !isEmpty { lines[0] = DeckFonts.sign(sign, in: paragraph.bulletFont) + " " + lines[0] }
            case .number(let style, let start):
                guard !isEmpty else { break }
                let number = counts[paragraph.level].map { $0 + 1 } ?? start
                counts[paragraph.level] = number
                lines[0] = DeckFonts.number(number, style) + " " + lines[0]
            }
            let space = further(paragraph)
            return isEmpty ? [""] : lines.map { $0.isEmpty ? $0 : space + $0 }
        }
    }

    private static func most(_ styles: [(DeckLetters, Int)]) -> DeckLetters? {
        var counted: [(style: DeckLetters, count: Int)] = []
        for (style, count) in styles {
            if let known = counted.firstIndex(where: { $0.style == style }) { counted[known].count += count } else { counted.append((style, count)) }
        }
        return counted.max { $0.count < $1.count }?.style
    }

    // MARK: - From its slide to ours

    /// 16:9, around the slide.
    private struct Wall {
        let slide: CGRect, size: CGSize

        init(_ size: CGSize) {
            let shape = 16.0 / 9
            self.size = size.width / size.height < shape ? CGSize(width: size.height * shape, height: size.height) : CGSize(width: size.width, height: size.width / shape)
            slide = CGRect(x: (self.size.width - size.width) / 2, y: (self.size.height - size.height) / 2, width: size.width, height: size.height)
        }

        /// How large a point is, where a picture is 1080 high.
        var points: Double { 1080 / size.height }

        func part(_ frame: CGRect) -> CGRect { CGRect(x: frame.minX / size.width, y: frame.minY / size.height, width: frame.width / size.width, height: frame.height / size.height) }

        func place(_ shape: DeckShape) -> DeckShape {
            var shape = shape
            let from = shape.frame.offsetBy(dx: slide.minX, dy: slide.minY)
            shape.frame = from
            guard slide.size != size, shape.rotation == 0, case .preset("rect", _) = shape.outline, shape.isSeenWithoutWords else { return shape }
            let near = CGSize(width: slide.width * 0.01, height: slide.height * 0.01)
            let left = from.minX <= slide.minX + near.width, right = from.maxX >= slide.maxX - near.width
            let top = from.minY <= slide.minY + near.height, bottom = from.maxY >= slide.maxY - near.height
            // A picture only where it reaches both edges: it is not pulled.
            let isPicture = shape.picture != nil || { if case .picture = shape.fill { true } else { false } }()
            if size.width > slide.width, isPicture ? left && right : left || right {
                let x = left ? min(from.minX, 0) : from.minX
                shape.frame = CGRect(x: x, y: from.minY, width: (right ? max(from.maxX, size.width) : from.maxX) - x, height: from.height)
            }
            if size.height > slide.height, isPicture ? top && bottom : top || bottom {
                let y = top ? min(from.minY, 0) : from.minY
                shape.frame = CGRect(x: from.minX, y: y, width: from.width, height: (bottom ? max(from.maxY, size.height) : from.maxY) - y)
            }
            shape.picture = shape.picture.map { cut($0, from, shape.frame) }
            if case .picture(let picture) = shape.fill { shape.fill = .picture(cut(picture, from, shape.frame)) }
            // Its words stay where they were.
            shape.text?.insets.left += from.minX - shape.frame.minX
            shape.text?.insets.right += shape.frame.maxX - from.maxX
            shape.text?.insets.top += from.minY - shape.frame.minY
            shape.text?.insets.bottom += shape.frame.maxY - from.maxY
            return shape
        }

        /// The picture behind the slide fills the wall.
        func widened(_ fill: DeckFill) -> DeckFill {
            if case .picture(let picture) = fill { .picture(cut(picture, slide, CGRect(origin: .zero, size: size))) } else { fill }
        }

        /// So much taken off above and below, or at the sides, that it is not
        /// pulled when its frame grows.
        private func cut(_ picture: DeckPicture, _ from: CGRect, _ to: CGRect) -> DeckPicture {
            guard !picture.isTiled, from.width > 0, from.height > 0 else { return picture }
            var picture = picture
            let part = (from.width / from.height) / (to.width / to.height)
            if part < 1 {
                let off = (1 - picture.crop.top - picture.crop.bottom) * (1 - part) / 2
                picture.crop.top += off
                picture.crop.bottom += off
            } else {
                let off = (1 - picture.crop.left - picture.crop.right) * (1 - 1 / part) / 2
                picture.crop.left += off
                picture.crop.right += off
            }
            return picture
        }
    }
}

nonisolated extension DeckColor {
    /// "RRGGBB"
    var hex: String {
        func two(_ part: Double) -> String { let text = String(Int((min(max(part, 0), 1) * 255).rounded()), radix: 16, uppercase: true); return text.count < 2 ? "0" + text : text }
        return two(red) + two(green) + two(blue)
    }
}

private nonisolated extension DeckFill {
    /// It goes over from one colour to another.
    var isShaded: Bool { switch self { case .gradient, .picture: true; case .none, .color: false } }
}

private nonisolated extension DeckShape {
    /// Nothing is seen through it.
    var isOpaque: Bool {
        guard rotation == 0, case .preset("rect", _) = outline else { return false }
        return switch fill {
        case .color(let color): color.alpha > 0.98
        case .gradient(let stops, _): stops.allSatisfy { $0.color.alpha > 0.98 }
        case .picture(let picture): picture.opacity > 0.98 && picture.bytes.isPhoto
        case .none: picture.map { $0.opacity > 0.98 && $0.bytes.isPhoto } ?? false
        }
    }

    var isSeenWithoutWords: Bool { fill != .none || line != nil || picture != nil }
    var isSeen: Bool { isSeenWithoutWords || text?.lines.contains { !$0.isEmpty } == true }
}
