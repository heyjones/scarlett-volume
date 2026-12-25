// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// A small on-screen indicator: the same dial as the menu-bar icon, in a single
/// colour that follows light and dark mode. Warnings get a wider layout with text.
final class VolumeHUD {
    private let panel: NSPanel
    private let dial = DialView()
    private let warning = NSImageView()
    private let message = NSTextField(labelWithString: "")
    private let caption = NSTextField(labelWithString: "")
    private var hideWork: DispatchWorkItem?

    private static let dialSize = NSSize(width: 112, height: 112)
    private static let dialDiameter: CGFloat = 72
    /// How far the caption's frame sits below the line through the arc's ends,
    /// tuned by eye so the space under it matches the space above the arc.
    private static let captionDrop: CGFloat = 14
    private static let messageSize = NSSize(width: 320, height: 72)

    init() {
        panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.dialSize),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let fx = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.dialSize))
        fx.material = .hudWindow
        fx.state = .active
        fx.wantsLayer = true
        fx.layer?.cornerRadius = 22
        fx.autoresizingMask = [.width, .height]
        panel.contentView = fx

        warning.symbolConfiguration = .init(pointSize: 28, weight: .regular)
        warning.contentTintColor = .labelColor
        warning.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
        message.font = .systemFont(ofSize: 13, weight: .medium)
        message.textColor = .labelColor
        message.maximumNumberOfLines = 2
        message.lineBreakMode = .byWordWrapping
        caption.font = .systemFont(ofSize: 9, weight: .medium)
        caption.textColor = .tertiaryLabelColor
        caption.alignment = .center
        [dial, warning, message, caption].forEach(fx.addSubview)
    }

    /// - Parameters:
    ///   - level: 0...1.
    ///   - number: the headphone output's number, shown inside the knob. Nil for the main output.
    ///   - text: shown subtly under the dial, e.g. the model: "18i20".
    func show(level: Double, muted: Bool, number: Int? = nil, caption text: String?) {
        layout(message: false)
        dial.level = level
        dial.muted = muted
        dial.number = number
        caption.stringValue = text ?? ""
        present(for: 1.2)
    }

    /// Shows a short message, e.g. when the interface can't be reached.
    func showMessage(_ text: String) {
        layout(message: true)
        message.stringValue = text
        present(for: 3)
    }

    private func layout(message isMessage: Bool) {
        let size = isMessage ? Self.messageSize : Self.dialSize
        panel.setContentSize(size)
        dial.isHidden = isMessage
        warning.isHidden = !isMessage
        message.isHidden = !isMessage
        caption.isHidden = isMessage
        if isMessage {
            warning.frame = NSRect(x: 16, y: 18, width: 36, height: 36)
            message.frame = NSRect(x: 64, y: 14, width: size.width - 80, height: 44)
        } else {
            let d = Self.dialDiameter
            dial.frame = NSRect(x: (size.width - d) / 2, y: (size.height - d) / 2, width: d, height: d)
            // The caption is centred under the knob, just below the arc's two ends.
            let ends = Dial.arcEndOffset(radius: d / 2)
            caption.frame = NSRect(x: 0, y: dial.frame.midY - ends.dy - Self.captionDrop,
                                   width: size.width, height: 13)
        }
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

/// The dial in the label colour.
private final class DialView: NSView {
    var level = 0.0 { didSet { needsDisplay = true } }
    var muted = false { didSet { needsDisplay = true } }
    var number: Int? { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        Dial.draw(in: bounds, level: level, muted: muted, mutedStyle: .faded, number: number, color: .labelColor)
    }
}
