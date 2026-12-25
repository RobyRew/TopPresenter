//
//  BinaryPowerPoint.swift
//  TopPresenter
//
//  How the records of a PowerPoint 97–2003 file (.ppt) are found. What is in
//  them is read by `BinaryDeck`.
//
//  A .ppt is a stream of nested records. Saving appends: the file still holds
//  the masters, the notes, deleted slides and every earlier version of a slide
//  that was edited. The importer before this one read EVERY text record it
//  passed, so songs came in with "Click to edit Master title style", with the
//  template's web address, and sometimes with an old copy of a verse. What the
//  presentation shows is reached the way PowerPoint reaches it:
//
//    Current User → the last edit → the table of live objects → the document
//    → its list of slides → each slide's own drawing.
//

import Foundation

nonisolated enum BinaryPowerPoint {

    enum ReadError: Error { case noDocumentStream, encrypted, noSlides }

    // MARK: Records

    private enum Kind {
        static let document: UInt16 = 0x03E8
        static let userEdit: UInt16 = 0x0FF5
        static let persistDirectory: UInt16 = 0x1772
    }

    struct Record {
        let kind: UInt16
        let instance: Int
        let isContainer: Bool
        let body: Range<Int>
    }

    /// The records laid end to end in `range`.
    static func records(in range: Range<Int>, of stream: [UInt8]) -> [Record] {
        var out: [Record] = []
        var offset = range.lowerBound
        while offset + 8 <= range.upperBound {
            let head = stream.u16(offset)
            let length = Int(stream.u32(offset + 4))
            let end = offset + 8 + length
            guard end <= range.upperBound else { break }
            out.append(Record(kind: stream.u16(offset + 2), instance: Int(head >> 4),
                              isContainer: head & 0xF == 0xF, body: (offset + 8)..<end))
            offset = end
        }
        return out
    }

    static func record(at offset: Int, of stream: [UInt8]) -> Record? {
        guard offset >= 0, offset + 8 <= stream.count else { return nil }
        return records(in: offset..<min(offset + 8 + Int(stream.u32(offset + 4)), stream.count), of: stream).first
    }

    // MARK: Reading

    /// The stream with everything but the pictures.
    static func document(in file: CompoundFile) throws -> [UInt8] {
        guard let stream = file.stream(named: "PowerPoint Document") else {
            throw file.stream(named: "EncryptedPackage") == nil ? ReadError.noDocumentStream : ReadError.encrypted
        }
        // The mark of a file saved with a password: its slides are ciphertext.
        guard file.stream(named: "Current User")?.u32(12) != 0xF3D1_C4DF else { throw ReadError.encrypted }
        return stream
    }

    /// Where the newest version of each object is, and the document itself.
    static func live(in stream: [UInt8], currentUser: [UInt8]) -> ([UInt32: Int], Record)? {
        let (live, id) = liveObjects(in: stream, currentUser: currentUser)
        // A file whose edit chain is damaged still has its last document.
        guard let document = id.flatMap({ live[$0] }).flatMap({ record(at: $0, of: stream) })
                ?? records(in: 0..<stream.count, of: stream).last(where: { $0.kind == Kind.document }),
              document.kind == Kind.document else { return nil }
        return (live, document)
    }

    /// Object id → where its newest version is, and the document's id.
    private static func liveObjects(in stream: [UInt8], currentUser: [UInt8]) -> ([UInt32: Int], UInt32?) {
        var live: [UInt32: Int] = [:]
        var documentID: UInt32?
        var edit = Int(currentUser.u32(16))
        if record(at: edit, of: stream)?.kind != Kind.userEdit {
            // No usable "Current User" stream: the last edit in the file.
            edit = userEditOffsets(in: stream).last ?? -1
        }
        var seen: Set<Int> = []
        // Newest edit first; an id already known is a newer version.
        while let record = record(at: edit, of: stream), record.kind == Kind.userEdit, seen.insert(edit).inserted {
            let body = record.body.lowerBound
            if documentID == nil { documentID = stream.u32(body + 16) }
            if let table = self.record(at: Int(stream.u32(body + 12)), of: stream), table.kind == Kind.persistDirectory {
                var offset = table.body.lowerBound
                while offset + 4 <= table.body.upperBound {
                    let head = stream.u32(offset)
                    let first = head & 0xFFFFF, count = Int(head >> 20)
                    offset += 4
                    for i in 0..<count where offset + 4 <= table.body.upperBound {
                        let id = first + UInt32(i)
                        if live[id] == nil { live[id] = Int(stream.u32(offset)) }
                        offset += 4
                    }
                }
            }
            let previous = Int(stream.u32(body + 8))
            if previous == 0 { break }
            edit = previous
        }
        return (live, documentID)
    }

    private static func userEditOffsets(in stream: [UInt8]) -> [Int] {
        records(in: 0..<stream.count, of: stream).filter { $0.kind == Kind.userEdit }.map { $0.body.lowerBound - 8 }
    }
}
