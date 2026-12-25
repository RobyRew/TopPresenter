//
//  ChannelStrip.swift
//  TopPresenter
//
//  What a mixing desk does to one input, in its order: gain, low cut, gate,
//  equalizer, the softening of sharp s sounds, compressor. Plain arithmetic on
//  samples, so that each part can be measured.
//

import Accelerate
import Foundation

nonisolated struct StripSetting: Codable, Equatable, Sendable {
    struct LowCut: Codable, Equatable, Sendable {
        var isOn = false
        var frequency = 90.0
    }
    struct Gate: Codable, Equatable, Sendable {
        var isOn = false
        var threshold = -48.0
        /// Decibels it is turned down by while nobody speaks. Not to silence: a
        /// room that vanishes between two sentences is heard.
        var range = 14.0
        var release = 0.25
    }
    struct Band: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case lowShelf, bell, highShelf }
        var kind = Kind.bell
        var frequency = 1000.0
        var gain = 0.0
        /// The higher, the narrower.
        var width = 1.0
    }
    struct Softener: Codable, Equatable, Sendable {
        var isOn = false
        var frequency = 6500.0
        var threshold = -30.0
    }
    struct Compressor: Codable, Equatable, Sendable {
        var isOn = false
        var threshold = -20.0
        var ratio = 3.0
        /// Seconds.
        var attack = 0.010
        var release = 0.160
        /// Decibels, given back afterwards.
        var makeUp = 0.0
    }

    var trim = 0.0
    var lowCut = LowCut()
    var gate = Gate()
    var hasEqualizer = true
    var bands = Self.flat
    var softener = Softener()
    var compressor = Compressor()

    static let flat = [Band(kind: .lowShelf, frequency: 120, width: 0.7), Band(frequency: 350), Band(frequency: 3000), Band(kind: .highShelf, frequency: 10_000, width: 0.7)]
    static let trims = -20.0...40.0, gains = -15.0...15.0, frequencies = 20.0...18_000.0, widths = 0.3...8.0
    static let lowCuts = 30.0...300.0, gates = -70.0 ... -20.0, ranges = 3.0...40.0, thresholds = -50.0...0.0, ratios = 1.0...12.0, makeUps = 0.0...18.0

    /// Nothing is changed.
    var isPlain: Bool { trim == 0 && !lowCut.isOn && !gate.isOn && !softener.isOn && !compressor.isOn && (!hasEqualizer || bands.allSatisfy { $0.gain == 0 }) }
}

nonisolated extension StripSetting {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ other: T) -> T { (try? c.decode(T.self, forKey: key)) ?? other }
        self.init()
        trim = read(.trim, 0)
        lowCut = read(.lowCut, lowCut)
        gate = read(.gate, gate)
        hasEqualizer = read(.hasEqualizer, true)
        let known = read(.bands, bands)
        bands = known.count == Self.flat.count ? known : bands
        softener = read(.softener, softener)
        compressor = read(.compressor, compressor)
    }
}

// MARK: - Filters

