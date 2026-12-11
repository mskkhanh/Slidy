import AppKit

// Draws the Slidy app icon (1024x1024 PNG): a soft white projection screen on charcoal.
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
    CGColor(srgbRed: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let radius = 0.2237 * tile.width
let outline = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
let bottom = CGPoint(x: tile.midX, y: tile.minY)
let top = CGPoint(x: tile.midX, y: tile.maxY)
let charcoalBase = rgb(13, 13, 14)
let charcoal = CGGradient(colorsSpace: colorSpace,
                          colors: [charcoalBase, rgb(23, 23, 24), rgb(32, 32, 33)] as CFArray,
                          locations: [0, 0.56, 1])!

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: CGColor(gray: 0, alpha: 0.27))
context.setFillColor(charcoalBase)
context.addPath(outline)
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(outline)
context.clip()
context.drawLinearGradient(charcoal, start: bottom, end: top, options: [])
context.restoreGState()

let rimWidth: CGFloat = 11
let rim = tile.insetBy(dx: rimWidth / 2, dy: rimWidth / 2)
let rimRadius = radius - rimWidth / 2
let rimLight = CGGradient(colorsSpace: colorSpace,
                          colors: [CGColor(gray: 1, alpha: 0.08), CGColor(gray: 1, alpha: 0.19)] as CFArray,
                          locations: [0, 1])!
context.saveGState()
context.addPath(CGPath(roundedRect: rim, cornerWidth: rimRadius, cornerHeight: rimRadius, transform: nil))
context.setLineWidth(rimWidth)
context.replacePathWithStrokedPath()
context.clip()
context.drawLinearGradient(rimLight, start: bottom, end: top, options: [])
context.restoreGState()

let screenTop: CGFloat = 697
let screenBottom: CGFloat = 391
context.move(to: CGPoint(x: 283, y: screenTop))
context.addLine(to: CGPoint(x: 741, y: screenTop))

context.move(to: CGPoint(x: 309, y: screenTop))
context.addLine(to: CGPoint(x: 309, y: 458))
context.addQuadCurve(to: CGPoint(x: 375, y: screenBottom), control: CGPoint(x: 309, y: screenBottom))
context.addLine(to: CGPoint(x: 649, y: screenBottom))
context.addQuadCurve(to: CGPoint(x: 715, y: 458), control: CGPoint(x: 715, y: screenBottom))
context.addLine(to: CGPoint(x: 715, y: screenTop))

context.move(to: CGPoint(x: 437, y: 299))
context.addLine(to: CGPoint(x: tile.midX, y: screenBottom))
context.addLine(to: CGPoint(x: 587, y: 299))

context.setStrokeColor(rgb(227, 228, 230))
context.setLineWidth(42)
context.setLineCap(.round)
context.setLineJoin(.round)
context.strokePath()

let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
