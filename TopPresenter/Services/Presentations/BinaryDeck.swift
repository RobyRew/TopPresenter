//
//  BinaryDeck.swift
//  TopPresenter
//
//  A PowerPoint 97–2003 file (.ppt) as it is drawn. How the records are found
//  is in `BinaryPowerPoint`; what is in them is described in [MS-PPT] and
//  [MS-ODRAW], whose names stand beside the numbers here.
//

import CoreGraphics
import Foundation

nonisolated struct BinaryDeck {
    private typealias Record = BinaryPowerPoint.Record

    private let stream: [UInt8]
    private let pictures: [UInt8]
    private let live: [UInt32: Int]
    private let document: Record

    static func read(_ data: Data) throws -> Deck {
        let file = try CompoundFile(data), stream = try BinaryPowerPoint.document(in: file)
        guard let (live, document) = BinaryPowerPoint.live(in: stream, currentUser: file.stream(named: "Current User") ?? []) else { throw BinaryPowerPoint.ReadError.noSlides }
        return try BinaryDeck(stream: stream, pictures: file.stream(named: "Pictures") ?? [], live: live, document: document).deck()
    }

    // MARK: - Records

    private func records(_ range: Range<Int>) -> [Record] { BinaryPowerPoint.records(in: range, of: stream) }
    private func first(_ kind: UInt16, in range: Range<Int>, instance: Int? = nil) -> Record? { records(range).first { $0.kind == kind && (instance == nil || $0.instance == instance) } }
    private func i16(_ offset: Int) -> Int { Int(Int16(bitPattern: stream.u16(offset))) }
    private func i32(_ offset: Int) -> Int { Int(Int32(bitPattern: stream.u32(offset))) }
    /// 576 to the inch.
    private static func points(_ units: Int) -> Double { Double(units) / 8 }

    // MARK: - The presentation

    private struct Sheet {
        var record: Record
        var id: UInt32
        var outline: [Words]
    }

    /// Text with its letters, as it lies in the file.
    private struct Words {
        var type = 4
        var text: [UInt16] = []
        var style: Range<Int>?
        var ruler: Range<Int>?
        /// Where a number or a date takes the place of a sign.
        var numbers: Set<Int> = [], others: Set<Int> = []
    }

    private func sheets(_ instance: Int) -> [Sheet] {
        guard let list = first(0x0FF0, in: document.body, instance: instance) else { return [] }
        var out: [Sheet] = [], open: (Record, UInt32)?, words: [Words] = []
        func close() { if let open { out.append(Sheet(record: open.0, id: open.1, outline: words)) }; words = [] }
        for record in records(list.body) {
            if record.kind == 0x03F3 {                                  // SlidePersistAtom
                close()
                let at = live[stream.u32(record.body.lowerBound)].flatMap { BinaryPowerPoint.record(at: $0, of: stream) }
                open = at.map { ($0, stream.u32(record.body.lowerBound + 12)) }
            } else { take(record, &words) }
        }
        close()
        return out
    }

    private func take(_ record: Record, _ words: inout [Words]) {
        let from = record.body.lowerBound
        if record.kind == 0x0F9F { return words.append(Words(type: Int(stream.u32(from)))) }     // TextHeaderAtom
        guard let last = words.indices.last else { return }
        switch record.kind {
        case 0x0FA0: words[last].text = stride(from: from, to: record.body.upperBound - 1, by: 2).map { stream.u16($0) }
        case 0x0FA8: words[last].text = record.body.map { UInt16(stream[$0]) }
        case 0x0FA1: words[last].style = record.body                      // StyleTextPropAtom
        case 0x0FA6: words[last].ruler = record.body                      // TextRulerAtom
        case 0x0FD8: words[last].numbers.insert(i32(from))
        case 0x0FF7, 0x0FF8, 0x0FF9, 0x0FFA: words[last].others.insert(i32(from))
        default: break
        }
    }

    private func deck() throws -> Deck {
        var deck = Deck()
        if let atom = first(0x03E9, in: document.body), i32(atom.body.lowerBound) > 0, i32(atom.body.lowerBound + 4) > 0 {
            deck.size = Deck.size(Self.points(i32(atom.body.lowerBound)), Self.points(i32(atom.body.lowerBound + 4)))
        }
        let environment = first(0x03F2, in: document.body), fonts = fonts(environment), blips = blips()
        let usual = environment.flatMap { first(0x0FA3, in: $0.body, instance: 4) }.map { style($0) } ?? []
        let masters = Dictionary(sheets(1).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }), notes = Dictionary(sheets(2).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (index, sheet) in sheets(0).enumerated() where sheet.record.kind == 0x03EE {
            // SlideShowSlideInfoAtom: left out of the show.
            if let show = first(0x03F9, in: sheet.record.body), stream.u16(show.body.lowerBound + 10) & 4 != 0 { continue }
            var painter = Painter(deck: self, number: index + 1, fonts: fonts, blips: blips, usual: usual, masters: masters, size: deck.size)
            var slide = painter.read(sheet)
            if let atom = first(0x03EF, in: sheet.record.body), let own = notes[stream.u32(atom.body.lowerBound + 16)] { slide.notes = noteText(own) }
            deck.slides.append(slide)
        }
        guard !deck.slides.isEmpty else { throw BinaryPowerPoint.ReadError.noSlides }
        return deck
    }

    private func noteText(_ sheet: Sheet) -> String {
        var out: [String] = []
        func walk(_ range: Range<Int>, _ depth: Int) {
            guard depth < 24 else { return }
            for record in records(range) where record.isContainer || record.kind == 0xF00D {
                guard record.kind == 0xF00D else { walk(record.body, depth + 1); continue }
                var words: [Words] = []
                for item in records(record.body) { take(item, &words) }
                out += words.filter { $0.type == 2 }.map { String(decoding: $0.text.map { $0 == 13 || $0 == 11 ? 10 : $0 }, as: UTF16.self) }
            }
        }
        walk(sheet.record.body, 0)
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fonts(_ environment: Record?) -> [Int: String] {
        guard let list = environment.flatMap({ first(0x07D5, in: $0.body) }) else { return [:] }
        return Dictionary(records(list.body).filter { $0.kind == 0x0FB7 }.map { record in
            let name = stride(from: record.body.lowerBound, to: min(record.body.lowerBound + 64, record.body.upperBound - 1), by: 2).map { stream.u16($0) }.prefix { $0 != 0 }
            return (record.instance, String(decoding: name, as: UTF16.self))
        }, uniquingKeysWith: { first, _ in first })
    }

    /// Where each picture lies in the stream of pictures.
    private func blips() -> [DeckBytes?] {
        guard let group = first(0x040B, in: document.body), let art = first(0xF000, in: group.body), let store = first(0xF001, in: art.body) else { return [] }
        return records(store.body).map { record in
            guard record.kind == 0xF007, record.body.count >= 32 else { return nil }
            let offset = Int(stream.u32(record.body.lowerBound + 28))
            return canDraw(at: offset) ? DeckBytes { picture(at: offset) } : nil
        }
    }

    /// A drawing of Windows has to be looked into.
    private func canDraw(at offset: Int) -> Bool {
        guard let kind = BinaryPowerPoint.record(at: offset, of: pictures)?.kind else { return false }
        return [0xF01D, 0xF01E, 0xF01F, 0xF029, 0xF02A].contains(kind) || picture(at: offset) != nil
    }

    private func picture(at offset: Int) -> Data? {
        guard let record = BinaryPowerPoint.record(at: offset, of: pictures) else { return nil }
        // One or two marks of 16 bytes, one byte, and the file.
        var from = record.body.lowerBound + (record.instance & 1 == 1 ? 33 : 17)
        if record.kind == 0xF01A || record.kind == 0xF01B {
            // Instead of the one byte a head of 34, with the size before it was
            // packed.
            from += 33
            guard from + 2 < record.body.upperBound, case let size = Int(pictures.u32(from - 34)), size < 200_000_000 else { return nil }
            let isPacked = pictures[from - 2] == 0, file = Data(pictures[from + (isPacked ? 2 : 0) ..< record.body.upperBound])
            return (isPacked ? ZipArchiveReader.inflate(file, uncompressedSize: size) : file).flatMap(MetafilePicture.bitmap)
        }
        guard from < record.body.upperBound else { return nil }
        let data = Data(pictures[from ..< record.body.upperBound])
        switch record.kind {
        case 0xF01D, 0xF01E, 0xF029, 0xF02A: return data
        case 0xF01F:
            // A bitmap without the head a file has.
            guard data.count > 40 else { return nil }
            func number(_ at: Int) -> Int { (0 ..< 4).reduce(0) { $0 | Int(data[at + $1]) << ($1 * 8) } }
            // Between the head and the dots are the colours, and in some the
            // places of the three parts of a colour.
            let head = number(0), bits = Int(data[14]) | Int(data[15]) << 8, used = number(32)
            guard head >= 40, head < data.count, bits > 8 || used <= 256 else { return nil }
            let colors = bits <= 8 && used == 0 ? 1 << bits : bits > 8 && (used > 256 || head + used * 4 >= data.count) ? 0 : used
            let start = head + colors * 4 + (number(16) == 3 && head == 40 ? 12 : 0)
            guard start < data.count else { return nil }
            var file = Data([0x42, 0x4D])
            for value in [data.count + 14, 0, 14 + start] { for shift in [0, 8, 16, 24] { file.append(UInt8(value >> shift & 255)) } }
            return file + data
        default: return nil
        }
    }

    // MARK: - Properties of a shape (OfficeArtFOPT)

    private struct Options {
        var values: [UInt16: UInt32] = [:]
        var data: [UInt16: Range<Int>] = [:]

        subscript(id: UInt16) -> UInt32? { values[id] }
        /// One of 16 switches; in the upper half is whether it says anything.
        func bit(_ id: UInt16, _ bit: Int) -> Bool? { values[id].flatMap { $0 >> (bit + 16) & 1 == 1 ? $0 >> bit & 1 == 1 : nil } }
        func fixed(_ id: UInt16) -> Double? { values[id].map { Double(Int32(bitPattern: $0)) / 65_536 } }
        func emu(_ id: UInt16) -> Double? { values[id].map { Double(Int32(bitPattern: $0)) / 12_700 } }
    }

    private func options(_ all: [Record]) -> Options {
        var out = Options()
        for record in all {
            var offset = record.body.lowerBound, complex: [(UInt16, Int)] = []
            for _ in 0 ..< record.instance where offset + 6 <= record.body.upperBound {
                let head = stream.u16(offset), id = head & 0x3FFF, value = stream.u32(offset + 2)
                out.values[id] = value
                if head & 0x8000 != 0 { complex.append((id, Int(value))) }
                offset += 6
            }
            for (id, length) in complex where length > 0 && offset + length <= record.body.upperBound { out.data[id] = offset ..< offset + length; offset += length }
        }
        return out
    }

    // MARK: - Styles of text

    private struct ParagraphStyle {
        var hasBullet: Bool?, hasBulletFont: Bool?, hasBulletColor: Bool?, hasBulletSize: Bool?
        var bullet: UInt16?, bulletFont: Int?, bulletSize: Int?, bulletColor: UInt32?
        var align: Int?, line: Int?, before: Int?, after: Int?, left: Int?, first: Int?, isRightToLeft: Bool?
    }
    private struct LetterStyle { var flags = 0, known = 0, font: Int?, size: Int?, color: UInt32?, up: Int?, signs: Int? }
    private typealias Level = (paragraph: ParagraphStyle, letters: LetterStyle)

    private func paragraphStyle(_ at: inout Int) -> ParagraphStyle {
        let mask = stream.u32(at)
        at += 4
        func has(_ bit: Int) -> Bool { mask >> bit & 1 == 1 }
        func next() -> Int { defer { at += 2 }; return i16(at) }
        var out = ParagraphStyle()
        if mask & 0xF != 0 {
            let flags = next()
            if has(0) { out.hasBullet = flags & 1 != 0 }
            if has(1) { out.hasBulletFont = flags & 2 != 0 }
            if has(2) { out.hasBulletColor = flags & 4 != 0 }
            if has(3) { out.hasBulletSize = flags & 8 != 0 }
        }
        if has(7) { out.bullet = UInt16(bitPattern: Int16(next())) }
        if has(4) { out.bulletFont = next() }
        if has(6) { out.bulletSize = next() }
        if has(5) { out.bulletColor = stream.u32(at); at += 4 }
        if has(11) { out.align = next() }
        if has(12) { out.line = next() }
        if has(13) { out.before = next() }
        if has(14) { out.after = next() }
        if has(8) { out.left = next() }
        if has(10) { out.first = next() }
        if has(15) { _ = next() }
        if has(20) { at += 4 * max(next(), 0) }
        if has(16) { _ = next() }
        if mask & 0xE0000 != 0 { _ = next() }
        if has(21) { out.isRightToLeft = next() == 1 }
        return out
    }

    private func letterStyle(_ at: inout Int) -> LetterStyle {
        let mask = stream.u32(at)
        at += 4
        func has(_ bit: Int) -> Bool { mask >> bit & 1 == 1 }
        func next() -> Int { defer { at += 2 }; return i16(at) }
        var out = LetterStyle()
        if mask & 0x3EFF != 0 { (out.flags, out.known) = (next(), Int(mask & 0xFFFF)) }
        if has(16) { out.font = next() }
        if has(21) { _ = next() }
        if has(22) { _ = next() }
        if has(23) { out.signs = next() }
        if has(17) { out.size = next() }
        if has(18) { out.color = stream.u32(at); at += 4 }
        if has(19) { out.up = next() }
        return out
    }

    /// TextMasterStyleAtom: the levels of one kind of text.
    private func style(_ record: Record) -> [Level] {
        var at = record.body.lowerBound + 2, out: [Level] = []
        for _ in 0 ..< min(Int(stream.u16(record.body.lowerBound)), 5) where at + 8 <= record.body.upperBound {
            if record.instance >= 5 { at += 2 }
            let paragraph = paragraphStyle(&at)
            out.append((paragraph, letterStyle(&at)))
        }
        return out
    }

    // MARK: - A slide

    private struct Painter {
        let deck: BinaryDeck
        let number: Int
        let fonts: [Int: String]
        let blips: [DeckBytes?]
        let usual: [Level]
        let masters: [UInt32: Sheet]
        let size: CGSize
        private var scheme: [DeckColor] = []
        private var styles: [Int: [Level]] = [:]
        /// Shapes of the masters, by their number: those of a slide are made
        /// after them.
        private var forms: [UInt32: Options] = [:]

        init(deck: BinaryDeck, number: Int, fonts: [Int: String], blips: [DeckBytes?], usual: [Level], masters: [UInt32: Sheet], size: CGSize) {
            (self.deck, self.number, self.fonts, self.blips, self.usual, self.masters, self.size) = (deck, number, fonts, blips, usual, masters, size)
        }

        mutating func read(_ sheet: Sheet) -> DeckSlide {
            // The slide, its title master, the master.
            var chain = [sheet]
            while chain.count < 4, let atom = deck.first(0x03EF, in: chain[chain.count - 1].record.body), let next = masters[deck.stream.u32(atom.body.lowerBound + 12)],
                  !chain.contains(where: { $0.id == next.id && $0.record.body == next.record.body }) { chain.append(next) }
            func flag(_ sheet: Sheet, _ bit: Int) -> Bool { deck.first(0x03EF, in: sheet.record.body).map { deck.stream.u16($0.body.lowerBound + 20) >> bit & 1 == 1 } ?? false }

            for item in chain { if let own = deck.first(0x07F0, in: item.record.body, instance: 1) { scheme = colors(own) }; if !flag(item, 1), !scheme.isEmpty { break } }
            if scheme.count < 8 { scheme = [.white, .black, DeckColor(hex: "808080")!, .black, DeckColor(hex: "BBE0E3")!, DeckColor(hex: "333399")!, DeckColor(hex: "009999")!, DeckColor(hex: "99CC00")!] }
            for item in chain.reversed() { for record in deck.records(item.record.body) where record.kind == 0x0FA3 { styles[record.instance] = deck.style(record) } }

            var out = DeckSlide()
            for item in chain {
                if let drawing = drawing(item), let shape = deck.first(0xF004, in: drawing.body), let fill = background(shape) { out.background = fill }
                if !flag(item, 2) { break }
            }
            for item in chain.dropFirst().reversed() { remember(item) }
            var shown = [sheet]
            for (index, item) in chain.enumerated().dropFirst() { if flag(chain[index - 1], 0) { shown.append(item) } else { break } }
            for item in shown.reversed() {
                guard let drawing = drawing(item), let tree = deck.first(0xF003, in: drawing.body) else { continue }
                var made: [DeckShape] = []
                group(tree, .identity, turned: 0, isOwn: item.record.body == sheet.record.body, outline: item.outline, isTop: true, depth: 0, &made)
                out.shapes += made
            }
            if out.shapes.contains(where: \.lacksPicture) { out.leftOut.insert(.drawings) }
            return out
        }

        private func drawing(_ sheet: Sheet) -> Record? { deck.first(0x040C, in: sheet.record.body).flatMap { deck.first(0xF002, in: $0.body) } }

        private func colors(_ record: Record) -> [DeckColor] {
            stride(from: record.body.lowerBound, to: record.body.upperBound - 3, by: 4).map { DeckColor(red: Double(deck.stream[$0]) / 255, green: Double(deck.stream[$0 + 1]) / 255, blue: Double(deck.stream[$0 + 2]) / 255) }
        }

        /// OfficeArtCOLORREF, and ColorIndexStruct, which has the number of the
        /// colour in the last byte.
        private func color(_ value: UInt32, inText: Bool = false) -> DeckColor? {
            let bytes = (value & 255, value >> 8 & 255, value >> 16 & 255, value >> 24)
            if inText { if bytes.3 < 8 { return scheme[Int(bytes.3)] }; if bytes.3 != 0xFE { return nil } } else {
                if bytes.3 & 0x08 != 0 { return scheme.indices.contains(Int(bytes.0)) ? scheme[Int(bytes.0)] : nil }
                if bytes.3 & 0x10 != 0 { return nil }
            }
            return DeckColor(red: Double(bytes.0) / 255, green: Double(bytes.1) / 255, blue: Double(bytes.2) / 255)
        }

        /// A colour of a shape. It can be made out of another one of the same
        /// shape: fSysIndex, with what is done to it in the second byte and how
        /// much in the third.
        private func color(_ id: UInt16, of look: Options) -> DeckColor? {
            guard let value = look[id] else { return nil }
            guard value >> 24 & 0x18 == 0x10 else { return color(value) }
            let from: UInt16? = switch value & 0xFF { case 0xF0, 0xF4, 0xF7: 0x0181; case 0xF1, 0xF2: 0x01C0; case 0xF3: 0x0201; case 0xF5: 0x0183; case 0xF6: 0x01C2; default: nil }
            guard let from, from != id, let base = look[from], base >> 24 & 0x18 != 0x10, let other = color(base) else { return nil }
            let part = Double(value >> 16 & 255) / 255, isGrey = value & 0x8000 != 0, grey = other.red * 0.299 + other.green * 0.587 + other.blue * 0.114
            func made(_ tone: Double) -> Double {
                let tone = isGrey ? grey : tone
                var new = switch value >> 8 & 0xF {
                case 1: tone * part
                case 2: 1 - (1 - tone) * part
                case 3: min(tone + part, 1)
                case 4: max(tone - part, 0)
                case 5: max(part - tone, 0)
                case 6: tone < part ? 0.0 : 1
                default: tone
                }
                if value & 0x4000 != 0 { new = new < 0.5 ? new + 0.5 : new - 0.5 }
                return value & 0x2000 != 0 ? 1 - new : new
            }
            return DeckColor(red: made(other.red), green: made(other.green), blue: made(other.blue))
        }

        private func options(_ shape: Record) -> Options {
            let parts = deck.records(shape.body), own = deck.options(parts.filter { [0xF122, 0xF121, 0xF00B].contains($0.kind) }.sorted { $0.kind > $1.kind })
            // What the file has as usual for all shapes is what a new one gets:
            // PowerPoint leaves out of a shape only what the format says itself.
            var out = Options()
            func over(_ new: Options) {
                for (id, value) in new.values {
                    // Switches are laid over each other one by one.
                    if id & 0x3F == 0x3F, let old = out.values[id] { let said = value >> 16; out.values[id] = (old & ~(said | said << 16)) | value } else { out.values[id] = value }
                    out.data[id] = new.data[id]
                }
            }
            if let form = own[0x0301].flatMap({ forms[$0] }) { over(form) }
            over(own)
            return out
        }

        private mutating func remember(_ sheet: Sheet) {
            guard let drawing = drawing(sheet) else { return }
            var found: [UInt32: Options] = [:]
            func walk(_ range: Range<Int>, _ depth: Int) {
                guard depth < 24 else { return }
                for record in deck.records(range) where record.isContainer {
                    if record.kind == 0xF004 { if let head = deck.first(0xF00A, in: record.body) { found[deck.stream.u32(head.body.lowerBound)] = options(record) } } else { walk(record.body, depth + 1) }
                }
            }
            walk(drawing.body, 0)
            forms.merge(found) { _, new in new }
        }

        private func background(_ shape: Record) -> DeckFill? {
            guard let head = deck.first(0xF00A, in: shape.body), deck.stream.u32(head.body.lowerBound + 4) & 0x400 != 0 else { return nil }
            let look = options(shape)
            return look.bit(0x01BF, 4) == false ? .color(scheme[0]) : fill(look) ?? .color(scheme[0])
        }

        // MARK: Shapes

        /// OfficeArtSpgrContainer: the first shape in it is the group itself.
        private func group(_ record: Record, _ place: CGAffineTransform, turned: Double, isOwn: Bool, outline: [Words], isTop: Bool, depth: Int, _ out: inout [DeckShape]) {
            guard depth < 24 else { return }
            var step = place, angle = turned
            for (index, item) in deck.records(record.body).enumerated() {
                // The first one is the group itself, and says so.
                if index == 0, item.kind == 0xF004, let inner = deck.first(0xF009, in: item.body) {
                    guard !isTop, let own = anchor(item) else { continue }
                    let from = inner.body.lowerBound, look = options(item), turn = look.fixed(0x0004) ?? 0
                    let rect = CGRect(x: deck.i32(from), y: deck.i32(from + 4), width: deck.i32(from + 8) - deck.i32(from), height: deck.i32(from + 12) - deck.i32(from + 4))
                    let flags = deck.first(0xF00A, in: item.body).map { deck.stream.u32($0.body.lowerBound + 4) } ?? 0
                    var new = CGAffineTransform(translationX: own.midX, y: own.midY).rotated(by: turn * .pi / 180).scaledBy(x: flags & 0x40 != 0 ? -1 : 1, y: flags & 0x80 != 0 ? -1 : 1)
                    new = new.scaledBy(x: rect.width != 0 ? own.width / rect.width : 1, y: rect.height != 0 ? own.height / rect.height : 1).translatedBy(x: -rect.midX, y: -rect.midY)
                    (step, angle) = (new.concatenating(place), turned + turn)
                } else if item.kind == 0xF003 { group(item, step, turned: angle, isOwn: isOwn, outline: outline, isTop: false, depth: depth + 1, &out) }
                else if item.kind == 0xF004, let shape = shape(item, step, angle, isOwn, outline) { out.append(shape) }
            }
        }

        private func anchor(_ shape: Record) -> CGRect? {
            for part in deck.records(shape.body) {
                let from = part.body.lowerBound
                if part.kind == 0xF010 {
                    // Top, left, right, bottom.
                    let v = part.body.count >= 16 ? (0 ..< 4).map { deck.i32(from + $0 * 4) } : (0 ..< 4).map { deck.i16(from + $0 * 2) }
                    return CGRect(x: BinaryDeck.points(v[1]), y: BinaryDeck.points(v[0]), width: BinaryDeck.points(v[2] - v[1]), height: BinaryDeck.points(v[3] - v[0]))
                }
                if part.kind == 0xF00F {
                    let v = (0 ..< 4).map { deck.i32(from + $0 * 4) }
                    return CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1])
                }
            }
            return nil
        }

        private static let names: [Int: String] = [2: "roundRect", 3: "ellipse", 4: "diamond", 5: "triangle", 6: "rtTriangle", 7: "parallelogram", 8: "trapezoid", 9: "hexagon", 10: "octagon", 11: "plus", 12: "star5",
                                                   13: "rightArrow", 15: "homePlate", 20: "line", 23: "donut", 32: "straightConnector1", 33: "bentConnector2", 34: "bentConnector3", 55: "chevron", 56: "pentagon", 58: "star8",
                                                   61: "wedgeRectCallout", 62: "wedgeRoundRectCallout", 63: "wedgeEllipseCallout", 66: "leftArrow", 67: "downArrow", 68: "upArrow", 69: "leftRightArrow", 74: "heart",
                                                   116: "flowChartTerminator", 120: "ellipse", 187: "star4"]

        private func shape(_ record: Record, _ place: CGAffineTransform, _ turned: Double, _ isOwn: Bool, _ outline: [Words]) -> DeckShape? {
            guard let head = deck.first(0xF00A, in: record.body), var own = anchor(record) else { return nil }
            let flags = deck.stream.u32(head.body.lowerBound + 4), look = options(record), kind = head.instance
            guard flags & 0x8 == 0, look.bit(0x03BF, 1) != true else { return nil }
            var holder: UInt8 = 0
            if let data = deck.first(0xF011, in: record.body), let atom = deck.first(0x0BC3, in: data.body), atom.body.count > 4 { holder = deck.stream[atom.body.lowerBound + 4] }
            // Boxes of a master are only forms; date, number and footer are
            // switched on elsewhere.
            guard isOwn || holder == 0 else { return nil }

            var shape = DeckShape()
            shape.id = Int(deck.stream.u32(head.body.lowerBound))
            shape.isOwn = isOwn
            // Date, slide number, footer and header.
            if (7 ... 10).contains(holder) { shape.role = .margin }
            let angle = look.fixed(0x0004) ?? 0, side = abs(angle.truncatingRemainder(dividingBy: 180))
            // Lying on its side, the box is kept as it is seen.
            if (45 ..< 135).contains(side) { own = CGRect(x: own.midX - own.height / 2, y: own.midY - own.width / 2, width: own.height, height: own.width) }
            let middle = CGPoint(x: own.midX, y: own.midY).applying(place), wide = hypot(place.a, place.b), high = hypot(place.c, place.d)
            shape.frame = CGRect(x: middle.x - own.width * wide / 2, y: middle.y - own.height * high / 2, width: own.width * wide, height: own.height * high)
            shape.rotation = angle + turned
            (shape.flipsHorizontally, shape.flipsVertically) = (flags & 0x40 != 0, flags & 0x80 != 0)
            let isPicture = kind == 75 || look[0x0104] != nil
            var handles: [String: Double] = [:]
            if let first = look[0x0147] { handles["adj1"] = Double(Int32(bitPattern: first)) / 21_600 }
            if let name = Self.names[kind] {
                // The handles of arrows and callouts are measured another way.
                shape.outline = .preset(name, ["roundRect", "triangle", "plus", "octagon"].contains(name) ? handles : [:])
            } else if kind == 0 || kind == 100, let path = freeform(look) { shape.outline = .path(path) }

            if look.bit(0x01BF, 4) ?? !isPicture, kind != 20, kind != 32 { shape.fill = fill(look) ?? .none }
            if look.bit(0x01FF, 3) ?? !isPicture {
                var line = DeckLine(color: color(0x01C0, of: look) ?? .black, width: look.emu(0x01CB) ?? 0.75)
                line.dash = switch look[0x01CE] ?? 0 { case 1, 6: .dashes; case 2, 5: .dots; case 7: .longDashes; case 3, 4, 8, 9, 10: .dashDot; default: .solid }
                (line.startsWithArrow, line.endsWithArrow) = ((look[0x01D0] ?? 0) != 0, (look[0x01D1] ?? 0) != 0)
                shape.line = line
            }
            if look.bit(0x023F, 1) == true {
                var tint = color(0x0201, of: look) ?? DeckColor(hex: "808080")!
                tint.alpha = look.fixed(0x0204) ?? 1
                shape.shadow = DeckShadow(color: tint, blur: 0, offset: CGSize(width: look.emu(0x0205) ?? 2, height: look.emu(0x0206) ?? 2))
            }
            shape.lacksPicture = look[0x0104].map { $0 > 0 && blip($0) == nil } ?? false
            if let index = look[0x0104], var picture = blip(index) {
                picture.crop = (look.fixed(0x0102) ?? 0, look.fixed(0x0100) ?? 0, look.fixed(0x0103) ?? 0, look.fixed(0x0101) ?? 0)
                if let clear = color(0x0107, of: look) { picture.changes.append(.without(clear)) }
                let contrast = look.fixed(0x0108) ?? 1, brighter = look.fixed(0x0109) ?? 0
                if contrast != 1 || brighter != 0 { picture.changes.append(.light(brighter: brighter, contrast: contrast <= 1 ? contrast - 1 : 1 - 1 / contrast)) }
                if look.bit(0x013F, 2) == true { picture.changes.append(.gray) }
                shape.picture = picture
            }
            if let box = deck.first(0xF00D, in: record.body) {
                let words = words(in: box, outline)
                shape.text = words.flatMap { text($0, look) }
                if shape.role != .margin { shape.role = switch words?.type { case 0, 6: .title; case 1, 5, 7, 8: .words; default: .other } }
            } else if (136 ... 175).contains(kind) || look.data[0x00C0] != nil, let words = look.data[0x00C0] {
                shape.text = art(words, look, shape)
                (shape.fill, shape.line) = (.none, nil)
            }
            return shape
        }

        private func blip(_ index: UInt32) -> DeckPicture? {
            index > 0 && blips.indices.contains(Int(index) - 1) ? blips[Int(index) - 1].map { DeckPicture($0) } : nil
        }

        private func fill(_ look: Options) -> DeckFill? {
            var front = color(0x0181, of: look) ?? .white, back = color(0x0183, of: look) ?? .white
            (front.alpha, back.alpha) = (look.fixed(0x0182) ?? 1, look.fixed(0x0184) ?? 1)
            switch look[0x0180] ?? 0 {
            case 1: return .color(front.mixed(0.5, with: back))
            case 2, 3:
                guard var picture = look[0x0186].flatMap({ blip($0) }) else { return .color(front) }
                (picture.isTiled, picture.opacity) = (look[0x0180] == 2, front.alpha)
                return .picture(picture)
            case 4, 7, 8:
                var stops: [DeckFill.Stop] = []
                if let data = look.data[0x0197], data.count >= 6 {
                    // An array: how many, of how many bytes.
                    for i in 0 ..< Int(deck.stream.u16(data.lowerBound)) where data.lowerBound + 6 + i * 8 + 8 <= data.upperBound {
                        let at = data.lowerBound + 6 + i * 8
                        if let color = color(deck.stream.u32(at)) { stops.append(.init(color: color, at: Double(deck.i32(at + 4)) / 65_536)) }
                    }
                }
                if stops.count < 2 { stops = [.init(color: front, at: 0), .init(color: back, at: 1)] }
                // The focus is where the last colour is: in the middle it goes
                // back from there.
                let focus = Double(Int32(bitPattern: look[0x018C] ?? 0)) / 100
                if focus < 0 { stops = stops.reversed().map { .init(color: $0.color, at: 1 - $0.at) } }
                if abs(focus) > 0.05, abs(focus) < 0.95 {
                    let part = abs(focus)
                    stops = stops.map { .init(color: $0.color, at: $0.at * part) } + stops.reversed().map { .init(color: $0.color, at: 1 - $0.at * (1 - part)) }
                }
                // Measured from below, against the clock.
                return .gradient(stops, angle: -90 - (look.fixed(0x018B) ?? 0))
            case 5, 6: return .gradient([.init(color: back, at: 0), .init(color: front, at: 1)], angle: nil)
            case 9: return nil
            default: return .color(front)
            }
        }

        /// Corners and curves drawn by hand: pVertices and pSegmentInfo.
        private func freeform(_ look: Options) -> CGPath? {
            guard let vertices = look.data[0x0145], vertices.count > 6 else { return nil }
            let left = Double(Int32(bitPattern: look[0x0140] ?? 0)), top = Double(Int32(bitPattern: look[0x0141] ?? 0))
            let width = Double(Int32(bitPattern: look[0x0142] ?? 21_600)) - left, height = Double(Int32(bitPattern: look[0x0143] ?? 21_600)) - top
            guard width > 0, height > 0 else { return nil }
            let count = Int(deck.stream.u16(vertices.lowerBound)), small = [0xFFF0, 4].contains(Int(deck.stream.u16(vertices.lowerBound + 4)))
            let points = (0 ..< count).compactMap { i -> CGPoint? in
                let at = vertices.lowerBound + 6 + i * (small ? 4 : 8)
                guard at + (small ? 4 : 8) <= vertices.upperBound else { return nil }
                let x = small ? deck.i16(at) : deck.i32(at), y = small ? deck.i16(at + 2) : deck.i32(at + 4)
                return CGPoint(x: (Double(x) - left) / width, y: (Double(y) - top) / height)
            }
            guard points.count > 1 else { return nil }
            let path = CGMutablePath()
            var next = 0
            func take() -> CGPoint? { guard next < points.count else { return nil }; defer { next += 1 }; return points[next] }
            guard let segments = look.data[0x0146], segments.count > 6 else {
                path.addLines(between: points)
                return path
            }
            for i in 0 ..< Int(deck.stream.u16(segments.lowerBound)) where segments.lowerBound + 6 + i * 2 + 2 <= segments.upperBound {
                let code = deck.stream.u16(segments.lowerBound + 6 + i * 2), times = Int(code & 0x1FFF)
                switch code >> 13 {
                case 0: for _ in 0 ..< max(times, 1) { if let point = take(), !path.isEmpty { path.addLine(to: point) } }
                case 1: for _ in 0 ..< max(times, 1) { if let a = take(), let b = take(), let c = take(), !path.isEmpty { path.addCurve(to: c, control1: a, control2: b) } }
                case 2: if let point = take() { path.move(to: point) }
                case 3: if !path.isEmpty { path.closeSubpath() }
                default: break
                }
            }
            return path.isEmpty ? nil : path
        }

        // MARK: Words

        /// WordArt: letters as large as their box.
        private func art(_ words: Range<Int>, _ look: Options, _ shape: DeckShape) -> DeckText {
            let raw = stride(from: words.lowerBound, to: words.upperBound - 1, by: 2).map { deck.stream.u16($0) }.prefix { $0 != 0 }
            var letters = DeckLetters()
            letters.font = look.data[0x00C5].map { range in String(decoding: stride(from: range.lowerBound, to: range.upperBound - 1, by: 2).map { deck.stream.u16($0) }.prefix { $0 != 0 }, as: UTF16.self) } ?? "Arial"
            if case .color(let color) = shape.fill { letters.color = color } else if case .gradient(let stops, _) = shape.fill { letters.color = stops[0].color }
            (letters.isBold, letters.isItalic) = (look.bit(0x00FF, 5) ?? false, look.bit(0x00FF, 4) ?? false)
            let lines = String(decoding: raw, as: UTF16.self).split(whereSeparator: \.isNewline)
            letters.size = max(look.fixed(0x00C3) ?? 36, 1)
            var out = DeckText()
            out.fillsBox = true
            out.paragraphs = lines.map { DeckParagraph(runs: [DeckRun(text: String($0), style: letters)], align: .center) }
            return out
        }

        private func words(in box: Record, _ outline: [Words]) -> Words? {
            var all: [Words] = []
            for item in deck.records(box.body) {
                if item.kind == 0x0F9E {                                  // OutlineTextRefAtom
                    let index = Int(deck.stream.u32(item.body.lowerBound))
                    if outline.indices.contains(index) { all.append(outline[index]) }
                } else { deck.take(item, &all) }
            }
            return all.first
        }

        private func text(_ words: Words, _ look: Options) -> DeckText? {
            guard !words.text.isEmpty else { return nil }
            var out = DeckText()
            out.insets = (look.emu(0x0081) ?? 7.2, look.emu(0x0082) ?? 3.6, look.emu(0x0083) ?? 7.2, look.emu(0x0084) ?? 3.6)
            let anchor = look[0x0087] ?? 0
            out.anchor = switch anchor { case 1, 4: .middle; case 2, 5: .bottom; default: .top }
            out.wraps = (look[0x0085] ?? 0) != 2
            out.turn = switch look[0x0088] ?? 0 { case 1, 3, 5: .clockwise; case 2: .counterclockwise; default: .none }
            out.paragraphs = paragraphs(words)
            // A box without a width of its own stands around its middle.
            if !out.wraps, (3 ... 5).contains(anchor) { for i in out.paragraphs.indices { out.paragraphs[i].align = .center } }
            return out
        }

        private func levels(_ type: Int) -> [[Level]] {
            // Halves and quarters are made after the body, a centred title after
            // the title.
            let base = switch type { case 5, 7, 8: 1; case 6: 0; default: type }
            return [usual, base == type ? nil : styles[base], styles[type]].compactMap { $0 }
        }

        private func paragraphs(_ words: Words) -> [DeckParagraph] {
            let text = words.text, count = text.count, bases = levels(words.type)
            var ofParagraphs: [(end: Int, level: Int, style: ParagraphStyle)] = [], ofLetters: [(end: Int, style: LetterStyle)] = []
            if let range = words.style {
                var at = range.lowerBound, place = 0
                while place <= count, at + 10 <= range.upperBound {
                    place += Int(deck.stream.u32(at))
                    let level = Int(deck.stream.u16(at + 4))
                    at += 6
                    ofParagraphs.append((place, min(level, 4), deck.paragraphStyle(&at)))
                }
                place = 0
                while place <= count, at + 8 <= range.upperBound {
                    place += Int(deck.stream.u32(at))
                    at += 4
                    ofLetters.append((place, deck.letterStyle(&at)))
                }
            }
            let ruler = words.ruler.map(ruler) ?? [:]
            var out: [DeckParagraph] = [], start = 0
            while start <= count {
                let end = text[start...].firstIndex(of: 13) ?? count
                // The last paragraph has no sign of its own: one at the very end
                // stands before one more, that is empty.
                let own = ofParagraphs.first { start < $0.end }, level = own?.level ?? 0
                var style = ParagraphStyle(), letters = LetterStyle()
                for base in bases { for step in base.indices.prefix(level + 1).suffix(1) { merge(base[step], &style, &letters) } }
                if let margins = ruler[level] { (style.left, style.first) = (margins.left ?? style.left, margins.first ?? style.first) }
                if let own { merge((own.style, LetterStyle()), &style, &letters) }

                var paragraph = DeckParagraph(), at = start
                while at < end {
                    let run = ofLetters.first { at < $0.end }, stop = min(run?.end ?? end, end)
                    var look = letters, none = ParagraphStyle()
                    if let run { merge((ParagraphStyle(), run.style), &none, &look) }
                    let raw = (at ..< stop).flatMap { i -> [UInt16] in
                        if words.numbers.contains(i) { return Array(String(number).utf16) }
                        if words.others.contains(i) { return [] }
                        return text[i] == 11 ? [0x2028] : text[i] < 32 && text[i] != 9 ? [] : [text[i]]
                    }
                    if !raw.isEmpty { paragraph.runs += DeckRun.parts(String(decoding: raw, as: UTF16.self), self.letters(look), signs: look.signs.flatMap { fonts[$0] }) }
                    at = stop
                }
                var last = letters, none = ParagraphStyle()
                if let run = ofLetters.first(where: { end < $0.end }) ?? ofLetters.last { merge((ParagraphStyle(), run.style), &none, &last) }
                paragraph.endSize = Double(last.size ?? 18)
                finish(&paragraph, style, level)
                out.append(paragraph)
                start = end + 1
            }
            return out
        }

        private func merge(_ new: Level, _ style: inout ParagraphStyle, _ letters: inout LetterStyle) {
            let p = new.paragraph, c = new.letters
            style = ParagraphStyle(hasBullet: p.hasBullet ?? style.hasBullet, hasBulletFont: p.hasBulletFont ?? style.hasBulletFont, hasBulletColor: p.hasBulletColor ?? style.hasBulletColor,
                                   hasBulletSize: p.hasBulletSize ?? style.hasBulletSize, bullet: p.bullet ?? style.bullet, bulletFont: p.bulletFont ?? style.bulletFont, bulletSize: p.bulletSize ?? style.bulletSize,
                                   bulletColor: p.bulletColor ?? style.bulletColor, align: p.align ?? style.align, line: p.line ?? style.line, before: p.before ?? style.before, after: p.after ?? style.after,
                                   left: p.left ?? style.left, first: p.first ?? style.first, isRightToLeft: p.isRightToLeft ?? style.isRightToLeft)
            letters = LetterStyle(flags: letters.flags & ~c.known | c.flags & c.known, known: letters.known | c.known, font: c.font ?? letters.font, size: c.size ?? letters.size,
                                  color: c.color ?? letters.color, up: c.up ?? letters.up, signs: c.signs ?? letters.signs)
        }

        private func letters(_ style: LetterStyle) -> DeckLetters {
            var out = DeckLetters()
            out.font = style.font.flatMap { fonts[$0] } ?? "Arial"
            out.size = Double(style.size ?? 18)
            (out.isBold, out.isItalic, out.isUnderlined, out.hasShadow) = (style.flags & 1 != 0, style.flags & 2 != 0, style.flags & 4 != 0, style.flags & 16 != 0)
            out.color = style.color.flatMap { color($0, inText: true) } ?? scheme[1]
            out.baseline = Double(style.up ?? 0) / 100
            return out
        }

        private func finish(_ out: inout DeckParagraph, _ style: ParagraphStyle, _ level: Int) {
            /// Part of a line, or below zero units of the master.
            func space(_ value: Int?, _ usual: Double) -> DeckParagraph.Space { value.map { $0 >= 0 ? .lines(Double($0) / 100) : .points(BinaryDeck.points(-$0)) } ?? .lines(usual) }
            out.level = level
            out.align = switch style.align { case 1: .center; case 2: .right; case 3, 4, 5, 6: .justified; default: .left }
            (out.lineSpacing, out.before, out.after) = (space(style.line, 1), space(style.before, 0), space(style.after, 0))
            out.margin = BinaryDeck.points(style.left ?? 0)
            out.indent = BinaryDeck.points(style.first ?? 0) - out.margin
            out.isRightToLeft = style.isRightToLeft ?? false
            guard style.hasBullet == true else { return }
            out.bullet = .sign(style.bullet.flatMap { Unicode.Scalar($0) }.map { String($0) } ?? "•")
            if style.hasBulletFont == true { out.bulletFont = style.bulletFont.flatMap { fonts[$0] } }
            if style.hasBulletColor == true { out.bulletColor = style.bulletColor.flatMap { color($0, inText: true) } }
            if style.hasBulletSize == true, let size = style.bulletSize, size > 0 { out.bulletSize = Double(size) / 100 }
        }

        /// TextRulerAtom: margins of the levels in this box.
        private func ruler(_ range: Range<Int>) -> [Int: (left: Int?, first: Int?)] {
            let mask = deck.stream.u32(range.lowerBound)
            var at = range.lowerBound + 4, out: [Int: (left: Int?, first: Int?)] = [:]
            func has(_ bit: Int) -> Bool { mask >> bit & 1 == 1 }
            func next() -> Int { defer { at += 2 }; return deck.i16(at) }
            if has(1) { _ = next() }
            if has(0) { _ = next() }
            if has(2) { at += 4 * max(next(), 0) }
            for level in 0 ..< 5 {
                let left = has(3 + level) ? next() : nil, first = has(8 + level) ? next() : nil
                if left != nil || first != nil { out[level] = (left, first) }
            }
            return out
        }
    }
}
