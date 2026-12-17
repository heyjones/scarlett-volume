// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Talks to a Scarlett 4th Gen 16i16/18i16/18i20 over the Focusrite Control Protocol.
/// All work happens on a private serial queue. The USB interface is opened on
/// demand and released after a few idle seconds, so Focusrite Control 2 can
/// still be used in between.
final class Scarlett {
    struct State {
        var volume: Int
        var muted: Bool
        /// Position on a 0...64 scale (64 = 0 dB, 0 = off), like the macOS slider.
        var position: Int
        /// The connected model, e.g. "18i20".
        var model: String? = nil

        /// The position as 0...1, for drawing.
        var level: Double { Double(position) / Double(Scarlett.positions) }
    }

    /// macOS-style scale: 16 coarse steps (4 dB) or 64 fine steps (1 dB) covering
    /// the top 64 dB. The bottom position is the interface's minimum (fully off).
    static let positions = 64
    static let coarseSteps = 16

    private struct Member { let offset: UInt32; let size: UInt32; let notify: UInt32 }
    private struct Map { let volume: Member; let mute: Member; let minVolume: Int; let maxVolume: Int }
    private typealias Model = (pid: UInt16, name: String)

    /// Supported models by USB product ID, in the order they're looked for.
    private static let models: [Model] = [(0x821d, "18i20"), (0x821c, "18i16"), (0x821b, "16i16")]

    private let queue = DispatchQueue(label: "scarlett.fcp")
    private var dev: OpaquePointer?
    private var map: Map?
    private var connected: Model?
    private var idleClose: DispatchWorkItem?

    // Latest-wins slot for setPosition, so a dragged slider never builds a backlog.
    private let targetLock = NSLock()
    private var target: Int?

    /// One volume-key press. Coarse steps snap to the 16-step grid, as macOS does.
    func step(up: Bool, fine: Bool, completion: @escaping (Result<State, Error>) -> Void) {
        run(completion) { dev, map in
            let pos = self.position(of: try self.read(dev, map.volume), map)
            let next: Int
            if fine {
                next = pos + (up ? 1 : -1)
            } else {
                let g = Scarlett.positions / Scarlett.coarseSteps
                next = up ? (pos / g + 1) * g : (pos % g == 0 ? pos - g : pos - pos % g)
            }
            // A step down above the bottom leaves mute as it is.
            return try self.apply(next, unmute: up, dev, map)
        }
    }

    /// Sets an exact level (0...positions), e.g. from the menu slider. Calls made
    /// while one is in flight collapse into the latest.
    func setPosition(_ position: Int, completion: @escaping (Result<State, Error>) -> Void) {
        targetLock.lock()
        let alreadyQueued = target != nil
        target = position
        targetLock.unlock()
        if alreadyQueued { return }
        var taken: Int?  // claimed once, so a retry in run() reuses the same value
        run(completion) { dev, map in
            if taken == nil {
                self.targetLock.lock()
                taken = self.target ?? position
                self.target = nil
                self.targetLock.unlock()
            }
            return try self.apply(taken!, unmute: true, dev, map)
        }
    }

    func toggleMute(completion: @escaping (Result<State, Error>) -> Void) {
        run(completion) { dev, map in
            let muted = try self.read(dev, map.mute) == 0
            try self.write(dev, map.mute, muted ? 1 : 0)
            let vol = try self.read(dev, map.volume)
            return State(volume: vol, muted: muted, position: self.position(of: vol, map))
        }
    }

    func readState(completion: @escaping (Result<State, Error>) -> Void) {
        run(completion) { dev, map in
            let vol = try self.read(dev, map.volume)
            return State(volume: vol, muted: try self.read(dev, map.mute) != 0, position: self.position(of: vol, map))
        }
    }

    /// Writes a position, with the one mute rule shared by the keys and the slider:
    /// like macOS, the bottom mutes, and `unmute` clears mute anywhere above it.
    private func apply(_ position: Int, unmute: Bool, _ dev: OpaquePointer, _ map: Map) throws -> State {
        let pos = min(max(position, 0), Scarlett.positions)
        let vol = volume(at: pos, map)
        try write(dev, map.volume, vol)
        var muted = try read(dev, map.mute) != 0
        let wantMuted = pos == 0 || (muted && !unmute)
        if wantMuted != muted {
            try write(dev, map.mute, wantMuted ? 1 : 0)
            muted = wantMuted
        }
        return State(volume: vol, muted: muted, position: pos)
    }

