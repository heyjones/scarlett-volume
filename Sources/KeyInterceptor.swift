// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreAudio

/// Catches the volume and mute keys with an event tap.
///
/// An active event tap sits in the path of system input: macOS delivers events
/// in order, so while the tap is handling one, everything behind it waits. A slow
/// tap freezes the keyboard and mouse for the whole session. To keep that from
/// ever happening, this class:
///
/// - services the tap on its own high-priority thread, never the main thread,
///   so UI work, menus or a busy app can't delay input;
/// - does constant-time work in the callback: no audio or USB calls, no locks
///   held across work, nothing that waits on another thread or process;
/// - stops intercepting if macOS reports the tap as too slow more than once,
///   rather than re-enabling it into the same stall.
final class KeyInterceptor {
    enum Key { case up(fine: Bool), down(fine: Bool), mute }

    /// Called on a background queue for each handled key press.
    var onKey: ((Key) -> Void)?
    /// Called on the main queue when interception stops because the system was too slow.
    var onPaused: (() -> Void)?

    private(set) var isPaused = false
    private var tap: CFMachPort?
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private let output = DefaultOutputWatcher()
    private let handlerQueue = DispatchQueue(label: "scarlett.keys", qos: .userInitiated)
    private var timeouts: [Date] = []  // touched only on the tap thread
    private var activity: NSObjectProtocol?

    // Media key codes carried in NSSystemDefined events (subtype 8).
    private static let keySoundUp = 0, keySoundDown = 1, keyMute = 7

    /// Starts the tap. Returns false if macOS refused it (no Accessibility access).
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: keyTapCallback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        self.tap = tap
        isPaused = false
        timeouts = []

        // Keep App Nap from throttling the tap thread.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
            reason: "Handling volume keys")

        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        let t = Thread { [weak self] in
            self?.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), src, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            CFRunLoopRun()
        }
        t.name = "Scarlett Volume key tap"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
        Trace.log("tap started")
        return true
    }

    /// Stops intercepting and releases the tap.
    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let runLoop { CFRunLoopStop(runLoop) }
        tap = nil
        runLoop = nil
        thread = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    // Runs on the tap thread. Must return quickly.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let entered = Trace.enabled ? Trace.nowMs() : 0
        defer {
            if Trace.enabled {
                let age = entered - Double(event.timestamp) / 1e6
                let took = (Trace.nowMs() - entered) * 1000
                let sub = NSEvent(cgEvent: event).map { $0.type == .systemDefined ? "\($0.subtype.rawValue)/\(($0.data1 & 0xFFFF0000) >> 16)/\(($0.data1 & 0xFF00) >> 8)" : "-" } ?? "-"
                Trace.log(String(format: "tap type=%d sub=%@ age=%.1fms callback=%.0fus scarlett=%d", type.rawValue, sub, age, took, output.isScarlett ? 1 : 0))
            }
        }
        if type == .tapDisabledByTimeout {
            Trace.log("tap DISABLED BY TIMEOUT")
            // macOS turned the tap off because we were too slow. Re-enable once; if it
            // happens again within a minute, stay off rather than risk freezing input.
            let now = Date()
            timeouts = timeouts.filter { now.timeIntervalSince($0) < 60 } + [now]
            if timeouts.count >= 2 {
                pause()
            } else if let tap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }
        if type == .tapDisabledByUserInput {
            Trace.log("tap disabled by user input")
            if let tap, !isPaused { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        guard output.isScarlett,
              let ns = NSEvent(cgEvent: event), ns.type == .systemDefined, ns.subtype.rawValue == 8
        else { return Unmanaged.passUnretained(event) }

        let code = (ns.data1 & 0xFFFF0000) >> 16
        let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
        let fine = ns.modifierFlags.contains([.shift, .option])
        let key: Key
        switch code {
        case Self.keySoundUp: key = .up(fine: fine)
        case Self.keySoundDown: key = .down(fine: fine)
        case Self.keyMute: key = .mute
        default: return Unmanaged.passUnretained(event)
        }
        // Swallow both key-down and key-up so macOS doesn't show its own overlay.
        if down, let onKey {
            Trace.log("key \(key) queued")
            handlerQueue.async { onKey(key) }
        }
        return nil
    }

    private func pause() {
        Trace.log("tap PAUSED after repeated timeouts")
        isPaused = true
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        DispatchQueue.main.async { [weak self] in
            self?.stop()
            self?.isPaused = true
            self?.onPaused?()
        }
    }
}

private func keyTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    return Unmanaged<KeyInterceptor>.fromOpaque(refcon).takeUnretainedValue().handle(type: type, event: event)
}

/// Tracks whether the default output device is a Scarlett. CoreAudio is only
/// queried when the default device changes, never from the event tap.
private final class DefaultOutputWatcher {
    private let lock = NSLock()
    private var scarlett = false
    private let queue = DispatchQueue(label: "scarlett.output")

    var isScarlett: Bool { lock.lock(); defer { lock.unlock() }; return scarlett }

    init() {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, queue) { [weak self] _, _ in
            self?.refresh()
        }
        queue.async { self.refresh() }
    }

    private func refresh() {
        let value = Self.defaultOutputIsScarlett()
        lock.lock(); scarlett = value; lock.unlock()
    }

    private static func defaultOutputIsScarlett() -> Bool {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr
        else { return false }
        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr.mSelector = kAudioObjectPropertyName
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr,
              let n = name?.takeRetainedValue() else { return false }
        return (n as String).contains("Scarlett")
    }
}
