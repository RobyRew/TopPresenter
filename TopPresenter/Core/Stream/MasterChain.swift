//
//  MasterChain.swift
//  TopPresenter
//
//  The end of the mix: how loud it is as people hear it (ITU-R BS.1770, what the
//  platforms measure with), an even loudness over the service, and a limiter
//  that sees peaks before they come.
//

import Accelerate
import Foundation

nonisolated struct MasterSetting: Codable, Equatable, Sendable {
    /// Decibels.
    var gain = 0.0
    /// Slowly up and down until it is as loud as `target`.
    var keepsLoudness = true
    /// LUFS. YouTube turns down what is louder than -14.
    var target = -14.0
    /// The highest peak, decibels.
    var ceiling = -1.0

    static let targets = -24.0 ... -12.0, ceilings = -6.0 ... -0.3
    /// All the way down, as low as the fader of an input goes, is off.
    static let least = -40.0
    var factor: Double { gain <= Self.least ? 0 : pow(10, gain / 20) }
}

nonisolated extension MasterSetting {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        gain = (try? c.decode(Double.self, forKey: .gain)) ?? gain
        keepsLoudness = (try? c.decode(Bool.self, forKey: .keepsLoudness)) ?? keepsLoudness
        target = (try? c.decode(Double.self, forKey: .target)) ?? target
        ceiling = (try? c.decode(Double.self, forKey: .ceiling)) ?? ceiling
    }
}

/// LUFS: over the last 0.4 seconds, the last 3, the last 30 and since the
/// beginning, these two without the pauses.
nonisolated struct Loudness: Equatable, Sendable {
    static let silence = -70.0
    var now = Self.silence
    var short = Self.silence
    var lately = Self.silence
    var whole = Self.silence
    /// The highest peak between the samples too, decibels.
    var peak = -70.0

    /// Between two sentences it is quiet, and nothing is wrong. Not by the average
    /// since the beginning: after an hour that was too quiet it went on saying so
    /// for another one.
    enum Verdict { case silent, low, good, high }
    func verdict(_ target: Double) -> Verdict {
        guard short > Self.silence, lately > Self.silence else { return .silent }
        return lately < target - 3 ? .low : lately > target + 3 ? .high : .good
    }
}

