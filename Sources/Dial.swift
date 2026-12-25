// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The volume dial shared by the menu-bar glyph and the on-screen indicator,
/// drawn like the Output knob on the Scarlett: a knob ring with a continuous lit
/// arc around it, brightest at the start and fading out as it reaches the level.
enum Dial {
    private static let startAngle: CGFloat = 225  // degrees; the sweep runs clockwise
    private static let sweep: CGFloat = 270
    private static let arcRadiusRatio: CGFloat = 0.84

    /// Horizontal and vertical offset from the centre to the arc's two ends (which sit
    /// symmetrically below the knob), for a dial drawn with the given radius.
    static func arcEndOffset(radius r: CGFloat) -> (dx: CGFloat, dy: CGFloat) {
        let a = (startAngle - 180) * .pi / 180  // the ends sit this far below horizontal
        return (r * arcRadiusRatio * cos(a), r * arcRadiusRatio * sin(a))
    }

    /// - Parameters:
    ///   - level: 0...1, or nil when unknown.
    ///   - number: shown inside the knob, to say which output the dial is for.
    static func draw(in rect: NSRect, level: Double?, muted: Bool, number: Int? = nil, color: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let arcRadius = r * arcRadiusRatio
        let line = r * 0.17  // one stroke width for the arc, the knob ring and the slash
        let shown = muted ? 0 : min(max(level ?? 0, 0), 1)

        func radians(_ deg: CGFloat) -> CGFloat { deg * .pi / 180 }

        // The arc covers the whole sweep: solid at the start, fading to a faint track at
        // the level, and staying faint to the end, so there's no hard cut-off. It's one
        // clipped conic gradient, which runs counter-clockwise from the level.
        let end = startAngle - sweep * CGFloat(shown)
        let arc = CGMutablePath()
        arc.addArc(center: c, radius: arcRadius, startAngle: radians(startAngle),
                   endAngle: radians(startAngle - sweep), clockwise: true)
        let outline = arc.copy(strokingWithWidth: line, lineCap: .round, lineJoin: .round, miterLimit: 1)
        let solid = color.withAlphaComponent(1).cgColor
        let faint = color.withAlphaComponent(0.15).cgColor

        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        if shown > 0 {
            // Fractions of a full turn, counter-clockwise from the level: the lit part, then
            // the start's cap (solid), the gap at the bottom (no ink), then the faint track.
            let lit = sweep * CGFloat(shown) / 360
            let stops: [CGFloat] = [0, lit, lit + 0.05, lit + 0.2, 1]
            if let gradient = CGGradient(colorsSpace: nil, colors: [faint, solid, solid, faint, faint] as CFArray,
                                         locations: stops) {
                SVDrawConicGradient(ctx, gradient, c, radians(end))
            }
        } else {
            ctx.setFillColor(faint)
            ctx.fill(rect)
        }
        ctx.restoreGState()

        ctx.beginTransparencyLayer(auxiliaryInfo: nil)  // keeps the slash's clear edge to the knob
        // Knob ring, like the Scarlett's Output knob (no pointer: the arc shows the level).
        let k = r * 0.42
        let knob = NSBezierPath(ovalIn: NSRect(x: c.x - k, y: c.y - k, width: k * 2, height: k * 2))
        knob.lineWidth = line
        color.setStroke()
        knob.stroke()
        if let number {
            // Centred on the digits' own height, not the line's.
            let base = NSFont.systemFont(ofSize: k * 1.15, weight: .bold)
            let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 0) } ?? base
            let text = NSAttributedString(string: "\(number)", attributes: [.font: font, .foregroundColor: color])
            text.draw(at: NSPoint(x: c.x - text.size().width / 2, y: c.y - font.capHeight / 2 + font.descender))
        }
        if muted {
            let slash = NSBezierPath()
            slash.lineCapStyle = .round
            if number == nil {
                slash.move(to: NSPoint(x: c.x - k * 0.7, y: c.y - k * 0.7))
                slash.line(to: NSPoint(x: c.x + k * 0.7, y: c.y + k * 0.7))
                slash.lineWidth = line
            } else {
                // Around a number, the slash cuts through the knob on both sides, with a
                // clear edge, and leaves the number whole.
                for side in [-1.0, 1.0] as [CGFloat] {
                    slash.move(to: NSPoint(x: c.x + side * k * 0.66, y: c.y + side * k * 0.66))
                    slash.line(to: NSPoint(x: c.x + side * k * 1.08, y: c.y + side * k * 1.08))
                }
                slash.lineWidth = line * 1.7
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                slash.stroke()
                ctx.restoreGState()
                slash.lineWidth = line * 0.75
            }
            color.setStroke()
            slash.stroke()
        }
        ctx.endTransparencyLayer()
    }
}

/// The menu-bar glyph: the dial as a template image, so the menu bar doubles
/// as a volume readout.
enum MenuBarIcon {
    static func image(level: Double?, muted: Bool = false) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            Dial.draw(in: rect, level: level, muted: muted, color: .black)
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Scarlett Volume"
        return img
    }
}
