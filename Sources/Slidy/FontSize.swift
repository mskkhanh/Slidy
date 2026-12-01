import AppKit

// ⌘- / ⌘=: one step down / up the usual font size ladder (the one PowerPoint and Pages offer).
enum FontSize {
    static let ladder: [CGFloat] = [8, 9, 10, 11, 12, 14, 16, 18, 20, 24, 28, 32, 36, 40, 44, 48, 54, 60, 66, 72, 80, 88, 96]
    /// The next size of the ladder; a size between two of them goes to the nearer one in that direction.
    /// Past the ends: 1 pt steps below 8, 12 pt steps above 96.
    static func step(_ size: CGFloat, up: Bool) -> CGFloat {
        if up { return ladder.first { $0 > size + 0.01 } ?? min(4000, size + 12) }
        if size > ladder.last! + 0.01 { return max(ladder.last!, size - 12) }
        return ladder.last { $0 < size - 0.01 } ?? max(1, min(size, size - 1))
    }
}

extension Presentation {
    /// Writes a point size per character (`sizes[paragraph][utf16 offset]`) into the runs, splitting runs where it changes.
    /// `ends[paragraph]` is the size of the paragraph mark (what an empty line has). A paragraph's line spacing and space
    /// before keep their proportion to its largest text, and the box (or table row) makes room.
    func applySizes(_ item: SlideItem, sizes: [[CGFloat]], ends: [Int: CGFloat] = [:]) {
        guard let body = item.textBody else { return }
        func value(_ size: CGFloat) -> String { String(Int((size * 100).rounded())) }
        func properties(of element: XMLElement, _ name: String) -> XMLElement {
            if let found = element.child(name) { return found }
            let created = fragment("<a:\(name)/>")
            if name == "endParaRPr" { element.addChild(created) } else { element.insertChild(created, at: 0) }
            return created
        }
        var changed = false
        for (index, paragraph) in body.all("p").enumerated() where index < sizes.count && index < item.paragraphs.count {
            let wanted = sizes[index]
            let parsed = item.paragraphs[index]
            let current = pointSizes(parsed.text)
            let runs = paragraph.elements.filter { ["r", "br", "fld"].contains($0.localName ?? "") }
            let lengths = runs.map { $0.localName == "br" ? 1 : (($0.child("t")?.textContent ?? "") as NSString).length }
            guard lengths.reduce(0, +) == wanted.count, current.count == wanted.count else { continue }
            let end = paragraph.child("endParaRPr")?.attr("sz").flatMap { Double($0) }.map { CGFloat($0 / 100) }
            let oldLargest = current.max() ?? end, newLargest = wanted.max() ?? ends[index]
            if let new = ends[index], new != end { properties(of: paragraph, "endParaRPr").set("sz", value(new)); changed = true }
            if wanted != current {
                changed = true
                var offset = 0
                for (run, length) in zip(runs, lengths) {
                    defer { offset += length }
                    guard length > 0 else { continue }
                    let part = Array(wanted[offset..<(offset + length)])
                    guard part != Array(current[offset..<(offset + length)]) else { continue }
                    if run.localName != "r" || part.allSatisfy({ $0 == part[0] }) { properties(of: run, "rPr").set("sz", value(part[0])); continue }
                    let text = (run.child("t")?.textContent ?? "") as NSString
                    var position = run.index, start = 0
                    run.detach()
                    while start < length {
                        var stop = start + 1
                        while stop < length, part[stop] == part[start] { stop += 1 }
                        let piece = run.copy() as! XMLElement
                        piece.child("t")?.stringValue = text.substring(with: NSRange(location: start, length: stop - start))
                        properties(of: piece, "rPr").set("sz", value(part[start]))
                        paragraph.insertChild(piece, at: position); position += 1; start = stop
                    }
                }
            }
            guard let old = oldLargest, let new = newLargest, old > 0, abs(new - old) > 0.01 else { continue }
            changed = true
            let ratio = Double(new / old)
            let pPr = paragraph.child("pPr") ?? { let created = fragment("<a:pPr/>"); paragraph.insertChild(created, at: 0); return created }()
            for name in ["lnSpc", "spcBef"] {
                if let points = pPr.child(name)?.child("spcPts") { points.set("val", String(Int((points.number("val") * ratio).rounded()))) }
            }
            // Line spacing that comes from the list style or placeholder is written on the paragraph, scaled.
            if pPr.child("lnSpc") == nil, !current.isEmpty, abs(parsed.spacing - 1.2 * current[0]) > 0.5 {
                pPr.insertChild(fragment("<a:lnSpc><a:spcPts val=\"\(Int((Double(parsed.spacing) * ratio * 100).rounded()))\"/></a:lnSpc>"), at: 0)
            }
        }
        guard changed else { return }
        let cell = (item.anchor, item.insets)
        configureText(item)
        if item.isTableCell { (item.anchor, item.insets) = cell }   // a cell's alignment and margins live on the cell, not its text body
        fitFrame(item)
        if item.cellTextOf == nil { growTextBox(item) }
    }
    /// The point size of every UTF-16 unit of a text.
    func pointSizes(_ text: NSAttributedString) -> [CGFloat] {
        (0..<text.length).map { (text.attribute(.font, at: $0, effectiveRange: nil) as? NSFont)?.pointSize ?? 22 }
    }
    /// One ladder step for all the text of an object (each run from its own size).
    func stepSizes(_ item: SlideItem, up: Bool) {
        guard let body = item.textBody else { return }
        let sizes = item.paragraphs.map { pointSizes($0.text).map { FontSize.step($0, up: up) } }
        var ends: [Int: CGFloat] = [:]
        for (index, paragraph) in body.all("p").enumerated() {
            if let size = paragraph.child("endParaRPr")?.attr("sz").flatMap({ Double($0) }) { ends[index] = FontSize.step(CGFloat(size / 100), up: up) }
        }
        applySizes(item, sizes: sizes, ends: ends)
    }
}

extension AppDelegate {
    @objc func increaseFontSize() { stepFontSize(up: true) }
    @objc func decreaseFontSize() { stepFontSize(up: false) }
    /// While editing: the selected text, or the whole box without a selection. Otherwise: all text of every selected object.
    func stepFontSize(up: Bool) {
        guard showWindow == nil, !canvas.presenting, window.attachedSheet == nil else { return }
        if let editor = canvas.editor {
            editor.stepFontSize(up: up)
            canvas.fitEditor(); canvas.updateCaret(restartBlink: true)
            return
        }
        guard let presentation, !busy, let slide = canvas.slide else { return }
        let items = canvas.selection.filter { $0.textBody != nil && !$0.text.isEmpty && !$0.inherited }
        guard !items.isEmpty else { NSSound.beep(); return }
        checkpoint()
        var tables: [String: SlideItem] = [:]
        for item in items {
            if item.cellTextOf != nil { presentation.widenCellText(item, in: slide) }
            presentation.stepSizes(item, up: up)
            if let id = item.tableID ?? item.cellTextOf { tables[id] = item }
        }
        for item in tables.values { presentation.fitTableRows(after: item, in: slide) }   // rows grow with the text
        canvas.rebuild(); didChange()
    }
}
