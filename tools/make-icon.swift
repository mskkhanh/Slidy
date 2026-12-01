import AppKit

// Draws the Slidy app icon (1024x1024 PNG): a light "S" on a charcoal rounded square,
// laid out like the Kit app's "K" icon (824 tile, soft shadow, glyph 49% of the tile).
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let context = NSGraphicsContext.current!.cgContext

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    NSColor(deviceRed: r / 255, green: g / 255, blue: b / 255, alpha: a).cgColor
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let radius: CGFloat = 0.2237 * 824
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: rgb(0, 0, 0, 70.0 / 255))
context.setFillColor(rgb(36, 39, 43))
context.addPath(CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil))
context.fillPath()
context.restoreGState()

// The S outline from the system font, scaled to the glyph height and centred.
let font = NSFont.systemFont(ofSize: 600, weight: .semibold) as CTFont
var character: UniChar = 0x53
var glyph: CGGlyph = 0
CTFontGetGlyphsForCharacters(font, &character, &glyph, 1)
let outline = CTFontCreatePathForGlyph(font, glyph, nil)!
let box = outline.boundingBoxOfPath
let scale = 0.49 * tile.height / box.height
var transform = CGAffineTransform(translationX: 512, y: 512).scaledBy(x: scale, y: scale)
    .translatedBy(x: -box.midX, y: -box.midY)
context.setFillColor(rgb(233, 234, 238))
context.addPath(outline.copy(using: &transform)!)
context.fillPath()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
