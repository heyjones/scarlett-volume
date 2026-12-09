// SPDX-License-Identifier: GPL-3.0-or-later
//
// Draws the Scarlett Volume artwork: the app icon and the README header.
//   swift tools/make-artwork.swift
// Writes Resources/AppIcon.icns and docs/header.png.

import AppKit

let teal = NSColor(srgbRed: 0.18, green: 0.83, blue: 0.75, alpha: 1)   // #2DD4BF
let sky = NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 1)    // #38BDF8
let graphiteTop = NSColor(srgbRed: 0.17, green: 0.19, blue: 0.23, alpha: 1)
let graphiteBottom = NSColor(srgbRed: 0.07, green: 0.08, blue: 0.10, alpha: 1)

/// The dial: 16 ticks over a 270° sweep, the first `lit` of them in the accent.
func drawDial(in rect: NSRect, lit: Int = 11, total: Int = 16) {
    let c = NSPoint(x: rect.midX, y: rect.midY)
    let r = rect.width / 2
    let start = 225.0, sweep = 270.0 // degrees, clockwise from lower left

    // Ticks
    for i in 0..<total {
        let t = Double(i) / Double(total - 1)
        let a = (start - t * sweep) * .pi / 180
        let inner = r * 0.74, outer = r * (i < lit ? 0.97 : 0.93)
        let p = NSBezierPath()
        p.move(to: NSPoint(x: c.x + cos(a) * inner, y: c.y + sin(a) * inner))
        p.line(to: NSPoint(x: c.x + cos(a) * outer, y: c.y + sin(a) * outer))
        p.lineWidth = r * 0.075
        p.lineCapStyle = .round
        if i < lit {
            // The fade runs across the lit ticks, so the current level is always solid.
            let f = lit > 1 ? Double(i) / Double(lit - 1) : 1
            teal.blended(withFraction: t * 1.3, of: sky)!.withAlphaComponent(0.15 + 0.85 * f).setStroke()
        } else {
            NSColor(white: 1, alpha: 0.09).setStroke()
        }
        p.stroke()
    }

    // Knob with a soft shadow
    let knobR = r * 0.56
    let knob = NSBezierPath(ovalIn: NSRect(x: c.x - knobR, y: c.y - knobR, width: knobR * 2, height: knobR * 2))
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.55)
    shadow.shadowBlurRadius = r * 0.12
    shadow.shadowOffset = NSSize(width: 0, height: -r * 0.05)
    shadow.set()
    NSColor(white: 0.2, alpha: 1).setFill()
    knob.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: NSColor(white: 0.34, alpha: 1), ending: NSColor(white: 0.14, alpha: 1))!.draw(in: knob, angle: -90)
    NSColor(white: 1, alpha: 0.10).setStroke()
    knob.lineWidth = r * 0.015
    knob.stroke()

    // Indicator pointing at the last lit tick
    let t = Double(lit - 1) / Double(total - 1)
    let a = (start - t * sweep) * .pi / 180
    let ind = NSBezierPath()
    ind.move(to: NSPoint(x: c.x + cos(a) * knobR * 0.35, y: c.y + sin(a) * knobR * 0.35))
    ind.line(to: NSPoint(x: c.x + cos(a) * knobR * 0.78, y: c.y + sin(a) * knobR * 0.78))
    ind.lineWidth = r * 0.07
    ind.lineCapStyle = .round
    sky.setStroke()
    ind.stroke()
}

/// macOS-style rounded-square tile with the dial.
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
    shape.lineWidth = s * 0.004
    shape.stroke()

    let d = tile.width * 0.72
    drawDial(in: NSRect(x: tile.midX - d / 2, y: tile.midY - d / 2, width: d, height: d))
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
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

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
print("Wrote \(icns.path)")

// README header (2x for sharp display on GitHub)
let (hw, hh) = (1280, 400)
let headerData = png(width: hw * 2, height: hh * 2) {
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: 2, y: 2)
    let bg = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: hw, height: hh), xRadius: 28, yRadius: 28)
    NSGradient(starting: graphiteTop, ending: graphiteBottom)!.draw(in: bg, angle: -90)

    ctx.saveGState()
    ctx.translateBy(x: 90, y: 50)
    drawIcon(size: 300)
    ctx.restoreGState()

    let title = NSAttributedString(string: "Scarlett Volume", attributes: [
        .font: NSFont.systemFont(ofSize: 84, weight: .bold),
        .foregroundColor: NSColor.white,
        .kern: -1.5,
    ])
    title.draw(at: NSPoint(x: 440, y: 196))
    let sub = NSAttributedString(string: "Mac volume keys for the Focusrite Scarlett 4th Gen", attributes: [
        .font: NSFont.systemFont(ofSize: 32, weight: .medium),
        .foregroundColor: teal,
    ])
    sub.draw(at: NSPoint(x: 444, y: 140))
    let note = NSAttributedString(string: "16i16  ·  18i16  ·  18i20", attributes: [
        .font: NSFont.monospacedSystemFont(ofSize: 24, weight: .regular),
        .foregroundColor: NSColor(white: 1, alpha: 0.45),
    ])
    note.draw(at: NSPoint(x: 446, y: 92))
}
try fm.createDirectory(at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)
try headerData.write(to: root.appendingPathComponent("docs/header.png"))
print("Wrote docs/header.png")
