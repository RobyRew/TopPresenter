//
//  XMLTree.swift
//  TopPresenter
//
//  A small XML file as a tree. For song files: a song is a few kilobytes, and
//  text with chords, comments and formatting mixed into it is read by walking
//  it, not by keeping a flag per element. Bibles are read as a stream.
//

import Foundation

nonisolated final class XMLTree {
    enum Node { case text(String), element(XMLTree) }

    /// Without the namespace prefix.
    let name: String
    private let attributes: [String: String]
    fileprivate(set) var children: [Node] = []

    fileprivate init(name: String, attributes: [String: String]) {
        self.name = Self.local(name)
        self.attributes = Dictionary(attributes.map { (Self.local($0.key), $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    private static func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }

    /// The value, nil when it is missing or empty. `lang` finds `xml:lang`.
    func attribute(_ name: String) -> String? {
        attributes[name].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    var elements: [XMLTree] { children.compactMap { if case .element(let element) = $0 { element } else { nil } } }
    func all(_ name: String) -> [XMLTree] { elements.filter { $0.name == name } }
    func first(_ name: String) -> XMLTree? { elements.first { $0.name == name } }

    /// All the text inside, untouched.
    var rawText: String {
        children.map { switch $0 { case .text(let text): text; case .element(let element): element.rawText } }.joined()
    }
    var text: String { rawText.trimmingCharacters(in: .whitespacesAndNewlines) }
    /// The text of a direct child, "" when there is none.
    func text(_ child: String) -> String { first(child)?.text ?? "" }

    // MARK: Reading

    /// Songs come from programs that write XML by gluing strings together: a
    /// bare "&" in "Bill & Gloria", a control character from a word processor,
    /// an encoding in the first line that is not the file's. What the parser
    /// refuses is repaired and read again before the file is.
    static func read(_ data: Data) throws -> XMLTree {
        do {
            return try parse(data)
        } catch {
            guard let text = TextFileDecoding.decode(data), let tree = try? parse(Data(repaired(text).utf8)) else { throw error }
            return tree
        }
    }

    private static func parse(_ data: Data) throws -> XMLTree {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else {
            throw SongImportError.parsingFailed(parser.parserError?.localizedDescription ?? "XML")
        }
        return root
    }

    static func repaired(_ text: String) -> String {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        // The text is handed over as UTF-8 now, whatever its first line says.
        if text.hasPrefix("<?xml"), let end = text.range(of: "?>") { text.removeSubrange(..<end.upperBound) }
        var out = String.UnicodeScalarView()
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            if scalar.value < 32, !["\n", "\r", "\t"].contains(scalar) { continue }
            out.append(scalar)
            guard scalar == "&" else { continue }
            let tail = scalars[(index + 1)..<min(index + 12, scalars.count)]
            let name = tail.prefix { $0 != ";" }
            let isEntity = name.count < tail.count && !name.isEmpty
                && name.allSatisfy { $0 == "#" || ($0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil)) }
            if !isEntity { out.append(contentsOf: "amp;".unicodeScalars) }
        }
        return String(out)
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: XMLTree?
        private var open: [XMLTree] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            let element = XMLTree(name: name, attributes: attributes)
            if let parent = open.last { parent.children.append(.element(element)) } else if root == nil { root = element }
            open.append(element)
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            _ = open.popLast()
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { open.last?.children.append(.text(string)) }
        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            if let text = String(data: block, encoding: .utf8) { open.last?.children.append(.text(text)) }
        }
    }
}
