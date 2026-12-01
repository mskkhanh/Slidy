import AppKit

/// Italic for attributed text. A font with an italic face uses it; any other font is slanted (synthesized oblique),
/// so italic is always visible. `.slidyItalic` records the state, whichever way it is drawn.
enum Italic {
    static let slant = 0.2
    private static func hasTrait(_ font: NSFont) -> Bool { NSFontManager.shared.traits(of: font).contains(.italicFontMask) }
    static func isOn(_ attributes: [NSAttributedString.Key: Any]) -> Bool {
        if let flag = attributes[.slidyItalic] as? Bool { return flag }
        return ((attributes[.font] as? NSFont).map(hasTrait) ?? false) || ((attributes[.obliqueness] as? Double) ?? 0) > 0
    }
    static func set(_ on: Bool, in attributes: inout [NSAttributedString.Key: Any]) {
        attributes[.slidyItalic] = on
        attributes[.obliqueness] = nil
        guard let font = attributes[.font] as? NSFont else { return }
        let manager = NSFontManager.shared
        if !on { attributes[.font] = manager.convert(font, toNotHaveTrait: .italicFontMask); return }
        let italic = manager.convert(font, toHaveTrait: .italicFontMask)
        // The italic face must not cost the weight (a family may have an italic but no bold italic).
        let bold = manager.traits(of: font).contains(.boldFontMask)
        if hasTrait(italic), manager.traits(of: italic).contains(.boldFontMask) == bold { attributes[.font] = italic }
        else { attributes[.obliqueness] = slant }
    }
    static func set(_ on: Bool, in text: NSMutableAttributedString, range: NSRange) {
        var parts: [([NSAttributedString.Key: Any], NSRange)] = []
        text.enumerateAttributes(in: range) { attributes, part, _ in parts.append((attributes, part)) }
        for (attributes, part) in parts {
            var changed = attributes
            set(on, in: &changed)
            text.setAttributes(changed, range: part)
        }
    }
}

extension NSAttributedString.Key {
    static let slidyItalic = NSAttributedString.Key("slidyItalic")
}
