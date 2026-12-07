import AppKit
import CoreText
import QuartzCore

/// The inline text editor used on the slide: list markers, numbering, bold, italic, and drawing that keeps accents whole.
final class InlineTextView: NSTextView {
    var finish: ((Bool) -> Void)?
    var onTextChange: (() -> Void)?
    private var renumbering = false
    /// Set once ⌘B changed something, so the run styles are written back when editing ends.
    private(set) var boldEdited = false
    private static let boldKey = NSAttributedString.Key("slidyBold")
    private static func isBold(_ font: NSFont?) -> Bool { font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false }
    /// ⌘B: bold on / off for the selected text.
    func toggleBold() {
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else { NSSound.beep(); return }
        var allBold = true
        for index in range.location..<NSMaxRange(range) where !bold(at: index) { allBold = false; break }
        storage.beginEditing()
        storage.enumerateAttribute(.font, in: range) { value, part, _ in
            guard let font = value as? NSFont else { return }
            let manager = NSFontManager.shared
            storage.addAttribute(.font, value: allBold ? manager.convert(font, toNotHaveTrait: .boldFontMask) : manager.convert(font, toHaveTrait: .boldFontMask), range: part)
        }
        storage.addAttribute(Self.boldKey, value: !allBold, range: range)
        // A slanted or italic part stays italic in its new weight.
        var italic: [NSRange] = []
        storage.enumerateAttributes(in: range) { attributes, part, _ in if Italic.isOn(attributes) { italic.append(part) } }
        for part in italic { Italic.set(true, in: storage, range: part) }
        storage.endEditing()
        boldEdited = true
        needsDisplay = true; onTextChange?()
    }
    private func bold(at index: Int) -> Bool {
        guard let storage = textStorage, index < storage.length else { return false }
        return (storage.attribute(Self.boldKey, at: index, effectiveRange: nil) as? Bool) ?? Self.isBold(storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)
    }
    // MARK: Italic
    /// Set once ⌘I changed something, so the run styles are written back when editing ends.
    private(set) var italicEdited = false
    private func italic(at index: Int) -> Bool {
        guard let storage = textStorage, index < storage.length else { return false }
        return Italic.isOn(storage.attributes(at: index, effectiveRange: nil))
    }
    /// ⌘I: italic on / off for the selected text, or for the whole box (and what is typed next) without a selection.
    /// Off only when every letter is italic already; list markers and line breaks do not count.
    func toggleItalic() {
        guard let storage = textStorage else { return }
        let selection = selectedRange()
        let all = NSRange(location: 0, length: storage.length)
        let range = selection.length > 0 ? selection : all
        var letters = IndexSet(), location = 0
        for line in lines {
            let length = (line as NSString).length, skip = Self.marker(in: line)?.length ?? 0
            letters.insert(integersIn: (location + skip)..<(location + length))
            location += length + 1
        }
        let chosen = letters.intersection(IndexSet(integersIn: range.location..<NSMaxRange(range)))
        let on = chosen.isEmpty ? !Italic.isOn(typingAttributes) : !chosen.allSatisfy { italic(at: $0) }
        var typing = typingAttributes
        if range.length > 0 {
            guard shouldChangeText(in: range, replacementString: nil) else { return }
            storage.beginEditing()
            Italic.set(on, in: storage, range: range)
            storage.endEditing()
            didChangeText()
        }
        if selection.length == 0 {
            Italic.set(on, in: &typing)
            typingAttributes = typing
        }
        italicEdited = true
        needsDisplay = true
    }
    /// Italic on / off for every character of every line.
    var italicFlags: [[Bool]] { perCharacter { italic(at: $0) } }

