//
//  PowerPointSongImporter.swift
//  TopPresenter
//
//  Songs kept as PowerPoint files. Reads the slides of either format into text
//  boxes; `SlideDeckSong` turns them into verses, a chorus and a play order.
//
//  .ppt   a compound file with binary records, see `BinaryPowerPoint`
//  .pptx  a zip with one XML file per slide
//
//  Everything is read in this process: a helper such as /usr/bin/ditto does
//  not inherit the sandbox's access to the file the user chose.
//

import Foundation

nonisolated final class PowerPointSongImporter: SongImporter {
    var format: SupportedSongFormat { .powerPoint }

    func parse(fileURL: URL) async throws -> sending SongImportResult {
        let data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        // Told from the content: a .pptx saved under the name .ppt is common.
        let deck: (title: String, slides: [[SlideTextBox]])
        if data.starts(with: [0x50, 0x4B]) {
            deck = try OpenXMLPresentation.read(data)
        } else {
            do {
                deck = ("", try BinaryPowerPoint.slides(in: data))
            } catch BinaryPowerPoint.ReadError.encrypted {
                throw SongImportError.invalidFormat(String(localized: "the presentation is protected with a password",
                                                           comment: "Import error"))
            } catch {
                throw SongImportError.invalidFormat(String(localized: "not a PowerPoint presentation", comment: "Import error"))
            }
        }
        guard let song = SlideDeckSong.result(fileName: fileURL.deletingPathExtension().lastPathComponent,
                                              documentTitle: deck.title, slides: deck.slides) else {
            throw SongImportError.noSongsFound
        }
        return song
    }
}

// MARK: - .pptx

nonisolated enum OpenXMLPresentation {
    static func read(_ data: Data) throws -> (title: String, slides: [[SlideTextBox]]) {
        let zip = try ZipArchiveReader(data: data)
        func file(_ name: String) -> Data? { zip.entry(named: name).flatMap { try? zip.extract($0) } }

        let slides = order(presentation: file("ppt/presentation.xml"), relations: file("ppt/_rels/presentation.xml.rels"),
                           names: zip.entries.map(\.name))
            .compactMap(file)
            .compactMap { SlideReader.boxes(in: $0) }
        guard !slides.isEmpty else { throw SongImportError.noSongsFound }
        let title = file("docProps/core.xml").map { ElementReader.text(of: "title", in: $0) } ?? ""
        return (title, slides)
    }

    /// The slides in the order they are shown. The number in a slide's file
    /// name is the order it was MADE in, and is only used when the list of the
    /// presentation cannot be read.
    private static func order(presentation: Data?, relations: Data?, names: [String]) -> [String] {
        if let presentation, let relations {
            let targets = Dictionary(ElementReader.attributes(of: "Relationship", in: relations).compactMap { item in
                item["Id"].flatMap { id in item["Target"].map { (id, $0) } }
            }, uniquingKeysWith: { first, _ in first })
            let listed = ElementReader.attributes(of: "sldId", in: presentation)
                .compactMap { $0["r:id"].flatMap { targets[$0] } }
                .map { $0.hasPrefix("/") ? String($0.dropFirst()) : "ppt/" + $0 }
            if !listed.isEmpty, listed.allSatisfy(names.contains) { return listed }
        }
        func number(_ name: String) -> Int { Int(name.filter(\.isNumber)) ?? 0 }
        return names.filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }
            .sorted { number($0) < number($1) }
    }

    /// The part of an element's name after the namespace prefix.
    fileprivate static func local(_ name: String) -> Substring { name.split(separator: ":").last ?? "" }

    /// Collects one kind of element from a small XML file.
    private final class ElementReader: NSObject, XMLParserDelegate {
        private let wanted: String
        private var found: [[String: String]] = []
        private var text = "", inside = false

        private init(_ wanted: String) { self.wanted = wanted }

        private static func read(_ element: String, _ data: Data) -> ElementReader {
            let reader = ElementReader(element)
            let parser = XMLParser(data: data)
            parser.delegate = reader
            parser.parse()
            return reader
        }
        static func attributes(of element: String, in data: Data) -> [[String: String]] { read(element, data).found }
        static func text(of element: String, in data: Data) -> String {
            read(element, data).text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            guard local(name) == wanted else { return }
            inside = true
            found.append(attributes)
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if local(name) == wanted { inside = false }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if inside { text += string } }
    }

    /// The text boxes of one slide.
    final class SlideReader: NSObject, XMLParserDelegate {
        private var boxes: [SlideTextBox] = []
        private var hidden = false
        private var skipped = false             // slide number, date, footer
        private var role = SlideTextBox.Role.other
        private var top: Int?
        private var lines: [String] = []
        private var line = ""
        private var inText = false
        private var depth = 0                   // of nested `sp`
        /// Alternate content repeats a shape for older programs.
        private var inFallback = false

        /// nil for a slide that is hidden in the show.
        static func boxes(in data: Data) -> [SlideTextBox]? {
            let reader = SlideReader()
            let parser = XMLParser(data: data)
            parser.delegate = reader
            parser.parse()
            return reader.hidden ? nil : reader.boxes
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            switch OpenXMLPresentation.local(name) {
            case "Fallback": inFallback = true
            case "sld": hidden = attributes["show"].map { $0 == "0" || $0 == "false" } ?? false
            case "sp", "graphicFrame":
                depth += 1
                guard depth == 1 else { return }
                (skipped, role, top, lines, line) = (false, .other, nil, [], "")
            case "ph":
                switch attributes["type"] ?? "body" {
                case "title", "ctrTitle": role = .title
                case "sldNum", "dt", "ftr", "hdr": skipped = true
                default: role = .body
                }
            case "off": if top == nil { top = attributes["y"].flatMap(Int.init) }
            case "br": lines.append(line); line = ""
            case "t": inText = true
            default: break
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch OpenXMLPresentation.local(name) {
            case "Fallback": inFallback = false
            case "t": inText = false
            case "p": lines.append(line); line = ""
            case "sp", "graphicFrame":
                depth -= 1
                guard depth == 0, !skipped, !inFallback,
                      lines.contains(where: { !$0.allSatisfy(\.isWhitespace) }) else { return }
                boxes.append(SlideTextBox(role: role, top: top ?? 0, lines: lines))
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { line += string } }
    }
}
