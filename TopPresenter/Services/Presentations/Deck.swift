//
//  Deck.swift
//  TopPresenter
//
//  A presentation as it is drawn: what the readers of .pptx and .ppt make, and
//  `DeckPainter` paints. Everything a file inherits (master, layout, theme) is
//  already resolved in it. Lengths are points, from the top left.
//

@preconcurrency import CoreGraphics
import Foundation

nonisolated struct Deck: Sendable {
    var size = CGSize(width: 960, height: 540)
    /// Without those that are hidden in the show.
    var slides: [DeckSlide] = []
    /// What the document calls itself.
    var title = ""

    /// PowerPoint's own limits are 1 and 56 inches. A file can say anything.
    static func size(_ width: Double, _ height: Double) -> CGSize { CGSize(width: min(max(width, 24), 8_064), height: min(max(height, 24), 8_064)) }

    /// The letters it is written with.
    var fonts: Set<String> { Set(slides.lazy.flatMap(\.shapes).compactMap(\.text).flatMap(\.paragraphs).flatMap(\.runs).map(\.style.font)) }
}

nonisolated struct DeckSlide: Sendable {
    var background = DeckFill.color(DeckColor.white)
    /// From the back to the front.
    var shapes: [DeckShape] = []
    var notes = ""
    /// What a click brings or takes away, one after the other.
    var builds: [[DeckBuild]] = []
    var leftOut: Set<DeckGap> = []
}

/// What a file can hold and is not drawn: the operator is told.
nonisolated enum DeckGap: Int, Sendable, CaseIterable { case charts, films, sounds, drawings }

/// A shape, or some paragraphs of it, that comes or goes.
nonisolated struct DeckBuild: Sendable, Equatable {
    var shape: Int
    var paragraphs: ClosedRange<Int>?
    var isEntrance = true
}

