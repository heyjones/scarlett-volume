// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// The menu's volume control for one output: its name with the current level, and a
/// slider for setting any level in 1 dB steps, like the slider in the macOS Sound menu.
final class VolumeMenuView: NSView {
    /// Called continuously while dragging, with a position in 0...Scarlett.positions.
    var onChange: ((Int) -> Void)?

    private let title: NSTextField
    private let value = NSTextField(labelWithString: "…")
    private var lastSent: Int?
    private var dragging = false
    private let slider = NSSlider(value: 0, minValue: 0, maxValue: Double(Scarlett.positions),
                                  target: nil, action: nil)

    init(output: Scarlett.Output) {
        title = NSTextField(labelWithString: output.headphonesName ?? "Scarlett")
        super.init(frame: NSRect(x: 0, y: 0, width: 260, height: 56))
        title.font = .menuFont(ofSize: 0)
        title.textColor = .secondaryLabelColor
        value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        value.textColor = .secondaryLabelColor
        value.alignment = .right
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderMoved)

        title.frame = NSRect(x: 14, y: 32, width: 120, height: 18)
        value.frame = NSRect(x: 134, y: 32, width: 112, height: 18)
        slider.frame = NSRect(x: 14, y: 6, width: 232, height: 22)
        [title, value, slider].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows the device's state. Leaves the slider alone while the user is dragging it.
    func update(_ s: Scarlett.State) {
        title.stringValue = s.output.headphonesName ?? ["Scarlett", s.model].compactMap { $0 }.joined(separator: " ")
        value.stringValue = s.muted ? "Muted" : "\(s.volume) dB"
        if !dragging {
            slider.integerValue = s.muted ? 0 : s.position
            lastSent = nil
        }
        slider.isEnabled = true
        toolTip = nil
    }

    func showUnavailable(_ reason: String) {
        value.stringValue = "Not available"
        toolTip = reason
        slider.isEnabled = false
    }

    // A continuous slider also fires for sub-step mouse movement; only send real changes.
    @objc private func sliderMoved() {
        // The slider's last action of a drag (or a click) arrives with the mouse-up.
        dragging = NSApp.currentEvent?.type != .leftMouseUp
        let position = slider.integerValue
        guard position != lastSent else { return }
        lastSent = position
        onChange?(position)
    }
}