    private func position(of volume: Int, _ map: Map) -> Int {
        min(max(volume - (map.maxVolume - Scarlett.positions), 0), Scarlett.positions)
    }

    private func volume(at position: Int, _ map: Map) -> Int {
        position == 0 ? map.minVolume : map.maxVolume - Scarlett.positions + position
    }

    // MARK: - Internals

    private func run(_ completion: @escaping (Result<State, Error>) -> Void,
                     _ body: @escaping (OpaquePointer, Map) throws -> State) {
        let queued = Trace.nowMs()
        queue.async {
            let started = Trace.nowMs()
            let result: Result<State, Error>
            do {
                let (dev, map) = try self.openIfNeeded()
                do {
                    result = .success(try body(dev, map))
                } catch {
                    // The device may have been unplugged or reset: reopen and retry once.
                    self.closeNow()
                    let (dev2, map2) = try self.openIfNeeded()
                    result = .success(try body(dev2, map2))
                }
            } catch {
                self.closeNow()
                result = .failure(error)
            }
            self.scheduleClose()
            let named = result.map { state -> State in var s = state; s.model = self.connected?.name; return s }
            Trace.log(String(format: "usb op waited=%.1fms ran=%.1fms %@", started - queued, Trace.nowMs() - started,
                             (try? result.get()).map { "volume=\($0.volume) muted=\($0.muted)" } ?? "ERROR \(result)"))
            DispatchQueue.main.async { completion(named) }
        }
    }

    private func openIfNeeded() throws -> (OpaquePointer, Map) {
        if let dev, let map { return (dev, map) }
        let t0 = Trace.nowMs()
        defer { Trace.log(String(format: "usb open took %.1fms", Trace.nowMs() - t0)) }
        var lastError = "Scarlett 4th Gen (\(Scarlett.models.map(\.name).joined(separator: "/"))) not found"
        for model in Scarlett.models {
            if let d = fcp_open(model.pid) {
                dev = d
                if map == nil || connected?.pid != model.pid { map = try loadMap(d) }  // a different model may be plugged in
                connected = model
                return (d, map!)
            }
            let msg = String(cString: fcp_last_error())
            if !msg.contains("not found") { lastError = msg }
        }
        throw FCPError(lastError)
    }

    /// Looks up the volume and mute settings in the map the device publishes about itself,
    /// so the addresses stay correct across firmware updates.
    private func loadMap(_ d: OpaquePointer) throws -> Map {
        guard let cstr = fcp_devmap_json(d) else { throw FCPError(String(cString: fcp_last_error())) }
        defer { free(cstr) }
        let data = Data(bytes: cstr, count: strlen(cstr))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let structs = root["structs"] as? [String: Any],
              let app = structs["APP_SPACE"] as? [String: Any],
              let members = app["members"] as? [String: Any],
              let vol = members["masterVolume"] as? [String: Any],
              let mute = members["muteSwitch"] as? [String: Any]
        else { throw FCPError("Device map has no masterVolume/muteSwitch") }

        func member(_ m: [String: Any]) throws -> Member {
            guard let off = m["offset"] as? Int, let size = m["size"] as? Int else {
                throw FCPError("Malformed device map entry")
            }
            return Member(offset: UInt32(off), size: UInt32(size), notify: UInt32(m["notify-device"] as? Int ?? 0))
        }
        let range = vol["range"] as? [String: Any]
        return Map(volume: try member(vol), mute: try member(mute),
                   minVolume: range?["min"] as? Int ?? -127, maxVolume: range?["max"] as? Int ?? 0)
    }

    private func read(_ d: OpaquePointer, _ m: Member) throws -> Int {
        var v: Int32 = 0
        guard fcp_data_read(d, m.offset, m.size, 1, &v) == 0 else { throw FCPError(String(cString: fcp_last_error())) }
        return Int(v)
    }

    private func write(_ d: OpaquePointer, _ m: Member, _ value: Int) throws {
        guard fcp_data_write(d, m.offset, m.size, Int32(value)) == 0,
              m.notify == 0 || fcp_data_notify(d, m.notify) == 0
        else { throw FCPError(String(cString: fcp_last_error())) }
    }

    private func scheduleClose() {
        idleClose?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.closeNow() }
        idleClose = item
        queue.asyncAfter(deadline: .now() + 3, execute: item)
    }

    private func closeNow() {
        if let dev { fcp_close(dev) }
        dev = nil
    }
}

struct FCPError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}