/// One filter of the second order: every equalizer is made of these.
nonisolated struct Biquad {
    /// Robert Bristow-Johnson's formulas, each divided by its first divisor.
    struct Shape: Equatable, Sendable {
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0

        private init(_ b0: Double, _ b1: Double, _ b2: Double, _ a0: Double, _ a1: Double, _ a2: Double) {
            (self.b0, self.b1, self.b2, self.a1, self.a2) = (b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
        }
        init() {}

        private static func turn(_ frequency: Double, _ width: Double, _ rate: Double) -> (cosine: Double, alpha: Double) {
            let turn = 2 * Double.pi * min(max(frequency, 5), rate * 0.45) / rate
            return (cos(turn), sin(turn) / (2 * max(width, 0.05)))
        }

        static func lowCut(_ frequency: Double, width: Double = 0.7071, rate: Double) -> Shape {
            let (c, a) = turn(frequency, width, rate)
            return Shape((1 + c) / 2, -(1 + c), (1 + c) / 2, 1 + a, -2 * c, 1 - a)
        }

        static func highCut(_ frequency: Double, width: Double = 0.7071, rate: Double) -> Shape {
            let (c, a) = turn(frequency, width, rate)
            return Shape((1 - c) / 2, 1 - c, (1 - c) / 2, 1 + a, -2 * c, 1 - a)
        }

        static func bell(_ frequency: Double, _ gain: Double, width: Double, rate: Double) -> Shape {
            guard gain != 0 else { return Shape() }
            let (c, a) = turn(frequency, width, rate), g = pow(10, gain / 40)
            return Shape(1 + a * g, -2 * c, 1 - a * g, 1 + a / g, -2 * c, 1 - a / g)
        }

        /// `isHigh`: everything above the frequency, otherwise all below.
        static func shelf(_ frequency: Double, _ gain: Double, width: Double, isHigh: Bool, rate: Double) -> Shape {
            guard gain != 0 else { return Shape() }
            let (cosine, a) = turn(frequency, width, rate), g = pow(10, gain / 40), s = 2 * g.squareRoot() * a, c = isHigh ? -cosine : cosine, sign = isHigh ? -1.0 : 1.0
            return Shape(g * ((g + 1) - (g - 1) * c + s), sign * 2 * g * ((g - 1) - (g + 1) * c), g * ((g + 1) - (g - 1) * c - s),
                         (g + 1) + (g - 1) * c + s, sign * -2 * ((g - 1) + (g + 1) * c), (g + 1) + (g - 1) * c - s)
        }

        static func of(_ band: StripSetting.Band, rate: Double) -> Shape {
            switch band.kind {
            case .bell: bell(band.frequency, band.gain, width: band.width, rate: rate)
            case .lowShelf: shelf(band.frequency, band.gain, width: band.width, isHigh: false, rate: rate)
            case .highShelf: shelf(band.frequency, band.gain, width: band.width, isHigh: true, rate: rate)
            }
        }

        /// What it does to a tone, for the curve that is drawn.
        func decibels(at frequency: Double, rate: Double) -> Double {
            let turn = 2 * Double.pi * frequency / rate, c1 = cos(turn), s1 = sin(turn), c2 = cos(2 * turn), s2 = sin(2 * turn)
            let above = pow(b0 + b1 * c1 + b2 * c2, 2) + pow(b1 * s1 + b2 * s2, 2), below = pow(1 + a1 * c1 + a2 * c2, 2) + pow(a1 * s1 + a2 * s2, 2)
            return 10 * log10(max(above, 1e-12) / max(below, 1e-12))
        }
    }

    var shape = Shape()
    private var one = 0.0, two = 0.0

    init(_ shape: Shape = Shape()) { self.shape = shape }

    mutating func step(_ x: Double) -> Double {
        let y = shape.b0 * x + one
        one = shape.b1 * x - shape.a1 * y + two
        two = shape.b2 * x - shape.a2 * y
        return y
    }

    mutating func run(_ samples: UnsafeMutablePointer<Float>, _ count: Int) {
        guard shape != Shape() || one != 0 || two != 0 else { return }
        for index in 0..<count { samples[index] = Float(step(Double(samples[index]))) }
        // Numbers next to nothing take the processor a hundred times as long.
        if abs(one) < 1e-15 { one = 0 }
        if abs(two) < 1e-15 { two = 0 }
    }
}

// MARK: - The strip

nonisolated final class ChannelStrip {
    private let rate: Double
    private(set) var setting = StripSetting()
    private var trim: Float = 1

    private typealias Pair = (left: Biquad, right: Biquad)
    private var cuts: [Pair] = [(Biquad(), Biquad()), (Biquad(), Biquad())]
    private var bands: [Pair]
    /// Both sides of the frequency, each through two filters: added together
    /// again they are as loud as before at every pitch.
    private var lows: [Pair] = [(Biquad(), Biquad()), (Biquad(), Biquad())], highs: [Pair] = [(Biquad(), Biquad()), (Biquad(), Biquad())]

    private var gateLevel = 0.0, gateGain = 1.0, gateHold = 0
    private var sharpLevel = 0.0
    /// Decibels the compressor holds back now.
    private var held = 0.0
    /// Decibels it raises all by now.
    private var raised = 0.0
    /// The filters as they were before the last change: the next block goes from
    /// them to the new ones. From one to the other in one step is heard as a
    /// click.
    private var before: (cuts: [Pair], bands: [Pair])?
    private var hasRun = false
    /// The softener: 0 or 1, and on the way between them for one block.
    private var softness: Float = 0
    /// The most of the last block, for the meter.
    private(set) var reduction = 0.0
    private(set) var isGated = false

    init(rate: Double) {
        self.rate = rate
        bands = StripSetting.flat.map { _ in (Biquad(), Biquad()) }
    }

    func set(_ new: StripSetting) {
        guard new != setting else { return }
        setting = new
        if !hasRun { softness = new.softener.isOn ? 1 : 0 } else if before == nil { before = (cuts, bands) }
        // Fourth order, 24 decibels an octave: two that are as flat together as
        // they can be.
        for (index, width) in [0.5412, 1.3066].enumerated() {
            let shape = new.lowCut.isOn ? Biquad.Shape.lowCut(new.lowCut.frequency, width: width, rate: rate) : .init()
            (cuts[index].left.shape, cuts[index].right.shape) = (shape, shape)
        }
        for index in bands.indices {
            let shape = new.hasEqualizer ? Biquad.Shape.of(new.bands[index], rate: rate) : .init()
            (bands[index].left.shape, bands[index].right.shape) = (shape, shape)
        }
        let low = Biquad.Shape.highCut(new.softener.frequency, rate: rate), high = Biquad.Shape.lowCut(new.softener.frequency, rate: rate)
        for index in 0..<2 {
            (lows[index].left.shape, lows[index].right.shape) = (low, low)
            (highs[index].left.shape, highs[index].right.shape) = (high, high)
        }
    }

    func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        let target = Float(pow(10, setting.trim / 20)), length = vDSP_Length(count)
        if target != 1 || trim != 1 {
            var step = (target - trim) / Float(count), first = trim, second = trim
            vDSP_vrampmul(left, 1, &first, &step, left, 1, length)
            vDSP_vrampmul(right, 1, &second, &step, right, 1, length)
            trim = target
        }
        let old = before
        (before, hasRun) = (nil, true)
        Self.pass(&cuts, after: old?.cuts, left, right, count)
        if setting.gate.isOn || gateGain < 0.999 { gate(left, right, count) } else { isGated = false }
        Self.pass(&bands, after: old?.bands, left, right, count)
        let goal: Float = setting.softener.isOn ? 1 : 0
        if goal != softness {
            // Its filters still have the sound of the time it was on last.
            if goal == 1 { for index in 0 ..< 2 { (lows[index], highs[index]) = (Self.empty(lows[index]), Self.empty(highs[index])) } }
            let was = (left: Array(UnsafeBufferPointer(start: left, count: count)), right: Array(UnsafeBufferPointer(start: right, count: count)))
            soften(left, right, count)
            if goal == 1 { Self.fade(from: was, left, right, count) } else { Self.fade(to: was, left, right, count) }
            softness = goal
        } else if goal == 1 { soften(left, right, count) }
        if setting.compressor.isOn || held > 0.01 || raised > 0.01 { compress(left, right, count) } else { reduction = 0 }
    }

    private static func pass(_ pairs: inout [Pair], after old: [Pair]?, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        var was: (left: [Float], right: [Float])?
        if var old {
            var one = Array(UnsafeBufferPointer(start: left, count: count)), two = Array(UnsafeBufferPointer(start: right, count: count))
            for index in old.indices {
                one.withUnsafeMutableBufferPointer { old[index].left.run($0.baseAddress!, count) }
                two.withUnsafeMutableBufferPointer { old[index].right.run($0.baseAddress!, count) }
            }
            was = (one, two)
        }
        for index in pairs.indices {
            pairs[index].left.run(left, count)
            pairs[index].right.run(right, count)
        }
        if let was { fade(from: was, left, right, count) }
    }

    private static func empty(_ pair: Pair) -> Pair { (Biquad(pair.left.shape), Biquad(pair.right.shape)) }
    private static func fade(from was: (left: [Float], right: [Float]), _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        for index in 0 ..< count {
            let part = Float(index + 1) / Float(count)
            left[index] = was.left[index] + (left[index] - was.left[index]) * part
            right[index] = was.right[index] + (right[index] - was.right[index]) * part
        }
    }
    private static func fade(to new: (left: [Float], right: [Float]), _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        for index in 0 ..< count {
            let part = Float(index + 1) / Float(count)
            left[index] += (new.left[index] - left[index]) * part
            right[index] += (new.right[index] - right[index]) * part
        }
    }

    /// How much of the way is made in one sample when it takes `seconds`.
    private func pace(_ seconds: Double) -> Double { 1 - exp(-1 / (max(seconds, 0.0001) * rate)) }

    private func gate(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        let gate = setting.gate, open = pow(10, gate.threshold / 20)
        // Opens at the threshold and closes 4 dB below it: at one and the same
        // level it would flutter.
        let shut = open * 0.63, floor = gate.isOn ? pow(10, -gate.range / 20) : 1, fall = pace(0.02), up = pace(0.002), down = pace(gate.release), hold = Int(rate * 0.12)
        for index in 0..<count {
            let now = Double(max(abs(left[index]), abs(right[index])))
            gateLevel = now > gateLevel ? now : gateLevel + (now - gateLevel) * fall
            if gateLevel > open { gateHold = hold } else if gateLevel > shut, gateHold > 0 { gateHold = hold } else if gateHold > 0 { gateHold -= 1 }
            let target = gateHold > 0 || !gate.isOn ? 1 : floor
            gateGain += (target - gateGain) * (target > gateGain ? up : down)
            left[index] *= Float(gateGain)
            right[index] *= Float(gateGain)
        }
        isGated = gate.isOn && gateHold == 0
    }

    /// Only what is above the frequency is turned down, and only while it is too
    /// loud.
    private func soften(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        let threshold = pow(10, setting.softener.threshold / 20), up = pace(0.001), down = pace(0.05)
        for index in 0..<count {
            let one = Double(left[index]), two = Double(right[index])
            let low = (lows[1].left.step(lows[0].left.step(one)), lows[1].right.step(lows[0].right.step(two)))
            let high = (highs[1].left.step(highs[0].left.step(one)), highs[1].right.step(highs[0].right.step(two))), now = max(abs(high.0), abs(high.1))
            sharpLevel += (now - sharpLevel) * (now > sharpLevel ? up : down)
            // Three to one, and no more than 12 dB.
            let gain = sharpLevel > threshold ? max(pow(threshold / sharpLevel, 2.0 / 3), 0.25) : 1
            left[index] = Float(low.0 + high.0 * gain)
            right[index] = Float(low.1 + high.1 * gain)
        }
    }

    /// Both sides are held back alike, or the middle would wander. Switched off
    /// it lets go soon, whatever its release is.
    private func compress(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        let set = setting.compressor, up = pace(set.attack), down = pace(set.isOn ? set.release : 0.02), slope = set.isOn ? 1 - 1 / max(set.ratio, 1) : 0
        // In one step it is heard as a click.
        let back = set.isOn ? set.makeUp : 0, glide = pace(0.02)
        var most = 0.0
        for index in 0..<count {
            let now = Double(max(abs(left[index]), abs(right[index]))), over = (now > 1e-6 ? 20 * log10(now) : -120) - set.threshold
            // The bend is 6 dB wide.
            let wanted = over <= -3 ? 0 : over >= 3 ? over * slope : (over + 3) * (over + 3) / 12 * slope
            held += (wanted - held) * (wanted > held ? up : down)
            most = max(most, held)
            raised += (back - raised) * glide
            let gain = Float(pow(10, (raised - held) / 20))
            left[index] *= gain
            right[index] *= gain
        }
        reduction = most
        if held < 0.0001 { held = 0 }
        if back == 0, raised < 0.0001 { raised = 0 }
    }
}

