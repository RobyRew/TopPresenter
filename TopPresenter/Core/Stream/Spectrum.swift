//
//  Spectrum.swift
//  TopPresenter
//
//  Which tones a sound is made of, for the picture behind the equalizer: a
//  whistle is a peak that stays.
//

import Accelerate
import Foundation

nonisolated final class Spectrum {
    static let size = 2048
    private let transform = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self)
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: Spectrum.size, isHalfWindow: false)
    private var held: [Float]

    /// The bands are equally wide to the ear.
    let edges: [Double]

    init(bands: Int = 72, from low: Double = 20, to high: Double = 20_000) {
        edges = (0...bands).map { low * pow(high / low, Double($0) / Double(bands)) }
        held = [Float](repeating: -90, count: bands)
    }

    /// Decibels in each band. Up at once and down slowly, as the eye can follow.
    func take(_ samples: [Float], rate: Double) -> [Float] {
        guard samples.count == Self.size, let transform else { return held }
        let half = Self.size / 2, shaped = vDSP.multiply(samples, window)
        var real = [Float](repeating: 0, count: half), imaginary = real, powers = real
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                shaped.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
                transform.forward(input: split, output: &split)
                // The first one holds two numbers that belong to the ends.
                split.imagp[0] = 0
                vDSP.squareMagnitudes(split, result: &powers)
            }
        }
        // A full sine through this window gives size/2 in the packed form.
        let full = pow(Float(half), 2), width = rate / Double(Self.size)
        for band in held.indices {
            // In the low bands there is less than one line: the nearest.
            let first = max(Int((edges[band] / width).rounded()), 1), last = min(max(Int((edges[band + 1] / width).rounded()) - 1, first), half - 1)
            guard first < half else { held[band] = max(held[band] - 1.5, -90); continue }
            let now = 10 * log10(max((powers[first...last].max() ?? 0) / full, 1e-9))
            held[band] = max(now, held[band] - 1.5, -90)
        }
        return held
    }
}