nonisolated struct DeckColor: Sendable, Equatable {
    var red = 0.0, green = 0.0, blue = 0.0, alpha = 1.0

    static let black = DeckColor(), white = DeckColor(red: 1, green: 1, blue: 1)

    init(red: Double = 0, green: Double = 0, blue: Double = 0, alpha: Double = 1) { (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha) }

    init?(hex: String) {
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        self.init(red: Double(value >> 16) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    /// Hue, saturation and lightness, each 0 to 1.
    var hsl: (h: Double, s: Double, l: Double) {
        get {
            let high = max(red, green, blue), low = min(red, green, blue), l = (high + low) / 2, d = high - low
            guard d > 0 else { return (0, 0, l) }
            let s = l > 0.5 ? d / (2 - high - low) : d / (high + low)
            let h = high == red ? (green - blue) / d + (green < blue ? 6 : 0) : high == green ? (blue - red) / d + 2 : (red - green) / d + 4
            return (h / 6, s, l)
        }
        set {
            let (h, s, l) = (newValue.h, min(max(newValue.s, 0), 1), min(max(newValue.l, 0), 1))
            guard s > 0 else { return (red, green, blue) = (l, l, l) }
            let q = l < 0.5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
            func part(_ t: Double) -> Double {
                let t = t - t.rounded(.down)
                return t < 1 / 6 ? p + (q - p) * 6 * t : t < 1 / 2 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p
            }
            (red, green, blue) = (part(h + 1 / 3), part(h), part(h - 1 / 3))
        }
    }

    /// `part` of this one, the rest of the other.
    func mixed(_ part: Double, with other: DeckColor) -> DeckColor {
        DeckColor(red: red * part + other.red * (1 - part), green: green * part + other.green * (1 - part), blue: blue * part + other.blue * (1 - part), alpha: alpha)
    }

    /// The same as light mixes, and not as the numbers do: so PowerPoint makes the
    /// tints and shades of a theme. By the numbers the rows of a table came out
    /// too dark, and the edges of shapes nearly black.
    func mixedAsLight(_ part: Double, with other: DeckColor) -> DeckColor {
        func mix(_ one: Double, _ other: Double) -> Double { Self.shown(Self.light(one) * part + Self.light(other) * (1 - part)) }
        return DeckColor(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue), alpha: alpha)
    }

    static func light(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
    static func shown(_ light: Double) -> Double { light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055 }

    /// Each part from 0 to 1. Zero comes first: like this one that is no number
    /// becomes zero.
    var limited: DeckColor {
        func part(_ value: Double) -> Double { min(max(0, value), 1) }
        return DeckColor(red: part(red), green: part(green), blue: part(blue), alpha: part(alpha))
    }
}

/// A picture as it is in the file, taken out when it is drawn: a hundred photos
/// are not held in memory for one slide.
nonisolated final class DeckBytes: @unchecked Sendable, Equatable {
    private let read: @Sendable () -> Data?
    private let lock = NSLock()
    private var first: [UInt8]?

    init(_ read: @escaping @Sendable () -> Data?) { self.read = read }

    var data: Data { read() ?? Data() }
    /// The bytes that say what kind of picture it is.
    var start: [UInt8] {
        if let known = lock.withLock({ first }) { return known }
        let start = [UInt8](data.prefix(4))
        lock.withLock { first = start }
        return start
    }
    var isPhoto: Bool { start.starts(with: [0xFF, 0xD8]) }

    static func == (a: DeckBytes, b: DeckBytes) -> Bool { a === b || a.data == b.data }
}

nonisolated struct DeckPicture: Sendable, Equatable {
    /// What the file does to its colours, one after the other.
    enum Change: Sendable, Equatable {
        case gray
        /// From the darkest dot to the lightest.
        case between(DeckColor, DeckColor)
        /// Dots of this colour are not drawn.
        case without(DeckColor)
        case light(brighter: Double, contrast: Double)
        /// Black below this brightness, white from it on.
        case split(Double)
    }

    var bytes: DeckBytes
    var changes: [Change] = []
    /// What is cut off at each side, as parts of the picture.
    var crop = (left: 0.0, top: 0.0, right: 0.0, bottom: 0.0)
    var isTiled = false
    var opacity = 1.0

    init(_ bytes: DeckBytes) { self.bytes = bytes }
    init(data: Data) { bytes = DeckBytes { data } }

    static func == (a: Self, b: Self) -> Bool { a.bytes == b.bytes && a.changes == b.changes && a.crop == b.crop && a.isTiled == b.isTiled && a.opacity == b.opacity }
}

nonisolated enum DeckFill: Sendable, Equatable {
    case none
    case color(DeckColor)
    /// Degrees clockwise from left to right; nil: from the middle outwards.
    case gradient([Stop], angle: Double?)
    case picture(DeckPicture)

    struct Stop: Sendable, Equatable { var color: DeckColor, at: Double }
}

nonisolated struct DeckLine: Sendable, Equatable {
    var color = DeckColor.black
    var width = 0.75
    var dash = Dash.solid
    var startsWithArrow = false, endsWithArrow = false
    enum Dash: Sendable { case solid, dots, dashes, longDashes, dashDot }
}

nonisolated struct DeckShadow: Sendable, Equatable {
    var color = DeckColor(alpha: 0.5)
    var blur = 0.0
    var offset = CGSize.zero
}

nonisolated struct DeckShape: Sendable {
    /// What the program calls it. `margin`: the date, a number, the foot.
    enum Role: Sendable { case title, words, other, margin }

    var id = 0
    var role = Role.other
    /// Of the slide itself, and not of what it is made after.
    var isOwn = true
    var frame = CGRect.zero
    /// Degrees, clockwise.
    var rotation = 0.0
    var flipsHorizontally = false, flipsVertically = false
    var outline = Outline.preset("rect", [:])
    var fill = DeckFill.none
    var line: DeckLine?
    var shadow: DeckShadow?
    var picture: DeckPicture?
    /// It has one of a kind that cannot be read.
    var lacksPicture = false
    var text: DeckText?

    enum Outline: Sendable {
        /// By its name in the files, with its handles.
        case preset(String, [String: Double])
        /// In a square of one by one.
        case path(CGPath)
    }
}

nonisolated struct DeckText: Sendable {
    /// As they are read. Paragraphs that count themselves have their number.
    var lines: [String] {
        let all = paragraphs.map { $0.runs.map(\.words).joined().unicodeScalars.split(omittingEmptySubsequences: false) { [0x0A, 0x0B, 0x0D, 0x2028, 0x2029].contains($0.value) }.map { String(String.UnicodeScalarView($0)) } }
        var next: Int?
        let numbers = paragraphs.indices.map { i -> Int? in
            guard case .number(_, let start) = paragraphs[i].bullet, all[i].contains(where: { $0.contains(where: \.isLetter) }) else { return nil }
            next = next.map { $0 + 1 } ?? start
            return next
        }
        // Every line with a number is a list and not verses.
        let isList = numbers.compactMap(\.self).count > 1 && all.allSatisfy { $0.count < 2 }
        return zip(all, numbers).flatMap { lines, number in number.map { isList ? lines : ["\($0). " + lines[0]] + lines.dropFirst() } ?? lines }
    }

    enum Anchor: Sendable { case top, middle, bottom }
    enum Turn: Sendable { case none, clockwise, counterclockwise }
    var paragraphs: [DeckParagraph] = []
    var insets = (left: 7.2, top: 3.6, right: 7.2, bottom: 3.6)
    var anchor = Anchor.top
    var wraps = true
    var turn = Turn.none
    /// Letters smaller than they say, so that the text fits.
    var scale = 1.0
    var lineReduction = 0.0
    /// It may be made smaller until it fits.
    var shrinks = false
    /// WordArt: the letters reach from edge to edge of the box.
    var fillsBox = false
    /// The box is not turned with its shape.
    var rotation = 0.0
}

nonisolated struct DeckParagraph: Sendable {
    enum Align: Sendable { case left, center, right, justified }
    enum Space: Sendable, Equatable { case lines(Double), points(Double) }
    enum Bullet: Sendable, Equatable {
        case none, sign(String), number(style: String, start: Int)

        /// Written in the part of Unicode that is left to the fonts of signs.
        var isSignOfAFont: Bool { if case .sign(let text) = self { text.unicodeScalars.first.map(DeckFonts.isSign) == true } else { false } }
    }

    var runs: [DeckRun] = []
    var level = 0
    var align = Align.left
    /// Of the lines, and of the first line from there.
    var margin = 0.0, indent = 0.0
    var lineSpacing = Space.lines(1), before = Space.points(0), after = Space.points(0)
    var bullet = Bullet.none
    var bulletColor: DeckColor?
    var bulletFont: String?
    var bulletSize = 1.0
    var isRightToLeft = false
    /// Of an empty paragraph: it is as high as its letters would be.
    var endSize = 18.0
}

nonisolated struct DeckRun: Sendable {
    var text = ""
    var style = DeckLetters()
}

nonisolated struct DeckLetters: Sendable, Equatable {
    var font = "Arial"
    var size = 18.0
    var isBold = false, isItalic = false, isUnderlined = false, isStruck = false
    var color = DeckColor.black
    var hasShadow = false
    /// Up or down, as a part of the size.
    var baseline = 0.0
    var tracking = 0.0
    var isUppercase = false
}
