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
    }

    /// macOS-style scale: 16 coarse steps (4 dB) or 64 fine steps (1 dB) covering
    /// the top 64 dB. The bottom position is the interface's minimum (fully off).
    static let positions = 64

    private struct Member { let offset: UInt32; let size: UInt32; let notify: UInt32 }
    private struct Map { let volume: Member; let mute: Member; let minVolume: Int; let maxVolume: Int }

    static let productIDs: [UInt16] = [0x821d, 0x821c, 0x821b] // 18i20, 18i16, 16i16

    private let queue = DispatchQueue(label: "scarlett.fcp")
    private var dev: OpaquePointer?
    private var map: Map?
    private var idleClose: DispatchWorkItem?

    /// One volume-key press. Coarse steps snap to the 16-step grid, as macOS does.
    func step(up: Bool, fine: Bool, completion: @escaping (Result<State, Error>) -> Void) {
        run(completion) { dev, map in
            let pos = self.position(of: try self.read(dev, map.volume), map)
            var next: Int
            if fine {
                next = pos + (up ? 1 : -1)
            } else {
                let g = Scarlett.positions / 16
                next = up ? (pos / g + 1) * g : (pos % g == 0 ? pos - g : pos - pos % g)
            }
            next = min(max(next, 0), Scarlett.positions)
            let vol = self.volume(at: next, map)
            try self.write(dev, map.volume, vol)
            var muted = try self.read(dev, map.mute) != 0
            if up && muted {
                try self.write(dev, map.mute, 0)
                muted = false
            }
            return State(volume: vol, muted: muted, position: next)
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
            defer { Trace.log(String(format: "usb op waited=%.1fms ran=%.1fms", started - queued, Trace.nowMs() - started)) }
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
            switch result {
            case .success(let st): Trace.log("usb result volume=\(st.volume) muted=\(st.muted)")
            case .failure(let e): Trace.log("usb ERROR \(e.localizedDescription)")
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func openIfNeeded() throws -> (OpaquePointer, Map) {
        if let dev, let map { return (dev, map) }
        let t0 = Trace.nowMs()
        defer { Trace.log(String(format: "usb open took %.1fms", Trace.nowMs() - t0)) }
        var lastError = "Scarlett 4th Gen (16i16/18i16/18i20) not found"
        for pid in Scarlett.productIDs {
            if let d = fcp_open(pid) {
                dev = d
                if map == nil { map = try loadMap(d) }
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
