// Renders extra icon artwork into Resources/Icons. None of it is used by the
// picker; it's here for later (an app icon, a website, a README badge).
//   scripts/icons.sh
//
// - OKLCHSwatch: a classic square color-swatch card (color block on top,
//   white strip below with "OKLCH" and the value), as PNGs, an .iconset
//   and an .icns. Color: oklch(66.6% 0.0337 345.61).
// - picker-toolbar-icon: the Colors window toolbar icon the picker uses (ring,
//   white center, dark checkmark), and variants: picker-ring-check (light and
//   dark, transparent center) and the plain picker-ring.
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Resources/Icons")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let swatchColor = OKLCH(l: 0.666, c: 0.0337, h: 345.61)
let swatchValue = "66.6% 0.0337 345.61"

/// Renders `draw` into a Display P3 PNG of `pixels` × `pixels`.
func png(_ pixels: Int, _ name: String, in dir: URL = outDir, _ draw: (NSRect) -> Void) {
    let space = CGColorSpace(name: CGColorSpace.displayP3)!
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    draw(NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
}

/// The swatch card on a square canvas. Text is left out below 64 px, where
/// it would only be noise.
func drawSwatch(in canvas: NSRect) {
    let s = canvas.width / 1024  // designed on a 1024 grid
    let card = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let corner = 14 * s
    let shape = NSBezierPath(roundedRect: card, xRadius: corner, yRadius: corner)

    // Soft drop shadow, then the white card.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = 28 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    NSColor.white.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Color block on top, white strip (the card) below.
    let stripHeight = 250 * s
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    DisplayColor.nsColor(for: swatchColor).setFill()
    NSRect(x: card.minX, y: card.minY + stripHeight, width: card.width, height: card.height - stripHeight).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Hairline edge so the white strip holds its shape on white backgrounds.
    NSColor(white: 0, alpha: 0.12).setStroke()
    let edge = NSBezierPath(roundedRect: card.insetBy(dx: 0.5 * s, dy: 0.5 * s), xRadius: corner, yRadius: corner)
    edge.lineWidth = max(1, 2 * s)
    edge.stroke()

    guard canvas.width >= 64 else { return }
    let ink = NSColor(white: 0.08, alpha: 1)
    let title = NSAttributedString(string: "OKLCH", attributes: [
        .font: NSFont(name: "HelveticaNeue-Bold", size: 96 * s) ?? .boldSystemFont(ofSize: 96 * s),
        .foregroundColor: ink, .kern: 1.5 * s,
    ])
    let value = NSAttributedString(string: swatchValue, attributes: [
        .font: NSFont(name: "HelveticaNeue", size: 58 * s) ?? .systemFont(ofSize: 58 * s),
        .foregroundColor: ink,
    ])
    let left = card.minX + 52 * s
    value.draw(at: NSPoint(x: left, y: card.minY + 40 * s))
    title.draw(at: NSPoint(x: left, y: card.minY + 40 * s + value.size().height + 2 * s))
}

// Swatch: a 1024 preview, every .iconset size, and an .icns.
png(1024, "OKLCHSwatch-1024.png", drawSwatch)
let iconset = outDir.appendingPathComponent("OKLCHSwatch.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    png(size, "icon_\(size)x\(size).png", in: iconset, drawSwatch)
    png(size * 2, "icon_\(size)x\(size)@2x.png", in: iconset, drawSwatch)
}

// Ring: plain, and with a checkmark for light and dark backgrounds.
for (pixels, suffix) in [(32, ""), (64, "@2x"), (512, "-512")] {
    png(pixels, "picker-ring\(suffix).png") { ToolbarIcon.drawRing(in: $0) }
    png(pixels, "picker-ring-check\(suffix).png") { ToolbarIcon.drawRing(in: $0, checkmarkColor: NSColor(white: 0.15, alpha: 1)) }
    png(pixels, "picker-ring-check-dark\(suffix).png") { ToolbarIcon.drawRing(in: $0, checkmarkColor: NSColor(white: 0.95, alpha: 1)) }
    // The version the picker uses: white center, works on light and dark.
    png(pixels, "picker-toolbar-icon\(suffix).png") { rect in
        ToolbarIcon.drawRing(in: rect, checkmarkColor: NSColor(white: 0.15, alpha: 1), centerColor: NSColor(white: 0.98, alpha: 1))
    }
}
print("Wrote icons to \(outDir.path)")
