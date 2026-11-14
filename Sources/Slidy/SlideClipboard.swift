import AppKit

/// Copy and paste of whole slides, also between two decks. A copy is a small package of its own in a temp folder
/// (the slide XML, its relationships and every part it uses: pictures, charts...); the pasteboard only names it, so a slide
/// can be pasted into another file even after the first file is closed. Nothing in the source deck is changed.
enum SlideClipboard {
    static let type = NSPasteboard.PasteboardType("com.khanh.slidy.slides")
    /// The pasteboard in use (the general one; tests use a private one).
    static var board: NSPasteboard = .general

    struct Rel: Codable {
        var id: String
        var type: String
        var target: String        // the part's path in the source package, or the address of an external link
        var external: Bool
    }
    struct Entry: Codable {
        var file: String          // the slide XML inside the staging folder
        var rels: [Rel]           // everything except the layout, notes page, comments and links to other slides
        var layoutRelID: String?
        var layoutName: String?
        var layoutType: String?
        var colors: [String: String]   // theme colours of the slide's own theme: slot -> hex
        var majorFont: String
        var minorFont: String
        var title: String
    }
    struct Part: Codable {
        var path: String          // path in the source package; the file is in `parts/<path>` of the staging folder
        var contentType: String
    }
    struct Payload: Codable {
        var stage: String
        var source: String
        var size: [Double]        // slide width and height in points
        var slides: [Entry]
        var parts: [Part]
        var tableStyles: [String: String]
    }

    static func read() -> Payload? {
        guard let data = board.data(forType: type), let payload = try? JSONDecoder().decode(Payload.self, from: data),
              FileManager.default.fileExists(atPath: payload.stage) else { return nil }
        return payload
    }
    static func write(_ payload: Payload) throws {
        let data = try JSONEncoder().encode(payload)
        board.clearContents()
        board.declareTypes([type, .string], owner: nil)
        board.setData(data, forType: type)
        board.setString(payload.slides.map(\.title).joined(separator: "\n"), forType: .string)
    }
}

extension Presentation {
    /// What a copy needs to know about the package: content types by extension and by part.
    private struct ContentTypes {
        var defaults: [String: String] = [:]
        var overrides: [String: String] = [:]
        func type(of path: String) -> String {
            overrides["/" + path] ?? defaults[(path as NSString).pathExtension.lowercased()] ?? "application/octet-stream"
        }
    }
    private func readContentTypes() -> ContentTypes {
        var result = ContentTypes()
        guard let root = (try? readXML(folder.appendingPathComponent("[Content_Types].xml")))?.rootElement() else { return result }
        for element in root.elements {
            if element.localName == "Default", let ext = element.attr("Extension"), let type = element.attr("ContentType") { result.defaults[ext.lowercased()] = type }
            if element.localName == "Override", let name = element.attr("PartName"), let type = element.attr("ContentType") { result.overrides[name] = type }
        }
        return result
    }
    private static func relationshipKind(_ type: String) -> String { (type as NSString).lastPathComponent }
    /// Relationships that stay behind when a slide is copied: they belong to the source deck.
    private static let leftBehind: Set<String> = ["slideLayout", "slideMaster", "notesMaster", "handoutMaster", "theme", "slide", "notesSlide", "comments"]

    /// Colours and fonts of the theme a layout uses (its master's theme).
    func themeInfo(forLayout layout: String?) -> (colors: [String: String], major: String, minor: String) {
        let master = layout.flatMap { related($0, type: "slideMasters") }
        let themePath = master.flatMap { related($0, type: "theme") } ?? related("ppt/presentation.xml", type: "theme") ?? "ppt/theme/theme1.xml"
        guard let theme = try? part(themePath).rootElement() else { return ([:], majorFont, minorFont) }
        var colors: [String: String] = [:]
        for entry in theme.descendant("clrScheme")?.elements ?? [] { if let value = color(entry) { colors[entry.localName ?? ""] = value.hex } }
        return (colors, theme.descendant("majorFont")?.child("latin")?.attr("typeface") ?? majorFont, theme.descendant("minorFont")?.child("latin")?.attr("typeface") ?? minorFont)
    }

