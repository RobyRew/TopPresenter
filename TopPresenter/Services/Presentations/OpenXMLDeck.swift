//
//  OpenXMLDeck.swift
//  TopPresenter
//
//  A .pptx as it is drawn. A slide says only what is its own: the rest comes
//  from its layout, the master and the theme, and is looked up here.
//

import CoreGraphics
import Foundation

/// An element of an XML file, by its name without the prefix.
nonisolated final class DeckNode {
    let name: String
    let attributes: [String: String]
    fileprivate(set) var children: [DeckNode] = []
    fileprivate(set) var text = ""

    fileprivate init(_ name: String, _ attributes: [String: String]) { (self.name, self.attributes) = (name, attributes) }

    subscript(name: String) -> DeckNode? { children.first { $0.name == name } }
    subscript(path: String...) -> DeckNode? { path.reduce(Optional(self)) { $0?[$1] } }
    func all(_ name: String) -> [DeckNode] { children.filter { $0.name == name } }
    /// Itself and all that is in it.
    func every(_ name: String) -> [DeckNode] { (self.name == name ? [self] : []) + children.flatMap { $0.every(name) } }
    /// Never more than a whole number holds, and never one that is none: the sums
    /// and conversions behind it end the app over those.
    func number(_ name: String) -> Double? { attributes[name].flatMap(Self.number) }
    static func number(_ text: String) -> Double? { Double(text).flatMap { $0.isNaN ? nil : min(max($0, -1e9), 1e9) } }
    static func number(_ text: Substring) -> Double? { number(String(text)) }
    /// Of a shape. They go up to four billion: cut at the limit above, all large
    /// ones were the same shape for a click.
    func id(_ name: String) -> Int? { attributes[name].flatMap { Int($0) } }
    func bool(_ name: String) -> Bool? { attributes[name].map { $0 == "1" || $0 == "true" || $0 == "on" } }
    /// 914,400 to the inch.
    func points(_ name: String) -> Double? { number(name).map { $0 / 12_700 } }

    static func read(_ data: Data) -> DeckNode? {
        let reader = Reader(), parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.root
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var root: DeckNode?
        private var open: [DeckNode] = []

        private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            // Deeper than any presentation, and what a made-up file would use
            // to run the stack out.
            guard open.count < 400 else { return parser.abortParsing() }
            // "id" and "r:id" are not the same.
            let node = DeckNode(local(name), attributes)
            if let parent = open.last { parent.children.append(node) } else { root = node }
            open.append(node)
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { _ = open.popLast() }
        func parser(_ parser: XMLParser, foundCharacters string: String) { open.last?.text += string }
    }
}

