//
//  DeckLettering.swift
//  TopPresenter
//
//  The text of a shape, laid out with Core Text.
//

import AppKit
import CoreText

nonisolated enum DeckLettering {
    /// PowerPoint measured letters by the dots of a screen, and its lines come out
    /// a little shorter than ours: of 9,554 decks the lines somebody fitted into
    /// their box go up to 1.024 of it, and hardly one further. Without this the
    /// last word of such a line would fall onto the next.
    private static let slack = 1.024

    /// One paragraph, ready to be drawn.
    private struct Laid {
        var lines: [(line: CTLine, x: Double, ascent: Double, height: Double)] = []
        var bullet: (line: CTLine, x: Double)?
        var before = 0.0, after = 0.0
        var height: Double { lines.reduce(0) { $0 + $1.height } }
    }

    static func draw(_ text: DeckText, in frame: CGRect, of area: CGRect, without hidden: Set<Int>, _ scale: Double, _ context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.rotate(by: text.rotation * .pi / 180)
        var area = area
        if text.turn != .none {
            context.rotate(by: text.turn == .clockwise ? .pi / 2 : -.pi / 2)
            area = CGRect(x: -area.height / 2 + area.midY, y: -area.width / 2 - area.midX, width: area.height, height: area.width)
        }
        if text.fillsBox { return fill(area, with: text, scale, context) }
        area = CGRect(x: area.minX + text.insets.left, y: area.minY + text.insets.top,
                      width: max(area.width - text.insets.left - text.insets.right, 1), height: max(area.height - text.insets.top - text.insets.bottom, 1))

        // A font this Mac does not have is wider or narrower than the one the
        // lines were made for: then the text may be a little smaller.
        let isForeign = text.paragraphs.contains { $0.runs.contains { !DeckFonts.isHere($0.style.font) } }
        var size = text.scale, laid = lay(text, area.width, size), height = height(laid)
        if text.shrinks || isForeign {
            let least = size * (text.shrinks ? 0.25 : 0.75)
            while height > area.height + 0.5, size > least {
                size = max(size * 0.95, least)
                laid = lay(text, area.width, size)
                height = self.height(laid)
            }
        }
        var y = switch text.anchor {
        case .top: area.minY
        case .middle: area.midY - height / 2
        case .bottom: area.maxY - height
        }
        // Core Text draws upwards.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for (index, paragraph) in laid.enumerated() {
            if index > 0 { y += paragraph.before }
            for (number, line) in paragraph.lines.enumerated() {
                if !hidden.contains(index) {
                    if number == 0, let bullet = paragraph.bullet {
                        context.textPosition = CGPoint(x: area.minX + bullet.x, y: y + line.ascent)
                        CTLineDraw(bullet.line, context)
                    }
                    draw(line.line, at: CGPoint(x: area.minX + line.x, y: y + line.ascent), scale, context)
                }
                y += line.height
            }
            y += paragraph.after
        }
    }

    /// Of a text in a box so wide, with the edges of the box.
    static func height(of text: DeckText, in width: Double) -> Double {
        height(lay(text, max(width - text.insets.left - text.insets.right, 1), text.scale)) + text.insets.top + text.insets.bottom
    }

    private static func fill(_ area: CGRect, with text: DeckText, _ scale: Double, _ context: CGContext) {
        var text = text, y = 0.0, lines: [(line: CTLine, at: CGPoint)] = []
        text.wraps = false
        for line in lay(text, area.width, 1).flatMap(\.lines) {
            lines.append((line.line, CGPoint(x: line.x, y: y + line.ascent)))
            y += line.height
        }
        var ink = CGRect.null
        for item in lines {
            let own = CTLineGetBoundsWithOptions(item.line, .useGlyphPathBounds)
            if !own.isEmpty { ink = ink.union(CGRect(x: item.at.x + own.minX, y: item.at.y - own.maxY, width: own.width, height: own.height)) }
        }
        guard !ink.isNull, ink.width > 0, ink.height > 0 else { return }
        context.translateBy(x: area.minX, y: area.minY)
        context.scaleBy(x: area.width / ink.width, y: area.height / ink.height)
        context.translateBy(x: -ink.minX, y: -ink.minY)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for item in lines { draw(item.line, at: item.at, scale, context) }
    }

    private static func height(_ laid: [Laid]) -> Double {
        laid.enumerated().reduce(0) { $0 + $1.element.height + ($1.offset > 0 ? $1.element.before : 0) + ($1.offset < laid.count - 1 ? $1.element.after : 0) }
    }

    private static let shadowKey = NSAttributedString.Key("DeckShadow")

    private static func draw(_ line: CTLine, at point: CGPoint, _ scale: Double, _ context: CGContext) {
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as! [NSAttributedString.Key: Any], hasShadow = attributes[shadowKey] != nil
            let size = (attributes[.font] as? NSFont)?.pointSize ?? 18, count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            context.saveGState()
            if hasShadow { context.setShadow(offset: CGSize(width: size * 0.05 * scale, height: -size * 0.05 * scale), blur: size * 0.05 * scale, color: CGColor(gray: 0, alpha: 0.6)) }
            context.textPosition = point
            CTRunDraw(run, context, CFRange())
            // Core Text draws no line through a word, and under it only with an
            // attribute NSAttributedString does not hand on in every font.
            var origin = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &origin)
            let width = CTRunGetTypographicBounds(run, CFRange(), nil, nil, nil), color = attributes[.foregroundColor] as? NSColor ?? .black
            context.setFillColor(color.cgColor)
            if attributes[.strikethroughStyle] != nil { context.fill(CGRect(x: point.x + origin.x, y: point.y - size * 0.28, width: width, height: size * 0.05)) }
            if attributes[.underlineStyle] != nil { context.fill(CGRect(x: point.x + origin.x, y: point.y + size * 0.1, width: width, height: size * 0.05)) }
            context.restoreGState()
        }
    }

    // MARK: - Laying out

    private static func lay(_ text: DeckText, _ width: Double, _ scale: Double) -> [Laid] {
        var numbers: [Int: Int] = [:]
        return text.paragraphs.map { paragraph in
            if case .number(_, let start) = paragraph.bullet { numbers[paragraph.level] = numbers[paragraph.level].map { $0 + 1 } ?? start } else if !paragraph.runs.isEmpty { numbers[paragraph.level] = nil }
            for level in numbers.keys where level > paragraph.level { numbers[level] = nil }
            return lay(paragraph, number: numbers[paragraph.level] ?? 1, text.wraps ? width : .infinity, width, scale, text.lineReduction)
        }
    }

    private static func lay(_ paragraph: DeckParagraph, number: Int, _ width: Double, _ area: Double, _ scale: Double, _ reduction: Double) -> Laid {
        let string = NSMutableAttributedString()
        for run in paragraph.runs { string.append(NSAttributedString(string: DeckFonts.drawn(run.style.isUppercase && !DeckFonts.isOfSigns(run.style.font) ? run.text.uppercased() : run.text, in: run.style.font), attributes: attributes(run.style, scale))) }
        var laid = Laid()
        let first = paragraph.runs.first?.style, largest = (paragraph.runs.map(\.style.size).max() ?? paragraph.endSize) * scale
        func points(_ space: DeckParagraph.Space) -> Double { switch space { case .lines(let part): part * largest * 1.2; case .points(let points): points * scale } }
        (laid.before, laid.after) = (points(paragraph.before), points(paragraph.after))

        func add(_ line: CTLine, _ x: Double, empty font: NSFont? = nil) {
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            if let font { (ascent, descent, leading) = (font.ascender, -font.descender, font.leading) }
            let natural = ascent + descent + leading
            switch paragraph.lineSpacing {
            case .lines(let part):
                // Less than one takes it off above the letters.
                let part = max(part - reduction, 0.1)
                laid.lines.append((line, x, ascent + leading / 2 + natural * (part - 1), natural * part))
            case .points(let points): laid.lines.append((line, x, points * scale * 0.8, points * scale))
            }
        }

        guard string.length > 0 else {
            var style = first ?? DeckLetters()
            style.size = paragraph.endSize
            add(CTLineCreateWithAttributedString(NSAttributedString(string: "")), 0, empty: DeckFonts.font(style, scale))
            return laid
        }

        let setter = CTTypesetterCreateWithAttributedString(string), text = string.string as NSString
        var start = 0, isFirst = true
        while start < string.length {
            let left = paragraph.margin + (isFirst && paragraph.bullet == .none ? paragraph.indent : 0), room = max(width - max(left, 0), 1)
            // A break inside a paragraph is a line of its own.
            let rest = text.range(of: "\u{2028}", range: NSRange(location: start, length: string.length - start))
            var count = room.isFinite ? CTTypesetterSuggestLineBreak(setter, start, room * Self.slack) : string.length - start
            if rest.location != NSNotFound, start + count > rest.location { count = rest.location - start + 1 }
            count = max(count, 1)
            var shown = count
            while shown > 0, let scalar = Unicode.Scalar(text.character(at: start + shown - 1)), scalar.properties.isWhitespace { shown -= 1 }
            // A range without length would be all the rest.
            let line = shown > 0 ? CTTypesetterCreateLine(setter, CFRange(location: start, length: shown)) : CTLineCreateWithAttributedString(NSAttributedString(string: "")), length = CTLineGetTypographicBounds(line, nil, nil, nil)
            let isLast = start + count >= string.length || (rest.location != NSNotFound && start + count > rest.location)
            let free = (width.isFinite ? width : area) - length
            let align = paragraph.isRightToLeft && paragraph.align == .left ? .right : paragraph.align
            // An empty line is as high as the letters of its own break.
            let blank = shown == 0 ? string.attribute(.font, at: start, effectiveRange: nil) as? NSFont : nil
            switch align {
            case .left: add(line, left, empty: blank)
            case .center: add(line, left / 2 + free / 2, empty: blank)
            case .right: add(line, free, empty: blank)
            case .justified: add(isLast || !width.isFinite ? line : CTLineCreateJustifiedLine(line, 1, room) ?? line, left, empty: blank)
            }
            start += count
            isFirst = false
        }
        // After a break at the end there is one more.
        if text.character(at: string.length - 1) == 0x2028 {
            var end = paragraph.runs.last?.style ?? DeckLetters()
            (end.size, end.baseline) = (paragraph.endSize, 0)
            add(CTLineCreateWithAttributedString(NSAttributedString(string: "")), paragraph.margin, empty: DeckFonts.font(end, scale))
        }

        if paragraph.bullet != .none, var style = first {
            style.isUnderlined = false
            (style.color, style.size) = (paragraph.bulletColor ?? style.color, style.size * paragraph.bulletSize)
            // A paragraph that begins with a sign: a dash in front of it is one in
            // the font of the words, and a mailbox in Wingdings.
            if DeckFonts.isOfSigns(style.font), !paragraph.bullet.isSignOfAFont { style.font = paragraph.runs.first { !DeckFonts.isOfSigns($0.style.font) }?.style.font ?? "Arial" }
            var sign = ""
            switch paragraph.bullet {
            case .sign(let text):
                if let font = paragraph.bulletFont { style.font = font }
                sign = DeckFonts.drawn(text, in: style.font)
            case .number(let kind, _): sign = DeckFonts.number(number, kind)
            case .none: break
            }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: sign, attributes: attributes(style, scale))), place = max(paragraph.margin + paragraph.indent, 0)
            let own = CTLineGetTypographicBounds(line, nil, nil, nil)
            // In front of the words, wherever they begin.
            laid.bullet = (line, paragraph.align == .left || paragraph.align == .justified ? place : (laid.lines.first?.x ?? 0) - own - largest * 0.3)
        }
        return laid
    }

    private static func attributes(_ style: DeckLetters, _ scale: Double) -> [NSAttributedString.Key: Any] {
        var out: [NSAttributedString.Key: Any] = [.font: DeckFonts.font(style, scale), .foregroundColor: NSColor(cgColor: style.color.cgColor) ?? .black]
        if style.isUnderlined { out[.underlineStyle] = 1 }
        if style.isStruck { out[.strikethroughStyle] = 1 }
        if style.hasShadow { out[shadowKey] = true }
        if style.tracking != 0 { out[.kern] = style.tracking * scale }
        if style.baseline != 0 { out[.baselineOffset] = style.baseline * style.size * scale }
        return out
    }
}

