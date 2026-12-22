//
//  BibleXMLReader.swift
//  TopPresenter
//
//  What reading a Bible from XML has in common whatever the vocabulary: a
//  stream of elements and words (a Bible is too big for a tree), a stack that
//  undoes at the end of an element what its start did, and one chapter builder.
//
//  The stack replaces a flag and a counter per element. Those had to be told
//  apart by name at every end tag, and got out of step on files that nest what
//  the code had not thought of: a note in a heading, a word in a quotation.
//

import Foundation

nonisolated class BibleXMLReader: NSObject, XMLParserDelegate {
    /// What an open element does to the words inside it.
    enum Effect {
        case none
        /// Not part of the text: a picture, a list of readings.
        case drop
        /// "woc", "add", "divineName", "quote".
        case style(String)
        case word(VerseStyle)
        /// Kept aside and handed to `captured` when the element ends.
        case capture
        /// What the element's end has to do.
        case then(() -> Void)
    }

    private var stack: [Effect] = []
    private var dropping = 0
    private var captures: [String] = []
    private var kinds: [String] = []
    private var words: [VerseStyle] = []

    var builder: BibleChapterBuilder?
    var chapters: [BibleImportChapter] = []
    var books: [BibleImportBook] = []

    // MARK: For the subclass

    /// Names without their prefix, lower case.
    func start(_ name: String, _ attributes: [String: String]) -> Effect { .none }
    /// Before the element's own effect is undone.
    func end(_ name: String) {}
    /// The text of an element whose effect was `.capture`.
    func captured(_ name: String, _ text: String) {}
    func finished() {}

    var isCapturing: Bool { !captures.isEmpty }

    /// Words of the verse being read, or of what is being kept aside.
    func words(_ text: String) {
        guard dropping == 0 else { return }
        if !captures.isEmpty { captures[captures.count - 1] += text; return }
        var style = words.last ?? .plain
        style.kind = VerseStyle.kind(of: kinds)
        builder?.append(text, style: style)
    }

    /// A line or a paragraph ends here: the words around it are two words.
    func lineBreak() {
        guard dropping == 0 else { return }
        if captures.isEmpty { builder?.space() } else { captures[captures.count - 1] += " " }
    }

    func openStyle(_ kind: String) { kinds.append(kind) }
    func closeStyle(_ kind: String) { if let last = kinds.lastIndex(of: kind) { kinds.remove(at: last) } }

    func finishChapter() {
        if let done = builder?.chapter() {
            // A chapter in two parts is one chapter.
            if let last = chapters.last, last.chapterNumber == done.chapterNumber {
                chapters[chapters.count - 1] = BibleImportChapter(
                    chapterNumber: last.chapterNumber, verses: last.verses + done.verses,
                    headings: [last.headings, done.headings].compactMap(\.self).flatMap(\.self).nilIfEmpty)
            } else {
                chapters.append(done)
            }
        }
        builder = nil
    }

    // MARK: Running

    /// Reads the file; what the parser refuses (a bare "&", a control
    /// character, a wrong encoding in the first line) is repaired once.
    func read(_ data: Data) throws {
        func run(_ data: Data) -> Error? {
            let parser = XMLParser(data: data)
            parser.delegate = self
            return parser.parse() ? nil : parser.parserError ?? BibleImportError.parsingFailed("XML")
        }
        guard let error = run(data) else { finished(); return }
        reset()
        guard let text = TextFileDecoding.decode(data), run(Data(XMLTree.repaired(text).utf8)) == nil else {
            throw BibleImportError.parsingFailed(error.localizedDescription)
        }
        finished()
    }

    func reset() {
        stack = []; dropping = 0; captures = []; kinds = []; words = []
        builder = nil; chapters = []; books = []
    }

    static func local(_ name: String) -> String {
        (name.split(separator: ":").last.map(String.init) ?? name).lowercased()
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        let effect = start(Self.local(name), attributes)
        switch effect {
        case .none, .then: break
        case .drop: dropping += 1
        case .style(let kind): kinds.append(kind)
        case .word(let style): words.append(style)
        case .capture: captures.append("")
        }
        stack.append(effect)
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let name = Self.local(name)
        end(name)
        switch stack.popLast() {
        case .drop: dropping -= 1
        case .style(let kind): closeStyle(kind)
        case .word: words.removeLast()
        case .capture:
            let text = captures.removeLast()
            if dropping == 0 { captured(name, text) }
        case .then(let undo): undo()
        case .some(.none), nil: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { words(string) }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { words(String(decoding: block, as: UTF8.self)) }
}

nonisolated extension Array {
    var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}
