//
//  CompoundFile.swift
//  TopPresenter
//
//  Reads the streams of an OLE compound file (the container of .ppt and other
//  pre-2007 Office documents): a small file system of sectors chained by an
//  allocation table, with a second, finer table for streams under 4 KB.
//

import Foundation

nonisolated struct CompoundFile {

    enum ReadError: Error { case notACompoundFile, damaged }

    private static let endOfChain: UInt32 = 0xFFFF_FFFE
    private static let freeSector: UInt32 = 0xFFFF_FFFF

    private let bytes: [UInt8]
    private let sectorSize: Int
    private let miniSectorSize: Int
    private let miniCutoff: Int
    private let fat: [UInt32]
    private let miniFAT: [UInt32]
    private let miniStream: [UInt8]
    private let entries: [Entry]

    private struct Entry {
        let name: String
        let isStream: Bool
        let start: UInt32
        let size: Int
    }

    init(_ data: Data) throws {
        let bytes = [UInt8](data)
        guard bytes.count >= 1536,
              Array(bytes[0..<8]) == [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1] else {
            throw ReadError.notACompoundFile
        }
        let sectorShift = Int(bytes.u16(30)), miniShift = Int(bytes.u16(32))
        guard (9...12).contains(sectorShift), (4...sectorShift).contains(miniShift) else { throw ReadError.damaged }
        let sectorSize = 1 << sectorShift

        func sector(_ index: UInt32) -> Range<Int>? {
            guard index < 0xFFFF_FFFA else { return nil }
            let start = (Int(index) + 1) * sectorSize
            // The last sector of a file may be cut short.
            guard start < bytes.count else { return nil }
            return start..<min(start + sectorSize, bytes.count)
        }

        // The sectors holding the allocation table: 109 in the header, the
        // rest in a chain of their own (files over about 7 MB). No file has more
        // of them than it takes to list its sectors: a damaged chain that
        // turns back on itself used to be followed until memory ran out.
        let most = bytes.count / sectorSize / (sectorSize / 4) + 1
        var tableSectors = (0..<109).map { bytes.u32(76 + $0 * 4) }.filter { $0 < 0xFFFF_FFFA }
        var next = bytes.u32(68)
        var visited = 0
        while let range = sector(next), visited <= most / (sectorSize / 4 - 1) {
            let count = range.count / 4
            guard count > 1 else { break }
            for i in 0..<(count - 1) {
                let value = bytes.u32(range.lowerBound + i * 4)
                if value < 0xFFFF_FFFA { tableSectors.append(value) }
            }
            next = bytes.u32(range.lowerBound + (count - 1) * 4)
            visited += 1
        }

        var fat: [UInt32] = []
        for index in tableSectors.prefix(most) {
            guard let range = sector(index) else { continue }
            for offset in stride(from: range.lowerBound, to: range.upperBound - 3, by: 4) { fat.append(bytes.u32(offset)) }
        }
        guard !fat.isEmpty else { throw ReadError.damaged }

        /// A chain's bytes. A chain that loops or leaves the file ends there.
        func chain(from start: UInt32, limit: Int = .max) -> [UInt8] {
            var out: [UInt8] = []
            var current = start
            var steps = 0
            while out.count < limit, steps <= fat.count, let range = sector(current) {
                out.append(contentsOf: bytes[range])
                guard Int(current) < fat.count else { break }
                current = fat[Int(current)]
                steps += 1
            }
            if out.count > limit { out.removeLast(out.count - limit) }
            return out
        }

        let directory = chain(from: bytes.u32(48))
        var entries: [Entry] = []
        var rootStart = Self.endOfChain, rootSize = 0
        for base in stride(from: 0, to: directory.count - 127, by: 128) {
            let kind = directory[base + 66]
            guard kind == 2 || kind == 5 else { continue }
            let nameLength = min(max(Int(directory.u16(base + 64)) - 2, 0), 62)
            let name = String(decoding: stride(from: 0, to: nameLength, by: 2).map { directory.u16(base + $0) },
                              as: UTF16.self)
            let start = directory.u32(base + 116), size = Int(directory.u32(base + 120))
            if kind == 5 { rootStart = start; rootSize = size }
            entries.append(Entry(name: name, isStream: kind == 2, start: start, size: size))
        }

        let miniTable = chain(from: bytes.u32(60))
        self.bytes = bytes
        self.sectorSize = sectorSize
        self.miniSectorSize = 1 << miniShift
        self.miniCutoff = Int(bytes.u32(56))
        self.fat = fat
        self.miniFAT = stride(from: 0, to: miniTable.count - 3, by: 4).map { miniTable.u32($0) }
        self.miniStream = rootSize > 0 ? chain(from: rootStart, limit: rootSize) : []
        self.entries = entries
    }

    func stream(named name: String) -> [UInt8]? {
        guard let entry = entries.first(where: { $0.isStream && $0.name == name }) else { return nil }
        var out: [UInt8] = []
        // A damaged size field must not reserve gigabytes.
        out.reserveCapacity(min(entry.size, bytes.count))
        var current = entry.start
        var steps = 0
        if entry.size < miniCutoff {
            while out.count < entry.size, steps <= miniFAT.count, current < 0xFFFF_FFFA {
                let start = Int(current) * miniSectorSize
                guard start < miniStream.count else { break }
                out.append(contentsOf: miniStream[start..<min(start + miniSectorSize, miniStream.count)])
                guard Int(current) < miniFAT.count else { break }
                current = miniFAT[Int(current)]
                steps += 1
            }
        } else {
            while out.count < entry.size, steps <= fat.count, current < 0xFFFF_FFFA {
                let start = (Int(current) + 1) * sectorSize
                guard start < bytes.count else { break }
                out.append(contentsOf: bytes[start..<min(start + sectorSize, bytes.count)])
                guard Int(current) < fat.count else { break }
                current = fat[Int(current)]
                steps += 1
            }
        }
        if out.count > entry.size { out.removeLast(out.count - entry.size) }
        return out
    }
}

/// Little-endian reads that answer 0 past the end instead of trapping.
nonisolated extension Array where Element == UInt8 {
    func u16(_ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= count else { return 0 }
        return UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }
    func u32(_ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= count else { return 0 }
        return UInt32(self[offset]) | UInt32(self[offset + 1]) << 8
            | UInt32(self[offset + 2]) << 16 | UInt32(self[offset + 3]) << 24
    }
}
