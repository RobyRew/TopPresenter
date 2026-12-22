//
//  BinaryPowerPoint.swift
//  TopPresenter
//
//  The slides of a PowerPoint 97–2003 file (.ppt), in the order they are shown,
//  with the text of each text box.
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

/// The text of one text box, line by line.
nonisolated struct SlideTextBox: Equatable, Sendable {
    enum Role: Equatable, Sendable { case title, body, other }
    var role: Role
    /// Distance from the top of the slide; boxes are read top to bottom.
    var top: Int
    var lines: [String]
}

nonisolated enum BinaryPowerPoint {

    enum ReadError: Error { case noDocumentStream, encrypted, noSlides }

    // MARK: Records

    private enum Kind {
        static let document: UInt16 = 0x03E8
        static let slide: UInt16 = 0x03EE
        static let slidePersist: UInt16 = 0x03F3
        static let drawing: UInt16 = 0x040C
        static let placeholder: UInt16 = 0x0BC3
        static let outlineTextRef: UInt16 = 0x0F9E
        static let textHeader: UInt16 = 0x0F9F
        static let textChars: UInt16 = 0x0FA0
        static let textBytes: UInt16 = 0x0FA8
        static let slideList: UInt16 = 0x0FF0
        static let userEdit: UInt16 = 0x0FF5
        static let persistDirectory: UInt16 = 0x1772
        static let shape: UInt16 = 0xF004
        static let clientTextBox: UInt16 = 0xF00D
        static let childAnchor: UInt16 = 0xF00F
        static let clientAnchor: UInt16 = 0xF010
        static let clientData: UInt16 = 0xF011
    }

    private struct Record {
        let kind: UInt16
        let instance: Int
        let isContainer: Bool
        let body: Range<Int>
    }

    /// The records laid end to end in `range`.
    private static func records(in range: Range<Int>, of stream: [UInt8]) -> [Record] {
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

    private static func record(at offset: Int, of stream: [UInt8]) -> Record? {
        guard offset >= 0, offset + 8 <= stream.count else { return nil }
        return records(in: offset..<min(offset + 8 + Int(stream.u32(offset + 4)), stream.count), of: stream).first
    }

    // MARK: Reading

    static func slides(in data: Data) throws -> [[SlideTextBox]] {
        let file = try CompoundFile(data)
        guard let stream = file.stream(named: "PowerPoint Document") else {
            throw file.stream(named: "EncryptedPackage") == nil ? ReadError.noDocumentStream : ReadError.encrypted
        }

        let currentUser = file.stream(named: "Current User") ?? []
        // The mark of a file saved with a password: its slides are ciphertext.
        guard currentUser.u32(12) != 0xF3D1_C4DF else { throw ReadError.encrypted }
        let (live, documentID) = liveObjects(in: stream, currentUser: currentUser)
        // A file whose edit chain is damaged still has its last document.
        guard let document = documentID.flatMap({ live[$0] }).flatMap({ record(at: $0, of: stream) })
                ?? records(in: 0..<stream.count, of: stream).last(where: { $0.kind == Kind.document }),
              document.kind == Kind.document else { throw ReadError.noSlides }

        var out: [[SlideTextBox]] = []
        for list in records(in: document.body, of: stream) where list.kind == Kind.slideList && list.instance == 0 {
            var slideOffset: Int?
            var outline: [(type: Int, lines: [String])] = []
            var open = false
            func close() {
                guard open else { return }
                out.append(textBoxes(ofSlideAt: slideOffset, outline: outline, in: stream))
                outline = []
            }
            for record in records(in: list.body, of: stream) {
                switch record.kind {
                case Kind.slidePersist:
                    close()
                    open = true
                    slideOffset = live[stream.u32(record.body.lowerBound)]
                case Kind.textHeader:
                    outline.append((Int(stream.u32(record.body.lowerBound)), []))
                case Kind.textChars, Kind.textBytes:
                    if !outline.isEmpty { outline[outline.count - 1].lines = lines(of: record, in: stream) }
                default: break
                }
            }
            close()
        }
        guard !out.isEmpty else { throw ReadError.noSlides }
        return out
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

    /// The boxes of one slide. Their text is in the slide itself, or in the
    /// document's outline with only a reference here.
    private static func textBoxes(ofSlideAt offset: Int?, outline: [(type: Int, lines: [String])],
                                  in stream: [UInt8]) -> [SlideTextBox] {
        var boxes: [SlideTextBox] = []
        var usedOutline: Set<Int> = []

        func readShape(_ shape: Record) {
            var top = Int.max
            var placeholder: UInt8 = 0
            var type = 4                                   // "other"
            var text: [String] = []
            for part in records(in: shape.body, of: stream) {
                switch part.kind {
                case Kind.clientAnchor:
                    top = part.body.count >= 16 ? Int(Int32(bitPattern: stream.u32(part.body.lowerBound)))
                                                : Int(Int16(bitPattern: stream.u16(part.body.lowerBound)))
                case Kind.childAnchor:
                    top = Int(Int32(bitPattern: stream.u32(part.body.lowerBound + 4)))
                case Kind.clientData:
                    for item in records(in: part.body, of: stream) where item.kind == Kind.placeholder {
                        placeholder = item.body.count > 4 ? stream[item.body.lowerBound + 4] : 0
                    }
                case Kind.clientTextBox:
                    for item in records(in: part.body, of: stream) {
                        switch item.kind {
                        case Kind.textHeader: type = Int(stream.u32(item.body.lowerBound))
                        case Kind.textChars, Kind.textBytes: text = lines(of: item, in: stream)
                        case Kind.outlineTextRef:
                            let index = Int(stream.u32(item.body.lowerBound))
                            if outline.indices.contains(index) {
                                usedOutline.insert(index)
                                (type, text) = outline[index]
                            }
                        default: break
                        }
                    }
                default: break
                }
            }
            // Date, slide number, footer and header boxes are not lyrics.
            guard !(7...10).contains(placeholder), text.contains(where: { !$0.isEmpty }) else { return }
            boxes.append(SlideTextBox(role: role(type), top: top, lines: text))
        }

        func walk(_ range: Range<Int>, depth: Int) {
            guard depth < 24 else { return }
            for record in records(in: range, of: stream) where record.isContainer {
                if record.kind == Kind.shape { readShape(record) } else { walk(record.body, depth: depth + 1) }
            }
        }
        if let offset, let slide = record(at: offset, of: stream), slide.kind == Kind.slide {
            for part in records(in: slide.body, of: stream) where part.kind == Kind.drawing {
                walk(part.body, depth: 0)
            }
        }
        // Outline text no box refers to is still the slide's text.
        for (index, item) in outline.enumerated()
        where !usedOutline.contains(index) && item.lines.contains(where: { !$0.isEmpty }) {
            guard !boxes.contains(where: { $0.lines == item.lines }) else { continue }
            boxes.append(SlideTextBox(role: role(item.type), top: item.type == 0 || item.type == 6 ? Int.min : Int.max,
                                      lines: item.lines))
        }
        // Top to bottom; equal tops keep the order they were drawn in.
        return boxes.enumerated()
            .sorted { $0.element.top != $1.element.top ? $0.element.top < $1.element.top : $0.offset < $1.offset }
            .map(\.element)
    }

    private static func role(_ type: Int) -> SlideTextBox.Role {
        switch type {
        case 0, 6: .title
        case 1, 5, 7, 8: .body
        default: .other
        }
    }

    /// A text record as lines: a paragraph ends in CR, a line break inside
    /// one is a vertical tab.
    private static func lines(of record: Record, in stream: [UInt8]) -> [String] {
        let text: String
        if record.kind == Kind.textChars {
            text = String(decoding: stride(from: record.body.lowerBound, to: record.body.upperBound - 1, by: 2)
                .map { stream.u16($0) }, as: UTF16.self)
        } else {
            // One byte per character: the low byte of UTF-16, not a code page.
            text = String(String.UnicodeScalarView(record.body.map { Unicode.Scalar(stream[$0]) }))
        }
        // Split by SCALAR: as characters, "\r\n" is one and "\r" another.
        return text.unicodeScalars.split(omittingEmptySubsequences: false) { [0x0A, 0x0B, 0x0D, 0x2028, 0x2029].contains($0.value) }
            .map { line in
                String(String.UnicodeScalarView(line.filter { $0.value >= 32 || $0 == "\t" }))
                    .replacingOccurrences(of: "\t", with: " ")
                    .trimmingCharacters(in: .whitespaces)
            }
    }
}
