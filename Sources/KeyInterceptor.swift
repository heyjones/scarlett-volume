// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreAudio
import os

/// Catches the volume and mute keys with an event tap.
///
/// An active event tap sits in the path of system input: macOS delivers events
/// in order, and the "system defined" events it asks for include every mouse
/// button press. A slow tap therefore freezes the keyboard and mouse for the whole
/// session. To keep that from ever happening, this class:
///
/// - arms the tap only while a supported Scarlett is the default output, so most
///   of the time nothing of ours is in the input path at all;
/// - services the tap on its own high-priority thread, never the main thread;
/// - does constant-time work in the callback: no audio, USB or UI calls;
/// - stops intercepting if macOS reports the tap as too slow twice within a
///   minute, rather than re-enabling it into the same stall.
///
/// All state except `lastTimeout` is owned by the main thread.
final class KeyInterceptor {
    enum Key {
        case up(Scarlett.Output, fine: Bool), down(Scarlett.Output, fine: Bool)
        case mute(Scarlett.Output), dim
    }

    /// Called on the tap thread for each handled key press. Must not block.
    var onKey: ((Key) -> Void)?
    /// Called on the main thread when interception stops because the system was too slow.
    var onPaused: (() -> Void)?

    private(set) var isPaused = false
    private var tap: CFMachPort?
    private let runLoop = OSAllocatedUnfairLock<CFRunLoop?>(initialState: nil)  // the tap thread's
    private var activity: NSObjectProtocol?
    private var wakeObservers: [NSObjectProtocol] = []
    private var lastTimeout: TimeInterval = -.infinity  // tap thread only
    private lazy var output = DefaultOutputWatcher { [weak self] in self?.applyState() }

    // Media key codes carried in NSSystemDefined events (subtype 8).
    private static let keySoundUp = 0, keySoundDown = 1, keyMute = 7

    /// Creates the tap. Returns false if macOS refused it (no Accessibility access).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap,
                                          eventsOfInterest: CGEventMask(1 << 14), // NX_SYSDEFINED
                                          callback: keyTapCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        CGEvent.tapEnable(tap: tap, enable: false)  // applyState() arms it when wanted
        self.tap = tap
        isPaused = false
        lastTimeout = -.infinity  // a resume starts with a clean slate; the tap thread isn't running yet

        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        let t = Thread { [weak self] in
            self?.runLoop.withLock { $0 = CFRunLoopGetCurrent() }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
            CFRunLoopRun()
        }
        t.name = "Scarlett Volume key tap"
        t.qualityOfService = .userInteractive
        t.start()
        Trace.log("tap created")
        observeWake()
        applyState()
        return true
    }

    /// Stops intercepting and releases the tap.
    func stop() {
        // Invalidating the port removes the thread's only run-loop source, so its run loop
        // ends even if the thread hasn't reported it yet; stopping it covers the rest.
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let loop = runLoop.withLock({ l -> CFRunLoop? in defer { l = nil }; return l }) { CFRunLoopStop(loop) }
        tap = nil
        applyState()
    }

    /// Arms the tap only while it's wanted, and holds the App Nap exemption only then.
    /// Idempotent: the tap is only switched when its actual state differs, so the
    /// notice macOS sends when we disable it can't start a loop, and a tap macOS
    /// disabled on its own (sleep, screen lock) is turned back on.
    private func applyState() {
        dispatchPrecondition(condition: .onQueue(.main))
        let armed = tap != nil && !isPaused && output.isScarlett
        if let tap, CGEvent.tapIsEnabled(tap: tap) != armed {
            CGEvent.tapEnable(tap: tap, enable: armed)
            if Trace.enabled { Trace.log("tap armed=\(armed)") }
        }
        if armed, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "Handling volume keys")
        } else if !armed, let a = activity {
            ProcessInfo.processInfo.endActivity(a)
            activity = nil
        }
    }

    // Runs on the tap thread. Must return quickly.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)

        // Sent both when we disable the tap and when macOS does (sleep, screen lock).
        // applyState() re-arms only if we still want it on.
        if type == .tapDisabledByUserInput {
            Trace.log("tap disabled by user input")
            DispatchQueue.main.async { [weak self] in self?.applyState() }
            return pass
        }

        if type == .tapDisabledByTimeout {
            // macOS turned the tap off for being slow. Re-arm once, because one slow
            // moment (e.g. a page-in) is survivable; a second within a minute means the
            // system is struggling, so stay off rather than risk freezing input.
            let now = ProcessInfo.processInfo.systemUptime
            let repeated = now - lastTimeout < 60
            lastTimeout = now
            Trace.log("tap disabled by TIMEOUT")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if repeated { self.pause() } else { self.applyState() }
            }
            return pass
        }

        guard let ns = NSEvent(cgEvent: event), ns.type == .systemDefined, ns.subtype.rawValue == 8
        else { return pass }
        let code = (ns.data1 & 0xFFFF0000) >> 16
        let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
        let fine = ns.modifierFlags.contains([.shift, .option])
        // Control picks Headphones 1 and Command picks Headphones 2. Both together only
        // mean something with the mute key (Dim); macOS gets the other combinations.
        let output: Scarlett.Output?
        switch (ns.modifierFlags.contains(.control), ns.modifierFlags.contains(.command)) {
        case (false, false): output = .main
        case (true, false): output = .headphones1
        case (false, true): output = .headphones2
        case (true, true): output = nil
        }
        let key: Key
        switch (code, output) {
        case (Self.keySoundUp, let output?): key = .up(output, fine: fine)
        case (Self.keySoundDown, let output?): key = .down(output, fine: fine)
        case (Self.keyMute, let output?): key = .mute(output)
        case (Self.keyMute, nil): key = .dim
        default: return pass
        }
        if Trace.enabled {
            Trace.log(String(format: "key %@ down=%d age=%.1fms", "\(key)", down ? 1 : 0,
                             Trace.nowMs() - Double(event.timestamp) / 1e6))
        }
        // Swallow both key-down and key-up so macOS doesn't show its own overlay.
        if down { onKey?(key) }
        return nil
    }

    /// Re-checks the tap after wake and unlock, in case macOS disabled it without notice.
    private func observeWake() {
        guard wakeObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        wakeObservers = [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                         NSWorkspace.sessionDidBecomeActiveNotification].map {
            center.addObserver(forName: $0, object: nil, queue: .main) { [weak self] n in
                Trace.log("system event \(n.name.rawValue)")
                self?.applyState()
            }
        }
    }

    private func pause() {
        Trace.log("tap PAUSED after repeated timeouts")
        isPaused = true
        stop()
        onPaused?()
    }
}