    /// Puts the slides in `rows` into a package of their own in a temp folder (see `SlideClipboard`). The deck is not changed.
    func exportSlides(_ rows: [Int]) throws -> SlideClipboard.Payload {
        let rows = Array(Set(rows)).filter { slides.indices.contains($0) }.sorted()
        guard !rows.isEmpty else { throw AppError.message("Select a slide to copy.") }
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("\(Self.workFolderPrefix)clip-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage.appendingPathComponent("parts"), withIntermediateDirectories: true)
        do {
            let types = readContentTypes()
            var parts: [SlideClipboard.Part] = []
            var seen = Set<String>()
            func collect(_ path: String) throws {
                guard seen.insert(path).inserted, fm.fileExists(atPath: folder.appendingPathComponent(path).path) else { return }
                parts.append(SlideClipboard.Part(path: path, contentType: types.type(of: path)))
                let copy = stage.appendingPathComponent("parts/" + path)
                try fm.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: folder.appendingPathComponent(path), to: copy)
                let directory = (path as NSString).deletingLastPathComponent
                let relsPath = directory + "/_rels/" + (path as NSString).lastPathComponent + ".rels"
                let relsURL = folder.appendingPathComponent(relsPath)
                guard fm.fileExists(atPath: relsURL.path) else { return }
                let relsCopy = stage.appendingPathComponent("parts/" + relsPath)
                try fm.createDirectory(at: relsCopy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: relsURL, to: relsCopy)
                for element in (try readXML(relsURL)).rootElement()?.elements ?? [] where element.attr("TargetMode") != "External" {
                    guard let target = element.attr("Target"), !Self.leftBehind.contains(Self.relationshipKind(element.attr("Type") ?? "")) else { continue }
                    try collect(Self.resolveTarget(target, from: directory))
                }
            }
            var entries: [SlideClipboard.Entry] = []
            var styleIDs = Set<String>()
            for (number, row) in rows.enumerated() {
                let slide = slides[row]
                writeTiming(slide)   // the copy gets the effects as they are now
                let name = (slide.path as NSString).lastPathComponent
                var rels: [SlideClipboard.Rel] = []
                var layoutRelID: String?, layoutPath: String?
                if let relsDocument = try? readXML(folder.appendingPathComponent("ppt/slides/_rels/\(name).rels")) {
                    for element in relsDocument.rootElement()?.elements ?? [] {
                        guard let id = element.attr("Id"), let type = element.attr("Type"), let target = element.attr("Target") else { continue }
                        if element.attr("TargetMode") == "External" { rels.append(.init(id: id, type: type, target: target, external: true)); continue }
                        let resolved = Self.resolveTarget(target, from: "ppt/slides")
                        let kind = Self.relationshipKind(type)
                        if kind == "slideLayout" { layoutRelID = id; layoutPath = resolved; continue }
                        guard !Self.leftBehind.contains(kind), fm.fileExists(atPath: folder.appendingPathComponent(resolved).path) else { continue }
                        try collect(resolved)
                        rels.append(.init(id: id, type: type, target: resolved, external: false))
                    }
                }
                let file = "slide\(number).xml"
                try slide.document.xmlData.write(to: stage.appendingPathComponent(file), options: .atomic)
                styleIDs.formUnion(slide.document.rootElement()?.descendants("tableStyleId").compactMap { $0.stringValue } ?? [])
                let layoutRoot = layoutPath.flatMap { try? part($0).rootElement() }
                let theme = themeInfo(forLayout: layoutPath)
                entries.append(.init(file: file, rels: rels, layoutRelID: layoutRelID, layoutName: layoutRoot?.child("cSld")?.attr("name"), layoutType: layoutRoot?.attr("type"),
                                     colors: theme.colors, majorFont: theme.major, minorFont: theme.minor, title: slide.title))
            }
            var tableStyles: [String: String] = [:]
            if !styleIDs.isEmpty, let list = (try? readXML(folder.appendingPathComponent("ppt/tableStyles.xml")))?.rootElement() {
                for style in list.all("tblStyle") { if let id = style.attr("styleId"), styleIDs.contains(id) { tableStyles[id] = style.xmlString } }
            }
            return SlideClipboard.Payload(stage: stage.path, source: source.lastPathComponent, size: [Double(size.width), Double(size.height)], slides: entries, parts: parts, tableStyles: tableStyles)
        } catch { try? fm.removeItem(at: stage); throw error }
    }

