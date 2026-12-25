//
//  CameraLook.swift
//  TopPresenter
//
//  What this app does to a camera's picture: a part of it instead of all, and
//  its colours. A camera without a motor gets places to go to this way, and one
//  without settings the right white.
//

import CoreImage
import Foundation

/// Which part of the picture is seen.
nonisolated struct Framing: Codable, Equatable, Sendable {
    /// 1: all of it.
    var zoom = 1.0
    /// The middle of the part, from 0 to 1: across from the left, down from the
    /// top.
    var x = 0.5, y = 0.5

    static let zooms = 1.0...6.0
    static let whole = Framing()

    /// Never beyond the edge of the picture.
    var kept: Framing {
        let zoom = min(max(zoom, Self.zooms.lowerBound), Self.zooms.upperBound), half = 0.5 / zoom
        return Framing(zoom: zoom, x: min(max(x, half), 1 - half), y: min(max(y, half), 1 - half))
    }

    /// On the way to another. The size changes by the same factor in each
    /// moment: evenly in numbers it would rush at the wide end.
    func toward(_ other: Framing, _ part: Double) -> Framing {
        guard part < 1 else { return other }
        let zoom = zoom * pow(other.zoom / zoom, part)
        // The middle follows the size, so that the way is a straight one.
        let share = abs(other.zoom - self.zoom) < 0.001 ? part : (1 / self.zoom - 1 / zoom) / (1 / self.zoom - 1 / other.zoom)
        return Framing(zoom: zoom, x: x + (other.x - x) * share, y: y + (other.y - y) * share).kept
    }

    func rect(in size: CGSize) -> CGRect {
        let kept = kept, width = size.width / kept.zoom, height = size.height / kept.zoom
        return CGRect(x: kept.x * size.width - width / 2, y: (1 - kept.y) * size.height - height / 2, width: width, height: height)
    }
}

/// Colours, worked out in one step.
nonisolated struct Grade: Codable, Equatable, Sendable {
    /// Stops.
    var exposure = 0.0
    var contrast = 1.0
    var saturation = 1.0
    /// -1 blue, 1 orange.
    var warmth = 0.0
    /// -1 green, 1 magenta.
    var tint = 0.0

    static let exposures = -2.0...2.0, contrasts = 0.5...1.6, saturations = 0.0...2.0, shades = -1.0...1.0
    static let plain = Grade()

    func toward(_ other: Grade, _ part: Double) -> Grade {
        func one(_ from: Double, _ to: Double) -> Double { from + (to - from) * part }
        return Grade(exposure: one(exposure, other.exposure), contrast: one(contrast, other.contrast), saturation: one(saturation, other.saturation), warmth: one(warmth, other.warmth), tint: one(tint, other.tint))
    }

    /// For each new colour the parts of the old red, green and blue, and what is
    /// added.
    var matrix: [[Double]] {
        let light = pow(2, exposure), warm = 0.22 * warmth, pink = 0.06 * tint
        let gains: [Double] = [light * (1 + warm + pink), light * (1 - 2 * pink), light * (1 - warm + pink)]
        // How bright the eye sees each: a picture without colour keeps its light.
        let luma: [Double] = [0.2126, 0.7152, 0.0722], gray = 1 - saturation
        return (0..<3).map { (row: Int) -> [Double] in
            var out: [Double] = []
            for column in 0..<3 {
                let own: Double = row == column ? saturation : 0
                out.append(contrast * gains[column] * (luma[column] * gray + own))
            }
            return out + [0.5 * (1 - contrast)]
        }
    }

    func applied(to image: CIImage) -> CIImage {
        guard self != .plain else { return image }
        let rows = matrix.map { CIVector(x: $0[0], y: $0[1], z: $0[2], w: 0) }, bias = matrix.map { $0[3] }
        return image.applyingFilter("CIColorMatrix", parameters: ["inputRVector": rows[0], "inputGVector": rows[1], "inputBVector": rows[2],
                                                                  "inputBiasVector": CIVector(x: bias[0], y: bias[1], z: bias[2], w: 0)]).cropped(to: image.extent)
    }
}

/// How a camera's picture is changed, also on the way from one place to another.
nonisolated struct CameraLook: Equatable, Sendable {
    var framing = Framing.whole
    var grade = Grade.plain
    /// It hangs from the ceiling.
    var isUpsideDown = false

    private var before: Before?
    private struct Before: Equatable, Sendable { var framing: Framing, grade: Grade, begin: Double, length: Double }

    /// At once, or within `length` seconds from where it is at `time`.
    mutating func go(to framing: Framing, _ grade: Grade, over length: Double, at time: Double) {
        let now = at(time)
        before = length > 0 && (now.framing != framing || now.grade != grade) ? Before(framing: now.framing, grade: now.grade, begin: time, length: length) : nil
        (self.framing, self.grade) = (framing.kept, grade)
    }

    func isMoving(at time: Double) -> Bool { before.map { time < $0.begin + $0.length } ?? false }

    func at(_ time: Double) -> (framing: Framing, grade: Grade) {
        guard let before, time < before.begin + before.length else { return (framing, grade) }
        // Begins and ends softly, as a hand on a tripod does.
        let part = min(max((time - before.begin) / before.length, 0), 1), soft = part * part * part * (part * (part * 6 - 15) + 10)
        return (before.framing.toward(framing, soft), before.grade.toward(grade, soft))
    }

    func isPlain(at time: Double) -> Bool { !isUpsideDown && !isMoving(at: time) && framing.zoom <= 1.0001 && grade == .plain }

    func applied(to image: CIImage, at time: Double) -> CIImage {
        guard !isPlain(at: time) else { return image }
        var image = isUpsideDown ? image.oriented(.down) : image
        let now = at(time)
        if now.framing.zoom > 1.0001 {
            let rect = now.framing.rect(in: image.extent.size).offsetBy(dx: image.extent.minX, dy: image.extent.minY)
            image = image.cropped(to: rect)
        }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        return now.grade.applied(to: image)
    }
}
