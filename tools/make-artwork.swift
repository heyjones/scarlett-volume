// SPDX-License-Identifier: GPL-3.0-or-later
//
// Draws the Scarlett Volume artwork with the app's own dial (Sources/Dial.swift),
// so the icon and README header match the menu bar and the on-screen indicator.
// Run it with tools/make-artwork.sh. Writes Resources/AppIcon.icns and docs/header.png.

import AppKit

let graphiteTop = NSColor(srgbRed: 0.17, green: 0.18, blue: 0.20, alpha: 1)
let graphiteBottom = NSColor(srgbRed: 0.07, green: 0.075, blue: 0.085, alpha: 1)
let iconLevel = 0.7

/// macOS-style rounded-square tile with the dial in white, like the light ring
/// around the Scarlett's Output knob.
func drawIcon(size s: CGFloat) {
    // Apple's icon grid: the tile is ~80% of the canvas, with a margin for shadow.
    let inset = s * 0.1
    let tile = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.35)
    shadow.shadowBlurRadius = s * 0.025
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.set()
    graphiteBottom.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: graphiteTop, ending: graphiteBottom)!.draw(in: shape, angle: -90)
    NSColor(white: 1, alpha: 0.08).setStroke()
    shape.lineWidth = max(1, s * 0.004)
    shape.stroke()

    let d = tile.width * 0.66
    Dial.draw(in: NSRect(x: tile.midX - d / 2, y: tile.midY - d / 2, width: d, height: d),
              level: iconLevel, muted: false, color: .white)
}

func png(width: Int, height: Int, _ draw: () -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments[1])

// App icon
let iconset = fm.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try png(width: px, height: px) { drawIcon(size: CGFloat(px)) }.write(to: iconset.appendingPathComponent(name))
    }
}
try fm.createDirectory(at: root.appendingPathComponent("Resources"), withIntermediateDirectories: true)
let icns = root.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try p.run()
p.waitUntilExit()
print("Wrote Resources/AppIcon.icns")

// README header, at 2x for sharp display on GitHub.
let (hw, hh) = (1280, 400)
let header = png(width: hw * 2, height: hh * 2) {
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: 2, y: 2)
    let bg = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: hw, height: hh), xRadius: 28, yRadius: 28)
    NSGradient(starting: graphiteTop, ending: graphiteBottom)!.draw(in: bg, angle: -90)

    ctx.saveGState()
    ctx.translateBy(x: 90, y: 50)
    drawIcon(size: 300)
    ctx.restoreGState()

    NSAttributedString(string: "Scarlett Volume", attributes: [
        .font: NSFont.systemFont(ofSize: 84, weight: .bold),
        .foregroundColor: NSColor.white,
        .kern: -1.5,
    ]).draw(at: NSPoint(x: 440, y: 196))
    NSAttributedString(string: "Mac volume keys for the Focusrite Scarlett 4th Gen", attributes: [
        .font: NSFont.systemFont(ofSize: 32, weight: .medium),
        .foregroundColor: NSColor(white: 1, alpha: 0.7),
    ]).draw(at: NSPoint(x: 444, y: 140))
    NSAttributedString(string: "16i16  ·  18i16  ·  18i20", attributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 24, weight: .regular),
        .foregroundColor: NSColor(white: 1, alpha: 0.4),
    ]).draw(at: NSPoint(x: 446, y: 92))
}
try fm.createDirectory(at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)
try header.write(to: root.appendingPathComponent("docs/header.png"))
print("Wrote docs/header.png")

// Social preview for link cards (GitHub: Settings → Social preview), 1280x640, full bleed.
let social = png(width: 1280, height: 640) {
    NSGradient(starting: graphiteTop, ending: graphiteBottom)!.draw(in: NSRect(x: 0, y: 0, width: 1280, height: 640), angle: -90)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.saveGState()
    ctx.translateBy(x: 70, y: 130)
    drawIcon(size: 380)
    ctx.restoreGState()
    NSAttributedString(string: "Scarlett Volume", attributes: [
        .font: NSFont.systemFont(ofSize: 76, weight: .bold), .foregroundColor: NSColor.white, .kern: -1.5,
    ]).draw(at: NSPoint(x: 480, y: 340))
    NSAttributedString(string: "Mac volume keys for the\nFocusrite Scarlett 4th Gen", attributes: [
        .font: NSFont.systemFont(ofSize: 36, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.7),
    ]).draw(at: NSPoint(x: 484, y: 220))
    NSAttributedString(string: "16i16 · 18i16 · 18i20   ·   free & open source", attributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .regular), .foregroundColor: NSColor(white: 1, alpha: 0.4),
    ]).draw(at: NSPoint(x: 486, y: 160))
}
try social.write(to: root.appendingPathComponent("docs/social-preview.png"))
print("Wrote docs/social-preview.png")
