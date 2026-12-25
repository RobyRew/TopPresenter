//
//  MetafilePicture.swift
//  TopPresenter
//
//  Drawings of Windows (.emf, .wmf) are lists of drawing commands, which nothing
//  on a Mac carries out. Most of those in presentations have one: draw this
//  bitmap. They come of a screenshot that was pasted. That bitmap is taken out.
//

import Foundation

nonisolated enum MetafilePicture {
    /// As a .bmp, .jpg or .png. nil: something else is drawn as well.
    static func bitmap(in file: Data) -> Data? {
        file.withUnsafeBytes { bytes in
            let reader = Bytes(all: bytes)
            return reader.u32(40) == 0x464D_4520 && reader.u32(0) == 1 ? enhanced(reader) : windows(reader)
        }
    }

    // MARK: - .emf

    /// They choose pens, places and how it is drawn, and draw nothing.
    private static let quiet: Set<Int> = Set([1, 14, 57, 58, 59, 60, 61, 67, 68, 70, 75, 82, 98, 115]).union(9 ... 13).union(16 ... 40).union(48 ... 52).union(93 ... 95).union(99 ... 101).union(121 ... 122)

    private static func enhanced(_ file: Bytes) -> Data? {
        var at = 0, found: Data?
        while let kind = file.u32(at), let size = file.u32(at + 4), size >= 8, at + size <= file.count {
            // Where the head of the bitmap and its dots are, and which part of
            // it is drawn.
            let places: (head: Int, across: Int?, down: Int?)? = switch kind {
            case 81: (48, file.i32(at + 40), file.i32(at + 44))
            case 80: (48, file.i32(at + 40), file.i32(at + 44))
            case 76: (84, nil, nil)
            case 77: (84, file.i32(at + 100), file.i32(at + 104))
            default: nil
            }
            if let places {
                guard let head = file.u32(at + places.head), let headSize = file.u32(at + places.head + 4), let dots = file.u32(at + places.head + 8), let dotsSize = file.u32(at + places.head + 12) else { return nil }
                // Its colours are numbers of the palette, which is not read.
                if file.u32(at + (places.head == 48 ? 64 : 80)) == 1 { return nil }
                // Without a bitmap it fills the ground.
                if headSize > 0, dotsSize > 0 {
                    guard found == nil, head + headSize <= size, dots + dotsSize <= size,
                          let bitmap = bitmap(file, head: at + head ..< at + head + headSize, dots: at + dots ..< at + dots + dotsSize, places.across, places.down) else { return nil }
                    found = bitmap
                }
            } else if !quiet.contains(kind) { return nil }
            if kind == 14 { break }
            at += size
        }
        return found
    }

    // MARK: - .wmf

    private static let quietInWindows: Set<Int> = [0x0000, 0x001E, 0x0035, 0x0037, 0x00F7, 0x0102, 0x0103, 0x0104, 0x0105, 0x0106, 0x0107, 0x0108, 0x0127, 0x012C, 0x012D, 0x012E, 0x0139, 0x0142, 0x0149, 0x01F0, 0x0201,
                                                   0x0209, 0x020A, 0x020B, 0x020C, 0x020D, 0x020E, 0x020F, 0x0211, 0x0214, 0x0220, 0x0231, 0x0234, 0x02FA, 0x02FB, 0x02FC, 0x0410, 0x0412, 0x0415, 0x0416, 0x0436, 0x0626, 0x06FF]

    private static func windows(_ file: Bytes) -> Data? {
        // Some have a head of their own with the size on paper.
        let start = file.u32(0) == 0x9AC6_CDD7 ? 22 : 0
        guard let kind = file.u16(start), kind == 1 || kind == 2, file.u16(start + 2) == 9 else { return nil }
        var at = start + 18, found: Data?
        while let words = file.u32(at), let command = file.u16(at + 4), words >= 3, at + words * 2 <= file.count {
            let places: (head: Int, down: Int)? = switch command {
            case 0x0F43: (28, 12)
            case 0x0B41: (26, 10)
            case 0x0940: (22, 14)
            default: nil
            }
            if let places {
                let head = at + places.head, end = at + words * 2
                if let size = file.u32(head), size >= 40, head + size < end, let bits = file.u16(head + 14), let packing = file.u32(head + 16), let used = file.u32(head + 32), used <= 256 {
                    let colors = bits <= 8 ? (used == 0 ? 1 << bits : used) * 4 : used * 4, table = head + size + colors + (packing == 3 && size == 40 ? 12 : 0)
                    guard found == nil, table < end, let bitmap = bitmap(file, head: head ..< table, dots: table ..< end, file.u16(at + places.down + 2), file.u16(at + places.down)) else { return nil }
                    found = bitmap
                }
            } else if !quietInWindows.contains(command) { return nil }
            if command == 0 { break }
            at += words * 2
        }
        return found
    }

    // MARK: - The bitmap

    private static func bitmap(_ file: Bytes, head: Range<Int>, dots: Range<Int>, _ across: Int?, _ down: Int?) -> Data? {
        guard head.count >= 40, let width = file.i32(head.lowerBound + 4), let height = file.i32(head.lowerBound + 8), let packing = file.u32(head.lowerBound + 16), width > 0, height != 0 else { return nil }
        // Only a part of it: the rest was cut off, and would be shown. Screenshots
        // say up to three dots more than they have.
        if let across, let down, across != 0, down != 0, abs(abs(across) - width) > 4 || abs(abs(down) - abs(height)) > 4 { return nil }
        // Inside may be a whole .jpg or .png.
        if packing == 4 || packing == 5 { return file.data(dots) }
        var out = Data([0x42, 0x4D])
        for value in [14 + head.count + dots.count, 0, 14 + head.count] { withUnsafeBytes(of: UInt32(truncatingIfNeeded: value).littleEndian) { out.append(contentsOf: $0) } }
        out.append(file.data(head))
        out.append(file.data(dots))
        return out
    }

    private struct Bytes {
        let all: UnsafeRawBufferPointer
        var count: Int { all.count }

        func u16(_ at: Int) -> Int? { at >= 0 && at + 2 <= all.count ? Int(UInt16(littleEndian: all.loadUnaligned(fromByteOffset: at, as: UInt16.self))) : nil }
        func u32(_ at: Int) -> Int? { at >= 0 && at + 4 <= all.count ? Int(UInt32(littleEndian: all.loadUnaligned(fromByteOffset: at, as: UInt32.self))) : nil }
        func i32(_ at: Int) -> Int? { u32(at).map { Int(Int32(truncatingIfNeeded: $0)) } }
        func data(_ range: Range<Int>) -> Data { Data(all[range]) }
    }
}