/// Fonts by the names in the file, and what stands in for one that is not on
/// this Mac.
nonisolated enum DeckFonts {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var here: [String: Bool] = [:]
    nonisolated(unsafe) private static var fonts: [String: NSFont] = [:]

    /// Those that come with Office and with Windows, by what is closest in
    /// width and drawing on every Mac.
    private static let instead = ["calibri": "Helvetica Neue", "calibri light": "Helvetica Neue Light", "aptos": "Helvetica Neue", "aptos display": "Helvetica Neue", "segoe ui": "Helvetica Neue",
                                  "cambria": "Georgia", "constantia": "Georgia", "candara": "Optima", "corbel": "Avenir Next", "consolas": "Menlo", "garamond": "Baskerville", "book antiqua": "Palatino",
                                  "palatino linotype": "Palatino", "bookman old style": "Georgia", "century gothic": "Futura", "century schoolbook": "Georgia", "century": "Georgia",
                                  "franklin gothic medium": "Helvetica Neue Medium", "franklin gothic book": "Helvetica Neue", "gill sans mt": "Gill Sans", "lucida sans unicode": "Lucida Grande",
                                  "arial unicode ms": "Arial", "monotype corsiva": "Apple Chancery", "tw cen mt": "Futura", "rockwell": "Rockwell"]

    static func isHere(_ name: String) -> Bool {
        if let known = lock.withLock({ here[name] }) { return known }
        let found = NSFont(name: name, size: 12) != nil || NSFontManager.shared.availableMembers(ofFontFamily: name)?.isEmpty == false
        lock.withLock { here[name] = found }
        return found
    }

    /// The one that is drawn for it on this Mac.
    static func name(_ font: String) -> String { isHere(font) ? font : instead[font.lowercased()] ?? "Helvetica Neue" }

    static func font(_ style: DeckLetters, _ scale: Double) -> NSFont {
        let size = max(style.size * scale * (style.baseline == 0 ? 1 : 0.66), 1), key = "\(style.font) \(size) \(style.isBold) \(style.isItalic)"
        if let known = lock.withLock({ fonts[key] }) { return known }
        let name = name(style.font)
        var traits: NSFontDescriptor.SymbolicTraits = []
        if style.isBold { traits.insert(.bold) }
        if style.isItalic { traits.insert(.italic) }
        let plain = NSFont(name: name, size: size) ?? NSFont(descriptor: NSFontDescriptor(fontAttributes: [.family: name]), size: size) ?? .systemFont(ofSize: size)
        let font = traits.isEmpty ? plain : NSFont(descriptor: plain.fontDescriptor.withSymbolicTraits(traits), size: size) ?? plain
        lock.withLock {
            if fonts.count > 300 { fonts = [:] }
            fonts[key] = font
        }
        return font
    }

    // MARK: - Signs before a paragraph

    static func number(_ number: Int, _ style: String) -> String {
        let text = if style.hasPrefix("alphaLc") { letters(number) } else if style.hasPrefix("alphaUc") { letters(number).uppercased() }
        else if style.hasPrefix("romanLc") { roman(number).lowercased() } else if style.hasPrefix("romanUc") { roman(number) } else { "\(number)" }
        return style.hasSuffix("ParenBoth") ? "(\(text))" : style.hasSuffix("ParenR") ? "\(text))" : style.hasSuffix("Plain") ? text : "\(text)."
    }

    private static func letters(_ number: Int) -> String {
        let number = max(number, 1) - 1
        return String(repeating: Character(Unicode.Scalar(UInt8(97 + number % 26))), count: number / 26 + 1)
    }

    private static func roman(_ number: Int) -> String {
        var rest = min(max(number, 1), 3999), out = ""
        for (value, sign) in [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")] {
            while rest >= value { (out, rest) = (out + sign, rest - value) }
        }
        return out
    }
}