nonisolated final class LoudnessMeter {
    private let rate: Double
    private var filters: [(shelf: Biquad, cut: Biquad)]
    /// Tenths of a second.
    private let tenth: Int
    private var sum = 0.0, counted = 0
    private var tenths: [Double] = []
    /// Blocks of 0.4 seconds by their loudness, tenths of a decibel from -70
    /// up: hours of a service in 800 numbers.
    private var counts = [Int](repeating: 0, count: 800), powers = [Double](repeating: 0, count: 800)
    /// The blocks of the last 30 seconds in which something was heard.
    private var last: [Double] = []
    private(set) var value = Loudness()

    init(rate: Double) {
        self.rate = rate
        tenth = Int(rate / 10)
        // The two filters of the recommendation, worked out for any rate and not
        // only for the one its table is made for.
        let shelf = Self.shelf(rate), cut = Self.cut(rate)
        filters = [(Biquad(shelf), Biquad(cut)), (Biquad(shelf), Biquad(cut))]
    }

    private static func shape(_ b0: Double, _ b1: Double, _ b2: Double, _ a0: Double, _ a1: Double, _ a2: Double) -> Biquad.Shape {
        var out = Biquad.Shape()
        (out.b0, out.b1, out.b2, out.a1, out.a2) = (b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0)
        return out
    }

    private static func shelf(_ rate: Double) -> Biquad.Shape {
        let k = tan(Double.pi * 1681.974450955533 / rate), q = 0.7071752369554196, high = pow(10, 3.999843853973347 / 20), band = pow(high, 0.4996667741545416)
        return shape(high + band * k / q + k * k, 2 * (k * k - high), high - band * k / q + k * k, 1 + k / q + k * k, 2 * (k * k - 1), 1 - k / q + k * k)
    }

    private static func cut(_ rate: Double) -> Biquad.Shape {
        let k = tan(Double.pi * 38.13547087602444 / rate), q = 0.5003270373238773, a0 = 1 + k / q + k * k
        var out = shape(a0, -2 * a0, a0, a0, 2 * (k * k - 1), 1 - k / q + k * k)
        (out.b0, out.b1, out.b2) = (1, -2, 1)
        return out
    }

    func reset() {
        (sum, counted, tenths, last, value) = (0, 0, [], [], Loudness())
        counts = [Int](repeating: 0, count: 800)
        powers = [Double](repeating: 0, count: 800)
    }

    func hear(_ left: UnsafePointer<Float>, _ right: UnsafePointer<Float>, _ count: Int, peak: Double) {
        value.peak = max(value.peak, peak)
        for index in 0..<count {
            let one = filters[0].cut.step(filters[0].shelf.step(Double(left[index]))), two = filters[1].cut.step(filters[1].shelf.step(Double(right[index])))
            sum += one * one + two * two
            counted += 1
            if counted == tenth { close() }
        }
    }

    private static func loudness(_ power: Double) -> Double { power > 0 ? max(-0.691 + 10 * log10(power), Loudness.silence) : Loudness.silence }

    private func close() {
        tenths.append(sum / Double(counted))
        (sum, counted) = (0, 0)
        if tenths.count > 30 { tenths.removeFirst() }
        func mean(_ last: Int) -> Double { tenths.suffix(last).reduce(0, +) / Double(min(last, tenths.count)) }
        guard tenths.count >= 4 else { return }
        let power = mean(4)
        value.now = Self.loudness(power)
        value.short = Self.loudness(mean(30))
        guard value.now > Loudness.silence, value.now.isFinite else { return }
        last.append(power)
        if last.count > 300 { last.removeFirst() }
        let least = last.reduce(0, +) / Double(last.count) / 10, loud = last.filter { $0 >= least }
        value.lately = Self.loudness(loud.reduce(0, +) / Double(loud.count))
        let place = min(max(Int((value.now - Loudness.silence) * 10), 0), 799)
        counts[place] += 1
        powers[place] += power
        // Without what is 10 dB quieter than the rest: pauses do not count.
        let gate = Self.loudness(powers.reduce(0, +) / Double(counts.reduce(0, +))) - 10, from = min(max(Int((gate - Loudness.silence) * 10), 0), 799)
        let number = counts[from...].reduce(0, +)
        if number > 0 { value.whole = Self.loudness(powers[from...].reduce(0, +) / Double(number)) }
    }
}

/// The highest value between the samples: a peak that is not in any of them is
/// still heard, as a crackle.
nonisolated struct TruePeak {
    /// Three places between two samples, each found with twelve around it.
    private static let phases: [[Float]] = (1...3).map { step in
        let away = Double(step) / 4
        var taps = (0..<12).map { index -> Double in
            let x = Double(index) - 5 - away, window = 0.5 + 0.5 * cos(Double.pi * x / 6.5)
            return (abs(x) < 1e-9 ? 1 : sin(Double.pi * x) / (Double.pi * x)) * window
        }
        let sum = taps.reduce(0, +)
        taps = taps.map { $0 / sum }
        return taps.map(Float.init)
    }
    /// How many samples it comes later.
    static let late = 6
    private var last = [Float](repeating: 0, count: 11)

    /// Into `out` for each sample the most that is around it, `late` samples
    /// behind.
    mutating func run(_ samples: UnsafePointer<Float>, _ count: Int, _ out: inout [Float]) {
        var line = last
        line.append(contentsOf: UnsafeBufferPointer(start: samples, count: count))
        last = Array(line.suffix(11))
        var between = [Float](repeating: 0, count: count)
        for index in 0..<count { out[index] = max(out[index], abs(line[index + 5])) }
        for taps in Self.phases {
            vDSP_conv(line, 1, taps, 1, &between, 1, vDSP_Length(count), 12)
            for index in 0..<count { out[index] = max(out[index], abs(between[index])) }
        }
    }
}