    // MARK: Font size
    /// Set once ⌘- / ⌘= changed something, so the run sizes are written back when editing ends.
    private(set) var sizeEdited = false
    private func size(at index: Int) -> CGFloat {
        guard let storage = textStorage, index >= 0, index < storage.length else { return (typingAttributes[.font] as? NSFont)?.pointSize ?? 22 }
        return (storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont)?.pointSize ?? 22
    }
    private func stepped(_ font: NSFont, up: Bool) -> NSFont { NSFontManager.shared.convert(font, toSize: FontSize.step(font.pointSize, up: up)) }
    /// One ladder step for the selected text, or for the whole box without a selection. Line heights follow.
    func stepFontSize(up: Bool) {
        guard let storage = textStorage else { return }
        let selection = selectedRange()
        let all = NSRange(location: 0, length: storage.length)
        var range = selection.length > 0 ? selection : all
        let typing = typingAttributes
        // A list marker follows the first letter of its line.
        let text = string as NSString
        let first = text.lineRange(for: NSRange(location: range.location, length: 0))
        if let marker = Self.marker(in: text.substring(with: first)), range.location <= first.location + marker.length {
            range = NSUnionRange(range, NSRange(location: first.location, length: 0))
        }
        if range.length > 0, shouldChangeText(in: all, replacementString: nil) {
            var lineRanges: [NSRange] = [], location = 0
            for line in lines {
                let length = (line as NSString).length
                lineRanges.append(NSRange(location: location, length: min(length + 1, storage.length - location)))
                location += length + 1
            }
            func largest(_ line: NSRange) -> CGFloat {
                let sizes = (line.location..<NSMaxRange(line)).filter { text.character(at: $0) != 10 }.map { size(at: $0) }
                return sizes.max() ?? size(at: line.location)
            }
            let before = lineRanges.map(largest)
            storage.beginEditing()
            storage.enumerateAttribute(.font, in: range) { value, part, _ in
                if let font = value as? NSFont { storage.addAttribute(.font, value: stepped(font, up: up), range: part) }
            }
            for (line, old) in zip(lineRanges, before) where line.length > 0 && old > 0 {
                let ratio = largest(line) / old
                guard abs(ratio - 1) > 0.001, let style = (storage.attribute(.paragraphStyle, at: line.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { continue }
                style.minimumLineHeight *= ratio; style.maximumLineHeight *= ratio; style.paragraphSpacingBefore *= ratio
                storage.addAttribute(.paragraphStyle, value: style, range: line)
            }
            storage.endEditing()
            sizeEdited = true
            didChangeText()
        }
        // What is typed next: bigger or smaller too when the whole box changed (or the box is still empty).
        if selection.length == 0, let font = typing[.font] as? NSFont {
            var attributes = typing
            attributes[.font] = stepped(font, up: up)
            if storage.length > 0, let style = storage.attribute(.paragraphStyle, at: min(selection.location, storage.length - 1), effectiveRange: nil) { attributes[.paragraphStyle] = style }
            typingAttributes = attributes
            sizeEdited = true
        }
        needsDisplay = true
    }
    /// The size of every character of every line.
    var fontSizes: [[CGFloat]] { perCharacter { size(at: $0) } }
    /// The size of each empty line (what is typed there would get it).
    var emptyLineSizes: [Int: CGFloat] {
        var result: [Int: CGFloat] = [:], location = 0
        for (index, line) in lines.enumerated() {
            if line.isEmpty { result[index] = size(at: location) }
            location += (line as NSString).length + 1
        }
        return result
    }
    /// A value for every character of every line, list markers left out (same lines as `plainText`).
    private func perCharacter<T>(_ value: (Int) -> T) -> [[T]] {
        var location = 0
        return lines.map { line in
            let length = (line as NSString).length, skip = Self.marker(in: line)?.length ?? 0
            defer { location += length + 1 }
            return (skip..<length).map { value(location + $0) }
        }
    }
    /// Bold on / off for every character of every line.
    var boldFlags: [[Bool]] { perCharacter { bold(at: $0) } }

    // MARK: Links
    /// Set once a link was added or removed, so the links are written back when editing ends.
    private(set) var linkEdited = false
    /// The address linked to the character at `index`, if any.
    func linkAddress(at index: Int) -> String? {
        guard let storage = textStorage, index >= 0, index < storage.length else { return nil }
        return (storage.attribute(.slidyLink, at: index, effectiveRange: nil) as? URL)?.absoluteString
    }
    /// Links `range` to `url` (or removes the link when `url` is nil). The text keeps its other formatting.
    func setLink(_ url: URL?, in range: NSRange) {
        guard range.length > 0, let storage = textStorage, NSMaxRange(range) <= storage.length else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { attributes, part, _ in
            if let url {   // underlined; the color stays the text's own
                storage.addAttribute(.slidyLink, value: url, range: part)
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: part)
            } else if attributes[.slidyLink] != nil {
                storage.removeAttribute(.slidyLink, range: part)
                storage.removeAttribute(.underlineStyle, range: part)
            }
        }
        storage.endEditing()
        linkEdited = true
        needsDisplay = true; onTextChange?()
    }
    /// The address of every character of every line (nil where there is no link).
    var linkAddresses: [[String?]] { perCharacter { linkAddress(at: $0) } }
    /// ⌘V with text selected and a web address on the clipboard links the selection instead of pasting the address.
    /// Only a clear link counts (http(s)://, mailto: or www.); anything else pastes as plain text.
    static func clipboardLink() -> URL? {
        guard let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, text.count < 2000, !text.contains(where: \.isWhitespace) else { return nil }
        let lower = text.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") || lower.hasPrefix("www.") else { return nil }
        return AppDelegate.linkURL(from: text)
    }
    private func pasteOrLink() {
        let range = selectedRange()
        if range.length > 0, let url = Self.clipboardLink() {
            setLink(url, in: range)
            setSelectedRange(NSRange(location: NSMaxRange(range), length: 0))   // the caret goes after the linked words
        } else { super.pasteAsPlainText(nil) }
    }
    override func paste(_ sender: Any?) { pasteOrLink() }
    override func pasteAsPlainText(_ sender: Any?) { pasteOrLink() }
    /// ⌘-click on a link opens it (a plain click places the caret, as in any editor).
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let address = linkAddress(at: characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))), let url = URL(string: address) {
            NSWorkspace.shared.open(url); return
        }
        super.mouseDown(with: event)
    }
    /// Slidy draws the text itself: NSTextView cuts glyphs at the top of a tight line box, which removed
    /// stacked Vietnamese accents (Ế, Ẫ) in headings. The layout manager draws them whole.
    override func draw(_ dirtyRect: NSRect) {
        guard let manager = layoutManager, let container = textContainer else { super.draw(dirtyRect); return }
        let range = manager.glyphRange(for: container)
        manager.drawBackground(forGlyphRange: range, at: textContainerOrigin)
        manager.drawGlyphs(forGlyphRange: range, at: textContainerOrigin)
    }
    // Accents sit outside their line box, so a partial redraw would leave them stale: always redraw the whole editor.
    override func setNeedsDisplay(_ invalidRect: NSRect) { super.setNeedsDisplay(bounds) }
    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) { super.setNeedsDisplay(bounds, avoidAdditionalLayout: flag) }

    /// A paragraph that is a list item starts with its marker and a tab: "•<tab>" or "2.<tab>".
    static func marker(in line: String) -> (length: Int, numbered: Bool)? {
        if line.hasPrefix("•\t") { return (2, false) }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, digits.count < 4, line.dropFirst(digits.count).hasPrefix(".\t") else { return nil }
        return (digits.count + 2, true)
    }
    private var lines: [String] { string.components(separatedBy: "\n") }
    var bulletRows: Set<Int> { Set(lines.enumerated().compactMap { Self.marker(in: $0.element) != nil ? $0.offset : nil }) }
    var numberedRows: Set<Int> { Set(lines.enumerated().compactMap { Self.marker(in: $0.element)?.numbered == true ? $0.offset : nil }) }
    var plainText: String {
        lines.map { line in Self.marker(in: line).map { String(line.dropFirst($0.length)) } ?? line }.joined(separator: "\n")
    }
    /// The text of the current line before the caret.
    private var linePrefixRange: NSRange {
        let text = string as NSString
        let end = selectedRange().location
        let newline = text.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: end))
        let start = newline.location == NSNotFound ? 0 : NSMaxRange(newline)
        return NSRange(location: start, length: end - start)
    }
    private var currentLineRange: NSRange { (string as NSString).lineRange(for: NSRange(location: selectedRange().location, length: 0)) }

    /// Numbered items count 1, 2, 3... within each run of consecutive numbered lines (the first one keeps its number).
    func renumber() {
        guard !renumbering, let storage = textStorage else { return }
        renumbering = true; defer { renumbering = false }
        let selection = selectedRange()
        var expected: Int?
        var shift = 0
        var location = 0
        var edits: [(NSRange, String)] = []
        for line in lines {
            if let marker = Self.marker(in: line), marker.numbered {
                let current = Int(line.prefix(marker.length - 2)) ?? 1
                let number = expected ?? current
                if number != current { edits.append((NSRange(location: location, length: marker.length - 2), String(number))) }
                expected = number + 1
            } else { expected = nil }
            location += (line as NSString).length + 1
        }
        guard !edits.isEmpty else { return }
        for (range, text) in edits.reversed() { storage.replaceCharacters(in: range, with: text) }
        for (range, text) in edits where range.location < selection.location { shift += text.count - range.length }
        setSelectedRange(NSRange(location: max(0, selection.location + shift), length: selection.length))
    }
    override func didChangeText() { super.didChangeText(); removeStrayMarkers(); renumber(); onTextChange?() }
    private var knownLineCount: Int?
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); knownLineCount = lines.count }
    /// Joining two lines (deleting the line break) can leave the lower line's marker ("2.<tab>" or "•<tab>") in the middle of the
    /// joined text. A marker belongs to the start of a line only, so such a leftover is dropped (the line break typed next
    /// then starts a clean item instead of a doubled "2. 2.").
    private func removeStrayMarkers() {
        let count = lines.count
        defer { knownLineCount = count }
        guard let before = knownLineCount, count < before, !renumbering, let storage = textStorage,
              let regex = try? NSRegularExpression(pattern: "(?:[0-9]{1,3}\\.|•)\\t") else { return }
        var strays: [NSRange] = []
        var location = 0
        for line in lines {
            let text = line as NSString
            let start = Self.marker(in: line)?.length ?? 0
            if start < text.length {
                for match in regex.matches(in: line, range: NSRange(location: start, length: text.length - start)) {
                    strays.append(NSRange(location: location + match.range.location, length: match.range.length))
                }
            }
            location += text.length + 1
        }
        guard !strays.isEmpty else { return }
        renumbering = true; defer { renumbering = false }
        var caret = selectedRange().location
        for range in strays.reversed() {
            storage.replaceCharacters(in: range, with: "")
            if caret > range.location { caret -= min(range.length, caret - range.location) }
        }
        setSelectedRange(NSRange(location: caret, length: 0))
    }

    override func keyDown(with event: NSEvent) {
        let prefix = (string as NSString).substring(with: linePrefixRange)
        let line = (string as NSString).substring(with: currentLineRange).trimmingCharacters(in: .newlines)
        if event.keyCode == 53 { finish?(false) }
        else if event.keyCode == 51, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, selectedRange().length == 0,
                let marker = Self.marker(in: prefix), prefix.count == marker.length {
            // Backspace right after a list marker removes the whole marker (the item becomes a plain line), as in any editor.
            insertText("", replacementRange: linePrefixRange)
        }
        else if event.keyCode == 36 && event.modifierFlags.contains(.shift) { insertText("\u{2028}", replacementRange: selectedRange()) }
        else if event.keyCode == 36, let marker = Self.marker(in: prefix) {
            if line.count == marker.length && selectedRange().length == 0 {
                // Return on an empty list item leaves the list.
                insertText("", replacementRange: linePrefixRange)
            } else {
                let next = marker.numbered ? "\((Int(prefix.prefix(marker.length - 2)) ?? 0) + 1).\t" : "•\t"
                insertText("\n" + next, replacementRange: selectedRange())
                applyListStyleToCurrentLine(numbered: marker.numbered)
            }
        } else if event.characters == " ", selectedRange().length == 0, prefix == "-" {
            insertText("•\t", replacementRange: linePrefixRange)
            applyListStyleToCurrentLine(numbered: false)
        } else if event.characters == " ", selectedRange().length == 0, let number = Self.typedNumber(prefix) {
            // "1." followed by a space starts a numbered list ("1" without the dot does not).
            insertText("\(number).\t", replacementRange: linePrefixRange)
            applyListStyleToCurrentLine(numbered: true)
        } else { super.keyDown(with: event) }
    }
    /// A line that just became a list item gets what the rendered list will have (and what is saved when the edit ends):
    /// line height 1.2 × the font size, the rest of the standard pitch as space before, and the hanging indent.
    /// Display only: the file gets the same values from `applyListLineSpacing` when the edit finishes.
    private func applyListStyleToCurrentLine(numbered: Bool) {
        guard let storage = textStorage, storage.length > 0 else { return }
        let range = currentLineRange
        guard range.length > 0 else { return }
        let size = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont)?.pointSize ?? 24
        let style = ((storage.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
        let left: CGFloat = numbered ? 27 : 22.5
        style.minimumLineHeight = size * CGFloat(Presentation.listLineFactor); style.maximumLineHeight = size * CGFloat(Presentation.listLineFactor)
        style.paragraphSpacingBefore = range.location == 0 ? 0 : size * CGFloat(Presentation.listGapFactor)
        style.paragraphSpacing = 0
        style.headIndent = left; style.firstLineHeadIndent = 0
        style.tabStops = [NSTextTab(textAlignment: .left, location: left)]; style.defaultTabInterval = 36
        storage.addAttribute(.paragraphStyle, value: style, range: range)
        // What is typed next (Return continues the list) always carries the gap, even when this line is the first one.
        let next = style.mutableCopy() as! NSMutableParagraphStyle
        next.paragraphSpacingBefore = size * CGFloat(Presentation.listGapFactor)
        var typing = typingAttributes
        typing[.paragraphStyle] = next
        typingAttributes = typing
        needsDisplay = true
    }
    /// "1." or "12." typed alone at the start of a line (the dot is required).
    static func typedNumber(_ prefix: String) -> Int? {
        guard prefix.hasSuffix(".") else { return nil }
        let digits = String(prefix.dropLast())
        guard !digits.isEmpty, digits.count < 3, digits.first != "0", digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(digits)
    }
}
