// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let scarlett = Scarlett()
    private let keys = KeyInterceptor()
    private let hud = VolumeHUD()
    private var statusItem: NSStatusItem!
    private let volumeView = VolumeMenuView()
    private var pausedItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var loginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuBarIcon.image(level: nil)

        let menu = NSMenu()
        let volumeItem = NSMenuItem()
        volumeItem.view = volumeView
        menu.addItem(volumeItem)
        menu.addItem(.separator())
        volumeView.onChange = { [weak self] position in
            guard let self else { return }
            self.scarlett.setPosition(position) { [weak self] in self?.update(with: $0) }
        }
        pausedItem = NSMenuItem(title: "Volume Keys Paused: Resume", action: #selector(resumeKeys), keyEquivalent: "")
        pausedItem.isHidden = true
        menu.addItem(pausedItem)
        permissionItem = NSMenuItem(title: "Grant Accessibility Access…", action: #selector(openAccessibility), keyEquivalent: "")
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        statusItem.menu = menu

        // Key presses arrive on a background queue; the Scarlett work happens on its own
        // queue and only the results come back to the main thread.
        keys.onKey = { [weak self] key in
            guard let self else { return }
            switch key {
            case .up(let fine): self.scarlett.step(up: true, fine: fine, completion: self.show)
            case .down(let fine): self.scarlett.step(up: false, fine: fine, completion: self.show)
            case .mute: self.scarlett.toggleMute(completion: self.show)
            }
        }
        keys.onPaused = { [weak self] in
            self?.hud.showMessage("Volume keys paused: the Mac was responding slowly.")
        }

        startKeys(prompt: true)
        refreshState()
        #if DIAGNOSTICS
        startStressTestIfRequested()
        #endif
    }

    #if DIAGNOSTICS
    /// Diagnostic (DIAGNOSTICS=1 ./build.sh): `open --env SCARLETT_STRESS=1 "Scarlett Volume.app"` blocks the main
    /// thread for 5 s out of every 10. Input must stay smooth throughout, because the
    /// key tap never depends on the main thread.
    private func startStressTestIfRequested() {
        guard ProcessInfo.processInfo.environment["SCARLETT_STRESS"] == "1" else { return }
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
            Trace.log("main thread STALL start")
            Thread.sleep(forTimeInterval: 5)
            Trace.log("main thread stall end")
        }
    }
    #endif

    func applicationWillTerminate(_ note: Notification) { keys.stop() }

    // MARK: - Key interception

    private func startKeys(prompt: Bool) {
        // Prompts for Accessibility permission the first time.
        let trusted = prompt ? AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                             : AXIsProcessTrusted()
        permissionItem.isHidden = trusted
        Trace.log("accessibility trusted=\(trusted)")
        if trusted && keys.start() { return }
        // Check again until the user grants access in System Settings.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startKeys(prompt: false) }
    }

    @objc private func resumeKeys() { startKeys(prompt: false) }

    private func show(_ result: Result<Scarlett.State, Error>) {
        update(with: result)
        switch result {
        case .success(let s):
            hud.show(level: s.level, muted: s.muted, model: s.model)
        case .failure(let e):
            hud.showMessage(e.localizedDescription)
        }
    }

    // MARK: - Menu

    private func refreshState() { scarlett.readState { [weak self] in self?.update(with: $0) } }

    private func update(with result: Result<Scarlett.State, Error>) {
        switch result {
        case .success(let s):
            statusItem.button?.image = MenuBarIcon.image(level: s.level, muted: s.muted)
            volumeView.update(s)
        case .failure(let e):
            volumeView.showUnavailable(e.localizedDescription)
        }
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    @objc private func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled { try svc.unregister() } else { try svc.register() }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        permissionItem.isHidden = AXIsProcessTrusted()
        pausedItem.isHidden = !keys.isPaused
        refreshState()
    }
}