nonisolated final class MasterChain {
    private let rate: Double
    var setting = MasterSetting()
    let meter: LoudnessMeter
    /// Decibels it is raised or lowered now to be as loud as it should.
    private(set) var ride = 0.0
    private var isRiding = false
    /// The most the limiter held back in the last block, decibels.
    private(set) var reduction = 0.0
    private var gain: Float = 1

    private var peaks: (TruePeak, TruePeak) = (TruePeak(), TruePeak())
    /// Samples it looks ahead.
    private let ahead: Int
    private var waiting: (left: [Float], right: [Float])
    /// The gain each of the last `ahead` samples asks for.
    private var asked: [Float]
    private var smooth: [Float]
    private var release: Float = 1
    private var place = 0
    private var total: Double
    private var heard: LoudnessMeter

    init(rate: Double) {
        self.rate = rate
        meter = LoudnessMeter(rate: rate)
        heard = LoudnessMeter(rate: rate)
        ahead = Int(rate * 0.004)
        // One less than both: the last gain of the window is that of the sample
        // that goes out.
        let line = [Float](repeating: 0, count: ahead + TruePeak.late - 1)
        waiting = (line, line)
        asked = [Float](repeating: 1, count: ahead)
        smooth = asked
        total = Double(ahead)
    }

    /// Seconds what comes out is behind what went in.
    var delay: Double { Double(ahead + TruePeak.late - 1) / rate }

    /// Nobody listened for a while. The four thousandths of a second that wait
    /// here are of then.
    func forget() { for index in waiting.left.indices { (waiting.left[index], waiting.right[index]) = (0, 0) } }

    func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        if setting.keepsLoudness { follow(left, right, count) } else { ride = 0 }
        let target = Float(setting.factor * pow(10, ride / 20)), length = vDSP_Length(count)
        var step = (target - gain) / Float(count), first = gain, second = gain
        vDSP_vrampmul(left, 1, &first, &step, left, 1, length)
        vDSP_vrampmul(right, 1, &second, &step, right, 1, length)
        gain = target
        limit(left, right, count)
        var top: Float = 0, other: Float = 0
        vDSP_maxmgv(left, 1, &top, length)
        vDSP_maxmgv(right, 1, &other, length)
        let peak = max(top, other)
        meter.hear(left, right, count, peak: peak > 0.0003 ? Double(20 * log10(peak)) : -70)
    }

    /// Slowly: what is quiet on purpose stays quieter than what is loud. While
    /// nobody speaks nothing moves, or the hum of the hall would come up. The
    /// fader is not looked at: evened out, it would do nothing.
    private func follow(_ left: UnsafePointer<Float>, _ right: UnsafePointer<Float>, _ count: Int) {
        heard.hear(left, right, count, peak: -70)
        let now = heard.value
        guard now.now > -45, now.short > -45 else { return }
        let wanted = min(max(setting.target - now.short, -12), 12), away = wanted - ride, time = Double(count) / rate
        // Begins at a decibel and ends near nothing: it would never rest.
        if abs(away) > 1 { isRiding = true } else if abs(away) < 0.2 { isRiding = false }
        guard isRiding else { return }
        ride += min(max(away, -2 * time), 0.5 * time)
    }

    private func limit(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ count: Int) {
        var top = [Float](repeating: 0, count: count)
        peaks.0.run(left, count, &top)
        peaks.1.run(right, count, &top)
        // A little less than the ceiling: what is found between the samples is an
        // estimate.
        let ceiling = Float(pow(10, (setting.ceiling - 0.1) / 20)), back = Float(1 - exp(-1 / (0.12 * rate)))
        var least: Float = 1
        for index in 0..<count {
            let want = top[index] > ceiling ? ceiling / top[index] : 1
            asked[place] = want
            // The lowest of all that are ahead, up again slowly.
            var low = want
            if release < want { for one in asked where one < low { low = one } }
            release = low < release ? low : min(release + (1 - release) * back, low)
            if release > 0.9999, low == 1 { release = 1 }
            total += Double(release) - Double(smooth[place])
            smooth[place] = release
            place = (place + 1) % ahead
            // Added up anew now and then: it runs for hours.
            if place == 0 { total = smooth.reduce(0) { $0 + Double($1) } }
            let gain = min(Float(total / Double(ahead)), 1)
            least = min(least, gain)
            waiting.left.append(left[index])
            waiting.right.append(right[index])
            left[index] = gain
        }
        // The samples that waited, with their gains.
        let gains = Array(UnsafeBufferPointer(start: left, count: count))
        vDSP_vmul(waiting.left, 1, gains, 1, left, 1, vDSP_Length(count))
        vDSP_vmul(waiting.right, 1, gains, 1, right, 1, vDSP_Length(count))
        waiting.left.removeFirst(count)
        waiting.right.removeFirst(count)
        reduction = least < 1 ? Double(-20 * log10(max(least, 0.001))) : 0
    }
}