private func keyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    // The tap thread's run loop never drains an autorelease pool on its own.
    return autoreleasepool {
        Unmanaged<KeyInterceptor>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
    }
}

/// Tracks whether the default output device is a supported Scarlett, and reports changes on
/// the main thread. CoreAudio is only queried when the default device changes.
private final class DefaultOutputWatcher {
    private static var defaultOutput = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    private let state = OSAllocatedUnfairLock(initialState: false)
    private let queue = DispatchQueue(label: "scarlett.output")
    private let onChange: () -> Void

    var isScarlett: Bool { state.withLock { $0 } }

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        queue.async { [weak self] in
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject),
                                                &Self.defaultOutput, self?.queue) { [weak self] _, _ in
                self?.refresh()
            }
            self?.refresh()
        }
    }

    private func refresh() {
        let value = Self.defaultOutputIsSupported()
        let changed = state.withLock { (old: inout Bool) -> Bool in
            defer { old = value }
            return old != value
        }
        if changed { DispatchQueue.main.async(execute: onChange) }
    }

    private static func defaultOutputIsSupported() -> Bool {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultOutput,
                                         0, nil, &size, &id) == noErr
        else { return false }
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var uidAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyModelUID,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(id, &uidAddr, 0, nil, &size, &uid) == noErr,
              let u = uid?.takeRetainedValue() else { return false }
        return isSupported(modelUID: u as String)
    }

    /// macOS gives a USB audio device a model UID of "<name>:<vendor ID>:<product ID>",
    /// in hex, e.g. "Scarlett 18i20 4th Gen:1235:821D". Matching the IDs rather than
    /// the name leaves the keys alone with a Scarlett this app can't control.
    static func isSupported(modelUID: String) -> Bool {
        let parts = modelUID.split(separator: ":")
        guard parts.count >= 3, let vendor = UInt16(parts[parts.count - 2], radix: 16),
              let product = UInt16(parts[parts.count - 1], radix: 16) else { return false }
        return vendor == Scarlett.vendorID && Scarlett.productIDs.contains(product)
    }
}