nonisolated struct OpenXMLDeck {
    private let zip: ZipArchiveReader
    private let pictures = Pictures()

    /// One for all slides that show it. nil: nothing here draws it.
    private final class Pictures {
        var known: [String: DeckBytes?] = [:]
    }

    private func picture(_ path: String) -> DeckBytes? {
        if let known = pictures.known[path] { return known }
        guard let entry = zip.entry(named: path) else { return nil }
        let zip = zip, isDrawing = ["emf", "wmf"].contains((path as NSString).pathExtension.lowercased())
        let read: @Sendable () -> Data? = { (try? zip.extract(entry)).flatMap { isDrawing ? MetafilePicture.bitmap(in: $0) : $0 } }
        let bytes = isDrawing && read() == nil ? nil : DeckBytes(read)
        pictures.known[path] = .some(bytes)
        return bytes
    }

    static func read(_ data: Data) throws -> Deck {
        let zip = try ZipArchiveReader(data: data)
        return try OpenXMLDeck(zip: zip).deck()
    }

    private init(zip: ZipArchiveReader) { self.zip = zip }

    // MARK: - Files

    /// A file of the presentation, and what its relations point to.
    private struct Part {
        var path: String
        var root: DeckNode
        var relations: [String: (kind: String, target: String)]

        func target(_ kind: String) -> String? { relations.values.first { $0.kind == kind }?.target }
    }

    private func file(_ path: String) -> Data? { zip.entry(named: path).flatMap { try? zip.extract($0) } }

    private func part(_ path: String) -> Part? {
        guard let root = file(path).flatMap(DeckNode.read) else { return nil }
        let folder = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        var relations: [String: (String, String)] = [:]
        for item in file(folder + "/_rels/" + name + ".rels").flatMap(DeckNode.read)?.all("Relationship") ?? [] {
            guard let id = item.attributes["Id"], let target = item.attributes["Target"], item.attributes["TargetMode"] != "External" else { continue }
            relations[id] = ((item.attributes["Type"] ?? "").split(separator: "/").last.map(String.init) ?? "", Self.path(target, from: folder))
        }
        return Part(path: path, root: root, relations: relations)
    }

    private static func path(_ target: String, from folder: String) -> String {
        guard !target.hasPrefix("/") else { return String(target.dropFirst()) }
        var out = folder.split(separator: "/")
        for piece in target.split(separator: "/") where piece != "." { if piece == ".." { _ = out.popLast() } else { out.append(piece) } }
        return out.joined(separator: "/")
    }

    // MARK: - The presentation

    private func deck() throws -> Deck {
        // Without the list of its slides they are in the order they were made in.
        let main = part("ppt/presentation.xml") ?? Part(path: "ppt/presentation.xml", root: DeckNode("presentation", [:]), relations: [:])
        var deck = Deck()
        if let size = main.root["sldSz"], let width = size.points("cx"), let height = size.points("cy"), width > 1, height > 1 { deck.size = Deck.size(width, height) }
        var known: [String: Part] = [:]
        func shared(_ path: String?) -> Part? {
            guard let path else { return nil }
            if known[path] == nil { known[path] = part(path) }
            return known[path]
        }
        func number(_ name: String) -> Int { Int((name as NSString).lastPathComponent.filter(\.isNumber)) ?? 0 }
        let listed = (main.root["sldIdLst"]?.all("sldId") ?? []).compactMap { item in item.attributes["r:id"].flatMap { main.relations[$0]?.target } }
        let paths = !listed.isEmpty ? listed : zip.entries.map(\.name).filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }.sorted { number($0) < number($1) }
        let tables = main.target("tableStyles").flatMap(file).flatMap(DeckNode.read)?.all("tblStyle") ?? []
        let ofTables = Dictionary(tables.compactMap { style in style.attributes["styleId"].map { ($0, style) } }, uniquingKeysWith: { first, _ in first })
        for path in paths {
            guard let slide = part(path), slide.root.bool("show") != false else { continue }
            let layout = shared(slide.target("slideLayout")), master = shared(layout?.target("slideMaster"))
            let reader = SlideReader(deck: self, size: deck.size, slide: slide, layout: layout, master: master, theme: shared(master?.target("theme")), main: main, tables: ofTables)
            var made = reader.read()
            if let notes = slide.target("notesSlide").flatMap(part) { made.notes = Self.notes(notes.root) }
            deck.slides.append(made)
        }
        guard !deck.slides.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        deck.title = file("docProps/core.xml").flatMap(DeckNode.read)?["title"]?.text ?? ""
        return deck
    }

    private static func notes(_ root: DeckNode) -> String {
        root.every("sp").filter { $0["nvSpPr", "nvPr", "ph"]?.attributes["type"] == "body" }
            .flatMap { $0["txBody"]?.all("p") ?? [] }
            .map { $0.children.map { $0.name == "br" ? "\n" : $0["t"]?.text ?? "" }.joined() }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - A slide

    private struct SlideReader {
        let deck: OpenXMLDeck
        let size: CGSize
        let slide: Part
        let layout: Part?
        let master: Part?
        let theme: Part?
        let main: Part
        let tables: [String: DeckNode]
        private let scheme: [String: DeckNode]
        private let names: [String: String]

        init(deck: OpenXMLDeck, size: CGSize, slide: Part, layout: Part?, master: Part?, theme: Part?, main: Part, tables: [String: DeckNode]) {
            (self.deck, self.size, self.slide, self.layout, self.master, self.theme, self.main, self.tables) = (deck, size, slide, layout, master, theme, main, tables)
            scheme = Dictionary((theme?.root["themeElements", "clrScheme"]?.children ?? []).compactMap { item in item.children.first.map { (item.name, $0) } }, uniquingKeysWith: { first, _ in first })
            // The master says which colour of the theme is the background, and a
            // slide can say otherwise.
            let own = slide.root["clrMapOvr", "overrideClrMapping"] ?? layout?.root["clrMapOvr", "overrideClrMapping"] ?? master?.root["clrMap"]
            names = own?.attributes ?? ["bg1": "lt1", "tx1": "dk1", "bg2": "lt2", "tx2": "dk2"]
        }

        func read() -> DeckSlide {
            var out = DeckSlide()
            for part in [slide, layout, master].compactMap({ $0 }) {
                guard let own = part.root["cSld", "bg"] else { continue }
                if let known = background(own, part) { out.background = known }
                break
            }
            // A slide can leave out what is on its layout and its master.
            if slide.root.bool("showMasterSp") != false {
                if let master, layout?.root.bool("showMasterSp") != false { shapes(master, isOwn: false, &out.shapes) }
                if let layout { shapes(layout, isOwn: false, &out.shapes) }
            }
            let first = out.shapes.count
            shapes(slide, isOwn: true, &out.shapes)
            // Numbers are only the slide's own.
            for index in 0 ..< first { out.shapes[index].id = -1 - index }
            out.builds = builds()
            for relation in slide.relations.values {
                switch relation.kind {
                case "chart", "chartEx": out.leftOut.insert(.charts)
                case "video": out.leftOut.insert(.films)
                case "audio": out.leftOut.insert(.sounds)
                default: break
                }
            }
            if out.shapes.contains(where: \.lacksPicture) { out.leftOut.insert(.drawings) }
            return out
        }

        private func shapes(_ part: Part, isOwn: Bool, _ out: inout [DeckShape]) {
            guard let tree = part.root["cSld", "spTree"] else { return }
            for node in tree.children { add(node, part, isOwn: isOwn, .identity, turned: 0, groupFill: nil, &out) }
        }

        // MARK: Shapes

        private func add(_ node: DeckNode, _ part: Part, isOwn: Bool, _ place: CGAffineTransform, turned: Double, groupFill: DeckFill?, _ out: inout [DeckShape]) {
            switch node.name {
            case "AlternateContent":
                // What newer programs draw is described for older ones as well.
                let chosen = node["Choice"].flatMap { $0.children.contains { ["sp", "pic", "grpSp", "cxnSp"].contains($0.name) } ? $0 : nil } ?? node["Fallback"]
                for child in chosen?.children ?? [] { add(child, part, isOwn: isOwn, place, turned: turned, groupFill: groupFill, &out) }
            case "grpSp":
                guard node["nvGrpSpPr", "cNvPr"]?.bool("hidden") != true else { return }
                guard let form = node["grpSpPr", "xfrm"], let own = frame(form) else {
                    for child in node.children { add(child, part, isOwn: isOwn, place, turned: turned, groupFill: groupFill, &out) }
                    return
                }
                let corner = form["chOff"], extent = form["chExt"]
                let left: Double = corner?.points("x") ?? Double(own.minX), top: Double = corner?.points("y") ?? Double(own.minY)
                let wide: Double = extent?.points("cx") ?? Double(own.width), high: Double = extent?.points("cy") ?? Double(own.height)
                let inner = CGRect(x: left, y: top, width: wide, height: high)
                let angle = (form.number("rot") ?? 0) / 60_000
                var step = CGAffineTransform(translationX: own.midX, y: own.midY).rotated(by: angle * .pi / 180)
                step = step.scaledBy(x: form.bool("flipH") == true ? -1 : 1, y: form.bool("flipV") == true ? -1 : 1)
                step = step.scaledBy(x: inner.width > 0 ? own.width / inner.width : 1, y: inner.height > 0 ? own.height / inner.height : 1).translatedBy(x: -inner.midX, y: -inner.midY)
                let filling = node["grpSpPr"].flatMap { fill($0, part) }
                let id = node["nvGrpSpPr", "cNvPr"]?.id("id"), first = out.count
                for child in node.children { add(child, part, isOwn: isOwn, step.concatenating(place), turned: turned + angle, groupFill: filling ?? groupFill, &out) }
                // Clicks are told of the group.
                if let id { for index in first ..< out.count { out[index].id = id } }
            case "sp", "cxnSp", "pic":
                let facts = node["nvSpPr"] ?? node["nvPicPr"] ?? node["nvCxnSpPr"], holder = facts?["nvPr", "ph"]
                // A master's boxes for words are only forms for those of a slide.
                guard isOwn || holder == nil, facts?["cNvPr"]?.bool("hidden") != true else { return }
                if var shape = shape(node, part, holder, facts, place, turned, groupFill) { shape.isOwn = isOwn; out.append(shape) }
            case "graphicFrame":
                guard node["nvGraphicFramePr", "cNvPr"]?.bool("hidden") != true, let own = node["xfrm"].flatMap(frame) else { return }
                let id = node["nvGraphicFramePr", "cNvPr"]?.id("id") ?? 0, data = node["graphic", "graphicData"]
                if let table = data?["tbl"] { self.table(table, own.applying(place), id, part, &out) }
                else if let picture = data?.every("pic").first { add(picture, part, isOwn: isOwn, place, turned: turned, groupFill: nil, &out) }
                else if let drawing = part.relations.values.first(where: { $0.kind == "diagramDrawing" })?.target.isEmpty == false ? diagram(data, part) : nil {
                    let step = CGAffineTransform(translationX: own.minX, y: own.minY).concatenating(place), first = out.count
                    for child in drawing.root["spTree"]?.children ?? [] { add(child, drawing, isOwn: true, step, turned: turned, groupFill: nil, &out) }
                    for index in first ..< out.count { out[index].id = id }
                }
            default: break
            }
        }

        /// What PowerPoint drew of a diagram, kept beside its description.
        private func diagram(_ data: DeckNode?, _ part: Part) -> Part? {
            let all = part.relations.values.filter { $0.kind == "diagramDrawing" }.map(\.target)
            guard let source = data?["relIds"]?.attributes["r:dm"].flatMap({ part.relations[$0]?.target }) else { return all.first.flatMap(deck.part) }
            // data3.xml and drawing3.xml belong together.
            let number = (source as NSString).lastPathComponent.filter(\.isNumber)
            return (all.first { ($0 as NSString).lastPathComponent.filter(\.isNumber) == number } ?? all.first).flatMap(deck.part)
        }

        private func frame(_ form: DeckNode) -> CGRect? {
            guard let x = form["off"]?.points("x"), let y = form["off"]?.points("y"), let width = form["ext"]?.points("cx"), let height = form["ext"]?.points("cy") else { return nil }
            return CGRect(x: x, y: y, width: width, height: height)
        }

        private func role(_ holder: DeckNode?) -> DeckShape.Role {
            guard let holder else { return .other }
            switch holder.attributes["type"] ?? "body" {
            case "title", "ctrTitle": return .title
            case "dt", "ftr", "hdr", "sldNum": return .margin
            case "body", "subTitle", "obj": return .words
            default: return .other
            }
        }

        /// Where a box goes of which the file does not say it.
        private func usual(_ role: DeckShape.Role) -> CGRect {
            let top = role == .title ? 0.05 : 0.28, height = role == .title ? 0.2 : 0.64
            return CGRect(x: size.width * 0.05, y: size.height * top, width: size.width * 0.9, height: size.height * height)
        }

        /// The boxes of the layout and of the master a slide's box is made after.
        private func forms(_ holder: DeckNode?) -> [DeckNode] {
            guard let holder else { return [] }
            func kind(_ node: DeckNode) -> String { let kind = node.attributes["type"] ?? "body"; return kind == "ctrTitle" ? "title" : kind == "subTitle" || kind == "obj" ? "body" : kind }
            func find(_ part: Part?, _ matches: (DeckNode) -> Bool) -> DeckNode? {
                part?.root["cSld", "spTree"]?.every("sp").first { $0["nvSpPr", "nvPr", "ph"].map(matches) == true }
            }
            let index = holder.attributes["idx"], own = kind(holder)
            let inLayout = index.flatMap { index in find(layout) { $0.attributes["idx"] == index } } ?? find(layout) { kind($0) == own }
            let above = inLayout?["nvSpPr", "nvPr", "ph"].map(kind) ?? own
            return [inLayout, find(master) { kind($0) == above }].compactMap { $0 }
        }

        private func shape(_ node: DeckNode, _ part: Part, _ holder: DeckNode?, _ facts: DeckNode?, _ place: CGAffineTransform, _ turned: Double, _ groupFill: DeckFill?) -> DeckShape? {
            let forms = forms(holder), looks = ([node] + forms).compactMap { $0["spPr"] }
            var shape = DeckShape()
            shape.id = facts?["cNvPr"]?.id("id") ?? 0
            shape.role = role(holder)
            let form = looks.lazy.compactMap { $0["xfrm"] }.first { frame($0) != nil } ?? node["txXfrm"]
            // Words whose layout is missing are still words of the slide.
            guard let own = form.flatMap(frame) ?? (node["txBody"] == nil ? nil : usual(shape.role)) else { return nil }
            let middle = CGPoint(x: own.midX, y: own.midY).applying(place)
            // A group makes its shapes larger or smaller; turned shapes keep
            // their sides.
            let wide = hypot(place.a, place.b), high = hypot(place.c, place.d)
            shape.frame = CGRect(x: middle.x - own.width * wide / 2, y: middle.y - own.height * high / 2, width: own.width * wide, height: own.height * high)
            shape.rotation = (form?.number("rot") ?? 0) / 60_000 + turned
            shape.flipsHorizontally = form?.bool("flipH") == true
            shape.flipsVertically = form?.bool("flipV") == true

            for look in looks {
                if let name = look["prstGeom"]?.attributes["prst"] {
                    let handles = (look["prstGeom", "avLst"]?.all("gd") ?? []).compactMap { guide in
                        guide.attributes["name"].flatMap { name in guide.attributes["fmla"]?.split(separator: " ").last.flatMap { DeckNode.number($0) }.map { (name, $0 / 100_000) } }
                    }
                    shape.outline = .preset(name, Dictionary(handles, uniquingKeysWith: { first, _ in first }))
                    break
                }
                if let own = look["custGeom"], let path = DeckPaths.read(own) { shape.outline = .path(path); break }
            }
            let style = node["style"]
            shape.fill = looks.lazy.compactMap { fill($0, part, group: groupFill) }.first ?? style?["fillRef"].flatMap { fillOfTheme($0, "fillStyleLst") } ?? .none
            shape.line = line(looks.compactMap { $0["ln"] }, style?["lnRef"], part)
            if let effect = looks.lazy.compactMap({ $0["effectLst"] }).first { shape.shadow = effect["outerShdw"].map { shadow($0) } }
            if node.name == "pic" || node["blipFill"] != nil { shape.picture = node["blipFill"].flatMap { picture($0, part) } }
            shape.lacksPicture = shape.picture == nil && node["blipFill", "blip"]?.attributes["r:embed"].flatMap { part.relations[$0] }.map { deck.picture($0.target) == nil } == true
            if node.name == "cxnSp", case .preset("rect", _) = shape.outline { shape.outline = .preset("line", [:]) }
            if let body = node["txBody"] { shape.text = text(body, holder, forms, style?["fontRef"], part) }
            return shape
        }

        private func shadow(_ node: DeckNode) -> DeckShadow {
            let far = node.points("dist") ?? 0, angle = (node.number("dir") ?? 0) / 60_000 * .pi / 180
            return DeckShadow(color: color(node.children.first) ?? DeckColor(alpha: 0.4), blur: node.points("blurRad") ?? 0, offset: CGSize(width: cos(angle) * far, height: sin(angle) * far))
        }

        // MARK: Colours

        private static let presets: [String: String] = ["black": "000000", "white": "FFFFFF", "red": "FF0000", "green": "008000", "blue": "0000FF", "yellow": "FFFF00", "gray": "808080", "grey": "808080",
                                                        "orange": "FFA500", "purple": "800080", "cyan": "00FFFF", "magenta": "FF00FF", "navy": "000080", "maroon": "800000", "silver": "C0C0C0", "lime": "00FF00"]

        /// - Parameter own: what "the colour of the shape" is, in a theme.
        private func color(_ node: DeckNode?, own: DeckColor? = nil) -> DeckColor? {
            guard let node else { return nil }
            var base: DeckColor?
            switch node.name {
            case "srgbClr": base = node.attributes["val"].flatMap(DeckColor.init)
            case "sysClr": base = node.attributes["lastClr"].flatMap(DeckColor.init) ?? (node.attributes["val"] == "window" ? .white : .black)
            case "prstClr": base = node.attributes["val"].flatMap { Self.presets[$0] }.flatMap(DeckColor.init) ?? .black
            case "scrgbClr":
                func part(_ name: String) -> Double { DeckColor.shown((node.number(name) ?? 0) / 100_000) }
                base = DeckColor(red: part("r"), green: part("g"), blue: part("b"))
            case "hslClr":
                var new = DeckColor()
                new.hsl = ((node.number("hue") ?? 0) / 21_600_000, (node.number("sat") ?? 0) / 100_000, (node.number("lum") ?? 0) / 100_000)
                base = new
            case "schemeClr":
                let name = node.attributes["val"] ?? ""
                base = name == "phClr" ? own : color(scheme[names[name] ?? name])
            default: return color(node.children.first { $0.name.hasSuffix("Clr") }, own: own)
            }
            guard var out = base else { return nil }
            // What PowerPoint wrote of a colour of an old .ppt is meant by the
            // numbers.
            var isByNumbers = false
            for change in node.children {
                if change.name == "gamma" || change.name == "invGamma" { isByNumbers = change.name == "gamma" }
                guard let value = change.number("val").map({ $0 / 100_000 }) else { continue }
                switch change.name {
                case "alpha": out.alpha = value
                case "alphaMod": out.alpha *= value
                case "hueMod": out.hsl.h *= value
                // In 60,000 parts of a degree.
                case "hueOff": out.hsl.h += value * 100_000 / 21_600_000
                case "lumMod": out.hsl.l *= value
                case "lumOff": out.hsl.l += value
                case "satMod": out.hsl.s *= value
                case "satOff": out.hsl.s += value
                case "tint", "shade":
                    let part = min(max(0, value), 1), other = change.name == "tint" ? DeckColor.white : .black
                    out = isByNumbers ? out.mixed(part, with: other) : out.mixedAsLight(part, with: other)
                default: break
                }
            }
            return out.limited
        }

        private func fill(_ node: DeckNode, _ part: Part?, own: DeckColor? = nil, group: DeckFill? = nil) -> DeckFill? {
            for item in node.children {
                switch item.name {
                case "noFill": return DeckFill.none
                case "solidFill": return color(item, own: own).map(DeckFill.color)
                case "gradFill":
                    let stops = (item["gsLst"]?.all("gs") ?? []).compactMap { stop in color(stop, own: own).map { DeckFill.Stop(color: $0, at: (stop.number("pos") ?? 0) / 100_000) } }.sorted { $0.at < $1.at }
                    guard let first = stops.first else { continue }
                    if stops.count == 1 { return .color(first.color) }
                    // From the middle outwards the first stop is the middle.
                    return .gradient(stops, angle: item["path"] == nil ? (item["lin"]?.number("ang") ?? 0) / 60_000 : nil)
                case "blipFill": return part.flatMap { picture(item, $0, own: own) }.map(DeckFill.picture)
                case "pattFill": return (color(item["bgClr"], own: own) ?? color(item["fgClr"], own: own)).map(DeckFill.color)
                case "grpFill": return group ?? DeckFill.none
                default: continue
                }
            }
            return nil
        }

        private func picture(_ node: DeckNode, _ part: Part, own: DeckColor? = nil) -> DeckPicture? {
            guard let blip = node["blip"], let path = (blip.attributes["r:embed"]).flatMap({ part.relations[$0]?.target }), let bytes = deck.picture(path) else { return nil }
            var picture = DeckPicture(bytes)
            for change in blip.children {
                switch change.name {
                case "grayscl": picture.changes.append(.gray)
                case "duotone": if change.children.count == 2, let dark = color(change.children[0], own: own), let light = color(change.children[1], own: own) { picture.changes.append(.between(dark, light)) }
                case "clrChange": if let clear = color(change["clrFrom"]), color(change["clrTo"])?.alpha == 0 { picture.changes.append(.without(clear)) }
                // Brightness counts half: 100 % makes black to white together
                // with no contrast at all.
                case "biLevel": picture.changes.append(.split((change.number("thresh") ?? 50_000) / 100_000))
                case "lum": picture.changes.append(.light(brighter: (change.number("bright") ?? 0) / 200_000, contrast: (change.number("contrast") ?? 0) / 100_000))
                default: break
                }
            }
            if let crop = node["srcRect"] { picture.crop = ((crop.number("l") ?? 0) / 100_000, (crop.number("t") ?? 0) / 100_000, (crop.number("r") ?? 0) / 100_000, (crop.number("b") ?? 0) / 100_000) }
            // Stretched over a smaller or a larger place than the shape.
            if let over = node["stretch", "fillRect"] {
                let (l, t, r, b) = ((over.number("l") ?? 0) / 100_000, (over.number("t") ?? 0) / 100_000, (over.number("r") ?? 0) / 100_000, (over.number("b") ?? 0) / 100_000)
                if (l, t, r, b) != (0, 0, 0, 0), picture.crop == (0, 0, 0, 0), l < 0.99, t < 0.99, 1 - l - r > 0.01, 1 - t - b > 0.01 {
                    picture.crop = (-l / (1 - l - r), -t / (1 - t - b), -r / (1 - l - r), -b / (1 - t - b))
                }
            }
            picture.isTiled = node["tile"] != nil
            picture.opacity = (blip["alphaModFix"]?.number("amt") ?? 100_000) / 100_000
            return picture
        }

        private func fillOfTheme(_ reference: DeckNode, _ list: String) -> DeckFill? {
            guard let index = reference.number("idx").map(Int.init), index > 0 else { return nil }
            let own = color(reference)
            let node = index > 1000 ? theme?.root["themeElements", "fmtScheme", "bgFillStyleLst"]?.children.dropFirst(index - 1001).first : theme?.root["themeElements", "fmtScheme", list]?.children.dropFirst(index - 1).first
            guard let node else { return own.map(DeckFill.color) }
            let holder = DeckNode("", [:])
            holder.add(node)
            return fill(holder, theme, own: own) ?? own.map(DeckFill.color)
        }

        private func background(_ node: DeckNode, _ part: Part) -> DeckFill? {
            if let own = node["bgPr"] { return fill(own, part) }
            return node["bgRef"].flatMap { fillOfTheme($0, "bgFillStyleLst") }
        }

        private func line(_ own: [DeckNode], _ reference: DeckNode?, _ part: Part) -> DeckLine? {
            let index = reference?.number("idx").map(Int.init) ?? 0, usual = index > 0 ? theme?.root["themeElements", "fmtScheme", "lnStyleLst"]?.children.dropFirst(index - 1).first : nil
            let tint = reference.flatMap { color($0) }, all = own + [usual].compactMap { $0 }
            guard !all.isEmpty else { return nil }
            var line = DeckLine()
            guard let paint = all.lazy.compactMap({ fill($0, part, own: tint) }).first else { return nil }
            switch paint {
            case .none, .picture: return nil
            case .color(let color): line.color = color
            case .gradient(let stops, _): line.color = stops[0].color
            }
            line.width = all.lazy.compactMap { $0.points("w") }.first ?? 0.75
            switch all.lazy.compactMap({ $0["prstDash"]?.attributes["val"] }).first {
            case "dot", "sysDot": line.dash = .dots
            case "dash", "sysDash": line.dash = .dashes
            case "lgDash": line.dash = .longDashes
            case "dashDot", "lgDashDot", "sysDashDot", "lgDashDotDot", "sysDashDotDot": line.dash = .dashDot
            default: break
            }
            func hasArrow(_ name: String) -> Bool { all.lazy.compactMap { $0[name]?.attributes["type"] }.first.map { $0 != "none" } ?? false }
            (line.startsWithArrow, line.endsWithArrow) = (hasArrow("headEnd"), hasArrow("tailEnd"))
            return line
        }

        // MARK: Words

        /// - Parameter letters: what the style of a table does to them.
        private func text(_ body: DeckNode, _ holder: DeckNode?, _ forms: [DeckNode], _ font: DeckNode?, _ part: Part, letters: (inout DeckLetters) -> Void = { _ in }) -> DeckText {
            var out = DeckText()
            let boxes = [body["bodyPr"]].compactMap { $0 } + forms.compactMap { $0["txBody", "bodyPr"] }
            func value(_ name: String) -> String? { boxes.lazy.compactMap { $0.attributes[name] }.first }
            func inset(_ name: String, _ usual: Double) -> Double { value(name).flatMap(DeckNode.number).map { $0 / 12_700 } ?? usual }
            out.insets = (inset("lIns", 7.2), inset("tIns", 3.6), inset("rIns", 7.2), inset("bIns", 3.6))
            out.anchor = switch value("anchor") { case "ctr": .middle; case "b": .bottom; default: .top }
            out.wraps = value("wrap") != "none"
            out.turn = switch value("vert") { case "vert", "eaVert", "wordArtVert": .clockwise; case "vert270": .counterclockwise; default: .none }
            out.rotation = value("rot").flatMap(DeckNode.number).map { $0 / 60_000 } ?? 0
            if let fit = boxes.lazy.compactMap({ box in box.children.first { ["normAutofit", "spAutoFit", "noAutofit"].contains($0.name) } }).first, fit.name == "normAutofit" {
                (out.scale, out.lineReduction, out.shrinks) = ((fit.number("fontScale") ?? 100_000) / 100_000, (fit.number("lnSpcReduction") ?? 0) / 100_000, true)
            }

            if let form = body["bodyPr", "prstTxWarp"]?.attributes["prst"], form != "textNoShape" { out.fillsBox = true }

            // From what counts least to what counts most.
            let kind = holder?.attributes["type"] ?? (holder == nil ? "" : "body")
            let ofMaster = master?.root["txStyles"]?[holder == nil || ["dt", "ftr", "sldNum"].contains(kind) ? "otherStyle" : ["title", "ctrTitle"].contains(kind) ? "titleStyle" : "bodyStyle"]
            let styles = [holder == nil ? nil : ofMaster].compactMap { $0 } + forms.reversed().compactMap { $0["txBody", "lstStyle"] } + [body["lstStyle"]].compactMap { $0 }
            let tint = font.flatMap { color($0) }
            let usual = holder == nil ? main.root["defaultTextStyle"] : nil
            out.paragraphs = body.all("p").map { node in
                paragraph(node, usual, styles) { style in
                    if let kind = font?.attributes["idx"], let name = self.font(kind == "major" ? "+mj-lt" : "+mn-lt") { style.font = name }
                    if let tint { style.color = tint }
                    letters(&style)
                }
            }
            return out
        }

        /// - Parameter letters: what its shape says about them. It counts more than
        ///   what is usual in the presentation, and less than everything else.
        private func paragraph(_ node: DeckNode, _ usual: DeckNode?, _ styles: [DeckNode], _ ofShape: (inout DeckLetters) -> Void) -> DeckParagraph {
            var out = DeckParagraph()
            let own = node["pPr"]
            out.level = min(max(Int(own?.number("lvl") ?? 0), 0), 8)
            func levels(_ style: DeckNode) -> [DeckNode] { [style["defPPr"], style["lvl\(out.level + 1)pPr"]].compactMap { $0 } }
            let first = usual.map(levels) ?? []
            var letters = DeckLetters()
            letters.font = font("+mn-lt") ?? "Arial"
            letters.color = color(scheme[names["tx1"] ?? "dk1"]) ?? .black
            for (place, level) in (first + [nil] + styles.flatMap(levels) + [own]).enumerated() {
                if place == first.count { ofShape(&letters) }
                guard let level else { continue }
                if let align = level.attributes["algn"] { out.align = switch align { case "ctr": .center; case "r": .right; case "just", "dist", "justLow": .justified; default: .left } }
                if let margin = level.points("marL") { out.margin = margin }
                if let indent = level.points("indent") { out.indent = indent }
                if let isRight = level.bool("rtl") { out.isRightToLeft = isRight }
                if let space = level["lnSpc"].flatMap(space) { out.lineSpacing = space }
                if let space = level["spcBef"].flatMap(space) { out.before = space }
                if let space = level["spcAft"].flatMap(space) { out.after = space }
                for item in level.children {
                    switch item.name {
                    case "buNone": out.bullet = .none
                    case "buChar": out.bullet = .sign(item.attributes["char"] ?? "•")
                    case "buBlip": out.bullet = .sign("•")
                    case "buAutoNum": out.bullet = .number(style: item.attributes["type"] ?? "arabicPeriod", start: min(max(Int(item.number("startAt") ?? 1), 1), 32_767))
                    case "buFont": out.bulletFont = item.attributes["typeface"].flatMap(font)
                    case "buFontTx": out.bulletFont = nil
                    case "buClr": out.bulletColor = color(item)
                    case "buClrTx": out.bulletColor = nil
                    case "buSzPct": out.bulletSize = (item.number("val") ?? 100_000) / 100_000
                    case "defRPr": apply(item, &letters)
                    default: break
                    }
                }
            }
            for item in node.children {
                var style = letters
                if let own = item["rPr"] { apply(own, &style) }
                switch item.name {
                case "r", "fld": if let text = item["t"]?.text, !text.isEmpty { out.runs += DeckRun.parts(text, style, signs: item["rPr", "sym"]?.attributes["typeface"]) }
                case "br": out.runs.append(DeckRun(text: "\u{2028}", style: style))
                default: break
                }
            }
            var end = letters
            if let own = node["endParaRPr"] { apply(own, &end) }
            out.endSize = end.size
            return out
        }

        private func space(_ node: DeckNode) -> DeckParagraph.Space? {
            if let part = node["spcPct"]?.number("val") { return .lines(part / 100_000) }
            return node["spcPts"]?.number("val").map { .points($0 / 100) }
        }

        private func apply(_ node: DeckNode, _ style: inout DeckLetters) {
            if let size = node.number("sz") { style.size = min(max(size / 100, 1), 4_000) }
            if let isBold = node.bool("b") { style.isBold = isBold }
            if let isItalic = node.bool("i") { style.isItalic = isItalic }
            if let line = node.attributes["u"] { style.isUnderlined = line != "none" }
            if let line = node.attributes["strike"] { style.isStruck = line != "noStrike" }
            if let up = node.number("baseline") { style.baseline = up / 100_000 }
            if let far = node.number("spc") { style.tracking = far / 100 }
            if let capitals = node.attributes["cap"] { style.isUppercase = capitals != "none" }
            if let name = node["latin"]?.attributes["typeface"].flatMap(font) { style.font = name }
            if let fill = fill(node, nil) {
                switch fill {
                case .color(let color): style.color = color
                case .gradient(let stops, _): style.color = stops[stops.count / 2].color
                default: break
                }
            }
            if node["hlinkClick"] != nil, let color = color(scheme[names["hlink"] ?? "hlink"]) { (style.color, style.isUnderlined) = (color, true) }
            if let effects = node["effectLst"] { style.hasShadow = effects["outerShdw"] != nil }
        }

        /// "+mj-lt" is the theme's font for titles.
        private func font(_ name: String) -> String? {
            guard name.hasPrefix("+") else { return name.isEmpty ? nil : name }
            let kind = name.hasPrefix("+mj") ? "majorFont" : "minorFont"
            return theme?.root["themeElements", "fontScheme", kind, "latin"]?.attributes["typeface"].flatMap { $0.isEmpty ? nil : $0 }
        }

        // MARK: Tables

        /// Two styles that programs name without describing them, and the one
        /// that stands in for all others.
        private static func style(_ parts: String) -> DeckNode? { DeckNode.read(Data("<tblStyle>\(parts)</tblStyle>".utf8)) }
        private static func border(_ name: String, _ color: String, _ width: Int) -> String { "<\(name)><ln w=\"\(width)\"><solidFill><schemeClr val=\"\(color)\"/></solidFill></ln></\(name)>" }
        private static func usual(_ id: String) -> DeckNode? {
            let sides = ["left", "right", "top", "bottom", "insideH", "insideV"]
            switch id {
            case "{2D5ABB26-0587-4C30-8999-92F81FD0307C}": return nil
            case "{5940675A-B579-460E-94D1-54222C63F5DA}": return style("<wholeTbl><tcStyle><tcBdr>\(sides.map { border($0, "tx1", 12_700) }.joined())</tcBdr></tcStyle></wholeTbl>")
            default:
                func fill(_ tint: String) -> String { "<fill><solidFill><schemeClr val=\"accent1\">\(tint)</schemeClr></solidFill></fill>" }
                let edge = ["firstRow", "lastRow", "firstCol", "lastCol"].map { "<\($0)><tcTxStyle b=\"on\"><schemeClr val=\"lt1\"/></tcTxStyle><tcStyle><tcBdr>\($0 == "firstRow" ? border("bottom", "lt1", 38_100) : "")</tcBdr>\(fill(""))</tcStyle></\($0)>" }
                return style("<wholeTbl><tcStyle><tcBdr>\(sides.map { border($0, "lt1", 12_700) }.joined())</tcBdr>\(fill("<tint val=\"20000\"/>"))</tcStyle></wholeTbl><band1H><tcStyle>\(fill("<tint val=\"40000\"/>"))</tcStyle></band1H>" + edge.joined())
            }
        }

        /// A part of a table with a look of its own, and where a cell lies in it.
        private struct Region {
            var look: DeckNode
            var isTop: Bool, isBottom: Bool, isLeft: Bool, isRight: Bool

            /// The line at a side of the cell: around the part, or inside it.
            func side(_ name: String) -> DeckNode? {
                let isOuter = switch name { case "top": isTop; case "bottom": isBottom; case "left": isLeft; default: isRight }
                return look["tcStyle", "tcBdr"]?[isOuter ? name : name == "top" || name == "bottom" ? "insideH" : "insideV"]
            }
        }

        private func table(_ node: DeckNode, _ frame: CGRect, _ id: Int, _ part: Part, _ out: inout [DeckShape]) {
            let widths = (node["tblGrid"]?.all("gridCol") ?? []).map { $0.points("w") ?? 0 }, rows = node.all("tr"), format = node["tblPr"]
            var heights = rows.map { $0.points("h") ?? 0 }
            let name = format?["tableStyleId"]?.text.trimmingCharacters(in: .whitespacesAndNewlines), style = name.flatMap { tables[$0] ?? Self.usual($0) }
            func has(_ name: String) -> Bool { format?.bool(name) == true }
            // Of Arabic and Hebrew: the first column is at the right.
            let isFromRight = has("rtl")
            let last = (row: rows.count - 1, column: widths.count - 1)

            /// From what counts most to what counts least.
            func regions(_ r: Int, _ c: Int, _ right: Int, _ bottom: Int) -> [Region] {
                guard let style else { return [] }
                var all: [Region] = []
                func add(_ name: String, _ top: Bool, _ low: Bool, _ left: Bool, _ far: Bool) { if let look = style[name] { all.append(Region(look: look, isTop: top, isBottom: low, isLeft: left, isRight: far)) } }
                let (isTop, isBottom, isLeft, isRight) = (r == 0, bottom >= last.row, c == 0, right >= last.column)
                if has("firstRow"), isTop { add("firstRow", true, true, isLeft, isRight) }
                if has("lastRow"), isBottom { add("lastRow", true, true, isLeft, isRight) }
                if has("firstCol"), isLeft { add("firstCol", isTop, isBottom, true, true) }
                if has("lastCol"), isRight { add("lastCol", isTop, isBottom, true, true) }
                if has("bandCol") { add((c - (has("firstCol") ? 1 : 0)) % 2 == 0 ? "band1V" : "band2V", isTop, isBottom, true, true) }
                if has("bandRow") { add((r - (has("firstRow") ? 1 : 0)) % 2 == 0 ? "band1H" : "band2H", true, true, isLeft, isRight) }
                add("wholeTbl", isTop, isBottom, isLeft, isRight)
                return all
            }

            var cells: [(shape: DeckShape, row: Int, column: Int, down: Int, sides: [DeckLine?], across: [DeckLine?])] = []
            for (r, row) in rows.enumerated() {
                for (c, cell) in row.all("tc").enumerated() where c < widths.count {
                    if cell.bool("hMerge") == true || cell.bool("vMerge") == true { continue }
                    let across = min(max(Int(cell.number("gridSpan") ?? 1), 1), widths.count - c), down = min(max(Int(cell.number("rowSpan") ?? 1), 1), rows.count - r)
                    let regions = regions(r, c, c + across - 1, r + down - 1), look = cell["tcPr"]
                    var shape = DeckShape()
                    shape.id = id
                    let before = isFromRight ? widths[(c + across)...] : widths[..<c]
                    shape.frame = CGRect(x: frame.minX + before.reduce(0, +), y: 0, width: widths[c ..< c + across].reduce(0, +), height: 0)
                    shape.fill = look.flatMap { fill($0, part) } ?? regions.lazy.compactMap { region in
                        let style = region.look["tcStyle"]
                        return style?["fill"].flatMap { fill($0, theme) } ?? style?["fillRef"].flatMap { fillOfTheme($0, "fillStyleLst") }
                    }.first ?? .none
                    let sides = [("lnL", "left"), ("lnT", "top"), ("lnR", "right"), ("lnB", "bottom")].map { own, usual -> DeckLine? in
                        if let own = look?[own], own.children.contains(where: { $0.name.hasSuffix("Fill") }) { return line([own], nil, part) }
                        let usual = !isFromRight ? usual : usual == "left" ? "right" : usual == "right" ? "left" : usual
                        guard let side = regions.lazy.compactMap({ $0.side(usual) }).first else { return nil }
                        return line([side["ln"]].compactMap { $0 }, side["lnRef"], part)
                    }
                    let corners = ["lnTlToBr", "lnBlToTr"].map { name -> DeckLine? in
                        guard let own = look?[name], own.children.contains(where: { $0.name.hasSuffix("Fill") }) else { return nil }
                        return line([own], nil, part)
                    }
                    if let body = cell["txBody"] {
                        var text = text(body, nil, [], nil, part) { letters in
                            for style in regions.reversed().compactMap({ $0.look["tcTxStyle"] }) {
                                if let color = color(style.children.first { $0.name.hasSuffix("Clr") }) { letters.color = color }
                                if let isBold = style.bool("b") { letters.isBold = isBold }
                                if let isItalic = style.bool("i") { letters.isItalic = isItalic }
                            }
                        }
                        text.insets = (look?.points("marL") ?? 7.2, look?.points("marT") ?? 3.6, look?.points("marR") ?? 7.2, look?.points("marB") ?? 3.6)
                        text.anchor = switch look?.attributes["anchor"] { case "ctr": .middle; case "b": .bottom; default: .top }
                        if let turn = look?.attributes["vert"] { text.turn = switch turn { case "vert", "eaVert", "wordArtVert": .clockwise; case "vert270": .counterclockwise; default: .none } }
                        // They name the sides of the cell, and are taken off the
                        // turned words.
                        let (left, top, right, bottom) = text.insets
                        if text.turn == .clockwise { text.insets = (top, right, bottom, left) } else if text.turn == .counterclockwise { text.insets = (bottom, left, top, right) }
                        // A row is as high as what is written in it, and programs
                        // leave that to who draws it. A little more is only our
                        // letters.
                        let high = text.turn == .none ? DeckLettering.height(of: text, in: shape.frame.width) : 0
                        if down == 1, high > heights[r] * 1.15 { heights[r] = high }
                        shape.text = text
                    }
                    cells.append((shape, r, c, down, sides, corners))
                }
            }

            // The table's own ground, then that of its style.
            let ground = style?["tblBg"], own = format.flatMap { fill($0, part) }
            if let fill = own ?? ground?["fill"].flatMap({ fill($0, theme) }) ?? ground?["fillRef"].flatMap({ fillOfTheme($0, "fillStyleLst") }), fill != .none {
                var shape = DeckShape()
                (shape.id, shape.fill, shape.frame) = (id, fill, CGRect(x: frame.minX, y: frame.minY, width: widths.reduce(0, +), height: heights.reduce(0, +)))
                out.append(shape)
            }
            var lines: [DeckShape] = []
            for var cell in cells {
                let y = frame.minY + heights[..<cell.row].reduce(0, +), height = heights[cell.row ..< cell.row + cell.down].reduce(0, +), box = CGRect(x: cell.shape.frame.minX, y: y, width: cell.shape.frame.width, height: height)
                cell.shape.frame = box
                if let all = cell.sides[0], cell.sides.allSatisfy({ $0 == all }) { cell.shape.line = all } else {
                    for (line, edge) in Swift.zip(cell.sides, [CGRect(x: box.minX, y: box.minY, width: 0, height: height), CGRect(x: box.minX, y: box.minY, width: box.width, height: 0),
                                                         CGRect(x: box.maxX, y: box.minY, width: 0, height: height), CGRect(x: box.minX, y: box.maxY, width: box.width, height: 0)]) {
                        guard let line else { continue }
                        var shape = DeckShape()
                        (shape.id, shape.frame, shape.line, shape.outline) = (id, edge, line, .preset("line", [:]))
                        lines.append(shape)
                    }
                }
                for (place, line) in cell.across.enumerated() {
                    guard let line else { continue }
                    var shape = DeckShape()
                    (shape.id, shape.frame, shape.line, shape.outline, shape.flipsVertically) = (id, box, line, .preset("line", [:]), place == 1)
                    lines.append(shape)
                }
                out.append(cell.shape)
            }
            out += lines
        }

        // MARK: Clicks

        private func builds() -> [[DeckBuild]] {
            var out: [[DeckBuild]] = []
            func walk(_ node: DeckNode) {
                if node.name == "cTn", let kind = node.attributes["presetClass"], let when = node.attributes["nodeType"], let target = node.every("spTgt").first,
                   let id = target.id("spid") {
                    if when == "clickEffect" { out.append([]) }
                    if kind == "entr" || kind == "exit" {
                        let range = target["txEl", "pRg"].flatMap { range in range.number("st").flatMap { start in range.number("end").map { end in let first = min(max(Int(start), 0), 10_000); return first ... min(max(Int(end), first), 10_000) } } }
                        // What comes by itself is there from the beginning.
                        if !out.isEmpty { out[out.count - 1].append(DeckBuild(shape: id, paragraphs: range, isEntrance: kind == "entr")) }
                        return
                    }
                }
                node.children.forEach(walk)
            }
            if let main = slide.root["timing"]?.every("cTn").first(where: { $0.attributes["nodeType"] == "mainSeq" }) { walk(main) }
            return out.filter { !$0.isEmpty }
        }
    }
}

