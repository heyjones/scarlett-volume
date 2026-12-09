// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The menu-bar glyph: the app icon's dial as a template image. Lit ticks
/// show the current level, so the menu bar doubles as a volume readout.
enum MenuBarIcon {
    /// - Parameter lit: ticks to light (0...16), or nil when the level is unknown.
    static func image(lit: Int?, muted: Bool = false) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let c = NSPoint(x: rect.midX, y: rect.midY)
            let r = rect.width / 2 - 0.5
            let total = 16
            let shown = lit ?? 0
            for i in 0..<total {
                let t = Double(i) / Double(total - 1)
                let a = (225 - t * 270) * .pi / 180
                let on = !muted && i < shown
                let p = NSBezierPath()
                p.move(to: NSPoint(x: c.x + cos(a) * r * 0.72, y: c.y + sin(a) * r * 0.72))
                p.line(to: NSPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
                p.lineWidth = 1.1
                p.lineCapStyle = .round
                NSColor(white: 0, alpha: on ? 1 : 0.28).setStroke()
                p.stroke()
            }
            // Knob ring with a pointer at the current level, like the app icon.
            let k = r * 0.46
            let knob = NSBezierPath(ovalIn: NSRect(x: c.x - k, y: c.y - k, width: k * 2, height: k * 2))
            knob.lineWidth = 1.3
            NSColor.black.setStroke()
            knob.stroke()
            let pointer = NSBezierPath()
            if muted {
                pointer.move(to: NSPoint(x: c.x - k * 0.7, y: c.y - k * 0.7))
                pointer.line(to: NSPoint(x: c.x + k * 0.7, y: c.y + k * 0.7))
            } else {
                let t = Double(max(shown, 1) - 1) / Double(total - 1)
                let a = (225 - t * 270) * .pi / 180
                pointer.move(to: c)
                pointer.line(to: NSPoint(x: c.x + cos(a) * k * 0.95, y: c.y + sin(a) * k * 0.95))
            }
            pointer.lineWidth = 1.4
            pointer.lineCapStyle = .round
            pointer.stroke()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Scarlett Volume"
        return img
    }
}
