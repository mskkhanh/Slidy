import AppKit

/// Slide colors the editor can write: the slide's own background and the colors of its text runs.
/// Light and dark text follow the deck's style: dark slides use cream text with a yellow accent, light slides ink with honey.
enum SlideInk {
    static let cream = NSColor(hex: "FBF8F1"), ink = NSColor(hex: "1F2937")
    private static let toLightTable = ["1F2937": "FBF8F1", "4B5563": "D6CFC0", "9A5B00": "F5B83D", "000000": "FBF8F1"]
    private static let toDarkTable = ["FBF8F1": "1F2937", "FFFFFF": "1F2937", "D6CFC0": "4B5563", "F5B83D": "9A5B00", "E8A317": "9A5B00"]
    /// WCAG relative luminance.
    static func luminance(_ color: NSColor) -> Double {
        let c = color.usingColorSpace(.sRGB) ?? .black
        func linear(_ v: CGFloat) -> Double { let x = Double(v); return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
    }
    static func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    /// A background that cream text reads better on than ink.
    static func isDark(_ background: NSColor) -> Bool { contrast(background, cream) > contrast(background, ink) }
    static func isLight(_ color: NSColor) -> Bool { luminance(color) > 0.3 }
    /// The same text color on the other side (light text for a dark slide, or the reverse); nil when it is already on that side.
    static func remap(_ color: NSColor, toLight: Bool) -> NSColor? {
        guard isLight(color) != toLight else { return nil }
        if let hex = (toLight ? toLightTable : toDarkTable)[color.hex] { return NSColor(hex: hex) }
        let c = color.usingColorSpace(.sRGB) ?? .black
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s > 0.5, (0.06...0.16).contains(h) { return NSColor(hex: toLight ? "F5B83D" : "9A5B00") }   // honey accent
        if s < 0.3 { return NSColor(hex: toLight ? (b < 0.3 ? "FBF8F1" : "D6CFC0") : (b > 0.85 ? "1F2937" : "4B5563")) }
        return NSColor(hue: h, saturation: toLight ? min(s, 0.55) : s, brightness: toLight ? max(b, 0.85) : min(b, 0.35), alpha: 1)
    }
}

enum SlideTextMode {
    case auto, light, dark
    case custom(NSColor)
}

extension Presentation {
    /// Replaces the slide's own background with a plain color (a background inherited from the layout is overridden).
    func setBackground(_ color: NSColor, of slide: Slide) {
        guard let cSld = slide.document.rootElement()?.child("cSld") else { return }
        cSld.child("bg")?.detach()
        cSld.insertChild(fragment("<p:bg><p:bgPr><a:solidFill><a:srgbClr val=\"\(color.hex)\"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>"), at: 0)
        slide.background = color
    }
    /// Recolors the text of the slide. `auto` changes only the text that no longer reads on the slide's background.
    /// Text inside a shape or table cell that has its own fill is left alone: it sits on that fill, not on the slide.
    func recolorText(of slide: Slide, _ mode: SlideTextMode) {
        let background = slide.background
        let fallback = colors["dk1"] ?? .black
        for node in slide.tree.descendants("rPr") + slide.tree.descendants("endParaRPr") + slide.tree.descendants("defRPr") {
            if Self.sitsOnOwnFill(node) { continue }
            let explicit = color(node.child("solidFill"))
            var target: NSColor?
            switch mode {
            case .custom(let value): target = value
            case .light, .dark:
                if explicit == nil, node.child("hlinkClick") != nil { continue }
                target = SlideInk.remap(explicit ?? fallback, toLight: { if case .light = mode { return true }; return false }())
            case .auto:
                if explicit == nil, node.child("hlinkClick") != nil { continue }
                let current = explicit ?? fallback
                if SlideInk.contrast(current, background) < 3 { target = SlideInk.remap(current, toLight: SlideInk.isDark(background)) }
            }
            if let target, explicit?.hex != target.hex { Self.setFill(target, in: node) }
        }
    }
    private static func sitsOnOwnFill(_ node: XMLElement) -> Bool {
        var parent = node.parent as? XMLElement
        while let element = parent {
            if element.localName == "sp" { return ["solidFill", "gradFill", "pattFill"].contains { element.child("spPr")?.child($0) != nil } }
            if element.localName == "tc" { return element.child("tcPr")?.child("solidFill") != nil }
            parent = element.parent as? XMLElement
        }
        return false
    }
    private static func setFill(_ color: NSColor, in properties: XMLElement) {
        let fill = fragment("<a:solidFill><a:srgbClr val=\"\(color.hex)\"/></a:solidFill>")
        if let old = properties.child("solidFill") {
            let position = old.index; old.detach(); properties.insertChild(fill, at: position)
        } else if let first = properties.elements.first(where: { $0.localName != "ln" }) {
            properties.insertChild(fill, at: first.index)
        } else { properties.addChild(fill) }
    }
    /// Parses the slide again after its XML changed, keeping the Fade settings, which live outside the XML until saved.
    func reparse(_ slide: Slide) throws {
        let settings = slide.items.map { ($0.id, $0.fade, $0.duration, $0.order, $0.paragraphDurations, $0.fadeGroup) }
        try parse(slide)
        for (id, fade, duration, order, paragraphDurations, group) in settings {
            if let item = slide.items.first(where: { $0.id == id }) { item.fade = fade; item.duration = duration; item.order = order; item.paragraphDurations = paragraphDurations; item.fadeGroup = group }
        }
    }
}