extension DeckNode {
    nonisolated fileprivate func add(_ child: DeckNode) { children.append(child) }
}

/// Outlines drawn by hand.
private nonisolated enum DeckPaths {
    static func read(_ node: DeckNode) -> CGPath? {
        let all = node["pathLst"]?.all("path") ?? [], out = CGMutablePath()
        for item in all {
            guard let width = item.number("w"), let height = item.number("h"), width > 0, height > 0 else { continue }
            func points(_ node: DeckNode) -> [CGPoint] { node.all("pt").compactMap { point in point.number("x").flatMap { x in point.number("y").map { CGPoint(x: x / width, y: $0 / height) } } } }
            for step in item.children {
                let at = points(step)
                switch step.name {
                case "moveTo": if let point = at.first { out.move(to: point) }
                case "lnTo": if let point = at.first, !out.isEmpty { out.addLine(to: point) }
                case "cubicBezTo": if at.count == 3, !out.isEmpty { out.addCurve(to: at[2], control1: at[0], control2: at[1]) }
                case "quadBezTo": if at.count == 2, !out.isEmpty { out.addQuadCurve(to: at[1], control: at[0]) }
                case "arcTo":
                    guard !out.isEmpty, let rx = step.number("wR"), let ry = step.number("hR"), let start = step.number("stAng"), let sweep = step.number("swAng") else { continue }
                    let from = start / 60_000 * .pi / 180, way = min(max(sweep / 60_000, -360), 360) * .pi / 180, now = out.currentPoint
                    let middle = CGPoint(x: now.x - cos(from) * rx / width, y: now.y - sin(from) * ry / height), count = max(Int(abs(way) / 0.2), 1)
                    for i in 1 ... count {
                        let angle = from + way * Double(i) / Double(count)
                        out.addLine(to: CGPoint(x: middle.x + cos(angle) * rx / width, y: middle.y + sin(angle) * ry / height))
                    }
                case "close": if !out.isEmpty { out.closeSubpath() }
                default: break
                }
            }
        }
        return out.isEmpty ? nil : out
    }
}
