// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// A small on-screen indicator, similar to the macOS volume overlay.
final class VolumeHUD {
    private let panel: NSPanel
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let bar = SegmentBar()
    private var hideWork: DispatchWorkItem?

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 220, height: 64),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let fx = NSVisualEffectView(frame: panel.contentRect(forFrameRect: panel.frame))
        fx.material = .hudWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 14
        panel.contentView = fx

        icon.frame = NSRect(x: 14, y: 18, width: 28, height: 28)
        icon.symbolConfiguration = .init(pointSize: 20, weight: .regular)
        label.frame = NSRect(x: 50, y: 34, width: 156, height: 18)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        bar.frame = NSRect(x: 50, y: 12, width: 156, height: 16)
        [icon, label, bar].forEach(fx.addSubview)
    }

    func show(volume: Int, muted: Bool, fraction frac: Double) {
        layout(message: false)
        bar.lit = muted ? 0 : Int((frac * 16).rounded(.up))
        label.stringValue = muted ? "Scarlett — Muted" : "Scarlett  \(volume) dB"
        let symbol = muted ? "speaker.slash.fill" : frac > 0.66 ? "speaker.wave.3.fill" : frac > 0.33 ? "speaker.wave.2.fill" : "speaker.wave.1.fill"
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        present(for: 1.2)
    }

    /// Shows a short message, e.g. when the interface can't be reached.
    func showMessage(_ text: String) {
        layout(message: true)
        label.stringValue = text
        icon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
        present(for: 3)
    }

    private func layout(message: Bool) {
        bar.isHidden = message
        label.maximumNumberOfLines = message ? 2 : 1
        label.lineBreakMode = .byWordWrapping
        panel.setContentSize(NSSize(width: message ? 320 : 220, height: 64))
        panel.contentView?.frame = NSRect(origin: .zero, size: panel.frame.size)
        label.frame = message ? NSRect(x: 50, y: 8, width: 256, height: 48)
                              : NSRect(x: 50, y: 34, width: 156, height: 18)
    }

    private func present(for seconds: Double) {

        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.minY + 120))
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; self?.panel.animator().alphaValue = 0 },
                                                 completionHandler: { self?.panel.orderOut(nil) })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

/// 16 segments, one per volume step, lit in the app's teal.
private final class SegmentBar: NSView {
    var lit = 0 { didSet { needsDisplay = true } }
    private let teal = NSColor(srgbRed: 0.18, green: 0.83, blue: 0.75, alpha: 1)
    private let sky = NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 1)

    override func draw(_ dirtyRect: NSRect) {
        let n = 16, gap: CGFloat = 2.5, h: CGFloat = 6
        let w = (bounds.width - gap * CGFloat(n - 1)) / CGFloat(n)
        for i in 0..<n {
            let r = NSRect(x: CGFloat(i) * (w + gap), y: (bounds.height - h) / 2, width: w, height: h)
            let p = NSBezierPath(roundedRect: r, xRadius: 1.5, yRadius: 1.5)
            if i < lit {
                // The fade runs across the lit segments, so the current level is always solid.
                let t = Double(i) / Double(n - 1)
                let f = lit > 1 ? Double(i) / Double(lit - 1) : 1
                teal.blended(withFraction: t, of: sky)!.withAlphaComponent(0.15 + 0.85 * f).setFill()
            } else {
                NSColor.labelColor.withAlphaComponent(0.09).setFill()
            }
            p.fill()
        }
    }
}