    /// What a paste added, so that undo can take all of it away again.
    struct ImportRecord {
        var slidePaths: [String] = []
        var parts: [String] = []
        var overrides: [String] = []
    }
    private static func relativePath(from directory: String, to path: String) -> String {
        let base = directory.split(separator: "/").map(String.init), target = path.split(separator: "/").map(String.init)
        var common = 0
        while common < base.count, common < target.count - 1, base[common] == target[common] { common += 1 }
        return (Array(repeating: "..", count: base.count - common) + target[common...]).joined(separator: "/")
    }
    /// The layout of this deck that best matches the copied slide's layout: same name, else same kind, else the layout
    /// of the slide it is pasted after.
    private func destinationLayout(name: String?, type: String?, near reference: Slide) -> String? {
        let referenceLayout = related(reference.path, type: "slideLayouts")
        let referenceMaster = referenceLayout.flatMap { related($0, type: "slideMasters") }
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("ppt/slideLayouts").path)) ?? [])
            .filter { $0.hasSuffix(".xml") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let layouts = files.compactMap { file -> (path: String, name: String, type: String?, master: String?)? in
            let path = "ppt/slideLayouts/" + file
            guard let root = try? part(path).rootElement() else { return nil }
            return (path, (root.child("cSld")?.attr("name") ?? "").trimmingCharacters(in: .whitespaces).lowercased(), root.attr("type"), related(path, type: "slideMasters"))
        }
        let wantedName = (name ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        func sameName(_ layout: (path: String, name: String, type: String?, master: String?)) -> Bool { !wantedName.isEmpty && layout.name == wantedName }
        func sameType(_ layout: (path: String, name: String, type: String?, master: String?)) -> Bool { type != nil && layout.type == type }
        return layouts.first { sameName($0) && $0.master == referenceMaster }?.path
            ?? layouts.first { sameType($0) && $0.master == referenceMaster }?.path
            ?? layouts.first(where: sameName)?.path ?? layouts.first(where: sameType)?.path ?? referenceLayout
    }
    /// A copied slide takes this deck's look: slide colours that are the source theme's colours become theme colour
    /// references, and the source theme's fonts become the theme fonts, so layout, colours and fonts all follow this deck.
    private func adoptTheme(_ root: XMLElement, from entry: SlideClipboard.Entry, to theme: (colors: [String: String], major: String, minor: String)) {
        if entry.colors != theme.colors {
            let slots = [("dk1", "tx1"), ("lt1", "bg1"), ("dk2", "tx2"), ("lt2", "bg2"), ("accent1", "accent1"), ("accent2", "accent2"), ("accent3", "accent3"),
                         ("accent4", "accent4"), ("accent5", "accent5"), ("accent6", "accent6"), ("hlink", "hlink"), ("folHlink", "folHlink")]
            var slotOfHex: [String: String] = [:]
            for (key, slot) in slots { if let hex = entry.colors[key]?.uppercased(), slotOfHex[hex] == nil { slotOfHex[hex] = slot } }
            for element in root.descendants("srgbClr") {
                if let slot = element.attr("val").flatMap({ slotOfHex[$0.uppercased()] }) { element.name = "a:schemeClr"; element.set("val", slot) }
            }
        }
        if entry.majorFont != theme.major || entry.minorFont != theme.minor {
            for element in root.descendants("latin") {
                guard let face = element.attr("typeface"), !face.hasPrefix("+") else { continue }
                let size = ((element.parent as? XMLElement)?.attr("sz")).flatMap { Double($0) } ?? 0
                if face == entry.minorFont && (face != entry.majorFont || size < 3200) { element.set("typeface", "+mn-lt") }
                else if face == entry.majorFont { element.set("typeface", "+mj-lt") }
            }
        }
    }
    /// Fits the slide's objects to this deck's slide size (one scale for both directions, centred; pictures keep their shape).
    private func fitGeometry(_ tree: XMLElement, from source: [Double]) {
        guard source.count == 2, source[0] > 0, source[1] > 0, abs(source[0] - Double(size.width)) > 0.5 || abs(source[1] - Double(size.height)) > 0.5 else { return }
        let scale = min(Double(size.width) / source[0], Double(size.height) / source[1])
        let shiftX = (Double(size.width) - source[0] * scale) / 2 * emu, shiftY = (Double(size.height) - source[1] * scale) / 2 * emu
        func fit(_ xfrm: XMLElement?) {
            if let off = xfrm?.child("off") { off.set("x", String(Int((off.number("x") * scale + shiftX).rounded()))); off.set("y", String(Int((off.number("y") * scale + shiftY).rounded()))) }
            if let ext = xfrm?.child("ext") { ext.set("cx", String(Int((ext.number("cx") * scale).rounded()))); ext.set("cy", String(Int((ext.number("cy") * scale).rounded()))) }
        }
        for node in tree.elements {
            switch node.localName {
            case "sp", "pic", "cxnSp": fit(node.child("spPr")?.child("xfrm"))
            case "grpSp": fit(node.child("grpSpPr")?.child("xfrm"))   // what is inside a group follows the group
            case "graphicFrame":
                fit(node.child("xfrm"))
                for column in node.descendants("gridCol") { column.set("w", String(Int((column.number("w") * scale).rounded()))) }
                for row in node.descendants("tr") { row.set("h", String(Int((row.number("h") * scale).rounded()))) }
            default: break
            }
        }
    }

    /// Pastes copied slides right after the slide at `index`: new slide parts with their own relationships, copies of the parts
    /// they use (renamed when a name is taken), content types, list entries and ids. The slides use the layout, colours and
    /// fonts of this deck. The notes page and links to other slides are left out.
    @discardableResult
    func importSlides(_ payload: SlideClipboard.Payload, after index: Int) throws -> ImportRecord {
        guard slides.indices.contains(index), slides.allSatisfy({ $0.listEntry != nil }),
              (try part("ppt/presentation.xml")).rootElement()?.descendant("sectionLst") == nil else {
            throw AppError.message("Can’t paste a slide into this file (it has sections).")
        }
        guard (try part("ppt/presentation.xml")).rootElement()?.child("sldIdLst") != nil else { throw AppError.message("The slide list is missing in the file.") }
        let fm = FileManager.default
        let stage = URL(fileURLWithPath: payload.stage)
        var record = ImportRecord()
        do {
            // 1. The parts the slides use.
            var renamed: [String: String] = [:]
            var taken = Set<String>()
            for part in payload.parts {
                var path = part.path
                if fm.fileExists(atPath: folder.appendingPathComponent(path).path) || taken.contains(path) {
                    let directory = (part.path as NSString).deletingLastPathComponent, ext = (part.path as NSString).pathExtension
                    let stem = ((part.path as NSString).lastPathComponent as NSString).deletingPathExtension
                    var number = 2
                    repeat { path = directory + "/" + stem + "-\(number)" + (ext.isEmpty ? "" : "." + ext); number += 1 }
                    while fm.fileExists(atPath: folder.appendingPathComponent(path).path) || taken.contains(path)
                }
                taken.insert(path); renamed[part.path] = path
            }
            for part in payload.parts {
                guard let path = renamed[part.path] else { continue }
                let destination = folder.appendingPathComponent(path)
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: stage.appendingPathComponent("parts/" + part.path), to: destination)
                record.parts.append(path)
                // Its own relationships point at the renamed parts.
                let oldDirectory = (part.path as NSString).deletingLastPathComponent, newDirectory = (path as NSString).deletingLastPathComponent
                let oldRels = stage.appendingPathComponent("parts/" + oldDirectory + "/_rels/" + (part.path as NSString).lastPathComponent + ".rels")
                guard fm.fileExists(atPath: oldRels.path) else { continue }
                let document = try readXML(oldRels)
                for element in document.rootElement()?.elements ?? [] where element.attr("TargetMode") != "External" {
                    if let target = element.attr("Target"), let moved = renamed[Self.resolveTarget(target, from: oldDirectory)] {
                        element.set("Target", Self.relativePath(from: newDirectory, to: moved))
                    } else { element.detach() }
                }
                let newRels = newDirectory + "/_rels/" + (path as NSString).lastPathComponent + ".rels"
                try fm.createDirectory(at: folder.appendingPathComponent(newRels).deletingLastPathComponent(), withIntermediateDirectories: true)
                try document.xmlData.write(to: folder.appendingPathComponent(newRels), options: .atomic)
                record.parts.append(newRels)
            }
            // 2. Content types of those parts.
            let typesURL = folder.appendingPathComponent("[Content_Types].xml")
            let typesDocument = try readXML(typesURL)
            if let typesRoot = typesDocument.rootElement() {
                let uri = "http://schemas.openxmlformats.org/package/2006/content-types"
                var defaults: [String: String] = [:]
                for element in typesRoot.elements where element.localName == "Default" { if let ext = element.attr("Extension"), let type = element.attr("ContentType") { defaults[ext.lowercased()] = type } }
                for part in payload.parts {
                    guard let path = renamed[part.path] else { continue }
                    let ext = (path as NSString).pathExtension.lowercased()
                    if !ext.isEmpty, defaults[ext] == nil {
                        let entry = XMLElement(name: "Default", uri: uri); entry.set("Extension", ext); entry.set("ContentType", part.contentType)
                        typesRoot.addChild(entry); defaults[ext] = part.contentType
                    } else if defaults[ext] != part.contentType {
                        let entry = XMLElement(name: "Override", uri: uri); entry.set("PartName", "/" + path); entry.set("ContentType", part.contentType)
                        typesRoot.addChild(entry); record.overrides.append("/" + path)
                    }
                }
                try typesDocument.xmlData.write(to: typesURL, options: .atomic)
            }
            // Table styles the copied tables use, when this deck does not have them.
            if !payload.tableStyles.isEmpty, let url = Optional(folder.appendingPathComponent("ppt/tableStyles.xml")), let document = try? readXML(url), let list = document.rootElement() {
                let known = Set(list.all("tblStyle").compactMap { $0.attr("styleId") })
                for (id, text) in payload.tableStyles where !known.contains(id) {
                    if let style = try? xml("<root xmlns:a=\"\(drawingNS)\">\(text)</root>").rootElement()?.elements.first { style.detach(); list.addChild(style) }
                }
                try? document.xmlData.write(to: url, options: .atomic)
            }
            // 3. The slides themselves, one after the other.
            var anchor = slides[index].listEntry
            var position = index
            for entry in payload.slides {
                let document = try xml(try String(contentsOf: stage.appendingPathComponent(entry.file), encoding: .utf8))
                guard let root = document.rootElement(), let tree = root.child("cSld")?.child("spTree") else { throw AppError.message("The copied slide is invalid.") }
                let layout = destinationLayout(name: entry.layoutName, type: entry.layoutType, near: slides[position])
                guard let layout else { throw AppError.message("This file has no slide layout to use.") }
                adoptTheme(root, from: entry, to: themeInfo(forLayout: layout))
                fitGeometry(tree, from: payload.size)
                let kept = Set(entry.rels.map(\.id))
                for tag in ["hlinkClick", "hlinkHover", "hlinkMouseOver"] {
                    for link in root.descendants(tag) { if let id = link.attr("r:id"), !id.isEmpty, !kept.contains(id) { link.detach() } }   // a link to a slide of the other file
                }
                let number = nextSlideNumber()
                let path = "ppt/slides/slide\(number).xml"
                let layoutID = entry.layoutRelID ?? "rIdSlidyLayout"
                var relationships = "<Relationship Id=\"\(escapeXML(layoutID))\" Type=\"\(relationshipNS)/slideLayout\" Target=\"../\(layout.replacingOccurrences(of: "ppt/", with: ""))\"/>"
                for rel in entry.rels where rel.id != layoutID {
                    if rel.external { relationships += "<Relationship Id=\"\(escapeXML(rel.id))\" Type=\"\(escapeXML(rel.type))\" Target=\"\(escapeXML(rel.target))\" TargetMode=\"External\"/>" }
                    else if let moved = renamed[rel.target] {
                        relationships += "<Relationship Id=\"\(escapeXML(rel.id))\" Type=\"\(escapeXML(rel.type))\" Target=\"\(escapeXML(Self.relativePath(from: "ppt/slides", to: moved)))\"/>"
                    }
                }
                try fm.createDirectory(at: folder.appendingPathComponent("ppt/slides/_rels"), withIntermediateDirectories: true)
                try "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n<Relationships xmlns=\"\(packageNS)\">\(relationships)</Relationships>"
                    .write(to: folder.appendingPathComponent("ppt/slides/_rels/slide\(number).xml.rels"), atomically: true, encoding: .utf8)
                try document.xmlData.write(to: folder.appendingPathComponent(path), options: .atomic)
                record.slidePaths.append(path)
                try editContentTypes { text in
                    text.replacingOccurrences(of: "</Types>", with: "<Override PartName=\"/\(path)\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/></Types>")
                }
                var relationshipID = "rId1"
                try editRelationships { root in
                    let used = root.elements.compactMap { Int(($0.attr("Id") ?? "").dropFirst(3)) }
                    relationshipID = "rId\((used.max() ?? 0) + 1)"
                    let element = XMLElement(name: "Relationship")
                    element.set("Id", relationshipID); element.set("Type", "\(relationshipNS)/slide"); element.set("Target", "slides/slide\(number).xml")
                    root.addChild(element)
                }
                guard let list = (try part("ppt/presentation.xml")).rootElement()?.child("sldIdLst"), let after = anchor else { throw AppError.message("The slide list is missing in the file.") }
                let nextID = (list.elements.compactMap { Int($0.attr("id") ?? "") }.max() ?? 255) + 1
                let listEntry = fragment("<p:sldId id=\"\(nextID)\" r:id=\"\(relationshipID)\"/>")
                list.insertChild(listEntry, at: after.index + 1)
                orderDirty = true
                let slide = Slide(path: path, document: document)
                slide.listEntry = listEntry
                xmlCache[path] = document
                try parse(slide)
                position += 1
                slides.insert(slide, at: position)
                insertedSlidePaths.insert(path)
                anchor = listEntry
            }
            return record
        } catch {
            try? removeImported(record)
            throw error
        }
    }

    /// Takes back everything `importSlides` added (undo): the slides, their relationships, content types and the copied parts.
    func removeImported(_ record: ImportRecord) throws {
        for path in record.slidePaths.reversed() {
            guard let at = slides.firstIndex(where: { $0.path == path }) else { continue }
            try removeInsertedSlide(at: at)
        }
        try editContentTypes { text in
            var result = text
            for name in record.overrides {
                guard let start = result.range(of: "<Override PartName=\"\(name)\""), let end = result[start.lowerBound...].range(of: "/>") else { continue }
                result.removeSubrange(start.lowerBound..<end.upperBound)
            }
            return result
        }
        for path in record.parts { try? FileManager.default.removeItem(at: folder.appendingPathComponent(path)) }
    }
}
