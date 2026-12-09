// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreAudio
import ServiceManagement

// Media key codes carried in NSSystemDefined events (subtype 8).
private let keySoundUp = 0, keySoundDown = 1, keyMute = 7

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let scarlett = Scarlett()
    private var statusItem: NSStatusItem!
    private var tap: CFMachPort?
    private let hud = VolumeHUD()
    private var stateItem: NSMenuItem!
    private var loginItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var systemHUDItem: NSMenuItem!
    private var useSystemHUD: Bool {
        get { UserDefaults.standard.bool(forKey: "useSystemHUD") }
        set { UserDefaults.standard.set(newValue, forKey: "useSystemHUD") }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuBarIcon.image(lit: nil)

        let menu = NSMenu()
        stateItem = NSMenuItem(title: "Scarlett: …", action: nil, keyEquivalent: "")
        menu.addItem(stateItem)
        permissionItem = NSMenuItem(title: "Grant Accessibility Access…", action: #selector(openAccessibility), keyEquivalent: "")
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        systemHUDItem = NSMenuItem(title: "Use macOS Volume Indicator", action: #selector(toggleSystemHUD), keyEquivalent: "")
        menu.addItem(systemHUDItem)
        loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        statusItem.menu = menu

        installTap()
        refreshState()
    }

    // MARK: - Key interception

    private func installTap() {
        if tap != nil { return }
        // Prompts for Accessibility permission the first time.
        let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        permissionItem.isHidden = trusted
        guard trusted else {
            // Poll until the user grants access in System Settings.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.installTapQuietly() }
            return
        }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: tapCallback,
                                userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func installTapQuietly() {
        if AXIsProcessTrusted() { installTap() } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.installTapQuietly() }
        }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard let ns = NSEvent(cgEvent: event), ns.type == .systemDefined, ns.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let key = (ns.data1 & 0xFFFF0000) >> 16
        let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
        guard [keySoundUp, keySoundDown, keyMute].contains(key), isScarlettDefaultOutput() else {
            return Unmanaged.passUnretained(event)
        }
        // Swallow both key-down and key-up so macOS doesn't show its own HUD.
        if down {
            // Shift+Option gives fine steps, like macOS.
            let fine = ns.modifierFlags.contains([.shift, .option])
            switch key {
            case keySoundUp: scarlett.step(up: true, fine: fine, completion: show)
            case keySoundDown: scarlett.step(up: false, fine: fine, completion: show)
            default: scarlett.toggleMute(completion: show)
            }
        }
        return nil
    }

    private func show(_ result: Result<Scarlett.State, Error>) {
        update(with: result)
        guard case .success(let s) = result else {
            if case .failure(let e) = result { hud.showMessage(e.localizedDescription) }
            return
        }
        if useSystemHUD && SystemOSD.show(position: s.position, total: Scarlett.positions, muted: s.muted) { return }
        hud.show(volume: s.volume, muted: s.muted, fraction: Double(s.position) / Double(Scarlett.positions))
    }

    // MARK: - Menu

    private func refreshState() { scarlett.readState { [weak self] in self?.update(with: $0) } }

    private func update(with result: Result<Scarlett.State, Error>) {
        switch result {
        case .success(let s):
            statusItem.button?.image = MenuBarIcon.image(lit: (s.position + 3) / 4, muted: s.muted)
            stateItem.title = s.muted ? "Scarlett: muted (\(s.volume) dB)" : "Scarlett: \(s.volume) dB"
        case .failure(let e):
            stateItem.title = "Scarlett: \(e.localizedDescription)"
        }
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func toggleSystemHUD() {
        useSystemHUD.toggle()
        scarlett.readState { [weak self] in self?.show($0) }
    }

    @objc private func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        systemHUDItem.state = useSystemHUD ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        permissionItem.isHidden = AXIsProcessTrusted()
        refreshState()
    }
}

private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                         refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    let app = Unmanaged<AppDelegate>.fromOpaque(refcon!).takeUnretainedValue()
    return app.handle(type: type, event: event)
}

/// True when the system's default output device is a Scarlett, so the keys
/// keep working normally for other outputs (AirPods, display speakers, …).
private func isScarlettDefaultOutput() -> Bool {
    var id = AudioObjectID(0)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                          mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr else { return false }
    var name: Unmanaged<CFString>?
    size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    addr.mSelector = kAudioObjectPropertyName
    guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr, let n = name?.takeRetainedValue() else { return false }
    return (n as String).contains("Scarlett")
}