// MARK: - Ready-made

/// Where to begin. Each is a setting like any other, to be changed further.
nonisolated enum StripStart: String, CaseIterable, Codable, Sendable {
    case plain, speech, singing, choir, instrument, desk

    var setting: StripSetting {
        var out = StripSetting()
        func bands(_ low: (Double, Double), _ one: (Double, Double, Double), _ two: (Double, Double, Double), _ high: (Double, Double)) -> [StripSetting.Band] {
            [.init(kind: .lowShelf, frequency: low.0, gain: low.1, width: 0.7), .init(frequency: one.0, gain: one.1, width: one.2),
             .init(frequency: two.0, gain: two.1, width: two.2), .init(kind: .highShelf, frequency: high.0, gain: high.1, width: 0.7)]
        }
        switch self {
        case .plain: break
        case .speech:
            out.lowCut = .init(isOn: true, frequency: 100)
            out.gate = .init(isOn: true, threshold: -50, range: 12, release: 0.3)
            // Less of what booms in a hall, more of what makes words clear.
            out.bands = bands((180, -1.5), (320, -3, 1), (3500, 3, 0.9), (10_000, 1))
            out.softener = .init(isOn: true, frequency: 6500, threshold: -30)
            out.compressor = .init(isOn: true, threshold: -24, ratio: 3, attack: 0.008, release: 0.14, makeUp: 6)
        case .singing:
            out.lowCut = .init(isOn: true, frequency: 110)
            out.bands = bands((200, -1), (280, -2, 1.1), (4500, 2, 0.8), (12_000, 2))
            out.softener = .init(isOn: true, frequency: 7000, threshold: -28)
            out.compressor = .init(isOn: true, threshold: -22, ratio: 4, attack: 0.012, release: 0.18, makeUp: 6)
        case .choir:
            out.lowCut = .init(isOn: true, frequency: 120)
            out.bands = bands((200, -1), (450, -2, 0.9), (2500, 1, 0.8), (9000, 2))
            out.compressor = .init(isOn: true, threshold: -26, ratio: 2, attack: 0.03, release: 0.3, makeUp: 4)
        case .instrument:
            out.lowCut = .init(isOn: true, frequency: 40)
            out.bands = bands((100, 0), (300, -1.5, 0.9), (3000, 1, 0.8), (10_000, 1))
            out.compressor = .init(isOn: true, threshold: -18, ratio: 2.5, attack: 0.02, release: 0.2, makeUp: 3)
        case .desk:
            // It was mixed already: only held together.
            out.compressor = .init(isOn: true, threshold: -16, ratio: 1.6, attack: 0.03, release: 0.3, makeUp: 2)
        }
        return out
    }
}
