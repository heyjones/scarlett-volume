// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let scarlett = Scarlett()
    private let keys = KeyInterceptor()
    private let hud = VolumeHUD()
    private let updates = UpdateChecker()
    private var updateItem: NSMenuItem!
    private var autoUpdateItem: NSMenuItem!
    private var statusItem: NSStatusItem!
    /// One slider per output. The headphones' stay hidden until a Scarlett that has them is found.
    private let volumeItems = Scarlett.Output.allCases.map { output in
        (output: output, view: VolumeMenuView(output: output), item: NSMenuItem())
    }
    private var dimItem: NSMenuItem!
    private var pausedItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var loginItem: NSMenuItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuBarIcon.image(level: nil)

        let menu = NSMenu()
        for (output, view, item) in volumeItems {
            item.view = view
            item.isHidden = output != .main
            menu.addItem(item)
            view.onChange = { [weak self] position in
                self?.scarlett.setPosition(position, of: output) { [weak self] in self?.update(output, with: $0) }
            }
        }
        dimItem = NSMenuItem(title: "Dim", action: #selector(toggleDim), keyEquivalent: "")
        dimItem.isHidden = true
        menu.addItem(dimItem)
        menu.addItem(.separator())
        pausedItem = NSMenuItem(title: "Volume Keys Paused: Resume", action: #selector(resumeKeys), keyEquivalent: "")
        pausedItem.isHidden = true
        menu.addItem(pausedItem)
        permissionItem = NSMenuItem(title: "Grant Accessibility Access…", action: #selector(openAccessibility), keyEquivalent: "")
        menu.addItem(permissionItem)
        updateItem = NSMenuItem(title: "", action: #selector(openReleasePage), keyEquivalent: "")
        updateItem.isHidden = true
        menu.addItem(updateItem)
        menu.addItem(.separator())
        loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: ""))
        autoUpdateItem = NSMenuItem(title: "Check for Updates Automatically", action: #selector(toggleAutoUpdates), keyEquivalent: "")
        menu.addItem(autoUpdateItem)
        menu.addItem(.separator())
        let versionItem = NSMenuItem(title: "Scarlett Volume \(UpdateChecker.currentVersion)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApp.terminate(_:)), keyEquivalent: "q"))
        menu.delegate = self
        statusItem.menu = menu

        // Key presses arrive on a background queue; the Scarlett work happens on its own
        // queue and only the results come back to the main thread.
        keys.onKey = { [weak self] key in
            guard let self else { return }
            switch key {
            case .up(let output, let fine):
                self.scarlett.step(output, up: true, fine: fine) { self.show(output, $0) }
            case .down(let output, let fine):
                self.scarlett.step(output, up: false, fine: fine) { self.show(output, $0) }
            case .mute(let output):
                self.scarlett.toggleMute(output) { self.show(output, $0) }
            case .dim: self.toggleDim()
            }
        }
        keys.onPaused = { [weak self] in
            self?.hud.showMessage("Volume keys paused: the Mac was responding slowly.")
        }

        updates.onUpdateFound = { [weak self] _ in self?.showAvailableUpdate() }
        updates.startAutomaticChecks()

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

    private func show(_ output: Scarlett.Output, _ result: Result<Scarlett.State, Error>) {
        update(output, with: result)
        switch result {
        case .success(let s):
            hud.show(level: s.level, muted: s.muted, number: output.headphonesNumber, caption: s.model)
        case .failure(let e):
            hud.showMessage(e.localizedDescription)
        }
    }

    /// From the menu, or from the keys (on their own queue).
    @objc private func toggleDim() {
        scarlett.toggleDim { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let (dimmed, main)):
                self.dimItem.state = dimmed ? .on : .off
                self.update(.main, with: .success(main))
                self.hud.show(level: main.level, muted: main.muted, caption: dimmed ? "Dim on" : "Dim off")
            case .failure(let e):
                self.hud.showMessage(e.localizedDescription)
            }
        }
    }

    // MARK: - Menu

    private func refreshState() {
        scarlett.readAll { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let snapshot):
                for (output, _, item) in self.volumeItems {
                    let state = snapshot.outputs.first { $0.output == output }
                    item.isHidden = state == nil
                    if let state { self.update(output, with: .success(state)) }
                }
                self.dimItem.isHidden = snapshot.dimmed == nil
                self.dimItem.state = snapshot.dimmed == true ? .on : .off
            case .failure(let e):
                for (output, _, _) in self.volumeItems { self.update(output, with: .failure(e)) }
            }
        }
    }

    private func update(_ output: Scarlett.Output, with result: Result<Scarlett.State, Error>) {
        guard let view = volumeItems.first(where: { $0.output == output })?.view else { return }
        switch result {
        case .success(let s):
            // The menu-bar dial always shows the main output.
            if output == .main { statusItem.button?.image = MenuBarIcon.image(level: s.level, muted: s.muted) }
            view.update(s)
        case .failure(let e):
            view.showUnavailable(e.localizedDescription)
        }
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    // MARK: - Updates

    private func showAvailableUpdate() {
        guard let release = updates.available else { updateItem.isHidden = true; return }
        updateItem.title = "Update Available: Version \(release.version)…"
        updateItem.isHidden = false
    }

    @objc private func openReleasePage() {
        NSWorkspace.shared.open(updates.available?.page ?? UpdateChecker.releasesPage)
    }

    @objc private func checkForUpdates() {
        updates.check { [weak self] result in
            self?.showAvailableUpdate()
            let alert = NSAlert()
            switch result {
            case .available(let release):
                alert.messageText = "Scarlett Volume \(release.version) is available"
                alert.informativeText = "You have version \(UpdateChecker.currentVersion). Download the new version from GitHub, then replace the app in your Applications folder."
                alert.addButton(withTitle: "Download")
                alert.addButton(withTitle: "Later")
            case .upToDate:
                alert.messageText = "Scarlett Volume is up to date"
                alert.informativeText = "Version \(UpdateChecker.currentVersion) is the latest."
            case .failed(let reason):
                alert.messageText = "Couldn't check for updates"
                alert.informativeText = reason
            }
            NSApp.activate()
            if alert.runModal() == .alertFirstButtonReturn, case .available(let release) = result {
                NSWorkspace.shared.open(release.page)
            }
        }
    }

    @objc private func toggleAutoUpdates() {
        updates.checksAutomatically.toggle()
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
        autoUpdateItem.state = updates.checksAutomatically ? .on : .off
        permissionItem.isHidden = AXIsProcessTrusted()
        pausedItem.isHidden = !keys.isPaused
        refreshState()
    }
}
